import { Link } from "react-router-dom";
import { clsx } from "clsx";
import { CLASS_TONES, STATUS_FLAG_NAMES } from "../../lib/squadPlayers";

const CLASS_ORDER = ["SR", "JR", "SO", "FR"];

function Stat({ label, value, sub, tone }) {
  return (
    <div className="min-w-0">
      <p className="font-crayon text-[10px] uppercase tracking-[0.15em] text-white/55">{label}</p>
      <p className={clsx("font-varsity text-2xl leading-none", tone)}>{value}</p>
      {sub != null && <p className="mt-1 text-[11px] text-white/50">{sub}</p>}
    </div>
  );
}

function Diamond({ value }) {
  return (
    <span className="inline-flex items-center gap-1">
      <i className="fa-solid fa-diamond text-[8px]" aria-hidden="true" />
      {Number(value || 0).toLocaleString()}
    </span>
  );
}

// One bar for the whole roster, split by class, so an old or young team shows at a glance.
function CompositionBar({ roster }) {
  const total = roster.rostered.length || 1;
  return (
    <div>
      <div className="flex h-2.5 overflow-hidden rounded-full bg-white/10">
        {CLASS_ORDER.map((cls) => {
          const count = roster.byClass[cls].length;
          if (!count) return null;
          return (
            <div
              key={cls}
              className="h-full first:rounded-l-full last:rounded-r-full"
              style={{ width: `${(count / total) * 100}%`, backgroundColor: CLASS_TONES[cls].hex }}
              title={`${CLASS_TONES[cls].label}: ${count}`}
            />
          );
        })}
      </div>
      <div className="mt-2 grid grid-cols-4 gap-2">
        {CLASS_ORDER.map((cls) => (
          <div key={cls} className="flex items-baseline gap-1.5">
            <span className="h-2 w-2 shrink-0 rounded-sm" style={{ backgroundColor: CLASS_TONES[cls].hex }} />
            <span className="text-[11px] font-semibold text-white/60">{cls}</span>
            <span className="font-varsity text-base leading-none">{roster.byClass[cls].length}</span>
            <span className="hidden text-[10px] text-white/40 2xl:inline">
              <Diamond value={roster.nil(roster.byClass[cls])} />
            </span>
          </div>
        ))}
      </div>
    </div>
  );
}

function FlagCounts({ flags, players }) {
  const counts = (flags || [])
    .filter((f) => !STATUS_FLAG_NAMES.includes(f.name))
    .map((flag) => ({
      flag,
      count: (players || []).filter((p) => (p.flags || []).some((pf) => pf.id === flag.id)).length,
    }))
    .filter((c) => c.count > 0);
  if (!counts.length) return null;
  return (
    <div className="flex flex-wrap gap-1.5">
      {counts.map(({ flag, count }) => (
        <span
          key={flag.id}
          className="inline-flex items-center gap-1.5 rounded-full bg-white/10 px-2 py-0.5 text-[11px] capitalize text-white/80"
          title={`${count} flagged ${flag.name}`}
        >
          <i className={clsx(flag.icon, "text-[10px]")} style={{ color: flag.color }} aria-hidden="true" />
          {flag.name}
          <span className="font-semibold text-white">{count}</span>
        </span>
      ))}
    </div>
  );
}

function SquadHeader({ team, teamId, squadId, roster, flags, players, lens, onLensChange }) {
  const squads = team?.squads || [];

  return (
    <header className="overflow-hidden rounded-xl bg-charcoal text-white shadow-card">
      <div className="grid gap-6 px-5 pb-0 pt-5 lg:grid-cols-[minmax(0,1fr)_minmax(0,34rem)]">
        <div className="flex min-w-0 flex-col justify-between gap-5">
          <div className="flex items-center gap-4">
            {team?.collegeLogoUrl ? (
              <img src={team.collegeLogoUrl} alt="" className="h-14 w-14 shrink-0 object-contain" />
            ) : (
              <span className="flex h-14 w-14 shrink-0 items-center justify-center rounded-full bg-white/10 font-varsity text-2xl">
                {team?.name?.[0] || "?"}
              </span>
            )}
            <div className="min-w-0">
              <p className="font-crayon text-[11px] uppercase tracking-[0.2em] text-burnt">
                Depth Chart &amp; Recruiting Board
              </p>
              <h1 className="flex items-center gap-3 truncate font-varsity text-3xl uppercase tracking-[0.06em] md:text-4xl">
                <span className="truncate">{team ? team.name : "Loading..."}</span>
                <Link
                  to={`/teams/${teamId}/setup`}
                  className="text-base text-white/40 transition hover:text-white"
                  title="Team setup"
                >
                  <i className="fa-solid fa-gear" aria-hidden="true" />
                </Link>
              </h1>
            </div>
          </div>

          <div className="flex flex-wrap items-end justify-between gap-3">
            <nav className="flex gap-1" aria-label="Squads">
              {squads.map((sq) => {
                const active = String(sq.id) === String(squadId);
                return (
                  <Link
                    key={sq.id}
                    to={`/teams/${teamId}/squads/${sq.id}`}
                    className={clsx(
                      "rounded-t-lg px-5 pb-2.5 pt-2 font-varsity text-sm uppercase tracking-[0.12em] transition",
                      active
                        ? "bg-warmgray text-charcoal"
                        : "text-white/60 hover:bg-white/10 hover:text-white",
                    )}
                    aria-current={active ? "page" : undefined}
                  >
                    {sq.name}
                  </Link>
                );
              })}
            </nav>
            <div className="mb-2.5 flex flex-wrap items-center gap-2">
              <div className="flex rounded-full bg-white/10 p-0.5 text-[11px] font-semibold uppercase tracking-wide">
                {[
                  { value: "now", label: "This season" },
                  { value: "next", label: "Next season" },
                ].map((opt) => (
                  <button
                    key={opt.value}
                    type="button"
                    onClick={() => onLensChange(opt.value)}
                    className={clsx(
                      "rounded-full px-3 py-1 transition",
                      lens === opt.value ? "bg-white text-charcoal" : "text-white/60 hover:text-white",
                    )}
                    aria-pressed={lens === opt.value}
                  >
                    {opt.label}
                  </button>
                ))}
              </div>
              <Link
                to={`/teams/${teamId}/graduates`}
                className="rounded-md border border-white/20 px-3 py-1.5 font-varsity text-xs uppercase tracking-wide text-white/80 transition hover:bg-white/10"
              >
                Alumni
              </Link>
              <Link
                to={`/teams/${teamId}/batch-update`}
                className="rounded-md bg-burnt px-3 py-1.5 font-varsity text-xs uppercase tracking-wide text-white transition hover:bg-burnt/85"
              >
                Batch Update
              </Link>
            </div>
          </div>
        </div>

        <div className="mb-5 space-y-4 rounded-lg bg-white/[0.06] p-4">
          <div className="grid grid-cols-4 gap-3">
            <Stat label="Roster" value={roster.rostered.length} sub={<Diamond value={roster.nil(roster.rostered)} />} />
            <Stat
              label="Leaving"
              value={roster.leaving.length}
              tone={roster.leaving.length ? "text-[#F08080]" : undefined}
              sub={<Diamond value={roster.nil(roster.leaving)} />}
            />
            <Stat
              label="Commits"
              value={roster.commits.length}
              tone={roster.commits.length ? "text-[#7BC47F]" : undefined}
              sub={`${roster.onBoards} on boards`}
            />
            <Stat label="Next year" value={roster.projected} sub="projected" />
          </div>
          <CompositionBar roster={roster} />
          <FlagCounts flags={flags} players={players} />
        </div>
      </div>
    </header>
  );
}

export default SquadHeader;
