import { useEffect, useRef, useState } from "react";
import Card from "../Card";
import { Stars } from "../recruits/RecruitBits";
import { formatHeight } from "../../lib/height";
import { addRecruitSuggestions, deletePlayer, dismissRecruitSuggestion, fetchRecruitSuggestions } from "../../lib/apiClient";

const quietButton = "text-xs font-semibold text-textSecondary hover:underline disabled:cursor-not-allowed disabled:opacity-50";

// Recruits the team's school looks to be recruiting (its influence on them is growing, or they've committed to it) who aren't
// on the team yet, each with a board picked, plus targets on a board who committed to another school. Shows nothing
// for a team that doesn't follow a synced dynasty, or when there's nothing to act on. `onChanged` runs after players are
// added or removed.
export default function SuggestedTargets({ teamId, boards, squads, onChanged }) {
  const [data, setData] = useState(null);
  const [picked, setPicked] = useState({}); // prospectKey => board id, where the coach changed it
  const [open, setOpen] = useState(true);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState(null);
  const [message, setMessage] = useState(null); // { text, undo: suggestion }
  // The team on screen, so an answer that arrives late for another one is dropped.
  const shownTeam = useRef(teamId);

  useEffect(() => {
    shownTeam.current = teamId;
    setData(null);
    setPicked({});
    setError(null);
    setMessage(null);
    fetchRecruitSuggestions(teamId)
      .then((result) => shownTeam.current === teamId && setData(result))
      .catch((err) => shownTeam.current === teamId && setError(`Couldn't load suggested targets: ${err.message}`));
  }, [teamId]);

  const run = async (action) => {
    setBusy(true);
    setError(null);
    setMessage(null);
    try {
      await action();
    } catch (err) {
      if (shownTeam.current === teamId) setError(err.message);
    } finally {
      setBusy(false);
    }
  };

  const suggestions = data?.suggestions ?? [];
  const elsewhere = data?.committedElsewhere ?? [];
  const boardFor = (recruit) => picked[recruit.prospectKey] ?? recruit.positionBoardId ?? "";
  const ready = suggestions.filter((recruit) => boardFor(recruit));

  const add = (list) =>
    run(async () => {
      const result = await addRecruitSuggestions(
        teamId,
        list.map((recruit) => ({ prospectKey: recruit.prospectKey, positionBoardId: Number(boardFor(recruit)) })),
      );
      if (shownTeam.current !== teamId) return;
      setData(result);
      setMessage({ text: result.added === 1 && list.length === 1 ? `Added ${list[0].name}.` : `Added ${result.added} recruits.` });
      await onChanged?.();
    });

  const dismiss = (recruit, dismissed = true) =>
    run(async () => {
      const result = await dismissRecruitSuggestion(teamId, recruit.prospectKey, dismissed);
      if (shownTeam.current !== teamId) return;
      setData(result);
      if (dismissed) setMessage({ text: `${recruit.name} won't be suggested again.`, undo: recruit });
    });

  const remove = (player) => {
    if (!window.confirm(`Remove ${player.name} from this team? This can't be undone.`)) return;
    run(async () => {
      await deletePlayer(teamId, player.playerId);
      if (shownTeam.current !== teamId) return;
      setData((prev) => ({ ...prev, committedElsewhere: prev.committedElsewhere.filter((other) => other.playerId !== player.playerId) }));
      await onChanged?.();
    });
  };

  if (!suggestions.length && !elsewhere.length && !error && !message) return null;

  const boardGroups = squads.map((squad) => ({
    squad,
    boards: boards
      .filter((board) => String(board.squadId) === String(squad.id))
      .sort((a, b) => (a.sortOrder ?? 0) - (b.sortOrder ?? 0)),
  }));

  return (
    <Card>
      <div className="p-4">
        <div className="flex flex-wrap items-center justify-between gap-3">
          <button type="button" onClick={() => setOpen(!open)} aria-expanded={open} className="flex items-center gap-2 text-left">
            <i className={`fa-solid fa-chevron-${open ? "down" : "right"} w-3 text-xs text-textSecondary`} aria-hidden="true" />
            <span className="font-varsity text-lg uppercase tracking-[0.06em] text-charcoal dark:text-white">Suggested Targets</span>
            <span className="rounded-full bg-burnt/10 px-2 py-0.5 text-xs font-bold text-burnt">{suggestions.length}</span>
          </button>
          {open && ready.length > 1 && (
            <button
              type="button"
              onClick={() => add(ready)}
              disabled={busy}
              className="rounded-md bg-burnt px-3 py-1.5 text-sm font-semibold text-white shadow-card disabled:cursor-not-allowed disabled:opacity-60"
            >
              {ready.length === suggestions.length ? "Add all" : `Add ${ready.length} with a board`}
            </button>
          )}
        </div>

        {message && (
          <p className="mt-2 text-sm font-semibold text-success" role="status">
            {message.text}{" "}
            {message.undo && (
              <button type="button" onClick={() => dismiss(message.undo, false)} disabled={busy} className="text-burnt hover:underline">
                Undo
              </button>
            )}
          </p>
        )}
        {error && <p className="mt-2 text-sm text-danger">{error}</p>}

        {open && suggestions.length > 0 && (
          <>
            <p className="mt-1 text-xs text-textSecondary">
              Not on your boards yet, and committed to {data.collegeName} or gaining influence in the last two weeks.
            </p>
            <ul className="mt-3 max-h-96 divide-y divide-border overflow-y-auto dark:divide-darkborder">
              {suggestions.map((recruit) => (
                <li key={recruit.prospectKey} className="flex flex-wrap items-center gap-x-4 gap-y-2 py-2 pr-1">
                  <div className="min-w-0 flex-1 basis-64">
                    <p className="text-sm font-semibold text-textPrimary dark:text-white">
                      {recruit.name} <Stars count={recruit.stars ?? 0} />
                    </p>
                    <p className="text-xs text-textSecondary">
                      {[
                        recruit.position,
                        recruit.archetype,
                        recruit.heightInches && formatHeight(recruit.heightInches),
                        recruit.weightLbs && `${recruit.weightLbs} lbs`,
                        recruit.dealbreaker && `Dealbreaker: ${recruit.dealbreaker}`,
                      ]
                        .filter(Boolean)
                        .join(" · ")}
                    </p>
                  </div>
                  <div className="w-36 text-xs text-textSecondary">
                    <p>
                      <span className="text-sm font-semibold text-textPrimary dark:text-white">{recruit.influence}</span> influence
                      {recruit.gain > 0 && <span className="ml-1 font-semibold text-success">+{recruit.gain}</span>}
                    </p>
                    <p className={recruit.committedToUs ? "font-semibold text-success" : ""}>
                      {recruit.committedToUs ? `${recruit.status} to you` : [`#${recruit.listPlace} on his list`, recruit.status].filter(Boolean).join(" · ")}
                    </p>
                  </div>
                  <div className="flex items-center gap-3">
                    <select
                      value={boardFor(recruit)}
                      onChange={(e) => setPicked((prev) => ({ ...prev, [recruit.prospectKey]: e.target.value }))}
                      aria-label={`Board for ${recruit.name}`}
                      className="rounded-md border border-border bg-white px-2 py-1.5 text-sm text-textPrimary focus:border-burnt focus:outline-none dark:border-darkborder dark:bg-darksurface dark:text-white"
                    >
                      <option value="" disabled>
                        Pick a board
                      </option>
                      {boardGroups.map(({ squad, boards: group }) => (
                        <optgroup key={squad.id} label={squad.name}>
                          {group.map((board) => (
                            <option key={board.id} value={board.id}>
                              {board.name}
                            </option>
                          ))}
                        </optgroup>
                      ))}
                    </select>
                    <button
                      type="button"
                      onClick={() => add([recruit])}
                      disabled={busy || !boardFor(recruit)}
                      aria-label={`Add ${recruit.name}`}
                      className="rounded-md border border-burnt px-3 py-1 text-sm font-semibold text-burnt hover:bg-burnt/10 disabled:cursor-not-allowed disabled:opacity-50"
                    >
                      Add
                    </button>
                    <button type="button" onClick={() => dismiss(recruit)} disabled={busy} aria-label={`Dismiss ${recruit.name}`} className={quietButton}>
                      Dismiss
                    </button>
                  </div>
                </li>
              ))}
            </ul>
          </>
        )}

        {open && elsewhere.length > 0 && (
          <div className="mt-4">
            <p className="text-sm font-semibold text-textPrimary dark:text-white">On your boards, committed elsewhere</p>
            <ul className="mt-1 divide-y divide-border dark:divide-darkborder">
              {elsewhere.map((player) => (
                <li key={player.playerId} className="flex items-center justify-between gap-3 py-2 text-sm">
                  <span>
                    <span className="font-semibold text-textPrimary dark:text-white">{player.name}</span>
                    <span className="ml-2 text-xs text-textSecondary">
                      {[player.board, `${player.status} · ${player.school}`].filter(Boolean).join(" · ")}
                    </span>
                  </span>
                  <button type="button" onClick={() => remove(player)} disabled={busy} aria-label={`Remove ${player.name}`} className={quietButton}>
                    Remove
                  </button>
                </li>
              ))}
            </ul>
          </div>
        )}
      </div>
    </Card>
  );
}
