import { FitBadge } from "./RecruitBits";
import { STRONG_INFLUENCE } from "./recruitUtils";

// A recruit's top 5 schools as influence bars, highest first, user teams in orange. Every recruit's bars share one
// scale (`scaleMax`, the biggest influence in the pool), so a token 40 looks small next to a real 300 instead of every
// leader filling the bar; the faint tick marks STRONG_INFLUENCE. The letter column is each school's grade on the
// recruit's dealbreaker. With `gradeColumn` (any recruit in the list is graded) it keeps its width on every row, empty
// when this recruit's dealbreaker isn't graded, so the bars line up from row to row.
export default function InterestBars({ schools, scaleMax, basis, gradeColumn = false }) {
  if (!schools?.length) return <p className="text-xs text-textSecondary">No schools on his list yet.</p>;
  const max = Math.max(scaleMax || 0, ...schools.map((school) => school.influence), 1);
  const showFit = gradeColumn || schools.some((school) => school.fit);
  const tick = (STRONG_INFLUENCE / max) * 100;

  return (
    <div className={`grid items-center gap-x-2 gap-y-[3px] text-xs leading-4 ${showFit ? "grid-cols-[minmax(0,8.5rem)_minmax(3rem,1fr)_minmax(1.75rem,auto)_1.75rem]" : "grid-cols-[minmax(0,8.5rem)_minmax(3rem,1fr)_minmax(1.75rem,auto)]"}`}>
      {schools.map((school, index) => {
        const quiet = school.influence <= 0;
        const lead = index === 0 && !quiet;
        return (
          <div key={school.name} className="contents">
            <span
              className={`truncate ${school.coached ? "font-bold text-burnt" : quiet ? "text-textSecondary" : "text-textPrimary dark:text-white"} ${lead && !school.coached ? "font-semibold" : ""}`}
              title={school.name}
            >
              {school.name}
            </span>
            <span className="relative h-1.5 rounded-full bg-border/50 dark:bg-darkborder" title={`${school.influence} influence`}>
              <span
                className={`absolute inset-y-0 left-0 rounded-full ${school.coached ? "bg-burnt" : lead ? "bg-olive" : "bg-olive/50"}`}
                style={{ width: `${Math.min((school.influence / max) * 100, 100)}%` }}
              />
              {tick < 100 && <span className="absolute -inset-y-0.5 w-px bg-textSecondary/40" style={{ left: `${tick}%` }} aria-hidden="true" />}
            </span>
            <span className="whitespace-nowrap text-right tabular-nums text-textSecondary">
              {school.influence}
              {school.gain > 0 && school.gain !== school.influence && <span className="ml-1 text-success">+{school.gain}</span>}
            </span>
            {showFit && (
              <span className="text-right">
                <FitBadge letter={school.fit} title={school.fit ? `${school.name}: ${school.fit} on ${basis}` : undefined} />
              </span>
            )}
          </div>
        );
      })}
    </div>
  );
}
