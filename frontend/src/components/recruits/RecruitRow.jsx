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
      <select
        value={collegeId}
        onChange={(e) => setCollegeId(e.target.value)}
        className={`${inputClass} min-w-0 flex-1 sm:w-48 sm:flex-none`}
        aria-label={`Team for ${recruit.name}`}
      >
        <option value="">Sign with…</option>
        {teams.map((team) => (
          <option key={team.collegeId} value={team.collegeId}>
            {team.name}
          </option>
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

// Each user team's grade on the recruit's dealbreaker, by short name ("ULM A+"): every team, so a tie isn't hidden
// behind one name. A team on his top 5 is in orange; the "Interest from" team is outlined.
function TeamGrades({ recruit, userTeams, pickedTeam }) {
  const onList = new Set(
    (recruit.topSchools ?? [])
      .filter((school) => school.coached)
      .map((school) => school.name),
  );
  return (
    <span className="flex basis-full flex-wrap gap-1 lg:basis-auto">
      {userTeams.map(({ name, abbrev }) => {
        const letter = recruit.fits[name];
        if (!letter) return null;
        return (
          <span
            key={name}
            className={`inline-flex items-center gap-1 rounded py-px pl-1 ${name === pickedTeam ? "ring-1 ring-burnt/70" : ""}`}
            title={`${name}: ${letter} on ${recruit.fitBasis}${onList.has(name) ? " (on his top 5)" : ""}`}
          >
            <span
              className={`text-[11px] font-semibold ${onList.has(name) ? "text-burnt" : "text-textSecondary"}`}
            >
              {abbrev}
            </span>
            <FitBadge letter={letter} />
          </span>
        );
      })}
    </span>
  );
}

// One recruit: who he is on the left (with his recruiting status and NIL ask, money-bag icon), his top 5 schools as
// influence bars in the middle (always shown), and on the right his dealbreaker (broken-link icon) with each user
// team's grade on it. On tablets that right part drops below; on phones all three stack. The name (or Details)
// opens the rest of his profile and his week-by-week history.
export default function RecruitRow({
  recruit,
  scaleMax,
  gradeColumn,
  expanded,
  onToggleExpanded,
  watched,
  onToggleWatch,
  teams,
  onSign,
  userTeams = [],
  pickedTeam,
  dynastyId,
  seasonId,
}) {
  const [signingOpen, setSigningOpen] = useState(false);
  const canSign = teams != null && !recruit.signedWith;
  const build = [
    formatHeight(recruit.heightInches),
    recruit.weightLbs ? `${recruit.weightLbs} lbs` : null,
    recruit.pipeline,
  ]
    .filter(Boolean)
    .join(" · ");
  const hasSchools = recruit.topSchools?.length > 0;

  return (
    <div
      className={`px-3 py-3 sm:px-4 ${expanded ? "bg-warmgray/30 dark:bg-white/[0.03]" : ""}`}
    >
      <div className="flex gap-3">
        <div className="flex w-8 shrink-0 flex-col items-center gap-1.5 pt-px">
          <span className="text-sm font-bold tabular-nums text-textPrimary dark:text-white">
            {recruit.rank}
          </span>
          <WatchStar watched={watched} onToggle={onToggleWatch} />
        </div>

        <div className="grid min-w-0 flex-1 gap-x-6 gap-y-2.5 md:grid-cols-[13rem_minmax(0,1fr)] lg:grid-cols-[14rem_minmax(0,1fr)_12.5rem]">
          <div className="flex min-w-0 items-start justify-between gap-3 md:block">
            <div className="min-w-0 flex-1 space-y-0.5">
              <button
                type="button"
                onClick={onToggleExpanded}
                aria-expanded={expanded}
                className="group flex max-w-full items-center gap-1.5 text-left"
              >
                <span className="truncate font-semibold text-textPrimary group-hover:text-burnt dark:text-white">
                  {recruit.name}
                </span>
                <span className="shrink-0 rounded bg-charcoal/10 px-1.5 text-[11px] font-bold leading-[18px] text-charcoal dark:bg-white/10 dark:text-white">
                  {recruit.position}
                </span>
                {isJuco(recruit) && (
                  <span
                    className="shrink-0 rounded border border-border px-1 text-[10px] font-semibold uppercase leading-4 text-textSecondary dark:border-darkborder"
                    title={recruit.classYear}
                  >
                    JUCO
                  </span>
                )}
              </button>
              <p className="flex items-center gap-1.5 text-xs">
                <Stars count={recruit.stars} />
                {recruit.archetype && (
                  <span className="truncate text-textSecondary">
                    {recruit.archetype}
                  </span>
                )}
              </p>
              <p className="truncate text-xs text-textSecondary">{build}</p>
            </div>
            {/* On phones this sits to the right of the name block, where there's room; from tablets up, under it. */}
            <div className="flex shrink-0 flex-col items-end gap-1.5 pt-0.5 text-xs md:flex-row md:items-center md:gap-3 md:pt-1">
              <span className="min-w-0 flex items-center">
                <StatusBadge recruit={recruit} />
              </span>
              <span
                className="flex shrink-0 items-center gap-1.5"
                title="NIL ask"
              >
                <i
                  className="fa-solid fa-sack-dollar text-[11px] text-textSecondary"
                  aria-label="NIL ask"
                />
                {recruit.desiredNil > 0 ? (
                  <span className="font-medium tabular-nums text-textPrimary dark:text-white">
                    {recruit.desiredNil.toLocaleString()}
                  </span>
                ) : (
                  <span className="text-textSecondary">
                    {recruit.desiredNil === 0 ? "None" : "—"}
                  </span>
                )}
              </span>
            </div>
          </div>

          {hasSchools && (
            <InterestBars
              schools={recruit.topSchools}
              scaleMax={scaleMax}
              basis={recruit.fitBasis}
              gradeColumn={gradeColumn}
            />
          )}

          <div className="flex min-w-0 flex-wrap items-center gap-x-3 gap-y-1 text-xs md:col-span-2 lg:col-span-1 lg:flex-col lg:flex-nowrap lg:items-start">
            <span
              className="flex min-w-0 items-center gap-1.5"
              title="Dealbreaker: what he cares most about"
            >
              <i
                className="fa-solid fa-link-slash w-3.5 text-center text-[11px] text-textSecondary"
                aria-label="Dealbreaker"
              />
              <span className="truncate font-medium text-textPrimary dark:text-white">
                {recruit.dealbreaker || "None"}
              </span>
            </span>
            {recruit.fits ? (
              <TeamGrades
                recruit={recruit}
                userTeams={userTeams}
                pickedTeam={pickedTeam}
              />
            ) : (
              recruit.dealbreaker && (
                <span className="basis-full text-textSecondary lg:basis-auto">
                  No school grades for this one
                </span>
              )
            )}
            <span className="ml-auto flex items-center gap-3 font-semibold lg:ml-0 lg:pt-0.5">
              <button
                type="button"
                onClick={onToggleExpanded}
                aria-expanded={expanded}
                className="text-burnt hover:underline"
              >
                {expanded ? "Less" : "Details"}
              </button>
              {canSign && (
                <button
                  type="button"
                  onClick={() => setSigningOpen((open) => !open)}
                  className="text-textSecondary hover:text-burnt"
                >
                  {signingOpen ? "Cancel" : "Sign…"}
                </button>
              )}
            </span>
          </div>
        </div>
      </div>

      {canSign && signingOpen && (
        <div className="mt-2 sm:pl-11">
          <Signing
            recruit={recruit}
            teams={teams}
            onSign={onSign}
            onDone={() => setSigningOpen(false)}
          />
        </div>
      )}
      {expanded && (
        <div className="mt-3 sm:pl-11">
          <RecruitDetail
            recruit={recruit}
            dynastyId={dynastyId}
            seasonId={seasonId}
          />
        </div>
      )}
    </div>
  );
}
