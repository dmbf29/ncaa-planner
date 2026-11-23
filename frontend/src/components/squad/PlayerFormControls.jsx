import { clsx } from "clsx";
import { archetypeGroups, classYears, devTraitMeta, devTraitOptions, STATUS_FLAG_OPTIONS } from "../../lib/squadPlayers";

export const inputClass =
  "w-full rounded-md border border-border bg-white px-2.5 py-1.5 text-sm focus:border-burnt focus:outline-none dark:border-darkborder dark:bg-darksurface";

export function FieldLabel({ children, className = "" }) {
  return (
    <span className={clsx("text-[10px] font-semibold uppercase tracking-[0.12em] text-textSecondary", className)}>
      {children}
    </span>
  );
}

export function StarPicker({ value, onChange }) {
  return (
    <div className="flex items-center gap-0.5">
      {[1, 2, 3, 4, 5].map((star) => (
        <button
          key={star}
          type="button"
          aria-label={`${star} star${star > 1 ? "s" : ""}`}
          onClick={() => onChange(star)}
          className={clsx("text-lg leading-none transition", (+value || 0) >= star ? "text-warning" : "text-border")}
        >
          ★
        </button>
      ))}
    </div>
  );
}

export function GemBustToggle({ value, onChange }) {
  const options = [
    { value: "gem", icon: "fa-gem", label: "Gem", on: "border-success bg-success/10 text-success" },
    { value: "bust", icon: "fa-heart-crack", label: "Bust", on: "border-danger bg-danger/10 text-danger" },
  ];
  return (
    <div className="flex gap-1">
      {options.map((opt) => {
        const selected = value === opt.value;
        return (
          <button
            key={opt.value}
            type="button"
            onClick={() => onChange(selected ? "" : opt.value)}
            aria-pressed={selected}
            className={clsx(
              "inline-flex items-center gap-1 rounded-md border px-2 py-1 text-xs font-semibold transition",
              selected ? opt.on : "border-border text-textSecondary hover:bg-border/40 dark:border-darkborder",
            )}
          >
            <i className={clsx("fa-solid", opt.icon)} aria-hidden="true" />
            {opt.label}
          </button>
        );
      })}
    </div>
  );
}

export function DevTraitButtons({ value, onChange }) {
  return (
    <div className="grid grid-cols-4 gap-1">
      {devTraitOptions.map((option) => {
        const selected = value === option.value;
        const meta = devTraitMeta[option.value];
        return (
          <button
            key={option.value}
            type="button"
            onClick={() => onChange(selected ? "" : option.value)}
            aria-pressed={selected}
            className={clsx(
              "flex items-center justify-center gap-1.5 truncate rounded-md border px-1.5 py-1.5 text-xs transition",
              selected
                ? "border-charcoal bg-charcoal text-white dark:border-white dark:bg-white dark:text-charcoal"
                : "border-border text-charcoal hover:bg-border/40 dark:border-darkborder dark:text-white dark:hover:bg-white/10",
            )}
          >
            <i className={clsx("fa-solid", meta.icon, selected ? "" : meta.color)} aria-hidden="true" />
            <span className="truncate">{option.label}</span>
          </button>
        );
      })}
    </div>
  );
}

export function ArchetypeSelect({ value, onChange, placeholder = "Archetype" }) {
  return (
    <select value={value} onChange={(e) => onChange(e.target.value)} className={inputClass}>
      <option value="">{placeholder}</option>
      {Object.entries(archetypeGroups).map(([group, items]) => (
        <optgroup key={group} label={group}>
          {Object.entries(items).map(([label, code]) => (
            <option key={label} value={label}>{`${label} - ${code}`}</option>
          ))}
        </optgroup>
      ))}
    </select>
  );
}

export function ClassSelect({ value, onChange, placeholder = "Class" }) {
  return (
    <select value={value} onChange={(e) => onChange(e.target.value)} className={inputClass}>
      <option value="">{placeholder}</option>
      {STATUS_FLAG_OPTIONS.map((o) => (
        <option key={o.name} value={o.name}>
          {o.label}
        </option>
      ))}
      {classYears.map((c) => (
        <option key={c} value={c}>
          {c}
        </option>
      ))}
    </select>
  );
}
