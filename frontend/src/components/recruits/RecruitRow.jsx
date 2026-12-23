import { Link } from "react-router-dom";
import { formatHeight } from "../../lib/height";
import InterestBars from "./InterestBars";
import RecruitDetail from "./RecruitDetail";
import { FitBadge, Stars, StatusBadge, WatchStar } from "./RecruitBits";
import { isJuco } from "./recruitUtils";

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
  userTeams = [],
  boards = [],
  onAdd,
  pickedTeam,
  dynastyId,
  seasonId,
}) {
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
            <span className="ml-auto flex flex-wrap items-center gap-x-3 gap-y-1 font-semibold lg:ml-0 lg:pt-0.5">
              <button
                type="button"
                onClick={onToggleExpanded}
                aria-expanded={expanded}
                className="text-burnt hover:underline"
              >
                {expanded ? "Less" : "Details"}
              </button>
              {boards.map((entry) => (
                <Link
                  key={entry.teamId}
                  to={entry.squadId ? `/teams/${entry.teamId}/squads/${entry.squadId}` : "/teams"}
                  className="flex items-center gap-1 text-success hover:underline"
                  title={`On ${entry.teamName}'s board`}
                >
                  <i className="fa-solid fa-check text-[10px]" aria-hidden="true" />
                  {entry.teamName}
                </Link>
              ))}
              {onAdd && (
                <button type="button" onClick={onAdd} className="text-textSecondary hover:text-burnt" title="Add to one of your squad boards">
                  <i className="fa-solid fa-plus text-[10px]" aria-hidden="true" /> Add to board
                </button>
              )}
            </span>
          </div>
        </div>
      </div>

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
