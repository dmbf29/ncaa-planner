import { useState } from "react";
import { formatHeight } from "../../lib/height";
import InterestBars from "./InterestBars";
import RecruitDetail from "./RecruitDetail";
import { FitBadge, Stars, StatusBadge, WatchStar } from "./RecruitBits";
import { isJuco } from "./recruitUtils";

const inputClass =
  "w-full rounded-md border border-border bg-white px-2 py-1.5 text-sm text-textPrimary focus:border-burnt focus:outline-none dark:border-darkborder dark:bg-darksurface dark:text-white";

// The owner's team picker and Sign button, for a recruit nobody has signed yet: the weekly status can lag behind
// the game, so a signing can still be recorded by hand.
function Signing({ recruit, teams, onSign, onDone }) {
  const [collegeId, setCollegeId] = useState("");
  const [saving, setSaving] = useState(false);

  const sign = async () => {
    setSaving(true);
    await onSign(recruit, Number(collegeId));
    setSaving(false);
    onDone();
  };

  return (
    <div className="flex items-center gap-2">
      <select value={collegeId} onChange={(e) => setCollegeId(e.target.value)} className={`${inputClass} min-w-0 flex-1 sm:w-48 sm:flex-none`} aria-label={`Team for ${recruit.name}`}>
        <option value="">Sign with…</option>
        {teams.map((team) => (
          <option key={team.collegeId} value={team.collegeId}>{team.name}</option>
        ))}
      </select>
      <button
        type="button"
        onClick={sign}
        disabled={!collegeId || saving}
        className="rounded-md bg-burnt px-3 py-1.5 text-xs font-semibold text-white disabled:cursor-not-allowed disabled:opacity-60"
      >
        {saving ? "Saving…" : "Sign"}
      </button>
    </div>
  );
}

// One recruit: who he is on the left, his top 5 schools as influence bars in the middle (always shown), and where
// he stands and what he wants on the right. On tablets that last part drops below; on phones all three stack. The chevron (or Details) opens the rest of
// his profile, each user team's dealbreaker grade, and his week-by-week history.
export default function RecruitRow({ recruit, scaleMax, expanded, onToggleExpanded, watched, onToggleWatch, teams, onSign, fitLabel, dynastyId, seasonId }) {
  const [signingOpen, setSigningOpen] = useState(false);
  const canSign = teams != null && !recruit.signedWith;
  const build = [formatHeight(recruit.heightInches), recruit.weightLbs ? `${recruit.weightLbs} lbs` : null, recruit.pipeline].filter(Boolean).join(" · ");
  const hasSchools = recruit.topSchools?.length > 0;

  return (
    <div className={`px-3 py-3 sm:px-4 ${expanded ? "bg-warmgray/30 dark:bg-white/[0.03]" : ""}`}>
      <div className="flex gap-3">
        <div className="flex w-8 shrink-0 flex-col items-center gap-1.5 pt-px">
          <span className="text-sm font-bold tabular-nums text-textPrimary dark:text-white">{recruit.rank}</span>
          <WatchStar watched={watched} onToggle={onToggleWatch} />
        </div>

        <div className="grid min-w-0 flex-1 gap-x-6 gap-y-2.5 md:grid-cols-[13rem_minmax(0,1fr)] lg:grid-cols-[14.5rem_minmax(0,1fr)_11.5rem]">
          <div className="min-w-0 space-y-0.5">
            <button
              type="button"
              onClick={onToggleExpanded}
              aria-expanded={expanded}
              className="group flex max-w-full items-center gap-1.5 text-left"
            >
              <span className="truncate font-semibold text-textPrimary group-hover:text-burnt dark:text-white">{recruit.name}</span>
              <span className="shrink-0 rounded bg-charcoal/10 px-1.5 text-[11px] font-bold leading-[18px] text-charcoal dark:bg-white/10 dark:text-white">{recruit.position}</span>
              {isJuco(recruit) && (
                <span className="shrink-0 rounded border border-border px-1 text-[10px] font-semibold uppercase leading-4 text-textSecondary dark:border-darkborder" title={recruit.classYear}>
                  JUCO
                </span>
              )}
            </button>
            <p className="flex items-center gap-1.5 text-xs">
              <Stars count={recruit.stars} />
              {recruit.archetype && <span className="truncate text-textSecondary">{recruit.archetype}</span>}
            </p>
            <p className="truncate text-xs text-textSecondary">{build}</p>
          </div>

          {hasSchools && <InterestBars schools={recruit.topSchools} scaleMax={scaleMax} basis={recruit.fitBasis} />}

          <div className="flex min-w-0 flex-wrap items-center gap-x-3 gap-y-1 text-xs md:col-span-2 lg:col-span-1 lg:flex-col lg:flex-nowrap lg:items-start">
            <StatusBadge recruit={recruit} />
            {recruit.dealbreaker && (
              <span className="min-w-0 truncate text-textSecondary" title="What he cares most about">
                Wants <span className="font-medium text-textPrimary dark:text-white">{recruit.dealbreaker}</span>
              </span>
            )}
            {recruit.fitLetter && (
              <span className="flex min-w-0 items-center gap-1.5 text-textSecondary" title={`${recruit.fitTeam}: ${recruit.fitLetter} on ${recruit.fitBasis}`}>
                {fitLabel} <FitBadge letter={recruit.fitLetter} />
                <span className="truncate">{recruit.fitTeam}</span>
              </span>
            )}
            {recruit.desiredNil != null && (
              <span className="text-textSecondary">
                {recruit.desiredNil > 0 ? (
                  <>
                    NIL ask <span className="font-medium tabular-nums text-textPrimary dark:text-white">{recruit.desiredNil.toLocaleString()}</span>
                  </>
                ) : (
                  "No NIL ask"
                )}
              </span>
            )}
            <span className="ml-auto flex items-center gap-3 font-semibold lg:ml-0 lg:pt-0.5">
              <button type="button" onClick={onToggleExpanded} aria-expanded={expanded} className="text-burnt hover:underline">
                {expanded ? "Less" : "Details"}
              </button>
              {canSign && (
                <button type="button" onClick={() => setSigningOpen((open) => !open)} className="text-textSecondary hover:text-burnt">
                  {signingOpen ? "Cancel" : "Sign…"}
                </button>
              )}
            </span>
          </div>
        </div>
      </div>

      {canSign && signingOpen && (
        <div className="mt-2 sm:pl-11">
          <Signing recruit={recruit} teams={teams} onSign={onSign} onDone={() => setSigningOpen(false)} />
        </div>
      )}
      {expanded && (
        <div className="mt-3 sm:pl-11">
          <RecruitDetail recruit={recruit} dynastyId={dynastyId} seasonId={seasonId} />
        </div>
      )}
    </div>
  );
}
