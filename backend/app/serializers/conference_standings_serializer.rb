# Full conference standings table for a season, grouped by conference —
# every college with a CollegeSeason row, not just coached teams, since
# standings are league-wide context. Sorted by conference win %, ties broken
# the game's way (ConferenceTiebreaker) within each division, or within the
# conference when it has none. `tie_notes` says what separates the teams
# level at the top, and one of ours from the team next to it.
#
# Records and points come from the games played (StandingsCalculator), not from any uploaded standings;
# `through_week_number` shows the table as it stood after that week.
class ConferenceStandingsSerializer
  def initialize(season, through_week_number: nil)
    @season = season
    @calculator = StandingsCalculator.new(season, through_week_number: through_week_number)
    @tiebreaker = ConferenceTiebreaker.for_season(season, through_week_number: through_week_number)
  end

  def as_json
    {
      season: { id: @season.id, year: @season.year },
      conferences: college_seasons_by_conference.map { |conference, rows| conference_json(conference, rows) }
    }
  end

  private

  def college_seasons_by_conference
    @season.college_seasons
           .includes(:college, :coach)
           .group_by(&:conference)
           .sort_by { |conference, _rows| conference.to_s }
  end

  def coached_college_ids
    @coached_college_ids ||= @season.college_seasons.where.not(coach_id: nil).pluck(:college_id).to_set
  end

  def player_counts
    @player_counts ||= StudentSeason.where(college_season_id: @season.college_season_ids).group(:college_season_id).count
  end

  def latest_ranked_week
    return @latest_ranked_week if defined?(@latest_ranked_week)

    @latest_ranked_week = @season.weeks.joins(:college_week_rankings).order(number: :desc).first
  end

  def rank_for_college(college_id)
    return nil unless latest_ranked_week

    latest_ranked_week.college_week_rankings.find { |cwr| cwr.college_id == college_id }&.ranking
  end

  def conference_json(conference, rows)
    orders = race_groups(rows).map { |group| @tiebreaker.order(group.map(&:college_id)) }
    place = orders.flat_map { |ids| ids.each_with_index.to_a }.to_h
    {
      conference: conference,
      tie_notes: conference.present? ? orders.flat_map { |ids| tie_notes(ids) } : [],
      teams: rows.sort_by { |cs| [ -win_pct(*record_of(cs).values_at(:conference_wins, :conference_losses)), place[cs.college_id] ] }
                 .map { |cs| team_json(cs) }
    }
  end

  # The teams that race each other: each division when the conference has them (any team without one on its own list).
  def race_groups(rows)
    divisions = rows.group_by { |cs| cs.division.presence }
    divisions.keys.compact.size >= 2 ? divisions.values : [ rows ]
  end

  def tie_notes(ids)
    ids.each_cons(2).with_index.filter_map do |(ahead, behind), index|
      next unless index.zero? || [ ahead, behind ].any? { |id| coached_college_ids.include?(id) }

      @tiebreaker.note(ahead, behind) unless @tiebreaker.record(ahead).sum.zero?
    end
  end

  def record_of(college_season)
    @calculator.record_for(college_season.college_id)
  end

  def win_pct(wins, losses)
    total = wins.to_i + losses.to_i
    return 0.0 if total.zero?

    wins.to_f / total
  end

  def team_json(college_season)
    record = @calculator.record_for(college_season.college_id)
    {
      id: college_season.id,
      college: { id: college_season.college.id, name: college_season.college.name },
      coach: college_season.coach && { id: college_season.coach.id, name: college_season.coach.name },
      division: college_season.division,
      coached_by_us: coached_college_ids.include?(college_season.college_id),
      player_count: player_counts.fetch(college_season.id, 0),
      rank: rank_for_college(college_season.college_id),
      **record.slice(:wins, :losses, :conference_wins, :conference_losses, :points_for, :points_against,
                     :conference_points_for, :conference_points_against)
    }
  end
end
