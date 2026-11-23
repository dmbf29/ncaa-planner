import { useState } from "react";
import { humanizeAttr } from "../../lib/squadPlayers";
import {
  ArchetypeSelect,
  ClassSelect,
  DevTraitButtons,
  FieldLabel,
  GemBustToggle,
  StarPicker,
  inputClass,
} from "./PlayerFormControls";

const blank = {
  name: "",
  starRating: 3,
  archetype: "",
  overall: "",
  nilAmount: "",
  classYear: "recruit",
  devTrait: "",
  recruitStatus: "",
};

// Inline "add to board" form. Unmounted on close, so it always opens empty.
function AddPlayerForm({ highlightAttrs = [], busy, onSubmit, onCancel }) {
  const [draft, setDraft] = useState(blank);
  const [attrs, setAttrs] = useState({});
  const set = (key) => (val) => setDraft((d) => ({ ...d, [key]: val }));

  const submit = (e) => {
    e.preventDefault();
    if (!draft.name.trim()) return;
    onSubmit(draft, attrs);
  };

  return (
    <form onSubmit={submit} className="space-y-2.5 rounded-md border border-burnt/40 bg-surface p-3 dark:bg-darksurface">
      <div className="flex items-center gap-2">
        <input
          autoFocus
          placeholder="Player name"
          value={draft.name}
          onChange={(e) => set("name")(e.target.value)}
          className={inputClass}
        />
        <StarPicker value={draft.starRating} onChange={set("starRating")} />
      </div>
      <div className="grid grid-cols-2 gap-2">
        <ArchetypeSelect value={draft.archetype} onChange={set("archetype")} />
        <ClassSelect value={draft.classYear} onChange={set("classYear")} />
        <input
          type="number"
          placeholder="Overall"
          value={draft.overall}
          onChange={(e) => set("overall")(e.target.value)}
          className={inputClass}
        />
        <input
          type="number"
          min="0"
          placeholder="NIL"
          value={draft.nilAmount}
          onChange={(e) => set("nilAmount")(e.target.value)}
          className={inputClass}
        />
      </div>
      {highlightAttrs.length > 0 && (
        <div className="grid grid-cols-3 gap-2">
          {highlightAttrs.map((attr) => (
            <label key={attr} className="space-y-0.5">
              <FieldLabel>{humanizeAttr(attr)}</FieldLabel>
              <input
                type="number"
                inputMode="numeric"
                value={attrs[attr] ?? ""}
                onChange={(e) => setAttrs((a) => ({ ...a, [attr]: e.target.value }))}
                className={inputClass}
              />
            </label>
          ))}
        </div>
      )}
      <DevTraitButtons value={draft.devTrait} onChange={set("devTrait")} />
      <div className="flex items-center justify-between gap-2">
        <GemBustToggle value={draft.recruitStatus} onChange={set("recruitStatus")} />
        <div className="flex gap-1.5">
          <button
            type="button"
            onClick={onCancel}
            className="rounded-md px-3 py-1.5 text-xs font-semibold text-textSecondary hover:bg-border/40"
          >
            Cancel
          </button>
          <button
            type="submit"
            disabled={busy || !draft.name.trim()}
            className="rounded-md bg-burnt px-3 py-1.5 text-xs font-semibold text-white transition hover:bg-burnt/85 disabled:opacity-50"
          >
            {busy ? "Adding..." : "Add to board"}
          </button>
        </div>
      </div>
    </form>
  );
}

export default AddPlayerForm;
