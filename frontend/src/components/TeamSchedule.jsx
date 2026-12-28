import { useEffect, useState } from "react";
import { Link } from "react-router-dom";
import { clsx } from "clsx";
import Card from "./Card";
import { bowlLabel, weekLabel } from "./LeagueGameRow";
import { fetchTeamSchedule } from "../lib/apiClient";
import { formatEasternDate } from "../lib/easternTime";

const SITE_LABELS = { home: "vs", away: "@", neutral: "vs" };

// Postseason week names are too long for the week column on a phone.
const shortWeekLabel = (week) => {
  if (week.conferenceChampionship) return "Conf";
  if (/semifinal/i.test(week.name || "")) return "Semis";
  if (/championship/i.test(week.name || "")) return "Title";
  return weekLabel(week).replace(/^Bowl Week/, "Bowl");
};

function OpponentName({ opponent, to }) {
  const label = (
    <>
      {opponent.rank ? <span className="text-textSecondary">#{opponent.rank} </span> : null}
      {opponent.name}
    </>
  );
  const className = "truncate font-semibold text-textPrimary dark:text-white";

  if (!to) return <span className={className}>{label}</span>;
  return (
    <Link to={to} className={clsx(className, "hover:text-burnt hover:underline dark:hover:text-burnt")} title={`${opponent.name} schedule`}>
      {label}
    </Link>
  );
}

function ScheduleRow({ week, dynastyId, seasonId }) {
  const { game } = week;
  const rowClass = "flex items-center gap-3 border-b border-border px-4 py-2.5 text-sm last:border-0 dark:border-darkborder";
  const weekCell = (
    <div className="w-20 shrink-0 text-xs text-textSecondary">
      <p className="font-semibold uppercase tracking-wide">{shortWeekLabel(week)}</p>
      {game?.time ? <p>{formatEasternDate(game.time)}</p> : null}
    </div>
  );

  if (!game) {
    return (
      <div className={rowClass}>
        {weekCell}
        <span className="text-textSecondary">Bye</span>
      </div>
    );
  }

  const { opponent, result } = game;
  const note = [
    week.conferenceChampionship ? "Conference Championship" : bowlLabel(game),
    opponent.wins != null && opponent.losses != null ? `${opponent.wins}-${opponent.losses}` : null,
    opponent.conferenceGame && !week.conferenceChampionship ? "Conference" : null,
  ].filter(Boolean);

  return (
    <div className={rowClass}>
      {weekCell}
      <span className="w-5 shrink-0 text-center text-xs text-textSecondary">{SITE_LABELS[game.site]}</span>
      {opponent.logoUrl ? (
        <img src={opponent.logoUrl} alt="" className="h-7 w-7 shrink-0 object-contain" />
      ) : (
        <span className="flex h-7 w-7 shrink-0 items-center justify-center rounded-full bg-charcoal/10 font-varsity text-xs text-textSecondary dark:bg-white/10">
          {opponent.name[0]}
        </span>
      )}
      <div className="min-w-0 flex-1">
        <div className="flex min-w-0 items-center gap-1.5">
          <OpponentName
            opponent={opponent}
            to={
              opponent.collegeSeasonId
                ? `/dynasty/${dynastyId}/seasons/${seasonId}/college_seasons/${opponent.collegeSeasonId}/roster?view=schedule`
                : null
            }
          />
          {opponent.userCoached ? (
            <i className="fa-solid fa-gamepad shrink-0 text-[10px] text-burnt/80" title="User-coached" />
          ) : null}
        </div>
        {note.length > 0 && <p className="truncate text-xs text-textSecondary">{note.join(" · ")}</p>}
      </div>
      <Link to={`/dynasty/games/${game.id}`} className="shrink-0 rounded px-2 py-1 hover:bg-charcoal/5 dark:hover:bg-white/10" title="Open game">
        {result ? (
          <span className={clsx("font-semibold tabular-nums", result.won ? "text-success" : "text-danger")}>
            {result.won ? "W" : "L"} {result.teamScore}-{result.opponentScore}
          </span>
        ) : (
          <span className="text-xs text-textSecondary">Upcoming</span>
        )}
      </Link>
    </div>
  );
}

// One team's season, week by week: coached or CPU. Opponents link to their own schedule, results to the game page.
function TeamSchedule({ dynastyId, seasonId, collegeSeasonId }) {
  const [data, setData] = useState(null);
  const [error, setError] = useState(null);

  useEffect(() => {
    let current = true;
    fetchTeamSchedule(dynastyId, seasonId, collegeSeasonId)
      .then((result) => current && setData(result))
      .catch((err) => current && setError(err.message));
    return () => {
      current = false;
    };
  }, [dynastyId, seasonId, collegeSeasonId]);

  if (error) return <p className="text-sm text-danger">{error}</p>;
  if (!data) return <p className="text-sm text-textSecondary">Loading schedule...</p>;

  return (
    <Card className="overflow-hidden">
      <div className="flex items-center justify-between bg-charcoal px-4 py-3 text-white">
        <h3 className="font-varsity text-lg uppercase tracking-[0.06em]">Schedule</h3>
        <span className="text-sm font-semibold">
          {data.record.wins}-{data.record.losses}
        </span>
      </div>
      {data.weeks.length === 0 ? (
        <p className="px-4 py-3 text-sm text-textSecondary">No games on file for this season.</p>
      ) : (
        data.weeks.map((week) => <ScheduleRow key={week.id} week={week} dynastyId={dynastyId} seasonId={seasonId} />)
      )}
      {!data.complete && data.weeks.length > 0 && (
        <p className="border-t border-border px-4 py-2 text-xs text-textSecondary dark:border-darkborder">
          Some of this team&apos;s games weren&apos;t entered, so weeks may be missing.
        </p>
      )}
    </Card>
  );
}

export default TeamSchedule;
