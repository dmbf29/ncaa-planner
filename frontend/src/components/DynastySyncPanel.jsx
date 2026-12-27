import { useEffect, useMemo, useState } from "react";
import Card from "./Card";
import DynastySchoolPicker from "./DynastySchoolPicker";
import { formatHeight } from "../lib/height";
import { fetchDynastySync, applyDynastySync, updateTeam } from "../lib/apiClient";

const primaryButton =
  "rounded-md bg-burnt px-4 py-2 text-sm font-semibold text-white shadow-card transition hover:-translate-y-0.5 disabled:cursor-not-allowed disabled:opacity-60";

const secondaryButton =
  "rounded-md border border-border px-3 py-2 text-sm font-semibold text-charcoal transition hover:bg-border/30 disabled:cursor-not-allowed disabled:opacity-50 dark:border-darkborder dark:text-white dark:hover:bg-white/10";

const FIELD_LABELS = {
  class_year: "Year",
  overall: "OVR",
  dev_trait: "Dev",
  archetype: "Archetype",
  nil_amount: "NIL",
  height_inches: "HT",
  weight_lbs: "WT",
  speed: "SPD",
  acceleration: "ACC",
  agility: "AGI",
  change_of_direction: "COD",
  strength: "STR",
  awareness: "AWR",
  injury: "INJ",
  stamina: "STA",
  catching: "CTH",
  release: "RLS",
  throw_power: "THP",
  carrying: "CAR",
  pass_block: "PBK",
  run_block: "RBK",
  tackle: "TAK",
  pursuit: "PUR",
  play_recognition: "PRC",
  man_coverage: "MCV",
  zone_coverage: "ZCV",
  press: "PRS",
  kick_power: "KPW",
  kick_accuracy: "KAC",
  status: "Status",
};

// Changes that aren't ratings.
const PLAYER_FIELDS = new Set(["class_year", "overall", "dev_trait", "archetype", "nil_amount", "height_inches", "weight_lbs", "status"]);

// Each sync action: the preview list it reads, its button text, and how a row is described.
const ACTIONS = [
  {
    kind: "updates",
    needsDynasty: true,
    label: "Update existing players",
    help: "Ratings, class year, dev trait, NIL, height and weight from the dynasty roster. Recruits who now appear on it become rostered.",
    applyLabel: "Update",
    describe: (row) => {
      const show = (c, v) => (c.field === "height_inches" && v != null ? formatHeight(v) : v ?? "—");
      // Ratings the player never had are only counted, so they don't bury what actually changed.
      const isNewRating = (c) => c.from == null && !PLAYER_FIELDS.has(c.field);
      const added = row.changes.filter(isNewRating).length;
      return [
        ...row.changes
          .filter((c) => !isNewRating(c))
          .map((c) => `${FIELD_LABELS[c.field] || c.field} ${show(c, c.from)} → ${show(c, c.to)}`),
        added > 0 && `${added} new rating${added === 1 ? "" : "s"}`,
      ]
        .filter(Boolean)
        .join(" · ");
    },
  },
  {
    kind: "missing",
    needsDynasty: true,
    label: "Import missing players",
    help: "Players on the dynasty roster who aren't on this team yet, added as rostered.",
    applyLabel: "Import",
    describe: (row) => [row.position, row.classYear, row.overall != null && `${row.overall} OVR`, row.board && `→ ${row.board} board`].filter(Boolean).join(" · "),
  },
  {
    kind: "recruits",
    needsDynasty: true,
    label: "Import signed recruits",
    help: "This season's signing class, added as commits. Targets already on a board who signed with you become commits.",
    applyLabel: "Import",
    describe: (row) =>
      [row.starRating && `${row.starRating}★`, row.position, row.classYear, row.transfer && "transfer", row.onBoard ? `already on ${row.board ? `the ${row.board}` : "your"} board → commit` : row.board && `→ ${row.board} board`]
        .filter(Boolean)
        .join(" · "),
  },
  {
    kind: "seniors",
    needsDynasty: false,
    label: "Graduate seniors",
    help: "Marks every rostered SR / SR(RS) as graduated and frees their depth-chart spots.",
    applyLabel: "Graduate",
    describe: (row) => [row.classYear, row.overall != null && `${row.overall} OVR`, row.board].filter(Boolean).join(" · "),
  },
  {
    kind: "extras",
    needsDynasty: true,
    label: "Remove players not on the dynasty roster",
    help: "Rostered players and recruits who aren't on the dynasty roster or in this season's signing class — like portal targets who signed elsewhere.",
    applyLabel: "Delete",
    // Deleting can't be undone, unlike every other action here.
    confirm: (count) => `Delete ${count} player${count === 1 ? "" : "s"} from this team? This can't be undone.`,
    describe: (row) =>
      [
        row.status === "recruit" ? (row.signed ? "signed recruit" : "recruit") : "rostered",
        row.classYear,
        row.overall != null && `${row.overall} OVR`,
        row.board,
        row.nowAt ? `now at ${row.nowAt}` : "not on any dynasty roster",
      ]
        .filter(Boolean)
        .join(" · "),
  },
];

function formatDate(value) {
  if (!value) return null;
  return new Date(value).toLocaleDateString(undefined, { month: "short", day: "numeric" });
}

function ConnectForm({ sync, onSaved, onCancel }) {
  const [dynastyId, setDynastyId] = useState(String(sync.dynastyId || sync.dynasties[0]?.id || ""));
  const [collegeId, setCollegeId] = useState(String(sync.collegeId || ""));
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState(null);

  const handleSave = async () => {
    setSaving(true);
    setError(null);
    try {
      await updateTeam(sync.teamId, { dynastyId: Number(dynastyId), collegeId: Number(collegeId) });
      onSaved();
    } catch (err) {
      setError(err.message);
      setSaving(false);
    }
  };

  if (sync.dynasties.length === 0) {
    return <p className="text-sm text-textSecondary">You don&rsquo;t have a dynasty yet — create one to connect this team.</p>;
  }

  return (
    <div className="space-y-3">
      <DynastySchoolPicker
        dynasties={sync.dynasties}
        dynastyId={dynastyId}
        collegeId={collegeId}
        onDynastyChange={setDynastyId}
        onCollegeChange={setCollegeId}
      />
      {error && <p className="text-sm text-danger">{error}</p>}
      <div className="flex gap-2">
        <button type="button" onClick={handleSave} disabled={!dynastyId || !collegeId || saving} className={primaryButton}>
          {saving ? "Connecting…" : "Connect"}
        </button>
        {onCancel && (
          <button type="button" onClick={onCancel} className={secondaryButton}>
            Cancel
          </button>
        )}
      </div>
    </div>
  );
}

function ActionPreview({ action, rows, onApply, onCancel, applying }) {
  const [kept, setKept] = useState(() => new Set(rows.map((r) => String(r.key))));
  const toggle = (key) =>
    setKept((prev) => {
      const next = new Set(prev);
      if (next.has(key)) next.delete(key);
      else next.add(key);
      return next;
    });
  const allKept = kept.size === rows.length;

  return (
    <div className="mt-3 space-y-3 rounded-lg border border-border bg-surface/60 p-3 dark:border-darkborder dark:bg-darksurface/60">
      <div className="flex items-center justify-between text-xs text-textSecondary">
        <span>
          {kept.size} of {rows.length} selected
        </span>
        <button
          type="button"
          className="font-semibold text-burnt hover:underline"
          onClick={() => setKept(allKept ? new Set() : new Set(rows.map((r) => String(r.key))))}
        >
          {allKept ? "Select none" : "Select all"}
        </button>
      </div>
      <ul className="max-h-80 space-y-1 overflow-y-auto pr-1">
        {rows.map((row) => {
          const key = String(row.key);
          return (
            <li key={key}>
              <label className="flex cursor-pointer items-start gap-2 rounded px-1 py-1 text-sm hover:bg-border/30 dark:hover:bg-white/5">
                <input type="checkbox" className="mt-1" checked={kept.has(key)} onChange={() => toggle(key)} />
                <span>
                  <span className="font-semibold text-textPrimary dark:text-white">{row.name}</span>
                  <span className="block text-xs text-textSecondary">{action.describe(row)}</span>
                </span>
              </label>
            </li>
          );
        })}
      </ul>
      <div className="flex gap-2">
        <button type="button" onClick={() => onApply([...kept])} disabled={kept.size === 0 || applying} className={primaryButton}>
          {applying ? "Saving…" : `${action.applyLabel} ${kept.size}`}
        </button>
        <button type="button" onClick={onCancel} disabled={applying} className={secondaryButton}>
          Cancel
        </button>
      </div>
    </div>
  );
}

// Batch-update panel that ties this planner team to a school in one of the user's dynasties: connect, keep the
// signing class flowing in automatically, and pull roster changes across on demand. Every action previews first.
function DynastySyncPanel({ teamId, onChanged }) {
  const [sync, setSync] = useState(null);
  const [error, setError] = useState(null);
  const [editing, setEditing] = useState(false);
  const [openKind, setOpenKind] = useState(null);
  const [applying, setApplying] = useState(false);
  const [message, setMessage] = useState(null);

  const load = () =>
    fetchDynastySync(teamId)
      .then((data) => setSync({ ...data, teamId }))
      .catch((err) => setError(err.message));

  useEffect(() => {
    load();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [teamId]);

  const connected = Boolean(sync?.dynastyId && sync?.collegeId);
  const openAction = useMemo(() => ACTIONS.find((a) => a.kind === openKind), [openKind]);

  const handleApply = async (keys) => {
    if (openAction?.confirm && !window.confirm(openAction.confirm(keys.length))) return;
    setApplying(true);
    setError(null);
    try {
      const result = await applyDynastySync(teamId, openKind, keys);
      setSync({ ...result, teamId });
      const verb = { updates: "Updated", missing: "Imported", recruits: "Imported", seniors: "Graduated", extras: "Deleted" }[openKind];
      setMessage(`${verb} ${result.applied} player${result.applied === 1 ? "" : "s"}.`);
      setOpenKind(null);
      onChanged?.();
    } catch (err) {
      setError(err.message);
    } finally {
      setApplying(false);
    }
  };

  const toggleAutoImport = async (checked) => {
    setError(null);
    try {
      await updateTeam(teamId, { autoImportSignedRecruits: checked });
      await load();
      if (checked) onChanged?.();
    } catch (err) {
      setError(err.message);
    }
  };

  const disconnect = async () => {
    if (!window.confirm("Disconnect this team from the dynasty? Players already imported stay on the team.")) return;
    try {
      await updateTeam(teamId, { dynastyId: null, autoImportSignedRecruits: false });
      setOpenKind(null);
      await load();
    } catch (err) {
      setError(err.message);
    }
  };

  return (
    <Card>
      <div className="space-y-4 p-5">
        <div className="flex flex-wrap items-start justify-between gap-3">
          <div>
            <h3 className="font-varsity text-lg uppercase tracking-[0.06em] text-charcoal dark:text-white">Dynasty Link</h3>
            {!sync ? (
              <p className="text-sm text-textSecondary">{error || "Loading…"}</p>
            ) : connected && !editing ? (
              <p className="text-sm text-textSecondary">
                Following <span className="font-semibold text-textPrimary dark:text-white">{sync.collegeName}</span> in{" "}
                <span className="font-semibold text-textPrimary dark:text-white">{sync.dynastyName}</span>
                {sync.rosterSeasonYear
                  ? ` · ${sync.rosterSeasonYear} roster${sync.rosterUpdatedAt ? `, refreshed ${formatDate(sync.rosterUpdatedAt)}` : ""}`
                  : " · no roster recorded yet"}
              </p>
            ) : (
              <p className="text-sm text-textSecondary">
                Connect this team to a school in a dynasty to pull its roster and signed recruits in.
              </p>
            )}
          </div>
          {connected && !editing && (
            <div className="flex gap-2 text-sm">
              <button type="button" onClick={() => setEditing(true)} className="font-semibold text-burnt hover:underline">
                Change
              </button>
              <button type="button" onClick={disconnect} className="font-semibold text-textSecondary hover:underline">
                Disconnect
              </button>
            </div>
          )}
        </div>

        {sync && (!connected || editing) && (
          <ConnectForm
            sync={sync}
            onSaved={() => {
              setEditing(false);
              setMessage(null);
              load();
            }}
            onCancel={editing ? () => setEditing(false) : null}
          />
        )}

        {sync && connected && !editing && (
          <label className="flex cursor-pointer items-start gap-3 rounded-md border border-border p-3 text-sm dark:border-darkborder">
            <input
              type="checkbox"
              className="mt-0.5"
              checked={Boolean(sync.autoImportSignedRecruits)}
              onChange={(e) => toggleAutoImport(e.target.checked)}
            />
            <span>
              <span className="font-semibold text-textPrimary dark:text-white">Automatically import signed recruits</span>
              <span className="block text-xs text-textSecondary">
                Whenever a {sync.collegeName} signing is recorded in the dynasty, it&rsquo;s added here as a signed recruit
                (skipped if already on the team).
              </span>
            </span>
          </label>
        )}

        {sync && (
          <div className="divide-y divide-border dark:divide-darkborder">
            {ACTIONS.filter((action) => connected || !action.needsDynasty).map((action) => {
              const rows = sync[action.kind] || [];
              const isOpen = openKind === action.kind;
              return (
                <div key={action.kind} className="py-3 first:pt-0 last:pb-0">
                  <div className="flex flex-wrap items-center justify-between gap-3">
                    <div className="min-w-0 flex-1">
                      <p className="text-sm font-semibold text-textPrimary dark:text-white">{action.label}</p>
                      <p className="text-xs text-textSecondary">{action.help}</p>
                    </div>
                    <button
                      type="button"
                      onClick={() => {
                        setMessage(null);
                        setOpenKind(isOpen ? null : action.kind);
                      }}
                      disabled={rows.length === 0 && !isOpen}
                      className={secondaryButton}
                    >
                      {rows.length === 0 ? "Nothing to do" : isOpen ? "Hide" : `Review ${rows.length}`}
                    </button>
                  </div>
                  {isOpen && rows.length > 0 && (
                    <ActionPreview
                      action={openAction}
                      rows={rows}
                      applying={applying}
                      onApply={handleApply}
                      onCancel={() => setOpenKind(null)}
                    />
                  )}
                </div>
              );
            })}
          </div>
        )}

        {sync && connected && !editing && sync.alumniOnDynastyRoster?.length > 0 && (
          <p className="text-xs text-textSecondary">
            {sync.alumniOnDynastyRoster.length} player{sync.alumniOnDynastyRoster.length === 1 ? "" : "s"} you&rsquo;ve
            marked graduated or departed {sync.alumniOnDynastyRoster.length === 1 ? "is" : "are"} still on the{" "}
            {sync.rosterSeasonYear} dynasty roster — left as they are.
          </p>
        )}

        {message && <p className="text-sm font-semibold text-success">{message}</p>}
        {sync && error && <p className="text-sm text-danger">{error}</p>}
      </div>
    </Card>
  );
}

export default DynastySyncPanel;
