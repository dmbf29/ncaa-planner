# The data behind one Game Preview card (GamePreviews::Card): a TV-style scouting report of a game an episode
# previews, built on the Big Game Breakdown's own game hash (records, line, quarterbacks, key players, injuries, film
# room) so the card and the pod never disagree, plus what only a graphic has room for:
#
#   stats     season-to-date team stats with national ranks (every FBS team, from the league sync's Team Stats)
#   scheme    how each offense actually plays, from its box scores: plays per game, run/pass split of the snaps, time
#             of possession, yards per carry and per throw, boiled down to a label ("GROUND & POUND", "AIR RAID")
#   résumé    best win and worst loss (opponent ranked at the time first, else its record now), the combined record of
#             the teams it has played, and the last five results
#
# Everything is read through the week before the game, the same cut-off the pod uses. Nothing is locked or saved:
# the BGB serializer is asked with lock: false, so the card shows the picks the episode already locked, if any.
module GamePreviews
  class Report
    TAPE = [
      # key, label, how to read it from a snapshot, :desc when bigger is better, format
      [ :points, "POINTS / G", ->(s) { s.per_game(:points_scored) }, :desc, :one ],
      [ :points_allowed, "POINTS ALLOWED / G", ->(s) { s.per_game(:points_allowed) }, :asc, :one ],
      [ :yards, "TOTAL YARDS / G", ->(s) { s.per_game(:total_offensive_yards) }, :desc, :int ],
      [ :yards_per_play, "YARDS / PLAY", ->(s) { s.yards_per_play }, :desc, :one ],
      [ :passing, "PASS YARDS / G", ->(s) { s.per_game(:passing_yards) }, :desc, :int ],
      [ :rushing, "RUSH YARDS / G", ->(s) { s.per_game(:rushing_yards) }, :desc, :int ],
      [ :yards_allowed, "YARDS ALLOWED / G", ->(s) { s.per_game(:total_yards_allowed) }, :asc, :int ],
      [ :third_down, "3RD DOWN %", ->(s) { percent(s.third_down_conversions, s.third_down_attempts) }, :desc, :pct ],
      [ :red_zone, "RED ZONE TD %", ->(s) { percent(s.red_zone_touchdowns, s.red_zone_trips) }, :desc, :pct ],
      [ :red_zone_defense, "RED ZONE TD % ALLOWED", ->(s) { percent(s.red_zone_touchdowns_allowed, s.red_zone_trips_allowed) }, :asc, :pct ],
      [ :sacks, "SACKS / G", ->(s) { s.per_game(:defensive_sacks) }, :desc, :one ],
      [ :turnover_margin, "TURNOVER MARGIN", ->(s) { s.turnover_margin }, :desc, :signed ]
    ].freeze

    # Counting stats that grow with the length of the game. Games our coaches play use short quarters (about 24
    # minutes of clock) while simulated CPU games run the full 60, so these are ranked among CPU teams only, a coached
    # team gets no national rank on them, and they're not compared between a coached team and a CPU one. Rates
    # (yards per play, conversion percentages) are ranked across everyone.
    VOLUME = %i[points points_allowed yards passing rushing yards_allowed sacks turnover_margin].freeze

    # Ranks only mean something among teams that have played; a rank in the top/bottom this many is called out.
    STANDOUT_RANK = 25

    def self.percent(made, tries)
      made.to_f / tries * 100 if made && tries.to_i.positive?
    end

    def initialize(season, week_number)
      @season = season
      @week = season.weeks.find_by!(number: week_number)
      @data = BigGameBreakdownSerializer.new(season, week_number, lock: false).as_json
    end

    attr_reader :week

    # The game ids this week's preview covers, in the pod's running order.
    def game_ids = @data[:games].pluck(:id)

    def for_game(game_id)
      game_hash = @data[:games].find { |candidate| candidate[:id] == game_id } or return nil
      game = Game.includes(:home_college, :away_college, week: :season).find(game_id)

      {
        id: game.id,
        week_label: Podcast::PreviewWeek.label(@week),
        year: @season.year,
        kickoff: game.time && game.time.in_time_zone(PodcastShow::TIME_ZONE),
        broadcast: game_hash[:broadcast].to_s.sub(/\Ashowing on /i, "").sub(/\Astreaming on /i, ""),
        tags: tags(game, game_hash),
        neutral: game_hash[:neutral_site],
        line: line(game_hash),
        series: series(game_hash),
        away: team(game, game.away_college, game_hash[:away], game_hash[:quarterback_duel][:away], game_hash, :away),
        home: team(game, game.home_college, game_hash[:home], game_hash[:quarterback_duel][:home], game_hash, :home),
        picks: game_hash[:picks]
      }
    end

    private

    def tags(game, game_hash)
      [
        game.bowl_name.presence,
        (game_hash[:cfp] && "COLLEGE FOOTBALL PLAYOFF"),
        (game_hash[:championship_conference] && "#{game_hash[:championship_conference]} CHAMPIONSHIP"),
        ("RIVALS SHOWDOWN" if game_hash[:both_user_coached]),
        ("RANKED MATCHUP" if game_hash.dig(:stakes, :ranked_matchup)),
        ("#{game_hash.dig(:home, :college, :conference)} GAME" if game_hash[:conference_game])
      ].compact.map(&:upcase).uniq.then { |tags| tags.many? && tags.first.match?(/CFP|PLAYOFF/) ? tags - [ "COLLEGE FOOTBALL PLAYOFF" ] : tags }.first(2)
    end

    def line(game_hash)
      line = game_hash[:line] or return nil
      favorite_side = line[:favorite_is_home] ? :home : :away
      {
        favorite_side: favorite_side,
        spread: line[:spread].to_f.abs,
        total: line[:total],
        home_win_probability: line[:home_win_probability]
      }
    end

    def series(game_hash)
      meetings = Array(game_hash.dig(:stakes, :previous_meetings))
      return { first_meeting: true } if meetings.empty?

      last = meetings.last
      winner, loser = [ last[:home], last[:away] ].sort_by { |side| -side[:score] }
      { first_meeting: false, wins: game_hash.dig(:stakes, :series), count: meetings.size,
        last: "#{last[:year]}: #{winner[:name]} #{winner[:score]}-#{loser[:score]}" }
    end

    # ---- one team --------------------------------------------------------------

    def team(game, college, hash, quarterback, game_hash, side)
      college_season = college_seasons[college.id]
      results = results_for(college.id)
      {
        college: college,
        name: college.name,
        conference: hash.dig(:college, :conference),
        user_coached: hash[:user_coached],
        coach: hash.dig(:coach, :name),
        rank: hash[:ranking],
        record: hash[:record],
        conference_record: hash[:conference_record],
        streak: hash[:streak] && "#{hash[:streak][:kind]}#{hash[:streak][:length]}",
        ratings: hash[:ratings],
        form: results.last(5).map { |result| form_chip(result) },
        best_win: best_win(results),
        worst_loss: worst_loss(results),
        opponents_record: opponents_record(results),
        stats: tape(college_season),
        scheme: scheme(college_season, college.id),
        quarterback: quarterback && player(quarterback, heisman_names(hash), college_season),
        players: key_players(hash, college_season),
        injuries: injuries(hash),
        edge: edge(game_hash, college.name),
        side: side
      }
    end

    def heisman_names(hash) = Array(hash[:heisman_candidates]).pluck(:name)

    def form_chip(result)
      { won: result[:won], score: "#{result[:team_score]}-#{result[:opponent_score]}",
        opponent: abbrev_for(result[:opponent]), opponent_name: result[:opponent], week_number: result[:week_number],
        at: result[:neutral_site] ? "vs" : (result[:home] ? "vs" : "@") }
    end

    # The win over the best opponent: ranked at the time first (best rank), then by the opponent's record now.
    def best_win(results)
      wins = results.select { |result| result[:won] }
      result = wins.max_by { |candidate| opponent_quality(candidate) }
      result && resume_line(result)
    end

    # The loss to the weakest opponent, the one a scout would circle; the bigger margin breaks a tie.
    def worst_loss(results)
      losses = results.reject { |result| result[:won] }
      result = losses.min_by { |candidate| [ opponent_quality(candidate), candidate[:team_score] - candidate[:opponent_score] ] }
      result && resume_line(result)
    end

    def resume_line(result)
      record = records[result[:opponent_id]]
      {
        score: "#{result[:won] ? 'W' : 'L'} #{result[:team_score]}-#{result[:opponent_score]}",
        opponent: result[:opponent],
        opponent_rank: result[:opponent_rank],
        opponent_record: record && "#{record[:wins]}-#{record[:losses]}",
        at: result[:neutral_site] ? "vs" : (result[:home] ? "vs" : "@"),
        week_number: result[:week_number]
      }
    end

    def opponent_quality(result)
      return [ 2, 26 - result[:opponent_rank] ] if result[:opponent_rank]

      record = records[result[:opponent_id]]
      return [ 0, 0 ] unless record && fbs?(result[:opponent_id])

      games = record[:wins] + record[:losses]
      [ 1, games.zero? ? 0.5 : record[:wins].to_f / games ]
    end

    # The combined record of everyone it has played, in all their games (strength of schedule so far).
    def opponents_record(results)
      return nil if results.empty?

      totals = results.map { |result| records[result[:opponent_id]] }.compact
      { wins: totals.sum { |r| r[:wins] }, losses: totals.sum { |r| r[:losses] } }
    end

    def tape(college_season)
      snapshot = college_season && snapshots[college_season.id]
      return nil unless snapshot

      rows = TAPE.to_h do |key, label, value_of, direction, format|
        value = value_of.call(snapshot)
        rank = VOLUME.include?(key) && coached?(college_season) ? nil : rank_of(key, value)
        [ key, value.nil? ? nil : { label: label, value: value, text: format_value(value, format), rank: rank, volume: VOLUME.include?(key), direction: direction } ]
      end
      { games: snapshot.games_played, through_week_number: snapshot.week.number, teams: snapshots.size, rows: rows }
    end

    def format_value(value, format)
      case format
      when :int then value.round.to_s
      when :one then format("%.1f", value)
      when :pct then "#{value.round}%"
      when :signed then value.positive? ? "+#{value}" : value.to_s
      end
    end

    # 1 + the number of teams strictly better (ties share a rank).
    def rank_of(key, value)
      _key, _label, value_of, direction = TAPE.find { |row| row.first == key }
      @values ||= {}
      pool = VOLUME.include?(key) ? snapshots.values.reject { |snapshot| coached?(snapshot.college_season) } : snapshots.values
      values = @values[key] ||= pool.filter_map { |snapshot| value_of.call(snapshot) }
      1 + values.count { |other| direction == :desc ? other > value : other < value }
    end

    # How the offense plays, from its own box scores: shares and rates only, never per-game volume, because games our
    # coaches play use short quarters (about 24 minutes of clock) while simulated CPU games run the full 60, so
    # plays per game or minutes of possession can't be compared across the two. Snaps, not yards: a team that runs 40
    # times for 120 yards is a running team even if it throws for 250. Falls back to the yardage split from Team
    # Stats without box scores.
    def scheme(college_season, college_id)
      boxes = box_scores_for(college_id)
      snapshot = college_season && snapshots[college_season.id]
      rushes = boxes.sum { |box| box.rushes.to_i }
      passes = boxes.sum { |box| box.passing_attempts.to_i }
      snaps = rushes + passes
      run_share =
        if snaps.positive? then rushes.to_f / snaps
        elsif snapshot&.rushing_yards && snapshot&.passing_yards && (snapshot.rushing_yards + snapshot.passing_yards).positive?
          snapshot.rushing_yards.to_f / (snapshot.rushing_yards + snapshot.passing_yards)
        end
      return nil unless run_share

      yards_per_rush = rushes.positive? ? (boxes.sum { |box| box.rushing_yards.to_i }.to_f / rushes).round(1) : nil
      yards_per_pass = passes.positive? ? (boxes.sum { |box| box.passing_yards.to_i }.to_f / passes).round(1) : nil
      {
        run_share: run_share,
        by: snaps.positive? ? "plays" : "yards",
        yards_per_rush: yards_per_rush,
        yards_per_pass: yards_per_pass,
        possession_share: possession_share(college_id),
        label: scheme_label(run_share, yards_per_rush, yards_per_pass),
        explosive: (rank = tape_rank(college_season, :yards_per_play)) && rank <= STANDOUT_RANK,
        defense: defense_label(college_season)
      }
    end

    # Its share of the clock in the games where both sides' possession time is on file.
    def possession_share(college_id)
      own = opponent = 0
      season_games.each do |game|
        stats = game.college_game_stats.index_by(&:college_id)
        mine = stats[college_id]
        theirs = stats.values.find { |stat| stat.college_id != college_id }
        next unless mine&.time_of_possession.to_i.positive? && theirs&.time_of_possession.to_i.positive?

        own += mine.time_of_possession
        opponent += theirs.time_of_possession
      end
      own.positive? ? own.to_f / (own + opponent) : nil
    end

    # From the run/pass split of the snaps and how well each works (rates only, see VOLUME).
    def scheme_label(run_share, yards_per_rush, yards_per_pass)
      if run_share >= 0.6 then "GROUND & POUND"
      elsif run_share >= 0.53 then "RUN-FIRST"
      elsif run_share <= 0.4 then "AIR RAID"
      elsif run_share <= 0.46 then "PASS-FIRST"
      elsif yards_per_rush.to_f >= 5.0 && yards_per_pass.to_f >= 7.5 then "DUAL THREAT"
      else "BALANCED"
      end
    end

    # What the defense is known for, from where it ranks nationally. A coached team has no rank on counting stats
    # (VOLUME), so only its red-zone defense can earn it a label.
    def defense_label(college_season)
      candidates = {
        sacks: "PASS RUSH",
        turnover_margin: "BALLHAWKS",
        points_allowed: "STINGY",
        yards_allowed: "SUFFOCATING",
        red_zone_defense: "RED ZONE WALL"
      }
      ranked = candidates.keys.filter_map { |key| (rank = tape_rank(college_season, key)) && [ key, rank ] }
      key, rank = ranked.min_by(&:last)
      return nil unless key

      worst = ranked.max_by(&:last).last
      return "LEAKY" if rank > STANDOUT_RANK && worst > snapshots.size - STANDOUT_RANK && tape_rank(college_season, :points_allowed).to_i > snapshots.size - STANDOUT_RANK
      return nil if rank > STANDOUT_RANK

      candidates[key]
    end

    def coached?(college_season) = college_season&.coach_id.present?

    def tape_rank(college_season, key)
      tape(college_season)&.dig(:rows, key, :rank)
    end

    # ---- players -----------------------------------------------------------------

    def key_players(hash, college_season)
      heisman = heisman_names(hash)
      offense = Array(hash.dig(:key_players, :offense)).first(2)
      defense = Array(hash.dig(:key_players, :defense)).max_by(2) { |player| defensive_impact(player) }
      (offense + defense).map { |player| player(player, heisman, college_season) }
    end

    def defensive_impact(player)
      line = player.dig(:season_stats, :defense)
      return player[:overall].to_i / 100.0 unless line

      line[:sacks].to_f * 3 + line[:interceptions].to_i * 4 + line[:tfl].to_i * 1.5 + line[:tackles].to_i * 0.3
    end

    def player(hash, heisman_names, college_season)
      student_season = roster_player(college_season, hash[:name], hash[:position])
      {
        name: hash[:name],
        position: hash[:position],
        overall: hash[:overall],
        archetype: student_season&.archetype,
        ratings: key_ratings(student_season),
        class_year: hash[:class_year],
        dev_trait: hash[:dev_trait],
        heisman: heisman_names.include?(hash[:name]),
        line: stat_line(hash[:position], hash[:season_stats]),
        last_game: last_game_note(hash[:last_game])
      }
    end

    def stat_line(position, stats)
      return nil unless stats

      pass, rush, rec, defense = stats.values_at(:passing, :rushing, :receiving, :defense)
      parts =
        if position == "QB" && pass
          [ "#{pass[:completions]}/#{pass[:attempts]}", "#{pass[:yards]} YDS", "#{pass[:tds]} TD", "#{pass[:interceptions]} INT" ] +
            (rush && rush[:yards].to_i >= 100 ? [ "#{rush[:yards]} RUSH" ] : [])
        elsif rush && (rec.nil? || rush[:yards].to_i >= rec[:yards].to_i)
          [ "#{rush[:carries]} CAR", "#{rush[:yards]} YDS", "#{rush[:avg]} AVG", "#{rush[:tds]} TD" ]
        elsif rec
          [ "#{rec[:receptions]} REC", "#{rec[:yards]} YDS", "#{rec[:tds]} TD" ]
        elsif defense
          [ "#{defense[:tackles]} TKL", ("#{defense[:tfl]} TFL" if defense[:tfl].to_i.positive?),
            ("#{format_number(defense[:sacks])} SACK" if defense[:sacks].to_f.positive?),
            ("#{defense[:interceptions]} INT" if defense[:interceptions].to_i.positive?) ].compact
        end
      parts&.join(" · ")
    end

    # A word on his last game for the card ("BIG GAME LAST WEEK"); verdict is PlayerGameForm's big_game / rough_game.
    def last_game_note(last_game)
      return nil unless last_game

      highs = Array(last_game[:season_highs])
      case last_game[:verdict]
      when "big_game" then highs.any? ? "Big game last time out · season high in #{highs.first}" : "Big game last time out"
      when "rough_game" then "Rough game last time out"
      else highs.any? ? "Season high in #{highs.first} last time out" : nil
      end
    end

    # The in-game ratings that decide how a player plays at his position, as the game abbreviates them (THP, BCV,
    # MCV, ...), from the full ratings the roster import saves for every player, CPU teams' included.
    KEY_RATINGS = {
      "QB" => %w[THP SAC DAC], "HB" => %w[SPD BCV BTK], "FB" => %w[RBK BTK TRK],
      "WR" => %w[SPD CTH DRR], "TE" => %w[CTH SPD RBK],
      "LT" => %w[PBK RBK STR], "LG" => %w[PBK RBK STR], "C" => %w[PBK RBK STR], "RG" => %w[PBK RBK STR], "RT" => %w[PBK RBK STR],
      "LEDG" => %w[SPD PMV FMV], "REDG" => %w[SPD PMV FMV], "DT" => %w[PMV BSH STR],
      "SAM" => %w[SPD TAK PUR], "MIKE" => %w[TAK PRC PUR], "WILL" => %w[SPD TAK PUR],
      "CB" => %w[SPD MCV ZCV], "FS" => %w[SPD ZCV PRC], "SS" => %w[ZCV TAK POW],
      "K" => %w[KPW KAC], "P" => %w[KPW KAC]
    }.freeze

    def key_ratings(student_season)
      return [] unless student_season&.ratings.present?

      KEY_RATINGS.fetch(student_season.position, []).filter_map do |label|
        value = student_season.ratings[TeamBuilderCsv::RATING_CODES.fetch(label)]
        { label: label, value: value } if value
      end
    end

    # The roster row behind a player in the BGB hash (which names him but carries no id).
    def roster_player(college_season, name, position)
      return nil unless college_season

      @rosters ||= {}
      roster = @rosters[college_season.id] ||= college_season.student_seasons.includes(:student).to_a
      matches = roster.select { |player| player.student.name == name }
      matches.find { |player| player.position == position } || matches.first
    end

    def format_number(value) = value.to_f.to_s.sub(/\.0\z/, "")

    def injuries(hash)
      Array(hash[:injuries]).reject { |injury| injury[:status] == "returning_this_game" }
                            .sort_by { |injury| [ injury[:starter] ? 0 : 1, -injury[:overall].to_i ] }
                            .first(3)
                            .map do |injury|
        { name: injury[:name], position: injury[:position], overall: injury[:overall], starter: injury[:starter],
          status: injury[:status] == "out_for_season" ? "OUT FOR SEASON" : "OUT", description: injury[:description] }
      end
    end

    # This team's offense's best matchup against the other defense (film room), if it's a real edge.
    def edge(game_hash, name)
      best = Array(game_hash.dig(:film_room, :matchups)).select { |matchup| matchup[:offense] == name }.max_by { |matchup| matchup[:edge] }
      return nil unless best && best[:edge] >= 3

      { label: best[:label], edge: best[:edge], offense_rating: best[:offense_rating], defense_rating: best[:defense_rating] }
    end

    # ---- season data -------------------------------------------------------------

    def college_seasons
      @college_seasons ||= @season.college_seasons.includes(:college).index_by(&:college_id)
    end

    def fbs?(college_id)
      college_season = college_seasons[college_id]
      college_season.present? && !college_season.college.name.start_with?("FCS ")
    end

    def season_games
      @season_games ||= Game.joins(:week).where(weeks: { season_id: @season.id }).where("weeks.number < ?", @week.number)
                            .includes(:college_game_stats, :week, :home_college, :away_college).to_a
    end

    # college_id => every game it played this season before this week, oldest first, with the opponent's rank
    # entering that game.
    def results_for(college_id)
      @results ||= season_games.each_with_object(Hash.new { |h, k| h[k] = [] }) do |game, by_team|
        scores = game.college_game_stats.to_h { |stat| [ stat.college_id, stat.final_score ] }
        next unless scores[game.home_college_id] && scores[game.away_college_id]

        [ [ game.home_college_id, game.away_college_id, true ], [ game.away_college_id, game.home_college_id, false ] ].each do |team_id, opponent_id, home|
          by_team[team_id] << {
            game_id: game.id, week_number: game.week.number, opponent_id: opponent_id,
            opponent: (home ? game.away_college : game.home_college).name,
            opponent_rank: rank_entering(game.week_id, opponent_id),
            home: home, neutral_site: game.neutral_site?,
            team_score: scores[team_id], opponent_score: scores[opponent_id], won: scores[team_id] > scores[opponent_id]
          }
        end
      end
      @results[college_id].sort_by { |result| result[:week_number] }
    end

    def records
      @records ||= college_seasons.keys.to_h do |college_id|
        results = results_for(college_id)
        [ college_id, { wins: results.count { |r| r[:won] }, losses: results.count { |r| !r[:won] } } ]
      end
    end

    def rank_entering(week_id, college_id)
      @rankings ||= CollegeWeekRanking.where(week_id: @season.week_ids).pluck(:week_id, :college_id, :ranking)
                                      .to_h { |w, c, r| [ [ w, c ], r ] }
      @rankings[[ week_id, college_id ]]
    end

    def box_scores_for(college_id)
      @box_scores ||= season_games.flat_map(&:college_game_stats).select { |stat| stat.total_plays.to_i.positive? || stat.rushes.to_i.positive? }
                                  .group_by(&:college_id)
      @box_scores.fetch(college_id, [])
    end

    # college_season_id => its Team Stats snapshot through the latest week before this one.
    def snapshots
      @snapshots ||= TeamStatSnapshot.joins(:college_season, :week)
                                     .where(college_seasons: { season_id: @season.id }, source: "dynasty_api")
                                     .where("weeks.number < ?", @week.number)
                                     .where("team_stat_snapshots.games_played > 0")
                                     .includes(:week, :college_season).order("weeks.number DESC", id: :desc).to_a
                                     .group_by(&:college_season_id).transform_values(&:first)
    end

    def abbrev_for(name)
      @abbrevs ||= College.pluck(:name, :abbrev).to_h
      @abbrevs[name].presence&.upcase || name.to_s.split.map(&:first).join.upcase
    end
  end
end
