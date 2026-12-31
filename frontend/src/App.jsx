import { Routes, Route } from "react-router-dom";
import Layout from "./components/Layout";
import LandingPage from "./pages/LandingPage";
import TeamsPage from "./pages/TeamsPage";
import TeamSetupPage from "./pages/TeamSetupPage";
import SquadBoardPage from "./pages/SquadBoardPage";
import LoginPage from "./pages/LoginPage";
import SignupPage from "./pages/SignupPage";
import TeamCreatePage from "./pages/TeamCreatePage";
import RosterBatchUpdatePage from "./pages/RosterBatchUpdatePage";
import GraduatesPage from "./pages/GraduatesPage";
import DynastyDashboardPage from "./pages/DynastyDashboardPage";
import DynastyShowPage from "./pages/DynastyShowPage";
import ConferenceStandingsPage from "./pages/ConferenceStandingsPage";
import Top25Page from "./pages/Top25Page";
import Top25CeilingPage from "./pages/Top25CeilingPage";
import AllAmericansPage from "./pages/AllAmericansPage";
import RosterPage from "./pages/RosterPage";
import SigningClassPage from "./pages/SigningClassPage";
import SeasonPlayersPage from "./pages/SeasonPlayersPage";
import MarkTransfersUpdatePage from "./pages/MarkTransfersUpdatePage";
import PlayerStatsPage from "./pages/PlayerStatsPage";
import WeekResultsPage from "./pages/WeekResultsPage";
import ExportPage from "./pages/ExportPage";
import GameUpdatePage from "./pages/GameUpdatePage";
import DynastyUpdatesPage from "./pages/DynastyUpdatesPage";
import Top25UpdatePage from "./pages/Top25UpdatePage";
import ScheduleUpdatePage from "./pages/ScheduleUpdatePage";
import AllAmericansUpdatePage from "./pages/AllAmericansUpdatePage";
import HeismanUpdatePage from "./pages/HeismanUpdatePage";
import PlayersOfTheWeekUpdatePage from "./pages/PlayersOfTheWeekUpdatePage";
import CoachInfoUpdatePage from "./pages/CoachInfoUpdatePage";
import CoachOutcomesUpdatePage from "./pages/CoachOutcomesUpdatePage";
import NilSpendUpdatePage from "./pages/NilSpendUpdatePage";
import InjuriesUpdatePage from "./pages/InjuriesUpdatePage";
import DynastyRewiredSyncPage from "./pages/DynastyRewiredSyncPage";
import SchedulingPage from "./pages/SchedulingPage";
import SchedulingTeamPage from "./pages/SchedulingTeamPage";
import ScheduleLinksPage from "./pages/ScheduleLinksPage";
import CoachSchedulePage from "./pages/CoachSchedulePage";
import RecruitingUpdatePage from "./pages/RecruitingUpdatePage";
import RecruitmentTrailUpdatePage from "./pages/RecruitmentTrailUpdatePage";
import SeasonRecruitsPage from "./pages/SeasonRecruitsPage";
import SignedRecruitOverallsPage from "./pages/SignedRecruitOverallsPage";
import SeasonCoachesPage from "./pages/SeasonCoachesPage";
import TeamAttributesPage from "./pages/TeamAttributesPage";
import TeamRatingsPage from "./pages/TeamRatingsPage";
import BowlProjectionsUpdatePage from "./pages/BowlProjectionsUpdatePage";
import AwardWinnersPage from "./pages/AwardWinnersPage";
import RivalsPage from "./pages/RivalsPage";
import WatchPage from "./pages/WatchPage";
import PortalPreviewUpdatePage from "./pages/PortalPreviewUpdatePage";

function App() {
  return (
    <Layout>
      <Routes>
        <Route path="/" element={<LandingPage />} />
        <Route path="/auth/login" element={<LoginPage />} />
        <Route path="/auth/signup" element={<SignupPage />} />
        <Route path="/teams/new" element={<TeamCreatePage />} />
        <Route path="/teams" element={<TeamsPage />} />
        <Route path="/teams/:id/setup" element={<TeamSetupPage />} />
        <Route path="/teams/:id/batch-update" element={<RosterBatchUpdatePage />} />
        <Route path="/teams/:id/graduates" element={<GraduatesPage />} />
        <Route path="/teams/:id/squads/:squadId" element={<SquadBoardPage />} />
        <Route path="/dynasty" element={<DynastyDashboardPage />} />
        <Route path="/dynasty/:dynastyId" element={<DynastyShowPage />} />
        <Route path="/dynasty/:dynastyId/seasons/:seasonId" element={<DynastyShowPage />} />
        <Route path="/dynasty/:dynastyId/seasons/:seasonId/team-ratings" element={<TeamRatingsPage />} />
        <Route path="/dynasty/:dynastyId/seasons/:seasonId/standings" element={<ConferenceStandingsPage />} />
        <Route path="/dynasty/:dynastyId/seasons/:seasonId/weeks/:weekNumber/rankings" element={<Top25Page />} />
        <Route path="/dynasty/:dynastyId/seasons/:seasonId/top25-ceiling" element={<Top25CeilingPage />} />
        <Route path="/dynasty/:dynastyId/seasons/:seasonId/all-americans" element={<AllAmericansPage />} />
        <Route
          path="/dynasty/:dynastyId/seasons/:seasonId/college_seasons/:collegeSeasonId/roster"
          element={<RosterPage />}
        />
        <Route
          path="/dynasty/:dynastyId/seasons/:seasonId/college_seasons/:collegeSeasonId/signing-class"
          element={<SigningClassPage />}
        />
        <Route path="/dynasty/:dynastyId/seasons/:seasonId/players" element={<SeasonPlayersPage />} />
        <Route path="/dynasty/:dynastyId/seasons/:seasonId/recruits" element={<SeasonRecruitsPage />} />
        <Route path="/dynasty/:dynastyId/rivals" element={<RivalsPage />} />
        <Route path="/dynasty/:dynastyId/watch" element={<WatchPage />} />
        <Route path="/dynasty/:dynastyId/player-stats" element={<PlayerStatsPage />} />
        <Route path="/dynasty/:dynastyId/seasons/:seasonId/weeks/:weekNumber/games" element={<WeekResultsPage />} />
        <Route path="/dynasty/export" element={<ExportPage />} />
        <Route path="/dynasty/games/:gameId" element={<GameUpdatePage />} />
        <Route path="/dynasty/updates" element={<DynastyUpdatesPage />} />
        <Route path="/dynasty/updates/dynasty-rewired" element={<DynastyRewiredSyncPage />} />
        <Route path="/dynasty/updates/top25" element={<Top25UpdatePage />} />
        <Route path="/dynasty/updates/schedule" element={<ScheduleUpdatePage />} />
        <Route path="/dynasty/updates/all-americans" element={<AllAmericansUpdatePage />} />
        <Route path="/dynasty/updates/heisman" element={<HeismanUpdatePage />} />
        <Route path="/dynasty/updates/players-of-the-week" element={<PlayersOfTheWeekUpdatePage />} />
        <Route path="/dynasty/updates/nil-spend" element={<NilSpendUpdatePage />} />
        <Route path="/dynasty/updates/injuries" element={<InjuriesUpdatePage />} />
        <Route path="/dynasty/updates/scheduling" element={<SchedulingPage />} />
        <Route path="/dynasty/updates/scheduling/links" element={<ScheduleLinksPage />} />
        <Route path="/schedule/:token" element={<CoachSchedulePage />} />
        <Route path="/dynasty/updates/scheduling/:collegeSeasonId" element={<SchedulingTeamPage />} />
        <Route path="/dynasty/updates/recruiting" element={<RecruitingUpdatePage />} />
        <Route path="/dynasty/updates/recruitment-trail" element={<RecruitmentTrailUpdatePage />} />
        <Route path="/dynasty/updates/recruit-overalls" element={<SignedRecruitOverallsPage />} />
        <Route path="/dynasty/updates/portal-preview" element={<PortalPreviewUpdatePage />} />
        <Route path="/dynasty/updates/mark-transfers" element={<MarkTransfersUpdatePage />} />
        <Route path="/dynasty/updates/season/coaches" element={<SeasonCoachesPage />} />
        <Route path="/dynasty/updates/coach-info" element={<CoachInfoUpdatePage />} />
        <Route path="/dynasty/updates/coach-outcomes" element={<CoachOutcomesUpdatePage />} />
        <Route path="/dynasty/updates/team-attributes" element={<TeamAttributesPage />} />
        <Route path="/dynasty/updates/bowl-projections" element={<BowlProjectionsUpdatePage />} />
        <Route path="/dynasty/updates/award-winners" element={<AwardWinnersPage />} />
      </Routes>
    </Layout>
  );
}

export default App;
