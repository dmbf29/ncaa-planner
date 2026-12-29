import { useEffect, useState } from "react";
import { attachScoringSummary, detachScoringSummary, fetchScoringRecordings } from "../lib/apiClient";

const quarterLabel = (quarter) => (quarter <= 4 ? `Quarter ${quarter}` : `Overtime ${quarter - 4}`);

const clockSeconds = (clock) => {
  const [minutes, seconds] = (clock || "").split(":").map(Number);
  return (minutes || 0) * 60 + (seconds || 0);
};

// Overtime has no game clock, so nothing is shown there; elsewhere "?" means the clock wasn't read.
const clockLead = (play) => (play.clock ? `${play.clock} ` : play.quarter > 4 ? "" : "? ");

const playLine = (play) => {
  const clock = clockLead(play);
  if (play.text) return `${clock}${play.text}`;
  if (play.kind === "Turnover") return `${clock}${play.team} ${play.interception ? "interception thrown" : "turnover"}`;
  if (play.kind === "Onside kick") return `${clock}${play.team} onside kick (recovered by ${play.recoveredBy})`;
  if (play.kind === "Fumble") return `${clock}${play.team} fumble${play.kickoff ? " on the kickoff return" : ""} (${play.lost ? "lost" : "recovered"})`;
  return `${clock}${play.team} ${play.kind.toLowerCase()}${play.extra ? ` (${play.extra})` : ""}${play.approx ? " [approximate]" : ""}`;
};

// Scores, turnovers, onside kicks and other key plays in the order they happened. Summaries attached before turnovers were read have no video times.
const allEvents = (summary) => {
  const others = [...(summary.turnovers || []), ...(summary.onsideKicks || []), ...(summary.keyPlays || [])];
  if (others.length === 0) return summary.plays;
  const all = [...summary.plays, ...others];
  if (all.every((event) => event.time != null)) {
    // a turnover returned for a touchdown shares its play's time with the score: the turnover first
    const order = (event) => (["Turnover", "Fumble"].includes(event.kind) ? 0 : 1);
    return all.sort((a, b) => a.time - b.time || order(a) - order(b));
  }
  return all.sort((a, b) => a.quarter - b.quarter || clockSeconds(b.clock) - clockSeconds(a.clock));
};

function SummaryBody({ summary }) {
  const events = allEvents(summary);
  const quarters = [...new Set(events.map((play) => play.quarter))].sort((a, b) => a - b);
  return (
    <div className="space-y-3">
      {quarters.map((quarter) => (
        <div key={quarter}>
          <h4 className="text-xs font-semibold uppercase tracking-wide text-textSecondary">{quarterLabel(quarter)}</h4>
          <ul className="mt-1 space-y-0.5 text-sm text-charcoal dark:text-white">
            {events
              .filter((play) => play.quarter === quarter)
              .map((play, index) => (
                <li key={index} className="flex justify-between gap-3">
                  <span>{playLine(play)}</span>
                  {play.homeScore != null && play.awayScore != null && (
                    <span className="shrink-0 text-textSecondary">
                      {summary.home} {play.homeScore}, {summary.away} {play.awayScore}
                    </span>
                  )}
                </li>
              ))}
          </ul>
        </div>
      ))}
    </div>
  );
}

// Every possession, read from the recording's play-by-play log. The backend checks each drive's ending against the saved
// box score (GameScoring::DriveChart): an ending ending in "?" didn't match it. This is what the recap's AI pass reads.
function DriveChart({ chart }) {
  const [open, setOpen] = useState(false);
  return (
    <div className="border-t border-border pt-3 dark:border-darkborder">
      <button
        type="button"
        onClick={() => setOpen((value) => !value)}
        className="text-xs font-semibold uppercase tracking-wide text-textSecondary hover:text-charcoal dark:hover:text-white"
      >
        {open ? "Hide" : "Show"} drives ({chart.drives.length})
      </button>
      {open && (
        <div className="mt-2 space-y-2">
          <p className="text-xs text-textSecondary">
            {chart.complete ? "Every possession from the opening kickoff to the final whistle." : "The recording doesn't cover the whole game."}{" "}
            From the broadcast scoreboard; an ending marked ? doesn&apos;t match the box score.
          </p>
          <ol className="space-y-1.5 text-sm text-charcoal dark:text-white">
            {chart.drives.map((drive, index) => (
              <li key={index}>
                <div className="flex justify-between gap-3">
                  <span>
                    <span className="text-textSecondary">
                      {drive.quarter > 4 ? `OT${drive.quarter - 4}` : `Q${drive.quarter} ${drive.clock}`}
                    </span>{" "}
                    <span className="font-semibold">{drive.team}</span> from the {drive.start}: {drive.plays} play{drive.plays === 1 ? "" : "s"}
                    {drive.reached ? `, to the ${drive.reached}` : ""} →{" "}
                    <span className={drive.ending.endsWith("?") ? "text-warning" : ""}>{drive.ending}</span>
                  </span>
                  <span className="shrink-0 text-textSecondary">{drive.score}</span>
                </div>
                {drive.notable.length > 0 && <p className="pl-4 text-xs text-textSecondary">{drive.notable.join(" · ")}</p>}
              </li>
            ))}
          </ol>
          {chart.notes.map((note, index) => (
            <p key={index} className="text-xs text-warning">
              Note: {note}
            </p>
          ))}
        </div>
      )}
    </div>
  );
}

// Every score and turnover of the game in order, read off the broadcast scoreboard of a stream recording by tools/scouting.
// Attaching is local-only (the backend lists recordings from streams/ on this Mac); once attached it lives on the
// game, feeds the recap's AI pass and prints in the podcast markdown.
function ScoringSummaryPanel({ gameId, played, summary, onChange }) {
  const [recordings, setRecordings] = useState(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState(null);

  useEffect(() => {
    if (summary || !played || !import.meta.env.DEV) return undefined;
    let cancelled = false;
    fetchScoringRecordings(gameId)
      .then((data) => !cancelled && setRecordings(data.recordings))
      .catch(() => !cancelled && setRecordings([]));
    return () => {
      cancelled = true;
    };
  }, [gameId, played, summary]);

  const run = async (action) => {
    setBusy(true);
    setError(null);
    try {
      await action();
    } catch (e) {
      setError(e.response?.data?.error || "Something went wrong.");
    } finally {
      setBusy(false);
    }
  };

  const handleAttach = (recordingId) => run(async () => onChange((await attachScoringSummary(gameId, recordingId)).scoringSummary));
  const handleDetach = () => run(async () => {
    await detachScoringSummary(gameId);
    onChange(null);
  });

  if (summary) {
    return (
      <div className="space-y-3">
        <div className="flex items-start justify-between gap-3">
          <p className="text-xs text-textSecondary">
            From <span className="font-semibold">{summary.source}</span>.{" "}
            {summary.provisional
              ? "Attached before the box score: it will be checked against the final score once the box score is saved."
              : summary.verified
                ? "The plays add up to the final score."
                : "The plays don't add up to the final score, so treat this as a rough guide."}
          </p>
          <button
            type="button"
            onClick={handleDetach}
            disabled={busy}
            className="shrink-0 rounded-md border border-border px-3 py-1.5 text-xs text-charcoal transition hover:bg-border/30 disabled:opacity-60 dark:border-darkborder dark:text-white dark:hover:bg-white/10"
          >
            Remove
          </button>
        </div>
        <SummaryBody summary={summary} />
        {summary.driveChart && <DriveChart chart={summary.driveChart} />}
        {error && <p className="text-sm text-danger">{error}</p>}
      </div>
    );
  }

  return (
    <div className="space-y-2">
      <p className="text-xs text-textSecondary">
        Optional. Every score and turnover in order (who, what, clock), read from a stream recording of this game. It gives the
        recap and the podcast markdown the flow of the game, not just the quarter totals.
      </p>
      {!played ? (
        <p className="text-sm text-textSecondary">Save the box score first: recordings are matched to the game by its final score.</p>
      ) : !import.meta.env.DEV ? (
        <p className="text-sm text-textSecondary">Attach one from a local checkout, where the stream recordings live.</p>
      ) : recordings === null ? (
        <p className="text-sm text-textSecondary">Looking for recordings…</p>
      ) : recordings.length === 0 ? (
        <p className="text-sm text-textSecondary">No scouted recording has this game&apos;s final score.</p>
      ) : (
        <ul className="space-y-2">
          {recordings.map((recording) => (
            <li key={recording.id} className="flex items-center justify-between gap-3 text-sm">
              <span className="text-charcoal dark:text-white">
                {recording.id} <span className="text-textSecondary">· {recording.plays} scores{recording.verified ? "" : " · doesn't add up"}</span>
              </span>
              <button
                type="button"
                onClick={() => handleAttach(recording.id)}
                disabled={busy}
                className="shrink-0 rounded-md bg-burnt px-3 py-1.5 text-xs font-semibold text-white shadow-card transition hover:-translate-y-0.5 disabled:cursor-not-allowed disabled:opacity-60"
              >
                Attach
              </button>
            </li>
          ))}
        </ul>
      )}
      {error && <p className="text-sm text-danger">{error}</p>}
    </div>
  );
}

export default ScoringSummaryPanel;
