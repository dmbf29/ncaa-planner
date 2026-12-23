import { useEffect, useMemo, useRef, useState } from "react";
import { Link } from "react-router-dom";
import { fetchTeams, fetchSquadBoards, createPlayer } from "../lib/apiClient";

const inputClass =
  "w-full rounded-md border border-border bg-white px-3 py-2 text-sm text-textPrimary focus:border-burnt focus:outline-none dark:border-darkborder dark:bg-darksurface dark:text-white";

// Loose position-code -> board-name hints, only used to float a likely
// board to the top of the picker and tag it. Board names vary wildly
// between users (full words like "Wide Receiver", bare codes like "WR"),
// so each entry lists both. A miss just means no hint is shown.
const POSITION_ALIASES = {
  QB: ["qb", "quarterback"],
  HB: ["hb", "rb", "running back", "halfback", "tailback"],
  FB: ["fb", "fullback", "running back"],
  WR: ["wr", "wide receiver", "receiver"],
  TE: ["te", "tight end"],
  LT: ["lt", "ot", "left tackle", "offensive line", "tackle"],
  LG: ["lg", "og", "left guard", "offensive line", "guard"],
  C: ["c", "center", "offensive line"],
  RG: ["rg", "og", "right guard", "offensive line", "guard"],
  RT: ["rt", "ot", "right tackle", "offensive line", "tackle"],
  LE: ["le", "de", "edge", "defensive end", "defensive line"],
  RE: ["re", "de", "edge", "defensive end", "defensive line"],
  LEDG: ["le", "re", "de", "edge", "defensive end", "defensive line"],
  REDG: ["re", "le", "de", "edge", "defensive end", "defensive line"],
  DT: ["dt", "defensive tackle", "defensive line", "interior", "nose"],
  LOLB: ["lolb", "olb", "sam", "will", "edge", "linebacker"],
  ROLB: ["rolb", "olb", "sam", "will", "edge", "linebacker"],
  MLB: ["mlb", "mike", "ilb", "linebacker"],
  MIKE: ["mike", "mlb", "ilb", "linebacker"],
  SAM: ["sam", "olb", "linebacker"],
  WILL: ["will", "olb", "linebacker"],
  CB: ["cb", "cornerback", "defensive back", "secondary"],
  FS: ["fs", "free safety", "safety", "defensive back", "secondary"],
  SS: ["ss", "strong safety", "safety", "defensive back", "secondary"],
  K: ["k", "kicker", "special teams"],
  P: ["p", "punter", "special teams"],
};

function boardMatchesPosition(board, position) {
  if (!position) return false;
  const name = board.name.toLowerCase().trim();
  const aliases = POSITION_ALIASES[position.toUpperCase()] || [position.toLowerCase()];
  // Exact code match first (board names are often just "WR"/"LE"), then a
  // looser word match for full-word board names.
  return aliases.some((alias) => name === alias) || aliases.some((alias) => alias.length > 2 && name.includes(alias));
}

// The board a player most likely belongs on: a board named exactly for one of the position's aliases, in the aliases'
// order (so an LEDG lands on LE before RE), else the first looser match.
function bestBoard(boards, position) {
  if (!position) return null;
  const aliases = POSITION_ALIASES[position.toUpperCase()] || [position.toLowerCase()];
  for (const alias of aliases) {
    const exact = boards.find((board) => board.name.toLowerCase().trim() === alias);
    if (exact) return exact;
  }
  return boards.find((board) => boardMatchesPosition(board, position)) ?? null;
}

// Team -> position-board picker that creates a planner Player from some
// outside source (a signed recruit, a portal target, ...). The caller owns
// what the new player looks like via `buildPayload`; this only adds the
// chosen board.
//
// Props:
//   position     — used to float fitting boards to the top of the picker
//   title        — heading before the add ("Import Recruit")
//   doneTitle    — heading after it succeeds ("Recruit Imported")
//   summary      — node rendered under the heading (who is being added)
//   doneMessage  — ({ name, teamName, boardName }) => node, shown on success
//   name         — the player's name, for the success message
//   actionLabel  — submit button text ("Import")
//   buildPayload — () => player attributes (camelCase), minus positionBoardId
//   dynastyId      — list the teams connected to this dynasty first, under their own heading
//   defaultTeamId  — team to open on (ignored if it isn't one of the user's)
//   preselectBoard — also pick the board that best fits the position whenever a team is picked
//   onAdded        — ({ team, board, player }) => void, after it saves
function AddToSquadModal({
  position,
  name,
  title,
  doneTitle,
  summary,
  doneMessage,
  actionLabel = "Add",
  buildPayload,
  dynastyId = null,
  defaultTeamId = "",
  preselectBoard = false,
  onClose,
  onAdded,
}) {
  const [teams, setTeams] = useState(null);
  const [loadError, setLoadError] = useState(null);

  const [teamId, setTeamId] = useState("");
  const [boardsByTeam, setBoardsByTeam] = useState({});
  const [boardId, setBoardId] = useState("");
  const [loadingBoards, setLoadingBoards] = useState(false);

  const [submitting, setSubmitting] = useState(false);
  const [submitError, setSubmitError] = useState(null);
  const [done, setDone] = useState(null); // { teamName, boardName, squadId }

  // The team last picked, so boards that arrive late for an earlier pick don't choose a board for this one.
  const pickedTeamRef = useRef("");

  const team = useMemo(() => (teams || []).find((t) => String(t.id) === String(teamId)) || null, [teams, teamId]);
  const boards = boardsByTeam[teamId] || null;
  const connectedTeams = (teams || []).filter((t) => dynastyId != null && String(t.dynastyId) === String(dynastyId)).sort((a, b) => a.id - b.id);
  const otherTeams = (teams || []).filter((t) => !connectedTeams.includes(t));
  const teamOptions = (list) =>
    list.map((t) => (
      <option key={t.id} value={t.id}>
        {t.name}
      </option>
    ));

  const handleTeamChange = async (nextTeamId) => {
    pickedTeamRef.current = String(nextTeamId);
    const pickBoard = (list) => preselectBoard && pickedTeamRef.current === String(nextTeamId) && setBoardId(String(bestBoard(list, position)?.id ?? ""));
    setTeamId(nextTeamId);
    setBoardId("");
    setSubmitError(null);
    if (!nextTeamId) return;
    if (boardsByTeam[nextTeamId]) {
      pickBoard(boardsByTeam[nextTeamId]);
      return;
    }

    setLoadingBoards(true);
    try {
      const data = await fetchSquadBoards(nextTeamId);
      setBoardsByTeam((prev) => ({ ...prev, [nextTeamId]: data }));
      pickBoard(data);
    } catch (err) {
      setSubmitError(err.message);
    } finally {
      setLoadingBoards(false);
    }
  };

  useEffect(() => {
    let cancelled = false;
    fetchTeams()
      .then((data) => {
        if (cancelled) return;
        setTeams(data);
        if (defaultTeamId && data.some((t) => String(t.id) === String(defaultTeamId))) handleTeamChange(String(defaultTeamId));
      })
      .catch((err) => !cancelled && setLoadError(err.message));
    return () => {
      cancelled = true;
    };
    // Only on open: the default is a starting point, not something to follow.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  // Squads (in the team's own order) paired with their boards; a board that
  // looks like it fits the player's position sorts first and gets tagged.
  const squadGroups = useMemo(() => {
    if (!team || !boards) return [];
    return (team.squads || [])
      .map((squad) => ({
        squad,
        boards: boards
          .filter((board) => String(board.squadId ?? board.squad_id) === String(squad.id))
          .map((board) => ({ ...board, fits: boardMatchesPosition(board, position) }))
          .sort((a, b) => Number(b.fits) - Number(a.fits) || (a.sortOrder ?? 0) - (b.sortOrder ?? 0)),
      }))
      .filter((group) => group.boards.length > 0);
  }, [team, boards, position]);

  const selectedBoard = useMemo(
    () => (boards || []).find((board) => String(board.id) === String(boardId)) || null,
    [boards, boardId],
  );

  const handleSubmit = async () => {
    if (!teamId || !boardId) return;
    setSubmitting(true);
    setSubmitError(null);
    try {
      const player = await createPlayer(teamId, { ...buildPayload(), positionBoardId: Number(boardId) });
      const squadId = selectedBoard?.squadId ?? selectedBoard?.squad_id ?? null;
      setDone({ teamName: team?.name, boardName: selectedBoard?.name, squadId });
      onAdded?.({ team, board: selectedBoard, player });
    } catch (err) {
      setSubmitError(err.message);
    } finally {
      setSubmitting(false);
    }
  };

  return (
    <div
      className="fixed inset-0 z-50 flex items-center justify-center bg-black/60 px-4"
      onClick={onClose}
      role="presentation"
    >
      <div
        className="w-full max-w-md rounded-xl bg-surface p-6 shadow-2xl dark:bg-darksurface"
        onClick={(e) => e.stopPropagation()}
      >
        <div className="flex items-start justify-between gap-3">
          <div>
            <h3 className="font-varsity text-xl uppercase tracking-[0.06em] text-charcoal dark:text-white">
              {done ? doneTitle : title}
            </h3>
            {summary}
          </div>
          <button onClick={onClose} className="text-textSecondary hover:text-charcoal dark:hover:text-white">
            ✕
          </button>
        </div>

        {done ? (
          <div className="mt-5 space-y-4">
            <p className="text-sm text-textPrimary dark:text-white">
              {doneMessage({ name, teamName: done.teamName, boardName: done.boardName })}
            </p>
            <div className="flex justify-end gap-2">
              {done.squadId && (
                <Link
                  to={`/teams/${teamId}/squads/${done.squadId}`}
                  className="rounded-md bg-burnt px-4 py-2 text-sm font-semibold text-white shadow-card transition hover:-translate-y-0.5"
                >
                  Open squad board
                </Link>
              )}
              <button
                onClick={onClose}
                className="rounded-md border border-border px-4 py-2 text-sm font-semibold text-textSecondary hover:bg-border/40 dark:border-darkborder dark:text-white dark:hover:bg-white/10"
              >
                Done
              </button>
            </div>
          </div>
        ) : loadError ? (
          <p className="mt-5 text-sm text-danger">{loadError}</p>
        ) : teams && teams.length === 0 ? (
          <div className="mt-5 space-y-3">
            <p className="text-sm text-textSecondary">
              You don&rsquo;t have any planner teams yet. Create one to add players to a squad board.
            </p>
            <Link to="/teams/new" className="text-sm font-semibold text-burnt hover:underline">
              Create a team →
            </Link>
          </div>
        ) : (
          <div className="mt-5 space-y-4">
            <label className="flex flex-col gap-1 text-sm">
              <span className="text-xs uppercase tracking-wide text-textSecondary">Team</span>
              <select
                value={teamId}
                onChange={(e) => handleTeamChange(e.target.value)}
                className={inputClass}
                disabled={!teams}
              >
                <option value="">{teams ? "— choose a team —" : "Loading…"}</option>
                {connectedTeams.length > 0 ? (
                  <>
                    <optgroup label="Connected to this league">{teamOptions(connectedTeams)}</optgroup>
                    {otherTeams.length > 0 && <optgroup label="Other teams">{teamOptions(otherTeams)}</optgroup>}
                  </>
                ) : (
                  teamOptions(otherTeams)
                )}
              </select>
            </label>

            <label className="flex flex-col gap-1 text-sm">
              <span className="text-xs uppercase tracking-wide text-textSecondary">Position board</span>
              <select
                value={boardId}
                onChange={(e) => setBoardId(e.target.value)}
                className={inputClass}
                disabled={!teamId || loadingBoards}
              >
                <option value="">
                  {!teamId ? "— team first —" : loadingBoards ? "Loading…" : "— choose a position board —"}
                </option>
                {squadGroups.map(({ squad, boards: squadBoards }) => (
                  <optgroup key={squad.id} label={squad.name}>
                    {squadBoards.map((board) => (
                      <option key={board.id} value={board.id}>
                        {board.name}
                        {board.fits ? "  · fits position" : ""}
                      </option>
                    ))}
                  </optgroup>
                ))}
              </select>
            </label>

            {submitError && <p className="text-sm text-danger">{submitError}</p>}

            <div className="flex justify-end gap-2">
              <button
                onClick={onClose}
                className="rounded-md border border-border px-4 py-2 text-sm font-semibold text-textSecondary hover:bg-border/40 dark:border-darkborder dark:text-white dark:hover:bg-white/10"
              >
                Cancel
              </button>
              <button
                onClick={handleSubmit}
                disabled={!teamId || !boardId || submitting}
                className="rounded-md bg-burnt px-4 py-2 text-sm font-semibold text-white shadow-card transition hover:-translate-y-0.5 disabled:cursor-not-allowed disabled:opacity-60"
              >
                {submitting ? "Saving…" : actionLabel}
              </button>
            </div>
          </div>
        )}
      </div>
    </div>
  );
}

export default AddToSquadModal;
