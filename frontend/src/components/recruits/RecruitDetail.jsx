import { useEffect, useState } from "react";
import { fetchRecruitHistory } from "../../lib/apiClient";
import { FitBadge } from "./RecruitBits";
import { CLASS_LABELS } from "./recruitUtils";

const heading = "mb-1.5 text-[11px] font-semibold uppercase tracking-wide text-textSecondary";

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
  if (!snapshots) return <p className="text-xs text-textSecondary">Loading…</p>;
  if (snapshots.length === 0) return <p className="text-xs text-textSecondary">No weeks saved yet (League Sync → Recruit Interest).</p>;
  return (
    <ul className="space-y-1 text-xs">
      {snapshots.map((snapshot) => {
        const [first] = snapshot.topSchools;
        const mine = snapshot.topSchools.map((school, index) => ({ ...school, place: index + 1 })).filter((school) => school.coached);
        return (
          <li key={snapshot.label} className="text-textSecondary">
            <span className="font-semibold text-textPrimary dark:text-white">{snapshot.label}</span>
            {" · "}
            {snapshot.committedTo ? `${snapshot.stage} · ${snapshot.committedTo}` : snapshot.stage}
            {first && first.influence > 0 && ` · ${first.name} ${first.influence}`}
            {mine.length > 0 && <span className="text-burnt"> · {mine.map((school) => `${school.name} ${school.influence} (#${school.place})`).join(", ")}</span>}
          </li>
        );
      })}
      {snapshots.length === 1 && <li className="text-textSecondary/70">Movement shows up once the next week is saved.</li>}
    </ul>
  );
}

// The expanded part of a recruit's row: the rest of his profile, how each user team grades on what he wants, and
// how his list moved week to week.
export default function RecruitDetail({ recruit, dynastyId, seasonId }) {
  const profile = [
    ["Hometown", recruit.hometown ? `${recruit.hometown}, ${recruit.state}` : null],
    ["Pipeline", recruit.pipeline],
    ["Class", CLASS_LABELS[recruit.classYear] ?? recruit.classYear],
    ["State rank", recruit.stateRank != null ? `#${recruit.stateRank} in ${recruit.state}` : null],
    ["Position rank", recruit.positionRank != null ? `#${recruit.positionRank} ${recruit.position}` : null],
  ].filter(([, value]) => value);

  return (
    <div className="grid gap-x-8 gap-y-4 rounded-lg bg-warmgray/50 p-3 text-xs sm:grid-cols-2 lg:grid-cols-[1fr_1fr_1.4fr] dark:bg-white/5">
      <div>
        <p className={heading}>Profile</p>
        <dl className="grid grid-cols-[auto_1fr] gap-x-3 gap-y-1">
          {profile.map(([label, value]) => (
            <div key={label} className="contents">
              <dt className="text-textSecondary">{label}</dt>
              <dd className="text-textPrimary dark:text-white">{value}</dd>
            </div>
          ))}
        </dl>
      </div>
      <div>
        <p className={heading}>Your teams on his dealbreaker</p>
        {recruit.fits ? (
          <>
            <ul className="space-y-1">
              {Object.entries(recruit.fits).map(([team, letter]) => (
                <li key={team} className="flex items-center justify-between gap-2">
                  <span className="truncate text-textPrimary dark:text-white">{team}</span>
                  <FitBadge letter={letter} />
                </li>
              ))}
            </ul>
            <p className="mt-1.5 text-textSecondary">
              Graded on {recruit.fitBasis && recruit.fitBasis !== recruit.dealbreaker ? `${recruit.dealbreaker} (${recruit.fitBasis})` : recruit.dealbreaker}. A
              lean, not a lock: schools with poor grades still win recruits.
            </p>
          </>
        ) : (
          <p className="text-textSecondary">
            {recruit.dealbreaker ? `${recruit.dealbreaker} isn't graded by the league data.` : "He has no dealbreaker."}
          </p>
        )}
      </div>
      <div className="sm:col-span-2 lg:col-span-1">
        <p className={heading}>Week by week</p>
        {recruit.prospectKey ? (
          <InterestHistory dynastyId={dynastyId} seasonId={seasonId} prospectKey={recruit.prospectKey} />
        ) : (
          <p className="text-textSecondary">Not available from this league source.</p>
        )}
      </div>
    </div>
  );
}
