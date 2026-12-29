module GameScoring
  # The drive chart the recap prompt gets (GameStats::NarrativeSynthesizer): every possession from the recording's
  # play-by-play log (games.scoring_summary["drives"], PlayLog#drives), with each drive's ending checked against the box
  # score first. The log reads the broadcast scoreboard, so it can mistake a missed field goal for a turnover on downs and
  # an interception for a punt (~80% of team lines match exactly, tools/scouting/regress.py). Per team, an ending whose
  # count matches the box score is stated plainly, a known mix-up is corrected (no failed 4th downs but missed field goals:
  # those were the kicks), and anything else is marked "?" with the two counts in a note.
  class DriveChart
    TURNOVERS = [ "interception", "fumble lost", "defensive touchdown" ].freeze

    # college_stats / player_stats: the rows NarrativeSynthesizer gets ({ team:, fields: } / { team:, category:, fields: }).
    def initialize(summary, college_stats, player_stats)
      @summary = summary || {}
      @college_stats = college_stats.to_h { |row| [ row[:team], row[:fields] || {} ] }
      @player_stats = player_stats
    end

    # nil when there's nothing to show, or the log's final score doesn't match the box score (the wrong recording, or
    # the scoreboard read the wrong way round).
    def text
      chart = rows
      return nil unless chart

      [ intro, *chart[:drives].map { |row| line(row) }, *chart[:notes].map { |note| "Note: #{note}" } ].join("\n")
    end

    # The same chart as data, for the game page: { drives: [{ quarter:, clock:, team:, score:, start:, reached:, plays:,
    # ending:, notable: [...] }], notes: [...], complete: }, or nil like #text.
    def rows
      return nil if drives.blank? || !scores_match?

      notes = []
      labels = endings(notes)
      { drives: drives.each_with_index.map { |drive, index| row(drive, labels[index]) }, notes: notes, complete: complete? }
    end

    # The chart for a game's page, checked against its saved box score (if there is one yet).
    def self.for_game(game)
      stats = GameStats::SavedStats.new(game)
      new(game.scoring_summary, stats.college_stats, stats.player_stats)
    end

    private

    def drives
      @summary["drives"]
    end

    def complete?
      @summary["drives_complete"]
    end

    def teams
      [ @summary["home"], @summary["away"] ]
    end

    def opponent(team)
      (teams - [ team ]).first
    end

    def intro
      coverage = complete? ? "every possession from the opening kickoff to the final whistle" : "the possessions the recording caught (it doesn't cover the whole game, so don't count drives)"
      "Drive chart (from the game broadcast, #{coverage}; field positions are yard lines, plays are snaps; a gain or loss is the change in field position, so it can include a penalty):"
    end

    def scores_match?
      last = @summary["plays"]&.last
      return true unless last && last["home_score"] && @college_stats.any?

      box = teams.map { |team| @college_stats.dig(team, :final_score) }
      box.any?(&:nil?) || box.map(&:to_i) == [ last["home_score"], last["away_score"] ]
    end

    # The ending to print for each drive, after checking each team's counts against its box score.
    def endings(notes)
      labels = drives.map { |drive| drive["result"] }
      return labels unless complete?

      teams.each do |team|
        box = @college_stats[team]
        next if box.blank?

        mine = drives.each_index.select { |index| drives[index]["team"] == team }
        check_punts(team, box, mine, labels, notes)
        check_fourth_downs(team, box, mine, labels, notes)
        check_turnovers(team, box, mine, labels, notes)
      end
      labels
    end

    def check_punts(team, box, mine, labels, notes)
      return if box[:punts].blank?

      punts = mine.select { |index| drives[index]["result"] == "punt" }
      return if punts.size == box[:punts].to_i

      punts.each { |index| labels[index] = "punt?" }
      notes << "the broadcast shows #{team} punting #{punts.size} time#{'s' unless punts.size == 1}, the box score #{box[:punts]}; a #{team} \"punt?\" may have ended another way (a turnover, a missed field goal)."
    end

    # A failed 4th down and a missed field goal look the same on the scoreboard (the ball changes hands where it was).
    def check_fourth_downs(team, box, mine, labels, notes)
      return if box[:fourth_down_attempts].blank?

      stops = mine.select { |index| drives[index]["result"] == "turnover on downs" }
      failed = box[:fourth_down_attempts].to_i - box[:fourth_down_conversions].to_i
      missed = missed_field_goals(team)
      # a pick or lost fumble on 4th down is a failed one in the box score too
      failed -= mine.count { |index| drives[index]["notable"].any? { |play| play["down"] == 4 && TURNOVERS.include?(play["result"]) } }
      return if stops.size == failed

      if failed.zero? && missed && stops.size <= missed
        stops.each { |index| labels[index] = "missed field goal" }
      else
        stops.each { |index| labels[index] = "turnover on downs or a missed field goal?" }
        notes << "the box score has #{team} failing #{failed} fourth down#{'s' unless failed == 1}#{" and missing #{missed} field goal#{'s' unless missed == 1}" if missed}; the broadcast shows #{stops.size} stop#{'s' unless stops.size == 1}."
      end
    end

    def check_turnovers(team, box, mine, labels, notes)
      return if box[:turnovers].blank?

      lost = mine.select { |index| TURNOVERS.include?(drives[index]["result"]) }
      # a kick-off return the team fumbled away isn't a drive, but the box score counts it
      on_kickoffs = Array(@summary["turnovers"]).count { |event| event["team"] == team && event["kickoff"] }
      seen = lost.size + on_kickoffs
      if seen == box[:turnovers].to_i
        fumbles = on_kickoffs + lost.count { |index| drives[index]["result"] == "fumble lost" }
        kind = if box[:fumbles_lost].to_i.zero? then "interception"
        elsif box[:interceptions_thrown].to_i.zero? then "fumble lost"
        end
        lost.each do |index|
          result = drives[index]["result"]
          other = "interception" if result != "fumble lost" && fumbles == box[:fumbles_lost].to_i
          labels[index] = turnover_label(result, kind || other)
        end
      else
        lost.each { |index| labels[index] = "#{turnover_label(drives[index]['result'], nil)}?" }
        notes << "the box score has #{team} losing #{box[:turnovers]} turnover#{'s' unless box[:turnovers].to_i == 1}; the broadcast shows #{seen}."
      end
    end

    def turnover_label(result, kind)
      base = kind || (result == "fumble lost" ? "fumble lost" : "turnover")
      result == "defensive touchdown" ? "#{base} returned for a touchdown" : base
    end

    def missed_field_goals(team)
      kicks = @player_stats.select { |row| row[:team] == team && row[:category].to_s == "kicking" }.map { |row| row[:fields] || {} }
      return nil if kicks.empty? || kicks.all? { |fields| fields[:kicking_fga].blank? }

      kicks.sum { |fields| fields[:kicking_fga].to_i - fields[:kicking_fgm].to_i }
    end

    def row(drive, ending)
      team = drive["team"]
      reached = spot(team, drive["end"]) if drive["end"] && drive["end"] != drive["start"] && drive["end"].positive?
      # overtime has no game clock
      { quarter: drive["quarter"], clock: drive["clock"] || (drive["quarter"].to_i > 4 ? nil : "?"), team: team, score: score(drive), start: spot(team, drive["start"]),
        reached: reached, plays: drive["plays"], ending: ending || "lost the ball (the broadcast doesn't show how)",
        notable: drive["notable"].filter_map { |play| notable(play) } }
    end

    def line(row)
      reached = ", to the #{row[:reached]}" if row[:reached]
      extra = " Notable: #{row[:notable].join('; ')}." if row[:notable].any?
      period = row[:quarter].to_i > 4 ? "OT#{row[:quarter].to_i - 4}" : "Q#{row[:quarter]} #{row[:clock]}"
      "- #{period} (#{row[:score]}) #{row[:team]} ball at the #{row[:start]}: #{row[:plays]} " \
        "play#{'s' unless row[:plays] == 1}#{reached} -> #{row[:ending]}#{'.' unless row[:ending].end_with?('?')}#{extra}"
    end

    # "UL Monroe 19" (own half), "Mississippi State 31", "50"
    def spot(team, yards_to_goal)
      return "?" if yards_to_goal.nil?
      return "50" if yards_to_goal == 50

      yards_to_goal > 50 ? "#{team} #{100 - yards_to_goal}" : "#{opponent(team)} #{yards_to_goal}"
    end

    def score(drive)
      home, away = drive.values_at("home_score", "away_score")
      return "tied #{home}-#{away}" if home == away

      leader, high, low = home > away ? [ @summary["home"], home, away ] : [ @summary["away"], away, home ]
      "#{leader} leads #{high}-#{low}"
    end

    def notable(play)
      down = "#{play['down'].to_i.ordinalize} & #{play['dist'].is_a?(Integer) ? play['dist'] : play['dist'].to_s}"
      yards = play["yards"]
      # a 4th-down conversion that lost ground is a misread (or a penalty that gave a first down): leave it out
      return nil if play["down"] == 4 && play["result"] == "first down" && yards.to_i.negative?

      what = if play["down"] == 4
        case play["result"]
        when "first down" then "converted #{down}#{" for #{yards} yards" if yards}"
        when "touchdown" then "touchdown on #{down}#{" (#{yards} yards)" if yards}"
        when *TURNOVERS then "lost the ball on #{down}"
        else "stopped on #{down}"
        end
      elsif play["result"] == "touchdown"
        "#{yards}-yard touchdown on #{down}"
      elsif yards.to_i.positive?
        "gain of #{yards} on #{down}"
      else
        "loss of #{-yards.to_i} on #{down}"
      end
      "#{play['clock'] || '?'} #{what}"
    end
  end
end
