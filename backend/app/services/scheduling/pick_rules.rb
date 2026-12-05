module Scheduling
  # A coached team's non-conference scheduling rules, evaluated against everything already booked this season:
  #
  # * a pick must be an open week (not a fixed game) and one of that week's registered possible opponents;
  # * a team can't be on one schedule twice, or play two games in a week;
  # * a team another coach already has in a non-conference game can only be added in a LATER week than that coach's
  #   earliest one (so the coach who chose first gets the team first), with a warning naming them. When either game is a
  #   conference game it's only the warning: the two coaches aren't competing for the same non-conference slot;
  # * another coach's team can't be picked: games between coached teams are set in the game itself and come in as
  #   locked games with the schedule screenshots (Scheduling::TeamReader);
  # * at most 12 games (Rules::GAMES_PER_SEASON): picks stop once the fixed games plus picks reach it;
  # * to confirm: exactly 12 games, and at least 1 non-conference road game (2 for the reigning champion), counting
  #   locked non-conference road games (those against other coaches included) as well as picks. Open weeks left
  #   empty become the team's byes.
  class PickRules
    Error = Class.new(StandardError)

    def initialize(college_season)
      @cs = college_season
      @season = college_season.season
      load_season_data
    end

    attr_reader :cs

    # { status: :ok | :warning | :blocked, reasons: [...] }
    def evaluate(week, opponent_id)
      return blocked("Week #{week.number} isn't open.") unless open_week?(week)
      return blocked("That's your own team.") if opponent_id == @cs.college_id
      return blocked("Not one of the possible opponents for this week.") unless option?(week, opponent_id)

      repeat = own_other_week(week, opponent_id)
      return blocked("Already on your schedule in Week #{repeat}.") if repeat

      plays = plays_in_week(opponent_id, week.id)
      return blocked("Already plays #{plays} in Week #{week.number}.") if plays

      other = coached_by_college[opponent_id]
      return blocked("#{other.coach.name}'s team — games between coaches are set in the game.") if other

      bookings = bookings_of(opponent_id)
      return { status: :ok, reasons: [] } if bookings.empty?

      # Only two non-conference games compete for the team; a conference game on either side is just a heads-up.
      competing = non_conference?(opponent_id) ? bookings.reject { |booking| booking[:conference_game] } : []
      earliest = competing.min_by { |booking| booking[:week_number] }
      if earliest && week.number <= earliest[:week_number]
        return blocked("#{earliest[:coach]} has them in Week #{earliest[:week_number]} — you can only add them after that week.")
      end

      { status: :warning, reasons: bookings.sort_by { |b| b[:week_number] }.map { |b| "Already on #{b[:coach]}'s schedule (Week #{b[:week_number]}#{', conference game' if b[:conference_game]})." } }
    end

    def set_pick!(week, opponent_id, is_away)
      existing = pick_for(week)
      if existing && existing.opponent_college_id == opponent_id
        existing.update!(is_away: is_away)
        @cs.update!(schedule_confirmed_at: nil)
        return existing
      end

      result = evaluate(week, opponent_id)
      raise Error, result[:reasons].first if result[:status] == :blocked
      raise Error, "You already have #{Rules::GAMES_PER_SEASON} games — remove one first." if !existing && games_needed <= 0

      ActiveRecord::Base.transaction do
        remove_pick!(week) if existing
        pick = @cs.schedule_picks.create!(week: week, opponent_college_id: opponent_id, is_away: is_away)
        @cs.update!(schedule_confirmed_at: nil)
        pick
      end
    end

    def remove_pick!(week)
      pick = pick_for(week)
      return unless pick

      ActiveRecord::Base.transaction do
        pick.destroy!
        @cs.update!(schedule_confirmed_at: nil)
      end
    end

    def road_count
      locked_away = locked_games.count { |game| game.away_college_id == @cs.college_id && non_conference?(game.home_college_id) }
      picked_away = picks.count { |pick| pick.is_away && non_conference?(pick.opponent_college_id) }
      locked_away + picked_away
    end

    def road_required = Rules.road_games_required(@cs)

    def open_weeks
      @open_weeks ||= @weeks.select { |week| open_week?(week) }
    end

    def games_count = locked_games.size + picks.size

    # Picks still to make before the schedule has 12 games.
    def games_needed = Rules::GAMES_PER_SEASON - games_count

    def confirmable_problems
      problems = []
      problems << "Pick #{games_needed} more game#{'s' if games_needed > 1} to reach #{Rules::GAMES_PER_SEASON}." if games_needed.positive?
      problems << "That's #{games_count} games — remove #{-games_needed} to get to #{Rules::GAMES_PER_SEASON}." if games_needed.negative?
      problems << "You need at least #{road_required} non-conference road game#{'s' if road_required > 1} (you have #{road_count})." if road_count < road_required
      problems
    end

    # Makes the picks real: a Game per pick, and the open weeks left empty recorded as the team's byes. A schedule can be
    # confirmed again after changes, so games from an earlier confirm that no longer match a pick are removed first.
    def confirm!
      problems = confirmable_problems
      raise Error, problems.join(" ") if problems.any?

      ActiveRecord::Base.transaction do
        remove_stale_games
        rows = picks.map { |pick| { week_id: pick.week_id, opponent_college_id: pick.opponent_college_id, is_away: pick.is_away, week_label: weeks_by_id[pick.week_id].number.to_s } }
        warnings = TeamSchedule::CommitService.new(@cs).call({}, rows)
        raise Error, warnings.map { |w| "Week #{w[:week_label]}: #{w[:error]}" }.join(" ") if warnings.any?

        open_ids = open_weeks.map(&:id)
        byes = open_ids - picks.map(&:week_id)
        @cs.update!(schedule_confirmed_at: Time.current, bye_week_ids: (@cs.bye_week_ids - open_ids) + byes)
      end
    end

    # Back to a freshly uploaded schedule: no picks, no games from a confirm, not confirmed, no byes in the open weeks.
    def reset!
      ActiveRecord::Base.transaction do
        @cs.schedule_picks.destroy_all
        @picks.reject! { |pick| pick.college_season_id == @cs.id }
        remove_stale_games
        @cs.update!(schedule_confirmed_at: nil, bye_week_ids: @cs.bye_week_ids - open_weeks.map(&:id))
      end
    end

    def pick_for(week) = picks.find { |pick| pick.week_id == week.id }

    def picks
      @picks.select { |pick| pick.college_season_id == @cs.id }
    end

    private

    def load_season_data
      @weeks = @season.weeks.where(number: Rules::WEEK_NUMBERS).order(:number).to_a
      @weeks_by_id = @weeks.index_by(&:id)
      @games = Game.where(week_id: @weeks_by_id.keys).to_a
      @picks = SchedulePick.joins(:college_season).where(college_seasons: { season_id: @season.id }).to_a
      @options = ScheduleOption.where(college_season_id: @cs.id).to_a
      season_college_seasons = @season.college_seasons.includes(:coach).to_a
      @coached_by_college = season_college_seasons.select(&:coach_id).index_by(&:college_id)
      @coached_by_id = @coached_by_college.values.index_by(&:id)
      @conference_by_college = season_college_seasons.to_h { |college_season| [ college_season.college_id, college_season.conference ] }
      @college_names = College.pluck(:id, :name).to_h
    end

    attr_reader :weeks_by_id, :coached_by_college

    def open_week?(week)
      Rules::WEEK_NUMBERS.cover?(week.number) && !@cs.schedule_locked_week_ids.include?(week.id)
    end

    # This team's games in its open weeks that aren't its current pick for that week (left by an earlier confirm).
    def remove_stale_games
      open_ids = open_weeks.map(&:id)
      Game.where(week_id: open_ids).where("home_college_id = :id OR away_college_id = :id", id: @cs.college_id).find_each do |game|
        pick = picks.find { |p| p.week_id == game.week_id }
        next if pick && involves?(game, pick.opponent_college_id) && (game.away_college_id == @cs.college_id) == pick.is_away

        GamePick.where(game_id: game.id).delete_all
        game.destroy!
      end
    end

    def option?(week, opponent_id)
      @options.any? { |option| option.week_id == week.id && option.opponent_college_id == opponent_id }
    end

    def locked_games
      @locked_games ||= @games.select { |game| @cs.schedule_locked_week_ids.include?(game.week_id) && involves?(game, @cs.college_id) }
    end

    def involves?(game, college_id) = game.home_college_id == college_id || game.away_college_id == college_id

    def own_other_week(week, opponent_id)
      other = picks.find { |pick| pick.opponent_college_id == opponent_id && pick.week_id != week.id }
      return weeks_by_id[other.week_id].number if other

      game = locked_games.find { |g| involves?(g, opponent_id) }
      game && weeks_by_id[game.week_id].number
    end

    def plays_in_week(opponent_id, week_id)
      game = @games.find { |g| g.week_id == week_id && involves?(g, opponent_id) && !involves?(g, @cs.college_id) }
      return nil unless game

      @college_names[game.home_college_id == opponent_id ? game.away_college_id : game.home_college_id]
    end

    # Other coaches' games and picks against this team.
    def bookings_of(opponent_id)
      from_games = @games.filter_map do |game|
        next unless involves?(game, opponent_id)

        other_id = game.home_college_id == opponent_id ? game.away_college_id : game.home_college_id
        other = coached_by_college[other_id]
        booking(other, opponent_id, game.week_id) if other && other.id != @cs.id
      end
      from_picks = @picks.filter_map do |pick|
        next unless pick.opponent_college_id == opponent_id && pick.college_season_id != @cs.id

        other = @coached_by_id[pick.college_season_id]
        booking(other, opponent_id, pick.week_id) if other
      end
      (from_games + from_picks).uniq { |booking| [ booking[:week_number], booking[:college_season_id] ] }
    end

    def booking(other, opponent_id, week_id)
      { week_number: weeks_by_id[week_id].number, coach: other.coach.name, college_season_id: other.id,
        conference_game: other.conference.present? && other.conference == @conference_by_college[opponent_id] }
    end

    def non_conference?(opponent_id)
      @conference_by_college[opponent_id] != @cs.conference
    end

    def blocked(reason) = { status: :blocked, reasons: [ reason ] }
  end
end
