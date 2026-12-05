import { TeamLogo } from "./schedule/TeamVisuals";
import useLogoColor from "../lib/useLogoColor";

// Week-by-week view of a coached team's schedule (weeks 0-13) as logo tiles, used on the commissioner's pages.
// `onSelect` makes open weeks clickable; `selectedWeekId` highlights one; `showOptionCounts` adds how many possible
// opponents (and ranked ones) are registered for each open week. `full` (the team already has its 12 games) shows the
// empty open weeks as byes.

export function ConferenceBadge() {
  return (
    <span
      title="Conference game"
      className="ml-1 inline-block rounded bg-olive/15 px-1 align-middle text-[10px] font-semibold uppercase tracking-wide text-olive"
    >
      Conf
    </span>
  );
}

function GameBody({ opponent, isAway, conferenceGame, picked }) {
  const color = useLogoColor(opponent.logoUrl);
  return (
    <div className="flex min-w-0 items-center gap-2">
      <span
        className="flex h-9 w-9 shrink-0 items-center justify-center rounded-md p-1"
        style={{ background: color ? `rgba(${color.join(",")},0.14)` : "rgba(42,42,42,0.06)" }}
      >
        <TeamLogo college={opponent} className="h-full w-full" />
      </span>
      <div className="min-w-0">
        <p className="line-clamp-2 text-sm font-semibold leading-tight [overflow-wrap:anywhere] text-textPrimary dark:text-white">
          <span className="mr-1 text-xs font-bold text-textSecondary">{isAway ? "@" : "vs"}</span>
          {opponent.name}
        </p>
        {(picked || conferenceGame) && (
          <p className="mt-0.5 flex flex-wrap items-center gap-1 text-[10px] font-semibold uppercase tracking-wide">
            {picked && <span className="text-burnt">Coach&rsquo;s pick</span>}
            {conferenceGame && <span className="rounded bg-olive/15 px-1 text-olive">Conf</span>}
          </p>
        )}
      </div>
    </div>
  );
}

function SlotBody({ slot, showOptionCounts, full }) {
  if (slot.state === "bye" || (full && slot.state === "open" && !slot.pick)) return <p className="py-2 text-sm font-semibold uppercase tracking-[0.15em] text-textSecondary">Bye</p>;
  if (slot.state === "locked") return <GameBody opponent={slot.opponent} isAway={slot.isAway} conferenceGame={slot.conferenceGame} />;
  if (slot.pick) return <GameBody opponent={slot.pick.opponent} isAway={slot.pick.isAway} conferenceGame={slot.pick.conferenceGame} picked />;
  return (
    <div className="py-0.5">
      <p className="text-sm font-bold text-burnt">Open</p>
      {showOptionCounts && (
        <p className="text-[11px] text-textSecondary">
          {slot.optionCount} option{slot.optionCount === 1 ? "" : "s"}
          {slot.rankedCount > 0 && ` · ${slot.rankedCount} ranked`}
        </p>
      )}
    </div>
  );
}

function ScheduleGrid({ slots, onSelect, selectedWeekId, showOptionCounts = false, full = false }) {
  return (
    <div className="grid grid-cols-1 gap-2 sm:grid-cols-2 lg:grid-cols-3 2xl:grid-cols-4">
      {slots.map((slot) => {
        const selectable = onSelect && slot.state === "open";
        const open = slot.state === "open" && !slot.pick && !full;
        const bye = slot.state === "bye" || (slot.state === "open" && !slot.pick && full);
        const classes = `flex min-h-[4.25rem] items-center gap-3 rounded-lg border px-2.5 py-2 text-left ${
          slot.weekId === selectedWeekId
            ? "border-burnt ring-1 ring-burnt"
            : open
              ? "border-dashed border-burnt/60 bg-burnt/5"
              : bye
                ? "border-dashed border-border dark:border-darkborder"
                : "border-border bg-surface dark:border-darkborder dark:bg-darksurface"
        } ${selectable ? "transition hover:border-burnt hover:bg-burnt/10" : ""}`;
        const content = (
          <>
            <div className="w-9 shrink-0 text-center">
              <p className="text-[8px] font-bold uppercase tracking-[0.15em] text-textSecondary">Week</p>
              <p className="font-varsity text-xl leading-none text-charcoal dark:text-white">{slot.weekNumber}</p>
            </div>
            <div className="min-w-0 flex-1">
              <SlotBody slot={slot} showOptionCounts={showOptionCounts} full={full} />
            </div>
          </>
        );
        return selectable ? (
          <button key={slot.weekId} type="button" onClick={() => onSelect(slot)} className={classes}>
            {content}
          </button>
        ) : (
          <div key={slot.weekId} className={classes}>
            {content}
          </div>
        );
      })}
    </div>
  );
}

export default ScheduleGrid;
