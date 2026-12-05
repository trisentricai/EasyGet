/**
 * Firebase Web SDK — Google sign-in only.
 *
 * Firebase is used purely as the OAuth front door. The popup returns a
 * **Google ID token** (`aud` = our OAuth client ID), which the Django API
 * already verifies at POST /api/v1/auth/google/. A Firebase ID token
 * (`user.getIdToken()`, `aud` = the Firebase project) is a different token
 * and is rejected by that endpoint, so it is deliberately never used here.
 *
 * All values come from Vite env (`VITE_FIREBASE_*`). When they are absent
 * `isFirebaseConfigured()` is false and the app falls back to the plain
 * Google Identity Services button in `services/google.ts`.
 */
import {
  getApp,
  getApps,
  initializeApp,
  type FirebaseApp,
  type FirebaseOptions,
} from "firebase/app";
import {
  browserLocalPersistence,
  getAuth,
  getRedirectResult,
  GoogleAuthProvider,
  setPersistence,
  signInWithPopup,
  signInWithRedirect,
  type Auth,
  type UserCredential,
} from "firebase/auth";

const config: FirebaseOptions = {
  apiKey: import.meta.env.VITE_FIREBASE_API_KEY,
  authDomain: import.meta.env.VITE_FIREBASE_AUTH_DOMAIN,
  projectId: import.meta.env.VITE_FIREBASE_PROJECT_ID,
  storageBucket: import.meta.env.VITE_FIREBASE_STORAGE_BUCKET,
  messagingSenderId: import.meta.env.VITE_FIREBASE_MESSAGING_SENDER_ID,
  appId: import.meta.env.VITE_FIREBASE_APP_ID,
};

export function isFirebaseConfigured(): boolean {
  return Boolean(config.apiKey && config.authDomain && config.projectId && config.appId);
}

let cachedAuth: Auth | null = null;

function firebaseAuth(): Auth {
  if (!isFirebaseConfigured()) throw new Error("Google sign-in is not configured.");
  if (!cachedAuth) {
    const app: FirebaseApp = getApps().length ? getApp() : initializeApp(config);
    cachedAuth = getAuth(app);
  }
  return cachedAuth;
}

function googleProvider(): GoogleAuthProvider {
  const provider = new GoogleAuthProvider();
  // Shared browsers otherwise silently reuse whoever signed in last.
  provider.setCustomParameters({ prompt: "select_account" });
  return provider;
}

/** The Google ID token for a completed sign-in (never the Firebase token). */
function googleIdToken(credential: UserCredential): string {
  const token = GoogleAuthProvider.credentialFromResult(credential)?.idToken;
  if (!token) throw new Error("Google did not return an ID token. Please try again.");
  return token;
}

export async function googleIdTokenViaPopup(): Promise<string> {
  const auth = firebaseAuth();
  await setPersistence(auth, browserLocalPersistence);
  return googleIdToken(await signInWithPopup(auth, googleProvider()));
}

export async function startGoogleRedirect(): Promise<void> {
  const auth = firebaseAuth();
  await setPersistence(auth, browserLocalPersistence);
  await signInWithRedirect(auth, googleProvider());
}

/** Resolves with a token when the browser returns from a redirect sign-in. */
export async function googleIdTokenFromRedirect(): Promise<string | null> {
  const auth = firebaseAuth();
  await setPersistence(auth, browserLocalPersistence);
  const result = await getRedirectResult(auth);
  return result ? googleIdToken(result) : null;
}

export function firebaseErrorCode(error: unknown): string | null {
  if (typeof error === "object" && error !== null && "code" in error) {
    const code = (error as { code?: unknown }).code;
    return typeof code === "string" ? code : null;
  }
  return null;
}

/** Firebase error codes rendered as sentences a shopper can act on. */
export function firebaseErrorMessage(error: unknown): string {
  switch (firebaseErrorCode(error)) {
    case "auth/popup-closed-by-user":
    case "auth/cancelled-popup-request":
      return "Sign-in was cancelled.";
    case "auth/popup-blocked":
    case "auth/operation-not-supported-in-this-environment":
      return "Your browser blocked the sign-in window.";
    case "auth/unauthorized-domain":
      return "This domain is not authorised for Google sign-in yet.";
    case "auth/operation-not-allowed":
      return "Google sign-in is not enabled for this Firebase project.";
    case "auth/network-request-failed":
      return "Network error during sign-in. Check your connection.";
    default:
      return error instanceof Error ? error.message : "Google sign-in failed.";
  }
}
