import { useEffect, useMemo, useState } from "react";
import { useParams, Link } from "react-router-dom";
import { clsx } from "clsx";
import PageHeader from "../components/PageHeader";
import Card from "../components/Card";
import { TeamLogo } from "../components/schedule/TeamVisuals";
import { fetchPollPredictor } from "../lib/apiClient";

const SELECT_CLASS =
  "w-full rounded-md border border-border bg-surface px-2 py-2 text-sm text-charcoal focus:outline-none dark:border-darkborder dark:bg-darksurface dark:text-white sm:w-64";

// The winners to go by: the scores the league data already has for games not marked played yet (`reported`, confirmed ones
// only), then the user's own picks on top. A pick of null is a filled-in result the user took back.
const reportedWinner = (game) =>
  !game.played && game.reported?.confirmed ? game.reported.homeScore > game.reported.awayScore : undefined;

const withReported = (games, picks) =>
  Object.fromEntries(
    games
      .map((game) => [game.key, game.key in picks ? picks[game.key] : reportedWinner(game)])
      .filter(([, homeWon]) => typeof homeWon === "boolean"),
  );

// Games the user says are over count like finished ones: `known` is { game key => whether the home team won }. Once a
// game's real result is in, that wins.
const applyKnown = (games, known) =>
  games.map((game) => (!game.played && game.key in known ? { ...game, played: true, homeWon: known[game.key] } : game));

// The results the user set, kept in this browser for the week they belong to. Storage can be blocked or full; the page
// then just forgets them on reload.
const storageKey = (seasonId) => `top25-known-results-${seasonId}`;

function loadKnown(seasonId, week) {
  try {
    const saved = JSON.parse(localStorage.getItem(storageKey(seasonId)));
    return saved?.week === week ? saved.known : {};
  } catch {
    return {};
  }
}

function saveKnown(seasonId, week, known) {
  try {
    if (Object.keys(known).length > 0) localStorage.setItem(storageKey(seasonId), JSON.stringify({ week, known }));
    else localStorage.removeItem(storageKey(seasonId));
  } catch {
    // Nothing to do: see above.
  }
}

const ordinalMove = (from, to) => (from === to ? "no change" : `${to < from ? "up" : "down"} ${Math.abs(from - to)}`);

const gameOf = (games, name) => games.find((game) => game.home === name || game.away === name);

// The best, worst and likely rank for a team this week, given its own result (`won`; ignored on a bye). The server sends
// each team's points for a win, a loss and a bye (PollPredictor). A game only moves the two teams in it, so the best case
// is each game's better result for our team on its own, whichever leaves fewer teams above it, and the worst case is the
// other one. `swings` are the open games where the result matters.
function findRange({ teams, games }, name, won) {
  const byName = Object.fromEntries(teams.map((team) => [team.name, team]));
  const team = byName[name];
  const ownGame = gameOf(games, name);
  const playing = new Set(games.flatMap((game) => [game.home, game.away]));
  const points = !ownGame ? team.ifBye : won ? team.ifWin : team.ifLoss;

  const isAbove = (other, otherWon) =>
    Boolean(byName[other]) && (otherWon ? byName[other].ifWin : byName[other].ifLoss) > points;
  const above = (game, homeWon) => [
    ...(isAbove(game.home, homeWon) ? [game.home] : []),
    ...(isAbove(game.away, !homeWon) ? [game.away] : []),
  ];

  // Teams above ours whatever else happens: on a bye, or our opponent, who can finish above us even after losing to us.
  const fixed = teams.filter((other) => !playing.has(other.name) && other.name !== name && other.ifBye > points).map((other) => other.name);
  if (ownGame) {
    const opponent = ownGame.home === name ? ownGame.away : ownGame.home;
    if (isAbove(opponent, !won)) fixed.push(opponent);
  }

  let best = fixed.length + 1;
  let worst = fixed.length + 1;
  let likely = fixed.length + 1;
  const swings = [];

  games
    .filter((game) => game !== ownGame)
    .forEach((game) => {
      const expected = game.played ? game.homeWon : game.homeFavored;
      const ifHome = above(game, true);
      const ifAway = above(game, false);
      const matters = !game.played && ifHome.length !== ifAway.length;
      const bestHomeWon = matters ? ifHome.length < ifAway.length : expected;

      best += (bestHomeWon ? ifHome : ifAway).length;
      worst += game.played ? (expected ? ifHome : ifAway).length : Math.max(ifHome.length, ifAway.length);
      likely += (expected ? ifHome : ifAway).length;
      if (matters) swings.push({ key: game.key, home: game.home, away: game.away, bestHomeWon, homeFavored: expected });
    });

  const rankOf = (other) => byName[other]?.rank ?? 999;
  return {
    team,
    best,
    worst,
    likely,
    swings: swings.sort((x, y) => Math.min(rankOf(x.home), rankOf(x.away)) - Math.min(rankOf(y.home), rankOf(y.away))),
    byName,
  };
}

// Where each team stands in the race for its conference title game: { name => clinched | favored | alive | out }. The server
// lists the finalists under every combination of the conference games left (ConferenceTitleRaces). Only decided results
// (`results`, from projectPoll) rule combinations out; a game that's still a guess just picks the favored teams. A team with
// no entry has no title game, or too many games left to tell.
function titleStatuses(races, results, games) {
  const homeOf = Object.fromEntries(games.map((game) => [game.key, game.home]));
  const statuses = {};

  races.forEach((race) => {
    const picks = race.games.map((game) => results[homeOf[game.key]] ?? { won: game.homeFavored, decided: false });
    const fits = race.byResult.filter((_, bits) => picks.every((pick, n) => !pick.decided || pick.won === Boolean((bits >> n) & 1)));
    const outcomes = [...new Set(fits)].map((index) => race.outcomes[index]);
    const likely = race.outcomes[race.byResult[picks.reduce((bits, pick, n) => bits | (pick.won ? 1 << n : 0), 0)]];

    race.teams.forEach((name) => {
      if (outcomes.every(({ finalists, possible }) => finalists.includes(name) && !possible.includes(name))) statuses[name] = "clinched";
      else if (likely.finalists.includes(name)) statuses[name] = "favored";
      else if (outcomes.some(({ finalists, possible }) => finalists.includes(name) || possible.includes(name))) statuses[name] = "alive";
      else statuses[name] = "out";
    });
  });
  return statuses;
}

// The next Top 25: every team's points after its own result, in order. Open games go to the favorite, except the picked
// team's, which follows its win/lose switch, so its place here is always its "If favorites win" rank.
function projectPoll({ teams, games, titleRaces }, name, won) {
  const results = {};
  games.forEach((game) => {
    const own = game.home === name || game.away === name;
    const expected = game.played ? game.homeWon : game.homeFavored;
    const homeWon = own ? won === (game.home === name) : expected;
    const decided = game.played && homeWon === game.homeWon;
    results[game.home] = { won: homeWon, opponent: game.away, decided };
    results[game.away] = { won: !homeWon, opponent: game.home, decided };
  });

  const ranked = teams
    .map((team) => {
      const result = results[team.name];
      return { ...team, result, points: !result ? team.ifBye : result.won ? team.ifWin : team.ifLoss };
    })
    .sort((a, b) => b.points - a.points)
    .map((team, index) => ({ ...team, projected: index + 1 }));

  // Where a team projected to lose an open game lands if it wins instead (its opponent then loses).
  const rankWithWin = (team) =>
    1 +
    ranked.filter((other) => other.name !== team.name && (other.name === team.result.opponent ? other.ifLoss : other.points) > team.ifWin)
      .length;
  const outside = ranked.slice(25);
  const waiting = outside
    .filter((team) => team.result && !team.result.decided && !team.result.won)
    .map((team) => ({ ...team, withWin: rankWithWin(team) }))
    .filter((team) => team.withWin <= 25);

  return {
    titles: titleStatuses(titleRaces ?? [], results, games),
    top: ranked.slice(0, 25),
    // Out only because an open game was given to the other team: in the Top 25 if they win it.
    waiting,
    dropped: outside.filter((team) => team.rank <= 25 && !waiting.some((other) => other.name === team.name)),
    open: games.filter((game) => !results[game.home].decided).length,
  };
}

function CardHeader({ title, children }) {
  return (
    <div className="flex items-center justify-between gap-2 border-b border-border bg-charcoal px-4 py-3 text-white dark:border-darkborder">
      <h3 className="font-varsity text-lg uppercase tracking-[0.06em]">{title}</h3>
      {children}
    </div>
  );
}

function CoachedIcon() {
  return <i className="fa-solid fa-gamepad shrink-0 text-[10px] text-burnt/80" title="User-coached" />;
}

function TeamName({ name, team }) {
  return (
    <span className="inline-flex items-center gap-1.5">
      {team && <span className="text-textSecondary">#{team.rank}</span>}
      {name}
      {team?.coached && <CoachedIcon />}
    </span>
  );
}

// The team's own result: a switch until it's played, then just what happened.
function OwnResult({ team, ownGame, won, setWon, byName, championships }) {
  if (!ownGame) {
    return (
      <p className="text-sm text-textSecondary">
        {team.name} {championships ? "isn’t in a championship game" : "is on a bye"}.
      </p>
    );
  }

  const opponent = ownGame.home === team.name ? ownGame.away : ownGame.home;
  const label = byName[opponent] ? `#${byName[opponent].rank} ${opponent}` : opponent;
  if (ownGame.played) {
    return (
      <p className="text-sm text-textSecondary">
        {team.name} already {won ? "beat" : "lost to"} {label}.
      </p>
    );
  }

  return (
    <div className="flex flex-wrap items-center gap-2 text-sm text-textSecondary">
      {[true, false].map((outcome) => (
        <button
          key={String(outcome)}
          type="button"
          onClick={() => setWon(outcome)}
          aria-pressed={won === outcome}
          className={clsx(
            "rounded-md border px-3 py-2 transition",
            won === outcome
              ? "border-burnt bg-burnt/10 font-semibold text-textPrimary dark:text-white"
              : "border-border hover:bg-border/30 dark:border-darkborder dark:hover:bg-white/10",
          )}
        >
          {outcome ? "If they win" : "If they lose"}
        </button>
      ))}
      <span>
        {championships || ownGame.home === team.name ? "vs" : "at"} {label}
      </span>
    </div>
  );
}

function RankFigure({ label, rank, from, before, className }) {
  return (
    <div>
      <div className="text-xs text-textSecondary">{label}</div>
      <div className={clsx("font-varsity text-4xl sm:text-5xl", className)}>#{rank}</div>
      <div className="text-xs text-textSecondary">
        {ordinalMove(from, rank)}
        {before !== rank && `, was #${before} before your results`}
      </div>
    </div>
  );
}

// `before` is the same team's range without the results the user set. After a win the question is how high they can get;
// after a loss, how far they can fall, so the list of results follows.
function RankRange({ result, before, ownGame, won, setWon, championships }) {
  const { team, best, worst, likely, swings, byName } = result;
  const falling = Boolean(ownGame) && !won;
  const target = falling ? worst : best;
  const results = swings.map((game) => {
    const homeWon = falling ? !game.bestHomeWon : game.bestHomeWon;
    return {
      key: game.key,
      winner: homeWon ? game.home : game.away,
      loser: homeWon ? game.away : game.home,
      upset: homeWon !== game.homeFavored,
    };
  });
  const upsets = results.filter((game) => game.upset).length;
  const plain = "text-textPrimary dark:text-white";

  return (
    <Card className="overflow-hidden">
      <CardHeader title={team.name}>
        <span className="text-xs text-white/70">
          Now #{team.rank} ({team.wins}-{team.losses})
        </span>
      </CardHeader>
      <div className="border-b border-border p-4 dark:border-darkborder">
        <OwnResult team={team} ownGame={ownGame} won={won} setWon={setWon} byName={byName} championships={championships} />
      </div>
      <div className="grid grid-cols-3 gap-3 p-4">
        <RankFigure label="Highest" rank={best} from={team.rank} before={before.best} className={falling ? plain : "text-burnt"} />
        <RankFigure label="If favorites win" rank={likely} from={team.rank} before={before.likely} className={plain} />
        <RankFigure label="Lowest" rank={worst} from={team.rank} before={before.worst} className={falling ? "text-burnt" : plain} />
      </div>

      <div className="border-t p-4 dark:border-darkborder">
        <h4 className="mb-2 text-sm font-semibold text-textPrimary dark:text-white">
          {results.length === 0 && "No other result can move them"}
          {results.length > 0 && (falling ? `Results that would drop them to #${target}` : `Results needed to reach #${target}`)}
        </h4>
        {results.length > 0 && (
          <>
            <ul className="space-y-1.5 text-sm">
              {results.map((game) => (
                <li key={game.key} className="flex flex-wrap items-center gap-x-1.5">
                  <span className="font-semibold text-textPrimary dark:text-white">
                    <TeamName name={game.winner} team={byName[game.winner]} />
                  </span>
                  <span className="text-textSecondary">over</span>
                  <span className="text-textSecondary">
                    <TeamName name={game.loser} team={byName[game.loser]} />
                  </span>
                  {game.upset && <span className="rounded bg-warning/20 px-1.5 text-xs text-textPrimary dark:text-white">Upset</span>}
                </li>
              ))}
            </ul>
            <p className="mt-3 text-xs text-textSecondary">
              {upsets === 0 ? "All of these are the favorite winning." : `${upsets} of ${results.length} would be an upset by team overall.`}
            </p>
          </>
        )}
      </div>
    </Card>
  );
}

function Movement({ from, to }) {
  if (from > 25) return <span className="font-semibold text-burnt">New</span>;
  if (from === to) return <span className="text-textSecondary" aria-label="No change">&ndash;</span>;
  const up = to < from;
  return (
    <span className={clsx("whitespace-nowrap", up ? "text-success" : "text-danger")} aria-label={ordinalMove(from, to)}>
      <i className={clsx("fa-solid text-[10px]", up ? "fa-caret-up" : "fa-caret-down")} /> {Math.abs(from - to)}
    </span>
  );
}

function resultText({ result }, byName, championships) {
  if (!result) return championships ? "No game" : "Bye";
  const { won, decided, opponent } = result;
  const verb = decided ? (won ? "Beat" : "Lost to") : won ? "If they beat" : "If they lose to";
  return `${verb} ${byName[opponent]?.rank <= 25 ? `#${byName[opponent].rank} ` : ""}${opponent}`;
}

const TITLE_BADGES = {
  clinched: { label: "Clinched", title: "In the conference title game", className: "bg-success/15 text-success dark:bg-success/30 dark:text-white" },
  favored: { label: "Favored", title: "In the conference title game if the open games go as projected", className: "bg-burnt/15 text-burnt" },
  alive: { label: "Still in", title: "Can still reach the conference title game", className: "bg-warning/20 text-textPrimary dark:text-white" },
  out: { label: "Out", title: "Can’t reach the conference title game", className: "bg-border/50 text-textSecondary dark:bg-white/10" },
};

function TitleBadge({ status }) {
  const badge = TITLE_BADGES[status];
  if (!badge) return null;
  return (
    <span title={badge.title} className={clsx("shrink-0 whitespace-nowrap rounded px-1.5 text-[11px] font-medium", badge.className)}>
      <span className="hidden sm:inline" aria-hidden="true">
        <i className="fa-solid fa-trophy mr-1 text-[9px]" />
      </span>
      {badge.label}
    </span>
  );
}

// The record after the result shown on the row (the server's is the one going into the week).
const recordAfter = ({ wins, losses, result }) => `${wins + (result?.won ? 1 : 0)}-${losses + (result && !result.won ? 1 : 0)}`;

function ProjectedPoll({ poll, name, ownOpen, byName, onPick, championships }) {
  const { top, titles, waiting, dropped, open } = poll;
  return (
    <Card className="overflow-hidden">
      <CardHeader title="Projected Top 25">
        <span className="text-xs text-white/70">{open === 0 ? "All games decided" : `${open} ${open === 1 ? "game" : "games"} still open`}</span>
      </CardHeader>
      {open > 0 && (
        <p className="px-4 pt-3 text-xs text-textSecondary">
          Open games go to the favorite{ownOpen && <>, except {name}&rsquo;s, which follows the win/lose choice</>}.
        </p>
      )}
      {Object.keys(titles).length > 0 && (
        <p className="px-4 pt-2 text-xs text-textSecondary">
          Badges: their place in the conference title game.
        </p>
      )}
      <ol className="p-2">
        {top.map((team) => (
          <li key={team.name}>
            <button
              type="button"
              onClick={() => onPick(team.name)}
              aria-pressed={team.name === name}
              className={clsx(
                "flex w-full items-center gap-2 rounded-md px-2 py-1.5 text-left text-sm transition sm:gap-3",
                team.name === name ? "bg-burnt/10" : "hover:bg-border/30 dark:hover:bg-white/10",
              )}
            >
              <span className="w-6 shrink-0 text-right font-varsity text-lg text-textPrimary dark:text-white">{team.projected}</span>
              <TeamLogo college={team} className="h-8 w-8" />
              <span className="min-w-0 flex-1">
                <span className="flex items-center gap-1.5 font-semibold text-textPrimary dark:text-white">
                  <span className="truncate">{team.name}</span>
                  <span className="shrink-0 text-xs font-normal text-textSecondary">{recordAfter(team)}</span>
                  {team.coached && <CoachedIcon />}
                </span>
                <span className={clsx("block truncate text-xs text-textSecondary", team.result && !team.result.decided && "italic")}>
                  {resultText(team, byName, championships)}
                </span>
              </span>
              {/* Side by side, or stacked on a phone so the names fit. */}
              <span className="flex shrink-0 flex-col-reverse items-end gap-1 sm:flex-row sm:items-center sm:gap-3">
                <TitleBadge status={titles[team.name]} />
                <span className="w-8 text-right text-xs">
                  <Movement from={team.rank} to={team.projected} />
                </span>
              </span>
            </button>
          </li>
        ))}
      </ol>
      {waiting.length > 0 && (
        <div className="border-t border-border p-4 text-sm text-textSecondary dark:border-darkborder">
          <h4 className="mb-1 font-semibold text-textPrimary dark:text-white">In with a win</h4>
          <ul className="space-y-1">
            {waiting.map((team) => (
              <li key={team.name}>
                {team.rank <= 25 && `#${team.rank} `}
                {team.name}: #{team.withWin} if they beat {team.result.opponent}, #{team.projected} if they lose
              </li>
            ))}
          </ul>
        </div>
      )}
      {dropped.length > 0 && (
        <p className="border-t border-border p-4 text-sm text-textSecondary dark:border-darkborder">
          Dropping out: {dropped.map((team) => `${team.name} (#${team.rank} to #${team.projected})`).join(", ")}
        </p>
      )}
    </Card>
  );
}

function ResultButton({ name, team, score, picked, onClick }) {
  return (
    <button
      type="button"
      onClick={onClick}
      aria-pressed={picked}
      className={clsx(
        "flex min-w-0 flex-1 items-center gap-1.5 rounded-md border px-2 py-2 text-left text-xs transition",
        picked
          ? "border-burnt bg-burnt/10 font-semibold text-textPrimary dark:text-white"
          : "border-border text-textSecondary hover:bg-border/30 dark:border-darkborder dark:hover:bg-white/10",
      )}
    >
      {team && <span className="shrink-0 text-textSecondary">#{team.rank}</span>}
      <span className="truncate">{name}</span>
      {team?.coached && <CoachedIcon />}
      {score !== undefined && <span className="ml-auto shrink-0">{score}</span>}
    </button>
  );
}

// The week's unplayed games, to set the ones already decided (the team's own is the win/lose switch). `known` is the user's
// own picks, `winners` those plus the filled-in ones. Tapping the picked winner again clears it.
function KnownResults({ games, ownGame, byName, known, winners, setKnown, seasonId, week, championships }) {
  const [showAll, setShowAll] = useState(false);

  useEffect(() => {
    setKnown((current) => (Object.keys(current).length > 0 ? current : loadKnown(seasonId, week)));
  }, [setKnown, seasonId, week]);

  // Emptying the list is saved by `change`, so the first render's empty list never wipes what's saved.
  useEffect(() => {
    if (Object.keys(known).length > 0) saveKnown(seasonId, week, known);
  }, [known, seasonId, week]);

  const change = (next) => {
    setKnown(next);
    saveKnown(seasonId, week, next);
  };

  const rankOf = (name) => byName[name]?.rank ?? 999;
  const bestRank = (game) => Math.min(rankOf(game.home), rankOf(game.away));
  const open = games.filter((game) => !game.played && game !== ownGame).sort((a, b) => bestRank(a) - bestRank(b));
  const filledIn = open.some((game) => game.reported?.confirmed);
  const matters = (game) =>
    bestRank(game) <= 25 || game.key in known || byName[game.home]?.coached || byName[game.away]?.coached;
  const shown = showAll ? open : open.filter(matters);

  const toggle = (game, homeWon) => {
    const rest = Object.fromEntries(Object.entries(known).filter(([key]) => key !== String(game.key)));
    const filled = reportedWinner(game);
    const next = winners[game.key] === homeWon ? undefined : homeWon;
    if (next === filled) change(rest);
    else change({ ...rest, [game.key]: next ?? null });
  };

  if (open.length === 0) return null;

  return (
    <Card className="overflow-hidden">
      <CardHeader title="Know a result?">
        {Object.keys(known).length > 0 && (
          <button type="button" onClick={() => change({})} className="text-xs text-white/70 hover:text-white hover:underline">
            {filledIn ? "Undo my changes" : "Clear all"}
          </button>
        )}
      </CardHeader>
      <p className="px-4 pt-3 text-xs text-textSecondary">
        {filledIn && "Scores the league data already has are filled in. "}
        Tap the winner. Tap again to undo. Your changes are kept in this browser until the next poll.
      </p>
      <div className="space-y-2 p-3">
        {shown.map((game) => (
          <div key={game.key}>
            <div className="flex items-center gap-2">
              <ResultButton
                name={game.away}
                team={byName[game.away]}
                score={game.reported?.awayScore}
                picked={winners[game.key] === false}
                onClick={() => toggle(game, false)}
              />
              <span className="shrink-0 text-xs text-textSecondary">{championships ? "vs" : "@"}</span>
              <ResultButton
                name={game.home}
                team={byName[game.home]}
                score={game.reported?.homeScore}
                picked={winners[game.key] === true}
                onClick={() => toggle(game, true)}
              />
            </div>
            {game.reported && !game.reported.confirmed && (
              <p className="mt-1 text-xs text-textSecondary">Late kickoff: score not confirmed, so it isn&rsquo;t counted unless you tap a winner.</p>
            )}
          </div>
        ))}
      </div>
      <button
        type="button"
        onClick={() => setShowAll(!showAll)}
        className="w-full border-t border-border px-4 py-3 text-xs text-textSecondary hover:bg-border/30 dark:border-darkborder dark:hover:bg-white/10"
      >
        {showAll ? "Show only Top 25 games" : `Show all ${open.length} games`}
      </button>
    </Card>
  );
}

function HowItWorks({ lastWeek, championships }) {
  return (
    <Card className="mt-4 p-4 text-sm text-textSecondary">
      <h3 className="mb-2 font-varsity uppercase tracking-[0.06em] text-textPrimary dark:text-white">
        How the game ranks teams
      </h3>
      <ul className="list-disc space-y-1 pl-5">
        <li>Each team carries a points total from week to week, so where it already was matters most.</li>
        <li>A loss costs a big share of those points. Wins earn them back a little at a time.</li>
        <li>The opponent&rsquo;s ranking counts for a little. Losing to a team far below costs extra.</li>
        <li>Margin, home field, prestige and team overall made no measurable difference during the season.</li>
      </ul>
      <p className="mt-2">
        This was worked out from past polls, not from the game itself, so expect teams to land a spot or two off.
        {championships
          ? " A championship game loss costs far less than a regular one, going by the 30 played from 2026 to 2028."
          : " Losses are harder to call: about 1 in 13 Top 25 teams that lost this season fell further than the lowest rank shown here."}
        {lastWeek && ` For the current poll it had ${lastWeek.withinOne} of ${lastWeek.total} teams within one spot.`}
      </p>
    </Card>
  );
}

function CeilingFinder({ projection, seasonId }) {
  const { teams, games, titleRaces, week, lastWeek } = projection;
  const coached = teams.filter((team) => team.coached);
  const [name, setName] = useState(() => {
    const finished = new Set(games.filter((game) => game.played).flatMap((game) => [game.home, game.away]));
    return (coached.find((team) => !finished.has(team.name)) ?? coached[0] ?? teams[0]).name;
  });
  const [known, setKnown] = useState({});
  // The switch is a what-if for the team on screen, so it isn't saved. It starts on the result set for that game, if any.
  const [scenario, setScenario] = useState(null);
  const pickTeam = (next) => {
    setName(next);
    setScenario(null);
  };

  const winners = useMemo(() => withReported(games, known), [games, known]);
  const ownGame = gameOf(games, name);
  const ownHomeWon = ownGame && (ownGame.played ? ownGame.homeWon : winners[ownGame.key]);
  const ownResult = ownHomeWon === undefined ? true : ownHomeWon === (ownGame.home === name);
  const won = scenario ?? ownResult;
  const before = useMemo(() => findRange({ teams, games: applyKnown(games, withReported(games, {})) }, name, won), [teams, games, name, won]);
  const result = useMemo(() => findRange({ teams, games: applyKnown(games, winners) }, name, won), [teams, games, winners, name, won]);

  const poll = useMemo(() => projectPoll({ teams, games: applyKnown(games, winners), titleRaces }, name, won), [teams, games, titleRaces, winners, name, won]);

  return (
    <>
      <div className="mb-4 flex flex-wrap items-center gap-2">
        {coached.map((team) => (
          <button
            key={team.name}
            type="button"
            onClick={() => pickTeam(team.name)}
            aria-pressed={team.name === name}
            className={clsx(
              "rounded-md border px-3 py-2 text-sm transition",
              team.name === name
                ? "border-burnt bg-burnt/10 font-semibold text-textPrimary dark:text-white"
                : "border-border text-textSecondary hover:bg-border/30 dark:border-darkborder dark:hover:bg-white/10",
            )}
          >
            {team.name}
          </button>
        ))}
        <select aria-label="Team" value={name} onChange={(e) => pickTeam(e.target.value)} className={SELECT_CLASS}>
          {teams.map((team) => (
            <option key={team.name} value={team.name}>
              {team.rank}. {team.name}
            </option>
          ))}
        </select>
      </div>
      <p className="mb-2 text-sm text-textSecondary">
        {week.championships ? "After the conference championships" : `After ${week.label}`}
        {week.nextLabel && `, in the ${week.nextLabel} poll`}
        {week.lookingAhead && ". The poll doesn’t move after Army-Navy, so this looks ahead to championship week."}
      </p>
      {/* Two columns: the team and the results on the left, the projection on the right. On a phone the projection comes
          before the long list of results. The second row takes the spare height, so the left cards stay together. */}
      <div className="grid items-start gap-4 lg:grid-cols-2 lg:grid-rows-[auto_1fr]">
        <div className="min-w-0">
          <RankRange result={result} before={before} ownGame={ownGame} won={won} setWon={setScenario} championships={week.championships} />
        </div>
        <div className="min-w-0 lg:col-start-2 lg:row-span-2 lg:row-start-1">
          <ProjectedPoll poll={poll} name={name} ownOpen={Boolean(ownGame) && ownHomeWon === undefined} byName={result.byName} onPick={pickTeam} championships={week.championships} />
        </div>
        <div className="min-w-0">
          <KnownResults
            games={games}
            ownGame={ownGame}
            byName={result.byName}
            known={known}
            winners={winners}
            setKnown={setKnown}
            seasonId={seasonId}
            week={week.label}
            championships={week.championships}
          />
        </div>
      </div>
      <HowItWorks lastWeek={lastWeek} championships={week.championships} />
    </>
  );
}

function Top25CeilingPage() {
  const { dynastyId, seasonId } = useParams();
  const [projection, setProjection] = useState(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState(null);

  useEffect(() => {
    let cancelled = false;
    setLoading(true);
    setError(null);
    fetchPollPredictor(dynastyId, seasonId)
      .then((data) => {
        if (!cancelled) setProjection(data.projection);
      })
      .catch((err) => {
        if (!cancelled) setError(err.response?.data?.error || err.message);
      })
      .finally(() => {
        if (!cancelled) setLoading(false);
      });
    return () => {
      cancelled = true;
    };
  }, [dynastyId, seasonId]);

  return (
    <div className="mx-auto max-w-5xl px-4">
      <PageHeader
        title="Top 25 Outlook"
        actions={
          <Link
            to={`/dynasty/${dynastyId}/seasons/${seasonId}`}
            className="rounded-md border border-border px-3 py-2 text-sm text-charcoal transition hover:bg-border/30 dark:border-darkborder dark:text-white dark:hover:bg-white/10"
          >
            &larr; Back to Dashboard
          </Link>
        }
      />
      {loading && <p className="text-sm text-textSecondary">Loading rankings...</p>}
      {error && <p className="text-sm text-danger">{error}</p>}
      {!loading && !error && !projection && (
        <p className="text-sm text-textSecondary">There are no upcoming games to project for this season.</p>
      )}
      {!loading && projection && <CeilingFinder projection={projection} seasonId={seasonId} />}
    </div>
  );
}

export default Top25CeilingPage;
