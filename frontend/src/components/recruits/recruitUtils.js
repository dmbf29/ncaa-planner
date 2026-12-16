// Shared rules for the Recruits page: what counts as real interest, how dealbreaker grades are read, and which
// Status bucket a recruit is in.

// A school's influence on a recruit only means much once it's real: most schools on a top 5 have a token 25-50
// (Marshall alone is on ~2,000 lists that way), so "strong" starts at 100, and a lead counts once it's by 50.
export const STRONG_INFLUENCE = 100;
export const LEAD_MARGIN = 50;

// School grades, worst to best. A school's grade on a recruit's dealbreaker is a lean, not a lock (schools graded D
// or F on it still build real influence), so "fits" starts at B-, and the filter only narrows the list.
export const LETTERS = ["F", "D-", "D", "D+", "C-", "C", "C+", "B-", "B", "B+", "A-", "A", "A+"];
export const FIT_CUTOFF = "B-";
export const letterScore = (letter) => (letter ? LETTERS.indexOf(letter) : -1);

export const CLASS_LABELS = { HS: "High school", "JC (SO)": "JUCO sophomore", "JC (JR)": "JUCO junior" };
export const isJuco = (recruit) => (recruit.classYear ?? "").startsWith("JC");

// The school out in front (null when nobody has influence yet) and by how much over the next one.
export const leaderOf = (recruit) => {
  const [first, second] = recruit.topSchools ?? [];
  if (!first || first.influence <= 0) return null;
  return { ...first, margin: first.influence - (second?.influence ?? 0) };
};

// The user team entries on a recruit's top 5: one team's when a team is picked, else every coached school's.
export const userEntries = (recruit, team) => (recruit.topSchools ?? []).filter((school) => (team ? school.name === team : school.coached));

// Whether the Interest filter keeps a recruit: a user team (or the picked one) is on his list, has strong
// influence, or leads by a real margin.
export const matchesInterest = (recruit, level, team) => {
  if (level === "all") return true;
  const entries = userEntries(recruit, team);
  if (level === "onList") return entries.length > 0;
  if (level === "strong") return entries.some((school) => school.influence >= STRONG_INFLUENCE);
  const leader = leaderOf(recruit);
  return level === "leading" && leader != null && entries.some((school) => school.name === leader.name) && leader.margin >= LEAD_MARGIN;
};

// The user team grade the row and the Fit filter use: the Interest team's, else the best of the user teams'.
export const fitFor = (recruit, team) => {
  const fits = recruit.fits ?? {};
  if (team) return fits[team] ? { team, letter: fits[team] } : null;
  const best = Object.entries(fits).sort(([, a], [, b]) => letterScore(b) - letterScore(a))[0];
  return best ? { team: best[0], letter: best[1] } : null;
};

export const COMMITTED_STAGES = new Set([4, 5]);
// EA's "Top 10" stage: the recruit has a list of schools they prefer, but nothing is locked, so anyone can sign them.
export const OPEN_STAGE = 0;

// Which bucket of the Status filter a recruit falls in: signed (saved here or in the latest status), committed
// (soft or hard), open (anyone can still sign them), or narrowed (Top 5, Top 3 or Battle). A recruit the status
// doesn't list falls in no bucket.
export const statusGroup = (recruit) => {
  if (recruit.signedWith) return "signed";
  const stage = recruit.status?.stage;
  if (COMMITTED_STAGES.has(stage)) return "committed";
  if (stage === OPEN_STAGE) return "open";
  if (stage != null) return "narrowed";
  return null;
};
