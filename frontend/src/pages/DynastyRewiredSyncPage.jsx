import { useCallback, useEffect, useState } from "react";
import { Link } from "react-router-dom";
import PageHeader from "../components/PageHeader";
import Card from "../components/Card";
import useLatestSeason from "../lib/useLatestSeason";
import {
  fetchDynastyRewiredRosterSchools,
  fetchDynastyRewiredSync,
  refreshDynastyRewiredRoster,
  runDynastyRewiredSync,
} from "../lib/apiClient";

const POLL_LABELS = { playoff: "CFP Top 25", media: "Media poll" };

const SECTION_NOUNS = {
  results: ["game score", "game scores"],
  boxScores: ["box score", "box scores"],
  rankings: ["Top 25", "Top 25s"],
  recruiting: ["class ranking", "class rankings"],
  signings: ["signing", "signings"],
  awards: ["award winner", "award winners"],
  weekly: ["Player of the Week", "Players of the Week"],
  teamRatings: ["team rating", "team ratings"],
  conferences: ["school's conference", "schools' conferences"],
  portal: ["portal update", "portal updates"],
  signingDay: ["signing day detail", "signing day details"],
  heisman: ["Heisman candidate", "Heisman candidates"],
  injuries: ["injury", "injuries"],
  allAmericans: ["All-American", "All-Americans"],
  teamStats: ["team's stats", "teams' stats"],
  recruitInterest: ["recruit's interest", "recruits' interest"],
  bowlProjections: ["bowl projection", "bowl projections"],
};

const WEEK_NAMES = { 15: "Conference championships", 16: "Bowl Week 1", 17: "Bowl Week 2", 18: "CFP Semifinals", 19: "National Championship" };

const plural = (count, [one, many]) => `${count} ${count === 1 ? one : many}`;

function SectionCard({ title, hint, count, checked, onToggle, children }) {
  return (
    <Card>
      <div className="space-y-3 p-5">
        <div className="flex items-start justify-between gap-3">
          <div>
            <h3 className="font-varsity text-lg uppercase tracking-[0.06em] text-charcoal dark:text-white">{title}</h3>
            <p className="text-sm text-textSecondary">{hint}</p>
          </div>
          {count > 0 ? (
            <label className="flex shrink-0 items-center gap-2 text-sm font-semibold text-charcoal dark:text-white">
              <input type="checkbox" checked={checked} onChange={onToggle} className="h-4 w-4 accent-burnt" />
              Import {count}
            </label>
          ) : (
            <span className="shrink-0 rounded-full bg-success/10 px-2 py-0.5 text-xs font-semibold text-success">Nothing new</span>
          )}
        </div>
        {children}
      </div>
    </Card>
  );
}

function timeAgo(iso) {
  const minutes = Math.round((Date.now() - new Date(iso).getTime()) / 60000);
  if (minutes < 1) return "just now";
  if (minutes < 60) return `${minutes} min ago`;
  const hours = Math.round(minutes / 60);
  return hours < 24 ? `${hours} h ago` : new Date(iso).toLocaleString();
}

// The automatic sync (rake league_sync:auto on this Mac): imports, attaches recordings and writes narratives on its own.
function AutoSyncStatus({ auto }) {
  if (!auto) return null;
  if (!auto.enabled) return <p className="text-xs text-textSecondary">Automatic sync is off (AUTO_SYNC=0).</p>;
  const [last] = auto.runs;
  const busy = auto.runs.find((run) => run.actions.length > 0 || run.errors.length > 0);
  return (
    <div className="rounded-md border border-border px-3 py-2 text-sm dark:border-darkborder">
      <p className="text-textPrimary dark:text-white">
        <span className="font-semibold">Automatic sync</span>
        <span className="text-textSecondary">
          {" "}· {last ? `last ran ${timeAgo(last.at)}` : "hasn't run yet"} · imports, attaches recordings and writes narratives every 10 minutes and after each stream
        </span>
      </p>
      {busy && (
        <ul className="mt-1 space-y-0.5 text-xs text-textSecondary">
          {busy.actions.map((action) => (
            <li key={action}>{timeAgo(busy.at)}: {action}</li>
          ))}
          {busy.errors.map((error) => (
            <li key={error} className="text-warning">{timeAgo(busy.at)}: {error}</li>
          ))}
        </ul>
      )}
    </div>
  );
}

function Warning({ children }) {
  return <p className="rounded-md bg-warning/10 px-3 py-2 text-sm text-warning">{children}</p>;
}

function ResultsSection({ results, source, checked, onToggle }) {
  return (
    <SectionCard
      title="Game results"
      hint="Final scores for every game of each week, including the CPU games. Games not played yet are added to the schedule, and bye weeks are recorded from it (for your teams, only locked weeks with no game; the rest come from the schedule setup)."
      count={results.newGames + results.scheduledGames + results.taggedGames + results.byeWeeks}
      checked={checked}
      onToggle={onToggle}
    >
      <ul className="space-y-1 text-sm text-textPrimary dark:text-white">
        {results.weeks.map((week) => (
          <li key={week.weekNumber}>
            <span className="font-semibold">{WEEK_NAMES[week.weekNumber] || `Week ${week.weekNumber}`}</span>
            {week.newGames > 0 && <span className="text-textSecondary"> · {plural(week.newGames, ["game", "games"])} missing a score</span>}
            {week.scheduledGames > 0 && <span className="text-textSecondary"> · {plural(week.scheduledGames, ["game", "games"])} to add to the schedule</span>}
            {week.taggedGames > 0 && <span className="text-textSecondary"> · {plural(week.taggedGames, ["game", "games"])} to get a bowl name</span>}
            {week.conflicts.map((conflict) => (
              <Warning key={`${conflict.game}-${conflict.team}`}>
                {conflict.game}: you have {conflict.team} at {conflict.saved}, {source} says {conflict.api}. Not changed.
              </Warning>
            ))}
            {week.unmatched.map((game) => (
              <Warning key={game}>{game} isn&rsquo;t in your schedule, so it was skipped.</Warning>
            ))}
          </li>
        ))}
      </ul>
      {results.byeWeeks > 0 && (
        <p className="text-sm text-textSecondary">
          <span className="font-semibold text-textPrimary dark:text-white">Bye weeks</span> · {plural(results.byeWeeks, ["bye week", "bye weeks"])} to record for {plural(results.byeSchools, ["team", "teams"])}
        </p>
      )}
    </SectionCard>
  );
}

function BoxScoresSection({ boxScores, checked, onToggle, narratives, onToggleNarratives }) {
  return (
    <SectionCard
      title="Box scores"
      hint="Team and player stats for every game with a box score, CPU-vs-CPU games included on Dynasty API. Players are matched to your rosters (by player key on Dynasty API, by name on Dynasty Rewired); none are created. Narrative summaries are only written for your teams' games."
      count={boxScores.new.length}
      checked={checked}
      onToggle={onToggle}
    >
      <ul className="space-y-1 text-sm text-textPrimary dark:text-white">
        {boxScores.new.map((game) => (
          <li key={game.gameId}>
            <span className="font-semibold">{game.label}</span>
            <span className="text-textSecondary"> · Week {game.weekNumber} · {game.score} · {game.playerLines} player lines</span>
          </li>
        ))}
      </ul>
      {boxScores.new.length > 0 && (
        <label className={`flex items-center gap-2 text-sm text-textPrimary dark:text-white ${checked ? "" : "opacity-50"}`}>
          <input type="checkbox" checked={checked && narratives} disabled={!checked} onChange={onToggleNarratives} className="h-4 w-4 accent-burnt" />
          Write each game&rsquo;s narrative summary and players of the game after importing (one AI call per game)
        </label>
      )}
      {boxScores.held.map((game) => (
        <Warning key={game.label}>
          Held back: {game.label}. {game.reason}
          {game.players.length > 0 && `: ${game.players.join(", ")}`}.
        </Warning>
      ))}
      {boxScores.saved > 0 && <p className="text-xs text-textSecondary">{boxScores.saved} box scores already saved.</p>}
    </SectionCard>
  );
}

function RankingsSection({ rankings, source, importable, checked, onToggle }) {
  return (
    <SectionCard
      title="Top 25"
      hint="The Top 25 shown in the game: the media poll before Week 10, the CFP poll from Week 10 on. Dynasty API only has the weeks since it started reading the league."
      count={importable}
      checked={checked}
      onToggle={onToggle}
    >
      <ul className="space-y-2 text-sm text-textPrimary dark:text-white">
        {rankings.map((item) => (
          <li key={item.weekNumber}>
            <span className="font-semibold">Week {item.weekNumber}</span>
            <span className="text-textSecondary"> · {POLL_LABELS[item.poll] || item.poll} · {item.status === "new" ? "not saved yet" : item.status === "saved" ? "already saved" : item.status}</span>
            {item.status === "new" && item.top && <p className="text-xs text-textSecondary">{item.top.join("  ")} …</p>}
            {item.status === "differs" && <Warning>{source}&rsquo;s poll differs from the Top 25 you saved for this week. Not changed.</Warning>}
            {item.status === "attention" && <Warning>This poll didn&rsquo;t have 25 schools that all matched yours{item.unmatchedSchools?.length ? `: ${item.unmatchedSchools.join(", ")}` : ""}.</Warning>}
            {item.status === "unavailable" && <Warning>{item.message}</Warning>}
          </li>
        ))}
      </ul>
    </SectionCard>
  );
}

function RostersSection({ dynastyId, seasonId, source }) {
  const [schools, setSchools] = useState(null);
  const [choice, setChoice] = useState("all");
  const [progress, setProgress] = useState(null);
  const [result, setResult] = useState(null);
  const [error, setError] = useState(null);
  const running = progress !== null;

  useEffect(() => {
    if (!dynastyId) return;
    fetchDynastyRewiredRosterSchools(dynastyId, seasonId)
      .then((data) => setSchools(data.schools))
      .catch((err) => setError(err.message));
  }, [dynastyId, seasonId]);

  const targets = () => (choice === "all" ? schools : schools.filter((school) => school.name === choice));

  // One request per school: checking it only reads, importing it saves. Importing right after checking reuses
  // the roster the server just fetched, so it doesn't download it again.
  const run = async (apply) => {
    const list = targets();
    const totals = { applied: apply, schools: list.length, updated: 0, unchanged: 0, created: [], skipped: [], missing: [] };
    setError(null);
    if (!apply) setResult(null);
    try {
      for (const [index, school] of list.entries()) {
        setProgress({ done: index, total: list.length, name: school.name });
        const data = await refreshDynastyRewiredRoster(dynastyId, seasonId, school.name, school.teamId, apply);
        totals.updated += data.updated;
        totals.unchanged += data.unchanged;
        data.created.forEach((player) => totals.created.push({ ...player, school: school.name }));
        data.skipped.forEach((player) => totals.skipped.push(`${player.name} (${school.name}: ${player.reason})`));
        data.missing.forEach((name) => totals.missing.push(`${name} (${school.name})`));
      }
      setResult(totals);
    } catch (err) {
      setError(`${err.message}${apply && totals.updated + totals.created.length ? ` Stopped after saving ${plural(totals.updated + totals.created.length, ["player", "players"])}.` : ""}`);
    } finally {
      setProgress(null);
    }
  };

  const changes = result ? result.updated + result.created.length : 0;

  return (
    <Card>
      <div className="space-y-3 p-5">
        <div>
          <h3 className="font-varsity text-lg uppercase tracking-[0.06em] text-charcoal dark:text-white">Rosters</h3>
          <p className="text-sm text-textSecondary">
            Updates ratings, height, weight, jersey and NIL for players on a roster and adds players it doesn&rsquo;t have yet, with their position.
            Returning players are linked to last season&rsquo;s record. Existing positions and class years are never changed. Check first;
            all schools takes a few minutes.
          </p>
        </div>
        <div className="flex flex-wrap items-center gap-3">
          <select
            value={choice}
            onChange={(event) => { setChoice(event.target.value); setResult(null); }}
            disabled={!schools || running}
            className="rounded-md border border-border bg-transparent px-3 py-2 text-sm text-charcoal dark:border-darkborder dark:text-white"
          >
            <option value="all">All schools{schools ? ` (${schools.length})` : ""}</option>
            {(schools || []).map((school) => (
              <option key={school.teamId} value={school.name}>{school.name}</option>
            ))}
          </select>
          <button
            type="button"
            onClick={() => run(false)}
            disabled={!schools || running}
            className="rounded-md border border-border px-4 py-2 text-sm font-semibold text-charcoal transition hover:bg-border/30 disabled:cursor-not-allowed disabled:opacity-60 dark:border-darkborder dark:text-white dark:hover:bg-white/10"
          >
            {running && !result?.applied ? "Checking..." : "Check rosters"}
          </button>
          {result && !result.applied && changes > 0 && (
            <button
              type="button"
              onClick={() => run(true)}
              disabled={running}
              className="rounded-md bg-burnt px-4 py-2 text-sm font-semibold text-white shadow-card transition hover:-translate-y-0.5 disabled:cursor-not-allowed disabled:opacity-60"
            >
              {running ? "Importing..." : `Import ${plural(changes, ["player", "players"])}`}
            </button>
          )}
          {running && <span className="text-sm text-textSecondary">{progress.done + 1} of {progress.total}: {progress.name}</span>}
        </div>
        {error && <p className="text-sm text-danger">{error}</p>}
        {result && (
          <div className="space-y-2">
            <p className={`rounded-md px-3 py-2 text-sm ${result.applied ? "bg-success/10 text-success" : "bg-border/40 text-textPrimary dark:text-white"}`}>
              {result.applied ? "Imported" : "Checked"} {plural(result.schools, ["school", "schools"])}: {plural(result.updated, ["player", "players"])} {result.applied ? "updated" : "to update"},{" "}
              {result.created.length} {result.applied ? "added" : "to add"}, {result.unchanged} already up to date.
            </p>
            {result.created.length > 0 && (
              <details className="text-sm text-textPrimary dark:text-white">
                <summary className="cursor-pointer font-semibold">{result.applied ? "Added" : "Will add"} ({result.created.length})</summary>
                <ul className="mt-1 space-y-0.5 text-textSecondary">
                  {result.created.map((player) => (
                    <li key={`${player.school}-${player.name}`}>
                      {player.name} · {player.position} {player.classYear} · {player.school}{player.from ? ` (from ${player.from})` : " (new player)"}
                    </li>
                  ))}
                </ul>
              </details>
            )}
            {result.skipped.length > 0 && <Warning>Skipped, needs a look: {result.skipped.join("; ")}.</Warning>}
            {result.missing.length > 0 && <Warning>On your roster but not in {source || "the sync"} (check the spelling): {result.missing.join(", ")}.</Warning>}
          </div>
        )}
      </div>
    </Card>
  );
}

function RecruitingSection({ recruiting, checked, onToggle }) {
  const count = recruiting.new + recruiting.changed;
  return (
    <SectionCard
      title="Recruiting classes"
      hint="National class rankings for every school: rank, points, commits and star counts. NIL spent is never changed."
      count={count}
      checked={checked}
      onToggle={onToggle}
    >
      <p className="text-sm text-textPrimary dark:text-white">
        <span className="font-semibold">{recruiting.classYear} class</span>
        <span className="text-textSecondary">
          {" "}· as of {recruiting.stage || "the latest capture"}{recruiting.finalized ? "" : ", not final yet"}
          {recruiting.new > 0 && ` · ${recruiting.new} not saved yet`}
          {recruiting.changed > 0 && ` · ${recruiting.changed} changed since you saved them`}
          {recruiting.same > 0 && ` · ${recruiting.same} up to date`}
        </span>
      </p>
      {recruiting.new > 0 && recruiting.top?.length > 0 && <p className="text-xs text-textSecondary">{recruiting.top.join("  ")} …</p>}
      {recruiting.unmatchedSchools?.length > 0 && <Warning>Schools not in your list, skipped: {recruiting.unmatchedSchools.join(", ")}.</Warning>}
    </SectionCard>
  );
}

function SigningsSection({ signings, source, checked, onToggle }) {
  const [showAll, setShowAll] = useState(false);
  const schools = showAll ? signings.schools : signings.schools.slice(0, 12);
  return (
    <SectionCard
      title="Signings"
      hint="Where every high school recruit signed, for every school. A signing you've already saved is never changed or moved."
      count={signings.new}
      checked={checked}
      onToggle={onToggle}
    >
      {signings.stage == null ? (
        <p className="text-xs text-textSecondary">{source} hasn&rsquo;t read the recruits this season yet.</p>
      ) : (
        <p className="text-sm text-textSecondary">
          As of {signings.stage}
          {signings.new > 0 && ` · saved under the week each one committed, or ${WEEK_NAMES[signings.weekNumber] || `Week ${signings.weekNumber}`} when that isn't given`}
          {signings.new > 0 && ` · ${plural(signings.schools.length, ["school", "schools"])}`}
        </p>
      )}
      <ul className="space-y-0.5 text-sm text-textPrimary dark:text-white">
        {schools.map((school) => (
          <li key={school.team}>
            <span className={school.coached ? "font-semibold text-burnt" : "font-semibold"}>{school.team}</span>
            <span className="text-textSecondary">
              {" "}· {school.count} · {school.top.join(", ")}
              {school.count > school.top.length ? ", …" : ""}
            </span>
          </li>
        ))}
      </ul>
      {signings.schools.length > 12 && (
        <button type="button" onClick={() => setShowAll((s) => !s)} className="text-xs text-burnt hover:underline">
          {showAll ? "Show fewer" : `Show all ${signings.schools.length} schools`}
        </button>
      )}
      {signings.differs.map((row) => (
        <Warning key={row.rank}>
          {row.recruit} (#{row.rank}): saved as signed with {row.savedWith}, {source} says {row.school}. Not changed.
        </Warning>
      ))}
      {signings.same > 0 && <p className="text-xs text-textSecondary">{signings.same} signings already saved.</p>}
      {signings.missingRecruits > 0 && <Warning>{signings.missingRecruits} signed recruits aren&rsquo;t in the recruit pool, skipped.</Warning>}
      {signings.unmatched?.length > 0 && <Warning>Schools not in your list, skipped: {signings.unmatched.join(", ")}.</Warning>}
    </SectionCard>
  );
}

function AwardsSection({ awards, source, checked, onToggle }) {
  return (
    <SectionCard
      title="Award winners"
      hint="The season's award winners, matched to players on the winning school's roster. A winner you've already saved is never changed."
      count={awards.new.length}
      checked={checked}
      onToggle={onToggle}
    >
      <ul className="space-y-1 text-sm text-textPrimary dark:text-white">
        {awards.new.map((winner) => (
          <li key={winner.award}>
            <span className="font-semibold">{winner.award}</span>
            <span className="text-textSecondary"> · {winner.winner} ({winner.position}, {winner.school})</span>
          </li>
        ))}
      </ul>
      {awards.differs.map((winner) => (
        <Warning key={winner.award}>
          {winner.award}: you have {winner.saved}, {source} says {winner.winner}. Not changed.
        </Warning>
      ))}
      {awards.held.map((winner) => (
        <Warning key={winner.award}>
          Held back: {winner.award} ({winner.winner}, {winner.school}). {winner.reason}.
        </Warning>
      ))}
      {awards.same > 0 && <p className="text-xs text-textSecondary">{awards.same} winners already saved.</p>}
      {awards.state !== "available" && <p className="text-xs text-textSecondary">Awards aren&rsquo;t out yet ({awards.state}).</p>}
    </SectionCard>
  );
}

function WeeklySection({ weekly, source, checked, onToggle }) {
  const count = weekly.new.reduce((sum, week) => sum + week.winners.length, 0);
  return (
    <SectionCard
      title="Players of the Week"
      hint="National winners plus your conference's, matched to players on the winning school's roster. A winner you've already saved is never changed."
      count={count}
      checked={checked}
      onToggle={onToggle}
    >
      <ul className="space-y-2 text-sm text-textPrimary dark:text-white">
        {weekly.new.map((week) => (
          <li key={week.weekNumber}>
            <span className="font-semibold">{WEEK_NAMES[week.weekNumber] || `Week ${week.weekNumber}`}</span>
            <ul className="mt-1 space-y-0.5">
              {week.winners.map((winner) => (
                <li key={winner.slot} className="text-textSecondary">
                  <span className="text-textPrimary dark:text-white">{winner.slot}</span> · {winner.winner} ({winner.position}, {winner.school})
                  {winner.statLine && <span className="block text-xs">{winner.statLine}</span>}
                </li>
              ))}
            </ul>
          </li>
        ))}
      </ul>
      {weekly.differs.map((winner) => (
        <Warning key={`${winner.weekNumber}-${winner.slot}`}>
          {WEEK_NAMES[winner.weekNumber] || `Week ${winner.weekNumber}`} {winner.slot}: you have {winner.saved}, {source} says {winner.winner}. Not changed.
        </Warning>
      ))}
      {weekly.held.map((winner) => (
        <Warning key={`${winner.weekNumber}-${winner.slot}`}>
          Held back: {WEEK_NAMES[winner.weekNumber] || `Week ${winner.weekNumber}`} {winner.slot} ({winner.winner}, {winner.school}). {winner.reason}.
        </Warning>
      ))}
      {weekly.same > 0 && <p className="text-xs text-textSecondary">{weekly.same} winners already saved.</p>}
    </SectionCard>
  );
}

const RATING_LABELS = { overall: "OVR", offense: "OFF", defense: "DEF", prestige: "Prestige" };

function ConferencesSection({ conferences, checked, onToggle }) {
  const moves = conferences.changed.filter((team) => !team.divisionOnly);
  const divisionOnly = conferences.changed.filter((team) => team.divisionOnly);
  const line = (team) => (
    <li key={team.team}>
      <span className={team.coached ? "font-semibold text-burnt" : "font-semibold"}>{team.team}</span>
      <span className="text-textSecondary"> · {team.from} → {team.to}</span>
    </li>
  );
  return (
    <SectionCard
      title="Conferences"
      hint="Each school's conference and division, as the game has them now (updated when the league advances). These replace what you've saved; schools the API doesn't list, like FCS teams, aren't touched."
      count={conferences.changed.length}
      checked={checked}
      onToggle={onToggle}
    >
      {moves.length > 0 && (
        <>
          <p className="text-xs font-semibold uppercase tracking-wide text-textSecondary">New conference</p>
          <ul className="space-y-0.5 text-sm text-textPrimary dark:text-white">{moves.map(line)}</ul>
        </>
      )}
      {divisionOnly.length > 0 && (
        <>
          <p className="text-xs font-semibold uppercase tracking-wide text-textSecondary">Division only</p>
          <ul className="space-y-0.5 text-sm text-textPrimary dark:text-white">{divisionOnly.map(line)}</ul>
        </>
      )}
      {conferences.same > 0 && <p className="text-xs text-textSecondary">{conferences.same} schools already up to date.</p>}
      {conferences.unmatched?.length > 0 && <Warning>Schools not in your list, skipped: {conferences.unmatched.join(", ")}.</Warning>}
    </SectionCard>
  );
}

function TeamRatingsSection({ ratings, checked, onToggle }) {
  const count = ratings.new + ratings.changed.length;
  return (
    <SectionCard
      title="Team ratings"
      hint="Each school's overall, offense, defense and prestige, as the game has them now. These replace the ratings you've saved; the starter-based ratings are separate and not touched."
      count={count}
      checked={checked}
      onToggle={onToggle}
    >
      <ul className="space-y-0.5 text-sm text-textPrimary dark:text-white">
        {ratings.changed.map((team) => (
          <li key={team.team}>
            <span className={team.coached ? "font-semibold text-burnt" : "font-semibold"}>{team.team}</span>
            <span className="text-textSecondary">
              {" "}· {Object.entries(team.changes).map(([field, { from, to }]) => `${RATING_LABELS[field] || field} ${from ?? "none"} → ${to}`).join(", ")}
            </span>
          </li>
        ))}
      </ul>
      {ratings.same > 0 && <p className="text-xs text-textSecondary">{ratings.same} teams already up to date.</p>}
      {ratings.unmatched?.length > 0 && <Warning>Schools not in your list, skipped: {ratings.unmatched.join(", ")}.</Warning>}
    </SectionCard>
  );
}

function PortalSection({ portal, checked, onToggle }) {
  return (
    <SectionCard
      title="Transfer portal"
      hint="Every player who entered the portal, matched to your rosters (by name and the school he left on Dynasty API), and flagged as in the portal. Your players uploaded as transfers who never entered were talked into staying, and move to staying. Ratings come from the roster import."
      count={portal.new + portal.stayed.length}
      checked={checked}
      onToggle={onToggle}
    >
      <p className="text-sm text-textPrimary dark:text-white">
        <span className="font-semibold">{portal.entries} players entered</span>
        <span className="text-textSecondary">
          {portal.stage && ` · as of ${portal.stage}`}
          {portal.new > 0 && ` · ${portal.new} not flagged yet`}
          {portal.flagged > 0 && ` · ${portal.flagged} already flagged`}
        </span>
      </p>
      {portal.coached.length > 0 && (
        <ul className="space-y-0.5 text-sm text-textPrimary dark:text-white">
          {portal.coached.map((player) => (
            <li key={`${player.team}-${player.name}`}>
              <span className="font-semibold">{player.team}</span>
              <span className="text-textSecondary">
                {" "}· {player.name} ({player.position}, {player.classYear}, {player.overall} OVR) · {player.stars}★, #{player.nationalRank} in the portal
              </span>
            </li>
          ))}
        </ul>
      )}
      {portal.stayed.length > 0 && (
        <div className="space-y-0.5">
          <p className="text-sm font-semibold text-textPrimary dark:text-white">Persuaded to stay (uploaded as transfers, never entered)</p>
          <ul className="space-y-0.5 text-sm text-textPrimary dark:text-white">
            {portal.stayed.map((player) => (
              <li key={`${player.team}-${player.name}`}>
                <span className="font-semibold">{player.team}</span>
                <span className="text-textSecondary">
                  {" "}· {player.name} ({player.position}, {player.classYear}, {player.overall} OVR)
                </span>
              </li>
            ))}
          </ul>
        </div>
      )}
      {portal.unmatched > 0 && <Warning>{portal.unmatched} entries don&rsquo;t match a player on your rosters; run the roster import first.</Warning>}
    </SectionCard>
  );
}

function SigningDaySection({ signingDay, source, checked, onToggle }) {
  const { transfers, overalls } = signingDay;
  return (
    <SectionCard
      title="Signing day details"
      hint={`For your coached programs, read from ${source}'s ${signingDay.year} rosters: players who were on another school's roster this season are saved as transfer signings, and your high school signees get their overall. Feeds the Signing Day Breakdown.`}
      count={signingDay.available ? transfers.new + overalls.new : 0}
      checked={checked}
      onToggle={onToggle}
    >
      {!signingDay.available ? (
        <p className="text-sm text-textSecondary">{signingDay.message}</p>
      ) : (
        <>
          <p className="text-sm text-textPrimary dark:text-white">
            <span className="font-semibold">{plural(transfers.new, ["transfer", "transfers"])} in</span>
            <span className="text-textSecondary">
              {signingDay.stage && ` · from the ${signingDay.year} ${signingDay.stage} rosters`}
              {transfers.same > 0 && ` · ${transfers.same} already saved`}
            </span>
          </p>
          {transfers.teams.map((team) => (
            <div key={team.team} className="space-y-0.5">
              <p className="text-sm font-semibold text-textPrimary dark:text-white">
                {team.team} <span className="font-normal text-textSecondary">· {team.players.length}</span>
              </p>
              <ul className="space-y-0.5 text-sm text-textSecondary">
                {team.players.map((player) => (
                  <li key={`${team.team}-${player.name}-${player.from}`}>
                    {player.name} ({player.position}, {player.overall ?? "?"} OVR) from {player.from}
                    {player.stars != null && ` · ${player.stars}★`}
                    {player.nationalRank != null && `, #${player.nationalRank} in the portal`}
                  </li>
                ))}
              </ul>
            </div>
          ))}
          <p className="text-sm text-textPrimary dark:text-white">
            <span className="font-semibold">{plural(overalls.new, ["high school overall", "high school overalls"])}</span>
            {overalls.already > 0 && <span className="text-textSecondary"> · {overalls.already} already entered</span>}
          </p>
          {overalls.teams.map((team) => (
            <p key={team.team} className="text-sm text-textSecondary">
              <span className="font-semibold text-textPrimary dark:text-white">{team.team}</span> ·{" "}
              {team.players.map((player) => `${player.name} (${player.position}) ${player.overall}`).join(", ")}
            </p>
          ))}
          {overalls.unmatched.length > 0 && (
            <Warning>
              No single match on the {signingDay.year} roster, enter by hand in Recruit Overalls:{" "}
              {overalls.unmatched.map((row) => `${row.name} (${row.position}, ${row.team})`).join(", ")}.
            </Warning>
          )}
        </>
      )}
    </SectionCard>
  );
}

function HeismanSection({ heisman, checked, onToggle }) {
  const count = heisman.filter((week) => week.status === "new").length;
  return (
    <SectionCard
      title="Heisman Watch"
      hint="The game's Heisman Watch top 4 for each week Dynasty API has read. A week you've already saved is never changed."
      count={count}
      checked={checked}
      onToggle={onToggle}
    >
      <ul className="space-y-1 text-sm text-textPrimary dark:text-white">
        {heisman.map((week) => (
          <li key={week.weekNumber}>
            <span className="font-semibold">{WEEK_NAMES[week.weekNumber] || `Week ${week.weekNumber}`}</span>
            <span className="text-textSecondary">
              {" "}· {week.status === "same" ? "already saved" : week.status === "new" ? week.players.join(", ") : week.status}
            </span>
            {week.status === "differs" && <Warning>You saved {week.saved.join(", ")}; Dynasty API has {week.players.join(", ")}. Not changed.</Warning>}
            {week.unmatched.length > 0 && <Warning>Not on your rosters (run the roster import): {week.unmatched.join(", ")}.</Warning>}
          </li>
        ))}
      </ul>
    </SectionCard>
  );
}

function TeamStatsSection({ teamStats, checked, onToggle }) {
  const count = teamStats.reduce((sum, week) => sum + week.new + week.changed, 0);
  return (
    <SectionCard
      title="Team Stats"
      hint="Every FBS team's season totals (the game's Team Stats screen) as of each week Dynasty API has read. The current week's numbers are brought up to date as more games come in."
      count={count}
      checked={checked}
      onToggle={onToggle}
    >
      <ul className="space-y-1 text-sm text-textPrimary dark:text-white">
        {teamStats.map((week) => (
          <li key={week.weekNumber}>
            <span className="font-semibold">Through {WEEK_NAMES[week.weekNumber] || `Week ${week.weekNumber}`}</span>
            <span className="text-textSecondary">
              {" "}·{" "}
              {week.status === "same"
                ? `already saved (${week.teams} teams)`
                : [week.new > 0 && `${week.new} new`, week.changed > 0 && `${week.changed} updated`].filter(Boolean).join(", ")}
            </span>
            {week.unmatched.length > 0 && <Warning>No school by this name, skipped: {week.unmatched.join(", ")}.</Warning>}
          </li>
        ))}
      </ul>
    </SectionCard>
  );
}

function BowlProjectionsSection({ projections, checked, onToggle }) {
  const week = WEEK_NAMES[projections.weekNumber] || `Week ${projections.weekNumber}`;
  return (
    <SectionCard
      title="Bowl projections"
      hint="The game's projected bowl and playoff matchups, saved once a week from Week 10 until the bowls are set. The real bowl games then come in with the results."
      count={projections.status === "new" ? projections.bowls : 0}
      checked={checked}
      onToggle={onToggle}
    >
      <p className="text-sm text-textPrimary dark:text-white">
        <span className="font-semibold">{week}</span>
        <span className="text-textSecondary"> · {plural(projections.bowls, ["game", "games"])}{projections.status === "same" ? " · already saved" : ""}</span>
      </p>
      <ul className="space-y-0.5 text-sm text-textSecondary">
        {projections.ours.map((game) => <li key={game}>{game}</li>)}
      </ul>
      {projections.status === "differs" && <Warning>The game&rsquo;s projections differ from the ones saved for this week. Not changed.</Warning>}
      {projections.unmatched.length > 0 && <Warning>No school by this name: {projections.unmatched.join(", ")}.</Warning>}
    </SectionCard>
  );
}

function RecruitInterestSection({ recruitInterest, checked, onToggle }) {
  const count = recruitInterest.reduce((sum, period) => sum + (period.status === "new" ? period.recruits : period.changed), 0);
  return (
    <SectionCard
      title="Recruit Interest"
      hint="Every recruit's top 5 schools (with each school's influence) and recruiting stage, saved once a week so the Recruits page can show how interest moved. The current week is brought up to date until the league advances."
      count={count}
      checked={checked}
      onToggle={onToggle}
    >
      <ul className="space-y-1 text-sm text-textPrimary dark:text-white">
        {recruitInterest.map((period) => (
          <li key={period.label}>
            <span className="font-semibold">{period.weekNumber != null ? WEEK_NAMES[period.weekNumber] || `Week ${period.weekNumber}` : period.label}</span>
            <span className="text-textSecondary">
              {" "}·{" "}
              {period.status === "same"
                ? `already saved (${period.recruits.toLocaleString()} recruits)`
                : period.status === "new"
                  ? `${period.recruits.toLocaleString()} recruits`
                  : `${period.changed.toLocaleString()} updated`}
            </span>
          </li>
        ))}
      </ul>
    </SectionCard>
  );
}

function InjuriesSection({ injuries, checked, onToggle }) {
  const [showAll, setShowAll] = useState(false);
  const coached = injuries.new.filter((row) => row.coached);
  const others = injuries.new.filter((row) => !row.coached);
  const line = (row) => (
    <li key={`${row.player}-${row.description}`}>
      <span className={row.coached ? "font-semibold text-burnt" : "font-semibold"}>{row.player}</span>
      <span className="text-textSecondary"> · {row.description} · out {plural(row.weeksOut, ["week", "weeks"])} (hurt in Week {row.gameWeek})</span>
    </li>
  );
  return (
    <SectionCard
      title="Injuries"
      hint="Every injured player in the league, from his player card, saved against his team's last game. A player who already has an injury that hasn't healed is skipped."
      count={injuries.new.length}
      checked={checked}
      onToggle={onToggle}
    >
      {coached.length > 0 && <ul className="space-y-0.5 text-sm text-textPrimary dark:text-white">{coached.map(line)}</ul>}
      {others.length > 0 && (
        <>
          <button type="button" onClick={() => setShowAll((s) => !s)} className="text-xs text-burnt hover:underline">
            {showAll ? "Hide other teams" : `Show ${plural(others.length, ["injury", "injuries"])} on other teams`}
          </button>
          {showAll && <ul className="space-y-0.5 text-sm text-textPrimary dark:text-white">{others.map(line)}</ul>}
        </>
      )}
      {injuries.already > 0 && <p className="text-xs text-textSecondary">{plural(injuries.already, ["injury", "injuries"])} already saved.</p>}
      {injuries.noGame.length > 0 && <Warning>No earlier game to put these on: {injuries.noGame.join(", ")}.</Warning>}
      {injuries.unmatched.length > 0 && <Warning>Not on your rosters (run the roster import): {injuries.unmatched.join(", ")}.</Warning>}
    </SectionCard>
  );
}

function AllAmericansSection({ allAmericans, checked, onToggle }) {
  return (
    <SectionCard
      title="All-Americans"
      hint="The national All-American teams and your conferences' all-conference teams, preseason and final. An honor you've already saved is never changed."
      count={allAmericans.new}
      checked={checked}
      onToggle={onToggle}
    >
      <ul className="space-y-0.5 text-sm text-textPrimary dark:text-white">
        {allAmericans.groups.map((group) => (
          <li key={`${group.preseason}-${group.scope}-${group.tier}`}>
            <span className="font-semibold">{group.preseason ? "Preseason " : ""}{group.scope} {group.tier === 1 ? "1st" : "2nd"} team</span>
            <span className="text-textSecondary"> · {group.new} not saved yet</span>
          </li>
        ))}
      </ul>
      {allAmericans.same > 0 && <p className="text-xs text-textSecondary">{allAmericans.same} honors already saved.</p>}
      {allAmericans.differs.length > 0 && <Warning>Saved on a different team than Dynasty API has, not changed: {allAmericans.differs.join(", ")}.</Warning>}
      {allAmericans.unmatched > 0 && <Warning>{allAmericans.unmatched} players aren&rsquo;t on your rosters; run the roster import.</Warning>}
    </SectionCard>
  );
}

function DynastyRewiredSyncPage() {
  const { dynastyId, seasonId, year, error: seasonError } = useLatestSeason();
  const [preview, setPreview] = useState(null);
  const [checked, setChecked] = useState({ results: false, boxScores: false, rankings: false, recruiting: false, signings: false, awards: false, weekly: false, teamRatings: false, conferences: false, portal: false, signingDay: false, heisman: false, injuries: false, allAmericans: false, teamStats: false, recruitInterest: false, bowlProjections: false });
  const [narratives, setNarratives] = useState(true);
  const [narrativeErrors, setNarrativeErrors] = useState([]);
  const [loading, setLoading] = useState(false);
  const [importing, setImporting] = useState(false);
  const [error, setError] = useState(null);
  const [savedMessage, setSavedMessage] = useState(null);

  const acceptPreview = (next) => {
    setPreview(next);
    setChecked({
      results: next.results.newGames + next.results.scheduledGames + next.results.taggedGames + next.results.byeWeeks > 0,
      boxScores: next.boxScores.new.length > 0,
      rankings: next.rankings.some((item) => item.status === "new"),
      recruiting: next.recruiting.new + next.recruiting.changed > 0,
      signings: next.signings.new > 0,
      awards: next.awards.new.length > 0,
      weekly: next.weekly.new.length > 0,
      teamRatings: next.teamRatings.new + next.teamRatings.changed.length > 0,
      conferences: next.conferences.changed.length > 0,
      portal: next.portal.new + next.portal.stayed.length > 0,
      signingDay: next.signingDay.available && next.signingDay.transfers.new + next.signingDay.overalls.new > 0,
      heisman: (next.heisman || []).some((week) => week.status === "new"),
      injuries: (next.injuries?.new.length ?? 0) > 0,
      allAmericans: (next.allAmericans?.new ?? 0) > 0,
      teamStats: (next.teamStats || []).some((week) => week.status !== "same"),
      recruitInterest: (next.recruitInterest || []).some((period) => period.status !== "same"),
      bowlProjections: next.bowlProjections?.status === "new",
    });
  };

  const check = useCallback(async () => {
    setLoading(true);
    setError(null);
    try {
      acceptPreview(await fetchDynastyRewiredSync(dynastyId, seasonId));
    } catch (err) {
      setError(err.message);
    } finally {
      setLoading(false);
    }
  }, [dynastyId, seasonId]);

  useEffect(() => {
    if (dynastyId) check();
  }, [dynastyId, check]);

  const importSelected = async () => {
    const sections = Object.entries({ results: "results", boxScores: "box_scores", rankings: "rankings", recruiting: "recruiting", signings: "signings", awards: "awards", weekly: "weekly", teamRatings: "team_ratings", conferences: "conferences", portal: "portal", signingDay: "signing_day", heisman: "heisman", injuries: "injuries", allAmericans: "all_americans", teamStats: "team_stats", recruitInterest: "recruit_interest", bowlProjections: "bowl_projections" })
      .filter(([key]) => checked[key])
      .map(([, name]) => name);
    setImporting(true);
    setError(null);
    setNarrativeErrors([]);
    try {
      const { saved, preview: next } = await runDynastyRewiredSync(dynastyId, seasonId, sections, { narratives: checked.boxScores && narratives });
      setSavedMessage(
        [
          saved.results != null && plural(saved.results, ["game", "games"]),
          saved.byes > 0 && plural(saved.byes, ["bye week", "bye weeks"]),
          saved.boxScores != null && plural(saved.boxScores, SECTION_NOUNS.boxScores),
          saved.narratives > 0 && plural(saved.narratives, ["narrative summary", "narrative summaries"]),
          saved.rankings != null && plural(saved.rankings, SECTION_NOUNS.rankings),
          saved.recruiting != null && plural(saved.recruiting, SECTION_NOUNS.recruiting),
          saved.signings != null && plural(saved.signings, SECTION_NOUNS.signings),
          saved.awards != null && plural(saved.awards, SECTION_NOUNS.awards),
          saved.weekly != null && plural(saved.weekly, SECTION_NOUNS.weekly),
          saved.teamRatings != null && plural(saved.teamRatings, SECTION_NOUNS.teamRatings),
          saved.conferences != null && plural(saved.conferences, SECTION_NOUNS.conferences),
          saved.portal != null && plural(saved.portal, SECTION_NOUNS.portal),
          saved.signingDay != null && plural(saved.signingDay, SECTION_NOUNS.signingDay),
          saved.heisman != null && plural(saved.heisman, SECTION_NOUNS.heisman),
          saved.injuries != null && plural(saved.injuries, SECTION_NOUNS.injuries),
          saved.allAmericans != null && plural(saved.allAmericans, SECTION_NOUNS.allAmericans),
          saved.teamStats != null && plural(saved.teamStats, SECTION_NOUNS.teamStats),
          saved.recruitInterest != null && plural(saved.recruitInterest, SECTION_NOUNS.recruitInterest),
          saved.bowlProjections != null && plural(saved.bowlProjections, SECTION_NOUNS.bowlProjections),
        ]
          .filter(Boolean)
          .join(", "),
      );
      setNarrativeErrors(saved.narrativeErrors || []);
      acceptPreview(next);
    } catch (err) {
      setError(err.message);
    } finally {
      setImporting(false);
    }
  };

  const importableRankings = preview?.rankings.filter((item) => item.status === "new").length ?? 0;
  const source = preview?.source || "the league sync";
  const anyChecked = Object.values(checked).some(Boolean);

  return (
    <div className="mx-auto max-w-4xl space-y-6 px-4">
      <PageHeader
        title="League Sync"
        eyebrow="Dynasty Updates"
        actions={
          <div className="flex gap-2">
            <button
              type="button"
              onClick={check}
              disabled={loading || importing || !dynastyId}
              className="rounded-md border border-border px-3 py-2 text-sm text-charcoal transition hover:bg-border/30 disabled:opacity-60 dark:border-darkborder dark:text-white dark:hover:bg-white/10"
            >
              {loading ? "Checking..." : "Check again"}
            </button>
            <Link
              to="/dynasty/updates"
              className="rounded-md border border-border px-3 py-2 text-sm text-charcoal transition hover:bg-border/30 dark:border-darkborder dark:text-white dark:hover:bg-white/10"
            >
              Back
            </Link>
          </div>
        }
      />

      <p className="text-sm text-textSecondary">
        Reads {year} from {source}{preview?.stage ? ` (currently ${preview.stage})` : ""} and shows what&rsquo;s new before anything is saved.
        Scores and polls you&rsquo;ve already saved are never overwritten.
      </p>

      <AutoSyncStatus auto={preview?.auto} />

      {(seasonError || error) && <p className="text-sm text-danger">{seasonError || error}</p>}
      {savedMessage && <p className="rounded-md bg-success/10 px-3 py-2 text-sm text-success">Saved {savedMessage}.</p>}
      {narrativeErrors.length > 0 && (
        <Warning>Couldn&rsquo;t write the narrative summary for {narrativeErrors.join("; ")}. Its stats were saved; generate it from the game&rsquo;s page.</Warning>
      )}
      {loading && !preview && <p className="text-sm text-textSecondary">Checking the league sync (about 30 seconds, longer when there are new box scores to download)...</p>}

      {preview && (
        <>
          <ResultsSection results={preview.results} source={source} checked={checked.results} onToggle={() => setChecked((c) => ({ ...c, results: !c.results }))} />
          <BoxScoresSection
            boxScores={preview.boxScores}
            checked={checked.boxScores}
            onToggle={() => setChecked((c) => ({ ...c, boxScores: !c.boxScores }))}
            narratives={narratives}
            onToggleNarratives={() => setNarratives((n) => !n)}
          />
          <RankingsSection
            rankings={preview.rankings}
            source={source}
            importable={importableRankings}
            checked={checked.rankings}
            onToggle={() => setChecked((c) => ({ ...c, rankings: !c.rankings }))}
          />
          <RecruitingSection recruiting={preview.recruiting} checked={checked.recruiting} onToggle={() => setChecked((c) => ({ ...c, recruiting: !c.recruiting }))} />
          <SigningsSection signings={preview.signings} source={source} checked={checked.signings} onToggle={() => setChecked((c) => ({ ...c, signings: !c.signings }))} />
          <PortalSection portal={preview.portal} checked={checked.portal} onToggle={() => setChecked((c) => ({ ...c, portal: !c.portal }))} />
          <SigningDaySection signingDay={preview.signingDay} source={source} checked={checked.signingDay} onToggle={() => setChecked((c) => ({ ...c, signingDay: !c.signingDay }))} />
          <TeamRatingsSection ratings={preview.teamRatings} checked={checked.teamRatings} onToggle={() => setChecked((c) => ({ ...c, teamRatings: !c.teamRatings }))} />
          <ConferencesSection conferences={preview.conferences} checked={checked.conferences} onToggle={() => setChecked((c) => ({ ...c, conferences: !c.conferences }))} />
          <WeeklySection weekly={preview.weekly} source={source} checked={checked.weekly} onToggle={() => setChecked((c) => ({ ...c, weekly: !c.weekly }))} />
          <AwardsSection awards={preview.awards} source={source} checked={checked.awards} onToggle={() => setChecked((c) => ({ ...c, awards: !c.awards }))} />
          {preview.heisman && <HeismanSection heisman={preview.heisman} checked={checked.heisman} onToggle={() => setChecked((c) => ({ ...c, heisman: !c.heisman }))} />}
          {preview.injuries && <InjuriesSection injuries={preview.injuries} checked={checked.injuries} onToggle={() => setChecked((c) => ({ ...c, injuries: !c.injuries }))} />}
          {preview.allAmericans && (
            <AllAmericansSection allAmericans={preview.allAmericans} checked={checked.allAmericans} onToggle={() => setChecked((c) => ({ ...c, allAmericans: !c.allAmericans }))} />
          )}
          {preview.teamStats && <TeamStatsSection teamStats={preview.teamStats} checked={checked.teamStats} onToggle={() => setChecked((c) => ({ ...c, teamStats: !c.teamStats }))} />}
          {preview.recruitInterest && (
            <RecruitInterestSection recruitInterest={preview.recruitInterest} checked={checked.recruitInterest} onToggle={() => setChecked((c) => ({ ...c, recruitInterest: !c.recruitInterest }))} />
          )}
          {preview.bowlProjections && <BowlProjectionsSection projections={preview.bowlProjections} checked={checked.bowlProjections} onToggle={() => setChecked((c) => ({ ...c, bowlProjections: !c.bowlProjections }))} />}

          <div className="flex justify-end">
            <button
              type="button"
              onClick={importSelected}
              disabled={importing || loading || !anyChecked}
              className="rounded-md bg-burnt px-4 py-2 text-sm font-semibold text-white shadow-card transition hover:-translate-y-0.5 disabled:cursor-not-allowed disabled:opacity-60"
            >
              {importing ? (checked.boxScores && narratives ? "Importing and writing summaries..." : "Importing...") : "Import selected"}
            </button>
          </div>
        </>
      )}

      <RostersSection dynastyId={dynastyId} seasonId={seasonId} source={preview?.source} />
    </div>
  );
}

export default DynastyRewiredSyncPage;
