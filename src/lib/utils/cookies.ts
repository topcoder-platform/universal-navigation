import { TC_DOMAIN } from "lib/config";

export const getCookieValue = (name: string) => {
  const cookie = document.cookie.split(';').find((c) => c.trim().startsWith(name + '='));
  if (!cookie) {
    return;
  }

  try {
    return JSON.parse(cookie.split('=')[1]);
  } catch {}
}

export const checkCookie = (cookieName: string, value?: any) => {
  const cookie = value ? `${cookieName}=${JSON.stringify(value)}` : cookieName;
  if (document.cookie.indexOf(cookie) > -1) {
    return true;
  }
}

/**
 * Writes a short-lived UI-state cookie shared across Topcoder subdomains.
 * These cookies only remember which nudges were shown, so scripts must read them
 * (HttpOnly is not possible from document.cookie). They are marked SameSite=Lax so
 * they are not sent on cross-site subrequests, and Secure on HTTPS pages so they
 * never travel over plain HTTP (local HTTP development keeps working).
 */
export const setCookie = (cookieName: string, value: any, duration: number, unit = 24 * 60 * 60 * 1000) => {
  const d = new Date(Date.now() + (duration * unit));
  d.setHours(0, 0, 0, 0);

  const expires = `expires=${d.toUTCString()}`;
  const secure = window.location.protocol === 'https:' ? ';Secure' : '';
  document.cookie = `${cookieName}=${JSON.stringify(value)};${expires};domain=.${TC_DOMAIN};path=/;SameSite=Lax${secure}`;
}
