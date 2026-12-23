import { useCallback, useEffect, useState } from "react";
import { fetchPlayers, fetchTeams } from "../../lib/apiClient";

// Names compared with punctuation and spacing ignored, like the backend's Student.match_key.
const nameKey = (name) => (name ?? "").toLowerCase().replace(/[^a-z0-9]/g, "");

// Which recruits are already on one of the signed-in user's planner teams that follow this dynasty, by name (planner
// players don't store the league's recruit id). Signed out, `canAdd` is false and nothing is fetched.
export default function useRecruitBoards(dynastyId) {
  const [teams, setTeams] = useState([]);
  const [canAdd, setCanAdd] = useState(false);
  const [boardsByName, setBoardsByName] = useState({}); // nameKey => [{ teamId, teamName, squadId }]
  const storageKey = `recruit-board-team:${dynastyId}`;
  const [lastTeamId, setLastTeamId] = useState(() => localStorage.getItem(storageKey));

  useEffect(() => {
    if (!localStorage.getItem("jwt")) return undefined;
    let cancelled = false;
    (async () => {
      try {
        const linked = (await fetchTeams()).filter((team) => String(team.dynastyId) === String(dynastyId)).sort((a, b) => a.id - b.id);
        const rosters = await Promise.all(linked.map((team) => fetchPlayers(team.id, { status: "recruit" })));
        if (cancelled) return;
        const found = {};
        linked.forEach((team, index) =>
          rosters[index].forEach((player) => {
            (found[nameKey(player.name)] ??= []).push({ teamId: team.id, teamName: team.name, squadId: player.squadId });
          }),
        );
        setTeams(linked);
        setBoardsByName(found);
        setCanAdd(true);
      } catch {
        // An expired sign-in: the page still works, just without adding.
        if (!cancelled) setCanAdd(false);
      }
    })();
    return () => {
      cancelled = true;
    };
  }, [dynastyId]);

  const recordAdded = useCallback(
    (recruit, { team, player }) => {
      const key = nameKey(recruit.name);
      setBoardsByName((prev) => ({ ...prev, [key]: [...(prev[key] ?? []), { teamId: team.id, teamName: team.name, squadId: player.squadId }] }));
      localStorage.setItem(storageKey, String(team.id));
      setLastTeamId(String(team.id));
    },
    [storageKey],
  );

  const boardsFor = (recruit) => boardsByName[nameKey(recruit.name)] ?? [];

  // The team the picker opens on: the linked one last added to, else the one linked longest (the user's main team).
  const defaultTeamId = String((teams.find((team) => String(team.id) === lastTeamId) ?? teams[0])?.id ?? "");

  // Still offered on a recruit who's on one team's board while another linked team doesn't have him.
  const offerAdd = (recruit) => {
    if (!canAdd) return false;
    const on = new Set(boardsFor(recruit).map((entry) => entry.teamId));
    return on.size === 0 || teams.some((team) => !on.has(team.id));
  };

  return { boardsFor, offerAdd, defaultTeamId, recordAdded };
}
