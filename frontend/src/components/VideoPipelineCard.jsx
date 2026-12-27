import { useCallback, useEffect, useState } from "react";
import Card from "./Card";
import { attachScoringSummary, checkForStream, fetchVideoPipeline } from "../lib/apiClient";

const POLL_MS = 15000;
const CHECKING_POLL_MS = 3000;

const STATUS_STYLE = {
  done: { dot: "bg-success", text: "Done" },
  active: { dot: "bg-burnt animate-pulse", text: "Running" },
  ready: { dot: "bg-warning", text: "Ready" },
  failed: { dot: "bg-danger", text: "Failed" },
  pending: { dot: "bg-border dark:bg-darkborder", text: "Waiting" },
};

const RECORDING_STATE = {
  recording: "recording",
  waiting: "waiting for scout",
  scouting: "scouting",
  scouted: "scouted",
  dismissed: "dismissed",
  skipped: "skipped (duplicate)",
  no_plays: "no scoring plays",
  other_game: "different final score",
};

const isLink = (text) => /^https?:\/\//.test(text);

// Local-only: where this game's stream recording is on its way to YouTube (recorded → scouted → attached → highlights →
// full game), read from the files the tools leave behind. Polls while anything is still moving. See GameScoring::Pipeline.
function VideoPipelineCard({ gameId, onAttached }) {
  const [status, setStatus] = useState(null);
  const [error, setError] = useState(null);
  const [busy, setBusy] = useState(false);
  const [showRecordings, setShowRecordings] = useState(false);

  const load = useCallback(
    () =>
      fetchVideoPipeline(gameId)
        .then((data) => {
          setStatus(data);
          setError(null);
        })
        .catch(() => setError("Couldn't read the pipeline status.")),
    [gameId],
  );

  const finished = status?.stages.every((stage) => stage.status === "done");
  const checking = Boolean(status?.checkingTwitch);

  useEffect(() => {
    load();
  }, [load]);

  useEffect(() => {
    if (finished) return undefined;
    const timer = setInterval(load, checking ? CHECKING_POLL_MS : POLL_MS);
    return () => clearInterval(timer);
  }, [finished, checking, load]);

  const checkTwitch = async () => {
    setBusy(true);
    setError(null);
    try {
      setStatus(await checkForStream(gameId));
    } catch (e) {
      setError(e.response?.data?.error || "Couldn't check Twitch.");
    } finally {
      setBusy(false);
    }
  };

  const attach = async () => {
    setBusy(true);
    setError(null);
    try {
      const data = await attachScoringSummary(gameId, status.current);
      onAttached?.(data.scoringSummary);
      await load();
    } catch (e) {
      setError(e.response?.data?.error || "Couldn't attach the recording.");
    } finally {
      setBusy(false);
    }
  };

  return (
    <Card>
      <div className="space-y-3 px-5 py-4">
        <div className="flex flex-wrap items-start justify-between gap-3">
          <div>
            <h3 className="font-varsity text-lg uppercase tracking-[0.06em] text-charcoal dark:text-white">Video Pipeline</h3>
            <p className="mt-0.5 text-xs text-textSecondary">
              Local only. Stream recording to YouTube
              {status?.channels?.length ? ` · ${status.channels.join(", ")}` : ""}
              {finished ? "" : ` · refreshes every ${(checking ? CHECKING_POLL_MS : POLL_MS) / 1000}s`}
            </p>
          </div>
          <button
            type="button"
            onClick={load}
            className="rounded-md border border-border px-3 py-1.5 text-xs text-charcoal transition hover:bg-border/30 dark:border-darkborder dark:text-white dark:hover:bg-white/10"
          >
            Refresh
          </button>
        </div>

        {!status && !error && <p className="text-sm text-textSecondary">Reading the pipeline…</p>}

        {status && (
          <ol className="space-y-2">
            {status.stages.map((stage) => {
              const style = STATUS_STYLE[stage.status] || STATUS_STYLE.pending;
              return (
                <li key={stage.key} className="flex items-start gap-3 text-sm">
                  <span className={`mt-1.5 h-2.5 w-2.5 shrink-0 rounded-full ${style.dot}`} aria-hidden="true" />
                  <div className="min-w-0 flex-1">
                    <div className="flex flex-wrap items-baseline gap-x-2">
                      <span className="font-semibold text-charcoal dark:text-white">{stage.label}</span>
                      <span className="text-xs uppercase tracking-wide text-textSecondary">{style.text}</span>
                    </div>
                    <p className="break-words text-xs text-textSecondary">
                      {isLink(stage.detail) ? (
                        <a href={stage.detail} target="_blank" rel="noreferrer" className="text-burnt underline">
                          {stage.detail}
                        </a>
                      ) : (
                        stage.detail
                      )}
                    </p>
                  </div>
                  {stage.key === "recording" && stage.status === "pending" && (
                    <button
                      type="button"
                      onClick={checkTwitch}
                      disabled={busy || checking}
                      className="shrink-0 rounded-md bg-burnt px-3 py-1.5 text-xs font-semibold text-white shadow-card transition hover:-translate-y-0.5 disabled:cursor-not-allowed disabled:opacity-60"
                    >
                      {checking ? "Checking Twitch…" : "Check for finished stream"}
                    </button>
                  )}
                  {stage.key === "attach" && stage.status === "ready" && (
                    <button
                      type="button"
                      onClick={attach}
                      disabled={busy}
                      className="shrink-0 rounded-md bg-burnt px-3 py-1.5 text-xs font-semibold text-white shadow-card transition hover:-translate-y-0.5 disabled:cursor-not-allowed disabled:opacity-60"
                    >
                      Attach &amp; upload
                    </button>
                  )}
                </li>
              );
            })}
          </ol>
        )}

        {status?.recordings?.length > 1 && (
          <div>
            <button type="button" onClick={() => setShowRecordings((v) => !v)} className="text-xs text-burnt">
              {showRecordings ? "Hide" : "Show"} all {status.recordings.length} recordings
            </button>
            {showRecordings && (
              <ul className="mt-1 space-y-0.5 text-xs text-textSecondary">
                {status.recordings.map((recording) => (
                  <li key={recording.id} className={recording.id === status.current ? "text-charcoal dark:text-white" : ""}>
                    {recording.id} · {recording.minutes} min · {RECORDING_STATE[recording.state] || recording.state}
                    {recording.finalScore ? ` · ${recording.finalScore.join("-")}` : ""}
                    {recording.id === status.current ? " · this one" : ""}
                  </li>
                ))}
              </ul>
            )}
          </div>
        )}

        {error && <p className="text-sm text-danger">{error}</p>}
      </div>
    </Card>
  );
}

export default VideoPipelineCard;
