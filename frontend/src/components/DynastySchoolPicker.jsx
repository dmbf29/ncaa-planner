import { useEffect, useState } from "react";
import { fetchColleges } from "../lib/apiClient";

const selectClass =
  "w-full rounded-md border border-border bg-white px-3 py-2 text-sm text-textPrimary focus:border-burnt focus:outline-none dark:border-darkborder dark:bg-darksurface dark:text-white";

// Dynasty + school dropdowns for linking a planner team to a dynasty school. `dynasties` is the shape the
// teams dynasty_options endpoint returns: [{ id, name, coachedColleges: [{ id, name, coach, year }] }]. Schools
// user coaches have had in the chosen dynasty come first; every other school follows.
function DynastySchoolPicker({ dynasties, dynastyId, collegeId, onDynastyChange, onCollegeChange }) {
  const [allColleges, setAllColleges] = useState(null);

  useEffect(() => {
    fetchColleges()
      .then(setAllColleges)
      .catch(() => setAllColleges([]));
  }, []);

  const dynasty = dynasties.find((d) => String(d.id) === String(dynastyId));
  const coached = dynasty?.coachedColleges || [];
  const coachedIds = new Set(coached.map((c) => String(c.id)));
  const others = (allColleges || [])
    .filter((c) => !coachedIds.has(String(c.id)))
    .sort((a, b) => a.name.localeCompare(b.name));

  return (
    <div className="grid gap-3 sm:grid-cols-2">
      <label className="flex flex-col gap-1 text-sm">
        <span className="text-xs uppercase tracking-wide text-textSecondary">Dynasty</span>
        <select value={dynastyId} onChange={(e) => onDynastyChange(e.target.value)} className={selectClass}>
          <option value="">— choose a dynasty —</option>
          {dynasties.map((d) => (
            <option key={d.id} value={d.id}>
              {d.name}
            </option>
          ))}
        </select>
      </label>
      <label className="flex flex-col gap-1 text-sm">
        <span className="text-xs uppercase tracking-wide text-textSecondary">School</span>
        <select value={collegeId} onChange={(e) => onCollegeChange(e.target.value)} className={selectClass}>
          <option value="">— choose a school —</option>
          {coached.length > 0 && (
            <optgroup label="Coached in this dynasty">
              {coached.map((c) => (
                <option key={c.id} value={c.id}>
                  {c.name} — {c.coach} ({c.year})
                </option>
              ))}
            </optgroup>
          )}
          <optgroup label={allColleges ? "All schools" : "Loading all schools…"}>
            {others.map((c) => (
              <option key={c.id} value={c.id}>
                {c.name}
              </option>
            ))}
          </optgroup>
        </select>
      </label>
    </div>
  );
}

export default DynastySchoolPicker;
