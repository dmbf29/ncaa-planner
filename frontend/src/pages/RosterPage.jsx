import { Fragment, useCallback, useEffect, useRef, useState } from "react";
import { Link, useParams, useSearchParams } from "react-router-dom";
import PageHeader from "../components/PageHeader";
import Card from "../components/Card";
import { keysToSnake } from "../lib/case";
import OverallBadge from "../components/OverallBadge";
import ExportTeamBuilderForm from "../components/ExportTeamBuilderForm";
import TeamSchedule from "../components/TeamSchedule";
import { CATEGORY_LABELS, StatCategoryTable } from "../components/PlayerStatTables";
import {
  fetchRoster,
  createInjury,
  updateInjury,
  deleteInjury,
  updateStudentSeason,
  analyzeRosterImport,
  analyzeRosterVideo,
  commitRosterImport,
  searchPreviousStudents,
  fetchPlayerStats,
} from "../lib/apiClient";

const nameInputClass =
  "w-20 rounded border border-transparent bg-transparent px-1 py-0.5 text-textPrimary focus:border-burnt focus:bg-white focus:outline-none dark:text-white dark:focus:bg-darksurface";

const STATUS_BADGE_CLASSES = {
  match: "bg-success/10 text-success",
  new: "bg-textSecondary/10 text-textSecondary",
  ambiguous: "bg-warning/10 text-warning",
};

// Review table order: the rows needing the most attention first.
const STATUS_SORT_ORDER = { ambiguous: 0, new: 1, match: 2 };

const STATUS_LABELS = {
  match: "Match",
  new: "New Player",
  ambiguous: "Needs Review",
};

// Athletic rating columns every position group shows after OVR and Dev.
const STAT_COLUMNS = [
  { field: "speed", label: "Spd" },
  { field: "acceleration", label: "Acc" },
  { field: "agility", label: "Agi" },
  { field: "changeOfDirection", label: "CoD" },
  { field: "strength", label: "Str" },
  { field: "awareness", label: "Awr" },
];

// Every Dynasty Rewired rating, by its in-game abbreviation. The six athletic
// ones are also player columns (what STAT_COLUMNS reads); the rest come from
// player.ratings and are missing for players added any other way.
const RATINGS = {
  speed: { abbr: "SPD", name: "Speed" },
  acceleration: { abbr: "ACC", name: "Acceleration" },
  agility: { abbr: "AGI", name: "Agility" },
  changeOfDirection: { abbr: "COD", name: "Change of Direction" },
  strength: { abbr: "STR", name: "Strength" },
  awareness: { abbr: "AWR", name: "Awareness" },
  jumping: { abbr: "JMP", name: "Jumping" },
  stamina: { abbr: "STA", name: "Stamina" },
  injury: { abbr: "INJ", name: "Injury" },
  toughness: { abbr: "TGH", name: "Toughness" },
  carrying: { abbr: "CAR", name: "Carrying" },
  ballCarrierVision: { abbr: "BCV", name: "Ball Carrier Vision" },
  breakTackle: { abbr: "BTK", name: "Break Tackle" },
  trucking: { abbr: "TRK", name: "Trucking" },
  stiffArm: { abbr: "SFA", name: "Stiff Arm" },
  jukeMove: { abbr: "JKM", name: "Juke Move" },
  spinMove: { abbr: "SPM", name: "Spin Move" },
  catching: { abbr: "CTH", name: "Catching" },
  catchInTraffic: { abbr: "CIT", name: "Catch in Traffic" },
  spectacularCatch: { abbr: "SPC", name: "Spectacular Catch" },
  release: { abbr: "RLS", name: "Release" },
  shortRouteRunning: { abbr: "SRR", name: "Short Route Running" },
  mediumRouteRunning: { abbr: "MRR", name: "Medium Route Running" },
  deepRouteRunning: { abbr: "DRR", name: "Deep Route Running" },
  kickReturn: { abbr: "RET", name: "Kick Return" },
  throwPower: { abbr: "THP", name: "Throw Power" },
  shortAccuracy: { abbr: "SAC", name: "Short Accuracy" },
  mediumAccuracy: { abbr: "MAC", name: "Medium Accuracy" },
  deepAccuracy: { abbr: "DAC", name: "Deep Accuracy" },
  throwOnTheRun: { abbr: "TOR", name: "Throw on the Run" },
  throwUnderPressure: { abbr: "TUP", name: "Throw Under Pressure" },
  playAction: { abbr: "PAC", name: "Play Action" },
  breakSack: { abbr: "BSK", name: "Break Sack" },
  passBlock: { abbr: "PBK", name: "Pass Block" },
  passBlockPower: { abbr: "PBP", name: "Pass Block Power" },
  passBlockFinesse: { abbr: "PBF", name: "Pass Block Finesse" },
  runBlock: { abbr: "RBK", name: "Run Block" },
  runBlockPower: { abbr: "RBP", name: "Run Block Power" },
  runBlockFinesse: { abbr: "RBF", name: "Run Block Finesse" },
  leadBlock: { abbr: "LBK", name: "Lead Block" },
  impactBlocking: { abbr: "IBL", name: "Impact Blocking" },
  tackle: { abbr: "TAK", name: "Tackle" },
  hitPower: { abbr: "POW", name: "Hit Power" },
  pursuit: { abbr: "PUR", name: "Pursuit" },
  playRecognition: { abbr: "PRC", name: "Play Recognition" },
  blockShedding: { abbr: "BSH", name: "Block Shedding" },
  powerMoves: { abbr: "PMV", name: "Power Moves" },
  finesseMoves: { abbr: "FMV", name: "Finesse Moves" },
  manCoverage: { abbr: "MCV", name: "Man Coverage" },
  zoneCoverage: { abbr: "ZCV", name: "Zone Coverage" },
  press: { abbr: "PRS", name: "Press" },
  kickPower: { abbr: "KPW", name: "Kick Power" },
  kickAccuracy: { abbr: "KAC", name: "Kick Accuracy" },
};

// The expanded player row lists every rating in these groups.
const RATING_SECTIONS = [
  ["Physical", ["speed", "acceleration", "agility", "changeOfDirection", "strength", "awareness", "jumping", "stamina", "injury", "toughness"]],
  ["Ball Carrier", ["carrying", "ballCarrierVision", "breakTackle", "trucking", "stiffArm", "jukeMove", "spinMove", "kickReturn"]],
  ["Receiving", ["catching", "catchInTraffic", "spectacularCatch", "release", "shortRouteRunning", "mediumRouteRunning", "deepRouteRunning"]],
  ["Passing", ["throwPower", "shortAccuracy", "mediumAccuracy", "deepAccuracy", "throwOnTheRun", "throwUnderPressure", "playAction", "breakSack"]],
  ["Blocking", ["passBlock", "passBlockPower", "passBlockFinesse", "runBlock", "runBlockPower", "runBlockFinesse", "leadBlock", "impactBlocking"]],
  ["Defense", ["tackle", "hitPower", "pursuit", "playRecognition", "blockShedding", "powerMoves", "finesseMoves", "manCoverage", "zoneCoverage", "press"]],
  ["Kicking", ["kickPower", "kickAccuracy"]],
];

// The position's key ratings, shown as columns after the athletic six.
const POSITION_RATING_COLUMNS = {
  Quarterbacks: ["throwPower", "shortAccuracy", "mediumAccuracy", "deepAccuracy", "throwOnTheRun", "throwUnderPressure", "playAction"],
  "Running Backs": ["carrying", "ballCarrierVision", "breakTackle", "trucking", "jukeMove", "catching"],
  "Wide Receivers": ["catching", "catchInTraffic", "spectacularCatch", "release", "shortRouteRunning", "mediumRouteRunning", "deepRouteRunning"],
  "Tight Ends": ["catching", "catchInTraffic", "shortRouteRunning", "runBlock", "passBlock", "leadBlock"],
  "Offensive Line": ["passBlock", "passBlockPower", "passBlockFinesse", "runBlock", "runBlockPower", "runBlockFinesse"],
  "Defensive Line": ["tackle", "powerMoves", "finesseMoves", "blockShedding", "pursuit", "playRecognition"],
  Linebackers: ["tackle", "hitPower", "pursuit", "playRecognition", "blockShedding", "zoneCoverage", "manCoverage"],
  Secondary: ["manCoverage", "zoneCoverage", "press", "playRecognition", "pursuit", "tackle", "catching"],
  "Kickers/Punters": ["kickPower", "kickAccuracy"],
};

const ATHLETIC_FIELDS = new Set(STAT_COLUMNS.map((col) => col.field));

const ratingValue = (player, key) =>
  ATHLETIC_FIELDS.has(key) ? player[key] ?? player.ratings?.[key] : player.ratings?.[key];

const ratingTone = (value) => {
  if (value == null) return "text-textSecondary/50";
  if (value >= 90) return "font-semibold text-success";
  if (value >= 80) return "text-textPrimary dark:text-white";
  return "text-textSecondary";
};

const formatHeight = (inches) => (inches ? `${Math.floor(inches / 12)}'${inches % 12}"` : null);

function PlayerRatingsDetail({ player }) {
  const facts = [
    player.archetype,
    formatHeight(player.heightInches),
    player.weightLbs && `${player.weightLbs} lbs`,
  ].filter(Boolean);
  const hasRatings = player.ratings && Object.keys(player.ratings).length > 0;

  return (
    <div className="space-y-3 bg-border/20 px-4 py-3 dark:bg-white/5">
      {facts.length > 0 && (
        <p className="text-xs font-semibold uppercase tracking-wide text-textSecondary">{facts.join(" · ")}</p>
      )}
      {!hasRatings && (
        <p className="text-xs text-textSecondary">
          No full ratings for this player yet (they come from the Dynasty Rewired roster import).
        </p>
      )}
      {hasRatings && (
        <div className="grid gap-x-6 gap-y-3 sm:grid-cols-2 lg:grid-cols-3">
          {RATING_SECTIONS.map(([label, keys]) => (
            <div key={label}>
              <div className="mb-1 font-varsity text-xs uppercase tracking-[0.08em] text-charcoal dark:text-white">
                {label}
              </div>
              <dl className="grid grid-cols-2 gap-x-3 text-xs">
                {keys.map((key) => (
                  <div key={key} className="flex justify-between border-b border-border/50 py-0.5 dark:border-darkborder/50">
                    <dt className="text-textSecondary">{RATINGS[key].name}</dt>
                    <dd className={`tabular-nums ${ratingTone(ratingValue(player, key))}`}>
                      {ratingValue(player, key) ?? "—"}
                    </dd>
                  </div>
                ))}
              </dl>
            </div>
          ))}
        </div>
      )}
    </div>
  );
}

const viewTabClass = (active) =>
  `flex-1 rounded-md px-3 py-2 text-sm font-semibold uppercase tracking-wide transition ${
    active
      ? "bg-burnt text-white"
      : "border border-border text-charcoal hover:bg-border/30 dark:border-darkborder dark:text-white dark:hover:bg-white/10"
  }`;

function ClassBreakdownChart({ classBreakdown }) {
  if (!classBreakdown) return null;

  const { total, buckets } = classBreakdown;
  const max = Math.max(1, ...buckets.map((b) => b.count));

  return (
    <Card className="overflow-hidden">
      <div className="flex items-center justify-between gap-2 border-b border-border bg-charcoal px-4 py-3 text-white dark:border-darkborder">
        <h3 className="font-varsity text-lg uppercase tracking-[0.06em]">Class Breakdown</h3>
        <span className="text-xs text-white/70">{total} Total</span>
      </div>
      <div className="flex items-end gap-4 px-4 py-4">
        {buckets.map((bucket) => (
          <div key={bucket.bucket} className="flex flex-1 flex-col items-center gap-1">
            <span className="text-xs font-semibold text-textPrimary dark:text-white">{bucket.count}</span>
            <div className="flex h-28 w-full items-end">
              <div
                className="w-full rounded-t-sm bg-burnt/70"
                style={{ height: `${Math.max(4, (bucket.count / max) * 100)}%` }}
              />
            </div>
            <span className="text-[11px] uppercase tracking-wide text-textSecondary">{bucket.bucket}</span>
          </div>
        ))}
      </div>
    </Card>
  );
}

function latestInjury(injuries) {
  if (!injuries || injuries.length === 0) return null;
  return [...injuries].sort((a, b) => b.id - a.id)[0];
}

function injuryTooltip(injury) {
  const status = injury.outForSeason ? "Out for the season" : `Expected back Week ${injury.returnWeekNumber}`;
  return `${injury.description} — ${status}`;
}

function PlayerNameCell({ player }) {
  const [firstName, setFirstName] = useState(player.firstName || "");
  const [lastName, setLastName] = useState(player.lastName || "");
  const [error, setError] = useState(null);
  const saveTimer = useRef(null);

  const scheduleSave = (nextFirstName, nextLastName) => {
    if (saveTimer.current) clearTimeout(saveTimer.current);
    saveTimer.current = setTimeout(async () => {
      try {
        setError(null);
        await updateStudentSeason(player.id, { firstName: nextFirstName, lastName: nextLastName });
      } catch (err) {
        setError(err.message);
      }
    }, 600);
  };

  useEffect(() => () => saveTimer.current && clearTimeout(saveTimer.current), []);

  return (
    <div>
      <div className="flex gap-1">
        <input
          value={firstName}
          onChange={(e) => {
            setFirstName(e.target.value);
            scheduleSave(e.target.value, lastName);
          }}
          className={nameInputClass}
          aria-label="First name"
        />
        <input
          value={lastName}
          onChange={(e) => {
            setLastName(e.target.value);
            scheduleSave(firstName, e.target.value);
          }}
          className={`${nameInputClass} w-28`}
          aria-label="Last name"
        />
      </div>
      {error && <p className="text-xs text-danger">{error}</p>}
    </div>
  );
}

function PlayerOverallCell({ player }) {
  const [overall, setOverall] = useState(player.overall ?? "");
  const [error, setError] = useState(null);
  const saveTimer = useRef(null);

  const scheduleSave = (nextOverall) => {
    if (saveTimer.current) clearTimeout(saveTimer.current);
    saveTimer.current = setTimeout(async () => {
      try {
        setError(null);
        await updateStudentSeason(player.id, { overall: nextOverall === "" ? null : Number(nextOverall) });
      } catch (err) {
        setError(err.message);
      }
    }, 600);
  };

  useEffect(() => () => saveTimer.current && clearTimeout(saveTimer.current), []);

  return (
    <div className="inline-block">
      <input
        type="number"
        min={0}
        max={99}
        value={overall}
        onChange={(e) => {
          setOverall(e.target.value);
          scheduleSave(e.target.value);
        }}
        className={`${nameInputClass} w-12 text-center`}
        aria-label="Overall"
      />
      {error && <p className="text-xs text-danger">{error}</p>}
    </div>
  );
}

// Click a rating header to sort highest first, again for lowest first, a third time to go back to
// the roster order. Players without that rating stay at the bottom either way.
function SortHeader({ field, sort, onSort, title, className = "", children }) {
  const active = sort?.field === field;
  return (
    <th className={`px-2 py-2 font-semibold ${className}`} title={title}>
      <button
        type="button"
        onClick={() => onSort(field)}
        className={`inline-flex items-center gap-1 uppercase tracking-wide transition hover:text-textPrimary dark:hover:text-white ${
          active ? "text-textPrimary dark:text-white" : ""
        }`}
      >
        {children}
        {active && <i className={`fa-solid ${sort.dir === "desc" ? "fa-caret-down" : "fa-caret-up"} text-[10px]`}></i>}
      </button>
    </th>
  );
}

const sortValue = (player, field) => (field === "overall" ? player.overall : ratingValue(player, field));

function PositionGroupTable({ group, authed, onReportInjury }) {
  const [expandedId, setExpandedId] = useState(null);
  const [sort, setSort] = useState(null);

  if (group.players.length === 0) return null;

  const toggleSort = (field) =>
    setSort((prev) => {
      if (prev?.field !== field) return { field, dir: "desc" };
      if (prev.dir === "desc") return { field, dir: "asc" };
      return null;
    });

  const players = sort
    ? [...group.players].sort((a, b) => {
        const av = sortValue(a, sort.field);
        const bv = sortValue(b, sort.field);
        if (av == null && bv == null) return 0;
        if (av == null) return 1;
        if (bv == null) return -1;
        return sort.dir === "desc" ? bv - av : av - bv;
      })
    : group.players;

  const positionColumns = POSITION_RATING_COLUMNS[group.positionGroup] || [];
  const columnCount = 4 + STAT_COLUMNS.length + positionColumns.length + (authed ? 1 : 0);

  return (
    <Card className="-mx-4 overflow-hidden rounded-none border-x-0 sm:mx-0 sm:rounded-xl sm:border-x">
      <div className="flex flex-wrap items-baseline gap-x-3 gap-y-1 border-b border-border bg-charcoal px-4 py-3 text-white dark:border-darkborder">
        <h3 className="font-varsity text-lg uppercase tracking-[0.06em]">{group.positionGroup}</h3>
        <span className="text-xs text-white/70">
          Avg {group.averageOverall ?? "—"} &middot; High {group.highOverall ?? "—"} &middot; Low{" "}
          {group.lowOverall ?? "—"} &middot; Avg Spd {group.averageSpeed ?? "—"}
        </span>
      </div>
      <div className="overflow-x-auto">
        <table className="w-full text-xs md:text-sm">
          <thead>
            <tr className="border-b border-border text-xs uppercase tracking-wide text-textSecondary dark:border-darkborder">
              <th className="w-6 py-2 pl-2"></th>
              <th className="px-3 py-2 text-left font-semibold">Player</th>
              <SortHeader field="overall" sort={sort} onSort={toggleSort} title="Overall" className="px-3 text-center">
                OVR
              </SortHeader>
              <th className="px-3 py-2 text-left font-semibold">Dev</th>
              {STAT_COLUMNS.map((col) => (
                <SortHeader
                  key={col.field}
                  field={col.field}
                  sort={sort}
                  onSort={toggleSort}
                  title={RATINGS[col.field].name}
                  className="text-right"
                >
                  {RATINGS[col.field].abbr}
                </SortHeader>
              ))}
              {positionColumns.map((key, index) => (
                <SortHeader
                  key={key}
                  field={key}
                  sort={sort}
                  onSort={toggleSort}
                  title={RATINGS[key].name}
                  className={`text-right text-burnt ${index === 0 ? "border-l border-border dark:border-darkborder" : ""}`}
                >
                  {RATINGS[key].abbr}
                </SortHeader>
              ))}
              {authed && <th className="px-3 py-2 text-center font-semibold">Injury</th>}
            </tr>
          </thead>
          <tbody>
            {players.map((player) => {
              const currentInjury = latestInjury(player.injuries);
              const expanded = expandedId === player.id;
              return (
                <Fragment key={player.id}>
                  <tr
                    className={`border-b border-border/60 dark:border-darkborder/60 ${
                      expanded ? "bg-border/20 dark:bg-white/5" : "last:border-0"
                    }`}
                  >
                    <td className="py-2 pl-2">
                      <button
                        type="button"
                        onClick={() => setExpandedId(expanded ? null : player.id)}
                        title={expanded ? "Hide all ratings" : "Show all ratings"}
                        className="text-textSecondary/60 transition hover:text-textPrimary dark:hover:text-white"
                      >
                        <i className={`fa-solid ${expanded ? "fa-chevron-down" : "fa-chevron-right"} text-[10px]`}></i>
                      </button>
                    </td>
                    <td className="px-3 py-2">
                      {authed ? (
                        <PlayerNameCell player={player} />
                      ) : (
                        <div className="font-semibold text-textPrimary dark:text-white">{player.name}</div>
                      )}
                      <div className="text-xs font-normal whitespace-nowrap text-textSecondary">
                        {[
                          player.jersey != null && `#${player.jersey}`,
                          player.position,
                          player.classYear,
                          formatHeight(player.heightInches),
                          player.weightLbs && `${player.weightLbs} lbs`,
                        ]
                          .filter(Boolean)
                          .join(" · ")}
                      </div>
                    </td>
                    <td className="px-3 py-2 text-center">
                      {authed ? <PlayerOverallCell player={player} /> : <OverallBadge value={player.overall} />}
                    </td>
                    <td className="px-3 py-2 text-textSecondary">{player.devTrait ?? "—"}</td>
                    {STAT_COLUMNS.map((col) => (
                      <td
                        key={col.field}
                        className={`px-2 py-2 text-right tabular-nums ${ratingTone(ratingValue(player, col.field))}`}
                      >
                        {ratingValue(player, col.field) ?? "—"}
                      </td>
                    ))}
                    {positionColumns.map((key, index) => (
                      <td
                        key={key}
                        className={`px-2 py-2 text-right tabular-nums ${ratingTone(ratingValue(player, key))} ${
                          index === 0 ? "border-l border-border dark:border-darkborder" : ""
                        }`}
                      >
                        {ratingValue(player, key) ?? "—"}
                      </td>
                    ))}
                    {authed && (
                      <td className="px-3 py-2 text-center">
                        <button
                          type="button"
                          onClick={() => onReportInjury(player, currentInjury)}
                          title={currentInjury ? injuryTooltip(currentInjury) : "Report Injury"}
                          className={
                            currentInjury
                              ? "text-danger transition hover:text-danger/70"
                              : "text-textSecondary/40 transition hover:text-textSecondary"
                          }
                        >
                          <i className="fa-solid fa-user-injured"></i>
                        </button>
                      </td>
                    )}
                  </tr>
                  {expanded && (
                    <tr className="border-b border-border/60 last:border-0 dark:border-darkborder/60">
                      <td colSpan={columnCount} className="p-0">
                        <PlayerRatingsDetail player={player} />
                      </td>
                    </tr>
                  )}
                </Fragment>
              );
            })}
          </tbody>
        </table>
      </div>
    </Card>
  );
}

function InjuryModal({ player, injury, games, onClose, onSaved }) {
  const [gameId, setGameId] = useState(injury ? String(injury.gameId) : games[0] ? String(games[0].id) : "");
  const [description, setDescription] = useState(injury?.description || "");
  const [weeksOut, setWeeksOut] = useState(injury ? String(injury.weeksOut) : "");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState(null);

  if (!player) return null;

  const handleSave = async () => {
    if (!gameId || !description.trim() || !weeksOut) {
      setError("Game, injury, and weeks out are all required.");
      return;
    }
    setBusy(true);
    setError(null);
    try {
      const payload = { gameId: Number(gameId), description: description.trim(), weeksOut: Number(weeksOut) };
      if (injury) {
        await updateInjury(player.id, injury.id, payload);
      } else {
        await createInjury(player.id, payload);
      }
      onSaved();
    } catch (err) {
      setError(err.message);
      setBusy(false);
    }
  };

  const handleDelete = async () => {
    if (!injury || !window.confirm(`Remove this injury for ${player.name}?`)) return;
    setBusy(true);
    setError(null);
    try {
      await deleteInjury(player.id, injury.id);
      onSaved();
    } catch (err) {
      setError(err.message);
      setBusy(false);
    }
  };

  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/60 px-4">
      <div className="w-full max-w-md rounded-xl bg-surface p-6 shadow-2xl dark:bg-darksurface">
        <div className="flex items-center justify-between">
          <h3 className="font-varsity text-xl uppercase tracking-[0.06em]">
            {injury ? "Edit Injury" : "Report Injury"} — {player.name}
          </h3>
          <button onClick={onClose} className="text-textSecondary hover:text-charcoal dark:hover:text-white">
            ✕
          </button>
        </div>

        <div className="mt-4 space-y-3">
          <label className="block space-y-1 text-sm font-medium text-textSecondary dark:text-white/80">
            <span>Game</span>
            <select
              value={gameId}
              onChange={(e) => setGameId(e.target.value)}
              className="w-full rounded-md border border-border bg-white px-3 py-2 text-sm focus:border-burnt focus:outline-none dark:border-darkborder dark:bg-darksurface"
            >
              {games.length === 0 && <option value="">No games played yet</option>}
              {games.map((game) => (
                <option key={game.id} value={game.id}>
                  Week {game.weekNumber} {game.home ? "vs" : "@"} {game.opponent}
                </option>
              ))}
            </select>
          </label>

          <label className="block space-y-1 text-sm font-medium text-textSecondary dark:text-white/80">
            <span>Injury</span>
            <input
              value={description}
              onChange={(e) => setDescription(e.target.value)}
              placeholder="Dislocated Hip"
              className="w-full rounded-md border border-border bg-white px-3 py-2 text-sm focus:border-burnt focus:outline-none dark:border-darkborder dark:bg-darksurface"
            />
          </label>

          <label className="block space-y-1 text-sm font-medium text-textSecondary dark:text-white/80">
            <span>Weeks Out</span>
            <input
              type="number"
              min={1}
              value={weeksOut}
              onChange={(e) => setWeeksOut(e.target.value)}
              className="w-full rounded-md border border-border bg-white px-3 py-2 text-sm focus:border-burnt focus:outline-none dark:border-darkborder dark:bg-darksurface"
            />
          </label>

          {error && <p className="text-sm text-danger">{error}</p>}
        </div>

        <div className="mt-4 flex items-end justify-end">
          <div className="flex gap-1">
            {injury && (
              <button
                onClick={handleDelete}
                disabled={busy}
                className="rounded-md border border-border px-4 py-2 text-sm font-semibold text-textSecondary hover:bg-danger/10 disabled:opacity-60"
              >
                <i className="fa-solid fa-trash-can"></i>
              </button>
            )}
            <button
              onClick={onClose}
              className="rounded-md border border-border px-4 py-2 text-sm font-semibold text-textSecondary hover:bg-border/40 dark:border-darkborder dark:text-white dark:hover:bg-white/10"
            >
              Cancel
            </button>
            <button
              onClick={handleSave}
              disabled={busy}
              className="rounded-md bg-burnt px-4 py-2 text-sm font-semibold text-white shadow-card transition hover:-translate-y-0.5 disabled:opacity-60"
            >
              Save
            </button>
          </div>
        </div>
      </div>
    </div>
  );
}

function CandidatePicker({ row, onChange }) {
  return (
    <select
      value={row.studentId ?? ""}
      onChange={(e) => onChange(e.target.value ? Number(e.target.value) : null)}
      className="w-full max-w-[300px] rounded-md border border-warning/50 bg-white px-2 py-1 text-xs text-textPrimary focus:border-burnt focus:outline-none dark:border-warning/40 dark:bg-darksurface dark:text-white"
    >
      <option value="">— Create New Player —</option>
      {row.candidates.map((candidate) => (
        <option key={candidate.studentId} value={candidate.studentId}>
          {candidate.name} — {candidate.college} ({candidate.position}, {candidate.classYear}, {candidate.overall ?? "—"} OVR)
        </option>
      ))}
    </select>
  );
}

function NewPlayerNameEditor({ row, onEditName }) {
  return (
    <div className="flex gap-1">
      <input
        value={row.firstName}
        onChange={(e) => onEditName({ firstName: e.target.value, lastName: row.lastName })}
        placeholder="First"
        className="w-20 rounded border border-border bg-white px-1.5 py-1 text-xs text-textPrimary focus:border-burnt focus:outline-none dark:border-darkborder dark:bg-darksurface dark:text-white"
      />
      <input
        value={row.lastName}
        onChange={(e) => onEditName({ firstName: row.firstName, lastName: e.target.value })}
        placeholder="Last"
        className="w-28 rounded border border-border bg-white px-1.5 py-1 text-xs text-textPrimary focus:border-burnt focus:outline-none dark:border-darkborder dark:bg-darksurface dark:text-white"
      />
    </div>
  );
}

function PreviousSeasonSearchBox({ dynastyId, seasonId, collegeSeasonId, onPick }) {
  const [query, setQuery] = useState("");
  const [results, setResults] = useState([]);
  const [searching, setSearching] = useState(false);
  const timer = useRef(null);

  const handleChange = (value) => {
    setQuery(value);
    if (timer.current) clearTimeout(timer.current);
    if (value.trim().length < 2) {
      setResults([]);
      return;
    }
    timer.current = setTimeout(async () => {
      setSearching(true);
      try {
        const result = await searchPreviousStudents(dynastyId, seasonId, collegeSeasonId, value.trim());
        setResults(result.students || []);
      } catch {
        setResults([]);
      } finally {
        setSearching(false);
      }
    }, 300);
  };

  useEffect(() => () => timer.current && clearTimeout(timer.current), []);

  return (
    <div className="mt-1">
      <input
        value={query}
        onChange={(e) => handleChange(e.target.value)}
        placeholder="Search last season's players..."
        className="w-full max-w-[260px] rounded border border-border bg-white px-2 py-1 text-xs text-textPrimary focus:border-burnt focus:outline-none dark:border-darkborder dark:bg-darksurface dark:text-white"
      />
      {searching && <p className="mt-1 text-xs text-textSecondary">Searching...</p>}
      {results.length > 0 && (
        <ul className="mt-1 max-h-32 max-w-[260px] overflow-y-auto rounded border border-border bg-white dark:border-darkborder dark:bg-darksurface">
          {results.map((candidate) => (
            <li key={candidate.studentId}>
              <button
                type="button"
                onClick={() => onPick(candidate)}
                className="block w-full px-2 py-1 text-left text-xs hover:bg-border/30 dark:hover:bg-white/10"
              >
                {candidate.name} — {candidate.college} ({candidate.position}, {candidate.classYear}, {candidate.overall ?? "—"} OVR)
              </button>
            </li>
          ))}
        </ul>
      )}
    </div>
  );
}

function ImportReviewRow({ row, dynastyId, seasonId, collegeSeasonId, onChange, onEditName, onManualMatch }) {
  const isManuallyMatched = row.status === "new" && row.manualMatch;

  return (
    <tr className="border-b border-border/60 last:border-0 dark:border-darkborder/60">
      <td className="px-2 py-1.5 text-textPrimary dark:text-white">
        {row.status === "new" && !isManuallyMatched ? (
          <NewPlayerNameEditor row={row} onEditName={onEditName} />
        ) : (
          `${row.firstName} ${row.lastName}`
        )}
      </td>
      <td className="px-2 py-1.5 text-textSecondary">
        {row.position} &middot; {row.classYear}
      </td>
      <td className="px-2 py-1.5">
        <span
          className={`inline-block rounded-full px-2 py-0.5 text-xs font-semibold ${
            STATUS_BADGE_CLASSES[isManuallyMatched ? "match" : row.status]
          }`}
        >
          {STATUS_LABELS[isManuallyMatched ? "match" : row.status]}
        </span>
      </td>
      <td className="px-2 py-1.5">
        {row.status === "match" && (
          <span className="text-textSecondary">
            {row.matchedName}
            {row.matchedCollege && <span className="text-textSecondary/70"> — {row.matchedCollege}</span>}
          </span>
        )}
        {row.status === "new" &&
          (isManuallyMatched ? (
            <span className="text-textSecondary">
              {row.manualMatch.name}
              <span className="text-textSecondary/70"> — {row.manualMatch.college}</span>
              <button type="button" onClick={() => onManualMatch(null)} className="ml-2 text-xs text-burnt hover:underline">
                Undo
              </button>
            </span>
          ) : (
            <div>
              <span className="text-textSecondary">
                {row.suggestedFirstName
                  ? "New Student — name from signed recruit, verify above"
                  : "New Student — fix the name above if needed"}
              </span>
              <PreviousSeasonSearchBox
                dynastyId={dynastyId}
                seasonId={seasonId}
                collegeSeasonId={collegeSeasonId}
                onPick={onManualMatch}
              />
            </div>
          ))}
        {row.status === "ambiguous" && <CandidatePicker row={row} onChange={onChange} />}
      </td>
    </tr>
  );
}

function ImportRosterForm({ dynastyId, seasonId, collegeSeasonId, onClose, onImported }) {
  const [text, setText] = useState("");
  const [analyzing, setAnalyzing] = useState(false);
  const [analyzeError, setAnalyzeError] = useState(null);

  const [rows, setRows] = useState(null);
  const [committing, setCommitting] = useState(false);
  const [commitError, setCommitError] = useState(null);
  const [saved, setSaved] = useState(false);
  const [warnings, setWarnings] = useState(null);

  const [videoStatus, setVideoStatus] = useState(null); // { name, stage, percent, players } while a video is processing
  const [dragOver, setDragOver] = useState(false);
  const [videoFlags, setVideoFlags] = useState([]); // players the video reader wasn't sure about
  const cancelledRef = useRef(false);
  useEffect(() => {
    cancelledRef.current = false;
    return () => {
      cancelledRef.current = true;
    };
  }, []);

  const handleAnalyze = async (jsonText = text) => {
    let parsed;
    try {
      parsed = JSON.parse(jsonText);
    } catch {
      setAnalyzeError("That's not valid JSON.");
      return;
    }
    if (!Array.isArray(parsed.players)) {
      setAnalyzeError('Expected an object with a "players" array.');
      return;
    }

    setAnalyzing(true);
    setAnalyzeError(null);
    try {
      const result = await analyzeRosterImport(dynastyId, seasonId, collegeSeasonId, parsed.players);
      setRows(
        result.players.map((row) => ({
          ...row,
          studentId: row.status === "ambiguous" ? row.suggestedStudentId : (row.studentId ?? null),
          firstName: row.status === "new" && row.suggestedFirstName ? row.suggestedFirstName : row.firstName,
          lastName: row.status === "new" && row.suggestedLastName ? row.suggestedLastName : row.lastName,
        })),
      );
    } catch (err) {
      setAnalyzeError(err.message);
    } finally {
      setAnalyzing(false);
    }
  };

  // Dropping a roster-screen recording fills the box with the extracted JSON
  // and goes straight on to the normal analyze/review step.
  const handleVideoFile = async (file) => {
    if (!file) return;
    if (!file.type.startsWith("video/") && !/\.(mov|mp4|m4v)$/i.test(file.name)) {
      setAnalyzeError("That doesn't look like a video file (.mov or .mp4).");
      return;
    }
    setAnalyzeError(null);
    setVideoFlags([]);
    setVideoStatus({ name: file.name, stage: "uploading" });
    try {
      const result = await analyzeRosterVideo(dynastyId, seasonId, file, {
        isCancelled: () => cancelledRef.current,
        onProgress: (progress) => {
          if (cancelledRef.current || !progress) return;
          // One bar across both phases: the quick scan is the first ~30%, reading the players the rest.
          const fraction = progress.total ? progress.done / progress.total : 0;
          const percent = Math.min(99, Math.round(progress.stage === "scanning" ? fraction * 30 : 30 + fraction * 70));
          setVideoStatus({ name: file.name, stage: progress.stage, percent, done: progress.done, total: progress.total });
        },
      });
      if (cancelledRef.current) return;
      setVideoFlags(
        result.players
          .filter((player) => player.needsReview)
          .map((player) => `${player.firstName} ${player.lastName}: ${player.needsReview.join("; ")}`),
      );
      const json = JSON.stringify({ players: result.players.map((player) => keysToSnake(Object.fromEntries(Object.entries(player).filter(([key]) => key !== "needsReview")))) }, null, 1);
      setText(json);
      setVideoStatus(null);
      await handleAnalyze(json);
    } catch (err) {
      if (cancelledRef.current) return;
      setVideoStatus(null);
      setAnalyzeError(err.message);
    }
  };

  const updateRow = (index, studentId) => {
    setRows((prev) => prev.map((row, i) => (i === index ? { ...row, studentId } : row)));
  };

  const editRowName = (index, { firstName, lastName }) => {
    setRows((prev) => prev.map((row, i) => (i === index ? { ...row, firstName, lastName } : row)));
  };

  const setManualMatch = (index, candidate) => {
    setRows((prev) =>
      prev.map((row, i) => (i === index ? { ...row, manualMatch: candidate, studentId: candidate?.studentId ?? null } : row)),
    );
  };

  const handleCommit = async () => {
    setCommitting(true);
    setCommitError(null);
    try {
      const result = await commitRosterImport(dynastyId, seasonId, collegeSeasonId, rows);
      setWarnings(result.warnings || []);
      setSaved(true);
      onImported();
    } catch (err) {
      setCommitError(err.message);
    } finally {
      setCommitting(false);
    }
  };

  const counts = rows
    ? rows.reduce(
        (acc, row) => {
          acc[row.status] += 1;
          return acc;
        },
        { match: 0, new: 0, ambiguous: 0 },
      )
    : null;

  const sortedRows = rows
    ? rows
        .map((row, index) => ({ row, index }))
        .sort((a, b) => STATUS_SORT_ORDER[a.row.status] - STATUS_SORT_ORDER[b.row.status] || a.index - b.index)
    : [];

  return (
    <Card>
      <div className="p-5 space-y-3">
        <h3 className="font-varsity text-lg uppercase tracking-[0.06em] text-charcoal dark:text-white">Import Roster</h3>

        {saved ? (
          <div className="space-y-2">
            <p className="text-sm font-semibold text-success">Saved! Roster has been updated.</p>
            {warnings && warnings.length > 0 && (
              <div className="rounded-md border border-warning/40 bg-warning/10 p-3 text-sm text-textPrimary dark:text-white">
                <p className="font-semibold">{warnings.length} player{warnings.length === 1 ? "" : "s"} couldn&rsquo;t be saved:</p>
                <ul className="mt-1 list-disc pl-5">
                  {warnings.map((warning, index) => (
                    <li key={index}>
                      {warning.player}: {warning.error}
                    </li>
                  ))}
                </ul>
              </div>
            )}
            <button
              type="button"
              onClick={onClose}
              className="rounded-md border border-border px-4 py-2 text-sm font-semibold text-textSecondary hover:bg-border/40 dark:border-darkborder dark:text-white dark:hover:bg-white/10"
            >
              Close
            </button>
          </div>
        ) : !rows ? (
          <>
            <p className="text-sm text-textSecondary">
              Paste a JSON object with a &ldquo;players&rdquo; array. Returning players are matched to their existing
              record automatically — anything ambiguous gets flagged for you to confirm before saving.
            </p>
            <div
              onDragOver={(e) => {
                e.preventDefault();
                setDragOver(true);
              }}
              onDragLeave={() => setDragOver(false)}
              onDrop={(e) => {
                e.preventDefault();
                setDragOver(false);
                if (!videoStatus && !analyzing) handleVideoFile(e.dataTransfer.files?.[0]);
              }}
              className={`rounded-md border-2 border-dashed px-3 py-3 text-sm transition ${
                dragOver ? "border-burnt bg-burnt/10" : "border-border dark:border-darkborder"
              }`}
            >
              {videoStatus ? (
                <div className="space-y-1.5">
                  <p className="font-semibold text-textPrimary dark:text-white">{videoStatus.name}</p>
                  <p className="text-textSecondary">
                    {videoStatus.stage === "uploading" && "Uploading…"}
                    {videoStatus.stage === "queued" && "Waiting for another video to finish…"}
                    {videoStatus.stage === "starting" && "Starting…"}
                    {videoStatus.stage === "scanning" && "Scanning video…"}
                    {videoStatus.stage === "reading" && `Reading players… ${videoStatus.done} of ${videoStatus.total}`}
                  </p>
                  <div className="h-1.5 overflow-hidden rounded-full bg-border dark:bg-darkborder">
                    <div
                      className="h-full bg-burnt transition-all"
                      style={{ width: `${videoStatus.percent ?? 0}%` }}
                    />
                  </div>
                </div>
              ) : (
                <p className="text-textSecondary">
                  Drop a roster screen recording here to read it automatically, or{" "}
                  <label className="cursor-pointer font-semibold text-burnt hover:underline">
                    choose a video
                    <input
                      type="file"
                      accept="video/*,.mov"
                      className="hidden"
                      onChange={(e) => {
                        handleVideoFile(e.target.files?.[0]);
                        e.target.value = "";
                      }}
                    />
                  </label>
                  . Or paste JSON below.
                </p>
              )}
            </div>
            <textarea
              value={text}
              onChange={(e) => setText(e.target.value)}
              rows={10}
              placeholder='{"players": [...]}'
              className="w-full rounded-md border border-border bg-white px-3 py-2 font-mono text-xs text-textPrimary focus:border-burnt focus:outline-none dark:border-darkborder dark:bg-darksurface dark:text-white"
            />
            {analyzeError && <p className="text-sm text-danger">{analyzeError}</p>}
            <div className="flex gap-2">
              <button
                type="button"
                onClick={() => handleAnalyze()}
                disabled={analyzing || !!videoStatus || !text.trim()}
                className="rounded-md bg-burnt px-4 py-2 text-sm font-semibold text-white shadow-card transition hover:-translate-y-0.5 disabled:cursor-not-allowed disabled:opacity-60"
              >
                {analyzing ? "Analyzing..." : "Analyze"}
              </button>
              <button
                type="button"
                onClick={onClose}
                className="rounded-md border border-border px-4 py-2 text-sm font-semibold text-textSecondary hover:bg-border/40 dark:border-darkborder dark:text-white dark:hover:bg-white/10"
              >
                Close
              </button>
            </div>
          </>
        ) : (
          <>
            {videoFlags.length > 0 && (
              <div className="rounded-md border border-warning/40 bg-warning/10 p-3 text-sm text-textPrimary dark:text-white">
                <p className="font-semibold">
                  The video reader wasn&rsquo;t sure about {videoFlags.length} player{videoFlags.length === 1 ? "" : "s"} — double-check:
                </p>
                <ul className="mt-1 list-disc pl-5">
                  {videoFlags.map((flag, index) => (
                    <li key={index}>{flag}</li>
                  ))}
                </ul>
              </div>
            )}
            <p className="text-sm text-textSecondary">
              <span className={rows.length < 85 ? "font-semibold text-danger" : "font-semibold"}>
                {rows.length} total{rows.length < 85 && " (under 85)"}
              </span>{" "}
              &middot; {counts.match} matched &middot; {counts.new} new &middot; {counts.ambiguous} need review
            </p>
            <div className="max-h-[420px] overflow-y-auto overflow-x-auto rounded-md border border-border dark:border-darkborder">
              <table className="w-full min-w-[560px] text-left text-sm">
                <thead className="sticky top-0 bg-surface dark:bg-darksurface">
                  <tr className="border-b border-border text-xs uppercase tracking-wide text-textSecondary dark:border-darkborder">
                    <th className="px-2 py-2 font-semibold">Player</th>
                    <th className="px-2 py-2 font-semibold">Pos / Yr</th>
                    <th className="px-2 py-2 font-semibold">Status</th>
                    <th className="px-2 py-2 font-semibold">Match</th>
                  </tr>
                </thead>
                <tbody>
                  {sortedRows.map(({ row, index }) => (
                    <ImportReviewRow
                      key={index}
                      row={row}
                      dynastyId={dynastyId}
                      seasonId={seasonId}
                      collegeSeasonId={collegeSeasonId}
                      onChange={(studentId) => updateRow(index, studentId)}
                      onEditName={(names) => editRowName(index, names)}
                      onManualMatch={(candidate) => setManualMatch(index, candidate)}
                    />
                  ))}
                </tbody>
              </table>
            </div>

            {commitError && <p className="text-sm text-danger">{commitError}</p>}

            <div className="flex gap-2">
              <button
                type="button"
                onClick={handleCommit}
                disabled={committing}
                className="rounded-md bg-burnt px-4 py-2 text-sm font-semibold text-white shadow-card transition hover:-translate-y-0.5 disabled:cursor-not-allowed disabled:opacity-60"
              >
                {committing ? "Saving..." : "Confirm Import"}
              </button>
              <button
                type="button"
                onClick={() => setRows(null)}
                className="rounded-md border border-border px-4 py-2 text-sm font-semibold text-textSecondary hover:bg-border/40 dark:border-darkborder dark:text-white dark:hover:bg-white/10"
              >
                Back
              </button>
              <button
                type="button"
                onClick={onClose}
                className="rounded-md border border-border px-4 py-2 text-sm font-semibold text-textSecondary hover:bg-border/40 dark:border-darkborder dark:text-white dark:hover:bg-white/10"
              >
                Cancel
              </button>
            </div>
          </>
        )}
      </div>
    </Card>
  );
}

// The team's full box-score lines for this season (or across every season,
// "Club History"), from the same endpoint as the Player Stats page.
function RosterStatsView({ dynastyId, collegeId, year }) {
  const [data, setData] = useState(null);
  const [error, setError] = useState(null);
  const [mode, setMode] = useState("season");

  useEffect(() => {
    setData(null);
    setError(null);
    fetchPlayerStats(dynastyId, { type: "college", collegeId })
      .then(setData)
      .catch((err) => setError(err.message));
  }, [dynastyId, collegeId]);

  if (error) return <p className="text-sm text-danger">{error}</p>;
  if (!data) return <p className="text-sm text-textSecondary">Loading player stats...</p>;

  const categories =
    mode === "season" ? data.seasons.find((s) => s.year === year)?.categories : data.clubHistory.categories;
  const empty = !categories || Object.values(categories).every((rows) => rows.length === 0);

  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <div className="flex gap-1 text-xs font-semibold uppercase tracking-wide">
          {[
            ["season", `${year} Season`],
            ["history", "School History"],
          ].map(([value, label]) => (
            <button
              key={value}
              type="button"
              onClick={() => setMode(value)}
              className={`rounded-md px-3 py-1.5 transition ${
                mode === value
                  ? "bg-charcoal text-white dark:bg-white dark:text-charcoal"
                  : "text-textSecondary hover:text-textPrimary dark:hover:text-white"
              }`}
            >
              {label}
            </button>
          ))}
        </div>
        <Link
          to={`/dynasty/${dynastyId}/player-stats?collegeId=${collegeId}`}
          className="text-xs font-semibold uppercase tracking-wide text-burnt hover:underline"
        >
          League &amp; conference stats &rarr;
        </Link>
      </div>

      {empty && (
        <p className="text-sm text-textSecondary">
          {mode === "season" ? "No player stats recorded for this season." : "No player stats recorded yet."}
        </p>
      )}

      {!empty &&
        Object.keys(CATEGORY_LABELS).map((category) => (
          <StatCategoryTable
            key={category}
            category={category}
            players={categories[category]}
            showSeasons={mode === "history"}
          />
        ))}
    </div>
  );
}

function RosterPage() {
  const { dynastyId, seasonId, collegeSeasonId } = useParams();
  const [data, setData] = useState(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState(null);
  const [injuryModal, setInjuryModal] = useState(null);
  const [showImport, setShowImport] = useState(false);
  const [showExport, setShowExport] = useState(false);
  const authed = Boolean(localStorage.getItem("jwt"));
  const [searchParams, setSearchParams] = useSearchParams();
  const requestedView = searchParams.get("view");
  const view = ["stats", "schedule"].includes(requestedView) ? requestedView : "ratings";
  const setView = (next) => setSearchParams(next === "ratings" ? {} : { view: next }, { replace: true });

  const reload = useCallback(() => {
    setLoading(true);
    setError(null);
    return fetchRoster(dynastyId, seasonId, collegeSeasonId)
      .then((result) => setData(result))
      .catch((err) => setError(err.message))
      .finally(() => setLoading(false));
  }, [dynastyId, seasonId, collegeSeasonId]);

  useEffect(() => {
    reload();
  }, [reload]);

  return (
    <div className="mx-auto max-w-5xl">
      <PageHeader
        eyebrow={data ? `${data.collegeSeason.season.year} Season` : undefined}
        title={data ? `${data.collegeSeason.college.name} ${view === "schedule" ? "Schedule" : "Roster"}` : "Roster"}
        actions={
          <>
            {authed && (
              <button
                type="button"
                onClick={() => {
                  setShowImport((prev) => !prev);
                  setShowExport(false);
                }}
                className="rounded-md border border-border px-3 py-2 text-sm text-charcoal transition hover:bg-border/30 dark:border-darkborder dark:text-white dark:hover:bg-white/10"
              >
                Import
              </button>
            )}
            {authed && (
              <button
                type="button"
                onClick={() => {
                  setShowExport((prev) => !prev);
                  setShowImport(false);
                }}
                className="rounded-md border border-border px-3 py-2 text-sm text-charcoal transition hover:bg-border/30 dark:border-darkborder dark:text-white dark:hover:bg-white/10"
              >
                Export
              </button>
            )}
            <Link
              to={`/dynasty/${dynastyId}/seasons/${seasonId}/players`}
              className="rounded-md border border-border px-3 py-2 text-sm text-charcoal transition hover:bg-border/30 dark:border-darkborder dark:text-white dark:hover:bg-white/10"
            >
              All Players
            </Link>
            <Link
              to={`/dynasty/${dynastyId}/seasons/${seasonId}`}
              className="rounded-md border border-border px-3 py-2 text-sm text-charcoal transition hover:bg-border/30 dark:border-darkborder dark:text-white dark:hover:bg-white/10"
            >
              &larr; Dashboard
            </Link>
            <Link
              to={`/dynasty/${dynastyId}/seasons/${seasonId}/standings`}
              className="rounded-md border border-border px-3 py-2 text-sm text-charcoal transition hover:bg-border/30 dark:border-darkborder dark:text-white dark:hover:bg-white/10"
            >
              &larr; Standings
            </Link>
          </>
        }
      />

      {loading && <p className="text-sm text-textSecondary">Loading roster...</p>}
      {error && <p className="text-sm text-danger">{error}</p>}

      {showImport && (
        <div className="mb-4">
          <ImportRosterForm
            dynastyId={dynastyId}
            seasonId={seasonId}
            collegeSeasonId={collegeSeasonId}
            onClose={() => setShowImport(false)}
            onImported={reload}
          />
        </div>
      )}

      {showExport && data && (
        <div className="mb-4">
          <ExportTeamBuilderForm
            dynastyId={dynastyId}
            seasonId={seasonId}
            collegeSeasonId={collegeSeasonId}
            teamName={data.collegeSeason.college.name}
            onClose={() => setShowExport(false)}
          />
        </div>
      )}

      {data && (
        <div className="mb-4 flex gap-2">
          <button type="button" className={viewTabClass(view === "ratings")} onClick={() => setView("ratings")}>
            Ratings
          </button>
          <button type="button" className={viewTabClass(view === "stats")} onClick={() => setView("stats")}>
            Stats
          </button>
          <button type="button" className={viewTabClass(view === "schedule")} onClick={() => setView("schedule")}>
            Schedule
          </button>
        </div>
      )}

      {data && view === "stats" && (
        <RosterStatsView
          dynastyId={dynastyId}
          collegeId={data.collegeSeason.college.id}
          year={data.collegeSeason.season.year}
        />
      )}

      {data && view === "schedule" && (
        <TeamSchedule key={collegeSeasonId} dynastyId={dynastyId} seasonId={seasonId} collegeSeasonId={collegeSeasonId} />
      )}

      {data && view === "ratings" && (
        <div className="space-y-4">
          <ClassBreakdownChart classBreakdown={data.classBreakdown} />
          {data.positionGroups.map((group) => (
            <PositionGroupTable
              key={group.positionGroup}
              group={group}
              authed={authed}
              onReportInjury={(player, injury) => setInjuryModal({ player, injury })}
            />
          ))}
        </div>
      )}

      {injuryModal && (
        <InjuryModal
          player={injuryModal.player}
          injury={injuryModal.injury}
          games={data?.games || []}
          onClose={() => setInjuryModal(null)}
          onSaved={() => {
            setInjuryModal(null);
            reload();
          }}
        />
      )}
    </div>
  );
}

export default RosterPage;
