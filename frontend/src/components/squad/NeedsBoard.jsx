import { clsx } from "clsx";
import DepthBar from "./DepthBar";

// Every position on the team in one strip: how deep it is, what's leaving, and what's still
// unfilled after commits. This is the "where do I recruit" view; click a tile to jump to it.
function NeedTile({ board, summary, lens, active, onSelect }) {
  const gap = lens === "next" ? summary.gap : summary.needs;
  const covered = gap === 0;
  return (
    <button
      type="button"
      onClick={() => onSelect(board)}
      className={clsx(
        "group relative flex min-w-[4.75rem] flex-1 flex-col gap-1.5 rounded-md border bg-surface px-2 pb-1.5 pt-1.5 text-left transition hover:-translate-y-0.5 hover:shadow-card dark:bg-darksurface",
        summary.priorities > 0 ? "border-burnt ring-1 ring-burnt/40" : "border-border dark:border-darkborder",
        !active && "opacity-80 hover:opacity-100",
      )}
      title={`${board.name}: ${summary.depth.length}/${summary.slotCount} filled, ${summary.leaving.length} leaving, ${summary.commits.length} committed`}
    >
      <div className="flex items-center justify-between gap-1">
        <span className="font-varsity text-sm uppercase leading-none tracking-wide">{board.name}</span>
        {summary.priorities > 0 && (
          <span className="rounded-full bg-burnt px-1.5 text-[10px] font-bold leading-4 text-white" title="Priority spots">
            {summary.priorities}
          </span>
        )}
      </div>
      <DepthBar summary={summary} lens={lens} className="h-1.5" />
      <span
        className={clsx(
          "text-[10px] font-semibold uppercase tracking-wide",
          covered ? "text-success" : "text-danger",
        )}
      >
        {covered ? (
          <>
            <i className="fa-solid fa-check mr-1" aria-hidden="true" />
            Set
          </>
        ) : (
          `Need ${gap}`
        )}
        {lens === "now" && summary.commits.length > 0 && (
          <span className="ml-1 text-[#65A30D]">+{summary.commits.length}</span>
        )}
      </span>
    </button>
  );
}

function NeedsBoard({ squads, boardsBySquad, summaries, currentSquadId, lens, onSelect, onClearPriorities }) {
  const all = Object.values(summaries);
  const totalNeeds = all.reduce((s, x) => s + (lens === "next" ? x.gap : x.needs), 0);
  const totalPriorities = all.reduce((s, x) => s + x.priorities, 0);

  return (
    <section className="rounded-xl border border-border bg-surface/70 p-4 shadow-card dark:border-darkborder dark:bg-darksurface/70">
      <div className="mb-3 flex flex-wrap items-center gap-x-4 gap-y-1">
        <h2 className="font-varsity text-sm uppercase tracking-[0.18em]">Recruiting Needs</h2>
        <span className="text-xs text-textSecondary">
          <span className="font-semibold text-danger">{totalNeeds}</span>{" "}
          {lens === "next" ? "spots still open after commits" : "spots open or leaving"}
          {totalPriorities > 0 && (
            <>
              {" · "}
              <span className="font-semibold text-burnt">{totalPriorities}</span> priority spots
              <button
                type="button"
                onClick={onClearPriorities}
                className="ml-2 text-textSecondary/60 transition hover:text-danger"
                title="Clear all priority spots"
              >
                <i className="fa-solid fa-xmark" aria-hidden="true" /> clear
              </button>
            </>
          )}
        </span>
        <span className="ml-auto hidden items-center gap-3 text-[10px] uppercase tracking-wide text-textSecondary md:flex">
          <span className="flex items-center gap-1">
            <span className="h-2 w-3 rounded-sm border border-dashed border-charcoal/40" /> open
          </span>
          <span className="flex items-center gap-1">
            <span
              className="h-2 w-3 rounded-sm bg-[#991B1B] opacity-60"
              style={{
                backgroundImage:
                  "repeating-linear-gradient(135deg, rgba(255,255,255,0.55) 0 2px, transparent 2px 5px)",
              }}
            />{" "}
            leaving
          </span>
          <span className="flex items-center gap-1">
            <span className="h-2 w-3 rounded-sm bg-[#65A30D]" /> commit
          </span>
        </span>
      </div>
      <div className="flex flex-col gap-4 xl:flex-row">
        {squads.map((sq) => {
          const boards = boardsBySquad[sq.id] || [];
          if (!boards.length) return null;
          return (
            <div key={sq.id} className="min-w-0" style={{ flex: `${boards.length} 1 0%` }}>
              <p className="mb-1.5 font-crayon text-[11px] uppercase tracking-[0.15em] text-textSecondary">{sq.name}</p>
              <div className="flex flex-wrap gap-1.5">
                {boards.map((board) => (
                  <NeedTile
                    key={board.id}
                    board={board}
                    summary={summaries[board.id]}
                    lens={lens}
                    active={String(sq.id) === String(currentSquadId)}
                    onSelect={onSelect}
                  />
                ))}
              </div>
            </div>
          );
        })}
      </div>
    </section>
  );
}

export default NeedsBoard;
