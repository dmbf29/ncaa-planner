import AddToSquadModal from "../AddToSquadModal";
import { CLASS_LABELS } from "./recruitUtils";

// What the planner has no field for, kept in the player's notes: his ranks, where he's from and what he wants.
function recruitNote(recruit) {
  return [
    recruit.signedWith ? `Signed with ${recruit.signedWith}` : null,
    `#${recruit.rank} national`,
    recruit.positionRank != null ? `#${recruit.positionRank} ${recruit.position}` : null,
    recruit.hometown ? `${recruit.hometown}, ${recruit.state}` : recruit.state,
    recruit.pipeline ? `${recruit.pipeline} pipeline` : null,
    recruit.dealbreaker ? `Dealbreaker: ${recruit.dealbreaker}` : null,
  ]
    .filter(Boolean)
    .join(" · ");
}

// Puts a recruit from the Recruits page on a planner team's position board, signed or not. `onAdded` gets
// { team, board, player }.
export default function AddRecruitModal({ recruit, dynastyId, defaultTeamId, onClose, onAdded }) {
  return (
    <AddToSquadModal
      position={recruit.position}
      name={recruit.name}
      title="Add to Board"
      doneTitle="Recruit Added"
      actionLabel="Add"
      dynastyId={dynastyId}
      defaultTeamId={defaultTeamId}
      preselectBoard
      summary={
        <p className="mt-1 text-sm text-textSecondary">
          {[recruit.stars ? `${recruit.stars}★ ${recruit.position}` : recruit.position, recruit.name, CLASS_LABELS[recruit.classYear] ?? recruit.classYear]
            .filter(Boolean)
            .join(" · ")}
        </p>
      }
      doneMessage={({ name, teamName, boardName }) => (
        <>
          Added <span className="font-semibold">{name}</span> to {teamName}
          {boardName ? ` › ${boardName}` : ""} as a recruit.
        </>
      )}
      buildPayload={() => ({
        name: recruit.name,
        starRating: recruit.stars || null,
        nilAmount: recruit.desiredNil ?? null,
        classYear: recruit.classYear || null,
        archetype: recruit.archetype || null,
        heightInches: recruit.heightInches ?? null,
        weightLbs: recruit.weightLbs ?? null,
        status: "recruit",
        recruitStatus: "normal",
        notes: recruitNote(recruit),
      })}
      onClose={onClose}
      onAdded={onAdded}
    />
  );
}
