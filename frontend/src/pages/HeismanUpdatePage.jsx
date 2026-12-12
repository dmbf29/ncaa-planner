import { useEffect, useMemo, useState } from "react";
import { Link, useNavigate } from "react-router-dom";
import PageHeader from "../components/PageHeader";
import Card from "../components/Card";
import FileDropZone from "../components/FileDropZone";
import HeismanWatch from "../components/HeismanWatch";
import { fetchDynasties, fetchSeason, fetchSeasonStudentSeasons, analyzeHeismanCandidates, commitHeismanCandidates } from "../lib/apiClient";

// The week after the most recent one with candidates entered — that's the
// watch list you'd logically be uploading next. Falls back to the first
// week if nothing's been entered yet, or the last week if fully caught up.
function nextWeekId(weeks, lastEnteredWeekNumber) {
  if (weeks.length === 0) return "";
  if (lastEnteredWeekNumber == null) return weeks[0].id;
  const next = weeks.find((week) => week.number === lastEnteredWeekNumber + 1);
  return (next || weeks[weeks.length - 1]).id;
}

const blankRow = () => ({ firstName: "", lastName: "", position: "", collegeId: null, classYear: "" });

// Manual entry starts from the most recent saved watch list (it rarely
// changes much week to week). Candidate ids are student season ids, the
// same ids the season's player pool uses.
function manualPicks(heismanWatch, playersById) {
  const latest = heismanWatch?.weeks?.[0]?.candidates || [];
  return latest.map((candidate) => playersById.get(candidate.id)).filter(Boolean);
}

const normalize = (text) => (text || "").toLowerCase().normalize("NFD").replace(/[\u0300-\u036f]/g, "");

// Search the season's whole player pool by name, team or position
// ("smith georgia", "qb byu"); best players first, since a Heisman
// candidate is almost always near the top of their roster.
function searchPlayers(players, query, excludedIds) {
  const terms = normalize(query).split(/\s+/).filter(Boolean);
  if (terms.length === 0) return [];
  return players
    .filter((player) => !excludedIds.has(player.id) && terms.every((term) => player.searchText.includes(term)))
    .sort((a, b) => (b.overall || 0) - (a.overall || 0))
    .slice(0, 12);
}

function PlayerPicker({ players, excludedIds, onPick }) {
  const [query, setQuery] = useState("");
  const [highlight, setHighlight] = useState(0);
  const results = useMemo(() => searchPlayers(players, query, excludedIds), [players, query, excludedIds]);

  const pick = (player) => {
    onPick(player);
    setQuery("");
    setHighlight(0);
  };

  const onKeyDown = (e) => {
    if (e.key === "ArrowDown") {
      e.preventDefault();
      setHighlight((h) => Math.min(h + 1, results.length - 1));
    } else if (e.key === "ArrowUp") {
      e.preventDefault();
      setHighlight((h) => Math.max(h - 1, 0));
    } else if (e.key === "Enter" && results[highlight]) {
      e.preventDefault();
      pick(results[highlight]);
    } else if (e.key === "Escape") {
      setQuery("");
    }
  };

  return (
    <div className="relative max-w-md">
      <input
        type="text"
        value={query}
        onChange={(e) => {
          setQuery(e.target.value);
          setHighlight(0);
        }}
        onKeyDown={onKeyDown}
        placeholder="Search players: name, school or position"
        className={inputClass}
      />
      {query.trim() && (
        <ul className="absolute z-10 mt-1 max-h-80 w-full overflow-y-auto rounded-md border border-border bg-white shadow-card dark:border-darkborder dark:bg-darksurface">
          {results.length === 0 ? (
            <li className="px-3 py-2 text-sm text-textSecondary">No players match.</li>
          ) : (
            results.map((player, index) => (
              <li key={player.id}>
                <button
                  type="button"
                  onMouseDown={(e) => e.preventDefault()}
                  onClick={() => pick(player)}
                  onMouseEnter={() => setHighlight(index)}
                  className={`flex w-full items-center justify-between gap-3 px-3 py-2 text-left text-sm ${
                    index === highlight ? "bg-burnt/10" : ""
                  }`}
                >
                  <span className="text-textPrimary dark:text-white">
                    <span className="mr-2 text-xs text-textSecondary">{player.position}</span>
                    {player.name}
                  </span>
                  <span className="text-xs text-textSecondary">
                    {player.team} · {player.classYear} · {player.overall} OVR
                  </span>
                </button>
              </li>
            ))
          )}
        </ul>
      )}
    </div>
  );
}

function ManualCandidates({ players, picks, onChange, onCommit, onCancel, committing, error, weekName }) {
  const pickedIds = useMemo(() => new Set(picks.map((player) => player.id)), [picks]);

  return (
    <Card>
      <div className="p-5 space-y-4">
        <h3 className="font-varsity text-lg uppercase tracking-[0.06em] text-charcoal dark:text-white">Pick Candidates</h3>
        <p className="text-sm text-textSecondary">
          The watch list for {weekName}. It starts from the last saved list, so just swap out whoever moved on or off.
        </p>

        {picks.length === 0 ? (
          <p className="text-sm text-textSecondary">No candidates picked yet.</p>
        ) : (
          <ul className="divide-y divide-border rounded-md border border-border dark:divide-darkborder dark:border-darkborder">
            {picks.map((player) => (
              <li key={player.id} className="flex items-center justify-between gap-3 px-3 py-2 text-sm">
                <span className="text-textPrimary dark:text-white">
                  <span className="mr-2 text-xs text-textSecondary">{player.position}</span>
                  {player.name}
                </span>
                <span className="flex items-center gap-4">
                  <span className="text-xs text-textSecondary">
                    {player.team} · {player.classYear} · {player.overall} OVR
                  </span>
                  <button
                    type="button"
                    onClick={() => onChange(picks.filter((p) => p.id !== player.id))}
                    className="text-xs text-danger hover:underline"
                  >
                    Remove
                  </button>
                </span>
              </li>
            ))}
          </ul>
        )}

        <PlayerPicker players={players} excludedIds={pickedIds} onPick={(player) => onChange([...picks, player])} />

        {error && <p className="text-sm text-danger">{error}</p>}

        <div className="flex items-center gap-3">
          <button
            type="button"
            onClick={onCommit}
            disabled={committing || picks.length === 0}
            className="rounded-md bg-burnt px-4 py-2 text-sm font-semibold text-white shadow-card transition hover:-translate-y-0.5 disabled:cursor-not-allowed disabled:opacity-60"
          >
            {committing ? "Saving..." : "Save Candidates"}
          </button>
          <button
            type="button"
            onClick={onCancel}
            disabled={committing}
            className="rounded-md border border-border px-4 py-2 text-sm text-charcoal transition hover:bg-border/30 dark:border-darkborder dark:text-white dark:hover:bg-white/10"
          >
            Cancel
          </button>
        </div>
      </div>
    </Card>
  );
}

const inputClass =
  "w-full rounded-md border border-border bg-white px-2 py-1.5 text-sm text-textPrimary focus:border-burnt focus:outline-none dark:border-darkborder dark:bg-darksurface dark:text-white";

const weekLabel = (week) => {
  if (week.name) return week.name;
  if (week.conferenceChampionship) return "Conference Championship";
  if (week.postSeason) return `Post Season (Week ${week.number})`;
  return `Week ${week.number}`;
};

function CollegeSelect({ value, onChange, colleges }) {
  return (
    <select value={value ?? ""} onChange={(e) => onChange(e.target.value ? Number(e.target.value) : null)} className={inputClass}>
      <option value="">— none —</option>
      {colleges.map((college) => (
        <option key={college.id} value={college.id}>
          {college.name}
        </option>
      ))}
    </select>
  );
}

function CandidateRow({ row, colleges, onChange }) {
  const update = (patch) => onChange({ ...row, ...patch });

  return (
    <tr className="border-b border-border align-top dark:border-darkborder">
      <td className="p-2">
        <input type="text" value={row.firstName || ""} onChange={(e) => update({ firstName: e.target.value })} className={inputClass} />
      </td>
      <td className="p-2">
        <input type="text" value={row.lastName || ""} onChange={(e) => update({ lastName: e.target.value })} className={inputClass} />
      </td>
      <td className="p-2">
        <input
          type="text"
          value={row.position || ""}
          onChange={(e) => update({ position: e.target.value })}
          className={`${inputClass} w-16`}
        />
      </td>
      <td className="p-2">
        <CollegeSelect value={row.collegeId} onChange={(collegeId) => update({ collegeId })} colleges={colleges} />
        {row.collegeRawName && !row.collegeId && <p className="mt-1 text-xs text-danger">Unmatched: &ldquo;{row.collegeRawName}&rdquo;</p>}
      </td>
      <td className="p-2">
        <input
          type="text"
          value={row.classYear || ""}
          onChange={(e) => update({ classYear: e.target.value })}
          className={`${inputClass} w-20`}
        />
      </td>
      <td className="p-2">
        <button type="button" onClick={() => onChange(null)} className="text-xs text-danger hover:underline">
          Remove
        </button>
      </td>
    </tr>
  );
}

function CandidatesReview({ rows, colleges, onChange, onCommit, onCancel, committing, error, readerWarnings, weekName }) {
  const updateRow = (index, nextRow) => {
    const next = nextRow === null ? rows.filter((_, i) => i !== index) : rows.map((row, i) => (i === index ? nextRow : row));
    onChange(next);
  };

  return (
    <Card>
      <div className="p-5 space-y-4">
        <h3 className="font-varsity text-lg uppercase tracking-[0.06em] text-charcoal dark:text-white">Review Candidates</h3>
        <p className="text-sm text-textSecondary">Fix any unmatched colleges below, then save to {weekName}.</p>
        {readerWarnings.length > 0 && (
          <div className="rounded-md border border-warning/40 bg-warning/10 p-3 text-sm text-textPrimary dark:text-white">
            <p className="font-semibold">Check these before saving:</p>
            <ul className="mt-1 list-disc pl-5">
              {readerWarnings.map((warning, index) => (
                <li key={index}>{warning}</li>
              ))}
            </ul>
          </div>
        )}
        <div className="overflow-x-auto">
          <table className="w-full min-w-[700px] border-collapse text-left">
            <thead>
              <tr className="border-b border-border text-xs uppercase tracking-wide text-textSecondary dark:border-darkborder">
                <th className="p-2">First</th>
                <th className="p-2">Last</th>
                <th className="p-2">Pos</th>
                <th className="p-2">College</th>
                <th className="p-2">Year</th>
                <th className="p-2"></th>
              </tr>
            </thead>
            <tbody>
              {rows.map((row, index) => (
                <CandidateRow key={index} row={row} colleges={colleges} onChange={(next) => updateRow(index, next)} />
              ))}
            </tbody>
          </table>
        </div>

        <button type="button" onClick={() => onChange([...rows, blankRow()])} className="text-sm text-burnt hover:underline">
          + Add candidate
        </button>

        {error && <p className="text-sm text-danger">{error}</p>}

        <div className="flex items-center gap-3">
          <button
            type="button"
            onClick={onCommit}
            disabled={committing}
            className="rounded-md bg-burnt px-4 py-2 text-sm font-semibold text-white shadow-card transition hover:-translate-y-0.5 disabled:cursor-not-allowed disabled:opacity-60"
          >
            {committing ? "Saving..." : "Save Candidates"}
          </button>
          <button
            type="button"
            onClick={onCancel}
            disabled={committing}
            className="rounded-md border border-border px-4 py-2 text-sm text-charcoal transition hover:bg-border/30 dark:border-darkborder dark:text-white dark:hover:bg-white/10"
          >
            Cancel
          </button>
        </div>
      </div>
    </Card>
  );
}

function HeismanUpdatePage() {
  const navigate = useNavigate();

  const [weeks, setWeeks] = useState([]);
  const [selectedWeekId, setSelectedWeekId] = useState("");
  const [heismanWatch, setHeismanWatch] = useState(null);
  const [loading, setLoading] = useState(true);
  const [loadError, setLoadError] = useState(null);

  const [files, setFiles] = useState([]);
  const [analyzing, setAnalyzing] = useState(false);
  const [analyzeError, setAnalyzeError] = useState(null);

  const [rows, setRows] = useState(null);
  const [colleges, setColleges] = useState([]);
  const [committing, setCommitting] = useState(false);
  const [commitError, setCommitError] = useState(null);
  const [saved, setSaved] = useState(false);
  const [warnings, setWarnings] = useState([]);
  const [readerWarnings, setReaderWarnings] = useState([]);
  const [seasonRef, setSeasonRef] = useState(null);
  const [players, setPlayers] = useState(null);
  const [picks, setPicks] = useState(null);
  const [startingManual, setStartingManual] = useState(false);

  useEffect(() => {
    const load = async () => {
      setLoading(true);
      try {
        const dynasties = await fetchDynasties();
        const dynasty = dynasties[0];
        if (!dynasty) {
          setLoadError("No dynasty found yet.");
          return;
        }
        const latestSeason = [...(dynasty.seasons || [])].sort((a, b) => b.year - a.year)[0];
        if (!latestSeason) {
          setLoadError("This dynasty doesn't have a season yet.");
          return;
        }
        const season = await fetchSeason(dynasty.id, latestSeason.id);
        setSeasonRef({ dynastyId: dynasty.id, seasonId: latestSeason.id });
        const seasonWeeks = season.teams?.[0]?.weeks || [];
        setWeeks(seasonWeeks);
        setHeismanWatch(season.heismanWatch);
        setSelectedWeekId(nextWeekId(seasonWeeks, season.heismanWatch?.weeks?.[0]?.week?.number));
      } catch (err) {
        setLoadError(err.message);
        if (err.message?.toLowerCase().includes("unauthorized")) {
          navigate("/auth/login");
        }
      } finally {
        setLoading(false);
      }
    };
    load();
  }, [navigate]);

  const handleAnalyze = async () => {
    setAnalyzing(true);
    setAnalyzeError(null);
    try {
      const result = await analyzeHeismanCandidates(selectedWeekId, files);
      setRows(result.rows);
      setReaderWarnings(result.warnings || []);
      setColleges(result.colleges);
    } catch (err) {
      setAnalyzeError(err.message);
    } finally {
      setAnalyzing(false);
    }
  };

  const handleManual = async () => {
    setStartingManual(true);
    setAnalyzeError(null);
    try {
      let pool = players;
      if (!pool) {
        const result = await fetchSeasonStudentSeasons(seasonRef.dynastyId, seasonRef.seasonId);
        pool = result.players.map((player) => ({
          ...player,
          searchText: normalize(`${player.name} ${player.team} ${player.position}`),
        }));
        setPlayers(pool);
      }
      setPicks(manualPicks(heismanWatch, new Map(pool.map((player) => [player.id, player]))));
    } catch (err) {
      setAnalyzeError(err.message);
    } finally {
      setStartingManual(false);
    }
  };

  const handleCancel = () => {
    setRows(null);
    setPicks(null);
    setCommitError(null);
  };

  const handleCommitPicks = async () => {
    setCommitting(true);
    setCommitError(null);
    try {
      const result = await commitHeismanCandidates(
        selectedWeekId,
        picks.map((player) => ({ studentSeasonId: player.id, name: player.name })),
      );
      setWarnings(result.warnings || []);
      setSaved(true);
    } catch (err) {
      setCommitError(err.message);
    } finally {
      setCommitting(false);
    }
  };

  const handleCommit = async () => {
    const incomplete = rows.filter((row) => !row.firstName?.trim() || !row.lastName?.trim() || !row.collegeId);
    if (incomplete.length > 0) {
      setCommitError("Every candidate needs a first name, last name and college (remove empty rows).");
      return;
    }
    setCommitting(true);
    setCommitError(null);
    try {
      const result = await commitHeismanCandidates(selectedWeekId, rows);
      setWarnings(result.warnings || []);
      setSaved(true);
    } catch (err) {
      setCommitError(err.message);
    } finally {
      setCommitting(false);
    }
  };

  if (loading) {
    return (
      <div className="max-w-5xl mx-auto px-4">
        <p className="text-sm text-textSecondary">Loading...</p>
      </div>
    );
  }

  if (loadError) {
    return (
      <div className="max-w-5xl mx-auto px-4">
        <p className="text-sm text-danger">{loadError}</p>
      </div>
    );
  }

  return (
    <div className="max-w-5xl mx-auto px-4 space-y-6">
      <PageHeader
        title="Add Heisman Candidates"
        eyebrow="Dynasty Updates"
        actions={
          <Link
            to="/dynasty/updates"
            className="rounded-md border border-border px-3 py-2 text-sm text-charcoal transition hover:bg-border/30 dark:border-darkborder dark:text-white dark:hover:bg-white/10"
          >
            Back to Updates
          </Link>
        }
      />

      {saved ? (
        <Card>
          <div className="p-5 space-y-2">
            <p className="text-sm font-semibold text-success">Saved! Heisman candidates have been updated.</p>
            {warnings.length > 0 && (
              <div className="rounded-md border border-warning/40 bg-warning/10 p-3 text-sm text-textPrimary dark:text-white">
                <p className="font-semibold">{warnings.length} candidate{warnings.length === 1 ? "" : "s"} couldn&rsquo;t be saved:</p>
                <ul className="mt-1 list-disc pl-5">
                  {warnings.map((warning, index) => (
                    <li key={index}>
                      {warning.player}: {warning.error}
                    </li>
                  ))}
                </ul>
              </div>
            )}
            <Link to="/dynasty/updates" className="text-sm text-burnt hover:underline">
              Back to Dynasty Updates
            </Link>
          </div>
        </Card>
      ) : picks ? (
        <ManualCandidates
          players={players}
          picks={picks}
          onChange={setPicks}
          onCommit={handleCommitPicks}
          onCancel={handleCancel}
          weekName={weekLabel(weeks.find((week) => week.id === selectedWeekId) || {})}
          committing={committing}
          error={commitError}
        />
      ) : !rows ? (
        <div className="space-y-4">
          <Card>
            <div className="p-5 space-y-4">
              <h3 className="font-varsity text-lg uppercase tracking-[0.06em] text-charcoal dark:text-white">Upload Screenshot</h3>
              <p className="text-sm text-textSecondary">
                Pick the week this watch list belongs to (it isn&rsquo;t visible on screen), then upload the screenshot.
                It is read on this Mac when possible (the AI only steps in if that fails) and proposes the table below for you to review before anything is saved.
              </p>
              <label className="flex flex-col gap-1 text-sm">
                <span className="text-xs uppercase tracking-wide text-textSecondary">Week</span>
                <select
                  value={selectedWeekId}
                  onChange={(e) => setSelectedWeekId(Number(e.target.value))}
                  className={`${inputClass} max-w-xs`}
                >
                  {weeks.map((week) => (
                    <option key={week.id} value={week.id}>
                      {weekLabel(week)}
                    </option>
                  ))}
                </select>
              </label>

              <FileDropZone
                title="Heisman Watch List Screenshot"
                hint="Usually just one shot — all 4 candidates fit on screen."
                files={files}
                onFilesChange={setFiles}
              />

              {analyzeError && <p className="text-sm text-danger">{analyzeError}</p>}

              <div className="flex flex-wrap items-center gap-3">
                <button
                  type="button"
                  onClick={handleAnalyze}
                  disabled={files.length === 0 || !selectedWeekId || analyzing}
                  className="rounded-md bg-burnt px-4 py-2 text-sm font-semibold text-white shadow-card transition hover:-translate-y-0.5 disabled:cursor-not-allowed disabled:opacity-60"
                >
                  {analyzing ? "Analyzing... this can take a minute" : `Analyze ${files.length || ""} Photo${files.length === 1 ? "" : "s"}`}
                </button>
                <span className="text-xs uppercase tracking-wide text-textSecondary">or</span>
                <button
                  type="button"
                  onClick={handleManual}
                  disabled={!selectedWeekId || !seasonRef || analyzing || startingManual}
                  className="rounded-md border border-border px-4 py-2 text-sm text-charcoal transition hover:bg-border/30 disabled:cursor-not-allowed disabled:opacity-60 dark:border-darkborder dark:text-white dark:hover:bg-white/10"
                >
                  {startingManual ? "Loading players..." : "Pick Players Manually"}
                </button>
              </div>
            </div>
          </Card>
          {heismanWatch && (heismanWatch.winner || heismanWatch.weeks?.length > 0) && (
            <div>
              <p className="mb-2 text-xs uppercase tracking-wide text-textSecondary">
                Last uploaded: {heismanWatch.weeks?.[0] ? weekLabel(heismanWatch.weeks[0].week) : "—"}
              </p>
              <HeismanWatch heismanWatch={heismanWatch} />
            </div>
          )}
        </div>
      ) : (
        <CandidatesReview
          readerWarnings={readerWarnings}
          rows={rows}
          colleges={colleges}
          onChange={setRows}
          onCommit={handleCommit}
          onCancel={handleCancel}
          weekName={weekLabel(weeks.find((week) => week.id === selectedWeekId) || {})}
          committing={committing}
          error={commitError}
        />
      )}
    </div>
  );
}

export default HeismanUpdatePage;
