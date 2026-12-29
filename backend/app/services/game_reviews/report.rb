# Everything a Game Review card shows about one played game: the score by quarter, how the lead moved, each scoring
# drive, the box score side by side, both teams' leaders, the players of the game and how it landed against the
# published line. All of it from saved rows; anything not on file (no play log, no pick, an FCS team's box score) is
# nil or empty and the card leaves it out.
module GameReviews
  class Report
    COMEBACK = 10 # a win after trailing by this many gets called out
    OVERTIME_WIDTH = 0.5 # of a quarter, on the lead chart

    # key, label, value (from the team's box score and its players' rows), text, better direction
    BOX = [
      [ :total_yards, "TOTAL YARDS", ->(box, _) { box.total_offense }, :int, :desc ],
      [ :yards_per_play, "YARDS / PLAY", ->(box, _) { box.yards_per_play }, :one, :desc ],
      [ :passing, "PASSING YARDS", ->(box, _) { box.passing_yards }, :int, :desc ],
      [ :rushing, "RUSHING YARDS", ->(box, _) { box.rushing_yards }, :int, :desc ],
      [ :first_downs, "FIRST DOWNS", ->(box, _) { box.first_downs }, :int, :desc ],
      [ :third_down, "3RD DOWN", ->(box, _) { [ box.third_down_conversions, box.third_down_attempts ] }, :made, :desc ],
      [ :fourth_down, "4TH DOWN", ->(box, _) { [ box.fourth_down_conversions, box.fourth_down_attempts ] }, :made, :desc ],
      [ :red_zone, "RED ZONE SCORING", ->(box, _) { box.red_zone_success_percentage }, :pct, :desc ],
      [ :sacks, "SACKS", ->(_, players) { players.sum { |row| row.defense_sacks.to_f } if players.any? }, :trim, :desc ],
      [ :turnovers, "TURNOVERS", ->(box, _) { box.turnovers }, :int, :asc ],
      [ :penalties, "PENALTIES", ->(box, _) { [ box.penalties, box.penalty_yards ] }, :flags, :asc ],
      [ :possession, "POSSESSION", ->(box, _) { box.time_of_possession }, :clock, :desc ]
    ].freeze
    SKIP_WHEN_EMPTY = %i[fourth_down penalties].freeze

    # A card needs both final scores and at least one real box score.
    def self.possible?(game)
      stats = game.college_game_stats
      stats.size == 2 && stats.all?(&:final_score) && stats.any?(&:box_score?)
    end

    def initialize(game)
      @game = Game.includes(:college_game_stats, :home_college, :away_college, week: :season).find(game.id)
      @week = @game.week
      @season = @week.season
    end

    def as_hash
      raise "Game #{@game.id} has no box score yet" unless self.class.possible?(@game)

      {
        id: @game.id,
        week_label: @week.name.presence || "Week #{@week.number}",
        year: @season.year,
        neutral: @game.neutral_site?,
        overtime: overtime?,
        tags: tags,
        story: story,
        away: team(@game.away_college, :away),
        home: team(@game.home_college, :home),
        periods: periods,
        flow: flow,
        facts: facts,
        box: box_rows,
        leaders: leaders,
        stars: stars
      }
    end

    private

    # ---- teams and score ---------------------------------------------------------

    def team(college, side)
      row = college_season(side)
      total = standings.record_for(college.id)
      {
        side: side, college: college, name: college.name, conference: row&.conference.presence || college.conference,
        coach: row&.coach&.name, user_coached: row&.coach_id.present?, rank: ranks[college.id],
        score: score(side), won: score(side) > score(other(side)),
        record: total.slice(:wins, :losses),
        conference_record: { wins: total[:conference_wins], losses: total[:conference_losses] },
        next_game: next_game(college)
      }
    end

    def other(side) = side == :home ? :away : :home

    def college(side) = side == :home ? @game.home_college : @game.away_college

    def stat(side)
      (@stats ||= @game.college_game_stats.index_by(&:college_id)).fetch(college(side).id)
    end

    def score(side) = stat(side).final_score.to_i

    def winner = score(:home) > score(:away) ? :home : :away

    def college_season(side)
      @college_seasons ||= @season.college_seasons.where(college_id: [ @game.home_college_id, @game.away_college_id ])
                                  .includes(:coach).index_by(&:college_id)
      @college_seasons[college(side).id]
    end

    # Records as they stood after this game's week.
    def standings
      @standings ||= StandingsCalculator.new(@season, college_ids: [ @game.home_college_id, @game.away_college_id ], through_week_number: @week.number)
    end

    # Ranks entering the game.
    def ranks
      @ranks ||= CollegeWeekRanking.where(week_id: @week.id).pluck(:college_id, :ranking).to_h
    end

    def overtime? = %i[home away].any? { |side| stat(side).points_in_overtime.to_i.positive? } || plays.any? { |play| play["quarter"].to_i > 4 }

    # [{ label: "1", away: 14, home: 7 }, ...], or [] unless the quarters add up to both final scores.
    def periods
      labels = %w[1 2 3 4]
      columns = (1..4).map { |quarter| "points_in_quarter_#{quarter}" }
      if overtime?
        labels << "OT"
        columns << "points_in_overtime"
      end
      sides = %i[away home].index_with { |side| columns.map { |column| stat(side).public_send(column).to_i } }
      return [] unless sides.all? { |side, points| points.sum == score(side) }

      labels.each_with_index.map { |label, index| { label: label, away: sides[:away][index], home: sides[:home][index] } }
    end

    def next_game(college)
      game = Game.joins(:week).where(weeks: { season_id: @season.id }).where("weeks.number > ?", @week.number)
                 .where("home_college_id = :id OR away_college_id = :id", id: college.id)
                 .includes(:week, :home_college, :away_college).min_by { |candidate| candidate.week.number }
      return nil unless game

      home = game.home_college_id == college.id
      { at: home || game.neutral_site? ? "vs" : "@", opponent: home ? game.away_college : game.home_college }
    end

    # ---- headline ------------------------------------------------------------------

    def tags
      won, lost = [ winner, other(winner) ].map { |side| ranks[college(side).id] }
      [
        @game.bowl_name.presence,
        ("UPSET" if lost && (won.nil? || won > lost)),
        ("OVERTIME" if overtime?),
        ("#{comeback}-POINT COMEBACK" if comeback.to_i >= COMEBACK),
        ("RIVALS SHOWDOWN" if %i[home away].all? { |side| college_season(side)&.coach_id }),
        ("RANKED MATCHUP" if won && lost)
      ].compact.map(&:upcase).first(3)
    end

    # The narrative's opening sentence (nil until it's written). A period after an abbreviation or initial doesn't end it.
    def story
      text = @game.narrative_summary.to_s.squish
      return nil if text.empty?

      text[/\A.+?(?<!\bJr|\bSr|\bSt|\bNo|\bvs|\bMt|\b[A-Z])[.!?](?=\s+[A-Z]|\z)/] || text
    end

    # ---- the lead ------------------------------------------------------------------

    # The play log's scoring plays, or [] when there are none or they don't end on the final score.
    def plays
      @plays ||= begin
        list = Array(@game.scoring_summary&.dig("plays"))
        last = list.last
        last && last["away_score"] == score(:away) && last["home_score"] == score(:home) ? list : []
      end
    end

    # Each score in order with where it falls on the game clock (`at`, in quarters from kickoff) and the drive that led
    # to it. `length` is the whole game in quarters. nil without a complete play log.
    def flow
      return nil if plays.empty?

      overtimes = plays.select { |play| play["quarter"].to_i > 4 }
      previous = { "away_score" => 0, "home_score" => 0 }
      scores = plays.map do |play|
        at = overtimes.include?(play) ? 4 + OVERTIME_WIDTH * (overtimes.index(play) + 1) / (overtimes.size + 1) : clock_position(play, previous)
        entry = {
          side: play["team"] == college(:home).name ? :home : :away, kind: play["kind"], points: play["points"].to_i,
          quarter: play["quarter"].to_i, clock: play["clock"], at: at, away: play["away_score"], home: play["home_score"],
          drive: drive_before(play, previous)
        }
        previous = play
        entry
      end
      { scores: scores, giveaways: giveaways(overtimes.size), length: overtime? ? 4 + OVERTIME_WIDTH : 4 }
    end

    # Every time a team handed the ball over without a punt or a score, by the team that lost it: turnovers, stops on 4th
    # down and missed field goals, with where each falls on the game clock (as in #flow). A plain "TO" is an interception
    # or a fumble the recording couldn't tell apart; "4TH" can also be a kick it couldn't tell from a stop.
    def giveaways(overtime_scores)
      summary = @game.scoring_summary
      events = Array(summary["turnovers"]).reject { |event| event["kind"] == "Fumble" && !event["lost"] } +
        Array(summary["key_plays"]).select { |event| GIVEAWAY_PLAYS.key?(event["kind"]) }
      events.filter_map do |event|
        at = giveaway_position(event, overtime_scores) or next
        label = GIVEAWAY_PLAYS[event["kind"]] || (event["kind"] == "Fumble" ? "FUM" : (event["interception"] ? "INT" : "TO"))
        { side: event["team"] == college(:home).name ? :home : :away, label: label, at: at }
      end.sort_by { |entry| entry[:at] }
    end

    GIVEAWAY_PLAYS = { "Turnover on downs" => "4TH", "Missed field goal" => "NO FG" }.freeze

    # An event whose clock wasn't read borrows the nearest score's or giveaway's that quarter (by video time). Overtime has
    # no clock: it goes between the overtime scores around it. nil when there's nothing to place it by.
    def giveaway_position(event, overtime_scores)
      if event["quarter"].to_i > 4
        before = plays.count { |play| play["quarter"].to_i > 4 && play["time"].to_f < event["time"].to_f }
        return 4 + OVERTIME_WIDTH * (before + 0.5) / (overtime_scores + 1)
      end

      seconds = clock_seconds(event["clock"]) || nearest_clock(event)
      seconds && event["quarter"].to_i - (seconds.to_f / quarter_seconds)
    end

    def nearest_clock(event)
      return nil unless event["time"]

      known = (plays + Array(@game.scoring_summary["turnovers"])).select { |other| other["quarter"] == event["quarter"] && other["time"] && clock_seconds(other["clock"]) }
      nearest = known.min_by { |other| (other["time"] - event["time"]).abs }
      nearest && clock_seconds(nearest["clock"])
    end

    def clock_position(play, previous)
      seconds = clock_seconds(play["clock"]) || estimated_seconds(play, previous)
      play["quarter"].to_i - (seconds.to_f / quarter_seconds)
    end

    # Where a score goes on the chart when its clock couldn't be read off the recording: at the start of the next drive,
    # which begins right after it, or else halfway between the clocks known on either side of it that quarter. Only the
    # chart uses it; the list of scores shows the quarter alone.
    def estimated_seconds(play, previous)
      following = drive_clock(play, play)
      return following if following

      before = drive_clock(play, previous) || (clock_seconds(previous["clock"]) if previous["quarter"] == play["quarter"]) || quarter_seconds
      after = plays[(plays.index(play) + 1)..].select { |other| other["quarter"] == play["quarter"] }.filter_map { |other| clock_seconds(other["clock"]) }.first || 0
      (before + after) / 2.0
    end

    # The clock when the first drive at `score`'s score began, if that was in the play's quarter.
    def drive_clock(play, score)
      drive = drives.find { |candidate| candidate.values_at("away_score", "home_score") == score.values_at("away_score", "home_score") }
      drive && drive["quarter"] == play["quarter"] ? clock_seconds(drive["clock"]) : nil
    end

    # Our games' quarter length, from the latest clock seen in the log, rounded up to a whole minute.
    def quarter_seconds
      @quarter_seconds ||= begin
        clocks = (plays + drives).filter_map { |entry| clock_seconds(entry["clock"]) }
        [ (clocks.max.to_i / 60.0).ceil, 1 ].max * 60
      end
    end

    def clock_seconds(clock)
      minutes, seconds = clock.to_s.match(/\A(\d+):(\d\d)/)&.captures
      minutes && minutes.to_i * 60 + seconds.to_i
    end

    def drives = Array(@game.scoring_summary&.dig("drives"))

    # The scoring team's drive that began at the score before the play and ended that way; nil for a return or safety.
    def drive_before(play, previous)
      result = { "Touchdown" => "touchdown", "Field goal" => "field goal" }[play["kind"]] or return nil
      drive = drives.find do |candidate|
        candidate["team"] == play["team"] && candidate["result"] == result &&
          candidate.values_at("away_score", "home_score") == previous.values_at("away_score", "home_score")
      end
      return nil unless drive && drive["start"] && drive["end"]

      { plays: drive["plays"].to_i, yards: drive["start"].to_i - drive["end"].to_i }
    end

    def margins(side) = plays.map { |play| play["#{side}_score"] - play["#{other(side)}_score"] }

    # The most the winner trailed by.
    def comeback
      plays.empty? ? nil : [ -margins(winner).min, 0 ].max
    end

    def lead_changes
      leaders = margins(:home).map { |margin| margin <=> 0 }.reject(&:zero?)
      leaders.each_cons(2).count { |a, b| a != b }
    end

    # Short label / value pairs under the lead chart.
    def facts
      list = []
      if plays.any?
        list << { label: "LEAD CHANGES", value: lead_changes.to_s }
        list << biggest_lead
      end
      list + line_facts
    end

    # Whichever team led by more at any point, so a comeback shows the lead that was blown. The winner when they're level.
    def biggest_lead
      side = [ winner, other(winner) ].max_by.with_index { |team, index| [ margins(team).max, -index ] }
      { label: "BIGGEST LEAD", value: margins(side).max.to_s, side: side }
    end

    # Against the lines locked for the Big Game Breakdown, when this game had them (home side's spread).
    def line_facts
      pick = GamePick.where(game_id: @game.id).order(:id).first or return []
      facts = []
      if pick.spread_line
        favorite = pick.spread_line.negative? ? :home : :away
        cover = score(favorite) - score(other(favorite)) - pick.spread_line.abs
        facts << { label: "SPREAD", side: favorite, value: "-#{trim(pick.spread_line.abs)}", result: cover.zero? ? "PUSH" : (cover.positive? ? "COVERED" : "DIDN'T COVER") }
      end
      if pick.total_line
        over = score(:home) + score(:away) - pick.total_line
        facts << { label: "OVER / UNDER", value: trim(pick.total_line), result: over.zero? ? "PUSH" : (over.positive? ? "OVER" : "UNDER") }
      end
      facts
    end

    # ---- box score -------------------------------------------------------------------

    def box_rows
      BOX.filter_map do |key, label, value_of, format, direction|
        cells = %i[away home].index_with { |side| stat(side).box_score? ? value_of.call(stat(side), players(side)) : nil }
        next if cells.values.all? { |value| Array(value).compact.empty? }
        next if SKIP_WHEN_EMPTY.include?(key) && cells.values.all? { |value| Array(value).all? { |part| part.to_i.zero? } }

        numbers = cells.transform_values { |value| comparable(value, format) }
        better = if numbers.values.all? && numbers[:away] != numbers[:home]
          (numbers[:away] > numbers[:home]) == (direction == :desc) ? :away : :home
        end
        { key: key, label: label, away: text(cells[:away], format), home: text(cells[:home], format), better: better }
      end
    end

    def comparable(value, format)
      return format == :one ? value&.round(1) : value unless value.is_a?(Array) # as shown: 6.68 and 6.67 are a tie
      return value.first if format == :flags

      made, tries = value
      tries.to_i.positive? ? made.to_f / tries : nil
    end

    def text(value, format)
      return "—" if value.nil? || (value.is_a?(Array) && value.compact.empty?)

      case format
      when :int then value.to_i.to_s
      when :one then format("%.1f", value)
      when :pct then "#{value.round}%"
      when :trim then trim(value)
      when :made, :flags then value.map(&:to_i).join("-")
      when :clock then format("%d:%02d", *value.divmod(60))
      end
    end

    def trim(number) = number.to_f.round(1).to_s.sub(/\.0\z/, "")

    # ---- players ---------------------------------------------------------------------

    def all_players
      @all_players ||= @game.student_game_stats.includes(student_season: [ :student, :college_season ]).to_a
    end

    def players(side)
      all_players.select { |row| row.student_season.college_season.college_id == college(side).id }
    end

    # [{ label: "PASSING", away: {name, position, overall, line}, home: ... }, ...]
    def leaders
      [
        [ "PASSING", ->(row) { row.passing_yards.to_i if row.passing_attempts.to_i.positive? }, method(:passing_line) ],
        [ "RUSHING", ->(row) { row.rushing_yards.to_i if row.rushing_carries.to_i.positive? }, method(:rushing_line) ],
        [ "RECEIVING", ->(row) { row.receiving_yards.to_i if row.receiving_receptions.to_i.positive? }, method(:receiving_line) ],
        [ "TACKLES", ->(row) { row.defense_tackles.to_i + row.defense_tfl.to_i / 100.0 if row.defense_tackles.to_i.positive? }, method(:defense_line) ],
        [ "PASS RUSH", ->(row) { row.defense_sacks.to_f + row.defense_tfl.to_i / 100.0 if row.defense_sacks.to_f.positive? }, method(:defense_line) ],
        [ "TAKEAWAYS", ->(row) { takeaways(row) if takeaways(row).positive? }, method(:defense_line) ]
      ].filter_map do |label, value_of, line_of|
        sides = %i[away home].index_with do |side|
          best = players(side).select { |row| value_of.call(row) }.max_by { |row| value_of.call(row) }
          best && player(best, side).merge(line: line_of.call(best))
        end
        { label: label, **sides } if sides.values.any?
      end
    end

    def takeaways(row) = row.defense_interceptions.to_i + row.defense_fumble_recoveries.to_i

    def player(row, side)
      student_season = row.student_season
      { name: student_season.student.name, position: student_season.position, overall: student_season.overall, side: side }
    end

    # The players of the game picked with the narrative; until it's written, the biggest day on each side of the ball.
    def stars
      [
        star("OFFENSIVE PLAYER OF THE GAME", @game.offensive_player_of_game_id, all_players.reject { |row| row.defense_tackles.to_i > 1 }, :offense),
        star("DEFENSIVE PLAYER OF THE GAME", @game.defensive_player_of_game_id, all_players.select { |row| row.defense_tackles.to_i.positive? }, :defense)
      ].compact
    end

    def star(title, student_season_id, candidates, unit)
      row = all_players.find { |candidate| candidate.student_season_id == student_season_id } if student_season_id
      row ||= candidates.max_by(&:performance_score)
      return nil unless row

      side = row.student_season.college_season.college_id == @game.home_college_id ? :home : :away
      line = unit == :defense ? defense_line(row) : offense_line(row)
      player(row, side).merge(title: title, line: line, archetype: row.student_season.archetype, class_year: row.student_season.class_year)
    end

    def offense_line(row)
      return [ passing_line(row), ("#{row.rushing_yards} RUSH YDS" if row.rushing_yards.to_i >= 30) ].compact.join(" · ") if row.passing_attempts.to_i > 5

      # what he mostly did, then the other if it was worth a mention
      runs = [ row.rushing_yards.to_i, row.rushing_tds.to_i, rushing_line(row) ]
      catches = [ row.receiving_yards.to_i, row.receiving_tds.to_i, receiving_line(row) ]
      main, other = [ runs, catches ].sort_by { |yards, touchdowns, _line| -(yards + touchdowns * 20) }
      other.first >= 15 || other.second.positive? ? "#{main.last} · #{other.last}" : main.last
    end

    def passing_line(row)
      join("#{row.passing_completions}/#{row.passing_attempts}", "#{row.passing_yards.to_i} YDS", count(row.passing_tds, "TD"), count(row.passing_interceptions, "INT"))
    end

    def rushing_line(row)
      join("#{row.rushing_carries} CAR", "#{row.rushing_yards.to_i} YDS", count(row.rushing_tds, "TD"))
    end

    def receiving_line(row)
      join("#{row.receiving_receptions} REC", "#{row.receiving_yards.to_i} YDS", count(row.receiving_tds, "TD"))
    end

    def defense_line(row)
      join(count(row.defense_tackles, "TKL"), count(row.defense_tfl, "TFL"), count(row.defense_sacks, "SACK"), count(row.defense_interceptions, "INT"),
           count(row.defense_forced_fumbles, "FF"), count(row.defense_fumble_recoveries, "FR"), count(row.defense_touchdowns, "TD"))
    end

    def count(number, unit) = number.to_f.positive? ? "#{trim(number)} #{unit}" : nil

    def join(*parts) = parts.compact.join(" · ")
  end
end
