"use client";
import { cn } from "@chitchat/ui";

/**
 * Hover/focus tooltip. Wrap any control: <Tip label="Mute"><button …/></Tip>.
 * Pure CSS, so it also works inside the picture-in-picture window.
 */
export function Tip({ label, side = "top", className, children }: {
  label: string;
  side?: "top" | "bottom" | "left" | "right";
  className?: string;
  children: React.ReactNode;
}) {
  return (
    <span className={cn("group/tip relative inline-flex", className)}>
      {children}
      <span
        role="tooltip"
        className={cn(
          "pointer-events-none absolute z-50 whitespace-nowrap rounded-lg bg-night/95 px-2.5 py-1 text-[11px] font-medium text-white opacity-0 shadow-lg ring-1 ring-white/10 transition duration-150",
          "group-hover/tip:opacity-100 group-has-[:focus-visible]/tip:opacity-100",
          side === "top" && "bottom-full left-1/2 mb-2 -translate-x-1/2 translate-y-1 group-hover/tip:translate-y-0",
          side === "bottom" && "left-1/2 top-full mt-2 -translate-x-1/2 -translate-y-1 group-hover/tip:translate-y-0",
          side === "right" && "left-full top-1/2 ml-2.5 -translate-y-1/2 -translate-x-1 group-hover/tip:translate-x-0",
          side === "left" && "right-full top-1/2 mr-2.5 -translate-y-1/2 translate-x-1 group-hover/tip:translate-x-0",
        )}
      >
        {label}
      </span>
    </span>
  );
}
