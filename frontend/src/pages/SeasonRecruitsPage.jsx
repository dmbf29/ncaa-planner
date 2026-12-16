import { useEffect, useMemo, useState } from "react";
import { Link, useParams } from "react-router-dom";
import PageHeader from "../components/PageHeader";
import Card from "../components/Card";
import MultiSelect from "../components/MultiSelect";
import RecruitRow from "../components/recruits/RecruitRow";
import {
  FIT_CUTOFF,
  LEAD_MARGIN,
  STRONG_INFLUENCE,
  fitFor,
  isJuco,
  leaderOf,
  letterScore,
  matchesInterest,
  statusGroup,
  userEntries,
} from "../components/recruits/recruitUtils";
import { fetchRecruitSigningTeams, fetchSeason, fetchSeasonRecruits, signRecruit } from "../lib/apiClient";
import { parseHeight } from "../lib/height";
import { comparePositions } from "../lib/positionOrder";
import useWatchlist from "../lib/useWatchlist";

// The pool is ~4,100 recruits, so only this many rows are painted at a time; "Show more" adds another page.
const PAGE_SIZE = 50;

const inputClass =
  "w-full rounded-md border border-border bg-white px-2 py-1.5 text-sm text-textPrimary focus:border-burnt focus:outline-none dark:border-darkborder dark:bg-darksurface dark:text-white";

const labelClass = "block space-y-1 text-xs font-semibold uppercase tracking-wide text-textSecondary";

const secondaryButton =
  "rounded-md border border-border px-3 py-1.5 text-sm text-charcoal transition hover:bg-border/30 dark:border-darkborder dark:text-white dark:hover:bg-white/10";

// Each sort's natural first direction: ranks and text A→Z / 1 first, everything else biggest first.
const SORT_OPTIONS = [
  { field: "rank", label: "National rank", dir: "asc" },
  { field: "stars", label: "Stars", dir: "desc" },
  { field: "leaderInfluence", label: "Top influence", dir: "desc", interest: true },
  { field: "userInfluence", label: "Your teams' influence", dir: "desc", interest: true },
  { field: "fitScore", label: "Your best grade on his dealbreaker", dir: "desc", fits: true },
  { field: "desiredNil", label: "NIL ask", dir: "desc", interest: true },
  { field: "name", label: "Name", dir: "asc" },
  { field: "position", label: "Position", dir: "asc" },
  { field: "positionRank", label: "Position rank", dir: "asc" },
  { field: "stateRank", label: "State rank", dir: "asc" },
  { field: "heightInches", label: "Height", dir: "desc" },
  { field: "weightLbs", label: "Weight", dir: "desc" },
];

const emptyFilters = () => ({
  search: "",
  status: "all",
  positions: [],
  stars: [],
  interest: "all",
  interestTeam: "",
  fit: "all",
  pool: "all",
  dealbreakers: [],
  classYear: "all",
  archetypes: [],
  states: [],
  pipelines: [],
  minHeight: "",
  maxHeight: "",
  minWeight: "",
  maxWeight: "",
});

// Filters folded behind "More filters"; the rest are always shown.
const MORE_FILTERS = ["dealbreakers", "classYear", "archetypes", "states", "pipelines", "minHeight", "maxHeight", "minWeight", "maxWeight"];
const SELECT_DEFAULTS = { status: "all", interest: "all", fit: "all", pool: "all", classYear: "all" };
const isActive = (key, value) => (key in SELECT_DEFAULTS ? value !== SELECT_DEFAULTS[key] : Array.isArray(value) ? value.length > 0 : value !== "");

const toOptions = (values) => values.map((value) => ({ value: String(value), label: String(value) }));

function SeasonRecruitsPage() {
  const { dynastyId, seasonId } = useParams();
  const [data, setData] = useState(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState(null);
  const [filters, setFilters] = useState(emptyFilters);
  const [filtersOpen, setFiltersOpen] = useState(false);
  const [moreOpen, setMoreOpen] = useState(false);
  const [sort, setSort] = useState({ field: "rank", direction: "asc" });
  const [shownCount, setShownCount] = useState(PAGE_SIZE);
  const [expanded, setExpanded] = useState(() => new Set());
  // The signed-in owner's coached teams, and the week a signing is recorded in; null for everyone else.
  const [teams, setTeams] = useState(null);
  const [weekNumber, setWeekNumber] = useState(null);
  const [notice, setNotice] = useState(null);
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

  // Each recruit with the derived numbers the list sorts and filters by: the leader's influence, and the best user
  // team's influence and dealbreaker grade (or the Interest team's, when one is picked).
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
  const hasInterest = recruits.some((r) => r.topSchools?.length > 0);
  const hasFits = recruits.some((r) => r.fits);
  // One bar scale for the whole pool, so bars compare across recruits.
  const scaleMax = useMemo(() => Math.max(1, ...recruits.map((r) => r.leaderInfluence ?? 0)), [recruits]);

  const positionOptions = useMemo(() => toOptions([...new Set(recruits.map((r) => r.position))].filter(Boolean).sort(comparePositions)), [recruits]);
  const starOptions = useMemo(() => [5, 4, 3, 2, 1].map((n) => ({ value: String(n), label: `${n}★` })), []);
  const stateOptions = useMemo(() => toOptions([...new Set(recruits.map((r) => r.state))].filter(Boolean).sort()), [recruits]);
  const archetypeOptions = useMemo(() => toOptions([...new Set(recruits.map((r) => r.archetype))].filter(Boolean).sort()), [recruits]);
  const pipelineOptions = useMemo(() => toOptions([...new Set(recruits.map((r) => r.pipeline))].filter(Boolean).sort()), [recruits]);
  const dealbreakerOptions = useMemo(() => toOptions([...new Set(recruits.map((r) => r.dealbreaker))].filter(Boolean).sort()), [recruits]);
  const sortOptions = SORT_OPTIONS.filter((option) => (!option.interest || hasInterest) && (!option.fits || hasFits));

  const filtered = useMemo(() => {
    const search = filters.search.trim().toLowerCase();
    const minHeight = parseHeight(filters.minHeight);
    const maxHeight = parseHeight(filters.maxHeight);
    const minWeight = filters.minWeight === "" ? null : Number(filters.minWeight);
    const maxWeight = filters.maxWeight === "" ? null : Number(filters.maxWeight);
    const cutoff = letterScore(FIT_CUTOFF);

    const rows = recruits.filter((r) => {
      if (search && !r.name.toLowerCase().includes(search)) return false;
      if (filters.positions.length && !filters.positions.includes(r.position)) return false;
      if (filters.stars.length && !filters.stars.includes(String(r.stars))) return false;
      if (filters.states.length && !filters.states.includes(r.state)) return false;
      if (filters.archetypes.length && !filters.archetypes.includes(r.archetype)) return false;
      if (filters.pipelines.length && !filters.pipelines.includes(r.pipeline)) return false;
      if (filters.dealbreakers.length && !filters.dealbreakers.includes(r.dealbreaker)) return false;
      if (filters.classYear === "hs" && r.classYear !== "HS") return false;
      if (filters.classYear === "juco" && !isJuco(r)) return false;
      if (!matchesInterest(r, filters.interest, filters.interestTeam)) return false;
      if (filters.fit === "fits" && !(r.fitScore >= cutoff)) return false;
      if (filters.fit === "poor" && !(r.fitScore != null && r.fitScore < cutoff)) return false;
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
      if (av == null && bv == null) return a.rank - b.rank;
      if (av == null) return 1;
      if (bv == null) return -1;
      const order = (typeof av === "string" ? av.localeCompare(bv) : av - bv) * dir;
      return order || a.rank - b.rank;
    });
  }, [recruits, filters, sort, watchlist]);

  const shown = filtered.slice(0, shownCount);
  const activeCount = Object.entries(filters).filter(([key, value]) => isActive(key, value)).length;
  const moreActiveCount = MORE_FILTERS.filter((key) => isActive(key, filters[key])).length;

  const pickSort = (field) => setSort({ field, direction: SORT_OPTIONS.find((option) => option.field === field)?.dir ?? "asc" });

  const toggleExpanded = (rank) =>
    setExpanded((prev) => {
      const next = new Set(prev);
      if (next.has(rank)) next.delete(rank);
      else next.add(rank);
      return next;
    });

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
          <Link to={`/dynasty/${dynastyId}/seasons/${seasonId}`} className={`${secondaryButton} py-2`}>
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
              <span>Filters{activeCount ? ` (${activeCount} active)` : ""}</span>
              <i className={`fa-solid ${filtersOpen ? "fa-chevron-up" : "fa-chevron-down"}`} />
            </button>

            <div className={`${filtersOpen ? "mt-3" : "hidden"} space-y-3 md:mt-0 md:block`}>
              <div className="grid grid-cols-2 gap-3 lg:grid-cols-4">
                <label className={`${labelClass} col-span-2 lg:col-span-1`}>
                  <span>Search name</span>
                  <input type="text" value={filters.search} onChange={(e) => setFilter("search", e.target.value)} placeholder="Recruit name" autoComplete="off" data-1p-ignore className={inputClass} />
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
                <MultiSelect label="Positions" options={positionOptions} selected={filters.positions} onChange={(vals) => setFilter("positions", vals)} />
                <MultiSelect label="Stars" options={starOptions} selected={filters.stars} onChange={(vals) => setFilter("stars", vals)} />
                {hasInterest && (
                  <>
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
                      <span>Interest</span>
                      <select value={filters.interest} onChange={(e) => setFilter("interest", e.target.value)} className={inputClass}>
                        <option value="all">Any</option>
                        <option value="onList">On his top 5</option>
                        <option value="strong">{STRONG_INFLUENCE}+ influence</option>
                        <option value="leading">Leading by {LEAD_MARGIN}+</option>
                      </select>
                    </label>
                  </>
                )}
                {hasFits && (
                  <label className={labelClass}>
                    <span>Your grade on his dealbreaker</span>
                    <select value={filters.fit} onChange={(e) => setFilter("fit", e.target.value)} className={inputClass}>
                      <option value="all">Any</option>
                      <option value="fits">{FIT_CUTOFF} or better</option>
                      <option value="poor">Below {FIT_CUTOFF}</option>
                    </select>
                  </label>
                )}
                <label className={labelClass}>
                  <span>Show</span>
                  <select value={filters.pool} onChange={(e) => setFilter("pool", e.target.value)} className={inputClass}>
                    <option value="all">All recruits</option>
                    <option value="watchlist">Watchlist ({watchlist.size.toLocaleString()})</option>
                  </select>
                </label>
              </div>

              <button
                type="button"
                onClick={() => setMoreOpen((open) => !open)}
                aria-expanded={moreOpen}
                className="inline-flex items-center gap-1.5 text-sm font-semibold text-burnt"
              >
                <i className={`fa-solid fa-chevron-right text-[10px] transition ${moreOpen ? "rotate-90" : ""}`} />
                More filters{moreActiveCount ? ` (${moreActiveCount} active)` : ""}
              </button>

              {moreOpen && (
                <div className="grid grid-cols-2 gap-3 lg:grid-cols-4">
                  {hasInterest && (
                    <>
                      <MultiSelect label="Dealbreaker" options={dealbreakerOptions} selected={filters.dealbreakers} onChange={(vals) => setFilter("dealbreakers", vals)} />
                      <label className={labelClass}>
                        <span>Class</span>
                        <select value={filters.classYear} onChange={(e) => setFilter("classYear", e.target.value)} className={inputClass}>
                          <option value="all">HS and JUCO</option>
                          <option value="hs">High school</option>
                          <option value="juco">JUCO</option>
                        </select>
                      </label>
                    </>
                  )}
                  <MultiSelect label="Archetype" options={archetypeOptions} selected={filters.archetypes} onChange={(vals) => setFilter("archetypes", vals)} searchable />
                  <MultiSelect label="States" options={stateOptions} selected={filters.states} onChange={(vals) => setFilter("states", vals)} searchable />
                  <MultiSelect label="Pipeline" options={pipelineOptions} selected={filters.pipelines} onChange={(vals) => setFilter("pipelines", vals)} searchable />
                  <div className="grid grid-cols-2 gap-2">
                    <label className={labelClass}>
                      <span>Min height</span>
                      <input type="text" value={filters.minHeight} onChange={(e) => setFilter("minHeight", e.target.value)} placeholder="6'2" className={inputClass} />
                    </label>
                    <label className={labelClass}>
                      <span>Max height</span>
                      <input type="text" value={filters.maxHeight} onChange={(e) => setFilter("maxHeight", e.target.value)} placeholder="6'6" className={inputClass} />
                    </label>
                  </div>
                  <div className="grid grid-cols-2 gap-2">
                    <label className={labelClass}>
                      <span>Min weight</span>
                      <input type="number" inputMode="numeric" value={filters.minWeight} onChange={(e) => setFilter("minWeight", e.target.value)} placeholder="200" className={inputClass} />
                    </label>
                    <label className={labelClass}>
                      <span>Max weight</span>
                      <input type="number" inputMode="numeric" value={filters.maxWeight} onChange={(e) => setFilter("maxWeight", e.target.value)} placeholder="260" className={inputClass} />
                    </label>
                  </div>
                </div>
              )}
            </div>
          </Card>

          <Card className="-mx-4 overflow-hidden rounded-none border-x-0 sm:mx-0 sm:rounded-xl sm:border-x">
            <div className="flex flex-wrap items-center justify-between gap-3 border-b border-border px-3 py-2.5 sm:px-4 dark:border-darkborder">
              <p className="text-sm text-textSecondary">
                <span className="font-semibold text-textPrimary dark:text-white">{filtered.length.toLocaleString()}</span> recruit{filtered.length === 1 ? "" : "s"}
                {hasInterest && (
                  <span className="hidden lg:inline">
                    {" "}· bar = school&rsquo;s influence (tick at {STRONG_INFLUENCE})
                    {hasFits && (
                      <>
                        {" "}· letter = its grade on his dealbreaker (<i className="fa-solid fa-link-slash text-[11px]" aria-label="dealbreaker" />)
                      </>
                    )}
                  </span>
                )}
              </p>
              <div className="flex items-center gap-2">
                {activeCount > 0 && (
                  <button type="button" onClick={() => { setFilters(emptyFilters()); setShownCount(PAGE_SIZE); }} className={secondaryButton}>
                    Clear
                  </button>
                )}
                <label className="flex items-center gap-2 text-xs font-semibold uppercase tracking-wide text-textSecondary">
                  <span className="hidden sm:inline">Sort</span>
                  <select value={sort.field} onChange={(e) => pickSort(e.target.value)} className={`${inputClass} w-44 normal-case`} aria-label="Sort by">
                    {sortOptions.map((option) => (
                      <option key={option.field} value={option.field}>{option.label}</option>
                    ))}
                  </select>
                </label>
                <button
                  type="button"
                  onClick={() => setSort((prev) => ({ ...prev, direction: prev.direction === "asc" ? "desc" : "asc" }))}
                  className={`${secondaryButton} px-2.5`}
                  title={sort.direction === "asc" ? "Ascending (click to reverse)" : "Descending (click to reverse)"}
                  aria-label={`Sorted ${sort.direction === "asc" ? "ascending" : "descending"}; reverse`}
                >
                  <i className={`fa-solid ${sort.direction === "asc" ? "fa-arrow-up-short-wide" : "fa-arrow-down-wide-short"}`} />
                </button>
              </div>
            </div>

            <div className="divide-y divide-border/60 dark:divide-darkborder/60">
              {shown.map((recruit) => (
                <RecruitRow
                  key={recruit.rank}
                  recruit={recruit}
                  scaleMax={scaleMax}
                  expanded={expanded.has(recruit.rank)}
                  onToggleExpanded={() => toggleExpanded(recruit.rank)}
                  watched={watchlist.has(recruit.rank)}
                  onToggleWatch={() => toggleWatch(recruit.rank)}
                  teams={teams}
                  onSign={sign}
                  gradeColumn={hasFits}
                  userTeams={data.userTeamAbbrevs ?? (data.userTeams ?? []).map((name) => ({ name, abbrev: name }))}
                  pickedTeam={filters.interestTeam}
                  dynastyId={dynastyId}
                  seasonId={seasonId}
                />
              ))}
            </div>

            {shown.length === 0 && <p className="px-3 py-6 text-center text-sm text-textSecondary">No recruits match these filters.</p>}

            {filtered.length > shown.length && (
              <div className="flex items-center justify-between gap-3 border-t border-border p-4 text-sm text-textSecondary dark:border-darkborder">
                <span>Showing {shown.length.toLocaleString()} of {filtered.length.toLocaleString()}</span>
                <button type="button" onClick={() => setShownCount((count) => count + PAGE_SIZE)} className={secondaryButton}>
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
