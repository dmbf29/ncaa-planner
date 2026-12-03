import { forwardRef } from "react";
import { clsx } from "clsx";
import DepthBar from "./DepthBar";
import PlayerRow, { DepthNumber } from "./PlayerRow";
import AddPlayerForm from "./AddPlayerForm";
import { attrAbbrev, isLeaving } from "../../lib/squadPlayers";

const fmt = (n) => (n == null ? "—" : n.toFixed(1));

function HeaderStat({ label, value, delta }) {
  return (
    <div className="leading-none">
      <p className="font-crayon text-[9px] uppercase tracking-[0.15em] text-textSecondary">{label}</p>
      <p className="mt-1 font-varsity text-lg text-charcoal dark:text-white">
        {value}
        {delta != null && Math.abs(delta) >= 0.05 && (
          <span className={clsx("ml-1 font-sans text-[10px] font-semibold", delta > 0 ? "text-success" : "text-danger")}>
            {delta > 0 ? "▲" : "▼"}
            {Math.abs(delta).toFixed(1)}
          </span>
        )}
      </p>
    </div>
  );
}

function PriorityStepper({ value, busy, onChange }) {
  const btn =
    "flex h-6 w-6 items-center justify-center rounded-full transition disabled:opacity-30";
  return (
    <div className="flex flex-col items-end gap-1">
      <span className={clsx("font-crayon text-[9px] uppercase tracking-[0.15em]", value ? "text-burnt" : "text-textSecondary")}>
        {value ? "Priority" : "Set priority"}
      </span>
      <div className={clsx("flex items-center rounded-full p-0.5", value ? "bg-burnt/10 text-burnt" : "bg-charcoal/[0.06] text-textSecondary")}>
        <button type="button" onClick={() => onChange(-1)} disabled={busy || value <= 0} className={clsx(btn, value ? "hover:bg-burnt/15" : "hover:bg-charcoal/10 hover:text-charcoal")} title="Fewer priority spots">
          <i className="fa-solid fa-minus text-[9px]" aria-hidden="true" />
        </button>
        <span className="w-5 text-center font-varsity text-sm">{value}</span>
        <button type="button" onClick={() => onChange(1)} disabled={busy} className={clsx(btn, value ? "hover:bg-burnt/15" : "hover:bg-charcoal/10 hover:text-charcoal")} title="More priority spots">
          <i className="fa-solid fa-plus text-[9px]" aria-hidden="true" />
        </button>
      </div>
    </div>
  );
}

function NeedBadge({ summary, lens }) {
  const gap = lens === "next" ? summary.gap : summary.needs;
  if (gap === 0) {
    return (
      <span className="rounded-full bg-success/10 px-2 py-0.5 text-[10px] font-bold uppercase tracking-wide text-success">
        <i className="fa-solid fa-check mr-1" aria-hidden="true" />
        Set
      </span>
    );
  }
  return (
    <span className="rounded-full bg-danger/10 px-2 py-0.5 text-[10px] font-bold uppercase tracking-wide text-danger">
      Need {gap}
    </span>
  );
}

// A position: dark scoreboard header, the depth chart, then the recruiting board for it.
const PositionCard = forwardRef(function PositionCard(
  {
    board,
    summary,
    lens,
    slots, // [{ slotNum, player }] in display order
    highlightAttrs,
    dnd,
    busy,
    priorityBusy,
    showForm,
    onToggleForm,
    onCreatePlayer,
    onEditPlayer,
    onEditAttributes,
    onPriorityChange,
    onStarterLine,
    cardDragging,
  },
  ref,
) {
  const next = lens === "next";
  const returning = slots.filter((s) => s.player && !isLeaving(s.player));
  const openAfter = Math.max(0, summary.slotCount - returning.length - summary.commits.length);
  const starters = summary.startersCount;
  // Quiet "backups" label under the last starter, when anyone is below it.
  const starterRule = (afterNum, total) =>
    afterNum === starters && total > starters ? (
      <li
        key="starter-rule"
        aria-hidden="true"
        className="px-1.5 pb-0.5 pt-2.5 font-crayon text-[10px] uppercase tracking-[0.18em] text-textSecondary/55"
      >
        Backups
      </li>
    ) : null;
  const renderSlot = (slotNum, player) => {
    const starter = slotNum <= starters;
    if (!player) {
      const over = dnd.isOverSlot(slotNum);
      return (
        <li
          key={`empty-${slotNum}`}
          {...dnd.slotProps(slotNum, null)}
          className={clsx(
            "flex h-10 items-center gap-2 rounded-md border border-dashed px-1.5 text-xs transition",
            over
              ? "border-burnt bg-burnt/10 text-burnt"
              : starter
                ? "border-danger/50 text-danger/80"
                : "border-charcoal/25 text-textSecondary/70",
          )}
        >
          <DepthNumber num={slotNum} starter={starter} onClick={onStarterLine} />
          <span className="font-crayon uppercase tracking-wide">
            {over ? "Drop here" : starter ? "Open starting spot" : "Open slot"}
          </span>
        </li>
      );
    }
    return (
      <PlayerRow
        key={player.id}
        player={player}
        depthNum={slotNum}
        starter={starter}
        onDepthNumClick={onStarterLine}
        highlightAttrs={highlightAttrs}
        draggable
        dragging={dnd.isDragging(player.id)}
        dragProps={dnd.slotProps(slotNum, player.id)}
        onClick={() => onEditPlayer(player, slotNum)}
      />
    );
  };
  const ovrDelta =
    summary.nextAvgOvr != null && summary.avgOvr != null ? summary.nextAvgOvr - summary.avgOvr : null;

  return (
    <article
      ref={ref}
      onDragOver={dnd.onCardDragOver}
      onDrop={dnd.onCardDrop}
      className={clsx(
        "h-full flex flex-col overflow-hidden rounded-xl border border-border bg-surface shadow-card transition dark:border-darkborder dark:bg-darksurface",
        cardDragging && "opacity-60",
        busy && "pointer-events-none",
      )}
    >
      <header className="border-b border-border bg-warmgray/40 px-3.5 pb-3 pt-3 text-charcoal dark:border-darkborder dark:text-white">
        <div className="flex items-start gap-2">
          <button
            type="button"
            draggable
            onDragStart={dnd.onCardDragStart}
            onDragEnd={dnd.onCardDragEnd}
            className="mt-1 cursor-grab text-charcoal/25 transition hover:text-charcoal dark:text-white/30 dark:hover:text-white"
            title="Drag to reorder positions"
          >
            <i className="fa-solid fa-grip-vertical" aria-hidden="true" />
          </button>
          <div className="min-w-0 flex-1">
            <div className="flex items-center gap-2">
              <h3 className="font-varsity text-xl uppercase leading-none tracking-[0.07em]">
                {/* A dark name tab anchors each card without darkening the whole header. */}
                <button
                  type="button"
                  onClick={onEditAttributes}
                  className="rounded-md bg-charcoal px-2.5 pb-1 pt-1.5 uppercase text-white transition hover:bg-burnt dark:bg-white dark:text-charcoal"
                  title="Choose which ratings show for this position"
                >
                  {board.name}
                </button>
              </h3>
              <NeedBadge summary={summary} lens={lens} />
              {busy && <i className="fa-solid fa-spinner fa-spin text-xs text-textSecondary" aria-hidden="true" />}
            </div>
            <div className="mt-2.5 flex flex-wrap gap-x-5 gap-y-2">
              <HeaderStat
                label={starters > 1 ? `Starters (${starters})` : "Starter"}
                value={summary.starterOvr ?? "—"}
              />
              <HeaderStat
                label={next ? "Avg next yr" : "Avg ovr"}
                value={fmt(next ? summary.nextAvgOvr : summary.avgOvr)}
                delta={next ? ovrDelta : null}
              />
              <HeaderStat
                label="NIL"
                value={
                  <span className="inline-flex items-center gap-1">
                    <i className="fa-solid fa-diamond text-[9px] text-textSecondary" aria-hidden="true" />
                    {summary.nilTotal.toLocaleString()}
                  </span>
                }
              />
            </div>
          </div>
          <PriorityStepper value={summary.priorities} busy={priorityBusy} onChange={onPriorityChange} />
        </div>
        <DepthBar summary={summary} lens={lens} className="mt-3 h-1.5" />
      </header>

      <section className="space-y-1 px-2.5 pb-4 pt-2.5">
        <div className="flex items-center justify-between px-1 pb-1">
          <span
            className="font-crayon text-[11px] uppercase tracking-[0.15em] text-textSecondary"
            title="Click a depth number to set how many start"
          >
            {next ? "Projected depth" : "Depth chart"}
          </span>
          <button
            type="button"
            onClick={onEditAttributes}
            className="flex items-center gap-1 text-[10px] font-semibold uppercase tracking-wide text-textSecondary/70 transition hover:text-burnt"
            title="Choose which ratings show on each row"
          >
            {highlightAttrs.length ? highlightAttrs.map(attrAbbrev).join(" · ") : "Ratings"}
            <i className="fa-solid fa-sliders text-[9px]" aria-hidden="true" />
          </button>
        </div>
        <ul className="space-y-1">
          {next ? (
            <>
              {returning.flatMap((s, i) => [
                <PlayerRow
                  key={s.player.id}
                  player={s.player}
                  depthNum={i + 1}
                  starter={i < starters}
                  highlightAttrs={highlightAttrs}
                  onClick={() => onEditPlayer(s.player, s.slotNum)}
                />,
                starterRule(i + 1, returning.length + summary.commits.length + openAfter),
              ])}
              {summary.commits.map((p) => (
                <PlayerRow
                  key={p.id}
                  player={p}
                  variant="incoming"
                  highlightAttrs={highlightAttrs}
                  onClick={() => onEditPlayer(p, null)}
                />
              ))}
              {Array.from({ length: openAfter }).map((_, i) => (
                <li
                  key={`open-${i}`}
                  className="flex h-10 items-center gap-2 rounded-md border border-dashed border-danger/40 px-3 text-xs font-semibold uppercase tracking-wide text-danger/70"
                >
                  <i className="fa-solid fa-user-plus text-[10px]" aria-hidden="true" />
                  Open — recruit
                </li>
              ))}
            </>
          ) : (
            slots.flatMap(({ slotNum, player }) => [renderSlot(slotNum, player), starterRule(slotNum, slots.length)])
          )}
        </ul>
      </section>

      <section
        {...dnd.boardProps}
        className={clsx(
          "flex-1 space-y-1 border border-dashed px-2.5 pb-3 pt-2.5 transition",
          dnd.isOverBoard
            ? "border-burnt bg-burnt/10"
            : "border-border bg-warmgray/45 dark:border-darkborder dark:bg-white/[0.03]",
        )}
      >
        <div className="flex items-center justify-between px-1 pb-1">
          <span className="font-crayon text-[11px] uppercase tracking-[0.15em] text-textSecondary">
            Recruiting board
            {summary.pool.length > 0 && (
              <span className="ml-2 font-sans normal-case tracking-normal text-textSecondary/70">
                {summary.targets.length} {summary.targets.length === 1 ? "target" : "targets"}
                {summary.commits.length > 0 && (
                  <span className="text-[#4d7c0f]"> · {summary.commits.length} committed</span>
                )}
              </span>
            )}
          </span>
          {!showForm && (
            <button
              type="button"
              onClick={onToggleForm}
              className="inline-flex items-center gap-1 rounded-md px-2 py-0.5 text-xs font-semibold text-burnt transition hover:bg-burnt/10"
            >
              <i className="fa-solid fa-plus text-[10px]" aria-hidden="true" />
              Add
            </button>
          )}
        </div>
        {showForm && (
          <AddPlayerForm
            highlightAttrs={highlightAttrs}
            busy={busy}
            onSubmit={onCreatePlayer}
            onCancel={onToggleForm}
          />
        )}
        {summary.pool.length > 0 ? (
          <ul className="space-y-1">
            {summary.pool.map((p) => (
              <PlayerRow
                key={p.id}
                player={p}
                variant="board"
                highlightAttrs={highlightAttrs}
                draggable
                dragging={dnd.isDragging(p.id)}
                dragProps={dnd.poolProps(p.id)}
                onClick={() => onEditPlayer(p, null)}
              />
            ))}
          </ul>
        ) : (
          !showForm && (
            <p className="px-1 py-1.5 text-xs text-textSecondary/70">
              {dnd.isOverBoard ? "Drop to move onto the board" : ""}
            </p>
          )
        )}
      </section>
    </article>
  );
});

export default PositionCard;
