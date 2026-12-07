import { useCallback, useEffect, useState } from "react";
import { useParams } from "react-router-dom";
import OpponentPicker from "../components/schedule/OpponentPicker";
import { ColorPanel, TeamLogo } from "../components/schedule/TeamVisuals";
import { fetchCoachSchedule, pickCoachOpponent, removeCoachOpponent, confirmCoachSchedule } from "../lib/apiClient";
import useLogoColor from "../lib/useLogoColor";

// A coach's share-link page (no login): their 14 weeks with logos, a logo-grid picker for each open week, game and
// road-game counts, a confirm bar, and everyone else's schedules. Built phone-first, since most coaches open the link on
// a phone. Byes aren't fixed: a team plays 12 games, and once it has them the open weeks left empty are its byes.

function LockIcon({ className = "h-3.5 w-3.5" }) {
  return (
    <svg viewBox="0 0 20 20" className={`${className} fill-current`} aria-hidden="true">
      <path d="M6 8V6a4 4 0 118 0v2h1a1 1 0 011 1v8a1 1 0 01-1 1H5a1 1 0 01-1-1V9a1 1 0 011-1h1zm2 0h4V6a2 2 0 10-4 0v2z" />
    </svg>
  );
}

function HomeAway({ isAway }) {
  return (
    <span
      className={`inline-flex h-5 min-w-[1.75rem] items-center justify-center rounded px-1 text-[11px] font-bold uppercase ${
        isAway ? "bg-charcoal text-white dark:bg-white dark:text-charcoal" : "bg-warmgray text-charcoal dark:bg-white/15 dark:text-white"
      }`}
    >
      {isAway ? "@" : "vs"}
    </span>
  );
}

function ConfChip() {
  return <span className="rounded bg-olive/15 px-1.5 py-0.5 text-[10px] font-bold uppercase tracking-wide text-olive">Conf</span>;
}

function OpponentLine({ opponent, isAway, conferenceGame }) {
  const color = useLogoColor(opponent.logoUrl);
  return (
    <div className="flex min-w-0 flex-1 items-center gap-3">
      <span
        className="flex h-11 w-11 shrink-0 items-center justify-center rounded-lg p-1.5"
        style={{ background: color ? `rgba(${color.join(",")},0.14)` : "rgba(42,42,42,0.06)" }}
      >
        <TeamLogo college={opponent} className="h-full w-full" />
      </span>
      <div className="min-w-0">
        <p className="flex items-center gap-1.5 truncate font-semibold text-textPrimary dark:text-white">
          <HomeAway isAway={isAway} />
          <span className="truncate">{opponent.name}</span>
        </p>
        {conferenceGame && (
          <p className="mt-0.5">
            <ConfChip />
          </p>
        )}
      </div>
    </div>
  );
}

function WeekRow({ slot, full, onOpen }) {
  const week = (
    <div className="w-11 shrink-0 text-center">
      <p className="text-[9px] font-bold uppercase tracking-[0.15em] text-textSecondary">Week</p>
      <p className="font-varsity text-2xl leading-none text-charcoal dark:text-white">{slot.weekNumber}</p>
    </div>
  );

  if (slot.state === "bye" || (full && slot.state === "open" && !slot.pick)) {
    return (
      <div className="flex items-center gap-3 rounded-xl border border-dashed border-border px-3 py-3 dark:border-darkborder">
        {week}
        <div>
          <p className="text-sm font-semibold uppercase tracking-[0.15em] text-textSecondary">Bye week</p>
          {slot.state === "open" && <p className="text-[11px] text-textSecondary">You have 12 games &mdash; remove one to play this week.</p>}
        </div>
      </div>
    );
  }

  if (slot.state === "locked") {
    return (
      <div className="flex items-center gap-3 rounded-xl border border-border bg-surface px-3 py-2.5 dark:border-darkborder dark:bg-darksurface">
        {week}
        <OpponentLine opponent={slot.opponent} isAway={slot.isAway} conferenceGame={slot.conferenceGame} />
        <span className="text-textSecondary" title="Set in the game">
          <LockIcon />
        </span>
      </div>
    );
  }

  if (slot.pick) {
    return (
      <button
        type="button"
        onClick={() => onOpen(slot)}
        className="flex w-full items-center gap-3 rounded-xl border-2 border-burnt/70 bg-surface px-3 py-2 text-left shadow-sm transition hover:border-burnt dark:bg-darksurface"
      >
        {week}
        <OpponentLine opponent={slot.pick.opponent} isAway={slot.pick.isAway} conferenceGame={slot.pick.conferenceGame} />
        <span className="shrink-0 rounded-full bg-burnt/10 px-3 py-1 text-xs font-bold text-burnt">Change</span>
      </button>
    );
  }

  return (
    <button
      type="button"
      onClick={() => onOpen(slot)}
      className="flex w-full items-center gap-3 rounded-xl border-2 border-dashed border-burnt/60 bg-burnt/5 px-3 py-2.5 text-left transition hover:bg-burnt/10"
    >
      {week}
      <div className="min-w-0 flex-1">
        <p className="font-bold text-burnt">Pick an opponent</p>
        <p className="text-xs text-textSecondary">
          {slot.optionCount} option{slot.optionCount === 1 ? "" : "s"}
          {slot.rankedCount > 0 && ` · ${slot.rankedCount} ranked`}
        </p>
      </div>
      <span className="flex h-8 w-8 shrink-0 items-center justify-center rounded-full bg-burnt text-lg font-bold text-white">+</span>
    </button>
  );
}

function RoadMeter({ count, required }) {
  const total = Math.max(required, count);
  return (
    <div className="flex items-center gap-1.5" aria-label={`${count} of ${required} road games`}>
      {Array.from({ length: total }, (_, index) => (
        <span
          key={index}
          className={`flex h-7 w-7 items-center justify-center rounded-full border-2 text-xs font-bold ${
            index < count ? "border-white bg-white text-charcoal" : "border-white/50 text-white/50"
          }`}
        >
          @
        </span>
      ))}
    </div>
  );
}

function GamesMeter({ count, required }) {
  return (
    <div className="flex items-center gap-2">
      <div className="flex gap-0.5" aria-label={`${count} of ${required} games`}>
        {Array.from({ length: Math.max(required, count) }, (_, index) => (
          <span key={index} className={`h-4 w-1.5 rounded-sm ${index >= required ? "bg-danger" : index < count ? "bg-white" : "bg-white/25"}`} />
        ))}
      </div>
      {count === required && <span className="rounded-full bg-success px-2 py-0.5 text-xs font-bold">✓</span>}
    </div>
  );
}

function Hero({ data }) {
  const { team } = data;
  const roadOk = data.roadGames >= data.roadGamesRequired;
  return (
    <ColorPanel text college={team.college} className="relative overflow-hidden rounded-2xl text-white shadow-card">
      <TeamLogo college={team.college} className="pointer-events-none absolute -right-8 -top-6 h-48 w-48 opacity-15 sm:h-64 sm:w-64" />
      <div className="relative flex items-center gap-4 p-5 sm:p-6">
        <TeamLogo college={team.college} className="h-16 w-16 drop-shadow-[0_3px_8px_rgba(0,0,0,0.5)] sm:h-24 sm:w-24" />
        <div className="min-w-0">
          <p className="text-[11px] font-semibold uppercase tracking-[0.2em] text-white/70">{data.season.year} non-conference schedule</p>
          <h1 className="font-varsity text-2xl uppercase leading-tight tracking-[0.04em] sm:text-4xl">{team.college.name}</h1>
          <p className="text-sm text-white/75">Coach {team.coach}</p>
        </div>
      </div>
      <div className="relative flex items-center justify-between gap-3 border-t border-white/15 bg-black/10 px-5 py-3 sm:px-6">
        <div>
          <p className="text-[11px] font-semibold uppercase tracking-[0.15em] text-white/70">Games</p>
          <p className="text-sm">
            <strong>{data.gamesCount}</strong> of {data.gamesRequired}
            {data.gamesNeeded > 0 && <span className="text-white/70"> · pick {data.gamesNeeded} more</span>}
          </p>
        </div>
        <GamesMeter count={data.gamesCount} required={data.gamesRequired} />
      </div>
      <div className="relative flex flex-wrap items-center justify-between gap-3 border-t border-white/15 bg-black/20 px-5 py-3 sm:px-6">
        <div>
          <p className="text-[11px] font-semibold uppercase tracking-[0.15em] text-white/70">Non-conference road games</p>
          <p className="text-sm">
            <strong>{data.roadGames}</strong> of {data.roadGamesRequired} needed
            {data.roadGamesRequired > 1 && <span className="text-white/70"> · reigning champs need 2</span>}
          </p>
        </div>
        <div className="flex items-center gap-2">
          <RoadMeter count={data.roadGames} required={data.roadGamesRequired} />
          {roadOk && <span className="rounded-full bg-success px-2 py-0.5 text-xs font-bold">✓</span>}
        </div>
      </div>
    </ColorPanel>
  );
}

// Rivalry games and must-beat opponents come from the game itself, which this page can't see.
function ExpectationsNotice() {
  return (
    <div role="note" className="flex gap-3 rounded-xl border border-warning/50 bg-warning/10 px-4 py-3">
      <span className="flex h-6 w-6 shrink-0 items-center justify-center rounded-full bg-warning text-sm font-bold text-white" aria-hidden="true">
        !
      </span>
      <div className="min-w-0 text-sm">
        <p className="font-semibold text-textPrimary dark:text-white">Check your AD Expectations for any missing rivalry games</p>
        <p className="mt-0.5 text-textSecondary">
          Make sure every opponent you&rsquo;re expected to beat is on your schedule. If one isn&rsquo;t offered, tell your commissioner.
        </p>
      </div>
    </div>
  );
}

function ConfirmBar({ data, busy, onConfirm }) {
  const ready = data.problems.length === 0;
  return (
    <div className="fixed inset-x-0 bottom-0 z-40 border-t border-border bg-surface/95 px-4 py-3 backdrop-blur dark:border-darkborder dark:bg-darksurface/95">
      <div className="mx-auto flex max-w-3xl items-center gap-3">
        <div className="min-w-0 flex-1 text-sm">
          {data.confirmed ? (
            <p className="font-semibold text-success">✓ Schedule confirmed</p>
          ) : (
            <>
              <p className="font-semibold text-textPrimary dark:text-white">
                {data.gamesCount} of {data.gamesRequired} games
              </p>
              <p className="truncate text-xs text-textSecondary">{ready ? "Ready to confirm" : data.problems[data.problems.length - 1]}</p>
            </>
          )}
        </div>
        <button
          type="button"
          disabled={busy || data.confirmed || !ready}
          onClick={onConfirm}
          className="shrink-0 rounded-full bg-burnt px-5 py-2.5 text-sm font-bold text-white shadow-card transition disabled:cursor-not-allowed disabled:opacity-40"
        >
          {data.confirmed ? "Confirmed" : "Confirm"}
        </button>
      </div>
    </div>
  );
}

function MiniSlot({ slot, full }) {
  const opponent = slot.state === "locked" ? slot.opponent : slot.pick?.opponent;
  const isAway = slot.state === "locked" ? slot.isAway : slot.pick?.isAway;
  return (
    <div className="flex w-14 shrink-0 flex-col items-center gap-1 rounded-lg border border-border bg-surface py-1.5 dark:border-darkborder dark:bg-darksurface">
      <span className="text-[9px] font-bold uppercase tracking-wider text-textSecondary">Wk {slot.weekNumber}</span>
      {slot.state === "bye" || (full && !opponent) ? (
        <span className="flex h-7 items-center text-[10px] font-bold uppercase text-textSecondary">Bye</span>
      ) : opponent ? (
        <TeamLogo college={opponent} className="h-7 w-7" />
      ) : (
        <span className="flex h-7 items-center text-[10px] font-bold uppercase text-burnt">Open</span>
      )}
      <span className="h-3 text-[10px] font-bold text-textSecondary">{opponent ? (isAway ? "@" : "vs") : ""}</span>
    </div>
  );
}

function OtherTeam({ team }) {
  const [open, setOpen] = useState(false);
  const opponents = team.slots.filter((slot) => slot.state === "locked" || slot.pick);
  return (
    <div className="overflow-hidden rounded-xl border border-border bg-surface dark:border-darkborder dark:bg-darksurface">
      <button type="button" onClick={() => setOpen(!open)} className="flex w-full items-center gap-3 px-3 py-3 text-left">
        <TeamLogo college={team.college} className="h-10 w-10" />
        <div className="min-w-0 flex-1">
          <p className="truncate font-semibold text-textPrimary dark:text-white">{team.college.name}</p>
          <p className="truncate text-xs text-textSecondary">
            Coach {team.coach} · {opponents.length} of {team.gamesRequired} games set
          </p>
        </div>
        {team.confirmed ? (
          <span className="rounded-full bg-success/15 px-2 py-0.5 text-[11px] font-bold text-success">Confirmed</span>
        ) : (
          <span className="rounded-full bg-warmgray px-2 py-0.5 text-[11px] font-bold text-textSecondary dark:bg-white/10">Choosing</span>
        )}
        <span className={`text-textSecondary transition ${open ? "rotate-180" : ""}`}>▾</span>
      </button>
      {open && (
        <div className="flex gap-1.5 overflow-x-auto border-t border-border px-3 py-3 dark:border-darkborder">
          {team.slots.map((slot) => (
            <MiniSlot key={slot.weekId} slot={slot} full={team.gamesCount >= team.gamesRequired} />
          ))}
        </div>
      )}
    </div>
  );
}

function CoachSchedulePage() {
  const { token } = useParams();
  const [data, setData] = useState(null);
  const [selectedWeekId, setSelectedWeekId] = useState(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState(null);

  const load = useCallback(() => fetchCoachSchedule(token).then(setData).catch((err) => setError(err.message)), [token]);
  useEffect(() => {
    load();
  }, [load]);

  // `optimistic` shows the change straight away (the server takes a moment); a failed save puts the old data back.
  const run = async (action, optimistic = null) => {
    const before = data;
    setBusy(true);
    setError(null);
    if (optimistic) setData(optimistic(data));
    try {
      setData(await action());
    } catch (err) {
      if (optimistic) setData(before);
      setError(err.message);
    } finally {
      setBusy(false);
    }
  };

  const withPick = (weekId, pick) => (current) => ({
    ...current,
    team: { ...current.team, slots: current.team.slots.map((slot) => (slot.weekId === weekId ? { ...slot, pick } : slot)) },
  });

  const closePicker = useCallback(() => setSelectedWeekId(null), []);

  if (!data) return <p className="mx-auto max-w-3xl px-1 text-sm text-textSecondary">{error || "Loading..."}</p>;

  const { team } = data;
  const selected = team.slots.find((slot) => slot.weekId === selectedWeekId);

  return (
    <div className="mx-auto max-w-3xl space-y-5 pb-24">
      <Hero data={data} />

      {data.confirmed && (
        <p className="rounded-xl bg-success/10 px-4 py-3 text-sm text-success">
          Your schedule is confirmed. You can still change it &mdash; just confirm again afterwards.
        </p>
      )}
      <ExpectationsNotice />
      {error && !selected && <p className="rounded-xl border border-danger/40 bg-danger/10 p-3 text-sm text-danger">{error}</p>}

      <section className="space-y-2">
        <div className="flex items-end justify-between px-1">
          <h2 className="font-varsity text-lg uppercase tracking-[0.06em] text-charcoal dark:text-white">Your schedule</h2>
          <p className="flex items-center gap-1 text-[11px] text-textSecondary">
            <LockIcon className="h-3 w-3" /> set in the game
          </p>
        </div>
        <div className="grid gap-2 md:grid-cols-2">
          {team.slots.map((slot) => (
            <WeekRow key={slot.weekId} slot={slot} full={data.gamesNeeded <= 0} onOpen={(open) => setSelectedWeekId(open.weekId)} />
          ))}
        </div>
      </section>

      <section className="space-y-2">
        <h2 className="px-1 font-varsity text-lg uppercase tracking-[0.06em] text-charcoal dark:text-white">Everyone else</h2>
        {data.otherTeams.map((other) => (
          <OtherTeam key={other.id} team={other} />
        ))}
      </section>

      <ConfirmBar data={data} busy={busy} onConfirm={() => run(() => confirmCoachSchedule(token))} />

      {selected && (
        <>
          <OpponentPicker
            key={selected.weekId}
            slot={selected}
            options={data.options[selected.weekNumber] || []}
            busy={busy}
            onPick={(option, isAway) =>
              run(
                () => pickCoachOpponent(token, selected.weekId, option.college.id, isAway),
                withPick(selected.weekId, { opponent: option.college, isAway, conferenceGame: selected.pick?.opponent.id === option.college.id && selected.pick.conferenceGame }),
              )
            }
            onRemove={() => run(() => removeCoachOpponent(token, selected.weekId), withPick(selected.weekId, null))}
            onClose={closePicker}
          />
          {error && (
            <p className="fixed inset-x-4 top-4 z-[60] mx-auto max-w-md rounded-xl bg-danger px-4 py-3 text-sm font-semibold text-white shadow-2xl">{error}</p>
          )}
        </>
      )}
    </div>
  );
}

export default CoachSchedulePage;
