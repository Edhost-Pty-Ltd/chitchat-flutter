"use client";
// Browser QR sign-in: the ChitChat app on the phone scans and approves.
import { useCallback, useEffect, useRef, useState } from "react";
import { QRCodeSVG } from "qrcode.react";
import { Loader2, RefreshCw, Smartphone } from "lucide-react";
import { createLinkRequest, pollLinkRequest, type LinkRequest } from "@chitchat/auth";
import { errorMessage } from "@chitchat/firebase";
import { Button } from "@chitchat/ui";

type State =
  | { kind: "creating" }
  | { kind: "showing"; request: LinkRequest }
  | { kind: "signing-in" }
  | { kind: "expired" }
  | { kind: "error"; message: string };

export function QrSignIn({ onSignedIn }: { onSignedIn: () => void }) {
  const [state, setState] = useState<State>({ kind: "creating" });
  const [now, setNow] = useState(() => Date.now());
  const timer = useRef<ReturnType<typeof setTimeout> | null>(null);
  const active = useRef(true);

  const start = useCallback(async () => {
    setState({ kind: "creating" });
    try {
      const request = await createLinkRequest();
      if (active.current) setState({ kind: "showing", request });
    } catch (err) {
      if (active.current) setState({ kind: "error", message: errorMessage(err, "Could not create a sign-in code.") });
    }
  }, []);

  useEffect(() => {
    active.current = true;
    // eslint-disable-next-line react-hooks/set-state-in-effect -- starts the async request
    void start();
    return () => {
      active.current = false;
      if (timer.current) clearTimeout(timer.current);
    };
  }, [start]);

  // Poll every 2 s while the code is shown (same as the Flutter companion).
  useEffect(() => {
    if (state.kind !== "showing") return;
    const { request } = state;
    let stop = false;
    const tick = async () => {
      if (stop) return;
      setNow(Date.now());
      if (Date.now() > request.expiresAt) return setState({ kind: "expired" });
      try {
        const r = await pollLinkRequest(request.requestId);
        if (stop) return;
        if (r.state === "expired") return setState({ kind: "expired" });
        if (r.state === "signed-in") {
          setState({ kind: "signing-in" });
          return onSignedIn();
        }
      } catch (err) {
        const code = (err as { code?: string }).code;
        if (code === "functions/failed-precondition" || code === "functions/not-found") {
          return setState({ kind: "error", message: errorMessage(err) });
        }
        // Network blips: keep polling until the code expires.
      }
      timer.current = setTimeout(tick, 2000);
    };
    timer.current = setTimeout(tick, 2000);
    return () => {
      stop = true;
      if (timer.current) clearTimeout(timer.current);
    };
  }, [state, onSignedIn]);

  const secondsLeft = state.kind === "showing" ? Math.max(0, Math.round((state.request.expiresAt - now) / 1000)) : 0;

  return (
    <div className="grid items-center gap-10 md:grid-cols-[1fr_auto]">
      <ol className="space-y-4 text-sm text-mist">
        {[
          "Open ChitChat on your phone.",
          "Go to Settings → Linked devices → Link a device.",
          "Point your phone at this screen to scan the code.",
        ].map((step, i) => (
          <li key={step} className="flex gap-3">
            <span className="flex size-7 shrink-0 items-center justify-center rounded-full bg-accent/20 text-xs font-semibold text-accent-300">{i + 1}</span>
            <span className="pt-1">{step}</span>
          </li>
        ))}
        <li className="flex gap-3 pt-2 text-muted">
          <Smartphone className="size-5 shrink-0" aria-hidden />
          <span>Your phone approves the sign-in. Each code works once and expires after 10 minutes.</span>
        </li>
      </ol>

      <div className="mx-auto flex w-64 flex-col items-center gap-3">
        <div className="flex size-64 items-center justify-center rounded-3xl bg-white p-4 shadow-glow">
          {state.kind === "showing" ? (
            <QRCodeSVG value={state.request.qr} size={224} level="M" bgColor="#ffffff" fgColor="#0a2463" title="ChitChat sign-in code" />
          ) : state.kind === "creating" || state.kind === "signing-in" ? (
            <Loader2 className="size-10 animate-spin text-brand" aria-label="Loading" />
          ) : (
            <Button tone="primary" onClick={() => void start()}>
              <RefreshCw className="size-4" aria-hidden /> New code
            </Button>
          )}
        </div>
        <p className="min-h-5 text-center text-xs text-muted" role="status" aria-live="polite">
          {state.kind === "showing" && <>Or type <span className="font-mono text-white">{state.request.prettyCode}</span> · {Math.floor(secondsLeft / 60)}:{String(secondsLeft % 60).padStart(2, "0")}</>}
          {state.kind === "signing-in" && "Approved. Signing you in…"}
          {state.kind === "expired" && "This code expired."}
          {state.kind === "error" && <span className="text-danger">{state.message}</span>}
        </p>
      </div>
    </div>
  );
}
