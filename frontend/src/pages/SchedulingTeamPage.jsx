import { useCallback, useEffect, useState } from "react";
import { Link, useParams } from "react-router-dom";
import PageHeader from "../components/PageHeader";
import Card from "../components/Card";
import FileDropZone from "../components/FileDropZone";
import ScheduleGrid, { ConferenceBadge } from "../components/ScheduleGrid";
import { ColorPanel, RankBubble, Stars, TeamLogo } from "../components/schedule/TeamVisuals";
import useLatestSeason from "../lib/useLatestSeason";
import {
  fetchScheduling,
  analyzeSchedulingTeam,
  commitSchedulingTeam,
  startWeekVideo,
  fetchWeekVideoStatus,
  startWeekCapture,
  fetchWeekCaptureStatus,
  stopWeekCapture,
  commitSchedulingWeek,
  fetchWeekOptions,
  addWeekOption,
  removeWeekOption,
} from "../lib/apiClient";

const inputClass =
  "w-full rounded-md border border-border bg-white px-2 py-1.5 text-sm text-textPrimary focus:border-burnt focus:outline-none dark:border-darkborder dark:bg-darksurface dark:text-white";

const STATE_LABELS = { locked: "Locked", option: "Open (suggested)", open: "Open" };

function ReviewRow({ row, colleges, conferenceCollegeIds, onChange }) {
  const fixed = row.state === "open";
  return (
    <tr className="border-b border-border align-top dark:border-darkborder">
      <td className="p-2 text-sm font-semibold text-textPrimary dark:text-white">{row.weekNumber}</td>
      <td className="p-2">
        <select value={row.state} onChange={(e) => onChange({ ...row, state: e.target.value })} className={inputClass}>
          {Object.entries(STATE_LABELS).map(([value, label]) => (
            <option key={value} value={value}>
              {label}
            </option>
          ))}
        </select>
      </td>
      <td className="p-2">
        {fixed ? (
          <span className="text-sm text-textSecondary">&mdash;</span>
        ) : (
          <>
            <select
              value={row.opponentCollegeId ?? ""}
              onChange={(e) => onChange({ ...row, opponentCollegeId: e.target.value ? Number(e.target.value) : null })}
              className={inputClass}
            >
              <option value="">— none —</option>
              {colleges.map((college) => (
                <option key={college.id} value={college.id}>
                  {college.name}
                </option>
              ))}
            </select>
            {conferenceCollegeIds.includes(row.opponentCollegeId) && (
              <p className="mt-1 text-xs text-olive">
                <ConferenceBadge /> Conference game
              </p>
            )}
            {row.opponentRawName && !row.opponentCollegeId && <p className="mt-1 text-xs text-danger">Unmatched: &ldquo;{row.opponentRawName}&rdquo;</p>}
          </>
        )}
      </td>
      <td className="p-2">
        {!fixed && (
          <label className="flex items-center gap-1 text-xs text-textSecondary">
            <input type="checkbox" checked={Boolean(row.isAway)} onChange={(e) => onChange({ ...row, isAway: e.target.checked })} />
            Away
          </label>
        )}
      </td>
    </tr>
  );
}

function progressLabel(progress) {
  if (!progress) return "Reading cards...";
  if (progress.stage === "queued") return "Waiting for a free slot...";
  if (progress.stage === "reading") return `Reading cards ${progress.done} of ${progress.total}...`;
  return "Starting...";
}

// One team read from the opponent picker, as a logo tile like the game's grid. An unmatched card shows the name read
// and a dropdown to pick the team.
function ReviewTile({ card, college, colleges, onChange, onRemove }) {
  const [editing, setEditing] = useState(false);
  return (
    <div className="space-y-1">
      <div
        role="button"
        tabIndex={0}
        onClick={() => setEditing(!editing)}
        onKeyDown={(e) => e.key === "Enter" && setEditing(!editing)}
        title={college ? `${college.name} — click to change` : card.rawName}
        className="relative aspect-square cursor-pointer overflow-hidden rounded-lg ring-1 ring-white/10 hover:ring-white/40"
      >
        {college ? (
          <ColorPanel college={college} className="absolute inset-0">
            <div className="flex bg-[radial-gradient(circle_at_50%_42%,rgba(255,255,255,0.38),transparent_62%)] h-full w-full items-center justify-center p-[18%] pb-[26%]">
              <TeamLogo college={college} className="h-full w-full drop-shadow-[0_2px_4px_rgba(0,0,0,0.5)]" />
            </div>
          </ColorPanel>
        ) : (
          <div className="absolute inset-0 flex items-center justify-center border-2 border-dashed border-warning/70 bg-warning/10 p-2 text-center">
            <p className="text-[11px] font-semibold uppercase text-warning">{card.rawName || "Unreadable"}</p>
          </div>
        )}
        <RankBubble option={{ ranked: card.rank != null || card.rankUnread, rank: card.rank }} className="absolute left-1.5 top-1.5" />
        <button
          type="button"
          onClick={(e) => {
            e.stopPropagation();
            onRemove();
          }}
          title="Remove"
          className="absolute right-1 top-1 flex h-6 w-6 items-center justify-center rounded-full bg-black/55 text-sm text-white/85 hover:bg-danger hover:text-white"
        >
          ×
        </button>
        <div className="absolute inset-x-0 bottom-0 bg-gradient-to-t from-black/75 to-transparent px-1.5 pb-1 pt-3">
          <div className="flex items-end justify-between gap-1">
            <span className="truncate text-[10px] font-semibold uppercase tracking-wide text-white/85">{college ? college.abbrev || college.name : "No match"}</span>
            <span className="font-varsity text-sm leading-none text-white">{card.overall ?? "–"}</span>
          </div>
          <div className="text-amber-300">
            <Stars value={card.prestige} className="h-2.5 w-2.5" />
          </div>
        </div>
      </div>
      {(!college || editing) && (
        <select
          value={college?.id ?? ""}
          onChange={(e) => {
            onChange({ collegeId: e.target.value ? Number(e.target.value) : null });
            setEditing(false);
          }}
          className="w-full rounded-md border border-warning/60 bg-white px-1 py-1 text-xs text-textPrimary dark:bg-darksurface dark:text-white"
        >
          <option value="">Pick team…</option>
          {colleges.map((option) => (
            <option key={option.id} value={option.id}>
              {option.name}
            </option>
          ))}
        </select>
      )}
    </div>
  );
}

// Records one open week's possible opponents from the in-game opponent picker, either captured live from Remote Play
// (like the Top 25) or from an uploaded screen recording; then review the teams read (ranks and ratings come along) and save.
// Adding a few possible opponents by hand: the week's current ones (× to remove) and a search to add any other team.
// Each change saves straight away.
function ManualOptions({ dynastyId, seasonId, team, slot, onChanged }) {
  const [data, setData] = useState(null);
  const [query, setQuery] = useState("");
  const [busyId, setBusyId] = useState(null);
  const [error, setError] = useState(null);

  useEffect(() => {
    fetchWeekOptions(dynastyId, seasonId, team.id, slot.weekId)
      .then(setData)
      .catch((err) => setError(err.message));
  }, [dynastyId, seasonId, team.id, slot.weekId]);

  const change = async (collegeId, action) => {
    setBusyId(collegeId);
    setError(null);
    try {
      setData(await action(dynastyId, seasonId, team.id, slot.weekId, collegeId));
      setQuery("");
      onChanged();
    } catch (err) {
      setError(err.message);
    } finally {
      setBusyId(null);
    }
  };

  if (!data) return <p className="mt-2 text-sm text-textSecondary">{error || "Loading..."}</p>;

  const chosen = new Set(data.options.map((option) => option.id));
  const text = query.trim().toLowerCase();
  const matches = text
    ? data.colleges.filter((college) => !chosen.has(college.id) && (college.name.toLowerCase().includes(text) || (college.abbrev || "").toLowerCase() === text)).slice(0, 12)
    : [];

  return (
    <div className="mt-3 space-y-3">
      <div className="flex flex-wrap gap-2">
        {data.options.length === 0 && <p className="text-sm">No possible opponents for this week yet.</p>}
        {data.options.map((option) => (
          <span
            key={option.id}
            className="flex items-center gap-1.5 rounded-full border border-border bg-surface py-1 pl-1.5 pr-1 text-sm text-textPrimary dark:border-darkborder dark:bg-darksurface dark:text-white"
          >
            <TeamLogo college={option} className="h-6 w-6" />
            {option.name}
            <button
              type="button"
              disabled={busyId === option.id}
              onClick={() => change(option.id, removeWeekOption)}
              className="flex h-5 w-5 items-center justify-center rounded-full text-textSecondary hover:bg-danger/15 hover:text-danger disabled:opacity-40"
              aria-label={`Remove ${option.name}`}
            >
              ×
            </button>
          </span>
        ))}
      </div>
      <input
        type="search"
        value={query}
        onChange={(event) => setQuery(event.target.value)}
        placeholder="Search a team to add"
        className="w-full max-w-sm rounded-md border border-border bg-white px-3 py-2 text-sm text-textPrimary focus:border-burnt focus:outline-none dark:border-darkborder dark:bg-darksurface dark:text-white"
      />
      {matches.length > 0 && (
        <div className="grid grid-cols-2 gap-2 sm:grid-cols-3 lg:grid-cols-4">
          {matches.map((college) => (
            <button
              key={college.id}
              type="button"
              disabled={busyId != null}
              onClick={() => change(college.id, addWeekOption)}
              className="flex items-center gap-2 rounded-md border border-border px-2 py-1.5 text-left text-sm text-textPrimary transition hover:border-burnt hover:bg-burnt/5 disabled:opacity-50 dark:border-darkborder dark:text-white"
            >
              <TeamLogo college={college} className="h-7 w-7 shrink-0" />
              <span className="min-w-0 flex-1 truncate">{college.name}</span>
              <span className="font-bold text-burnt">{busyId === college.id ? "…" : "+"}</span>
            </button>
          ))}
        </div>
      )}
      {text && matches.length === 0 && <p className="text-sm">No other team matches &ldquo;{query}&rdquo;.</p>}
      {error && <p className="text-sm text-danger">{error}</p>}
    </div>
  );
}

function WeekRecorder({ dynastyId, seasonId, team, slot, onSaved, onChanged, onClose }) {
  const [video, setVideo] = useState(null);
  const [progress, setProgress] = useState(null);
  const [reading, setReading] = useState(false);
  const [analysis, setAnalysis] = useState(null);
  const [cards, setCards] = useState(null);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState(null);

  const [capture, setCapture] = useState(null); // watcher status while a live capture runs: { running, screens }

  // A capture left running (page reload, another week's panel) is picked back up.
  useEffect(() => {
    fetchWeekCaptureStatus(dynastyId, seasonId)
      .then((status) => status.running && setCapture(status))
      .catch(() => {});
  }, [dynastyId, seasonId]);

  useEffect(() => {
    if (!capture?.running) return undefined;
    const timer = setInterval(() => {
      fetchWeekCaptureStatus(dynastyId, seasonId)
        .then(setCapture)
        .catch(() => {});
    }, 2000);
    return () => clearInterval(timer);
  }, [capture?.running, dynastyId, seasonId]);

  const startCapture = async () => {
    setError(null);
    try {
      setCapture(await startWeekCapture(dynastyId, seasonId));
    } catch (err) {
      setError(err.message);
    }
  };

  const stopCapture = async () => {
    setReading(true);
    setError(null);
    setProgress(null);
    try {
      const { token } = await stopWeekCapture(dynastyId, seasonId);
      setCapture(null);
      await waitForCards(token);
    } catch (err) {
      setCapture(null);
      setError(err.message);
    } finally {
      setReading(false);
    }
  };

  const waitForCards = async (token) => {
    for (;;) {
      await new Promise((resolve) => setTimeout(resolve, 1500));
      const status = await fetchWeekVideoStatus(dynastyId, seasonId, token);
      if (status.status === "completed") {
        setAnalysis(status.analysis);
        setCards(status.analysis.cards);
        return;
      }
      setProgress(status.progress);
    }
  };

  const read = async () => {
    setReading(true);
    setError(null);
    setProgress(null);
    try {
      const { token } = await startWeekVideo(dynastyId, seasonId, video);
      await waitForCards(token);
    } catch (err) {
      setError(err.message);
    } finally {
      setReading(false);
    }
  };

  const save = async () => {
    setSaving(true);
    setError(null);
    try {
      await commitSchedulingWeek(dynastyId, seasonId, team.id, slot.weekId, cards);
      await onSaved();
    } catch (err) {
      setError(err.message);
      setSaving(false);
    }
  };

  const updateCard = (index, patch) => setCards(cards.map((card, i) => (i === index ? { ...card, ...patch } : card)));
  const collegesById = Object.fromEntries((analysis?.colleges || []).map((college) => [college.id, college]));

  return (
    <Card>
      <div className="space-y-4 p-5">
        <div className="flex items-center justify-between">
          <h3 className="font-varsity text-lg uppercase tracking-[0.06em] text-charcoal dark:text-white">Week {slot.weekNumber} Possible Opponents</h3>
          <button type="button" onClick={onClose} className="text-sm text-textSecondary hover:underline">
            Close
          </button>
        </div>
        {!cards ? (
          <>
            <p className="text-sm text-textSecondary">
              Open the opponent picker for week {slot.weekNumber} in Remote Play, start the capture, then move through every team, pausing about
              a second on each card (the counter goes up when it&rsquo;s saved). Stop when you&rsquo;ve seen them all. Teams with no imported ratings (like FCS teams) get them from their cards.
            </p>
            {capture?.running ? (
              <div className="flex flex-wrap items-center gap-3">
                <span className="flex items-center gap-2 text-sm text-textPrimary dark:text-white">
                  <span className="inline-block h-2 w-2 animate-pulse rounded-full bg-danger" />
                  Capturing &middot; {capture.screens.length} card{capture.screens.length === 1 ? "" : "s"} saved
                </span>
                <button type="button" onClick={stopCapture} className="rounded-md bg-burnt px-4 py-2 text-sm font-semibold text-white shadow-card">
                  Stop &amp; Read
                </button>
              </div>
            ) : (
              <button
                type="button"
                onClick={startCapture}
                disabled={reading}
                className="rounded-md bg-burnt px-4 py-2 text-sm font-semibold text-white shadow-card disabled:opacity-60"
              >
                {reading ? progressLabel(progress) : "Start Capture"}
              </button>
            )}
            {error && <p className="text-sm text-danger">{error}</p>}
            <details className="text-sm text-textSecondary">
              <summary className="cursor-pointer">Or upload a screen recording</summary>
              <div className="mt-2 flex flex-wrap items-center gap-3">
                <input type="file" accept="video/*" onChange={(e) => setVideo(e.target.files?.[0] || null)} className="text-sm" />
                <button
                  type="button"
                  onClick={read}
                  disabled={!video || reading || capture?.running}
                  className="rounded-md border border-border px-4 py-2 text-sm font-semibold text-textPrimary disabled:opacity-60 dark:border-darkborder dark:text-white"
                >
                  Read Recording
                </button>
              </div>
            </details>
            <details className="text-sm text-textSecondary">
              <summary className="cursor-pointer">Or add teams by hand</summary>
              <ManualOptions dynastyId={dynastyId} seasonId={seasonId} team={team} slot={slot} onChanged={onChanged} />
            </details>
          </>
        ) : (
          <>
            <p className="text-sm text-textSecondary">
              {cards.length} teams read{analysis.unmatched > 0 && `, ${analysis.unmatched} need a match`}. Remove any that aren&rsquo;t options for this week.
            </p>
            <div className="max-h-[32rem] overflow-y-auto rounded-xl bg-[#141414] p-3">
              <div className="grid grid-cols-3 gap-2 sm:grid-cols-5 lg:grid-cols-6">
                {cards.map((card, index) => (
                  <ReviewTile
                    key={`${card.rawName}-${index}`}
                    card={card}
                    college={collegesById[card.collegeId]}
                    colleges={analysis.colleges}
                    onChange={(patch) => updateCard(index, patch)}
                    onRemove={() => setCards(cards.filter((_, i) => i !== index))}
                  />
                ))}
              </div>
            </div>
            {error && <p className="text-sm text-danger">{error}</p>}
            <button
              type="button"
              onClick={save}
              disabled={saving}
              className="rounded-md bg-burnt px-4 py-2 text-sm font-semibold text-white shadow-card disabled:opacity-60"
            >
              {saving ? "Saving..." : `Save ${cards.filter((c) => c.collegeId).length} Opponents`}
            </button>
          </>
        )}
      </div>
    </Card>
  );
}

function SlotGrid({ team, onRecord, selectedWeekId }) {
  return (
    <Card>
      <div className="space-y-3 p-5">
        <div className="flex flex-wrap items-end justify-between gap-2">
          <h3 className="font-varsity text-lg uppercase tracking-[0.06em] text-charcoal dark:text-white">Schedule</h3>
          <p className="text-xs text-textSecondary">Click an open week to record its possible opponents.</p>
        </div>
        <ScheduleGrid slots={team.slots} onSelect={onRecord} selectedWeekId={selectedWeekId} showOptionCounts />
      </div>
    </Card>
  );
}

function SchedulingTeamPage() {
  const { collegeSeasonId } = useParams();
  const { dynastyId, seasonId, error: seasonError } = useLatestSeason();
  const [team, setTeam] = useState(null);
  const [files, setFiles] = useState([]);
  const [analyzing, setAnalyzing] = useState(false);
  const [analysis, setAnalysis] = useState(null);
  const [rows, setRows] = useState(null);
  const [saving, setSaving] = useState(false);
  const [warnings, setWarnings] = useState([]);
  const [recordingSlot, setRecordingSlot] = useState(null);
  const [error, setError] = useState(null);

  const load = useCallback(async () => {
    try {
      const overview = await fetchScheduling(dynastyId, seasonId);
      setTeam(overview.teams.find((t) => String(t.id) === collegeSeasonId) || null);
    } catch (err) {
      setError(err.message);
    }
  }, [dynastyId, seasonId, collegeSeasonId]);

  useEffect(() => {
    if (dynastyId) load();
  }, [dynastyId, load]);

  const analyze = async () => {
    setAnalyzing(true);
    setError(null);
    try {
      const result = await analyzeSchedulingTeam(dynastyId, seasonId, files);
      setAnalysis(result);
      setRows(result.rows);
    } catch (err) {
      setError(err.message);
    } finally {
      setAnalyzing(false);
    }
  };

  const save = async () => {
    setSaving(true);
    setError(null);
    try {
      const result = await commitSchedulingTeam(dynastyId, seasonId, team.college.id, rows);
      setWarnings(result.warnings || []);
      setAnalysis(null);
      setRows(null);
      setFiles([]);
      await load();
    } catch (err) {
      setError(err.message);
    } finally {
      setSaving(false);
    }
  };

  if (seasonError) return <p className="mx-auto max-w-4xl px-4 text-sm text-danger">{seasonError}</p>;
  if (!team) return <p className="mx-auto max-w-4xl px-4 text-sm text-textSecondary">{error || "Loading..."}</p>;

  const teamMismatch = analysis && analysis.collegeId !== team.college.id;

  return (
    <div className="mx-auto max-w-4xl space-y-6 px-4">
      <PageHeader
        title={team.college.name}
        eyebrow="Schedule Setup"
        actions={
          <Link
            to="/dynasty/updates/scheduling"
            className="rounded-md border border-border px-3 py-2 text-sm text-charcoal transition hover:bg-border/30 dark:border-darkborder dark:text-white dark:hover:bg-white/10"
          >
            All teams
          </Link>
        }
      />

      {team.uploaded && !rows && <SlotGrid team={team} onRecord={setRecordingSlot} selectedWeekId={recordingSlot?.weekId} />}

      {recordingSlot && !rows && (
        <WeekRecorder
          key={recordingSlot.weekId}
          dynastyId={dynastyId}
          seasonId={seasonId}
          team={team}
          slot={recordingSlot}
          onSaved={async () => {
            await load();
            setRecordingSlot(null);
          }}
          onChanged={load}
          onClose={() => setRecordingSlot(null)}
        />
      )}

      {warnings.length > 0 && (
        <div className="rounded-md border border-warning/40 bg-warning/10 p-3 text-sm text-textPrimary dark:text-white">
          <p className="font-semibold">Some weeks couldn&rsquo;t be saved:</p>
          <ul className="mt-1 list-disc pl-5">
            {warnings.map((w, i) => (
              <li key={i}>
                Week {w.weekLabel}: {w.error}
              </li>
            ))}
          </ul>
        </div>
      )}

      {!rows ? (
        <Card>
          <div className="space-y-4 p-5">
            <h3 className="font-varsity text-lg uppercase tracking-[0.06em] text-charcoal dark:text-white">
              {team.uploaded ? "Re-upload Schedule" : "Upload Schedule Screenshots"}
            </h3>
            <p className="text-sm text-textSecondary">
              Upload both screenshots of {team.college.name}&rsquo;s schedule (weeks 0&ndash;13). They&rsquo;re read on this Mac &mdash; no AI calls.
            </p>
            <FileDropZone title="Schedule Screenshots" hint="Two screenshots cover every week." files={files} onFilesChange={setFiles} />
            {error && <p className="text-sm text-danger">{error}</p>}
            <button
              type="button"
              onClick={analyze}
              disabled={analyzing || files.length === 0}
              className="rounded-md bg-burnt px-4 py-2 text-sm font-semibold text-white shadow-card transition hover:-translate-y-0.5 disabled:cursor-not-allowed disabled:opacity-60"
            >
              {analyzing ? "Reading..." : "Read Schedule"}
            </button>
          </div>
        </Card>
      ) : (
        <Card>
          <div className="space-y-4 p-5">
            <h3 className="font-varsity text-lg uppercase tracking-[0.06em] text-charcoal dark:text-white">Review</h3>
            {teamMismatch && (
              <p className="rounded-md border border-danger/40 bg-danger/10 p-3 text-sm text-danger">
                These screenshots look like {analysis.collegeRawName}, not {team.college.name}. Check before saving.
              </p>
            )}
            {analysis.warnings.length > 0 && (
              <ul className="list-disc rounded-md border border-warning/40 bg-warning/10 p-3 pl-8 text-sm text-textPrimary dark:text-white">
                {analysis.warnings.map((w, i) => (
                  <li key={i}>{w}</li>
                ))}
              </ul>
            )}
            <div className="overflow-x-auto">
              <table className="w-full min-w-[560px] border-collapse text-left">
                <thead>
                  <tr className="border-b border-border text-xs uppercase tracking-wide text-textSecondary dark:border-darkborder">
                    <th className="p-2">Week</th>
                    <th className="p-2">Type</th>
                    <th className="p-2">Opponent</th>
                    <th className="p-2">Away?</th>
                  </tr>
                </thead>
                <tbody>
                  {rows.map((row, index) => (
                    <ReviewRow key={row.weekNumber} row={row} colleges={analysis.colleges} conferenceCollegeIds={analysis.conferenceCollegeIds || []} onChange={(next) => setRows(rows.map((r, i) => (i === index ? next : r)))} />
                  ))}
                </tbody>
              </table>
            </div>
            {error && <p className="text-sm text-danger">{error}</p>}
            <div className="flex gap-3">
              <button
                type="button"
                onClick={save}
                disabled={saving}
                className="rounded-md bg-burnt px-4 py-2 text-sm font-semibold text-white shadow-card transition hover:-translate-y-0.5 disabled:opacity-60"
              >
                {saving ? "Saving..." : "Save Schedule"}
              </button>
              <button type="button" onClick={() => { setRows(null); setAnalysis(null); }} className="rounded-md border border-border px-4 py-2 text-sm dark:border-darkborder dark:text-white">
                Cancel
              </button>
            </div>
          </div>
        </Card>
      )}
    </div>
  );
}

export default SchedulingTeamPage;
