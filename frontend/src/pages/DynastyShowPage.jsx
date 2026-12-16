import { useEffect, useState } from "react";
import { useNavigate, useParams } from "react-router-dom";
import { clsx } from "clsx";
import DynastyBanner from "../components/DynastyBanner";
import TeamDashboardCard from "../components/TeamDashboardCard";
import Top25Snapshot from "../components/Top25Snapshot";
import HeismanWatch from "../components/HeismanWatch";
import PlayersOfTheWeek from "../components/PlayersOfTheWeek";
import SignedRecruits from "../components/SignedRecruits";
import PostseasonRecap from "../components/PostseasonRecap";
import AroundTheLeague from "../components/AroundTheLeague";
import StandingsSnapshot from "../components/StandingsSnapshot";
import AllAmericansSnapshot from "../components/AllAmericansSnapshot";
import NilSquadSpending from "../components/NilSquadSpending";
import TeamStatsComparison from "../components/TeamStatsComparison";
import RecordingInbox from "../components/RecordingInbox";
import { fetchDynastyPortal, fetchDynastyDashboard, fetchDynastyMembers, fetchStandings, fetchAllAmericans, deleteSeason } from "../lib/apiClient";

function TeamTabs({ teams, activeTeamId, onSelect }) {
  if (teams.length < 2) return null;

  return (
    <div className="mb-4 flex gap-1.5 lg:hidden justify-center">
      {teams.map((team) => (
        <button
          key={team.id}
          type="button"
          onClick={() => onSelect(team.id)}
          title={team.college.name}
          aria-label={team.college.name}
          aria-pressed={team.id === activeTeamId}
          className={clsx(
            "flex h-11 min-w-11 items-center justify-center rounded-md px-2 text-sm font-semibold transition",
            team.id === activeTeamId
              ? "bg-charcoal text-white dark:bg-white/10"
              : "border border-border text-textSecondary hover:bg-border/30 dark:border-darkborder dark:hover:bg-white/10",
          )}
        >
          {team.college.logoUrl ? (
            <img src={team.college.logoUrl} alt="" className="h-8 w-8 object-contain" />
          ) : (
            team.college.name
          )}
        </button>
      ))}
    </div>
  );
}

function DynastyShowPage() {
  const { dynastyId, seasonId } = useParams();
  const navigate = useNavigate();
  const [portal, setPortal] = useState(null);
  const [dashboard, setDashboard] = useState(null);
  const [standings, setStandings] = useState(null);
  const [allAmericans, setAllAmericans] = useState(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState(null);
  const [activeTeamId, setActiveTeamId] = useState(null);
  const [members, setMembers] = useState(null);
  const [deleting, setDeleting] = useState(false);
  const authed = Boolean(localStorage.getItem("jwt"));

  useEffect(() => {
    let cancelled = false;

    const load = async () => {
      setLoading(true);
      setError(null);
      try {
        const portalData = await fetchDynastyPortal(dynastyId);
        if (cancelled) return;
        setPortal(portalData);

        if (!seasonId) {
          const latestSeason = [...(portalData.seasons || [])].sort((a, b) => b.year - a.year)[0];
          if (!latestSeason) {
            setError("This dynasty doesn't have a season yet.");
            return;
          }
          navigate(`/dynasty/${dynastyId}/seasons/${latestSeason.id}`, { replace: true });
          return;
        }

        const [dashboardData, standingsData, allAmericansData] = await Promise.all([
          fetchDynastyDashboard(dynastyId, seasonId),
          fetchStandings(dynastyId, seasonId),
          fetchAllAmericans(dynastyId, seasonId),
        ]);
        if (cancelled) return;
        setDashboard(dashboardData);
        setStandings(standingsData);
        setAllAmericans(allAmericansData);
        setActiveTeamId(dashboardData.teams[0]?.id ?? null);
      } catch (err) {
        if (!cancelled) setError(err.message);
      } finally {
        if (!cancelled) setLoading(false);
      }
    };

    load();
    return () => {
      cancelled = true;
    };
  }, [dynastyId, seasonId, navigate]);

  // Who has readied up, from the league's Members screen. Live (not part of the cached dashboard), so it loads on its
  // own, refreshes every couple of minutes, and is simply left off the cards if the league sync can't be reached.
  useEffect(() => {
    if (!seasonId) return undefined;
    let cancelled = false;
    const load = () =>
      fetchDynastyMembers(dynastyId, seasonId)
        .then((data) => !cancelled && setMembers(data))
        .catch(() => !cancelled && setMembers(null));
    load();
    const timer = setInterval(load, 2 * 60 * 1000);
    return () => {
      cancelled = true;
      clearInterval(timer);
    };
  }, [dynastyId, seasonId]);

  const coachedConferences = dashboard ? [...new Set(dashboard.teams.map((team) => team.college.conference))] : [];
  // Week 0 and postseason weeks any coached team plays in, so every card shows the same schedule slots.
  const postSeasonWeekIds = new Set(
    (dashboard?.teams || []).flatMap((team) =>
      (team.weeks || [])
        .filter((week) => (week.postSeason || week.number === 0) && week.opponent)
        .map((week) => week.id),
    ),
  );

  const handleDeleteSeason = async () => {
    const message = `Delete the ${dashboard?.year} season? This permanently removes its weeks, games, stats, standings, and rosters for every team. This cannot be undone.`;
    if (!window.confirm(message)) return;
    setDeleting(true);
    setError(null);
    try {
      await deleteSeason(dynastyId, seasonId);
      navigate(`/dynasty/${dynastyId}`);
    } catch (err) {
      setError(err.message);
      setDeleting(false);
    }
  };

  return (
    <div className="max-w-[1420px] mx-auto md:px-4">
      <DynastyBanner
        name={dashboard ? dashboard.dynasty.name : portal?.name}
        seasons={portal?.seasons}
        activeSeasonId={seasonId}
        dynastyId={dynastyId}
        dashboard={dashboard}
      />

      {import.meta.env.DEV && <RecordingInbox dynastyId={dynastyId} />}

      {loading && <p className="text-sm text-textSecondary">Loading dynasty...</p>}
      {error && <p className="text-sm text-danger">{error}</p>}

      {!loading && !error && dashboard && dashboard.teams.length === 0 && (
        <p className="text-sm text-textSecondary">No coached teams yet for this season.</p>
      )}

      {dashboard && dashboard.teams.length > 0 && (
        <>
          <TeamTabs teams={dashboard.teams} activeTeamId={activeTeamId} onSelect={setActiveTeamId} />

          <div className="grid gap-4 lg:grid-cols-2 xl:grid-cols-4">
            {dashboard.teams.map((team) => (
              <div key={team.id} className={clsx(team.id !== activeTeamId && "hidden lg:block")}>
                <TeamDashboardCard
                  team={team}
                  dynastyId={dynastyId}
                  seasonId={seasonId}
                  postSeasonWeekIds={postSeasonWeekIds}
                  member={members?.members?.[team.id]}
                  memberWeekLabel={members?.period?.label}
                />
              </div>
            ))}
          </div>

          <div className="mt-6 grid gap-4 md:grid-cols-2">
            <StandingsSnapshot
              standings={standings}
              coachedConferences={coachedConferences}
              dynastyId={dynastyId}
              seasonId={seasonId}
            />
            <Top25Snapshot top25={dashboard.top25} dynastyId={dynastyId} seasonId={seasonId} />
          </div>

          <div className="mt-6">
            <AroundTheLeague
              weeks={dashboard.aroundTheLeague}
              currentWeekNumber={dashboard.currentWeekNumber}
              dynastyId={dynastyId}
              seasonId={seasonId}
            />
          </div>

          <div className="mt-6 grid gap-4 md:grid-cols-2">
            <NilSquadSpending teams={dashboard.teams} />
            <TeamStatsComparison teams={dashboard.teams} />
          </div>

          <div className="mt-6 grid gap-4 md:grid-cols-2">
            <HeismanWatch heismanWatch={dashboard.heismanWatch} />
            <PlayersOfTheWeek playersOfTheWeek={dashboard.playersOfTheWeek} />
          </div>

          <div className="mt-6 grid gap-4 md:grid-cols-2">
            <SignedRecruits recruits={dashboard.recruits} />
            <PostseasonRecap postseasonRecap={dashboard.postseasonRecap} />
          </div>

          <div className="mt-6">
            <AllAmericansSnapshot
              allAmericans={allAmericans}
              coachedConferences={coachedConferences}
              dynastyId={dynastyId}
              seasonId={seasonId}
            />
          </div>
        </>
      )}

      {authed && dashboard && (
        <div className="mt-10 mb-8 rounded-md border border-danger/30 p-4">
          <h3 className="text-sm font-semibold text-danger">Danger Zone</h3>
          <p className="mt-1 text-sm text-textSecondary">
            Permanently delete the {dashboard.year} season, including its weeks, games, stats, standings, and
            rosters for every team. This cannot be undone.
          </p>
          <button
            type="button"
            onClick={handleDeleteSeason}
            disabled={deleting}
            className="mt-3 rounded-md border border-danger/40 px-4 py-2 text-sm font-semibold text-danger transition hover:bg-danger/10 disabled:opacity-60"
          >
            {deleting ? "Deleting..." : "Delete Season"}
          </button>
        </div>
      )}
    </div>
  );
}

export default DynastyShowPage;
