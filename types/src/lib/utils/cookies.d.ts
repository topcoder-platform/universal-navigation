export declare const getCookieValue: (name: string) => any;
export declare const checkCookie: (cookieName: string, value?: any) => true | undefined;
/**
 * Writes a short-lived UI-state cookie shared across Topcoder subdomains.
 * These cookies only remember which nudges were shown, so scripts must read them
 * (HttpOnly is not possible from document.cookie). They are marked SameSite=Lax so
 * they are not sent on cross-site subrequests, and Secure on HTTPS pages so they
 * never travel over plain HTTP (local HTTP development keeps working).
 */
export declare const setCookie: (cookieName: string, value: any, duration: number, unit?: number) => void;
