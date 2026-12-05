module Scheduling
  # What a coach sees on their share-link page: their own grid with the opponents they can pick for each open week (each
  # tagged ok / warning / blocked by PickRules; other coaches' teams are left out, since those games are locked in the
  # game), whether they can confirm yet, and everyone else's schedules read-only.
  class CoachView
    def initialize(college_season)
      @cs = college_season
      @season = college_season.season
      @rules = PickRules.new(college_season)
    end

    def as_json(*)
      overview = Overview.new(@season)
      team = overview.public_teams.find { |t| t[:id] == @cs.id }
      {
        season: { id: @season.id, year: @season.year },
        team: team,
        games_required: Rules::GAMES_PER_SEASON,
        games_count: @rules.games_count,
        games_needed: @rules.games_needed,
        road_games_required: @rules.road_required,
        road_games: @rules.road_count,
        problems: @rules.confirmable_problems,
        confirmed: @cs.schedule_confirmed_at.present?,
        options: options_by_week,
        other_teams: overview.public_teams.reject { |t| t[:id] == @cs.id }
      }
    end

    private

    def options_by_week
      ratings = @season.college_seasons.index_by(&:college_id)
      weeks = @season.weeks.index_by(&:id)
      coached = @season.college_seasons.where.not(coach_id: nil).pluck(:college_id)
      @cs.schedule_options.includes(opponent_college: { logo_attachment: :blob }).reject { |option| coached.include?(option.opponent_college_id) }
         .group_by(&:week_id).to_h do |week_id, options|
        week = weeks[week_id]
        [ week.number, options.map { |option| option_json(option, week, ratings[option.opponent_college_id]) }.sort_by { |o| order_key(o) } ]
      end
    end

    def option_json(option, week, rating)
      verdict = @rules.evaluate(week, option.opponent_college_id)
      {
        college: CollegeJson.call(option.opponent_college),
        **rank_json(option), suggested: option.suggested,
        overall: rating&.overall, offense: rating&.offense, defense: rating&.defense, prestige: rating&.prestige,
        status: verdict[:status], reasons: verdict[:reasons]
      }
    end

    # The imported Top 25 when this season has one (the latest week imported: the picker shows the current poll);
    # otherwise the rank read off the team cards, which misreads now and then ("18" for 19), so each team gets the rank
    # most often read for it across every week recorded this season.
    def rank_json(option)
      if poll_ranks
        rank = poll_ranks[option.opponent_college_id]
        return { rank: rank, ranked: rank.present? }
      end

      { rank: card_ranks[option.opponent_college_id], ranked: option.ranked }
    end

    def poll_ranks
      return @poll_ranks if defined?(@poll_ranks)

      week = @season.weeks.joins(:college_week_rankings).order(number: :desc).first
      @poll_ranks = week && CollegeWeekRanking.where(week: week).pluck(:college_id, :ranking).to_h
    end

    def card_ranks
      @card_ranks ||= ScheduleOption.joins(:college_season).where(college_seasons: { season_id: @season.id }).where(rank: 1..25)
                                    .pluck(:opponent_college_id, :rank).group_by(&:first)
                                    .transform_values { |pairs| pairs.map(&:last).tally.max_by { |rank, count| [ count, -rank ] }.first }
    end

    def order_key(option)
      [ option[:status] == :blocked ? 1 : 0, -(option[:overall] || 0), option[:college][:name] ]
    end
  end
end
