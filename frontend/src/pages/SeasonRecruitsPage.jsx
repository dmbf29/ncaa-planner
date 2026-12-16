import { Fragment, useEffect, useMemo, useState } from "react";
import { Link, useParams } from "react-router-dom";
import PageHeader from "../components/PageHeader";
import Card from "../components/Card";
import MultiSelect from "../components/MultiSelect";
import { fetchRecruitHistory, fetchRecruitSigningTeams, fetchSeason, fetchSeasonRecruits, signRecruit } from "../lib/apiClient";
import { formatHeight, parseHeight } from "../lib/height";
import { comparePositions } from "../lib/positionOrder";
import useWatchlist from "../lib/useWatchlist";

// The pool is ~4,100 recruits, so only this many rows are painted at a time; "Show more" adds another page.
const PAGE_SIZE = 100;

const inputClass =
  "w-full rounded-md border border-border bg-white px-2 py-1.5 text-sm text-textPrimary focus:border-burnt focus:outline-none dark:border-darkborder dark:bg-darksurface dark:text-white";

const labelClass = "block space-y-1 text-xs font-semibold uppercase tracking-wide text-textSecondary";

// Text columns sort A→Z by default; ranks too (1 is best). Stars, height and weight sort high→low.
const ASCENDING_BY_DEFAULT = new Set(["name", "position", "archetype", "hometown", "pipeline", "rank", "stateRank", "positionRank", "dealbreaker"]);

const SORT_OPTIONS = [
  { field: "rank", label: "National rank" },
  { field: "stars", label: "Stars" },
  { field: "name", label: "Name" },
  { field: "position", label: "Position" },
  { field: "archetype", label: "Archetype" },
  { field: "heightInches", label: "Height" },
  { field: "weightLbs", label: "Weight" },
  { field: "stateRank", label: "State rank" },
  { field: "positionRank", label: "Position rank" },
  { field: "leaderInfluence", label: "Top influence" },
  { field: "userInfluence", label: "User team influence" },
  { field: "desiredNil", label: "NIL ask" },
  { field: "fitScore", label: "Dealbreaker fit" },
];

// A school's influence on a recruit only means much once it's real: most schools on a top 5 have a token 25-50
// (Marshall alone is on ~2,000 lists that way), so "strong" starts at 100, and a lead counts once it's by 50.
const STRONG_INFLUENCE = 100;
const LEAD_MARGIN = 50;

// School grades, worst to best. A school's grade on a recruit's dealbreaker is a lean, not a lock (schools graded D
// or F on it still build real influence), so "fits" starts at B-, and the filter only narrows the list.
const LETTERS = ["F", "D-", "D", "D+", "C-", "C", "C+", "B-", "B", "B+", "A-", "A", "A+"];
const FIT_CUTOFF = "B-";
const letterScore = (letter) => (letter ? LETTERS.indexOf(letter) : -1);

// The user team grade the Fit column and filter use: the Interest team's, else the best of the user teams'.
const fitFor = (recruit, team) => {
  const fits = recruit.fits ?? {};
  if (team) return fits[team] ? { team, letter: fits[team] } : null;
  const best = Object.entries(fits).sort(([, a], [, b]) => letterScore(b) - letterScore(a))[0];
  return best ? { team: best[0], letter: best[1] } : null;
};

function FitBadge({ letter, title }) {
  if (!letter) return <span className="text-textSecondary">—</span>;
  const score = letterScore(letter);
  const tone = score >= letterScore(FIT_CUTOFF) ? "bg-success/10 text-success" : score >= letterScore("C-") ? "bg-warning/10 text-warning" : "bg-danger/10 text-danger";
  return (
    <span className={`inline-block min-w-[2rem] rounded px-1.5 py-px text-center text-xs font-bold tabular-nums ${tone}`} title={title}>
      {letter}
    </span>
  );
}

const CLASS_LABELS = { HS: "HS", "JC (SO)": "JUCO (SO)", "JC (JR)": "JUCO (JR)" };

// The school out in front (null when nobody has influence yet) and by how much over the next one.
const leaderOf = (recruit) => {
  const [first, second] = recruit.topSchools ?? [];
  if (!first || first.influence <= 0) return null;
  return { ...first, margin: first.influence - (second?.influence ?? 0) };
};

// The user team entries on a recruit's top 5: one team's when a team is picked, else every coached school's.
const userEntries = (recruit, team) => (recruit.topSchools ?? []).filter((school) => (team ? school.name === team : school.coached));

// Whether the Interest filter keeps a recruit: a user team (or the picked one) is on his list, has strong
// influence, or leads by a real margin.
const matchesInterest = (recruit, level, team) => {
  if (level === "all") return true;
  const entries = userEntries(recruit, team);
  if (level === "onList") return entries.length > 0;
  if (level === "strong") return entries.some((school) => school.influence >= STRONG_INFLUENCE);
  const leader = leaderOf(recruit);
  return level === "leading" && leader != null && entries.some((school) => school.name === leader.name) && leader.margin >= LEAD_MARGIN;
};

const emptyFilters = () => ({
  search: "",
  positions: [],
  stars: [],
  states: [],
  archetypes: [],
  pipelines: [],
  dealbreakers: [],
  fit: "all",
  classYear: "all",
  interest: "all",
  interestTeam: "",
  status: "all",
  pool: "all",
  minHeight: "",
  maxHeight: "",
  minWeight: "",
  maxWeight: "",
});

const toOptions = (values) => values.map((value) => ({ value: String(value), label: String(value) }));

function SortableTh({ label, field, sort, onSort, align = "left" }) {
  const active = sort.field === field;
  return (
    <th className={`px-3 py-2 ${align === "right" ? "text-right" : align === "center" ? "text-center" : "text-left"}`}>
      <button
        type="button"
        onClick={() => onSort(field)}
        className={`inline-flex items-center gap-1 uppercase tracking-wide hover:text-textPrimary dark:hover:text-white ${active ? "text-textPrimary dark:text-white" : ""}`}
      >
        <span className="whitespace-nowrap">{label}</span>
        {active && <span className="text-[10px]">{sort.direction === "asc" ? "▲" : "▼"}</span>}
      </button>
    </th>
  );
}

function Stars({ count }) {
  return (
    <span className="whitespace-nowrap text-warning" title={`${count} stars`}>
      {"★".repeat(count)}
      <span className="text-textSecondary/30">{"★".repeat(Math.max(5 - count, 0))}</span>
    </span>
  );
}

const COMMITTED_STAGES = new Set([4, 5]);
// EA's "Top 10" stage: the recruit has a list of schools they prefer, but nothing is locked, so anyone can sign them.
const OPEN_STAGE = 0;

// Which bucket of the Status filter a recruit falls in: signed (saved here or in the latest status), committed
// (soft or hard), open (anyone can still sign them), or narrowed (Top 5, Top 3 or Battle: only the schools on
// that list, which the API doesn't name). A recruit the status doesn't list falls in no bucket.
const statusGroup = (recruit) => {
  if (recruit.signedWith) return "signed";
  const stage = recruit.status?.stage;
  if (COMMITTED_STAGES.has(stage)) return "committed";
  if (stage === OPEN_STAGE) return "open";
  if (stage != null) return "narrowed";
  return null;
};

// Where the recruit stands: "Signed · Team" (your teams in bold), "Hard commit · Team", or their recruiting
// stage ("Open", "Top 5", "Battle") from Dynasty Rewired's latest weekly status.
function StatusBadge({ recruit }) {
  if (recruit.signedWith) {
    return (
      <span className={`inline-block whitespace-nowrap rounded-full bg-success/10 px-2 py-0.5 text-xs text-success ${recruit.signedByUser ? "font-bold" : "font-semibold"}`}>
        Signed · {recruit.signedWith}
      </span>
    );
  }
  const status = recruit.status;
  if (!status) return <span className="text-textSecondary">—</span>;
  if (COMMITTED_STAGES.has(status.stage)) {
    return (
      <span className="inline-block whitespace-nowrap rounded-full bg-warning/10 px-2 py-0.5 text-xs font-semibold text-warning">
        {status.label}{status.school ? ` · ${status.school}` : ""}
      </span>
    );
  }
  return <span className="whitespace-nowrap text-xs text-textSecondary">{status.label}</span>;
}

// Who's out in front: the leading school and its influence (a user team in bold), "Tied" when nobody leads.
function LeaderCell({ recruit }) {
  const leader = leaderOf(recruit);
  if (!leader) return <span className="text-textSecondary">—</span>;
  if (leader.margin === 0) return <span className="whitespace-nowrap text-xs text-textSecondary">Tied · {leader.influence}</span>;
  return (
    <span className={`whitespace-nowrap text-xs ${leader.coached ? "font-bold text-burnt" : "text-textPrimary dark:text-white"}`} title={`Leads by ${leader.margin}`}>
      {leader.name} <span className="font-normal tabular-nums text-textSecondary">{leader.influence}</span>
    </span>
  );
}

// The recruit's top 5 as bars scaled to the leader, user teams highlighted, with what each school added this week.
function TopSchools({ schools, basis }) {
  const max = Math.max(1, ...schools.map((school) => school.influence));
  return (
    <ol className="space-y-1">
      {schools.map((school, index) => (
        <li key={school.name} className="grid grid-cols-[1rem_8rem_1fr_5.5rem_2rem] items-center gap-2 text-xs">
          <span className="tabular-nums text-textSecondary">{index + 1}</span>
          <span className={`truncate ${school.coached ? "font-bold text-burnt" : "text-textPrimary dark:text-white"}`}>{school.name}</span>
          <span className="h-2 rounded-full bg-border/50 dark:bg-darkborder">
            <span
              className={`block h-2 rounded-full ${school.coached ? "bg-burnt" : "bg-olive/70"}`}
              style={{ width: `${(school.influence / max) * 100}%` }}
            />
          </span>
          <span className="text-right tabular-nums text-textSecondary">
            {school.influence}
            {school.gain > 0 && school.gain !== school.influence && <span className="text-success"> +{school.gain}</span>}
          </span>
          <span className="text-right">{school.fit && <FitBadge letter={school.fit} title={`${school.name}'s grade on ${basis}`} />}</span>
        </li>
      ))}
    </ol>
  );
}

// The saved weekly snapshots (league sync, Recruit Interest), one line a week: stage, leader, and where each user
// team on the list stood.
function InterestHistory({ dynastyId, seasonId, prospectKey }) {
  const [snapshots, setSnapshots] = useState(null);
  const [error, setError] = useState(null);

  useEffect(() => {
    fetchRecruitHistory(dynastyId, seasonId, prospectKey)
      .then((data) => setSnapshots(data.snapshots))
      .catch((err) => setError(err.message));
  }, [dynastyId, seasonId, prospectKey]);

  if (error) return <p className="text-xs text-danger">{error}</p>;
  if (!snapshots) return <p className="text-xs text-textSecondary">Loading history…</p>;
  if (snapshots.length === 0) return <p className="text-xs text-textSecondary">No weeks saved yet (League Sync → Recruit Interest).</p>;
  return (
    <ul className="space-y-0.5 text-xs">
      {snapshots.map((snapshot) => {
        const [first] = snapshot.topSchools;
        const mine = snapshot.topSchools.map((school, index) => ({ ...school, place: index + 1 })).filter((school) => school.coached);
        return (
          <li key={snapshot.label} className="text-textSecondary">
            <span className="font-semibold text-textPrimary dark:text-white">{snapshot.label}</span>
            {" · "}{snapshot.committedTo ? `${snapshot.stage} · ${snapshot.committedTo}` : snapshot.stage}
            {first && first.influence > 0 && ` · ${first.name} ${first.influence}`}
            {mine.length > 0 && (
              <span className="text-burnt"> · {mine.map((school) => `${school.name} ${school.influence} (#${school.place})`).join(", ")}</span>
            )}
          </li>
        );
      })}
      {snapshots.length === 1 && <li className="pt-1 text-textSecondary/70">Week-to-week movement shows up once the next week is saved.</li>}
    </ul>
  );
}

// The expanded view of a recruit: what he wants, his top 5, and how it moved week to week.
function RecruitDetail({ recruit, dynastyId, seasonId }) {
  const facts = [
    ["Class", CLASS_LABELS[recruit.classYear] ?? recruit.classYear],
    ["Dealbreaker", recruit.dealbreaker],
    ["NIL ask", recruit.desiredNil ? recruit.desiredNil.toLocaleString() : recruit.desiredNil === 0 ? "None" : null],
    ["Hometown", recruit.hometown ? `${recruit.hometown}, ${recruit.state}` : null],
  ].filter(([, value]) => value != null && value !== "");
  return (
    <div className="grid max-w-[52rem] gap-4 md:grid-cols-[minmax(0,1fr)_minmax(0,1fr)]">
      <div className="space-y-3">
        <dl className="flex flex-wrap gap-x-5 gap-y-1 text-xs">
          {facts.map(([label, value]) => (
            <div key={label}>
              <dt className="inline font-semibold uppercase tracking-wide text-textSecondary">{label} </dt>
              <dd className="inline text-textPrimary dark:text-white">{value}</dd>
            </div>
          ))}
        </dl>
        {recruit.fits && (
          <div className="space-y-1">
            <p className="text-xs text-textSecondary">
              Your teams&rsquo; grade on his dealbreaker{recruit.fitBasis && recruit.fitBasis !== recruit.dealbreaker ? ` (${recruit.fitBasis})` : ""}:
            </p>
            <div className="flex flex-wrap gap-x-3 gap-y-1 text-xs">
              {Object.entries(recruit.fits).map(([team, letter]) => (
                <span key={team} className="inline-flex items-center gap-1 text-textPrimary dark:text-white">
                  {team} <FitBadge letter={letter} />
                </span>
              ))}
            </div>
          </div>
        )}
        {recruit.topSchools?.length > 0 ? <TopSchools schools={recruit.topSchools} basis={recruit.fitBasis} /> : <p className="text-xs text-textSecondary">No top schools from the league data.</p>}
      </div>
      <div>
        <p className="mb-1 text-xs font-semibold uppercase tracking-wide text-textSecondary">Week by week</p>
        {recruit.prospectKey ? (
          <InterestHistory dynastyId={dynastyId} seasonId={seasonId} prospectKey={recruit.prospectKey} />
        ) : (
          <p className="text-xs text-textSecondary">Not available from this league source.</p>
        )}
      </div>
    </div>
  );
}

// The owner's team picker and Sign button, for a recruit nobody has signed yet: the weekly status can lag
// behind the game, so a signing can still be recorded by hand.
function Signing({ recruit, teams, onSign }) {
  const [collegeId, setCollegeId] = useState("");
  const [saving, setSaving] = useState(false);

  if (recruit.signedWith) return null;
  const sign = async () => {
    setSaving(true);
    await onSign(recruit, Number(collegeId));
    setSaving(false);
  };

  return (
    <div className="flex items-center gap-2">
      <select value={collegeId} onChange={(e) => setCollegeId(e.target.value)} className={`${inputClass} min-w-0 flex-1 md:w-36 md:flex-none`} aria-label={`Team for ${recruit.name}`}>
        <option value="">Team…</option>
        {teams.map((team) => (
          <option key={team.collegeId} value={team.collegeId}>{team.name}</option>
        ))}
      </select>
      <button
        type="button"
        onClick={sign}
        disabled={!collegeId || saving}
        className="rounded-md bg-burnt px-3 py-1.5 text-xs font-semibold text-white disabled:cursor-not-allowed disabled:opacity-60"
      >
        {saving ? "Saving…" : "Sign"}
      </button>
    </div>
  );
}

function WatchStar({ watched, onToggle }) {
  return (
    <button
      type="button"
      onClick={onToggle}
      title={watched ? "Remove from watchlist" : "Add to watchlist"}
      aria-pressed={watched}
      className={`text-lg leading-none ${watched ? "text-warning" : "text-textSecondary/40 hover:text-warning"}`}
    >
      {watched ? "★" : "☆"}
    </button>
  );
}

// Mobile row: rank and watch star in a left rail, then three tight lines (name + position, build, where they're
// from + status). The owner's team picker stays folded behind a "Sign" link so it doesn't double every row.
function RecruitCard({ recruit, teams, onSign, watched, onToggleWatch, dynastyId, seasonId, fitLabel }) {
  const [signingOpen, setSigningOpen] = useState(false);
  const [detailOpen, setDetailOpen] = useState(false);
  const canSign = teams != null && !recruit.signedWith;
  const build = [recruit.archetype, formatHeight(recruit.heightInches), recruit.weightLbs ? `${recruit.weightLbs} lbs` : null].filter(Boolean).join(" · ");
  return (
    <div className="flex gap-3 px-3 py-2">
      <div className="flex w-8 shrink-0 flex-col items-center gap-1 pt-0.5">
        <span className="text-sm font-bold tabular-nums text-textSecondary">{recruit.rank}</span>
        <WatchStar watched={watched} onToggle={onToggleWatch} />
      </div>
      <div className="min-w-0 flex-1 space-y-0.5">
        <div className="flex items-center justify-between gap-2">
          <p className="flex min-w-0 items-center gap-1.5">
            <span className="truncate font-semibold text-textPrimary dark:text-white">{recruit.name}</span>
            <span className="shrink-0 rounded bg-charcoal/10 px-1.5 py-px text-[11px] font-bold text-charcoal dark:bg-white/10 dark:text-white">{recruit.position}</span>
          </p>
          <span className="shrink-0 text-sm font-semibold text-warning" title={`${recruit.stars} stars`}>{recruit.stars}★</span>
        </div>
        <div className="flex items-center justify-between gap-2 text-xs text-textSecondary">
          <span className="truncate">{build}</span>
          {canSign && (
            <button type="button" onClick={() => setSigningOpen((open) => !open)} className="shrink-0 font-semibold text-burnt">
              {signingOpen ? "Cancel" : "Sign"}
            </button>
          )}
        </div>
        <div className="flex items-center justify-between gap-2 text-xs text-textSecondary">
          <span className="truncate">
            {recruit.pipeline} · St {recruit.stateRank} · Pos {recruit.positionRank}
          </span>
          <span className="min-w-0 shrink-0 max-w-[55%] text-right [&>span]:max-w-full [&>span]:truncate [&>span]:align-bottom">
            <StatusBadge recruit={recruit} />
          </span>
        </div>
        <div className="flex items-center justify-between gap-2 text-xs text-textSecondary">
          <span className="flex min-w-0 items-center gap-2 truncate">
            <LeaderCell recruit={recruit} />
            {recruit.fitLetter && <span className="shrink-0">{fitLabel} <FitBadge letter={recruit.fitLetter} title={`${recruit.fitTeam}'s grade on ${recruit.fitBasis}`} /></span>}
          </span>
          <button type="button" onClick={() => setDetailOpen((open) => !open)} aria-expanded={detailOpen} className="shrink-0 font-semibold text-burnt">
            {detailOpen ? "Hide" : "Interest"}
          </button>
        </div>
        {detailOpen && (
          <div className="pt-2">
            <RecruitDetail recruit={recruit} dynastyId={dynastyId} seasonId={seasonId} />
          </div>
        )}
        {canSign && signingOpen && (
          <div className="pt-1.5">
            <Signing recruit={recruit} teams={teams} onSign={onSign} />
          </div>
        )}
      </div>
    </div>
  );
}

function SeasonRecruitsPage() {
  const { dynastyId, seasonId } = useParams();
  const [data, setData] = useState(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState(null);
  const [filters, setFilters] = useState(emptyFilters);
  const [filtersOpen, setFiltersOpen] = useState(false);
  const [sort, setSort] = useState({ field: "rank", direction: "asc" });
  const [shownCount, setShownCount] = useState(PAGE_SIZE);
  const [expanded, setExpanded] = useState(() => new Set());
  // The signed-in owner's coached teams, and the week a signing is recorded in; null for everyone else.
  const [teams, setTeams] = useState(null);
  const [weekNumber, setWeekNumber] = useState(null);
  const [notice, setNotice] = useState(null);
  const showSigning = teams != null;
  // Recruit ranks are only stable within a class, so each season keeps its own list.
  const [watchlist, toggleWatch] = useWatchlist(`recruit-watchlist:${dynastyId}:${seasonId}`);

  useEffect(() => {
    setLoading(true);
    setError(null);
    fetchSeasonRecruits(dynastyId, seasonId)
      .then(setData)
      .catch((err) => setError(err.message))
      .finally(() => setLoading(false));
  }, [dynastyId, seasonId]);

  useEffect(() => {
    if (!localStorage.getItem("jwt")) return;
    Promise.all([fetchRecruitSigningTeams(dynastyId, seasonId), fetchSeason(dynastyId, seasonId)])
      .then(([signing, season]) => {
        setTeams(signing.teams);
        setWeekNumber(season.currentWeekNumber);
      })
      .catch(() => setTeams(null)); // signed in, but not this dynasty's owner
  }, [dynastyId, seasonId]);

  const setFilter = (key, value) => {
    setFilters((prev) => ({ ...prev, [key]: value }));
    setShownCount(PAGE_SIZE);
  };

  // Each recruit with the derived numbers the table sorts by: the leader's influence, and the best user team's (or
  // the Interest team's, when one is picked).
  const recruits = useMemo(
    () =>
      (data?.recruits ?? []).map((recruit) => {
        const mine = userEntries(recruit, filters.interestTeam).map((school) => school.influence);
        const fit = fitFor(recruit, filters.interestTeam);
        return {
          ...recruit,
          leaderInfluence: leaderOf(recruit)?.influence ?? null,
          userInfluence: mine.length ? Math.max(...mine) : null,
          fitTeam: fit?.team ?? null,
          fitLetter: fit?.letter ?? null,
          fitScore: fit ? letterScore(fit.letter) : null,
        };
      }),
    [data, filters.interestTeam],
  );
  const dealbreakerOptions = useMemo(() => toOptions([...new Set(recruits.map((r) => r.dealbreaker))].filter(Boolean).sort()), [recruits]);
  const hasInterest = recruits.some((r) => r.topSchools?.length > 0);
  const hasFits = recruits.some((r) => r.fits);
  const positionOptions = useMemo(() => toOptions([...new Set(recruits.map((r) => r.position))].filter(Boolean).sort(comparePositions)), [recruits]);
  const starOptions = useMemo(() => [5, 4, 3, 2, 1].map((n) => ({ value: String(n), label: `${n}★` })), []);
  const stateOptions = useMemo(() => toOptions([...new Set(recruits.map((r) => r.state))].filter(Boolean).sort()), [recruits]);
  const archetypeOptions = useMemo(() => toOptions([...new Set(recruits.map((r) => r.archetype))].filter(Boolean).sort()), [recruits]);
  const pipelineOptions = useMemo(() => toOptions([...new Set(recruits.map((r) => r.pipeline))].filter(Boolean).sort()), [recruits]);

  const filtered = useMemo(() => {
    const search = filters.search.trim().toLowerCase();
    const minHeight = parseHeight(filters.minHeight);
    const maxHeight = parseHeight(filters.maxHeight);
    const minWeight = filters.minWeight === "" ? null : Number(filters.minWeight);
    const maxWeight = filters.maxWeight === "" ? null : Number(filters.maxWeight);

    const rows = recruits.filter((r) => {
      if (search && !r.name.toLowerCase().includes(search)) return false;
      if (filters.positions.length && !filters.positions.includes(r.position)) return false;
      if (filters.stars.length && !filters.stars.includes(String(r.stars))) return false;
      if (filters.states.length && !filters.states.includes(r.state)) return false;
      if (filters.archetypes.length && !filters.archetypes.includes(r.archetype)) return false;
      if (filters.pipelines.length && !filters.pipelines.includes(r.pipeline)) return false;
      if (filters.dealbreakers.length && !filters.dealbreakers.includes(r.dealbreaker)) return false;
      if (filters.classYear === "hs" && r.classYear !== "HS") return false;
      if (filters.classYear === "juco" && !(r.classYear ?? "").startsWith("JC")) return false;
      if (!matchesInterest(r, filters.interest, filters.interestTeam)) return false;
      if (filters.fit === "fits" && !(r.fitScore >= letterScore(FIT_CUTOFF))) return false;
      if (filters.fit === "poor" && !(r.fitScore != null && r.fitScore < letterScore(FIT_CUTOFF))) return false;
      if (filters.pool === "watchlist" && !watchlist.has(r.rank)) return false;
      if (filters.status === "userTeams" && !r.signedByUser) return false;
      if (filters.status.startsWith("team:") && r.signedWith !== filters.status.slice(5)) return false;
      if (["open", "narrowed", "committed", "signed"].includes(filters.status) && statusGroup(r) !== filters.status) return false;
      if (minHeight != null && (r.heightInches ?? -1) < minHeight) return false;
      if (maxHeight != null && (r.heightInches == null || r.heightInches > maxHeight)) return false;
      if (minWeight != null && (r.weightLbs ?? -1) < minWeight) return false;
      if (maxWeight != null && (r.weightLbs == null || r.weightLbs > maxWeight)) return false;
      return true;
    });

    const dir = sort.direction === "asc" ? 1 : -1;
    return rows.sort((a, b) => {
      const av = a[sort.field];
      const bv = b[sort.field];
      if (av == null && bv == null) return 0;
      if (av == null) return 1;
      if (bv == null) return -1;
      return (typeof av === "string" ? av.localeCompare(bv) : av - bv) * dir;
    });
  }, [recruits, filters, sort, watchlist]);

  const toggleExpanded = (rank) =>
    setExpanded((prev) => {
      const next = new Set(prev);
      if (next.has(rank)) next.delete(rank);
      else next.add(rank);
      return next;
    });

  const toggleSort = (field) =>
    setSort((prev) =>
      prev.field === field
        ? { field, direction: prev.direction === "asc" ? "desc" : "asc" }
        : { field, direction: ASCENDING_BY_DEFAULT.has(field) ? "asc" : "desc" },
    );

  const shown = filtered.slice(0, shownCount);
  const activeFilterCount = Object.entries(filters).filter(([key, value]) =>
    ["status", "pool", "interest", "classYear", "fit"].includes(key) ? value !== "all" : Array.isArray(value) ? value.length > 0 : value !== "",
  ).length;

  const sign = async (recruit, collegeId) => {
    setNotice(null);
    setError(null);
    try {
      const result = await signRecruit(dynastyId, seasonId, recruit.rank, collegeId, weekNumber);
      setData((prev) => ({
        ...prev,
        recruits: prev.recruits.map((item) =>
          item.rank === recruit.rank ? { ...item, signedWith: result.signedWith, signingSaved: true, signedByUser: true } : item,
        ),
      }));
      setNotice(`${recruit.name} signed with ${result.signedWith}.`);
    } catch (err) {
      setError(err.message);
    }
  };

  return (
    <div className="mx-auto max-w-6xl">
      <PageHeader
        eyebrow={data ? `${data.season.year} Recruit Class` : undefined}
        title="Recruits"
        actions={
          <Link
            to={`/dynasty/${dynastyId}/seasons/${seasonId}`}
            className="rounded-md border border-border px-3 py-2 text-sm text-charcoal transition hover:bg-border/30 dark:border-darkborder dark:text-white dark:hover:bg-white/10"
          >
            &larr; Back to Dashboard
          </Link>
        }
      />

      {loading && <p className="text-sm text-textSecondary">Loading the recruit pool (the first load can take a few seconds)...</p>}
      {error && <p className="text-sm text-danger">{error}</p>}
      {notice && <p className="mb-4 rounded-md bg-success/10 px-3 py-2 text-sm text-success">{notice}</p>}

      {data && (
        <div className="space-y-4">
          <Card className="p-4">
            <button
              type="button"
              onClick={() => setFiltersOpen((open) => !open)}
              aria-expanded={filtersOpen}
              className="flex w-full items-center justify-between rounded-md border border-border px-3 py-2 text-sm font-semibold text-charcoal md:hidden dark:border-darkborder dark:text-white"
            >
              <span>Filters{activeFilterCount ? ` (${activeFilterCount} active)` : ""}</span>
              <i className={`fa-solid ${filtersOpen ? "fa-chevron-up" : "fa-chevron-down"}`} />
            </button>

            <div className={`${filtersOpen ? "mt-3" : "hidden"} md:mt-0 md:block`}>
              <div className="grid grid-cols-2 gap-3 lg:grid-cols-3">
                <label className={`${labelClass} col-span-2 lg:col-span-1`}>
                  <span>Search name</span>
                  <input type="text" value={filters.search} onChange={(e) => setFilter("search", e.target.value)} placeholder="Recruit name" autoComplete="off" data-1p-ignore className={inputClass} />
                </label>
                <label className={`${labelClass} col-span-2 lg:col-span-1`}>
                  <span>Show</span>
                  <select value={filters.pool} onChange={(e) => setFilter("pool", e.target.value)} className={inputClass}>
                    <option value="all">All recruits</option>
                    <option value="watchlist">Watchlist ({watchlist.size.toLocaleString()})</option>
                  </select>
                </label>
                <label className={`${labelClass} col-span-2 lg:col-span-1`}>
                  <span>Status</span>
                  <select value={filters.status} onChange={(e) => setFilter("status", e.target.value)} className={inputClass}>
                    <option value="all">All recruits</option>
                    <option value="open">Open</option>
                    <option value="narrowed">Top 5 / Top 3 / Battle</option>
                    <option value="committed">Committed</option>
                    <option value="signed">Signed</option>
                    <option value="userTeams">Signed by user teams</option>
                    {(data.userTeams ?? []).map((team) => (
                      <option key={team} value={`team:${team}`}>Signed by {team}</option>
                    ))}
                  </select>
                </label>
                {hasInterest && (
                  <>
                    <label className={labelClass}>
                      <span>Interest</span>
                      <select value={filters.interest} onChange={(e) => setFilter("interest", e.target.value)} className={inputClass}>
                        <option value="all">All recruits</option>
                        <option value="onList">On his top 5</option>
                        <option value="strong">{STRONG_INFLUENCE}+ influence</option>
                        <option value="leading">Leading by {LEAD_MARGIN}+</option>
                      </select>
                    </label>
                    <label className={labelClass}>
                      <span>Interest from</span>
                      <select value={filters.interestTeam} onChange={(e) => setFilter("interestTeam", e.target.value)} className={inputClass}>
                        <option value="">Any user team</option>
                        {(data.userTeams ?? []).map((team) => (
                          <option key={team} value={team}>{team}</option>
                        ))}
                      </select>
                    </label>
                    <label className={labelClass}>
                      <span>Class</span>
                      <select value={filters.classYear} onChange={(e) => setFilter("classYear", e.target.value)} className={inputClass}>
                        <option value="all">HS and JUCO</option>
                        <option value="hs">High school</option>
                        <option value="juco">JUCO</option>
                      </select>
                    </label>
                    {hasFits && (
                      <label className={labelClass}>
                        <span>Dealbreaker fit</span>
                        <select value={filters.fit} onChange={(e) => setFilter("fit", e.target.value)} className={inputClass}>
                          <option value="all">All recruits</option>
                          <option value="fits">{FIT_CUTOFF} or better</option>
                          <option value="poor">Below {FIT_CUTOFF}</option>
                        </select>
                      </label>
                    )}
                    <MultiSelect label="Dealbreaker" options={dealbreakerOptions} selected={filters.dealbreakers} onChange={(vals) => setFilter("dealbreakers", vals)} />
                  </>
                )}
                <MultiSelect label="Positions" options={positionOptions} selected={filters.positions} onChange={(vals) => setFilter("positions", vals)} />
                <MultiSelect label="Stars" options={starOptions} selected={filters.stars} onChange={(vals) => setFilter("stars", vals)} />
                <MultiSelect label="Archetype" options={archetypeOptions} selected={filters.archetypes} onChange={(vals) => setFilter("archetypes", vals)} searchable />
                <MultiSelect label="States" options={stateOptions} selected={filters.states} onChange={(vals) => setFilter("states", vals)} searchable />
                <MultiSelect label="Pipeline" options={pipelineOptions} selected={filters.pipelines} onChange={(vals) => setFilter("pipelines", vals)} searchable />
                <label className={labelClass}>
                  <span>Min height</span>
                  <input type="text" value={filters.minHeight} onChange={(e) => setFilter("minHeight", e.target.value)} placeholder="e.g. 6'2" className={inputClass} />
                </label>
                <label className={labelClass}>
                  <span>Max height</span>
                  <input type="text" value={filters.maxHeight} onChange={(e) => setFilter("maxHeight", e.target.value)} placeholder="e.g. 6'6" className={inputClass} />
                </label>
                <label className={labelClass}>
                  <span>Min weight (lbs)</span>
                  <input type="number" inputMode="numeric" value={filters.minWeight} onChange={(e) => setFilter("minWeight", e.target.value)} placeholder="e.g. 200" className={inputClass} />
                </label>
                <label className={labelClass}>
                  <span>Max weight (lbs)</span>
                  <input type="number" inputMode="numeric" value={filters.maxWeight} onChange={(e) => setFilter("maxWeight", e.target.value)} placeholder="e.g. 260" className={inputClass} />
                </label>
              </div>
            </div>

            <div className="mt-3 flex flex-wrap items-center justify-between gap-3">
              <p className="text-sm text-textSecondary">
                {filtered.length.toLocaleString()} recruit{filtered.length === 1 ? "" : "s"}
              </p>
              <div className="flex items-center gap-2">
                <label className="flex items-center gap-2 text-xs font-semibold uppercase tracking-wide text-textSecondary md:hidden">
                  Sort
                  <select
                    value={sort.field}
                    onChange={(e) => setSort({ field: e.target.value, direction: ASCENDING_BY_DEFAULT.has(e.target.value) ? "asc" : "desc" })}
                    className={`${inputClass} w-36 normal-case`}
                  >
                    {SORT_OPTIONS.map((option) => <option key={option.field} value={option.field}>{option.label}</option>)}
                  </select>
                </label>
                {activeFilterCount > 0 && (
                  <button
                    type="button"
                    onClick={() => { setFilters(emptyFilters()); setShownCount(PAGE_SIZE); }}
                    className="rounded-md border border-border px-3 py-1.5 text-sm text-charcoal transition hover:bg-border/30 dark:border-darkborder dark:text-white dark:hover:bg-white/10"
                  >
                    Clear filters
                  </button>
                )}
              </div>
            </div>
          </Card>

          <Card className="-mx-4 overflow-hidden rounded-none border-x-0 sm:mx-0 sm:rounded-xl sm:border-x">
            <div className="hidden overflow-x-auto md:block">
              <table className="w-full text-sm">
                <thead>
                  <tr className="border-b border-border text-xs uppercase tracking-wide text-textSecondary dark:border-darkborder">
                    <th className="w-8 px-2 py-2" aria-label="Watchlist" />
                    <SortableTh label="Nat" field="rank" sort={sort} onSort={toggleSort} />
                    <SortableTh label="Name" field="name" sort={sort} onSort={toggleSort} />
                    <SortableTh label="Pos" field="position" sort={sort} onSort={toggleSort} />
                    <SortableTh label="Stars" field="stars" sort={sort} onSort={toggleSort} />
                    <SortableTh label="Archetype" field="archetype" sort={sort} onSort={toggleSort} />
                    <SortableTh label="Ht" field="heightInches" sort={sort} onSort={toggleSort} align="right" />
                    <SortableTh label="Wt" field="weightLbs" sort={sort} onSort={toggleSort} align="right" />
                    <SortableTh label="Pipeline" field="pipeline" sort={sort} onSort={toggleSort} />
                    <SortableTh label="St" field="stateRank" sort={sort} onSort={toggleSort} align="right" />
                    <SortableTh label="Pos" field="positionRank" sort={sort} onSort={toggleSort} align="right" />
                    {/* With interest data the hometown moves into the expanded row, to make room for the leader. */}
                    {hasInterest ? (
                      <>
                        <SortableTh label="Leader" field="leaderInfluence" sort={sort} onSort={toggleSort} />
                        {hasFits && <SortableTh label={filters.interestTeam ? "Fit" : "Best fit"} field="fitScore" sort={sort} onSort={toggleSort} align="center" />}
                      </>
                    ) : (
                      <SortableTh label="Hometown" field="hometown" sort={sort} onSort={toggleSort} />
                    )}
                    <th className="px-3 py-2 text-left">Status</th>
                  </tr>
                </thead>
                <tbody className="text-textPrimary dark:text-white">
                  {shown.map((recruit) => (
                    <Fragment key={recruit.rank}>
                    <tr className={`border-b border-border/60 last:border-0 dark:border-darkborder/60 ${expanded.has(recruit.rank) ? "bg-border/20 dark:bg-white/5" : ""}`}>
                      <td className="px-2 py-2"><WatchStar watched={watchlist.has(recruit.rank)} onToggle={() => toggleWatch(recruit.rank)} /></td>
                      <td className="px-3 py-2 font-semibold tabular-nums">{recruit.rank}</td>
                      <td className="whitespace-nowrap px-3 py-2 font-semibold">
                        {hasInterest ? (
                          <button
                            type="button"
                            onClick={() => toggleExpanded(recruit.rank)}
                            aria-expanded={expanded.has(recruit.rank)}
                            className="inline-flex items-center gap-1.5 text-left hover:text-burnt"
                          >
                            <i className={`fa-solid fa-chevron-right text-[10px] text-textSecondary transition ${expanded.has(recruit.rank) ? "rotate-90" : ""}`} />
                            {recruit.name}
                            {recruit.classYear?.startsWith("JC") && <span className="rounded bg-charcoal/10 px-1 text-[10px] font-bold text-charcoal dark:bg-white/10 dark:text-white">JUCO</span>}
                          </button>
                        ) : (
                          recruit.name
                        )}
                      </td>
                      <td className="px-3 py-2">{recruit.position}</td>
                      <td className="px-3 py-2"><Stars count={recruit.stars} /></td>
                      <td className="whitespace-nowrap px-3 py-2 text-textSecondary">{recruit.archetype ?? "—"}</td>
                      <td className="px-3 py-2 text-right tabular-nums text-textSecondary">{formatHeight(recruit.heightInches)}</td>
                      <td className="px-3 py-2 text-right tabular-nums text-textSecondary">{recruit.weightLbs ?? "—"}</td>
                      <td className="whitespace-nowrap px-3 py-2 text-textSecondary">{recruit.pipeline}</td>
                      <td className="px-3 py-2 text-right tabular-nums text-textSecondary">{recruit.stateRank}</td>
                      <td className="px-3 py-2 text-right tabular-nums text-textSecondary">{recruit.positionRank}</td>
                      {hasInterest ? (
                        <>
                          <td className="px-3 py-2"><LeaderCell recruit={recruit} /></td>
                          {hasFits && (
                            <td className="px-3 py-2 text-center">
                              <FitBadge
                                letter={recruit.fitLetter}
                                title={recruit.fitLetter ? `${recruit.fitTeam}: ${recruit.fitLetter} on ${recruit.fitBasis}` : `Not graded (${recruit.dealbreaker || "no dealbreaker"})`}
                              />
                            </td>
                          )}
                        </>
                      ) : (
                        <td className="whitespace-nowrap px-3 py-2 text-textSecondary">{recruit.hometown}, {recruit.state}</td>
                      )}
                      <td className="px-3 py-2">
                        <div className="flex items-center gap-2">
                          <StatusBadge recruit={recruit} />
                          {showSigning && <Signing recruit={recruit} teams={teams} onSign={sign} />}
                        </div>
                      </td>
                    </tr>
                    {expanded.has(recruit.rank) && (
                      <tr className="border-b border-border/60 bg-border/10 dark:border-darkborder/60 dark:bg-white/5">
                        <td />
                        <td colSpan={hasFits ? 13 : 12} className="px-3 pb-4 pt-2">
                          <RecruitDetail recruit={recruit} dynastyId={dynastyId} seasonId={seasonId} />
                        </td>
                      </tr>
                    )}
                    </Fragment>
                  ))}
                </tbody>
              </table>
            </div>

            <div className="divide-y divide-border/60 md:hidden dark:divide-darkborder/60">
              {shown.map((recruit) => (
                <RecruitCard key={recruit.rank} recruit={recruit} teams={teams} onSign={sign} dynastyId={dynastyId} seasonId={seasonId} fitLabel={filters.interestTeam ? "Fit" : "Best fit"} watched={watchlist.has(recruit.rank)} onToggleWatch={() => toggleWatch(recruit.rank)} />
              ))}
            </div>

            {shown.length === 0 && <p className="px-3 py-6 text-center text-sm text-textSecondary">No recruits match these filters.</p>}

            {filtered.length > shown.length && (
              <div className="flex items-center justify-between gap-3 border-t border-border p-4 text-sm text-textSecondary dark:border-darkborder">
                <span>Showing {shown.length.toLocaleString()} of {filtered.length.toLocaleString()}</span>
                <button
                  type="button"
                  onClick={() => setShownCount((count) => count + PAGE_SIZE)}
                  className="rounded-md border border-border px-3 py-1.5 text-charcoal transition hover:bg-border/30 dark:border-darkborder dark:text-white dark:hover:bg-white/10"
                >
                  Show more
                </button>
              </div>
            )}
          </Card>
        </div>
      )}
    </div>
  );
}

export default SeasonRecruitsPage;
