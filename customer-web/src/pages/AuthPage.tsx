import { useEffect, useRef, useState } from "react";
import { useAuth } from "../context/AuthContext";
import { useToast } from "../context/ToastContext";
import { navigate, href } from "../hooks/useHashRoute";
import {
  errText,
  fieldErrors,
  login,
  register,
  resendOtp,
  verifyOtp,
  type LoginResponse,
} from "../services/api";
import {
  completeGoogleRedirect,
  googleMode,
  isGoogleConfigured,
  loginWithGoogle,
  RedirectStartedError,
  renderGoogleButton,
  signInWithGoogle,
} from "../services/google";
import { Icon } from "../components/icons";
import { takeReturnTo } from "../utils/returnTo";

type Mode = "login" | "register" | "otp";

type RoleChoice = "CUSTOMER" | "MERCHANT" | "DELIVERY_AGENT";

/** Password field with a show/hide control (eye icons, not text links). */
function PasswordInput({
  value,
  onChange,
  placeholder,
  minLength,
}: {
  value: string;
  onChange: (v: string) => void;
  placeholder?: string;
  minLength?: number;
}) {
  const [show, setShow] = useState(false);
  return (
    <div className="field-input-wrap">
      <input
        type={show ? "text" : "password"}
        required
        minLength={minLength}
        value={value}
        onChange={(e) => onChange(e.target.value)}
        placeholder={placeholder}
      />
      <button
        type="button"
        className="field-trail"
        onClick={() => setShow((s) => !s)}
        aria-label={show ? "Hide password" : "Show password"}
        aria-pressed={show}
      >
        <Icon name={show ? "eyeOff" : "eye"} size={17} />
      </button>
    </div>
  );
}

function GoogleSignInButton({ disabled }: { disabled: boolean }) {
  const { signIn } = useAuth();
  const toast = useToast();
  const [failed, setFailed] = useState(false);
  const [busy, setBusy] = useState(false);
  const boxRef = useRef<HTMLDivElement | null>(null);
  const mode = googleMode();

  const finishLogin = (res: LoginResponse) => {
    signIn({ access: res.access, refresh: res.refresh }, res.user);
    toast.push(`Welcome, ${res.user.first_name || res.user.email}`);
    navigate(takeReturnTo() ?? "home", { replace: true });
  };

  // Firebase: pick up a redirect sign-in that just returned to this page.
  useEffect(() => {
    if (mode !== "firebase") return;
    let live = true;
    completeGoogleRedirect()
      .then((res) => {
        if (live && res) finishLogin(res);
      })
      .catch((err) => {
        if (live) toast.push(errText(err, "Google sign-in failed."), "err");
      });
    return () => {
      live = false;
    };
    // finishLogin is recreated per render; the effect only depends on the mode.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [mode]);

  // GIS: Google renders its own official button into the slot.
  useEffect(() => {
    if (mode !== "gis" || !boxRef.current) return;
    let live = true;
    const slot = boxRef.current;
    // Fit the fixed-width GIS button to narrow cards (prevents overflow).
    const width = Math.max(200, Math.min(320, slot.clientWidth || 320));
    renderGoogleButton(
      slot,
      (token) => {
        if (!live) return;
        loginWithGoogle(token)
          .then(finishLogin)
          .catch((err) => {
            toast.push(errText(err, "Google sign-in failed."), "err");
          });
      },
      width,
    ).catch(() => {
      if (live) setFailed(true);
    });
    return () => {
      live = false;
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [mode, signIn, toast]);

  const startFirebase = async () => {
    setBusy(true);
    try {
      finishLogin(await signInWithGoogle());
    } catch (err) {
      // Redirect fallback already navigated the page; stay quiet.
      if (err instanceof RedirectStartedError) return;
      toast.push(errText(err, "Google sign-in failed."), "err");
    } finally {
      setBusy(false);
    }
  };

  if (mode === null || failed) return null;

  if (mode === "firebase") {
    return (
      <button
        type="button"
        className="btn btn-google btn-block"
        onClick={startFirebase}
        disabled={disabled || busy}
      >
        <Icon name="google" size={18} />
        {busy ? "Connecting to Google…" : "Continue with Google"}
      </button>
    );
  }

  return (
    <div style={{ opacity: disabled ? 0.6 : 1, pointerEvents: disabled ? "none" : "auto" }}>
      <div ref={boxRef} style={{ display: "flex", justifyContent: "center" }} />
    </div>
  );
}

export function AuthPage() {
  const [mode, setMode] = useState<Mode>("login");
  const { signIn } = useAuth();
  const toast = useToast();

  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [firstName, setFirstName] = useState("");
  const [lastName, setLastName] = useState("");
  const [phone, setPhone] = useState("");
  const [code, setCode] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [info, setInfo] = useState<string | null>(null);
  const [role, setRole] = useState<RoleChoice>("CUSTOMER");

  const finishLogin = (res: LoginResponse) => {
    signIn({ access: res.access, refresh: res.refresh }, res.user);
    toast.push(`Welcome back, ${res.user.first_name || res.user.email}`);
    navigate(takeReturnTo() ?? "home", { replace: true });
  };

  const submitLogin = async (e: React.FormEvent) => {
    e.preventDefault();
    setBusy(true);
    setError(null);
    try {
      finishLogin(await login(email, password));
    } catch (err) {
      setError(fieldErrors(err));
    } finally {
      setBusy(false);
    }
  };

  const submitRegister = async (e: React.FormEvent) => {
    e.preventDefault();
    setBusy(true);
    setError(null);
    try {
      await register({
        email,
        password,
        first_name: firstName || undefined,
        last_name: lastName || undefined,
        phone: phone || undefined,
        role,
      });
      // No OTP gate: accounts work immediately. Sign straight in; if that
      // ever fails, fall back to the classic verify/login path.
      try {
        finishLogin(await login(email, password));
      } catch {
        setInfo("Account created — sign in to continue.");
        setMode("login");
      }
    } catch (err) {
      setError(fieldErrors(err));
    } finally {
      setBusy(false);
    }
  };

  const submitOtp = async (e: React.FormEvent) => {
    e.preventDefault();
    setBusy(true);
    setError(null);
    try {
      const res = await verifyOtp(email, code);
      toast.push(res.message);
      setMode("login");
      setInfo("Email verified — sign in to continue.");
    } catch (err) {
      setError(fieldErrors(err));
    } finally {
      setBusy(false);
    }
  };

  const doResend = async () => {
    setBusy(true);
    setError(null);
    try {
      const res = await resendOtp(email);
      toast.push(res.message, "info");
      setInfo(res.message);
    } catch (err) {
      setError(fieldErrors(err));
    } finally {
      setBusy(false);
    }
  };

  return (
    <div className="auth-wrap">
      <div className="auth-card">
        <a className="auth-home" href={href("home")}>
          <Icon name="arrowLeft" size={14} /> Back to home
        </a>
        <div className="mode-tabs">
          <button className={mode === "login" ? "active" : ""} onClick={() => { setMode("login"); setError(null); }} type="button">
            Sign in
          </button>
          <button className={mode === "register" ? "active" : ""} onClick={() => { setMode("register"); setError(null); }} type="button">
            Create account
          </button>
        </div>

        {error ? <div className="error-box">{error}</div> : null}
        {info ? <div className="ok-box">{info}</div> : null}

        {mode === "login" && (
          <form onSubmit={submitLogin}>
            <h1>Welcome back</h1>
            <p className="sub">Sign in to shop, track orders and manage your cart.</p>
            <div className="field">
              <label>Email</label>
              <input type="email" required value={email} onChange={(e) => setEmail(e.target.value)} placeholder="you@example.com" />
            </div>
            <div className="field">
              <label>Password</label>
              <PasswordInput value={password} onChange={setPassword} placeholder="••••••••" />
            </div>
            <button className="btn btn-block" disabled={busy} type="submit">
              {busy ? "Signing in…" : "Sign in"}
            </button>
            <p className="auth-alt">
              New here?{" "}
              <span className="link" onClick={() => setMode("register")}>Create an account</span>
            </p>
            {isGoogleConfigured() && (
              <>
                <p className="auth-alt">or continue with</p>
                <GoogleSignInButton disabled={busy} />
              </>
            )}
          </form>
        )}

        {mode === "register" && (
          <form onSubmit={submitRegister}>
            <h1>Create your account</h1>
            <p className="sub">You're signed in right away — no codes, no waiting.</p>
            <div className="form-grid">
              <div className="field">
                <label>First name</label>
                <input value={firstName} onChange={(e) => setFirstName(e.target.value)} placeholder="Riya" />
              </div>
              <div className="field">
                <label>Last name</label>
                <input value={lastName} onChange={(e) => setLastName(e.target.value)} placeholder="Sharma" />
              </div>
              <div className="field full">
                <label>I am joining as</label>
                <select value={role} onChange={(e) => setRole(e.target.value as RoleChoice)}>
                  <option value="CUSTOMER">Customer — shop and order</option>
                  <option value="MERCHANT">Merchant — sell on EasyGet</option>
                  <option value="DELIVERY_AGENT">Delivery partner — fulfill orders</option>
                </select>
              </div>
              <div className="field full">
                <label>Email</label>
                <input type="email" required value={email} onChange={(e) => setEmail(e.target.value)} placeholder="you@example.com" />
              </div>
              <div className="field full">
                <label>Phone (optional)</label>
                <input value={phone} onChange={(e) => setPhone(e.target.value)} placeholder="+91 98765 43210" />
              </div>
              <div className="field full">
                <label>Password</label>
                <PasswordInput value={password} onChange={setPassword} minLength={10} placeholder="At least 10 characters" />
              </div>
            </div>
            <button className="btn btn-block" disabled={busy} type="submit">
              {busy ? "Creating…" : "Create account"}
            </button>
            <p className="auth-alt">
              Already registered? <span className="link" onClick={() => setMode("login")}>Sign in</span>
            </p>
            {isGoogleConfigured() && (
              <>
                <p className="auth-alt">or continue with</p>
                <GoogleSignInButton disabled={busy} />
              </>
            )}
          </form>
        )}

        {mode === "otp" && (
          <form onSubmit={submitOtp}>
            <h1>Verify your email</h1>
            <p className="sub">
              Enter the 6-digit code we emailed to <b>{email || "your address"}</b>.
            </p>
            <div className="field">
              <label>OTP code</label>
              <input
                className="otp-input"
                inputMode="numeric"
                pattern="\d{6}"
                maxLength={6}
                required
                value={code}
                onChange={(e) => setCode(e.target.value.replace(/\D/g, ""))}
                placeholder="••••••"
              />
            </div>
            <button className="btn btn-block" disabled={busy || code.length !== 6} type="submit">
              {busy ? "Verifying…" : "Verify email"}
            </button>
            <p className="auth-alt">
              Didn't get it? <span className="link" onClick={doResend}>Resend code</span> ·{" "}
              <span className="link" onClick={() => setMode("login")}>Back to sign in</span>
            </p>
          </form>
        )}
      </div>
    </div>
  );
}
