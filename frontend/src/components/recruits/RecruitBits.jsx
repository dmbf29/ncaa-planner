import { COMMITTED_STAGES, FIT_CUTOFF, letterScore } from "./recruitUtils";

export function Stars({ count }) {
  return (
    <span className="whitespace-nowrap tracking-tight text-warning" title={`${count} stars`} aria-label={`${count} stars`}>
      {"★".repeat(count)}
      <span className="text-textSecondary/25">{"★".repeat(Math.max(5 - count, 0))}</span>
    </span>
  );
}

// A school grade, green from FIT_CUTOFF up, amber for the C range, red below.
export function FitBadge({ letter, title }) {
  if (!letter) return null;
  const score = letterScore(letter);
  const tone =
    score >= letterScore(FIT_CUTOFF) ? "bg-success/10 text-success" : score >= letterScore("C-") ? "bg-warning/10 text-warning" : "bg-danger/10 text-danger";
  return (
    <span className={`inline-block min-w-[1.75rem] rounded px-1 text-center text-[11px] font-bold leading-4 tabular-nums ${tone}`} title={title}>
      {letter}
    </span>
  );
}

const pill = "inline-block max-w-full truncate whitespace-nowrap rounded-full px-2 py-0.5 text-xs font-semibold";

// Where the recruit stands: "Signed · Team" (your teams in bold), "Hard commit · Team", or his recruiting stage
// ("Open", "Top 5", "Battle").
export function StatusBadge({ recruit }) {
  if (recruit.signedWith) {
    return <span className={`${pill} bg-success/10 text-success ${recruit.signedByUser ? "font-bold" : ""}`}>Signed · {recruit.signedWith}</span>;
  }
  const status = recruit.status;
  if (!status) return <span className={`${pill} bg-border/40 text-textSecondary`}>Unknown</span>;
  if (COMMITTED_STAGES.has(status.stage)) {
    return (
      <span className={`${pill} bg-warning/10 text-warning`}>
        {status.label}
        {status.school ? ` · ${status.school}` : ""}
      </span>
    );
  }
  return <span className={`${pill} bg-border/40 text-textPrimary dark:bg-white/10 dark:text-white`}>{status.label}</span>;
}

export function WatchStar({ watched, onToggle }) {
  return (
    <button
      type="button"
      onClick={onToggle}
      title={watched ? "Remove from watchlist" : "Add to watchlist"}
      aria-pressed={watched}
      className={`text-lg leading-none ${watched ? "text-warning" : "text-textSecondary/40 hover:text-warning"}`}
    >
      {watched ? "★" : "☆"}
    </button>
  );
}
