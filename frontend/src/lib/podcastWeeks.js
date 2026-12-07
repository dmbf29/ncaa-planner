// A season in which one of our teams plays in Week 0 has two episodes around it: the Season Opener, a preview-only
// episode of Week 0's games, and "Week 0", the recap of those games plus the Week 1 preview. The opener has no week
// of its own, so it takes a stand-in number below Week 0 and the slug the backend knows it by (EpisodeSpec::OPENER_SLUG).
export const SEASON_OPENER_WEEK = -1;

export const weeklySlug = (weekNumber) => (weekNumber === SEASON_OPENER_WEEK ? "season-opener" : `week-${weekNumber}`);
