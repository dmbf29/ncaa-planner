import { useEffect, useMemo, useRef, useState } from "react";
import { useNavigate, useParams } from "react-router-dom";
import SquadHeader from "../components/squad/SquadHeader";
import NeedsBoard from "../components/squad/NeedsBoard";
import SuggestedTargets from "../components/squad/SuggestedTargets";
import PositionCard from "../components/squad/PositionCard";
import { AttributeModal, PlayerEditModal } from "../components/squad/SquadModals";
import {
  STATUS_FLAG_NAMES,
  buildAttributePayload,
  getBoardHighlightedAttributes,
  getPlayerAttributes,
  getRecruitStatus,
  getRosterSlots,
  normalizeAttrKey,
  sanitizeAttributeMap,
  summarizeBoard,
  summarizeRoster,
} from "../lib/squadPlayers";
import {
  fetchTeam,
  fetchSquadBoards,
  fetchPlayers,
  fetchFlags,
  createRosterSlot,
  updateRosterSlot,
  updatePositionBoard,
  createPlayer,
  updatePlayer,
  deletePlayer,
  deleteRosterSlot,
} from "../lib/apiClient";
import { formatHeight, parseHeight } from "../lib/height";

const LENS_KEY = "squadBoardLens";
const readLens = () => {
  try {
    return window.localStorage.getItem(LENS_KEY) === "next" ? "next" : "now";
  } catch {
    return "now";
  }
};

const dedupeBoards = (list) => Array.from(new Map((list || []).map((b) => [b.id, b])).values());
const playerIdOf = (rs) => rs.playerId || rs.player_id;
const squadIdOf = (b) => b.squadId || b.squad_id;
const sortOrderOf = (b) => b.sortOrder || b.sort_order || 0;

function SquadBoardPage() {
  const { id, squadId } = useParams();
  const navigate = useNavigate();
  const [team, setTeam] = useState(null);
  const [boards, setBoards] = useState([]);
  const [players, setPlayers] = useState([]);
  const [flags, setFlags] = useState([]);
  const [error, setError] = useState(null);
  const [lens, setLensState] = useState(readLens);
  const [busyBoardId, setBusyBoardId] = useState(null);
  const [showFormBoardId, setShowFormBoardId] = useState(null);
  const [draggingCardId, setDraggingCardId] = useState(null);
  const [draggingPlayer, setDraggingPlayer] = useState(null); // { playerId, fromBoardId }
  const [dragOverSlot, setDragOverSlot] = useState(null); // { boardId, slotNum }
  const [dragOverRecruitBoard, setDragOverRecruitBoard] = useState(null);
  const [previewOrder, setPreviewOrder] = useState({ boardId: null, order: [] });
  const [editing, setEditing] = useState(null);
  const [priorityBusyId, setPriorityBusyId] = useState(null);
  const [attributeModal, setAttributeModal] = useState({ boardId: null, selected: [], custom: "" });
  const cardRefs = useRef({});

  const setLens = (value) => {
    setLensState(value);
    try {
      window.localStorage.setItem(LENS_KEY, value);
    } catch {
      // per-viewer preference only
    }
  };

  useEffect(() => {
    const load = async () => {
      try {
        const [teamData, boardsData, playersData, flagData] = await Promise.all([
          fetchTeam(id),
          fetchSquadBoards(id),
          fetchPlayers(id, { status: ["recruit", "rostered"] }),
          fetchFlags(),
        ]);
        setTeam(teamData);
        setBoards(dedupeBoards(boardsData));
        setPlayers(playersData);
        setFlags(flagData);
      } catch (err) {
        setError(err.message);
      }
    };
    load();
  }, [id, squadId]);

  const squadList = useMemo(() => team?.squads || [], [team]);

  const boardsBySquad = useMemo(() => {
    const grouped = {};
    boards.forEach((b) => {
      (grouped[squadIdOf(b)] ||= []).push(b);
    });
    Object.values(grouped).forEach((list) => list.sort((a, b) => sortOrderOf(a) - sortOrderOf(b)));
    return grouped;
  }, [boards]);

  const sortedBoards = useMemo(() => boardsBySquad[squadId] || [], [boardsBySquad, squadId]);

  const summaries = useMemo(() => {
    const out = {};
    boards.forEach((b) => {
      out[b.id] = summarizeBoard(b, players);
    });
    return out;
  }, [boards, players]);

  const roster = useMemo(() => summarizeRoster(players), [players]);

  const attributeBoard = useMemo(
    () => boards.find((b) => String(b.id) === String(attributeModal.boardId)),
    [attributeModal.boardId, boards],
  );

  const findPlayerById = (playerId) => players.find((p) => String(p.id) === String(playerId));

  const loadAllBoards = async () => dedupeBoards(await fetchSquadBoards(id));
  const reloadPlayers = async () => setPlayers(await fetchPlayers(id, { status: ["recruit", "rostered"] }));

  // Depth slots in display order, honouring an in-progress drag reorder.
  const getOrderedSlotsForBoard = (board) => {
    const slots = getRosterSlots(board);
    const slotCount = board.slotsCount || board.slots_count || slots.length || 0;
    const playerMap = new Map(slots.map((rs) => [playerIdOf(rs), rs]));
    const order =
      previewOrder.boardId === board.id && previewOrder.order.length > 0
        ? previewOrder.order
        : slots.map(playerIdOf);
    const orderedSlots = order.map((pid) => playerMap.get(pid)).filter(Boolean);
    return Array.from({ length: Math.max(slotCount, orderedSlots.length) }).map((_, idx) => {
      const occupant = orderedSlots[idx];
      const pid = occupant && playerIdOf(occupant);
      return {
        slotNum: idx + 1,
        player: pid ? findPlayerById(pid) || occupant.player || { id: pid } : null,
      };
    });
  };

  // ---- Highlighted attributes ----

  const openAttributeModal = (board) =>
    setAttributeModal({ boardId: board?.id || null, selected: getBoardHighlightedAttributes(board), custom: "" });
  const closeAttributeModal = () => setAttributeModal({ boardId: null, selected: [], custom: "" });

  const toggleAttributeSelection = (attr) => {
    const normalized = normalizeAttrKey(attr);
    if (!normalized) return;
    setAttributeModal((prev) => {
      const selected = new Set(prev.selected || []);
      if (selected.has(normalized)) selected.delete(normalized);
      else selected.add(normalized);
      return { ...prev, selected: Array.from(selected) };
    });
  };

  const addCustomAttribute = () => {
    const normalized = normalizeAttrKey(attributeModal.custom || "");
    if (!normalized) return;
    setAttributeModal((prev) => ({
      boardId: prev.boardId,
      custom: "",
      selected: Array.from(new Set([...(prev.selected || []), normalized])),
    }));
  };

  const saveHighlightedAttributes = async () => {
    if (!attributeModal.boardId) return;
    const uniqueAttrs = Array.from(new Set((attributeModal.selected || []).map(normalizeAttrKey))).filter(Boolean);
    setBusyBoardId(attributeModal.boardId);
    try {
      await updatePositionBoard(id, attributeModal.boardId, { highlighted_attributes: uniqueAttrs });
      setBoards(await loadAllBoards());
      closeAttributeModal();
    } catch (err) {
      setError(err.message);
    } finally {
      setBusyBoardId(null);
    }
  };

  // ---- Depth chart ordering ----

  const clearPreview = () => setPreviewOrder({ boardId: null, order: [] });

  const updatePreviewOrder = (boardId, dragPlayerId, targetPlayerId) => {
    if (!dragPlayerId || !targetPlayerId || dragPlayerId === targetPlayerId) return;
    const board = sortedBoards.find((b) => b.id === boardId);
    if (!board) return;
    const currentOrder =
      previewOrder.boardId === boardId && previewOrder.order.length > 0
        ? [...previewOrder.order]
        : getRosterSlots(board).map(playerIdOf);
    const fromIdx = currentOrder.indexOf(dragPlayerId);
    const toIdx = currentOrder.indexOf(targetPlayerId);
    if (fromIdx === -1 || toIdx === -1 || fromIdx === toIdx) return;
    const nextOrder = [...currentOrder];
    nextOrder.splice(fromIdx, 1);
    nextOrder.splice(toIdx, 0, dragPlayerId);
    setPreviewOrder({ boardId, order: nextOrder });
  };

  const applyRosterOrder = async (board, desiredOrder, existingSlots = null) => {
    const safeOrder = (desiredOrder || []).filter(Boolean);
    if (!board || safeOrder.length === 0) return;
    const slots = existingSlots ? [...existingSlots] : getRosterSlots(board);
    const idToSlot = new Map(slots.map((rs) => [playerIdOf(rs), rs.id]).filter(([pid]) => pid));
    // A fixed high-but-safe offset avoids unique-constraint collisions while staying in 32-bit int range.
    const tempBase = 1_000_000;

    for (let idx = 0; idx < safeOrder.length; idx += 1) {
      const pid = safeOrder[idx];
      if (idToSlot.has(pid)) continue;
      const slot = await createRosterSlot(board.id, { player_id: pid, slot_number: tempBase + idx });
      if (slot?.id) idToSlot.set(pid, slot.id);
    }
    // Phase 1: everyone to unique temporary slots (sequential to avoid unique constraint races).
    for (let idx = 0; idx < safeOrder.length; idx += 1) {
      const slotId = idToSlot.get(safeOrder[idx]);
      if (slotId) await updateRosterSlot(board.id, slotId, { slot_number: tempBase + idx });
    }
    // Phase 2: the target ordering (1-based).
    for (let idx = 0; idx < safeOrder.length; idx += 1) {
      const slotId = idToSlot.get(safeOrder[idx]);
      if (slotId) await updateRosterSlot(board.id, slotId, { slot_number: idx + 1 });
    }
  };

  const resetDrag = () => {
    setDraggingPlayer(null);
    setDragOverSlot(null);
    setDragOverRecruitBoard(null);
    clearPreview();
  };

  const reorderWithinBoard = async (boardId, playerId, targetSlot) => {
    const board = sortedBoards.find((b) => b.id === boardId);
    if (!board) return;
    const slots = getRosterSlots(board);
    const order = slots.map(playerIdOf);
    const currentIdx = order.indexOf(playerId);
    if (currentIdx === -1) return;
    const clampedIdx = Math.max(0, Math.min(targetSlot - 1, order.length - 1));
    const nextOrder = [...order];
    nextOrder.splice(currentIdx, 1);
    nextOrder.splice(clampedIdx, 0, playerId);

    setBusyBoardId(boardId);
    try {
      await applyRosterOrder(board, nextOrder, slots);
      setBoards(await loadAllBoards());
    } catch (err) {
      setError(err.message);
    } finally {
      setBusyBoardId(null);
      resetDrag();
    }
  };

  const movePlayerToBoard = async (boardId, playerId, targetSlot) => {
    const targetBoard = sortedBoards.find((b) => b.id === boardId);
    if (!targetBoard) return;
    const targetSlots = getRosterSlots(targetBoard);
    const alreadyOnBoard = targetSlots.some((rs) => playerIdOf(rs) === playerId);
    const slotLimit = targetBoard.slotsCount || targetBoard.slots_count || 0;
    if (!alreadyOnBoard && slotLimit && targetSlots.length >= slotLimit) {
      setError(`The ${targetBoard.name} depth chart is full. Move someone to the board first.`);
      resetDrag();
      return;
    }

    setBusyBoardId(boardId);
    try {
      if (draggingPlayer?.fromBoardId && draggingPlayer.fromBoardId !== boardId) {
        const sourceBoard = sortedBoards.find((b) => b.id === draggingPlayer.fromBoardId);
        const sourceSlots = sourceBoard ? getRosterSlots(sourceBoard) : [];
        const sourceSlot = sourceSlots.find((rs) => playerIdOf(rs) === playerId);
        if (sourceSlot) {
          await deleteRosterSlot(sourceBoard.id, sourceSlot.id);
          const remaining = sourceSlots.filter((rs) => rs.id !== sourceSlot.id);
          if (remaining.length > 0) await applyRosterOrder(sourceBoard, remaining.map(playerIdOf), remaining);
        }
      }

      const targetOrder = targetSlots.map(playerIdOf).filter((pid) => pid !== playerId);
      const insertIdx = Math.max(0, Math.min(targetSlot - 1, targetOrder.length));
      targetOrder.splice(insertIdx, 0, playerId);

      await applyRosterOrder(targetBoard, targetOrder, targetSlots);
      await updatePlayer(id, playerId, { status: "rostered", position_board_id: boardId });
      setBoards(await loadAllBoards());
      await reloadPlayers();
    } catch (err) {
      setError(err.message);
    } finally {
      setBusyBoardId(null);
      resetDrag();
    }
  };

  const moveToRecruit = async (boardId, playerId) => {
    if (!playerId) return;
    setBusyBoardId(boardId);
    try {
      const existing = boards
        .map((b) => ({ boardId: b.id, slot: getRosterSlots(b).find((rs) => playerIdOf(rs) === playerId) }))
        .find((entry) => entry.slot);
      if (existing?.slot) await deleteRosterSlot(existing.boardId, existing.slot.id);
      await updatePlayer(id, playerId, { status: "recruit", position_board_id: boardId });
      setBoards(await loadAllBoards());
      await reloadPlayers();
    } catch (err) {
      setError(err.message);
    } finally {
      setBusyBoardId(null);
      resetDrag();
    }
  };

  const onSlotDrop = (boardId, slotNum) => {
    if (draggingPlayer?.playerId) {
      const targetBoard = sortedBoards.find((b) => b.id === boardId);
      const onTarget = getRosterSlots(targetBoard).some((rs) => playerIdOf(rs) === draggingPlayer.playerId);
      if (onTarget) {
        const previewIdx = previewOrder.boardId === boardId ? previewOrder.order.indexOf(draggingPlayer.playerId) : -1;
        reorderWithinBoard(boardId, draggingPlayer.playerId, previewIdx >= 0 ? previewIdx + 1 : slotNum);
      } else {
        movePlayerToBoard(boardId, draggingPlayer.playerId, slotNum);
      }
    }
    setDragOverSlot(null);
    clearPreview();
  };

  const startPlayerDrag = (e, playerId, fromBoardId) => {
    e.stopPropagation();
    setDraggingPlayer({ playerId, fromBoardId });
    if (e?.dataTransfer) {
      e.dataTransfer.effectAllowed = "move";
      e.dataTransfer.setData("text/plain", String(playerId));
    }
  };

  // ---- Position card ordering ----

  const reorderBoards = async (dragId, dropId) => {
    if (!dragId || !dropId || dragId === dropId) return;
    const next = [...sortedBoards];
    const dragIndex = next.findIndex((b) => b.id === dragId);
    const dropIndex = next.findIndex((b) => b.id === dropId);
    if (dragIndex === -1 || dropIndex === -1) return;
    const [moved] = next.splice(dragIndex, 1);
    next.splice(dropIndex, 0, moved);
    const withOrder = next.map((b, idx) => ({ ...b, sortOrder: idx + 1, sort_order: idx + 1 }));
    setBoards((prev) => [...prev.filter((b) => String(squadIdOf(b)) !== String(squadId)), ...withOrder]);
    try {
      setBusyBoardId("reorder");
      await Promise.all(withOrder.map((b) => updatePositionBoard(id, b.id, { sort_order: b.sortOrder })));
      setBoards(await loadAllBoards());
    } catch (err) {
      setError(err.message);
    } finally {
      setBusyBoardId(null);
    }
  };

  const handleBoardDragStart = (e, boardId) => {
    if (!e?.dataTransfer) return;
    setDraggingCardId(boardId);
    const cardEl = cardRefs.current[boardId];
    if (cardEl) {
      const rect = cardEl.getBoundingClientRect();
      e.dataTransfer.setDragImage(cardEl, 24, Math.min(40, rect.height / 6));
    }
    e.dataTransfer.effectAllowed = "move";
    e.dataTransfer.setData("text/plain", String(boardId));
  };

  // Drag wiring for one card, so PositionCard stays presentational.
  const dndFor = (board) => ({
    onCardDragStart: (e) => handleBoardDragStart(e, board.id),
    onCardDragEnd: () => setDraggingCardId(null),
    onCardDragOver: (e) => {
      if (draggingCardId) e.preventDefault();
    },
    onCardDrop: () => {
      if (draggingCardId) reorderBoards(draggingCardId, board.id);
      setDraggingCardId(null);
    },
    isDragging: (playerId) => draggingPlayer?.playerId === playerId,
    isOverSlot: (slotNum) => dragOverSlot?.boardId === board.id && dragOverSlot?.slotNum === slotNum,
    isOverBoard: dragOverRecruitBoard === board.id,
    slotProps: (slotNum, playerId) => ({
      draggable: Boolean(playerId),
      onDragStart: playerId ? (e) => startPlayerDrag(e, playerId, board.id) : undefined,
      onDragEnd: resetDrag,
      onDragOver: (e) => {
        if (!draggingPlayer) return;
        e.preventDefault();
        if (!playerId && !(dragOverSlot?.boardId === board.id && dragOverSlot?.slotNum === slotNum)) {
          setDragOverSlot({ boardId: board.id, slotNum });
        }
      },
      onDragEnter: (e) => {
        if (!draggingPlayer?.playerId) return;
        e.preventDefault();
        if (playerId) {
          if (draggingPlayer.fromBoardId === board.id) updatePreviewOrder(board.id, draggingPlayer.playerId, playerId);
        } else {
          setDragOverSlot({ boardId: board.id, slotNum });
        }
      },
      onDragLeave: () => {
        if (!playerId) setDragOverSlot(null);
      },
      onDrop: (e) => {
        if (!draggingPlayer) return;
        e.preventDefault();
        e.stopPropagation();
        onSlotDrop(board.id, slotNum);
      },
    }),
    poolProps: (playerId) => ({
      onDragStart: (e) => startPlayerDrag(e, playerId, board.id),
      onDragEnd: resetDrag,
    }),
    boardProps: {
      onDragOver: (e) => {
        if (!draggingPlayer) return;
        e.preventDefault();
        if (dragOverRecruitBoard !== board.id) setDragOverRecruitBoard(board.id);
      },
      onDragLeave: (e) => {
        if (!e.currentTarget.contains(e.relatedTarget)) setDragOverRecruitBoard(null);
      },
      onDrop: (e) => {
        if (!draggingPlayer) return;
        e.preventDefault();
        e.stopPropagation();
        moveToRecruit(board.id, draggingPlayer.playerId);
      },
    },
  });

  // ---- Players ----

  const handleCreatePlayer = async (boardId, draft, attrs) => {
    setBusyBoardId(boardId);
    try {
      const statusFlag = flags.find((f) => STATUS_FLAG_NAMES.includes(f.name) && f.name === draft.classYear);
      await createPlayer(id, {
        name: draft.name.trim(),
        star_rating: draft.starRating || null,
        archetype: draft.archetype || null,
        overall: draft.overall || null,
        nil_amount: draft.nilAmount === "" ? null : draft.nilAmount,
        class_year: statusFlag ? null : draft.classYear || null,
        dev_trait: draft.devTrait || null,
        recruit_status: draft.recruitStatus || "normal",
        status: "recruit",
        position_board_id: boardId,
        attribute_values: buildAttributePayload(attrs),
        flag_ids: statusFlag ? [statusFlag.id] : [],
      });
      setShowFormBoardId(null);
      await reloadPlayers();
    } catch (err) {
      setError(err.message);
    } finally {
      setBusyBoardId(null);
    }
  };

  const setEditingDraft = (updater) => {
    setEditing((prev) => {
      const next = typeof updater === "function" ? updater(prev) : updater;
      if (!next) return next;
      const nextDraft = { ...next };
      if (nextDraft.flagIds === undefined) nextDraft.flagIds = prev?.flagIds || [];
      nextDraft.attributeValues = sanitizeAttributeMap(nextDraft.attributeValues || prev?.attributeValues || {});
      const targetBoardId =
        nextDraft.boardSelection || nextDraft.boardId || nextDraft.positionBoardId || prev?.boardId || null;
      const targetBoard = boards.find((b) => String(b.id) === String(targetBoardId));
      nextDraft.highlightedAttributes = getBoardHighlightedAttributes(targetBoard);
      return nextDraft;
    });
  };

  const openEdit = (player, boardId, slotNum) => {
    const boardOptions = boards
      .map((b) => {
        const squadName = squadList.find((sq) => String(sq.id) === String(squadIdOf(b)))?.name || "Squad";
        return { id: b.id, sort: sortOrderOf(b), squadId: squadIdOf(b), label: `${squadName} • ${b.name}` };
      })
      .sort((a, b) => Number(a.squadId || 0) - Number(b.squadId || 0) || a.sort - b.sort);

    setEditingDraft({
      id: player.id,
      boardId,
      slotNum,
      name: player.name || "",
      classYear: player.classYear || "",
      devTrait: player.devTrait || "",
      archetype: player.archetype || "",
      overall: player.overall || "",
      nilAmount: player.nilAmount ?? "",
      heightText: player.heightInches ? formatHeight(player.heightInches) : "",
      weightLbs: player.weightLbs ?? "",
      starRating: player.starRating || 3,
      status: player.status || "recruit",
      recruitStatus: getRecruitStatus(player),
      flagIds: (player.flags || []).map((f) => f.id),
      boardSelection: boardId || player.positionBoardId || player.position_board_id || "",
      boardOptions,
      attributeValues: getPlayerAttributes(player),
    });
  };

  const closeEdit = () => setEditing(null);

  const saveEdit = async () => {
    const payload = editing;
    if (!payload) return;
    setBusyBoardId("edit");
    try {
      const isAlumni = payload.status === "graduated" || payload.status === "departed";
      const targetBoardId = payload.boardSelection || payload.boardId || null;
      const boardChanged = targetBoardId && String(targetBoardId) !== String(payload.boardId || "");
      const sourceBoard = boards.find((b) => b.id === payload.boardId);
      const sourceSlot = sourceBoard && getRosterSlots(sourceBoard).find((rs) => playerIdOf(rs) === payload.id);
      const shouldRemoveSlot = isAlumni || boardChanged || payload.status === "recruit";

      await updatePlayer(id, payload.id, {
        name: payload.name,
        class_year: payload.classYear,
        dev_trait: payload.devTrait,
        archetype: payload.archetype,
        overall: payload.overall,
        nil_amount: payload.nilAmount === "" ? null : payload.nilAmount,
        height_inches: parseHeight(payload.heightText || ""),
        weight_lbs: payload.weightLbs === "" ? null : payload.weightLbs,
        star_rating: payload.starRating,
        status: isAlumni ? payload.status : payload.status === "rostered" && !boardChanged ? "rostered" : "recruit",
        recruit_status: payload.recruitStatus || "normal",
        position_board_id: targetBoardId || null,
        attribute_values: buildAttributePayload(payload.attributeValues),
        flag_ids: payload.flagIds || [],
      });
      if (shouldRemoveSlot && sourceSlot) await deleteRosterSlot(sourceBoard.id, sourceSlot.id);
      setBoards(await loadAllBoards());
      await reloadPlayers();
      closeEdit();
    } catch (err) {
      setError(err.message);
    } finally {
      setBusyBoardId(null);
    }
  };

  const deleteEditPlayer = async () => {
    if (!editing) return;
    setBusyBoardId("edit");
    try {
      const board = boards.find((b) => b.id === editing.boardId);
      const slot = board && getRosterSlots(board).find((rs) => playerIdOf(rs) === editing.id);
      if (slot) await deleteRosterSlot(editing.boardId, slot.id);
      await deletePlayer(id, editing.id);
      setBoards(await loadAllBoards());
      await reloadPlayers();
      closeEdit();
    } catch (err) {
      setError(err.message);
    } finally {
      setBusyBoardId(null);
    }
  };

  // ---- Priorities ----

  const handlePriorityChange = async (board, delta) => {
    const next = Math.max(0, (board.priorities || 0) + delta);
    if (next === (board.priorities || 0)) return;
    setPriorityBusyId(board.id);
    setBoards((prev) => prev.map((b) => (b.id === board.id ? { ...b, priorities: next } : b)));
    try {
      await updatePositionBoard(id, board.id, { priorities: next });
    } catch (err) {
      setError(err.message);
      setBoards(await loadAllBoards());
    } finally {
      setPriorityBusyId(null);
    }
  };

  // Clicking a depth number makes it the last starter; clicking the current last starter moves the line up one.
  const handleStarterLine = async (board, num) => {
    const current = Math.max(1, board.startersCount ?? board.starters_count ?? 1);
    const next = num === current && num > 1 ? num - 1 : num;
    if (next === current) return;
    setBoards((prev) => prev.map((b) => (b.id === board.id ? { ...b, startersCount: next } : b)));
    try {
      await updatePositionBoard(id, board.id, { starters_count: next });
    } catch (err) {
      setError(err.message);
      setBoards(await loadAllBoards());
    }
  };

  const handleClearAllPriorities = async () => {
    const toClear = boards.filter((b) => (b.priorities || 0) > 0);
    if (toClear.length === 0) return;
    if (!window.confirm(`Clear priorities for all ${toClear.length} position${toClear.length !== 1 ? "s" : ""}?`)) return;
    try {
      await Promise.all(toClear.map((b) => updatePositionBoard(id, b.id, { priorities: 0 })));
      setBoards(await loadAllBoards());
    } catch (err) {
      setError(err.message);
    }
  };

  const handleSelectBoard = (board) => {
    if (String(squadIdOf(board)) === String(squadId)) {
      const el = cardRefs.current[board.id];
      el?.scrollIntoView({ behavior: "smooth", block: "start" });
      el?.animate(
        [{ boxShadow: "0 0 0 3px rgba(217,119,69,0.8)" }, { boxShadow: "0 0 0 3px rgba(217,119,69,0)" }],
        { duration: 1400, easing: "ease-out" },
      );
    } else {
      navigate(`/teams/${id}/squads/${squadIdOf(board)}`);
    }
  };

  return (
    <div className="space-y-4">
      <SquadHeader
        team={team}
        teamId={id}
        squadId={squadId}
        roster={roster}
        flags={flags}
        players={players}
        lens={lens}
        onLensChange={setLens}
      />

      {error && (
        <div className="flex items-center justify-between gap-3 rounded-lg border border-danger/30 bg-danger/10 px-4 py-2 text-sm text-danger">
          <span>
            <i className="fa-solid fa-triangle-exclamation mr-2" aria-hidden="true" />
            {error}
          </span>
          <button type="button" onClick={() => setError(null)} aria-label="Dismiss">
            <i className="fa-solid fa-xmark" aria-hidden="true" />
          </button>
        </div>
      )}
      {!team && !error && <p className="text-sm text-textSecondary">Loading squad...</p>}

      {boards.length > 0 && (
        <NeedsBoard
          squads={squadList}
          boardsBySquad={boardsBySquad}
          summaries={summaries}
          currentSquadId={squadId}
          lens={lens}
          onSelect={handleSelectBoard}
          onClearPriorities={handleClearAllPriorities}
        />
      )}

      {boards.length > 0 && (
        <SuggestedTargets
          teamId={id}
          boards={boards}
          squads={squadList}
          onChanged={async () => {
            setBoards(await loadAllBoards());
            await reloadPlayers();
          }}
        />
      )}

      <div className="grid items-start gap-3 sm:grid-cols-2 lg:grid-cols-3">
        {sortedBoards.map((board) => (
          <PositionCard
            key={board.id}
            ref={(el) => {
              if (el) cardRefs.current[board.id] = el;
              else delete cardRefs.current[board.id];
            }}
            board={board}
            summary={summaries[board.id]}
            lens={lens}
            slots={getOrderedSlotsForBoard(board)}
            highlightAttrs={getBoardHighlightedAttributes(board)}
            dnd={dndFor(board)}
            busy={busyBoardId === board.id}
            priorityBusy={priorityBusyId === board.id}
            cardDragging={draggingCardId === board.id}
            showForm={showFormBoardId === board.id}
            onToggleForm={() => setShowFormBoardId((prev) => (prev === board.id ? null : board.id))}
            onCreatePlayer={(draft, attrs) => handleCreatePlayer(board.id, draft, attrs)}
            onEditPlayer={(player, slotNum) => openEdit(player, board.id, slotNum)}
            onEditAttributes={() => openAttributeModal(board)}
            onPriorityChange={(delta) => handlePriorityChange(board, delta)}
            onStarterLine={(num) => handleStarterLine(board, num)}
          />
        ))}
      </div>

      <AttributeModal
        draft={attributeModal}
        board={attributeBoard}
        onClose={closeAttributeModal}
        onSave={saveHighlightedAttributes}
        onToggle={toggleAttributeSelection}
        onCustomChange={(value) => setAttributeModal((prev) => ({ ...prev, custom: value }))}
        onAddCustom={addCustomAttribute}
        busy={busyBoardId === attributeModal.boardId}
      />
      <PlayerEditModal
        editing={editing}
        flags={flags}
        onClose={closeEdit}
        onSaveDraft={setEditingDraft}
        onSave={saveEdit}
        onDelete={deleteEditPlayer}
        busy={busyBoardId === "edit"}
      />
    </div>
  );
}

export default SquadBoardPage;
