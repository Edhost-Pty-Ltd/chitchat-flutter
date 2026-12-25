"use client";
import { useCallback } from "react";
import { useRouter, useSearchParams } from "next/navigation";
import { Card, Logo } from "@chitchat/ui";
import { QrSignIn } from "./qr-signin";
import { safeNext } from "@/lib/safe-next";

export function SignIn() {
  const router = useRouter();
  const next = safeNext(useSearchParams().get("next"));
  const done = useCallback(() => router.replace(next), [router, next]);
  return (
    <div className="flex min-h-dvh items-center justify-center p-6">
      <Card className="w-full max-w-3xl p-8 sm:p-10">
        <Logo size={40} />
        <h1 className="mt-6 text-2xl font-semibold text-white">Sign in with your phone</h1>
        <p className="mb-8 mt-2 text-sm text-muted">Use the ChitChat or ChitChat Business app on your phone to scan this code.</p>
        <QrSignIn onSignedIn={done} />
      </Card>
    </div>
  );
}
