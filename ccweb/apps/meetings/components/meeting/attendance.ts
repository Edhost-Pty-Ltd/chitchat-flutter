"use client";
// Attendance for the host's Insights: my own row in meetings/{id}/attendance.
// Joined (and each rejoin), a heartbeat every 30 s with the time in the
// meeting, connection drops that reconnected, and leaving.
import { useEffect, useRef } from "react";
import {
  attendanceHeartbeat, attendanceInterrupted, attendanceJoined, attendanceLeft, type Participant,
} from "@chitchat/meetings";

const BEAT_MS = 30_000;

export function useAttendanceTracker(meetingId: string, me: Participant | null, connected: boolean) {
  const last = useRef<number | null>(null);
  const uid = me?.state === "admitted" ? me.uid : null;
  const meRef = useRef(me);
  meRef.current = me;

  useEffect(() => {
    if (!uid || !connected) return;
    const self = meRef.current;
    if (!self) return;
    last.current = Date.now();
    void attendanceJoined(meetingId, self).catch(() => undefined);
    const beat = () => {
      const now = Date.now();
      const since = last.current ?? now;
      last.current = now;
      void attendanceHeartbeat(meetingId, uid, Math.min(now - since, BEAT_MS * 3)).catch(() => undefined);
    };
    const t = setInterval(beat, BEAT_MS);
    const onHide = () => {
      if (document.visibilityState === "hidden") beat();
    };
    document.addEventListener("visibilitychange", onHide);
    return () => {
      clearInterval(t);
      document.removeEventListener("visibilitychange", onHide);
      const since = last.current ?? Date.now();
      last.current = null;
      void attendanceLeft(meetingId, uid, Math.min(Date.now() - since, BEAT_MS * 3)).catch(() => undefined);
    };
  }, [meetingId, uid, connected]);

  /** Call when the connection dropped and came back. */
  return {
    interrupted: () => {
      if (uid) void attendanceInterrupted(meetingId, uid).catch(() => undefined);
    },
  };
}
