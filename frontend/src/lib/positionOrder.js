// Depth-chart order for position lists: offense, then defense, then special teams. A position not listed
// (a recruit's "ATH", still undecided) sorts after these.
export const POSITION_ORDER = [
  "QB", "HB", "FB", "WR", "TE", "LT", "RT", "LG", "RG", "C", "LEDG", "REDG",
  "DT", "SAM", "MIKE", "WILL", "CB", "FS", "SS", "K", "P",
];

export const positionRank = (pos) => {
  const i = POSITION_ORDER.indexOf(pos);
  return i === -1 ? POSITION_ORDER.length : i;
};

export const comparePositions = (a, b) => positionRank(a) - positionRank(b) || a.localeCompare(b);
