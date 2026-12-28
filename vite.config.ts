import { createHash } from 'crypto'
import { readdirSync, readFileSync } from 'fs'
import { join, relative, resolve } from 'path'
import { defineConfig, loadEnv } from 'vite'
import { svelte } from '@sveltejs/vite-plugin-svelte'
import cssInjectedByJsPlugin from 'vite-plugin-css-injected-by-js';

import * as pkg from './package.json'

// Files and directories whose contents determine the built bundles and assets.
const ASSET_VERSION_INPUTS = [
    'src',
    'public',
    'package.json',
    'package-lock.json',
    'svelte.config.js',
    'tsconfig.json',
    'vite.config.ts',
]

function listFiles(path: string): string[] {
    try {
        return readdirSync(path, { withFileTypes: true }).flatMap(entry => (
            entry.isDirectory() ? listFiles(join(path, entry.name)) : [join(path, entry.name)]
        ))
    } catch (error) {
        if ((error as NodeJS.ErrnoException).code === 'ENOTDIR') {
            return [path]
        }
        throw error
    }
}

/**
 * Hashes the build inputs and the APP_/VITE_ env, so that the separate base
 * and nudge builds agree on the same value and it changes whenever any
 * versioned file could change. The versioned files are served as immutable.
 */
function getAssetVersion(mode: string, env: Record<string, string>): string {
    const hash = createHash('sha256')
    // APP_BUILD_TARGET is the only input that differs between the two builds
    const versionedEnv = Object.entries(env)
        .filter(([key]) => key !== 'APP_BUILD_TARGET')
        .sort(([a], [b]) => a.localeCompare(b))
    hash.update(JSON.stringify({ mode, env: versionedEnv }))
    ASSET_VERSION_INPUTS
        .flatMap(input => listFiles(resolve(__dirname, input)))
        .map(file => relative(__dirname, file).split('\\').join('/'))
        .sort()
        .forEach(file => {
            hash.update(`\0${file}\0`)
            hash.update(readFileSync(resolve(__dirname, file)))
        })
    return hash.digest('hex').slice(0, 12)
}

// https://vitejs.dev/config/
export default defineConfig((props) => {
    // loads env variables based on the build mode (production|dev)
    // loads only variables prefixed with APP_
    const env = loadEnv(props.mode, process.cwd(), 'APP_')

    // builds output based on the env's build_target
    // if no build_target is passed, the main.ts will be built as tc-universal-nav
    const target = env.APP_BUILD_TARGET as 'nudge' | undefined;
    const entry = !env.APP_BUILD_TARGET ? 'main' : `out/${target}`
    const outputFileName = `${target ?? 'tc-universal-nav'}`
    const assetVersion = getAssetVersion(props.mode, loadEnv(props.mode, process.cwd(), ['APP_', 'VITE_']))
    const majorVersionDir = `dist/v${pkg.version.split('.')[0]}`

    return {
        define: {
            BUILD_IS_PROD: props.mode === 'production',
            ASSET_VERSION: JSON.stringify(assetVersion),
        },
        plugins: [
            cssInjectedByJsPlugin(),
            svelte(),
        ],
        resolve: {
            alias: {
                assets: resolve(__dirname, './src/assets'),
                lib: resolve(__dirname, './src/lib'),
            }
        },
        css: {
          preprocessorOptions: {
            scss: {
              silenceDeprecations: ["legacy-js-api"],
            }
          }
        },
        build: {

            // there are 3 separate build processes
            // running in parallel
            // need to keep the output dir contents intact
            // otherwise the last build process will remove the other outputs
            emptyOutDir: false,
            // this doesn't remove whitespaces
            minify: true,
            lib: {
                entry: resolve(__dirname, `src/${entry}.ts`),
                formats: ['es'],
                fileName: outputFileName
            },
            // The entry point (tc-universal-nav.js) keeps a stable URL.
            // Everything it loads at runtime (nudge.js and the public assets)
            // goes under /v1/<asset version>/ so it can be cached as immutable.
            // The base build also copies the public assets to /v1/assets/ for
            // anything that still links to the unversioned paths.
            outDir: target === 'nudge' ? `${majorVersionDir}/${assetVersion}` : majorVersionDir,
            rollupOptions: {
                output: {
                    manualChunks: () => `${outputFileName}.js`
                },
            },
        },
    }
})
