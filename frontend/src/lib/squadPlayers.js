// Shared vocabulary and roster math for the squad (depth chart) page.

export const archetypeGroups = {
  Quarterback: {
    "Backfield Creator": "BC",
    "Dual Threat": "DT",
    "Pocket Passer": "PP",
    "Pure Runner": "PR",
  },
  Halfback: {
    "Backfield Threat": "BT",
    "Contact Seeker": "CS",
    "East/West Playmaker": "EWP",
    "Elusive Bruiser": "EB",
    "North/South Blocker": "NSB",
    "North/South Receiver": "NSR",
  },
  Fullback: {
    Blocking: "B",
    Utility: "U",
  },
  "Wide Receiver / Tight End": {
    "Contested Specialist": "CS",
    "Elusive Route Runner": "ERR",
    Gadget: "G",
    "Gritty Possession": "GP",
    Possession: "P",
    "Physical Route Runner": "PRR",
    "Pure Blocker": "PB",
    "Route Artist": "RA",
    Speedster: "S",
    "Vertical Threat": "VT",
  },
  "Offensive Line": {
    Agile: "A",
    "Pass Protector": "PP",
    "Raw Strength": "RS",
    "Well Rounded": "WR",
  },
  "Defensive Line": {
    "Edge Setter": "ES",
    "Gap Specialist": "GS",
    "Power Rusher": "PR",
    "Pure Power": "PP",
    "Speed Rusher": "SR",
  },
  Linebacker: {
    Lurker: "L",
    "Signal Caller": "SC",
    Thumper: "T",
  },
  Cornerback: {
    "Boundary Corner": "BC",
    "Bump and Run": "BR",
    Field: "F",
    Zone: "Z",
  },
  Safety: {
    "Box Specialist": "BS",
    "Coverage Specialist": "CS",
    Hybrid: "H",
  },
  "Kicker / Punter": {
    Accurate: "A",
    Power: "P",
  },
};

export const archetypeShort = (longLabel) => {
  for (const group of Object.values(archetypeGroups)) {
    for (const [label, code] of Object.entries(group)) {
      if (label === longLabel || code === longLabel) return code;
    }
  }
  return longLabel || "";
};

export const classYears = ["FR", "FR(RS)", "SO", "SO(RS)", "JR", "JR(RS)", "SR", "SR(RS)"];

export const STATUS_FLAG_OPTIONS = [
  { name: "recruit", label: "Recruit" },
  { name: "commited", label: "Commited" },
];
export const STATUS_FLAG_NAMES = STATUS_FLAG_OPTIONS.map((o) => o.name);

// Flags that mean a player won't be on next year's depth chart.
export const LEAVING_FLAG_NAMES = ["dealbreaker", "draft"];
// Flags that mean the spot needs filling even if the player stays.
export const REPLACE_FLAG_NAMES = ["replace"];

export const devTraitOptions = [
  { value: "normal", label: "Normal" },
  { value: "impact", label: "Impact" },
  { value: "star", label: "Star" },
  { value: "elite", label: "Elite" },
];

export const devTraitMeta = {
  normal: { icon: "fa-lemon", color: "text-textSecondary/40", label: "Normal" },
  impact: { icon: "fa-dumbbell", color: "text-textSecondary/70", label: "Impact" },
  star: { icon: "fa-star", color: "text-warning", label: "Star" },
  elite: { icon: "fa-crown", color: "text-burnt", label: "Elite" },
};

export const defaultAttributeOptions = [
  "speed",
  "strength",
  "awareness",
  "agility",
  "acceleration",
  "catching",
  "route_running",
  "release",
  "throw_power",
  "throw_accuracy",
  "carrying",
  "blocking",
  "pass_block",
  "run_block",
  "tackle",
  "pursuit",
  "play_recognition",
  "man_coverage",
  "zone_coverage",
  "press",
  "kick_power",
  "kick_accuracy",
];

// Class colours, shared by pills, depth bars and the roster composition bar.
export const CLASS_TONES = {
  FR: { hex: "#4C7A4F", label: "Freshmen" },
  SO: { hex: "#7595BA", label: "Sophomores" },
  JR: { hex: "#C99B2B", label: "Juniors" },
  SR: { hex: "#991B1B", label: "Seniors" },
};

export const normalizeAttrKey = (attr = "") =>
  attr
    .trim()
    .replace(/([a-z0-9])([A-Z])/g, "$1_$2")
    .replace(/[\s-]+/g, "_")
    .toLowerCase();

const toCamelFromSnake = (str = "") => str.replace(/_([a-z0-9])/g, (_, c) => c.toUpperCase());

export const humanizeAttr = (attr = "") => attr.replace(/_/g, " ").replace(/\b\w/g, (c) => c.toUpperCase());

// Three-letter labels for the small attribute columns on a row.
export const attrAbbrev = (attr = "") => {
  const words = normalizeAttrKey(attr).split("_").filter(Boolean);
  if (words.length > 1) return words.map((w) => w[0]).join("").toUpperCase().slice(0, 3);
  return (words[0] || "").slice(0, 3).toUpperCase();
};

export const getAttrValueFromMap = (map = {}, key = "") => {
  const normalized = normalizeAttrKey(key);
  const camel = toCamelFromSnake(normalized);
  return map?.[normalized] ?? map?.[camel] ?? map?.[key];
};

export const sanitizeAttributeMap = (map = {}) => {
  const cleaned = {};
  Object.entries(map || {}).forEach(([k, v]) => {
    const key = normalizeAttrKey(k);
    if (key) cleaned[key] = v;
  });
  return cleaned;
};

export const buildAttributePayload = (map = {}) => {
  const payload = {};
  Object.entries(map || {}).forEach(([k, v]) => {
    const key = normalizeAttrKey(k);
    if (!key) return;
    const value = typeof v === "string" ? v.trim() : v;
    if (value === "" || value === null || value === undefined) return;
    const numeric = Number(value);
    payload[key] = Number.isNaN(numeric) ? value : numeric;
  });
  return payload;
};

export const getPlayerAttributes = (player) =>
  sanitizeAttributeMap(player?.attributes || player?.attributeValues || {});

export const getBoardHighlightedAttributes = (board) =>
  board?.highlightedAttributes || board?.highlighted_attributes || [];

export const getRecruitStatus = (player) => player?.recruitStatus ?? player?.recruit_status ?? "normal";

export const flagNames = (player) => (player?.flags || []).map((f) => (f.name || "").toLowerCase());

// "SR(RS)" -> "SR"; recruits/commits -> null.
export const baseClass = (player) => {
  const cls = (player?.classYear ?? player?.class_year ?? "").replace("(RS)", "");
  return CLASS_TONES[cls] ? cls : null;
};

export const isCommit = (player) => flagNames(player).includes("commited");

export const isLeaving = (player) =>
  baseClass(player) === "SR" || flagNames(player).some((n) => LEAVING_FLAG_NAMES.includes(n));

export const needsReplacing = (player) =>
  isLeaving(player) || flagNames(player).some((n) => REPLACE_FLAG_NAMES.includes(n));

// Why a player is leaving, for the little tag on their row.
export const leavingReason = (player) => {
  const names = flagNames(player);
  if (names.includes("draft")) return "Draft";
  if (names.includes("dealbreaker")) return "Dealbreaker";
  if (baseClass(player) === "SR") return "Senior";
  return null;
};

// Shown in the class pill: real class, else Commit/Recruit from the status flag.
export const classLabel = (player) => {
  const cls = player?.classYear || player?.class_year;
  if (cls) return cls;
  if (isCommit(player)) return "Commit";
  if (flagNames(player).includes("recruit")) return "Recruit";
  return null;
};

export const ovrTone = (value) => {
  const n = Number(value);
  if (!Number.isFinite(n) || n <= 0) return "bg-charcoal/10 text-textSecondary dark:bg-white/10";
  if (n >= 90) return "bg-success text-white";
  if (n >= 80) return "bg-olive text-white";
  if (n >= 70) return "bg-warning text-white";
  return "bg-burnt text-white";
};

const ids = (board) => board?.id;
const boardIdOf = (p) => String(p.positionBoardId ?? p.position_board_id ?? "");

export const getRosterSlots = (board) =>
  [...(board?.rosterSlots || board?.roster_slots || [])].sort(
    (a, b) => (a.slotNumber || a.slot_number || 0) - (b.slotNumber || b.slot_number || 0),
  );

const avg = (list) => (list.length ? list.reduce((s, n) => s + n, 0) / list.length : null);
const ovrOf = (p) => {
  const n = Number(p?.overall);
  return Number.isFinite(n) && n > 0 ? n : null;
};

// Everything the needs strip and a position card header want to know about one position.
export function summarizeBoard(board, players) {
  const slots = getRosterSlots(board);
  const slotCount = board.slotsCount || board.slots_count || slots.length || 0;
  const byId = new Map((players || []).map((p) => [String(p.id), p]));
  const depth = slots
    .map((rs) => byId.get(String(rs.playerId || rs.player_id)) || rs.player)
    .filter(Boolean);
  const depthIds = new Set(depth.map((p) => String(p.id)));
  const pool = (players || []).filter(
    (p) => boardIdOf(p) === String(ids(board)) && !depthIds.has(String(p.id)),
  );
  pool.sort((a, b) => Number(isCommit(b)) - Number(isCommit(a)) || (ovrOf(b) || 0) - (ovrOf(a) || 0));
  const commits = pool.filter(isCommit);
  const targets = pool.filter((p) => !isCommit(p));

  const leaving = depth.filter(isLeaving);
  const replace = depth.filter((p) => !isLeaving(p) && needsReplacing(p));
  const empty = Math.max(0, slotCount - depth.length);
  const needs = empty + leaving.length + replace.length;
  const gap = Math.max(0, needs - commits.length);

  const returning = depth.filter((p) => !isLeaving(p));
  const ovrs = depth.map(ovrOf).filter(Boolean);
  const nextOvrs = [...returning, ...commits].map(ovrOf).filter(Boolean);
  const nilTotal = depth.reduce((s, p) => s + (Number(p.nilAmount ?? p.nil_amount) || 0), 0);

  return {
    slotCount,
    depth,
    pool,
    commits,
    targets,
    leaving,
    replace,
    empty,
    needs,
    gap,
    priorities: board.priorities || 0,
    startersCount: Math.max(1, board.startersCount ?? board.starters_count ?? 1),
    // Average of the starting group (just the starter at a one-starter position).
    starterOvr: (() => {
      const n = Math.max(1, board.startersCount ?? board.starters_count ?? 1);
      const vals = depth.slice(0, n).map(ovrOf).filter(Boolean);
      const mean = avg(vals);
      return mean == null ? null : n === 1 ? mean : Math.round(mean * 10) / 10;
    })(),
    avgOvr: avg(ovrs),
    nextAvgOvr: avg(nextOvrs),
    nilTotal,
  };
}

// Team-wide counts for the header.
export function summarizeRoster(players) {
  const list = players || [];
  const byClass = { SR: [], JR: [], SO: [], FR: [] };
  const commits = [];
  const recruits = [];
  list.forEach((p) => {
    if (isCommit(p)) return commits.push(p);
    if (flagNames(p).includes("recruit")) return recruits.push(p);
    const cls = baseClass(p);
    if (cls) byClass[cls].push(p);
  });
  const rostered = Object.values(byClass).flat();
  const nil = (arr) => arr.reduce((s, p) => s + (Number(p.nilAmount ?? p.nil_amount) || 0), 0);
  const leaving = rostered.filter(isLeaving);
  return {
    byClass,
    rostered,
    commits,
    recruits,
    leaving,
    onBoards: list.filter((p) => p.status === "recruit").length,
    nil,
    projected: rostered.length - leaving.length + commits.length,
  };
}
