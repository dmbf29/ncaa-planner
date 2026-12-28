# One team's season schedule and results, week by week, for any team in the league. The dashboard cards only cover
# the coached teams; this is behind the Schedule tab on the team page.
class CollegeSeasonScheduleSerializer
  # A full regular season. With fewer games on file (CPU teams before 2029), a week without one could be a bye or a
  # game that was never entered, so gaps aren't called byes.
  FULL_REGULAR_SEASON = 12

  def initialize(college_season)
    @college_season = college_season
    @season = college_season.season
  end

  def as_json
    {
      record: record_json,
      complete: complete?,
      weeks: @season.weeks.order(:number).filter_map { |week| week_json(week) }
    }
  end

  private

  def games_by_week_id
    @games_by_week_id ||= @college_season.games
                                         .includes(:week, :college_game_stats, home_college: { logo_attachment: :blob },
                                                                               away_college: { logo_attachment: :blob })
                                         .index_by(&:week_id)
  end

  def complete?
    games_by_week_id.values.count { |game| regular_season?(game.week) } >= FULL_REGULAR_SEASON
  end

  def regular_season?(week)
    !week.post_season && !week.conference_championship
  end

  # A week with no game is left out unless it's a bye.
  def week_json(week)
    game = games_by_week_id[week.id]
    return if game.nil? && !bye?(week)

    { id: week.id, number: week.number, name: week.name, conference_championship: week.conference_championship, game: game && game_json(game) }
  end

  # Nearly everyone sits out Week 0 and the week after the regular season's last game, so those aren't byes.
  def bye?(week)
    complete? && week.number.between?(1, last_regular_season_week_number)
  end

  def last_regular_season_week_number
    @last_regular_season_week_number ||= games_by_week_id.values.map(&:week).select { |week| regular_season?(week) }.map(&:number).max
  end

  def game_json(game)
    home = game.home_college_id == @college_season.college_id
    {
      id: game.id,
      time: game.time,
      bowl_name: game.bowl_name,
      cfp_round: game.cfp_round,
      site: game.neutral_site? ? "neutral" : (home ? "home" : "away"),
      opponent: opponent_json(home ? game.away_college : game.home_college),
      result: result_json(game)
    }
  end

  def opponent_json(college)
    # The FCS opponents are placeholders that stand in for many teams, so they have no record or page worth showing.
    college_season = college_seasons_by_college_id[college.id] unless college.conference == "FCS"
    {
      name: college.name,
      logo_url: (college.logo.url if college.logo.attached?),
      college_season_id: college_season&.id,
      rank: current_ranks[college.id],
      wins: college_season&.wins,
      losses: college_season&.losses,
      conference_game: college_season&.conference.present? && college_season.conference == @college_season.conference,
      user_coached: college_season&.coach_id.present?
    }
  end

  def result_json(game)
    stats = game.college_game_stats.index_by(&:college_id)
    team = stats.delete(@college_season.college_id)&.final_score
    opponent = stats.values.first&.final_score
    return unless team && opponent

    { team_score: team, opponent_score: opponent, won: team > opponent }
  end

  # The saved record, or the games' own when they show more played (see SeasonDashboardSerializer#effective_record).
  def record_json
    results = games_by_week_id.values.filter_map { |game| result_json(game) }
    if @college_season.wins.to_i + @college_season.losses.to_i >= results.size
      { wins: @college_season.wins.to_i, losses: @college_season.losses.to_i }
    else
      wins = results.count { |result| result[:won] }
      { wins: wins, losses: results.size - wins }
    end
  end

  def college_seasons_by_college_id
    @college_seasons_by_college_id ||= @season.college_seasons.index_by(&:college_id)
  end

  # Ranks from the latest poll, the same ones the dashboard shows next to a team's name.
  def current_ranks
    @current_ranks ||= begin
      week = @season.weeks.joins(:college_week_rankings).order(number: :desc).first
      week ? week.college_week_rankings.pluck(:college_id, :ranking).to_h : {}
    end
  end
end
