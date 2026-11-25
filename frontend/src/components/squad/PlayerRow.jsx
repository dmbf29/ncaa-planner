import { clsx } from "clsx";
import PlayerFlagIcons from "../PlayerFlagIcons";
import { formatHeight } from "../../lib/height";
import {
  CLASS_TONES,
  STATUS_FLAG_NAMES,
  archetypeShort,
  attrAbbrev,
  baseClass,
  classLabel,
  devTraitMeta,
  getAttrValueFromMap,
  getPlayerAttributes,
  getRecruitStatus,
  isCommit,
  leavingReason,
  ovrTone,
} from "../../lib/squadPlayers";

export function ClassPill({ player }) {
  const label = classLabel(player);
  if (!label) return null;
  const hex = CLASS_TONES[baseClass(player)]?.hex;
  const commit = isCommit(player);
  return (
    <span
      className={clsx(
        "inline-flex min-w-[3.25rem] items-center justify-center rounded-full border px-1.5 py-px text-[10px] font-semibold",
        !hex && (commit ? "border-[#65A30D]/40 bg-[#65A30D]/10 text-[#4d7c0f]" : "border-border bg-charcoal/5 text-textSecondary"),
      )}
      style={hex ? { color: hex, backgroundColor: `${hex}1A`, borderColor: `${hex}40` } : undefined}
    >
      {label}
    </span>
  );
}

export function OvrBox({ value, className = "h-8 w-8 text-base" }) {
  return (
    <span
      className={clsx(
        "flex shrink-0 items-center justify-center rounded-md font-varsity leading-none",
        ovrTone(value),
        className,
      )}
    >
      {value || "—"}
    </span>
  );
}

function Stars({ count, status }) {
  if (!count && status === "normal") return null;
  const tone = status === "gem" ? "text-success" : status === "bust" ? "text-danger" : "text-warning";
  return (
    <span className={clsx("inline-flex items-center gap-0.5", tone)} title={status !== "normal" ? status : undefined}>
      {count ? (
        <>
          <span className="font-semibold">{count}</span>
          <i className="fa-solid fa-star text-[8px]" aria-hidden="true" />
        </>
      ) : null}
      {status === "gem" && <i className="fa-solid fa-gem ml-0.5 text-[9px]" aria-hidden="true" />}
      {status === "bust" && <i className="fa-solid fa-heart-crack ml-0.5 text-[9px]" aria-hidden="true" />}
    </span>
  );
}

// The depth number doubles as the starter-line control: click #3 and the top three start.
export function DepthNumber({ num, starter, onClick }) {
  const cls = clsx(
    "flex h-6 w-6 shrink-0 items-center justify-center rounded font-varsity text-xs transition focus:outline-none focus-visible:ring-2 focus-visible:ring-burnt",
    starter ? "bg-charcoal text-white dark:bg-white dark:text-charcoal" : "text-textSecondary",
  );
  if (!onClick) return <span className={cls}>{num}</span>;
  return (
    <button
      type="button"
      draggable={false}
      onClick={(e) => {
        e.stopPropagation();
        onClick(num);
      }}
      className={clsx(cls, starter ? "hover:bg-burnt" : "hover:bg-charcoal/10 hover:text-charcoal")}
      title={starter ? "Starter · click to make this the last starter" : `Start the top ${num}`}
    >
      {num}
    </button>
  );
}

// One player, one row. Depth rows lead with their depth number; board rows with nothing.
function PlayerRow({
  player,
  depthNum = null,
  starter = false,
  onDepthNumClick, // sets the starter line at this row
  highlightAttrs = [],
  variant = "depth", // depth | board | incoming
  showLeaving = true,
  dragging = false,
  draggable = false,
  onClick,
  dragProps = {},
}) {
  if (!player) return null;
  const archetype = archetypeShort(player.archetype);
  const trait = player.devTrait ?? player.dev_trait;
  const traitMeta = trait ? devTraitMeta[trait] : null;
  const nil = player.nilAmount ?? player.nil_amount;
  const height = player.heightInches ?? player.height_inches;
  const weight = player.weightLbs ?? player.weight_lbs;
  const star = player.starRating ?? player.star_rating;
  const recruitStatus = variant === "depth" ? "normal" : getRecruitStatus(player);
  const attrs = getPlayerAttributes(player);
  const leaving = showLeaving && variant === "depth" ? leavingReason(player) : null;
  const flags = (player.flags || []).filter((f) => !STATUS_FLAG_NAMES.includes(f.name));

  return (
    <li
      className={clsx(
        "group relative flex items-center gap-2 rounded-md border py-1.5 pl-1.5 pr-1.5 transition",
        variant === "incoming"
          ? "border-dashed border-[#65A30D]/60 bg-[#65A30D]/[0.06]"
          : variant === "depth" && !starter
            ? // Backups sit flat on a light tint; only starters get the raised, bordered card.
              "border-transparent bg-charcoal/[0.035] hover:border-charcoal/20 hover:bg-surface dark:bg-white/[0.03] dark:hover:bg-darksurface"
            : "border-border bg-surface hover:border-charcoal/30 dark:border-darkborder dark:bg-darksurface",
        leaving && "bg-danger/[0.03]",
        draggable && "cursor-grab active:cursor-grabbing",
        dragging && "opacity-50 ring-2 ring-burnt/50",
      )}
      draggable={draggable}
      onClick={onClick}
      {...dragProps}
    >
      {leaving && <span className="absolute inset-y-1 left-0 w-[3px] rounded-r bg-danger/70" aria-hidden="true" />}
      {variant === "incoming" && (
        <span className="flex h-6 w-6 shrink-0 items-center justify-center text-[#4d7c0f]">
          <i className="fa-solid fa-file-signature text-[10px]" aria-hidden="true" />
        </span>
      )}
      {variant === "depth" && <DepthNumber num={depthNum} starter={starter} onClick={onDepthNumClick} />}

      <div className="min-w-0 flex-1">
        <div className="flex min-w-0 items-center gap-1.5">
          <span
            className={clsx(
              "truncate text-[13px] font-semibold leading-tight text-textPrimary dark:text-white",
              leaving && "text-textPrimary/70",
            )}
          >
            {player.name || `#${player.id}`}
          </span>
          <PlayerFlagIcons flags={flags} className="shrink-0" />
          {leaving && (
            <span className="shrink-0 rounded bg-danger/10 px-1 text-[9px] font-bold uppercase tracking-wide text-danger">
              {leaving}
            </span>
          )}
        </div>
        <div className="mt-0.5 flex min-w-0 items-center gap-2 text-[11px] leading-none text-textSecondary dark:text-white/60">
          {(height || weight) && (
            <span className="hidden whitespace-nowrap sm:inline" title="Height / weight">
              {[height && formatHeight(height), weight && `${weight}`].filter(Boolean).join(" · ")}
            </span>
          )}
          {archetype && <span className="font-semibold">{archetype}</span>}
          {traitMeta && trait !== "normal" && (
            <span className={clsx("inline-flex items-center gap-1", traitMeta.color)} title={`${traitMeta.label} dev`}>
              <i className={clsx("fa-solid", traitMeta.icon, "text-[9px]")} aria-hidden="true" />
              <span className="hidden sm:inline">{traitMeta.label}</span>
            </span>
          )}
          <Stars count={star} status={recruitStatus} />
          {nil != null && Number(nil) > 0 && (
            <span className="inline-flex items-center gap-0.5" title="NIL">
              <i className="fa-solid fa-diamond text-[7px]" aria-hidden="true" />
              {nil}
            </span>
          )}
        </div>
      </div>

      {highlightAttrs.length > 0 && (
        <div className="hidden shrink-0 items-center gap-1 sm:flex">
          {highlightAttrs.map((attr) => (
            <span key={attr} className="flex w-7 flex-col items-center leading-none" title={attr}>
              <span className="text-[8px] font-semibold uppercase tracking-wide text-textSecondary/60">
                {attrAbbrev(attr)}
              </span>
              <span className="mt-0.5 text-xs font-semibold text-textPrimary dark:text-white">
                {getAttrValueFromMap(attrs, attr) ?? "—"}
              </span>
            </span>
          ))}
        </div>
      )}
      <ClassPill player={player} />
      <OvrBox value={player.overall} />
    </li>
  );
}

export default PlayerRow;
