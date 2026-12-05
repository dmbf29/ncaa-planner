import { useEffect, useMemo, useState } from "react";
import { ColorPanel, RankBubble, RatingBadge, Stars, TeamLogo } from "./TeamVisuals";

// Full-screen picker for one open week, modelled on the game's logo grid: team-colored tiles (rank bubble, overall),
// and the tapped team's card below with its ratings, any warnings, and Home / Away buttons.

const FILTERS = [
  { id: "all", label: "All" },
  { id: "ranked", label: "Ranked" },
  { id: "available", label: "No warnings" },
];

function LockIcon({ className = "h-4 w-4" }) {
  return (
    <svg viewBox="0 0 20 20" className={`${className} fill-current`} aria-hidden="true">
      <path d="M6 8V6a4 4 0 118 0v2h1a1 1 0 011 1v8a1 1 0 01-1 1H5a1 1 0 01-1-1V9a1 1 0 011-1h1zm2 0h4V6a2 2 0 10-4 0v2z" />
    </svg>
  );
}

function Tile({ option, focused, picked, onFocus }) {
  const blocked = option.status === "blocked";
  return (
    <button
      type="button"
      onClick={onFocus}
      className={`group relative aspect-square overflow-hidden rounded-lg text-left transition focus:outline-none ${
        focused ? "z-10 scale-[1.04] ring-2 ring-white" : picked ? "ring-2 ring-burnt" : "ring-1 ring-white/10 hover:ring-white/40"
      }`}
      aria-label={option.college.name}
    >
      <ColorPanel college={option.college} className={`absolute inset-0 ${blocked ? "opacity-35 grayscale" : ""}`}>
        <div className="flex bg-[radial-gradient(circle_at_50%_42%,rgba(255,255,255,0.38),transparent_62%)] h-full w-full items-center justify-center p-[18%] pb-[24%]">
          <TeamLogo college={option.college} className="h-full w-full drop-shadow-[0_2px_4px_rgba(0,0,0,0.5)]" />
        </div>
      </ColorPanel>
      <RankBubble option={option} className="absolute left-1.5 top-1.5" />
      {option.status === "warning" && (
        <span className="absolute right-1.5 top-1.5 flex h-5 w-5 items-center justify-center rounded-full bg-warning text-[11px] font-bold text-white">!</span>
      )}
      {blocked && (
        <span className="absolute right-1.5 top-1.5 flex h-5 w-5 items-center justify-center rounded-full bg-black/60 text-white/80">
          <LockIcon className="h-3 w-3" />
        </span>
      )}
      {picked && (
        <span className="absolute right-1.5 top-1.5 flex h-5 w-5 items-center justify-center rounded-full bg-burnt text-[11px] font-bold text-white">✓</span>
      )}
      <div className="absolute inset-x-0 bottom-0 flex items-end justify-between bg-gradient-to-t from-black/70 to-transparent px-1.5 pb-1 pt-3">
        <span className="truncate text-[10px] font-semibold uppercase tracking-wide text-white/85">{option.college.abbrev || option.college.name}</span>
        <span className="font-varsity text-sm leading-none text-white">{option.overall ?? "–"}</span>
      </div>
    </button>
  );
}

function TeamCard({ option, pick, busy, onPick }) {
  const blocked = option.status === "blocked";
  const isPicked = pick?.opponent.id === option.college.id;
  return (
    <ColorPanel text college={option.college} className="relative overflow-hidden rounded-xl">
      <div className="flex items-center gap-3 p-3 sm:gap-5 sm:p-4">
        <TeamLogo college={option.college} className="h-16 w-16 drop-shadow-[0_3px_6px_rgba(0,0,0,0.5)] sm:h-24 sm:w-24" />
        <div className="min-w-0 flex-1">
          <p className="flex items-center gap-2 font-varsity text-lg uppercase leading-tight text-white sm:text-2xl">
            {option.ranked && <span className="font-sans text-sm font-bold text-white/80">{option.rank ? `#${option.rank}` : "Ranked"}</span>}
            <span className="truncate">{option.college.name}</span>
          </p>
          <div className="mt-1 text-amber-300">
            <Stars value={option.prestige} className="h-3.5 w-3.5" />
          </div>
        </div>
        <div className="hidden gap-2 sm:flex">
          <RatingBadge label="OVR" value={option.overall} />
          <RatingBadge label="OFF" value={option.offense} />
          <RatingBadge label="DEF" value={option.defense} />
        </div>
      </div>
      <div className="flex justify-center gap-3 pb-2 sm:hidden">
        <RatingBadge label="OVR" value={option.overall} />
        <RatingBadge label="OFF" value={option.offense} />
        <RatingBadge label="DEF" value={option.defense} />
      </div>
      {option.reasons.length > 0 && (
        <div className={`mx-3 mb-3 rounded-md px-3 py-2 text-xs ${blocked ? "bg-black/40 text-white/80" : "bg-warning/90 font-semibold text-white"}`}>
          {option.reasons.map((reason) => (
            <p key={reason} className="flex items-start gap-1.5">
              {blocked ? <LockIcon className="mt-px h-3 w-3 shrink-0" /> : <span>⚠</span>}
              {reason}
            </p>
          ))}
        </div>
      )}
      {!blocked && (
        <div className="grid grid-cols-2 gap-2 px-3 pb-3">
          {[
            { away: false, label: `vs ${option.college.abbrev || option.college.name}`, title: "Home" },
            { away: true, label: `@ ${option.college.abbrev || option.college.name}`, title: "Away" },
          ].map(({ away, label, title }) => {
            const current = isPicked && pick.isAway === away;
            return (
              <button
                key={title}
                type="button"
                disabled={busy || current}
                onClick={() => onPick(option, away)}
                className={`rounded-lg px-3 py-2.5 text-sm font-bold uppercase tracking-wide transition active:scale-95 disabled:cursor-default ${
                  current ? "bg-white text-charcoal" : away ? "bg-burnt text-white hover:brightness-110" : "bg-white/15 text-white hover:bg-white/25"
                }`}
              >
                {current ? `✓ ${title}` : title}
                <span className="block text-[10px] font-medium normal-case tracking-normal opacity-75">{current ? (busy ? "Saving…" : "Your pick") : label}</span>
              </button>
            );
          })}
        </div>
      )}
    </ColorPanel>
  );
}

function OpponentPicker({ slot, options, busy, onPick, onRemove, onClose }) {
  const pick = slot.pick;
  const [query, setQuery] = useState("");
  const [filter, setFilter] = useState("all");
  const [sort, setSort] = useState("ovr");
  const [focusedId, setFocusedId] = useState(pick?.opponent.id ?? null);

  useEffect(() => {
    const previous = document.body.style.overflow;
    document.body.style.overflow = "hidden";
    const onKey = (event) => event.key === "Escape" && onClose();
    window.addEventListener("keydown", onKey);
    return () => {
      document.body.style.overflow = previous;
      window.removeEventListener("keydown", onKey);
    };
  }, [onClose]);

  const shown = useMemo(() => {
    const text = query.trim().toLowerCase();
    return options
      .filter((option) => !text || option.college.name.toLowerCase().includes(text) || (option.college.abbrev || "").toLowerCase().includes(text))
      .filter((option) => (filter === "ranked" ? option.ranked : filter === "available" ? option.status === "ok" : true))
      .sort((a, b) => {
        const blocked = (a.status === "blocked") - (b.status === "blocked");
        if (blocked) return blocked;
        if (sort === "name") return a.college.name.localeCompare(b.college.name);
        if (sort === "rank") return (a.ranked ? a.rank || 26 : 99) - (b.ranked ? b.rank || 26 : 99) || (b.overall || 0) - (a.overall || 0);
        return (b.overall || 0) - (a.overall || 0) || a.college.name.localeCompare(b.college.name);
      });
  }, [options, query, filter, sort]);

  const focused = options.find((option) => option.college.id === focusedId);

  return (
    <div className="fixed inset-0 z-50 flex items-stretch justify-center bg-black/70 backdrop-blur-sm md:items-center md:p-6" role="dialog" aria-modal="true">
      <div className="flex h-full w-full flex-col overflow-hidden bg-[#141414] text-white md:h-[92vh] md:max-w-5xl md:rounded-2xl md:shadow-2xl">
        <div className="flex items-center justify-between gap-3 border-b border-white/10 px-4 py-3">
          <div>
            <p className="text-[11px] font-semibold uppercase tracking-[0.2em] text-burnt">Week {slot.weekNumber}</p>
            <h2 className="font-varsity text-xl uppercase tracking-[0.06em]">Pick an opponent</h2>
          </div>
          <button type="button" onClick={onClose} className="rounded-full bg-white/10 px-4 py-2 text-sm font-semibold hover:bg-white/20">
            Done
          </button>
        </div>

        {pick && (
          <div className="flex items-center justify-between gap-3 border-b border-white/10 bg-white/5 px-4 py-2">
            <div className="flex min-w-0 items-center gap-2">
              <TeamLogo college={pick.opponent} className="h-7 w-7" />
              <p className="truncate text-sm">
                <span className="text-white/60">Picked:</span> <span className="font-semibold">{pick.isAway ? "@" : "vs"} {pick.opponent.name}</span>
              </p>
            </div>
            <button type="button" disabled={busy} onClick={onRemove} className="shrink-0 rounded-full border border-white/25 px-3 py-1 text-xs font-semibold text-white/85 hover:bg-white/10">
              Remove
            </button>
          </div>
        )}

        <div className="flex flex-wrap items-center gap-2 px-4 py-3">
          <input
            type="search"
            value={query}
            onChange={(event) => setQuery(event.target.value)}
            placeholder="Search teams"
            className="min-w-0 flex-1 rounded-full border border-white/15 bg-white/10 px-4 py-2 text-sm text-white placeholder:text-white/40 focus:border-burnt focus:outline-none"
          />
          <select
            value={sort}
            onChange={(event) => setSort(event.target.value)}
            className="rounded-full border border-white/15 bg-white/10 px-3 py-2 text-sm text-white focus:outline-none"
            aria-label="Sort"
          >
            <option value="ovr">Best overall</option>
            <option value="rank">Ranking</option>
            <option value="name">Name</option>
          </select>
          <div className="flex w-full gap-2 sm:w-auto">
            {FILTERS.map(({ id, label }) => (
              <button
                key={id}
                type="button"
                onClick={() => setFilter(id)}
                className={`rounded-full px-3 py-1.5 text-xs font-semibold transition ${filter === id ? "bg-burnt text-white" : "bg-white/10 text-white/75 hover:bg-white/20"}`}
              >
                {label}
              </button>
            ))}
            <span className="ml-auto self-center text-xs text-white/50 sm:ml-2">{shown.length} teams</span>
          </div>
        </div>

        <div className="min-h-0 flex-1 overflow-y-auto px-4 pb-4">
          {options.length === 0 ? (
            <p className="py-10 text-center text-sm text-white/60">No opponents have been loaded for this week yet.</p>
          ) : (
            <div className="grid grid-cols-3 gap-2 sm:grid-cols-5 lg:grid-cols-6">
              {shown.map((option) => (
                <Tile
                  key={option.college.id}
                  option={option}
                  focused={option.college.id === focusedId}
                  picked={pick?.opponent.id === option.college.id}
                  onFocus={() => setFocusedId(option.college.id)}
                />
              ))}
            </div>
          )}
        </div>

        <div className="border-t border-white/10 bg-[#101010] p-3">
          {focused ? (
            <TeamCard key={focused.college.id} option={focused} pick={pick} busy={busy} onPick={onPick} />
          ) : (
            <p className="py-3 text-center text-sm text-white/55">Tap a team to see its ratings and pick home or away.</p>
          )}
        </div>
      </div>
    </div>
  );
}

export default OpponentPicker;
