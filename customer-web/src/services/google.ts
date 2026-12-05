/**
 * Google sign-in → POST /auth/google/ → our JWT pair.
 *
 * Two front doors, one backend contract:
 *
 * 1. **Firebase** (`VITE_FIREBASE_*` present) — a popup (or redirect) returns a
 *    Google ID token via the Google provider, which we exchange for our tokens.
 * 2. **Google Identity Services** (`VITE_GOOGLE_CLIENT_ID` present) — Google's
 *    own rendered button, same exchange.
 *
 * Firebase wins when both are configured. Either way the token is a Google ID
 * token, never a Firebase ID token: the Django endpoint verifies `aud` against
 * the OAuth client IDs it knows, and a Firebase token would fail that check.
 *
 * When neither is configured `isGoogleConfigured()` is false and callers hide
 * the button — never a crash, never a dead button.
 */
import { api, type LoginResponse } from "./api";
import {
  firebaseErrorCode,
  firebaseErrorMessage,
  googleIdTokenFromRedirect,
  googleIdTokenViaPopup,
  isFirebaseConfigured,
  startGoogleRedirect,
} from "./firebase";

interface GsiCredentialResponse {
  credential?: string;
}

interface GsiAccounts {
  id: {
    initialize(options: {
      client_id: string;
      callback: (response: GsiCredentialResponse) => void;
    }): void;
    renderButton(
      element: HTMLElement,
      options?: {
        type?: string;
        theme?: string;
        size?: string;
        text?: string;
        shape?: string;
        width?: number;
      },
    ): void;
  };
}

declare global {
  interface Window {
    google?: { accounts?: GsiAccounts };
  }
}

export function googleClientId(): string | null {
  const id = import.meta.env.VITE_GOOGLE_CLIENT_ID as string | undefined;
  return id && id.length > 0 ? id : null;
}

export type GoogleMode = "firebase" | "gis" | null;

/** Which Google front door this build should use, if any. */
export function googleMode(): GoogleMode {
  if (isFirebaseConfigured()) return "firebase";
  if (googleClientId()) return "gis";
  return null;
}

export function isGoogleConfigured(): boolean {
  return googleMode() !== null;
}

/** Thrown after handing off to a full-page redirect: stop, do not toast. */
export class RedirectStartedError extends Error {
  constructor() {
    super("Redirecting to Google…");
    this.name = "RedirectStartedError";
  }
}

let scriptPromise: Promise<void> | null = null;

function ensureGsiScript(): Promise<void> {
  if (typeof window === "undefined") return Promise.reject(new Error("No window."));
  if (window.google?.accounts?.id) return Promise.resolve();
  if (!scriptPromise) {
    scriptPromise = new Promise<void>((resolve, reject) => {
      const script = document.createElement("script");
      script.src = "https://accounts.google.com/gsi/client";
      script.async = true;
      script.defer = true;
      script.onload = () => resolve();
      script.onerror = () =>
        reject(new Error("Could not load Google sign-in. Check your connection."));
      document.head.appendChild(script);
    });
  }
  return scriptPromise;
}

/**
 * GIS only: render the official Google button into `element`. Resolves with
 * the Google ID token on success; never resolves when the user closes the popup.
 */
export async function renderGoogleButton(
  element: HTMLElement,
  onToken: (idToken: string) => void,
  width = 320,
): Promise<void> {
  const clientId = googleClientId();
  if (!clientId) throw new Error("Google login is not configured.");
  await ensureGsiScript();
  const accounts = window.google?.accounts;
  if (!accounts) throw new Error("Could not load Google sign-in. Check your connection.");
  accounts.id.initialize({
    client_id: clientId,
    callback: (response) => {
      if (response.credential) onToken(response.credential);
    },
  });
  accounts.id.renderButton(element, {
    type: "standard",
    theme: "outline",
    size: "large",
    text: "continue_with",
    shape: "pill",
    width,
  });
}

/** Exchange a Google ID token for our access+refresh pair. */
export async function loginWithGoogle(idToken: string): Promise<LoginResponse> {
  return api<LoginResponse>("/auth/google/", {
    method: "POST",
    body: { id_token: idToken },
  });
}

/**
 * Firebase only: popup sign-in, falling back to a full-page redirect when the
 * browser blocks popups. Throws `RedirectStartedError` when it has navigated.
 */
export async function signInWithGoogle(): Promise<LoginResponse> {
  try {
    return await loginWithGoogle(await googleIdTokenViaPopup());
  } catch (error) {
    const code = firebaseErrorCode(error);
    // API errors (ApiError) carry no Firebase code: let them through untouched.
    if (!code) throw error;
    if (code === "auth/popup-blocked" || code === "auth/operation-not-supported-in-this-environment") {
      await startGoogleRedirect();
      throw new RedirectStartedError();
    }
    throw new Error(firebaseErrorMessage(error));
  }
}

/**
 * Firebase only: finish a redirect sign-in; null when nothing is pending.
 * Memoised so React StrictMode's double-mount cannot exchange twice.
 */
let redirectPromise: Promise<LoginResponse | null> | null = null;

export function completeGoogleRedirect(): Promise<LoginResponse | null> {
  if (!isFirebaseConfigured()) return Promise.resolve(null);
  if (!redirectPromise) {
    redirectPromise = googleIdTokenFromRedirect()
      .then((token) => (token ? loginWithGoogle(token) : null))
      .catch((error) => {
        // Let a retry happen instead of caching a failed exchange forever.
        redirectPromise = null;
        throw error;
      });
  }
  return redirectPromise;
}
