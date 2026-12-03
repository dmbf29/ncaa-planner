import { useState } from "react";
import Card from "./Card";
import { PLAYER_FIELD_LABELS } from "../lib/gameStatFields";

// Box-score stat tables (one per category), shared by the Player Stats page
// and the Stats tab of a team's roster page.
export const CATEGORY_LABELS = {
  passing: "Passing", rushing: "Rushing", receiving: "Receiving", defense: "Defense",
  kicking: "Kicking", punting: "Punting", returns: "Returns", blocking: "Blocking",
};

export const CATEGORY_COLUMNS = {
  passing: [
    "passingCompletions", "passingAttempts", "passingAvg", "passingYards", "passingTds", "passingInterceptions",
    "passingSacksTaken", "passingLongest", "passingRating",
  ],
  rushing: ["rushingCarries", "rushingYards", "rushingTds", "rushingFumbles", "rushingYac", "rushingLongest", "rushingAvg"],
  receiving: ["receivingReceptions", "receivingYards", "receivingTds", "receivingRac", "receivingDrop", "receivingLongest", "receivingAvg"],
  defense: [
    "defenseSoloTackles", "defenseAssistTackles", "defenseTackles", "defenseTfl", "defenseSacks",
    "defenseInterceptions", "defenseInterceptionsYards", "defenseInterceptionsLongest", "defenseDeflections",
    "defenseForcedFumbles", "defenseFumbleRecoveries", "defenseFumbleReturnYards", "defenseBlocks",
    "defenseSafeties", "defenseTouchdowns",
  ],
  kicking: ["kickingFgm", "kickingFga", "kickingFgPct", "kickingFgLongest", "kickingXpm", "kickingXpa", "kickingPoints"],
  punting: ["puntingPunts", "puntingYards", "puntingAvg", "puntingLongest", "puntingInside20", "puntingTouchbacks"],
  returns: [
    "kickReturns", "kickReturnYards", "kickReturnAvg", "kickReturnLongest", "kickReturnTds",
    "puntReturns", "puntReturnYards", "puntReturnAvg", "puntReturnLongest", "puntReturnTds",
  ],
  blocking: ["blockingPancakes", "blockingSacksAllowed"],
};


// Text columns (name/position/team/seasons) sort ascending by default;
// stat columns sort descending by default, since a bigger number is what
// you want to see first.
const ASCENDING_BY_DEFAULT = new Set([ "name", "position", "team", "seasons" ]);

function sortValueFor(player, field) {
  if (field === "name") return player.name;
  if (field === "position") return player.position;
  if (field === "team") return player.college?.name;
  if (field === "seasons") return player.years?.length;
  if (field === "gamesPlayed") return player.totals.gamesPlayed;
  return player.totals[field];
}

function SortableTh({ label, field, sort, onSort, align }) {
  const active = sort?.field === field;

  return (
    <th className={`px-3 py-2 ${align === "center" ? "text-center" : "text-left"}`}>
      <button
        type="button"
        onClick={() => onSort(field)}
        className={`inline-flex items-center gap-1 uppercase tracking-wide hover:text-textPrimary dark:hover:text-white ${
          align === "center" ? "justify-center" : "justify-start"
        } ${active ? "text-textPrimary dark:text-white" : ""}`}
      >
        {label}
        {active && <span className="text-[10px]">{sort.direction === "asc" ? "▲" : "▼"}</span>}
      </button>
    </th>
  );
}

export function StatCategoryTable({ category, players, showSeasons, showTeam }) {
  const [sort, setSort] = useState(null);

  if (!players || players.length === 0) return null;

  const columns = CATEGORY_COLUMNS[category];

  const toggleSort = (field) => {
    setSort((prev) => {
      if (prev?.field === field) return { field, direction: prev.direction === "asc" ? "desc" : "asc" };
      return { field, direction: ASCENDING_BY_DEFAULT.has(field) ? "asc" : "desc" };
    });
  };

  const sortedPlayers = sort
    ? [ ...players ].sort((a, b) => {
        const av = sortValueFor(a, sort.field);
        const bv = sortValueFor(b, sort.field);
        if (av == null && bv == null) return 0;
        if (av == null) return 1;
        if (bv == null) return -1;

        const cmp = typeof av === "string" ? av.localeCompare(bv) : av - bv;
        return sort.direction === "asc" ? cmp : -cmp;
      })
    : players;

  return (
    <Card className="overflow-hidden">
      <div className="border-b border-border bg-charcoal px-4 py-3 dark:border-darkborder">
        <h3 className="font-varsity text-lg uppercase tracking-[0.06em] text-white">{CATEGORY_LABELS[category]}</h3>
      </div>
      <div className="overflow-x-auto">
        <table className="w-full text-sm">
          <thead>
            <tr className="border-b border-border text-xs uppercase tracking-wide text-textSecondary dark:border-darkborder">
              <SortableTh label="Player" field="name" sort={sort} onSort={toggleSort} align="left" />
              {showTeam && <SortableTh label="Team" field="team" sort={sort} onSort={toggleSort} align="left" />}
              <SortableTh label="Pos" field="position" sort={sort} onSort={toggleSort} align="left" />
              {showSeasons && (
                <SortableTh label="Seasons" field="seasons" sort={sort} onSort={toggleSort} align="left" />
              )}
              <SortableTh label="GP" field="gamesPlayed" sort={sort} onSort={toggleSort} align="center" />
              {columns.map((field) => (
                <SortableTh
                  key={field}
                  label={PLAYER_FIELD_LABELS[field]}
                  field={field}
                  sort={sort}
                  onSort={toggleSort}
                  align="center"
                />
              ))}
            </tr>
          </thead>
          <tbody>
            {sortedPlayers.map((player) => (
              <tr
                key={player.studentSeasonId ?? player.studentId}
                className="border-b border-border last:border-b-0 dark:border-darkborder"
              >
                <td className="px-3 py-2 font-semibold text-textPrimary dark:text-white text-nowrap">{player.name}</td>
                {showTeam && <td className="px-3 py-2 text-textSecondary">{player.college.name}</td>}
                <td className="px-3 py-2 text-textSecondary">{player.position}</td>
                {showSeasons && <td className="px-3 py-2 text-textSecondary">{player.years.join(", ")}</td>}
                <td className="px-3 py-2 text-center text-textSecondary">{player.totals.gamesPlayed}</td>
                {columns.map((field) => (
                  <td key={field} className="px-3 py-2 text-center text-textPrimary dark:text-white">
                    {player.totals[field] ?? "—"}
                  </td>
                ))}
              </tr>
            ))}
          </tbody>
        </table>
      </div>
    </Card>
  );
}
