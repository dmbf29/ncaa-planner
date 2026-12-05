import { useEffect, useState } from "react";
import { Link } from "react-router-dom";
import PageHeader from "../components/PageHeader";
import Card from "../components/Card";
import { TeamLogo } from "../components/schedule/TeamVisuals";
import useLatestSeason from "../lib/useLatestSeason";
import { fetchScheduling, resetSchedulePicks } from "../lib/apiClient";

function slotSummary(slots) {
  const open = slots.filter((slot) => slot.state === "open");
  const options = open.reduce((sum, slot) => sum + slot.optionCount, 0);
  const ranked = open.reduce((sum, slot) => sum + slot.rankedCount, 0);
  return { open: open.length, options, ranked, locked: slots.filter((slot) => slot.state === "locked").length };
}

function TeamRow({ team, busy, onReset }) {
  const summary = slotSummary(team.slots);
  const picks = team.slots.filter((slot) => slot.pick).length;
  return (
    <div className="flex flex-wrap items-center justify-between gap-3 px-4 py-3">
      <div className="flex items-center gap-3">
        <TeamLogo college={team.college} className="h-10 w-10" />
        <div>
          <p className="font-semibold text-textPrimary dark:text-white">{team.college.name}</p>
          <p className="text-xs text-textSecondary">
            {team.coach}
            {team.uploaded
              ? ` · ${team.gamesCount}/${team.gamesRequired} games · ${summary.open} open weeks · ${summary.options} possible opponents (${summary.ranked} ranked)`
              : " · schedule not uploaded yet"}
          </p>
        </div>
      </div>
      <div className="flex items-center gap-3">
        {team.confirmed && <span className="text-xs font-semibold text-success">Confirmed</span>}
        {(picks > 0 || team.confirmed) && (
          <button
            type="button"
            disabled={busy}
            onClick={() => onReset(team)}
            className="rounded-md border border-danger/40 px-3 py-2 text-sm font-semibold text-danger transition hover:bg-danger/10 disabled:opacity-50"
          >
            Reset picks ({picks})
          </button>
        )}
        <Link
          to={`/dynasty/updates/scheduling/${team.id}`}
          className="rounded-md bg-burnt px-3 py-2 text-sm font-semibold text-white shadow-card transition hover:-translate-y-0.5"
        >
          {team.uploaded ? "Open" : "Upload schedule"}
        </Link>
      </div>
    </div>
  );
}

function SchedulingPage() {
  const { dynastyId, seasonId, error: seasonError } = useLatestSeason();
  const [overview, setOverview] = useState(null);
  const [error, setError] = useState(null);
  const [busy, setBusy] = useState(false);

  useEffect(() => {
    if (!dynastyId) return;
    fetchScheduling(dynastyId, seasonId).then(setOverview).catch((err) => setError(err.message));
  }, [dynastyId, seasonId]);

  // Clears coaches' picks (and the games/byes a confirm made); the fixed games from the screenshots stay.
  const reset = async (team = null) => {
    const who = team ? `${team.college.name}'s` : "every coach's";
    if (!window.confirm(`Clear ${who} non-conference picks? Confirmed schedules go back to unconfirmed. Fixed games stay.`)) return;
    setBusy(true);
    try {
      setOverview(await resetSchedulePicks(dynastyId, seasonId, team?.id));
    } catch (err) {
      setError(err.message);
    } finally {
      setBusy(false);
    }
  };

  if (seasonError || error) {
    return (
      <div className="mx-auto max-w-4xl px-4">
        <p className="text-sm text-danger">{seasonError || error}</p>
      </div>
    );
  }
  if (!overview) {
    return (
      <div className="mx-auto max-w-4xl px-4">
        <p className="text-sm text-textSecondary">Loading...</p>
      </div>
    );
  }

  return (
    <div className="mx-auto max-w-4xl space-y-6 px-4">
      <PageHeader
        title="Schedule Setup"
        eyebrow="Dynasty Updates"
        actions={
          <div className="flex gap-2">
            <Link
              to="/dynasty/updates/scheduling/links"
              className="rounded-md bg-burnt px-3 py-2 text-sm font-semibold text-white shadow-card transition hover:-translate-y-0.5"
            >
              Coach links
            </Link>
            <Link
              to="/dynasty/updates"
              className="rounded-md border border-border px-3 py-2 text-sm text-charcoal transition hover:bg-border/30 dark:border-darkborder dark:text-white dark:hover:bg-white/10"
            >
              Back to Updates
            </Link>
          </div>
        }
      />
      <p className="text-sm text-textSecondary">
        Every coach plays {overview.gamesRequired} games. Byes aren&rsquo;t fixed: whichever open weeks a coach leaves empty are their byes.
      </p>
      <Card className="overflow-hidden">
        <div className="border-b border-border bg-charcoal px-4 py-3 text-white dark:border-darkborder">
          <div className="flex items-center justify-between gap-3">
            <h3 className="font-varsity text-lg uppercase tracking-[0.06em]">Coached Teams</h3>
            {overview.teams.some((team) => team.confirmed || team.slots.some((slot) => slot.pick)) && (
              <button
                type="button"
                disabled={busy}
                onClick={() => reset()}
                className="rounded-md border border-white/30 px-3 py-1.5 text-xs font-semibold text-white transition hover:bg-white/10 disabled:opacity-50"
              >
                Reset all picks
              </button>
            )}
          </div>
        </div>
        <div className="divide-y divide-border dark:divide-darkborder">
          {overview.teams.length === 0 && <p className="px-4 py-3 text-sm text-textSecondary">No coached teams this season.</p>}
          {overview.teams.map((team) => (
            <TeamRow key={team.id} team={team} busy={busy} onReset={reset} />
          ))}
        </div>
      </Card>
    </div>
  );
}

export default SchedulingPage;
