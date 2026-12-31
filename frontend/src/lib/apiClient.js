import axios from "axios";
import { keysToCamel, keysToSnake } from "./case";

export const API_BASE_URL = import.meta.env.VITE_API_URL || "http://localhost:3001";

const api = axios.create({
  baseURL: API_BASE_URL,
  headers: {
    "Content-Type": "application/json",
  },
});

const setToken = (token) => {
  if (token) {
    localStorage.setItem("jwt", token);
    window.dispatchEvent(new Event("storage"));
  }
};

const clearToken = () => {
  localStorage.removeItem("jwt");
  window.dispatchEvent(new Event("storage"));
};

api.interceptors.request.use((config) => {
  const token = localStorage.getItem("jwt");
  if (token) {
    config.headers.Authorization = `Bearer ${token}`;
  }
  if (config.data && !(config.data instanceof FormData)) {
    config.data = keysToSnake(config.data);
  }
  return config;
});

api.interceptors.response.use(
  (response) => {
    if (response.data) {
      response.data = keysToCamel(response.data);
    }
    const authHeader = response.headers.authorization;
    if (authHeader?.startsWith("Bearer ")) {
      setToken(authHeader.replace("Bearer ", ""));
    }
    return response;
  },
  (error) => {
    const status = error.response?.status;
    if (status === 401 || status === 403) {
      clearToken();
    }
    const message = error.response?.data?.error || error.message || "Request failed";
    return Promise.reject(new Error(message));
  },
);

export const fetchFlags = () => api.get("/api/v1/flags").then((r) => r.data);

export const fetchTeams = () => api.get("/api/v1/teams").then((r) => r.data);

export const fetchTeam = (id) => api.get(`/api/v1/teams/${id}`).then((r) => r.data);

export const fetchSquadBoards = (teamId, squadId) =>
  api.get(`/api/v1/teams/${teamId}/position_boards`, { params: { squad_id: squadId } }).then((r) => r.data);

export const createTeam = (payload) => api.post("/api/v1/teams", { team: payload }).then((r) => r.data);

export const updateTeam = (teamId, payload) =>
  api.put(`/api/v1/teams/${teamId}`, { team: payload }).then((r) => r.data);

// The user's dynasties with the schools coached in each, for linking a team to one.
export const fetchDynastyOptions = () => api.get("/api/v1/teams/dynasty_options").then((r) => r.data);

// The team's dynasty link plus a preview of each sync action (updates / missing / recruits / seniors).
export const fetchDynastySync = (teamId) => api.get(`/api/v1/teams/${teamId}/dynasty_sync`).then((r) => r.data);

// Applies one sync action for the previewed rows kept (keys); resolves with a fresh preview plus `applied`.
export const applyDynastySync = (teamId, kind, keys) =>
  api.post(`/api/v1/teams/${teamId}/apply_dynasty_sync`, { kind, keys }).then((r) => r.data);

// Recruits the team's school looks to be recruiting who aren't on the team yet, and targets who committed elsewhere.
export const fetchRecruitSuggestions = (teamId) => api.get(`/api/v1/teams/${teamId}/recruit_suggestions`).then((r) => r.data);

// recruits: [{ prospectKey, positionBoardId }]; resolves with the fresh suggestions plus `added`.
export const addRecruitSuggestions = (teamId, recruits) =>
  api.post(`/api/v1/teams/${teamId}/add_recruit_suggestions`, { recruits }).then((r) => r.data);

export const dismissRecruitSuggestion = (teamId, prospectKey, dismissed = true) =>
  api.post(`/api/v1/teams/${teamId}/dismiss_recruit_suggestion`, { prospectKey, dismissed }).then((r) => r.data);

export const importRoster = (teamId, payload) =>
  api.post(`/api/v1/teams/${teamId}/import_roster`, payload).then((r) => r.data);

export const fetchColleges = () => api.get("/api/v1/colleges").then((r) => r.data);

export const analyzeRosterUpdate = (teamId, files) => {
  const formData = new FormData();
  files.forEach((file) => formData.append("images[]", file));
  return api
    .post(`/api/v1/teams/${teamId}/analyze_roster_update`, formData, {
      headers: { "Content-Type": "multipart/form-data" },
    })
    .then((r) => r.data);
};

// Local-only alternative to analyzeRosterUpdate: Rails OCRs a screen recording of the roster (no AI API) in the
// background and resolves with the same { rows, boards, existingPlayers } shape (plus a summary).
export const analyzeRosterUpdateVideo = (teamId, file, { onProgress, isCancelled } = {}) => {
  const formData = new FormData();
  formData.append("video", file);
  const base = `/api/v1/teams/${teamId}`;
  return api
    .post(`${base}/start_roster_video`, formData, { headers: { "Content-Type": "multipart/form-data" } })
    .then((r) =>
      pollAnalysis(`${base}/roster_video_status`, r.data.token, {
        onProgress,
        isCancelled,
        timeoutMs: ROSTER_VIDEO_POLL_TIMEOUT_MS,
      }),
    );
};

export const commitRosterUpdate = (teamId, payload) =>
  api.post(`/api/v1/teams/${teamId}/commit_roster_update`, payload).then((r) => r.data);

export const createPositionBoard = (teamId, payload) =>
  api.post(`/api/v1/teams/${teamId}/position_boards`, { position_board: payload }).then((r) => r.data);

export const updatePositionBoard = (teamId, id, payload) =>
  api.put(`/api/v1/teams/${teamId}/position_boards/${id}`, { position_board: payload }).then((r) => r.data);

export const deletePositionBoard = (teamId, id) =>
  api.delete(`/api/v1/teams/${teamId}/position_boards/${id}`).then((r) => r.data);

export const fetchPlayers = (teamId, params = {}) =>
  api.get(`/api/v1/teams/${teamId}/players`, { params }).then((r) => r.data);

export const createPlayer = (teamId, payload) =>
  api.post(`/api/v1/teams/${teamId}/players`, { player: payload }).then((r) => r.data);

export const updatePlayer = (teamId, id, payload) =>
  api.put(`/api/v1/teams/${teamId}/players/${id}`, { player: payload }).then((r) => r.data);

export const deletePlayer = (teamId, id) =>
  api.delete(`/api/v1/teams/${teamId}/players/${id}`).then((r) => r.data);

export const createRosterSlot = (positionBoardId, payload) =>
  api.post(`/api/v1/position_boards/${positionBoardId}/roster_slots`, { roster_slot: payload }).then((r) => r.data);

export const updateRosterSlot = (positionBoardId, id, payload) =>
  api.put(`/api/v1/position_boards/${positionBoardId}/roster_slots/${id}`, { roster_slot: payload }).then((r) => r.data);

export const deleteRosterSlot = (positionBoardId, id) =>
  api.delete(`/api/v1/position_boards/${positionBoardId}/roster_slots/${id}`).then((r) => r.data);

export const createInjury = (studentSeasonId, payload) =>
  api.post(`/api/v1/student_seasons/${studentSeasonId}/injuries`, { injury: payload }).then((r) => r.data);

export const updateInjury = (studentSeasonId, id, payload) =>
  api.put(`/api/v1/student_seasons/${studentSeasonId}/injuries/${id}`, { injury: payload }).then((r) => r.data);

export const deleteInjury = (studentSeasonId, id) =>
  api.delete(`/api/v1/student_seasons/${studentSeasonId}/injuries/${id}`).then((r) => r.data);

export const fetchDynasties = () => api.get("/api/v1/dynasties").then((r) => r.data);

export const fetchDynastyPortal = (dynastyId) => api.get(`/api/v1/dynasties/${dynastyId}`).then((r) => r.data);

export const fetchDynastyDashboard = (dynastyId, seasonId) =>
  api.get(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/dashboard`).then((r) => r.data);

export const fetchDynastyMembers = (dynastyId, seasonId) =>
  api.get(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/members`).then((r) => r.data);

export const fetchPollPredictor = (dynastyId, seasonId) =>
  api.get(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/poll_predictor`).then((r) => r.data);

export const fetchStandings = (dynastyId, seasonId) =>
  api.get(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/standings`).then((r) => r.data);

export const fetchTeamAttributes = (dynastyId, seasonId) =>
  api.get(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/team_attributes`).then((r) => r.data);

export const fetchTeamRatings = (dynastyId, seasonId) =>
  api.get(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/team_ratings`).then((r) => r.data);

export const calculateTeamRatings = (dynastyId, seasonId) =>
  api.post(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/calculate_team_ratings`).then((r) => r.data);

export const updateCoach = (id, payload) =>
  api.put(`/api/v1/coaches/${id}`, { coach: payload }).then((r) => r.data);

export const assignOffseasonCoach = (dynastyId, seasonId, coachId, collegeId) =>
  api
    .post(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/assign_offseason_coach`, { coachId, collegeId })
    .then((r) => r.data);

export const fetchCoachInfo = (dynastyId, seasonId) =>
  api.get(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/coach_info`).then((r) => r.data);

export const updateCollegeSeasonAttributes = (id, payload) =>
  api.put(`/api/v1/college_seasons/${id}`, { collegeSeason: payload }).then((r) => r.data);

export const fetchRankings = (dynastyId, seasonId, weekNumber) =>
  api.get(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/weeks/${weekNumber}/rankings`).then((r) => r.data);

export const fetchAllAmericans = (dynastyId, seasonId) =>
  api.get(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/all_americans`).then((r) => r.data);

export const fetchRoster = (dynastyId, seasonId, collegeSeasonId) =>
  api
    .get(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/college_seasons/${collegeSeasonId}/roster`)
    .then((r) => r.data);

export const fetchTeamSchedule = (dynastyId, seasonId, collegeSeasonId) =>
  api
    .get(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/college_seasons/${collegeSeasonId}/schedule`)
    .then((r) => r.data);

export const fetchSigningClass = (dynastyId, seasonId, collegeSeasonId) =>
  api
    .get(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/college_seasons/${collegeSeasonId}/signing_class`)
    .then((r) => r.data);

export const fetchDynastyVideos = (dynastyId) =>
  api.get(`/api/v1/dynasties/${dynastyId}/videos`).then((r) => r.data);

export const fetchRivals = (dynastyId) => api.get(`/api/v1/dynasties/${dynastyId}/rivals`).then((r) => r.data);

export const fetchDynastyTeams = (dynastyId) =>
  api.get(`/api/v1/dynasties/${dynastyId}/teams`).then((r) => r.data);

export const fetchSeasonStudentSeasons = (dynastyId, seasonId) =>
  api.get(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/student_seasons`).then((r) => r.data);

const playerStatsParams = (scope) => {
  if (scope.type === "conference") return { scope: "conference", conference: scope.conference };
  if (scope.type === "national") return { scope: "national" };
  if (scope.type === "coached") return { scope: "coached" };
  return { college_id: scope.collegeId };
};

export const fetchPlayerStats = (dynastyId, scope) =>
  api.get(`/api/v1/dynasties/${dynastyId}/player_stats`, { params: playerStatsParams(scope) }).then((r) => r.data);

export const updateStudentSeason = (id, payload) =>
  api.put(`/api/v1/student_seasons/${id}`, { studentSeason: payload }).then((r) => r.data);

export const analyzeRosterImport = (dynastyId, seasonId, collegeSeasonId, players) =>
  api
    .post(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/analyze_roster_import`, { collegeSeasonId, players })
    .then((r) => r.data);

// Local-only: Rails runs tools/roster_video over a screen recording of the roster
// screen (OCR, no AI API) in the background. Resolves with { players, summary }.
const ROSTER_VIDEO_POLL_TIMEOUT_MS = 15 * 60 * 1000; // queued jobs can wait behind other tabs
export const analyzeRosterVideo = (dynastyId, seasonId, file, { onProgress, isCancelled } = {}) => {
  const formData = new FormData();
  formData.append("video", file);
  const base = `/api/v1/dynasties/${dynastyId}/seasons/${seasonId}`;
  return api
    .post(`${base}/start_roster_video`, formData, { headers: { "Content-Type": "multipart/form-data" } })
    .then((r) =>
      pollAnalysis(`${base}/roster_video_status`, r.data.token, {
        onProgress,
        isCancelled,
        timeoutMs: ROSTER_VIDEO_POLL_TIMEOUT_MS,
      }),
    );
};

// Local-only: Rails runs tools/transfer_video over a recording of the "players leaving" screen (OCR, no AI API)
// and matches the Transfer rows to this season's rosters. Resolves with { rows, summary }; nothing is saved yet.
export const analyzeTransferVideo = (dynastyId, seasonId, file, { onProgress, isCancelled } = {}) => {
  const formData = new FormData();
  formData.append("video", file);
  const base = `/api/v1/dynasties/${dynastyId}/seasons/${seasonId}`;
  return api
    .post(`${base}/start_transfer_video`, formData, { headers: { "Content-Type": "multipart/form-data" } })
    .then((r) =>
      pollAnalysis(`${base}/transfer_video_status`, r.data.token, {
        onProgress,
        isCancelled,
        timeoutMs: ROSTER_VIDEO_POLL_TIMEOUT_MS,
      }),
    );
};

// rows: [{ studentSeasonId, name, overall, speed, ... }]; flags each in_portal and updates the ratings given.
export const commitTransfers = (dynastyId, seasonId, rows, clearFirst = false) =>
  api
    .post(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/commit_transfers`, { rows, clearFirst })
    .then((r) => r.data);

// The Team Builder CSV built from the roster imported from Dynasty Rewired: { csv, filename, playerCount, skipped,
// problems }. problems are roster rules the importer would refuse the file over (too few players at a position).
export const fetchTeamBuilderCsv = (dynastyId, seasonId, collegeSeasonId) =>
  api
    .get(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/team_builder_csv`, {
      params: { college_season_id: collegeSeasonId },
    })
    .then((r) => r.data);

// Local-only: Rails runs tools/team_builder_csv over a recording of the team's full roster table and resolves with
// { csv, filename, playerCount, flagged, summary } -- a Team Builder Unleashed CSV; nothing is saved to the dynasty.
const TEAM_BUILDER_EXPORT_POLL_TIMEOUT_MS = 30 * 60 * 1000; // a run takes a few minutes, longer if another is queued
export const exportTeamBuilderCsv = (dynastyId, seasonId, collegeSeasonId, file, { onProgress, isCancelled } = {}) => {
  const formData = new FormData();
  formData.append("video", file);
  formData.append("college_season_id", collegeSeasonId);
  const base = `/api/v1/dynasties/${dynastyId}/seasons/${seasonId}`;
  return api
    .post(`${base}/start_team_builder_export`, formData, { headers: { "Content-Type": "multipart/form-data" } })
    .then((r) =>
      pollAnalysis(`${base}/team_builder_export_status`, r.data.token, {
        onProgress,
        isCancelled,
        timeoutMs: TEAM_BUILDER_EXPORT_POLL_TIMEOUT_MS,
      }),
    );
};

export const commitRosterImport = (dynastyId, seasonId, collegeSeasonId, players) =>
  api
    .post(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/commit_roster_import`, { collegeSeasonId, players })
    .then((r) => r.data);

export const searchPreviousStudents = (dynastyId, seasonId, collegeSeasonId, q) =>
  api
    .get(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/search_previous_students`, {
      params: { college_season_id: collegeSeasonId, q },
    })
    .then((r) => r.data);

export const fetchWeekGames = (dynastyId, seasonId, weekNumber) =>
  api.get(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/weeks/${weekNumber}/games`).then((r) => r.data);

// A podcast episode (Export page), addressed by slug: "week-11" (recap Week 11, preview Week 12) or a season-long
// show such as "win_totals".
// Each step runs in the background on the server; poll fetchPodcastEpisode for progress.
const podcastEpisodeBase = (dynastyId, seasonId, slug) =>
  `/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/podcast_episodes/${slug}`;

export const fetchPodcastEpisode = (dynastyId, seasonId, slug) =>
  api.get(podcastEpisodeBase(dynastyId, seasonId, slug)).then((r) => r.data);

// step: "make" | "build_sources" | "prepare" | "produce" | "publish" | "regenerate_art"
export const startPodcastStep = (dynastyId, seasonId, slug, step, body = {}) =>
  api.post(`${podcastEpisodeBase(dynastyId, seasonId, slug)}/${step}`, body).then((r) => r.data);

// Ends the running step; finished work is kept. Refused while publishing.
export const stopPodcastStep = (dynastyId, seasonId, slug) =>
  api.post(`${podcastEpisodeBase(dynastyId, seasonId, slug)}/stop`).then((r) => r.data);

export const fetchPodcastScript = (dynastyId, seasonId, slug) =>
  api.get(`${podcastEpisodeBase(dynastyId, seasonId, slug)}/script`).then((r) => r.data.script);

// The markdown documents the script is written from (recap, preview, league history, ...): [{ file, label, markdown }].
export const fetchPodcastSources = (dynastyId, seasonId, slug) =>
  api.get(`${podcastEpisodeBase(dynastyId, seasonId, slug)}/sources`).then((r) => r.data.sources);

// The "before you record" checklist: when the show is made and whether the data it reads has been uploaded yet.
export const fetchPodcastReadiness = (dynastyId, seasonId, slug) =>
  api.get(`${podcastEpisodeBase(dynastyId, seasonId, slug)}/readiness`).then((r) => r.data);

export const savePodcastScript = (dynastyId, seasonId, slug, script) =>
  api.patch(`${podcastEpisodeBase(dynastyId, seasonId, slug)}/script`, { script }).then((r) => r.data);

// Uses (applied: true) or undoes one fact-check fix in the reviewed script. issue is its index in factCheck.issues.
export const setPodcastFactCheckFix = (dynastyId, seasonId, slug, issue, applied) =>
  api.patch(`${podcastEpisodeBase(dynastyId, seasonId, slug)}/fact_check/${issue}`, { applied }).then((r) => r.data);

// The cover art and audio are binary and need the auth header, so they come down as blobs for <img>/<audio>.
// file: "art" | "audio". The caller revokes the returned object URL.
export const fetchPodcastFileUrl = async (dynastyId, seasonId, slug, file) => {
  const response = await fetch(`${API_BASE_URL}${podcastEpisodeBase(dynastyId, seasonId, slug)}/${file}`, {
    headers: { Authorization: `Bearer ${localStorage.getItem("jwt")}` },
  });
  if (!response.ok) throw new Error(`Couldn't load the ${file} (${response.status})`);
  return URL.createObjectURL(await response.blob());
};

export const fetchSeason = (dynastyId, seasonId) =>
  api.get(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}`).then((r) => r.data);

export const createSeason = (dynastyId, payload) =>
  api.post(`/api/v1/dynasties/${dynastyId}/seasons`, { season: payload }).then((r) => r.data);

export const deleteSeason = (dynastyId, seasonId) =>
  api.delete(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}`).then((r) => r.data);

export const analyzeSchedule = (dynastyId, seasonId, files) => {
  const formData = new FormData();
  files.forEach((file) => formData.append("images[]", file));
  const statusPath = `/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/analyze_schedule_status`;
  return api
    .post(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/analyze_schedule`, formData, {
      headers: { "Content-Type": "multipart/form-data" },
    })
    .then((r) => pollAnalysis(statusPath, r.data.token));
};

// Local-only recording of the weekly schedule from PS Remote Play (backend ScheduleCapture::Session).
// => { running, dir, screens: [file names] }
export const startScheduleCapture = (dynastyId, seasonId) =>
  api.post(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/capture_schedule_start`).then((r) => r.data);

export const fetchScheduleCaptureStatus = (dynastyId, seasonId) =>
  api.get(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/capture_schedule_status`).then((r) => r.data);

// Stops the watcher and starts reading what it saved => { token, screens }; pass the token to collectScheduleCapture.
export const stopScheduleCapture = (dynastyId, seasonId) =>
  api.post(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/capture_schedule_stop`).then((r) => r.data);

// Resolves with the same analysis analyzeSchedule does, plus `warnings` (rows the reader couldn't settle).
export const collectScheduleCapture = (dynastyId, seasonId, token) =>
  pollAnalysis(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/analyze_schedule_status`, token, { timeoutMs: 10 * 60 * 1000 });

// The same local-only recording for the Top 25 poll (backend Top25Capture::Session). The analysis resolves to
// { rows, colleges, warnings } for the Top 25 review screen.
export const startTop25Capture = (dynastyId, seasonId) =>
  api.post(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/capture_top25_start`).then((r) => r.data);

export const fetchTop25CaptureStatus = (dynastyId, seasonId) =>
  api.get(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/capture_top25_status`).then((r) => r.data);

export const stopTop25Capture = (dynastyId, seasonId) =>
  api.post(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/capture_top25_stop`).then((r) => r.data);

export const collectTop25Capture = collectScheduleCapture;

export const commitSchedule = (dynastyId, seasonId, weekId, rows) =>
  api
    .post(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/commit_schedule`, { weekId, rows })
    .then((r) => r.data);

export const fetchBowlProjections = (weekId) =>
  api.get(`/api/v1/weeks/${weekId}/bowl_projections`).then((r) => r.data);

export const createBowlProjection = (weekId, payload) =>
  api.post(`/api/v1/weeks/${weekId}/bowl_projections`, { bowl_projection: payload }).then((r) => r.data);

export const updateBowlProjection = (weekId, id, payload) =>
  api.put(`/api/v1/weeks/${weekId}/bowl_projections/${id}`, { bowl_projection: payload }).then((r) => r.data);

export const deleteBowlProjection = (weekId, id) =>
  api.delete(`/api/v1/weeks/${weekId}/bowl_projections/${id}`).then((r) => r.data);

export const analyzeBowlProjections = (weekId, files) => {
  const formData = new FormData();
  files.forEach((file) => formData.append("images[]", file));
  return api
    .post(`/api/v1/weeks/${weekId}/analyze_bowl_projections`, formData, {
      headers: { "Content-Type": "multipart/form-data" },
    })
    .then((r) => r.data);
};

export const commitBowlProjections = (weekId, rows) =>
  api.post(`/api/v1/weeks/${weekId}/commit_bowl_projections`, { rows }).then((r) => r.data);

export const analyzeAllAmericans = (dynastyId, seasonId, files) => {
  const formData = new FormData();
  files.forEach((file) => formData.append("images[]", file));
  return api
    .post(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/analyze_all_americans`, formData, {
      headers: { "Content-Type": "multipart/form-data" },
    })
    .then((r) => r.data);
};

export const commitAllAmericans = (dynastyId, seasonId, groups) =>
  api
    .post(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/commit_all_americans`, { groups })
    .then((r) => r.data);

export const analyzePlayersOfTheWeek = (dynastyId, seasonId, files) => {
  const formData = new FormData();
  files.forEach((file) => formData.append("images[]", file));
  return api
    .post(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/analyze_players_of_the_week`, formData, {
      headers: { "Content-Type": "multipart/form-data" },
    })
    .then((r) => r.data);
};

export const commitPlayersOfTheWeek = (dynastyId, seasonId, groups) =>
  api
    .post(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/commit_players_of_the_week`, { groups })
    .then((r) => r.data);

export const analyzeNilSpend = (dynastyId, seasonId, files) => {
  const formData = new FormData();
  files.forEach((file) => formData.append("images[]", file));
  return api
    .post(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/analyze_nil_spend`, formData, {
      headers: { "Content-Type": "multipart/form-data" },
    })
    .then((r) => r.data);
};

export const commitNilSpend = (dynastyId, seasonId, rows) =>
  api
    .post(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/commit_nil_spend`, { rows })
    .then((r) => r.data);

export const analyzeInjuries = (dynastyId, seasonId, files) => {
  const formData = new FormData();
  files.forEach((file) => formData.append("images[]", file));
  return api
    .post(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/analyze_injuries`, formData, {
      headers: { "Content-Type": "multipart/form-data" },
    })
    .then((r) => r.data);
};

export const commitInjuries = (dynastyId, seasonId, rows) =>
  api
    .post(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/commit_injuries`, { rows })
    .then((r) => r.data);

export const analyzeRecruiting = (dynastyId, seasonId, files) => {
  const formData = new FormData();
  files.forEach((file) => formData.append("images[]", file));
  return api
    .post(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/analyze_recruiting`, formData, {
      headers: { "Content-Type": "multipart/form-data" },
    })
    .then((r) => r.data);
};

export const commitRecruiting = (dynastyId, seasonId, rows) =>
  api
    .post(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/commit_recruiting`, { rows })
    .then((r) => r.data);

export const analyzeRecruitmentTrail = (dynastyId, seasonId, files) => {
  const formData = new FormData();
  files.forEach((file) => formData.append("images[]", file));
  return api
    .post(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/analyze_recruitment_trail`, formData, {
      headers: { "Content-Type": "multipart/form-data" },
    })
    .then((r) => r.data);
};

export const commitRecruitmentTrail = (dynastyId, seasonId, collegeId, weekNumber, rows) =>
  api
    .post(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/commit_recruitment_trail`, {
      collegeId,
      weekNumber,
      rows,
    })
    .then((r) => r.data);

export const fetchSignedRecruitOveralls = (dynastyId, seasonId) =>
  api.get(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/signed_recruit_overalls`).then((r) => r.data);

export const commitSignedRecruitOveralls = (dynastyId, seasonId, rows) =>
  api
    .post(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/commit_signed_recruit_overalls`, { rows })
    .then((r) => r.data);

export const analyzePortalPreview = (dynastyId, seasonId, files) => {
  const formData = new FormData();
  files.forEach((file) => formData.append("images[]", file));
  return api
    .post(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/analyze_portal_preview`, formData, {
      headers: { "Content-Type": "multipart/form-data" },
    })
    .then((r) => r.data);
};

export const commitPortalPreview = (dynastyId, seasonId, collegeId, rows, removedIds = []) =>
  api
    .post(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/commit_portal_preview`, { collegeId, rows, removedIds })
    .then((r) => r.data);

export const fetchPortalStatuses = (dynastyId, seasonId, collegeId) =>
  api
    .get(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/portal_statuses`, { params: { college_id: collegeId } })
    .then((r) => r.data);

export const fetchOffseasonTeams = (dynastyId, seasonId) =>
  api.get(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/offseason_teams`).then((r) => r.data);

export const fetchGame = (id) => api.get(`/api/v1/games/${id}`).then((r) => r.data);

// attributes: { homeCollegeId, awayCollegeId, bowlName, cfpRound } — any subset.
export const updateGame = (id, attributes) => api.patch(`/api/v1/games/${id}`, { game: attributes }).then((r) => r.data);

// Some AI extractions run long enough (many sequential Claude calls) that
// the backend runs them as a background job instead of inline — see
// GameAnalysisJob / ScheduleAnalysisJob. Those endpoints return a token
// right away; this polls the matching *_status endpoint until the job
// finishes, so callers still just get back a Promise<analysis> exactly
// like when these were synchronous.
const ANALYSIS_POLL_INTERVAL_MS = 1500;
const ANALYSIS_POLL_TIMEOUT_MS = 5 * 60 * 1000;

const pollAnalysis = async (statusPath, token, { onProgress, timeoutMs = ANALYSIS_POLL_TIMEOUT_MS, isCancelled } = {}) => {
  const startedAt = Date.now();
  // eslint-disable-next-line no-constant-condition
  while (true) {
    const { data } = await api.get(statusPath, { params: { token } });
    if (data.status === "completed") return data.analysis;
    if (data.status === "failed") throw new Error(data.error || "AI extraction failed");
    if (isCancelled?.()) throw new Error("Cancelled");
    if (onProgress) onProgress(data.progress);
    if (Date.now() - startedAt > timeoutMs) {
      throw new Error("Analysis is taking longer than expected — try again in a bit.");
    }
    await new Promise((resolve) => setTimeout(resolve, ANALYSIS_POLL_INTERVAL_MS));
  }
};

export const analyzeGameStats = (id, buckets) => {
  const formData = new FormData();
  buckets.boxScore.forEach((file) => formData.append("box_score_images[]", file));
  buckets.home.forEach((file) => formData.append("home_images[]", file));
  buckets.away.forEach((file) => formData.append("away_images[]", file));
  return api
    .post(`/api/v1/games/${id}/analyze`, formData, { headers: { "Content-Type": "multipart/form-data" } })
    .then((r) => pollAnalysis(`/api/v1/games/${id}/analyze_status`, r.data.token));
};

// section is "boxScore" | "home" | "away" — re-runs extraction on that
// section's already-attached screenshots instead of requiring a re-upload.
export const reanalyzeGameStats = (id, section) =>
  api
    .post(`/api/v1/games/${id}/reanalyze`, { section: section === "boxScore" ? "box_score" : section })
    .then((r) => pollAnalysis(`/api/v1/games/${id}/analyze_status`, r.data.token));

export const analyzeGameNarrative = (id, { collegeStats, playerStats, additionalContext }) =>
  api.post(`/api/v1/games/${id}/analyze_narrative`, { analysis: { collegeStats, playerStats, additionalContext } }).then((r) => r.data);

// Scoring summary read from a stream recording (backend GameScoring::Recordings). The list is local-only.
// => { recordings: [{ id, channel, teams, plays, verified, finalScore }] }
export const fetchScoringRecordings = (id) => api.get(`/api/v1/games/${id}/scoring_recordings`).then((r) => r.data);

// => { scoringSummary: { source, verified, home, away, plays: [{ time, quarter, clock, team, kind, points, extra, homeScore, awayScore }],
//      turnovers: [{ time, quarter, clock, team, kind: "Turnover" | "Fumble", lost, homeScore, awayScore }] } }
export const attachScoringSummary = (id, recording) => api.post(`/api/v1/games/${id}/attach_scoring_summary`, { recording }).then((r) => r.data);

// Local-only: this game's recording on its way to YouTube
// => { channels, current, publishing, checkingTwitch, recordings: [{ id, channel, minutes, state, finalScore }], stages: [{ key, label, status, detail }] }
export const fetchVideoPipeline = (id) => api.get(`/api/v1/games/${id}/pipeline_status`).then((r) => r.data);

// Local-only: look for newly finished streams on Twitch now (and download them); same response as fetchVideoPipeline
export const checkForStream = (id) => api.post(`/api/v1/games/${id}/check_stream`).then((r) => r.data);

// Local-only inbox of scouted stream recordings not attached to a game yet, each with the game it probably is
// => { recordings: [{ id, channel, startedAt, teams, plays, finalScore, suggestion: { gameId, label } | null, openGames: [{ gameId, label }] }] }
export const fetchRecordingInbox = (dynastyId) => api.get(`/api/v1/dynasties/${dynastyId}/recordings`).then((r) => r.data);

export const dismissRecording = (dynastyId, recording) => api.post(`/api/v1/dynasties/${dynastyId}/recordings/dismiss`, { recording });

export const detachScoringSummary = (id) => api.delete(`/api/v1/games/${id}/detach_scoring_summary`);

// Local-only capture from PS Remote Play (backend GameCapture::Session): the
// backend runs tools/capture/watch.py while you navigate the game with a controller.
export const startGameCapture = (id) => api.post(`/api/v1/games/${id}/capture_start`).then((r) => r.data);

// => { running, screens: [{ file, kind, team, category, hscroll }], unpaired: [{ file, team, hscroll }] }
export const fetchGameCaptureStatus = (id) => api.get(`/api/v1/games/${id}/capture_status`).then((r) => r.data);

export const setGameCaptureMuted = (id, muted) => api.post(`/api/v1/games/${id}/capture_mute`, { muted }).then((r) => r.data);

export const cancelGameCapture = (id) => api.post(`/api/v1/games/${id}/capture_cancel`);

// Stops the watcher, then resolves with the analysis like analyzeGameStats
// does, plus `unassigned` (captured screens that couldn't be tied to a team).
// A full analysis is ~14 sequential AI calls and can take well over the default 5 minutes
// when the API is slow, so wait up to 15 (the result is kept server-side for 15).
const GAME_ANALYSIS_TIMEOUT_MS = 15 * 60 * 1000;

export const finishGameCapture = (id, { onProgress } = {}) =>
  api.post(`/api/v1/games/${id}/capture_finish`).then(async (r) => {
    const analysis = await pollAnalysis(`/api/v1/games/${id}/analyze_status`, r.data.token, { onProgress, timeoutMs: GAME_ANALYSIS_TIMEOUT_MS });
    return { analysis, unassigned: r.data.unassigned, unpaired: r.data.unpaired, partialRows: r.data.partialRows };
  });

// Collects the result of an analysis already under way (the status endpoint reports its token), for a
// page that was reloaded or gave up waiting. Same shape as finishGameCapture.
export const resumeGameAnalysis = async (id, { token, unassigned, unpaired, partialRows }) => ({
  analysis: await pollAnalysis(`/api/v1/games/${id}/analyze_status`, token, { timeoutMs: GAME_ANALYSIS_TIMEOUT_MS }),
  unassigned,
  unpaired,
  partialRows,
});

export const commitGameStats = (id, analysis) =>
  api.post(`/api/v1/games/${id}/commit`, { analysis }).then((r) => r.data);

export const analyzeTop25Rankings = (weekId, files) => {
  const formData = new FormData();
  files.forEach((file) => formData.append("images[]", file));
  return api
    .post(`/api/v1/weeks/${weekId}/analyze_top_25_rankings`, formData, {
      headers: { "Content-Type": "multipart/form-data" },
    })
    .then((r) => r.data);
};

export const commitTop25Rankings = (weekId, rows) =>
  api.post(`/api/v1/weeks/${weekId}/commit_top_25_rankings`, { rows }).then((r) => r.data);

export const analyzeHeismanCandidates = (weekId, files) => {
  const formData = new FormData();
  files.forEach((file) => formData.append("images[]", file));
  return api
    .post(`/api/v1/weeks/${weekId}/analyze_heisman_candidates`, formData, {
      headers: { "Content-Type": "multipart/form-data" },
    })
    .then((r) => r.data);
};

export const commitHeismanCandidates = (weekId, rows) =>
  api.post(`/api/v1/weeks/${weekId}/commit_heisman_candidates`, { rows }).then((r) => r.data);

// A coach's own scheduling page, addressed by the share token (no login).
export const fetchCoachSchedule = (token) => api.get(`/api/v1/schedules/${token}`).then((r) => r.data);

export const pickCoachOpponent = (token, weekId, opponentCollegeId, isAway) =>
  api.put(`/api/v1/schedules/${token}/weeks/${weekId}`, { opponentCollegeId, isAway }).then((r) => r.data);

export const removeCoachOpponent = (token, weekId) => api.delete(`/api/v1/schedules/${token}/weeks/${weekId}`).then((r) => r.data);

export const confirmCoachSchedule = (token) => api.post(`/api/v1/schedules/${token}/confirm`).then((r) => r.data);

// Dynasty Rewired: GET reads their API and returns what would change, POST saves the ticked sections.
export const fetchDynastyRewiredSync = (dynastyId, seasonId) =>
  api.get(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/dynasty_rewired_sync`).then((r) => r.data);

export const runDynastyRewiredSync = (dynastyId, seasonId, sections, { narratives = false } = {}) =>
  api.post(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/dynasty_rewired_sync`, { sections, narratives }).then((r) => r.data);

// Rosters from Dynasty Rewired, one school per request (a school is one API call): `apply` false checks, true saves.
export const fetchDynastyRewiredRosterSchools = (dynastyId, seasonId) =>
  api.get(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/dynasty_rewired_roster`).then((r) => r.data);

export const refreshDynastyRewiredRoster = (dynastyId, seasonId, school, teamId, apply) =>
  api.post(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/dynasty_rewired_roster`, { school, teamId, apply }).then((r) => r.data);

// The season's recruit pool with each recruit's top 5 schools, from the league sync; public to browse.
export const fetchSeasonRecruits = (dynastyId, seasonId) =>
  api.get(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/recruits`).then((r) => r.data);

export const fetchRecruitHistory = (dynastyId, seasonId, prospectKey) =>
  api.get(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/recruits/${prospectKey}/history`).then((r) => r.data);

export const fetchScheduling = (dynastyId, seasonId) =>
  api.get(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/scheduling`).then((r) => r.data);

// Without a collegeSeasonId, resets every coached team's picks.
export const resetSchedulePicks = (dynastyId, seasonId, collegeSeasonId = null) =>
  api.post(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/scheduling/reset_picks`, { collegeSeasonId }).then((r) => r.data);


// Local-only: the backend reads the screenshots with Apple Vision, so this only works against a dev server.
export const analyzeSchedulingTeam = (dynastyId, seasonId, files) => {
  const formData = new FormData();
  files.forEach((file) => formData.append("images[]", file));
  return api
    .post(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/scheduling/analyze_team`, formData, {
      headers: { "Content-Type": "multipart/form-data" },
    })
    .then((r) => r.data);
};

// Local-only: a recording of the opponent picker, read in the background; poll fetchWeekVideoStatus with the token.
export const startWeekVideo = (dynastyId, seasonId, video) => {
  const formData = new FormData();
  formData.append("video", video);
  return api
    .post(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/scheduling/start_week_video`, formData, {
      headers: { "Content-Type": "multipart/form-data" },
    })
    .then((r) => r.data);
};

export const fetchWeekVideoStatus = (dynastyId, seasonId, token) =>
  api.get(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/scheduling/week_video_status`, { params: { token } }).then((r) => r.data);

// Local-only: a live capture of the opponent picker from Remote Play. Stopping returns a token for fetchWeekVideoStatus.
export const startWeekCapture = (dynastyId, seasonId) =>
  api.post(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/scheduling/start_week_capture`).then((r) => r.data);

export const fetchWeekCaptureStatus = (dynastyId, seasonId) =>
  api.get(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/scheduling/week_capture_status`).then((r) => r.data);

export const stopWeekCapture = (dynastyId, seasonId) =>
  api.post(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/scheduling/stop_week_capture`).then((r) => r.data);

// Hand-picked possible opponents for one open week: { options, colleges }.
export const fetchWeekOptions = (dynastyId, seasonId, collegeSeasonId, weekId) =>
  api.get(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/scheduling/week_options`, { params: { college_season_id: collegeSeasonId, week_id: weekId } }).then((r) => r.data);

export const addWeekOption = (dynastyId, seasonId, collegeSeasonId, weekId, collegeId) =>
  api.post(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/scheduling/week_options`, { collegeSeasonId, weekId, collegeId }).then((r) => r.data);

export const removeWeekOption = (dynastyId, seasonId, collegeSeasonId, weekId, collegeId) =>
  api
    .delete(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/scheduling/week_options`, { params: { college_season_id: collegeSeasonId, week_id: weekId, college_id: collegeId } })
    .then((r) => r.data);

export const commitSchedulingWeek = (dynastyId, seasonId, collegeSeasonId, weekId, cards) =>
  api
    .post(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/scheduling/commit_week`, { collegeSeasonId, weekId, cards })
    .then((r) => r.data);

export const commitSchedulingTeam = (dynastyId, seasonId, collegeId, rows) =>
  api
    .post(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/scheduling/commit_team`, { collegeId, rows })
    .then((r) => r.data);

export const fetchCoachAssignments = (dynastyId, seasonId) =>
  api.get(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/coach_assignments`).then((r) => r.data);

export const commitCoachAssignments = (dynastyId, seasonId, assignments) =>
  api
    .post(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/commit_coach_assignments`, { assignments })
    .then((r) => r.data);

export const fetchAwardWinners = (dynastyId, seasonId) =>
  api.get(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/award_winners`).then((r) => r.data);

export const commitAwardWinners = (dynastyId, seasonId, rows) =>
  api
    .post(`/api/v1/dynasties/${dynastyId}/seasons/${seasonId}/commit_award_winners`, { rows })
    .then((r) => r.data);

export const login = ({ email, password }) =>
  api.post("/users/sign_in", { user: { email, password } }).then((r) => r.data);

export const signup = ({ name, email, password, passwordConfirmation }) =>
  api.post("/users", { user: { name, email, password, password_confirmation: passwordConfirmation } }).then((r) => r.data);

export const logout = () => {
  const token = localStorage.getItem("jwt");
  if (!token) return Promise.resolve(clearToken());
  return api.delete("/users/sign_out").finally(() => clearToken());
};

export default api;
