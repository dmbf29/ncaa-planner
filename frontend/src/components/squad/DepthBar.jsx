import { clsx } from "clsx";
import { CLASS_TONES, baseClass, isLeaving } from "../../lib/squadPlayers";

// One segment per depth-chart slot. "now" shows who holds each slot (leavers hatched);
// "next" drops the leavers and fills open slots with commits.
export function depthSegments(summary, lens = "now") {
  const segs = [];
  if (lens === "next") {
    summary.depth.filter((p) => !isLeaving(p)).forEach((p) => segs.push({ kind: "player", cls: baseClass(p) }));
    summary.commits.forEach((p) => segs.push({ kind: "commit", player: p }));
  } else {
    summary.depth.forEach((p) => segs.push({ kind: "player", cls: baseClass(p), leaving: isLeaving(p) }));
  }
  while (segs.length < summary.slotCount) segs.push({ kind: "empty" });
  return segs.slice(0, Math.max(summary.slotCount, segs.length));
}

const HATCH =
  "repeating-linear-gradient(135deg, rgba(255,255,255,0.55) 0 2px, transparent 2px 5px)";

function DepthBar({ summary, lens = "now", dark = false, className = "h-2" }) {
  const segs = depthSegments(summary, lens);
  if (!segs.length) return null;
  return (
    <div className={clsx("flex gap-[3px]", className)}>
      {segs.map((seg, i) => {
        if (seg.kind === "empty") {
          return (
            <span
              key={i}
              className={clsx(
                "h-full flex-1 rounded-sm border border-dashed",
                dark ? "border-white/30" : "border-charcoal/30",
              )}
              title="Open slot"
            />
          );
        }
        if (seg.kind === "commit") {
          return (
            <span
              key={i}
              className="h-full flex-1 rounded-sm bg-[#65A30D] ring-1 ring-inset ring-white/40"
              title="Incoming commit"
            />
          );
        }
        const hex = CLASS_TONES[seg.cls]?.hex || "#6B6B6B";
        return (
          <span
            key={i}
            className={clsx("h-full flex-1 rounded-sm", seg.leaving && "opacity-60")}
            style={{ backgroundColor: hex, backgroundImage: seg.leaving ? HATCH : undefined }}
            title={seg.leaving ? `${seg.cls || "Player"} · leaving` : seg.cls || "Player"}
          />
        );
      })}
    </div>
  );
}

export default DepthBar;
