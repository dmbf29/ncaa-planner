import { useEffect, useMemo, useState } from "react";
import { useParams, Link } from "react-router-dom";
import { clsx } from "clsx";
import PageHeader from "../components/PageHeader";
import Card from "../components/Card";
import { fetchPollPredictor } from "../lib/apiClient";

const SELECT_CLASS =
  "w-full rounded-md border border-border bg-surface px-2 py-2 text-sm text-charcoal focus:outline-none dark:border-darkborder dark:bg-darksurface dark:text-white sm:w-64";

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

// The best rank a team can reach this week. The server sends each team's points for a win, a loss and a bye
// (PollPredictor). A game only moves the two teams in it, so the best case is each game's better result for our team
// on its own: whichever leaves fewer teams above it. `needed` are the open games where that choice matters.
function findCeiling({ teams, games }, name) {
  const byName = Object.fromEntries(teams.map((team) => [team.name, team]));
  const team = byName[name];
  const ownGame = games.find((game) => game.home === name || game.away === name);
  const playing = new Set(games.flatMap((game) => [game.home, game.away]));
  const ownWon = ownGame && (ownGame.played ? ownGame.homeWon === (ownGame.home === name) : true);
  const points = !ownGame ? team.ifBye : ownWon ? team.ifWin : team.ifLoss;

  const isAbove = (other, won) => Boolean(byName[other]) && (won ? byName[other].ifWin : byName[other].ifLoss) > points;
  const above = (game, homeWon) => [
    ...(isAbove(game.home, homeWon) ? [game.home] : []),
    ...(isAbove(game.away, !homeWon) ? [game.away] : []),
  ];

  const stillAbove = teams.filter((other) => !playing.has(other.name) && other.name !== name && other.ifBye > points).map((other) => other.name);
  let likelyAbove = stillAbove.length;
  const needed = [];

  games
    .filter((game) => game !== ownGame)
    .forEach((game) => {
      const expected = game.played ? game.homeWon : game.homeFavored;
      const ifHome = above(game, true);
      const ifAway = above(game, false);
      const best = game.played || ifHome.length === ifAway.length ? expected : ifHome.length < ifAway.length;

      stillAbove.push(...(best ? ifHome : ifAway));
      likelyAbove += (expected ? ifHome : ifAway).length;
      if (!game.played && ifHome.length !== ifAway.length) {
        needed.push({
          key: game.key,
          winner: best ? game.home : game.away,
          loser: best ? game.away : game.home,
          upset: best !== expected,
        });
      }
    });

  // Our opponent can finish above us even after losing to us.
  if (ownGame) {
    const opponent = ownGame.home === name ? ownGame.away : ownGame.home;
    if (isAbove(opponent, !ownWon)) {
      stillAbove.push(opponent);
      likelyAbove += 1;
    }
  }

  const rankOf = (other) => byName[other]?.rank ?? 999;
  return {
    team,
    ownGame,
    ownWon,
    best: stillAbove.length + 1,
    likely: likelyAbove + 1,
    needed: needed.sort((x, y) => rankOf(x.loser) - rankOf(y.loser)),
    stillAbove: stillAbove.sort((x, y) => rankOf(x) - rankOf(y)),
    byName,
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

function OwnResult({ team, ownGame, ownWon, byName }) {
  if (!ownGame) return `${team.name} is on a bye.`;

  const opponent = ownGame.home === team.name ? ownGame.away : ownGame.home;
  const label = byName[opponent] ? `#${byName[opponent].rank} ${opponent}` : opponent;
  if (ownGame.played) return `${team.name} already ${ownWon ? "beat" : "lost to"} ${label}.`;
  return `Assumes ${team.name} beats ${label}.`;
}

function RankFigure({ label, rank, from, before, className }) {
  return (
    <div>
      <div className="text-xs text-textSecondary">{label}</div>
      <div className={clsx("font-varsity text-5xl", className)}>#{rank}</div>
      <div className="text-xs text-textSecondary">
        {ordinalMove(from, rank)}
        {before !== rank && `, was #${before} before your results`}
      </div>
    </div>
  );
}

// `before` is the same team's ceiling without the results the user set.
function Ceiling({ result, before }) {
  const { team, best, likely, needed, stillAbove, byName } = result;
  const upsets = needed.filter((game) => game.upset).length;

  return (
    <Card className="overflow-hidden">
      <CardHeader title={team.name}>
        <span className="text-xs text-white/70">
          Now #{team.rank} ({team.wins}-{team.losses})
        </span>
      </CardHeader>
      <div className="grid grid-cols-2 gap-4 p-4">
        <RankFigure label="Highest possible" rank={best} from={team.rank} before={before.best} className="text-burnt" />
        <RankFigure
          label="If the other favorites win"
          rank={likely}
          from={team.rank}
          before={before.likely}
          className="text-textPrimary dark:text-white"
        />
      </div>
      <p className="px-4 pb-4 text-sm text-textSecondary">
        <OwnResult {...result} />
      </p>

      <div className="border-t border-border p-4 dark:border-darkborder">
        <h4 className="mb-2 text-sm font-semibold text-textPrimary dark:text-white">
          {needed.length > 0 ? `Results needed to reach #${best}` : "No other result can move them higher"}
        </h4>
        {needed.length > 0 && (
          <>
            <ul className="space-y-1.5 text-sm">
              {needed.map((game) => (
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
              {upsets === 0 ? "All of these are the favorite winning." : `${upsets} of ${needed.length} would be an upset by team overall.`}
            </p>
          </>
        )}
      </div>

      {stillAbove.length > 0 && (
        <p className="border-t border-border p-4 text-sm text-textSecondary dark:border-darkborder">
          Still ahead even then: {stillAbove.join(", ")}
        </p>
      )}
    </Card>
  );
}

function ResultButton({ name, team, picked, onClick }) {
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
    </button>
  );
}

// The week's unplayed games, to set the ones already decided. Tapping the picked winner again clears it.
function KnownResults({ games, byName, known, setKnown, seasonId, week }) {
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
  const open = games.filter((game) => !game.played).sort((a, b) => bestRank(a) - bestRank(b));
  const matters = (game) =>
    bestRank(game) <= 25 || game.key in known || byName[game.home]?.coached || byName[game.away]?.coached;
  const shown = showAll ? open : open.filter(matters);

  const toggle = (key, homeWon) => {
    const { [key]: previous, ...rest } = known;
    change(previous === homeWon ? rest : { ...rest, [key]: homeWon });
  };

  if (open.length === 0) return null;

  return (
    <Card className="overflow-hidden">
      <CardHeader title="Know a result?">
        {Object.keys(known).length > 0 && (
          <button type="button" onClick={() => change({})} className="text-xs text-white/70 hover:text-white hover:underline">
            Clear all
          </button>
        )}
      </CardHeader>
      <p className="px-4 pt-3 text-xs text-textSecondary">Tap the winner. Tap again to undo. Kept in this browser until next week&rsquo;s poll.</p>
      <div className="space-y-2 p-3">
        {shown.map((game) => (
          <div key={game.key} className="flex items-center gap-2">
            <ResultButton
              name={game.away}
              team={byName[game.away]}
              picked={known[game.key] === false}
              onClick={() => toggle(game.key, false)}
            />
            <span className="shrink-0 text-xs text-textSecondary">@</span>
            <ResultButton
              name={game.home}
              team={byName[game.home]}
              picked={known[game.key] === true}
              onClick={() => toggle(game.key, true)}
            />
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

function HowItWorks({ lastWeek }) {
  return (
    <Card className="mt-4 p-4 text-sm text-textSecondary">
      <h3 className="mb-2 font-varsity uppercase tracking-[0.06em] text-textPrimary dark:text-white">
        How the game ranks teams
      </h3>
      <ul className="list-disc space-y-1 pl-5">
        <li>Each team carries a points total from week to week, so where it already was matters most.</li>
        <li>A loss costs a big share of those points. Wins earn them back a little at a time.</li>
        <li>The opponent&rsquo;s ranking counts for a little.</li>
        <li>Margin, home field, prestige and team overall made no measurable difference during the season.</li>
      </ul>
      <p className="mt-2">
        This was worked out from past polls, not from the game itself, so expect teams to land a spot or two off.
        {lastWeek && ` For the current poll it had ${lastWeek.withinOne} of ${lastWeek.total} teams within one spot.`}
      </p>
    </Card>
  );
}

function CeilingFinder({ projection, seasonId }) {
  const { teams, games, week, lastWeek } = projection;
  const coached = teams.filter((team) => team.coached);
  const [name, setName] = useState(() => {
    const finished = new Set(games.filter((game) => game.played).flatMap((game) => [game.home, game.away]));
    return (coached.find((team) => !finished.has(team.name)) ?? coached[0] ?? teams[0]).name;
  });
  const [known, setKnown] = useState({});
  const before = useMemo(() => findCeiling(projection, name), [projection, name]);
  const result = useMemo(() => findCeiling({ teams, games: applyKnown(games, known) }, name), [teams, games, known, name]);

  return (
    <>
      <div className="mb-4 flex flex-wrap items-center gap-2">
        {coached.map((team) => (
          <button
            key={team.name}
            type="button"
            onClick={() => setName(team.name)}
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
        <select aria-label="Team" value={name} onChange={(e) => setName(e.target.value)} className={SELECT_CLASS}>
          {teams.map((team) => (
            <option key={team.name} value={team.name}>
              {team.rank}. {team.name}
            </option>
          ))}
        </select>
      </div>
      <p className="mb-2 text-sm text-textSecondary">
        After {week.label}
        {week.nextLabel && `, in the ${week.nextLabel} poll`}
      </p>
      <div className="grid items-start gap-4 lg:grid-cols-2">
        <Ceiling result={result} before={before} />
        <KnownResults
          games={games}
          byName={result.byName}
          known={known}
          setKnown={setKnown}
          seasonId={seasonId}
          week={week.label}
        />
      </div>
      <HowItWorks lastWeek={lastWeek} />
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
        title="How High Can They Go?"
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
