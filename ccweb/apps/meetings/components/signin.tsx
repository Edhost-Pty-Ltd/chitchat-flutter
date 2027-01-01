"use client";
import { useCallback, useState } from "react";
import { useRouter, useSearchParams } from "next/navigation";
import { Card, Logo } from "@chitchat/ui";
import { requestOtp, verifyOtp, type OtpChallenge } from "@chitchat/auth";
import { errorMessage } from "@chitchat/firebase";
import { safeNext } from "@/lib/safe-next";

type Phase = "phone" | "code";

export function SignIn() {
  const router = useRouter();
  const next = safeNext(useSearchParams().get("next"));
  const [phase, setPhase] = useState<Phase>("phone");
  const [phone, setPhone] = useState("");
  const [challenge, setChallenge] = useState<OtpChallenge | null>(null);
  const [code, setCode] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [secondsLeft, setSecondsLeft] = useState(0);

  const startTimer = useCallback((seconds: number) => {
    setSecondsLeft(seconds);
    const id = setInterval(() => {
      setSecondsLeft((s) => {
        if (s <= 1) { clearInterval(id); return 0; }
        return s - 1;
      });
    }, 1000);
  }, []);

  const sendCode = async (e: React.FormEvent) => {
    e.preventDefault();
    if (busy) return;
    setBusy(true);
    setError(null);
    try {
      const ch = await requestOtp(phone.trim());
      setChallenge(ch);
      setPhase("code");
      startTimer(ch.resendAfterSeconds);
    } catch (err) {
      setError(errorMessage(err, "Could not send the code. Check the number and try again."));
    } finally {
      setBusy(false);
    }
  };

  const submitCode = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!challenge || busy) return;
    setBusy(true);
    setError(null);
    try {
      await verifyOtp(challenge, code.trim());
      router.replace(next);
    } catch (err) {
      setError(errorMessage(err, "Incorrect code. Please try again."));
      setCode("");
    } finally {
      setBusy(false);
    }
  };

  const resend = async () => {
    if (!challenge || busy || secondsLeft > 0) return;
    setBusy(true);
    setError(null);
    try {
      const ch = await requestOtp(challenge.phone);
      setChallenge(ch);
      startTimer(ch.resendAfterSeconds);
    } catch (err) {
      setError(errorMessage(err));
    } finally {
      setBusy(false);
    }
  };

  const field = "w-full rounded-2xl bg-ink-800 px-4 py-3 text-sm text-fg ring-1 ring-fg/10 placeholder:text-muted focus:outline-none focus:ring-accent";

  return (
    <div className="flex min-h-dvh items-center justify-center p-6">
      <Card className="w-full max-w-sm p-8 sm:p-10">
        <Logo size={40} />

        {phase === "phone" ? (
          <>
            <h1 className="mt-6 text-2xl font-semibold text-fg">Sign in</h1>
            <p className="mb-8 mt-2 text-sm text-muted">
              Enter your ChitChat phone number. We&apos;ll send a 6-digit code to your ChitChat app.
            </p>
            <form onSubmit={sendCode} className="space-y-4">
              <div>
                <label htmlFor="phone" className="mb-1.5 block text-xs text-muted">Phone number</label>
                <input
                  id="phone"
                  type="tel"
                  className={field}
                  placeholder="+27 XX XXX XXXX"
                  value={phone}
                  onChange={(e) => setPhone(e.target.value)}
                  autoComplete="tel"
                  required
                  autoFocus
                />
              </div>
              {error && <p className="text-sm text-danger" role="alert">{error}</p>}
              <button
                type="submit"
                disabled={busy || !phone.trim()}
                className="w-full rounded-2xl bg-accent py-3 text-sm font-semibold text-white transition hover:bg-accent-400 disabled:opacity-50"
              >
                {busy ? "Sending…" : "Send code to ChitChat app"}
              </button>
            </form>
          </>
        ) : (
          <>
            <h1 className="mt-6 text-2xl font-semibold text-fg">Enter the code</h1>
            <p className="mb-8 mt-2 text-sm text-muted">
              A 6-digit code was sent to your ChitChat app on{" "}
              <span className="font-semibold text-fg">{challenge?.phone}</span>.
              Check your notifications — it expires in 5 minutes.
            </p>
            <form onSubmit={submitCode} className="space-y-4">
              <div>
                <label htmlFor="code" className="mb-1.5 block text-xs text-muted">6-digit code</label>
                <input
                  id="code"
                  type="text"
                  inputMode="numeric"
                  pattern="\d{6}"
                  maxLength={6}
                  className={`${field} font-mono text-center text-2xl tracking-[0.5em]`}
                  placeholder="• • • • • •"
                  value={code}
                  onChange={(e) => setCode(e.target.value.replace(/\D/g, "").slice(0, 6))}
                  autoComplete="one-time-code"
                  required
                  autoFocus
                />
              </div>
              {error && <p className="text-sm text-danger" role="alert">{error}</p>}
              <button
                type="submit"
                disabled={busy || code.length !== 6}
                className="w-full rounded-2xl bg-accent py-3 text-sm font-semibold text-white transition hover:bg-accent-400 disabled:opacity-50"
              >
                {busy ? "Verifying…" : "Verify and sign in"}
              </button>
            </form>
            <div className="mt-4 flex items-center justify-between text-xs text-muted">
              <button
                type="button"
                onClick={() => { setPhase("phone"); setCode(""); setError(null); }}
                className="hover:text-fg"
              >
                ← Wrong number?
              </button>
              {secondsLeft > 0 ? (
                <span>Resend in {secondsLeft}s</span>
              ) : (
                <button type="button" onClick={() => void resend()} disabled={busy} className="hover:text-fg">
                  Resend code
                </button>
              )}
            </div>
          </>
        )}
      </Card>
    </div>
  );
}
