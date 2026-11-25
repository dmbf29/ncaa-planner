import { useEffect } from "react";
import { clsx } from "clsx";
import FlagPicker from "../FlagPicker";
import {
  STATUS_FLAG_NAMES,
  defaultAttributeOptions,
  getBoardHighlightedAttributes,
  humanizeAttr,
  normalizeAttrKey,
} from "../../lib/squadPlayers";
import {
  ArchetypeSelect,
  ClassSelect,
  DevTraitButtons,
  FieldLabel,
  GemBustToggle,
  StarPicker,
  inputClass,
} from "./PlayerFormControls";
import { OvrBox } from "./PlayerRow";

function ModalShell({ kicker, title, right, onClose, children, footer }) {
  useEffect(() => {
    const onKey = (e) => e.key === "Escape" && onClose();
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [onClose]);

  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/60 px-4" onMouseDown={onClose}>
      <div
        className="flex max-h-[92vh] w-full max-w-lg flex-col overflow-hidden rounded-xl bg-surface shadow-2xl dark:bg-darksurface"
        onMouseDown={(e) => e.stopPropagation()}
      >
        <div className="flex items-center gap-3 bg-charcoal px-5 py-3.5 text-white">
          <div className="min-w-0 flex-1">
            <p className="font-crayon text-[10px] uppercase tracking-[0.2em] text-burnt">{kicker}</p>
            <h3 className="truncate font-varsity text-xl uppercase tracking-[0.06em]">{title}</h3>
          </div>
          {right}
          <button onClick={onClose} className="text-white/50 transition hover:text-white" aria-label="Close">
            <i className="fa-solid fa-xmark text-lg" aria-hidden="true" />
          </button>
        </div>
        <div className="flex-1 space-y-4 overflow-y-auto px-5 py-4">{children}</div>
        <div className="flex items-center gap-2 border-t border-border bg-warmgray/40 px-5 py-3 dark:border-darkborder dark:bg-white/5">
          {footer}
        </div>
      </div>
    </div>
  );
}

const secondaryBtn =
  "rounded-md border border-border px-4 py-2 text-sm font-semibold text-textSecondary hover:bg-border/40 dark:border-darkborder dark:text-white dark:hover:bg-white/10";
const primaryBtn =
  "rounded-md bg-burnt px-4 py-2 text-sm font-semibold text-white transition hover:bg-burnt/85 disabled:opacity-60";

// Pick which ratings show as columns on every row of a position.
export function AttributeModal({ draft, board, onClose, onSave, onToggle, onCustomChange, onAddCustom, busy }) {
  if (!draft.boardId || !board) return null;
  const options = Array.from(
    new Set([...defaultAttributeOptions, ...getBoardHighlightedAttributes(board), ...(draft.selected || [])]),
  );

  return (
    <ModalShell
      kicker="Spotlight ratings"
      title={board.name}
      onClose={onClose}
      footer={
        <>
          <span className="text-xs text-textSecondary">{(draft.selected || []).length} selected · 3-4 fits best</span>
          <span className="flex-1" />
          <button onClick={onClose} className={secondaryBtn}>
            Cancel
          </button>
          <button onClick={onSave} disabled={busy} className={primaryBtn}>
            {busy ? "Saving..." : "Save"}
          </button>
        </>
      }
    >
      <p className="text-sm text-textSecondary">
        These show as columns on each player row and as fields in the player forms for this position.
      </p>
      <div className="flex flex-wrap gap-1.5">
        {options.map((attr) => {
          const selected = (draft.selected || []).includes(attr);
          return (
            <button
              key={attr}
              type="button"
              onClick={() => onToggle(attr)}
              aria-pressed={selected}
              className={clsx(
                "rounded-full border px-3 py-1 text-xs font-semibold transition",
                selected
                  ? "border-charcoal bg-charcoal text-white dark:border-white dark:bg-white dark:text-charcoal"
                  : "border-border text-charcoal hover:bg-border/40 dark:border-darkborder dark:text-white dark:hover:bg-white/10",
              )}
            >
              {humanizeAttr(attr)}
            </button>
          );
        })}
      </div>
      <div className="flex gap-2">
        <input
          value={draft.custom}
          onChange={(e) => onCustomChange(e.target.value)}
          onKeyDown={(e) => {
            if (e.key === "Enter") {
              e.preventDefault();
              onAddCustom();
            }
          }}
          placeholder="Add a custom rating (e.g. release)"
          className={inputClass}
        />
        <button type="button" onClick={onAddCustom} className={secondaryBtn}>
          Add
        </button>
      </div>
    </ModalShell>
  );
}

export function PlayerEditModal({ editing, flags, onClose, onSaveDraft, onSave, onDelete, busy }) {
  if (!editing) return null;
  const set = (key) => (val) => onSaveDraft({ ...editing, [key]: val });

  const classValue =
    editing.classYear ||
    flags.find((f) => STATUS_FLAG_NAMES.includes(f.name) && (editing.flagIds || []).includes(f.id))?.name ||
    "";

  const onClassChange = (val) => {
    const statusFlag = flags.find((f) => STATUS_FLAG_NAMES.includes(f.name) && f.name === val);
    onSaveDraft((prev) => {
      const statusFlagIds = flags.filter((f) => STATUS_FLAG_NAMES.includes(f.name)).map((f) => f.id);
      const flagIds = (prev.flagIds || []).filter((fid) => !statusFlagIds.includes(fid));
      return {
        ...prev,
        classYear: statusFlag ? "" : val,
        flagIds: statusFlag ? [...flagIds, statusFlag.id] : flagIds,
      };
    });
  };

  const removal = [
    { value: "graduated", label: "Graduated", icon: "fa-graduation-cap" },
    { value: "departed", label: "Departed", icon: "fa-door-open" },
  ];

  return (
    <ModalShell
      kicker={editing.slotNum ? `Depth #${editing.slotNum}` : "Recruiting board"}
      title={editing.name || "Player"}
      onClose={onClose}
      right={<OvrBox value={editing.overall} className="h-10 w-10 text-lg" />}
      footer={
        <>
          <button
            onClick={() => {
              if (busy) return;
              const message =
                "Delete this player completely? This cannot be undone. To keep their name, mark them graduated or departed instead.";
              if (window.confirm(message)) onDelete();
            }}
            disabled={busy}
            className="rounded-md px-3 py-2 text-sm text-textSecondary transition hover:bg-danger/10 hover:text-danger disabled:opacity-60"
            title="Delete player"
          >
            <i className="fa-solid fa-trash-can" aria-hidden="true" />
          </button>
          <span className="flex-1" />
          <button onClick={onClose} className={secondaryBtn}>
            Cancel
          </button>
          <button onClick={() => onSave(editing, false)} disabled={busy} className={primaryBtn}>
            {busy ? "Saving..." : "Save"}
          </button>
        </>
      }
    >
      <div className="flex flex-wrap items-center justify-between gap-2">
        <StarPicker value={editing.starRating} onChange={set("starRating")} />
        <GemBustToggle value={editing.recruitStatus} onChange={set("recruitStatus")} />
      </div>
      <div className="grid gap-3 sm:grid-cols-2">
        <label className="space-y-1">
          <FieldLabel>Name</FieldLabel>
          <input value={editing.name} onChange={(e) => set("name")(e.target.value)} className={inputClass} />
        </label>
        <label className="space-y-1">
          <FieldLabel>Archetype</FieldLabel>
          <ArchetypeSelect value={editing.archetype} onChange={set("archetype")} placeholder="—" />
        </label>
      </div>
      <div className="grid grid-cols-3 gap-3">
        <label className="space-y-1">
          <FieldLabel>Overall</FieldLabel>
          <input type="number" value={editing.overall} onChange={(e) => set("overall")(e.target.value)} className={inputClass} />
        </label>
        <label className="space-y-1">
          <FieldLabel>NIL</FieldLabel>
          <input
            type="number"
            min="0"
            value={editing.nilAmount}
            onChange={(e) => set("nilAmount")(e.target.value)}
            className={inputClass}
          />
        </label>
        <label className="space-y-1">
          <FieldLabel>Class</FieldLabel>
          <ClassSelect value={classValue} onChange={onClassChange} placeholder="—" />
        </label>
        <label className="space-y-1">
          <FieldLabel>Height</FieldLabel>
          <input
            value={editing.heightText}
            onChange={(e) => set("heightText")(e.target.value)}
            placeholder={`6'2"`}
            className={inputClass}
          />
        </label>
        <label className="space-y-1">
          <FieldLabel>Weight</FieldLabel>
          <input
            type="number"
            min="0"
            value={editing.weightLbs}
            onChange={(e) => set("weightLbs")(e.target.value)}
            placeholder="lbs"
            className={inputClass}
          />
        </label>
      </div>
      <div className="space-y-1">
        <FieldLabel>Dev trait</FieldLabel>
        <DevTraitButtons value={editing.devTrait} onChange={set("devTrait")} />
      </div>
      {(editing.highlightedAttributes || []).length > 0 && (
        <div className="grid grid-cols-3 gap-3">
          {editing.highlightedAttributes.map((attr) => {
            const key = normalizeAttrKey(attr);
            return (
              <label key={attr} className="space-y-1">
                <FieldLabel>{humanizeAttr(attr)}</FieldLabel>
                <input
                  type="number"
                  inputMode="numeric"
                  value={editing.attributeValues?.[key] ?? ""}
                  onChange={(e) =>
                    onSaveDraft((prev) => ({
                      ...prev,
                      attributeValues: { ...(prev?.attributeValues || {}), [key]: e.target.value },
                    }))
                  }
                  className={inputClass}
                />
              </label>
            );
          })}
        </div>
      )}
      <FlagPicker
        flags={flags.filter((f) => !STATUS_FLAG_NAMES.includes(f.name))}
        selectedIds={editing.flagIds || []}
        disabled={busy}
        onToggle={(flagId) =>
          onSaveDraft((prev) => ({
            ...prev,
            flagIds: (prev.flagIds || []).includes(flagId)
              ? prev.flagIds.filter((fid) => fid !== flagId)
              : [...(prev.flagIds || []), flagId],
          }))
        }
      />
      <div className="grid gap-3 border-t border-border pt-4 dark:border-darkborder sm:grid-cols-2">
        <label className="space-y-1">
          <FieldLabel>Move to position</FieldLabel>
          <select
            value={editing.boardSelection || ""}
            onChange={(e) => onSaveDraft((prev) => ({ ...prev, boardSelection: e.target.value || null }))}
            className={inputClass}
          >
            <option value="">— Keep current —</option>
            {editing.boardOptions?.map((b) => (
              <option key={b.id} value={b.id}>
                {b.label}
              </option>
            ))}
          </select>
        </label>
        <div className="space-y-1">
          <FieldLabel>Remove from roster</FieldLabel>
          <div className="grid grid-cols-2 gap-1.5">
            {removal.map((opt) => {
              const selected = editing.status === opt.value;
              return (
                <button
                  key={opt.value}
                  type="button"
                  onClick={() => set("status")(opt.value)}
                  aria-pressed={selected}
                  className={clsx(
                    "flex items-center justify-center gap-1.5 rounded-md border px-2 py-1.5 text-xs font-semibold transition",
                    selected
                      ? "border-danger bg-danger/10 text-danger"
                      : "border-border text-textSecondary hover:bg-border/40 dark:border-darkborder dark:text-white",
                  )}
                >
                  <i className={clsx("fa-solid", opt.icon)} aria-hidden="true" />
                  {opt.label}
                </button>
              );
            })}
          </div>
        </div>
      </div>
    </ModalShell>
  );
}
