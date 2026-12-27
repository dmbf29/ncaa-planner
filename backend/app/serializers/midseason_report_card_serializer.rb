# Midseason "report card" episode: the app deliberately does NOT compute a
# letter grade anywhere in here — that's the hosts' call. This just gathers
# the evidence they'd need to argue one: results so far, whether the team is
# ahead of or behind the pace implied by the preseason Vegas number (see
# WinTotals::Calculator, reused here so both shows agree on what a game's
# pregame lean was), any win/loss that defied that pregame lean, season
# team stats (both totals and per-game, since a team coming off a bye has
# played fewer games than one that hasn't), conference standing, and the
# remaining schedule for the closing "how to improve" segment.
class MidseasonReportCardSerializer
  OFFENSE_STAT_COLUMNS = %i[
    points_scored total_offensive_yards passing_yards passing_touchdowns
    rushing_yards rushing_touchdowns first_downs
  ].freeze

  DEFENSE_STAT_COLUMNS = %i[
    points_allowed total_yards_allowed passing_yards_allowed rushing_yards_allowed
    defensive_sacks fumble_recoveries defensive_interceptions
  ].freeze

  # Whether more or less of a stat is good — "allowed" stats rank ascending
  # (fewest points/yards given up is best), everything else ranks descending.
  STAT_DIRECTIONS = {
    points_scored: :higher, total_offensive_yards: :higher, yards_per_play: :higher,
    passing_yards: :higher, passing_touchdowns: :higher, rushing_yards: :higher,
    rushing_touchdowns: :higher, first_downs: :higher,
    points_allowed: :lower, total_yards_allowed: :lower, passing_yards_allowed: :lower,
    rushing_yards_allowed: :lower,
    defensive_sacks: :higher, fumble_recoveries: :higher, defensive_interceptions: :higher
  }.freeze

  # Each stat column summed from a game's box score: (our CollegeGameStat, the opponent's, our sacks that game).
  BOX_SCORE_STATS = {
    points_scored: ->(own, _opp, _sacks) { own.final_score },
    total_offensive_yards: ->(own, _opp, _sacks) { own.total_offense },
    passing_yards: ->(own, _opp, _sacks) { own.passing_yards },
    passing_touchdowns: ->(own, _opp, _sacks) { own.passing_tds },
    rushing_yards: ->(own, _opp, _sacks) { own.rushing_yards },
    rushing_touchdowns: ->(own, _opp, _sacks) { own.rushing_tds },
    first_downs: ->(own, _opp, _sacks) { own.first_downs },
    points_allowed: ->(_own, opp, _sacks) { opp.final_score },
    total_yards_allowed: ->(_own, opp, _sacks) { opp.total_offense },
    passing_yards_allowed: ->(_own, opp, _sacks) { opp.passing_yards },
    rushing_yards_allowed: ->(_own, opp, _sacks) { opp.rushing_yards },
    defensive_sacks: ->(_own, _opp, sacks) { sacks },
    fumble_recoveries: ->(_own, opp, _sacks) { opp.fumbles_lost },
    defensive_interceptions: ->(_own, opp, _sacks) { opp.interceptions_thrown }
  }.freeze

  # Ranked across the whole conference from final scores alone (every game has one), so no screenshot is needed.
  SCORE_STATS = %i[points_scored points_allowed].freeze

  def initialize(season)
    @season = season
    # Built like WinTotalsSerializer's, so the preseason number recomputed here is the one that was published.
    @calculator = WinTotals::Calculator.new(
      overall_offset: WinTotals::Calculator.overall_offset_for(season.college_seasons.includes(student_seasons: :student)),
      coach_carryover: WinTotals::CoachCarryover.new(season)
    )
  end

  def as_json
    {
      focus: focus_json,
      season: { id: @season.id, year: @season.year, dynasty: @season.dynasty.name },
      teams: coached_college_seasons.map { |cs| team_json(cs) }
    }
  end

  private

  def focus_json
    {
      instructions: "Midseason report cards for our #{coached_college_seasons.size} coached teams. Each host " \
                    "gives their own letter grade (A+ to F) for each team based on the evidence below — the app " \
                    "does not compute a grade, and the hosts do not have to agree with each other."
    }
  end

  def coached_college_seasons
    @coached_college_seasons ||= @season.college_seasons
                                         .includes(:college, :coach, student_seasons: :student)
                                         .where.not(coach_id: nil)
                                         .joins(:college)
                                         .order("colleges.name")
                                         .to_a
  end

  def all_college_seasons
    @all_college_seasons ||= @season.college_seasons.includes(:college, student_seasons: :student).to_a
  end

  def college_seasons_by_college_id
    @college_seasons_by_college_id ||= all_college_seasons.index_by(&:college_id)
  end

  def college_seasons_by_conference
    @college_seasons_by_conference ||= all_college_seasons.group_by(&:conference)
  end

  def team_json(college_season)
    games = scheduled_games(college_season)
    played_games, remaining_games = games.partition { |g| g[:played] }
    record = record_json(played_games)

    {
      college: college_json(college_season.college, college_season.conference),
      coach: { id: college_season.coach.id, name: college_season.coach.name },
      ratings: ratings_json(college_season, with_preseason: true),
      record: record,
      record_note: record_note(college_season, record),
      conference_standing: conference_standing_json(college_season),
      vegas_context: vegas_context_json(college_season, games, played_games),
      notable_results: notable_results_json(played_games),
      player_of_the_season: player_of_the_season_json(college_season),
      team_stats: team_stats_json(college_season, played_games.size),
      played_schedule: played_games.map { |g| played_game_json(g) },
      remaining_schedule: remaining_games.map { |g| remaining_game_json(g) }
    }
  end

  def player_of_the_season_json(college_season)
    winner = college_season.player_of_the_season
    return nil unless winner

    student_season = winner[:student_season]
    {
      name: student_season.student.name,
      position: student_season.position,
      class_year: student_season.class_year,
      overall: student_season.overall,
      offensive_awards: winner[:offensive_awards],
      defensive_awards: winner[:defensive_awards]
    }
  end

  def college_json(college, conference)
    { id: college.id, name: college.name, conference: conference }
  end

  # `with_preseason` adds how the team started the season, for the team's own card (not its opponents').
  def ratings_json(college_season, with_preseason: false)
    return nil unless college_season

    ratings = { overall: college_season.overall, offense: college_season.offense, defense: college_season.defense }
    return ratings unless with_preseason && college_season.preseason_overall

    ratings.merge(preseason: { overall: college_season.preseason_overall, offense: college_season.preseason_offense, defense: college_season.preseason_defense })
  end

  # Derived directly from recorded game results rather than
  # college_season.wins/losses — that column is maintained separately (via
  # a standings screenshot commit) and can lag behind box scores that have
  # already been entered. See record_note.
  def record_json(played_games)
    wins = played_games.count { |g| g[:result][:won] }
    losses = played_games.size - wins
    conference_games = played_games.select { |g| conference_game?(g) }
    conference_wins = conference_games.count { |g| g[:result][:won] }
    conference_losses = conference_games.size - conference_wins

    { wins: wins, losses: losses, conference_wins: conference_wins, conference_losses: conference_losses }
  end

  def conference_game?(game)
    team_conference = game[:college_season].conference
    team_conference.present? && team_conference == game[:opponent]&.conference
  end

  def record_note(college_season, derived_record)
    return nil if college_season.wins.nil? && college_season.losses.nil?
    return nil if college_season.wins == derived_record[:wins] && college_season.losses == derived_record[:losses]

    "Heads up: the official conference standings still show #{college_season.wins}-#{college_season.losses} for " \
      "this team — the record and conference standing here are calculated straight from recorded games, so they " \
      "may be a result or two ahead of what's officially posted."
  end

  def conference_standing_json(college_season)
    conference = college_season.conference
    return nil unless conference

    ranked = college_seasons_by_conference.fetch(conference, [])
                                           .sort_by { |cs| [ -win_pct(cs.conference_wins, cs.conference_losses), -win_pct(cs.wins, cs.losses) ] }
    { rank: ranked.index(college_season) + 1, of: ranked.size }
  end

  def win_pct(wins, losses)
    total = wins.to_i + losses.to_i
    return 0.0 if total.zero?

    wins.to_f / total
  end

  # Every game on the schedule, Week 0 included (a real game in this dynasty,
  # same as WinTotalsSerializer so the preseason number covers the same
  # games), tagged with whether it's been played and, if so, the result. Memoized per college_season
  # since EndOfSeasonReportCardSerializer looks this up again for an
  # opponent's own record (see opponent_final_record) — often the same
  # opponent across several of our teams' schedules.
  def scheduled_games(college_season)
    @scheduled_games_cache ||= {}
    @scheduled_games_cache[college_season.id] ||= college_season.games
                                                                  .includes(:home_college, :away_college, :college_game_stats, week: :season)
                                                                  .map { |game| [ game, game.week ] }
                                                                  .sort_by { |_game, week| week.number }
                                                                  .map { |game, week| game_context(college_season, game, week) }
  end

  def game_context(college_season, game, week)
    home = game.home_college_id == college_season.college_id
    opponent_college = home ? game.away_college : game.home_college
    result = game_result(game, college_season.college_id)

    {
      college_season: college_season,
      game: game,
      week: week,
      home: home,
      neutral_site: game.neutral_site?,
      opponent_college: opponent_college,
      opponent: college_seasons_by_college_id[opponent_college.id],
      played: result.present?,
      result: result
    }
  end

  def game_result(game, college_id)
    stats = game.college_game_stats.index_by(&:college_id)
    team_stat = stats[college_id]
    opponent_stat = stats.values.find { |s| s.college_id != college_id }
    return nil unless team_stat&.final_score && opponent_stat&.final_score

    { won: team_stat.final_score > opponent_stat.final_score, team_score: team_stat.final_score, opponent_score: opponent_stat.final_score }
  end

  def pregame_projection(game)
    probability = @calculator.win_probability(game[:college_season], game[:opponent], home: game[:home])
    @calculator.game_projection(probability)
  end

  # Recomputes the same number WinTotalsSerializer would have published
  # preseason (team ratings don't change once the season starts), then
  # compares actual results through games played against what the pregame
  # leans on those same games would have expected, plus a live re-projection
  # for the rest of the way.
  #
  # The preseason number is the one the Win Totals show published (saved when
  # it was generated); a season whose show predates that falls back to
  # rebuilding it from current ratings, which may have drifted a little.
  #
  # A win total is a regular-season number: the conference championship and any
  # bowl or playoff game neither count toward the wins nor belong in the
  # schedule the line is rebuilt from. Their record is reported separately.
  def vegas_context_json(college_season, all_games, played_games)
    postseason_games = played_games.reject { |g| counts_toward_win_total?(g) }
    all_games = all_games.select { |g| counts_toward_win_total?(g) }
    played_games = played_games.select { |g| counts_toward_win_total?(g) }
    wins_so_far = played_games.count { |g| g[:result][:won] }
    expected_through_played = played_games.sum { |g| @calculator.win_probability(college_season, g[:opponent], home: g[:home]) }
    remaining_games = all_games - played_games
    remaining_expected = remaining_games.sum { |g| @calculator.win_probability(college_season, g[:opponent], home: g[:home]) }

    {
      preseason_win_total: college_season.preseason_win_total&.to_f || @calculator.vegas_win_total(college_season, all_games),
      games_played: played_games.size,
      wins_so_far: wins_so_far,
      expected_wins_through_played_games: expected_through_played.round(2),
      pace_differential: (wins_so_far - expected_through_played).round(2),
      updated_projected_wins: (wins_so_far + remaining_expected).round(2),
      postseason_record: postseason_record_json(postseason_games)
    }
  end

  def counts_toward_win_total?(game)
    !game[:week].post_season && !game[:week].conference_championship
  end

  # The conference championship and bowl/playoff results, kept out of the win
  # total; nil when the team played none.
  def postseason_record_json(games)
    return nil if games.empty?

    wins = games.count { |g| g[:result][:won] }
    { wins: wins, losses: games.size - wins }
  end

  # A win the preseason numbers said was more likely a loss, or a loss the
  # preseason numbers said was more likely a win.
  def notable_results_json(played_games)
    signature_wins = played_games.select { |g| g[:result][:won] && pregame_projection(g) == :likely_loss }
    bad_losses = played_games.select { |g| !g[:result][:won] && pregame_projection(g) == :likely_win }

    {
      signature_wins: signature_wins.map { |g| notable_game_json(g) },
      bad_losses: bad_losses.map { |g| notable_game_json(g) }
    }
  end

  def notable_game_json(game)
    {
      week_number: game[:week].number,
      week_label: week_label_for(game[:week]),
      home: game[:home],
      neutral_site: game[:neutral_site],
      opponent: college_json(game[:opponent_college], game[:opponent]&.conference),
      score: { team: game[:result][:team_score], opponent: game[:result][:opponent_score] }
    }
  end

  # A conference championship or bowl week reads better by its actual name
  # than a bare week number — mirrors the same labeling SeasonWeeksSerializer
  # uses for the weekly recap show.
  def week_label_for(week)
    return "Conference Championship" if week.conference_championship
    return week.name.presence || "Bowl Game" if week.post_season

    "Week #{week.number}"
  end

  # Our teams' numbers come from their own box scores, so they're always complete and current. The conference ranks
  # for points come from every team's final scores; the rest from each team's latest TeamStatSnapshot (the league
  # sync's Team Stats section), and are only shown while ours cover the games played (see team_stats_staleness).
  def team_stats_json(college_season, games_played)
    games = box_score_games(college_season)
    {
      games_played: games_played,
      offense: stat_group_json(college_season, OFFENSE_STAT_COLUMNS, games, games_played)
                 .merge(yards_per_play: rate_stat_json(college_season, games)),
      defense: stat_group_json(college_season, DEFENSE_STAT_COLUMNS, games, games_played)
    }
  end

  def stat_group_json(college_season, columns, games, games_played)
    columns.index_with do |column|
      values = games.filter_map { |own, opp, sacks| BOX_SCORE_STATS.fetch(column).call(own, opp, sacks) }
      next nil if values.empty?

      total = values.sum
      total = total.round(1) if total.is_a?(Float)
      {
        total: total,
        per_game: (total.to_f / values.size).round(1),
        games: (values.size if values.size < games_played),
        conference_rank: conference_stat_rank(college_season, column)
      }.compact
    end
  end

  def rate_stat_json(college_season, games)
    with_plays = games.select { |own, _opp, _sacks| own.total_offense && own.total_plays.to_i.positive? }
    return nil if with_plays.empty?

    value = (with_plays.sum { |own, _, _| own.total_offense }.to_f / with_plays.sum { |own, _, _| own.total_plays }).round(1)
    { rate: value, conference_rank: conference_stat_rank(college_season, :yards_per_play) }.compact
  end

  # [our stat, opponent's stat, our sacks] for every played game. A game synced with only its final score still
  # counts toward points; its yardage fields are nil and are skipped stat by stat.
  def box_score_games(college_season)
    played = scheduled_games(college_season).select { |g| g[:played] }
    sacks = StudentGameStat.joins(student_season: :college_season)
                           .where(game_id: played.map { |g| g[:game].id }, college_seasons: { college_id: college_season.college_id })
                           .group(:game_id).sum(:defense_sacks)
    played.map do |g|
      stats = g[:game].college_game_stats.index_by(&:college_id)
      own = stats[college_season.college_id]
      opp = stats.values.find { |s| s.college_id != college_season.college_id }
      [ own, opp, (sacks[g[:game].id] if own.total_offense) ]
    end
  end

  public

  # The team stats behind the non-points ranks come from the league sync's Team Stats section, so they can be left from
  # an earlier week if it wasn't run. They're current when each coached team's latest snapshot covers its games (all
  # of them, or all but the postseason, for a season whose stats were taken before the bowls), or all but a game from
  # the week still being played, which is added from its box score (see games_since_snapshot). One entry per team that
  # isn't.
  def team_stats_staleness
    coached_college_seasons.filter_map do |cs|
      played = scheduled_games(cs).select { |g| g[:played] }
      counts = [ played.size, played.reject { |g| g[:week].post_season }.size ]
      snapshot = latest_snapshots[cs.id]
      next if snapshot && (counts.include?(snapshot.games_played) || games_since_snapshot(cs).any?)

      { team: cs.college.name, saved_games: snapshot&.games_played, actual_games: counts.first,
        through: snapshot&.week && week_label_for(snapshot.week) }
    end
  end

  # What the podcast panel shows when the team stats are behind: what to run and why.
  def missing_inputs_message
    stale = team_stats_staleness
    return nil if stale.empty?

    example = stale.first
    detail = if example[:saved_games].nil?
      "#{example[:team]} has none saved"
    else
      "the saved ones #{example[:through] ? "only run through #{example[:through]}" : "don't match the games played"} " \
        "(#{example[:team]}: #{example[:saved_games]} games saved, #{example[:actual_games]} played)"
    end
    "Import this season's team stats first (Dynasty Updates → League Sync → Team Stats): #{detail}. " \
      "Every team's conference ranks for yards, touchdowns and sacks come from them."
  end

  private

  def team_stats_current?
    return @team_stats_current if defined?(@team_stats_current)

    @team_stats_current = team_stats_staleness.empty?
  end

  # Ranked on a per-game basis (total ÷ games actually played) rather than
  # season totals, so a team that's had a bye isn't penalized against one
  # that hasn't — same reasoning as the per-game figures shown alongside.
  def conference_stat_rank(college_season, column)
    conference = college_season.conference
    return nil unless conference
    return nil unless SCORE_STATS.include?(column) || team_stats_current?

    leaderboard = conference_stat_leaderboard(conference, column)
    index = leaderboard.index { |cs_id, _value| cs_id == college_season.id }
    return nil unless index

    { rank: index + 1, of: leaderboard.size }
  end

  def conference_stat_leaderboard(conference, column)
    @conference_stat_leaderboards ||= {}
    @conference_stat_leaderboards[[ conference, column ]] ||= begin
      direction = STAT_DIRECTIONS.fetch(column)
      entries = college_seasons_by_conference.fetch(conference, []).filter_map do |cs|
        value = stat_per_game_value(cs, column)
        [ cs.id, value ] unless value.nil?
      end
      entries.sort_by { |_cs_id, value| direction == :higher ? -value : value }
    end
  end

  def stat_per_game_value(college_season, column)
    return score_per_game(college_season, column) if SCORE_STATS.include?(column)

    snapshot = latest_snapshots[college_season.id] or return nil
    added = games_since_snapshot(college_season)
    return column == :yards_per_play ? snapshot.yards_per_play : snapshot.per_game(column) if added.empty?
    return yards_per_play_with(snapshot, added) if column == :yards_per_play

    total = snapshot.public_send(column)
    values = added.map { |own, opp, sacks| BOX_SCORE_STATS.fetch(column).call(own, opp, sacks) || 0 }
    (total + values.sum).to_f / (snapshot.games_played + added.size) if total
  end

  # The game only adds a week's games to its Team Stats when the league advances, so a team that has already played
  # this week is a game short however often the stats are synced. Those games' box scores (as box_score_games gives
  # them) when that's exactly what the team's latest snapshot is missing: it counts every game before its own week and
  # none from it. Empty when nothing is missing, or when the gap is anything else (which is then really out of date).
  def games_since_snapshot(college_season)
    @games_since_snapshot ||= {}
    @games_since_snapshot[college_season.id] ||= begin
      week = latest_snapshots[college_season.id]&.week
      played = scheduled_games(college_season).select { |g| g[:played] }
      earlier = week ? played.count { |g| g[:week].number < week.number } : 0
      this_week = week ? played.select { |g| g[:week].number == week.number } : []
      if this_week.any? && played.size == earlier + this_week.size && latest_snapshots[college_season.id].games_played == earlier
        ids = this_week.map { |g| g[:game].id }
        added = box_score_games(college_season).select { |own, _opp, _sacks| ids.include?(own.game_id) }
        added.all? { |own, opp, _sacks| own.total_offense && opp&.total_offense } ? added : []
      else
        []
      end
    end
  end

  # The snapshot has no play count, but its yards and yards per play give it.
  def yards_per_play_with(snapshot, added)
    return nil unless snapshot.total_offensive_yards && snapshot.yards_per_play.to_f.positive?

    added = added.select { |own, _opp, _sacks| own.total_plays.to_i.positive? }
    plays = snapshot.total_offensive_yards / snapshot.yards_per_play + added.sum { |own, _, _| own.total_plays }
    (snapshot.total_offensive_yards + added.sum { |own, _, _| own.total_offense }) / plays
  end

  def latest_snapshots
    @latest_snapshots ||= TeamStatSnapshot.latest_by_college_season(@season)
  end

  # Points scored or allowed a game from final scores, for any team in the conference.
  def score_per_game(college_season, column)
    totals = score_totals[college_season.college_id]
    return nil unless totals && totals[:games].positive?

    (column == :points_scored ? totals[:for] : totals[:against]).to_f / totals[:games]
  end

  def score_totals
    @score_totals ||= begin
      totals = Hash.new { |hash, id| hash[id] = { for: 0, against: 0, games: 0 } }
      Game.joins(:week).where(weeks: { season_id: @season.id }).includes(:college_game_stats).find_each do |game|
        stats = game.college_game_stats
        next unless stats.size == 2 && stats.all?(&:final_score)

        a, b = stats
        [ [ a, b ], [ b, a ] ].each do |own, opp|
          totals[own.college_id][:for] += own.final_score
          totals[own.college_id][:against] += opp.final_score
          totals[own.college_id][:games] += 1
        end
      end
      totals
    end
  end

  def played_game_json(game)
    {
      week_number: game[:week].number,
      week_label: week_label_for(game[:week]),
      home: game[:home],
      neutral_site: game[:neutral_site],
      opponent: college_json(game[:opponent_college], game[:opponent]&.conference),
      opponent_ratings: ratings_json(game[:opponent]),
      result: game[:result],
      pregame_projection: pregame_projection(game)
    }
  end

  def remaining_game_json(game)
    {
      week_number: game[:week].number,
      week_label: week_label_for(game[:week]),
      home: game[:home],
      neutral_site: game[:neutral_site],
      opponent: college_json(game[:opponent_college], game[:opponent]&.conference),
      opponent_ratings: ratings_json(game[:opponent]),
      projection: pregame_projection(game)
    }
  end
end
