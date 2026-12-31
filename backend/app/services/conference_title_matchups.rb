# Who meets in each conference's title game, from the regular-season results: the division winners, or the top two where a
# conference has no divisions, ordered by the game's tiebreakers (ConferenceTiebreaker). It had all 20 title games of 2027
# and 2028 right. Only final once every conference game has been played (from Week 14 on).
class ConferenceTitleMatchups
  # Conferences without a title game.
  NONE = %w[Independent FCS].freeze

  def initialize(season)
    @season = season
  end

  # [{ conference:, college_ids: [id, id] }]
  def call
    tiebreaker = ConferenceTiebreaker.for_season(@season)
    @season.college_seasons.where.not(conference: [ nil, "", *NONE ]).group_by(&:conference).sort.filter_map do |conference, teams|
      divisions = teams.group_by { |team| team.division.presence }.except(nil).sort.map(&:last)
      ids = if divisions.size == 2
        divisions.map { |division| tiebreaker.order(division.map(&:college_id)).first }
      else
        tiebreaker.order(teams.map(&:college_id)).first(2)
      end
      { conference: conference, college_ids: ids } if ids.size == 2
    end
  end
end
