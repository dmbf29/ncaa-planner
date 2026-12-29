module GameScoring
  # Local-only: one game's play-by-play log, <recording>.plays.json, built from the broadcast scoreboard by
  # tools/scouting/game_tape.py + plays.py. Every play has its snap and whistle as video seconds, the team with the ball
  # (scoreboard side "L"/"R"), down & distance, the result and the score before/after. Checked against box scores by
  # tools/scouting/regress.py: final scores always match; punts, 3rd/4th downs and turnovers match ~80% of team lines
  # exactly (a missed field goal reads like a turnover on downs, and some interceptions like a punt).
  #
  # Gives the scoring plays and turnovers in the same shape GameScoring::Recordings stores in games.scoring_summary, and
  # the moments a highlights video is cut from (Highlights::Builder).
  class PlayLog
    # A play gaining this many yards is a highlight on its own.
    BIG_PLAY = 25
    # Seconds of video kept before the snap. A clip ends at the whistle (the play clock resetting, or a banner covering the
    # scoreboard): the game cuts to a celebration, a replay or the next play-call screen within a second or two of it.
    # A hold longer than MAX_HOLD is a review or an injury, not the play. Up to AFTER_WHISTLE seconds past it are kept so
    # a clip doesn't stop the instant the ball crosses the line, cut short where a menu comes up (MenuFrame).
    LEAD = 2.5
    MAX_HOLD = 20
    AFTER_WHISTLE = 2.0
    AFTER_WHISTLE_STEPS = 8

    TURNOVER_RESULTS = %w[interception fumble\ lost defensive\ touchdown].freeze
    CONVERTED = [ "first down", "touchdown" ].freeze

    # "extra" of a touchdown that ended the game before the scoreboard showed it (GameScoring::Recordings adds these).
    WALK_OFF = "walk-off, no try".freeze
    TIME_EXPIRED = "as time expired, no try".freeze

    def self.path(source)
      Recordings::STREAMS_DIR.join("#{source}.plays.json")
    end

    def self.for(source, game, home_is_left)
      return nil unless path(source).file?

      new(JSON.parse(path(source).read), game, home_is_left, video: Recordings::STREAMS_DIR.join("#{source}.ts"))
    end

    def initialize(log, game, home_is_left, video: nil)
      @log = log
      @game = game
      @home_is_left = home_is_left
      @video = video
    end

    # [left, right] at the end of the recording.
    def final_score
      @log["score_timeline"].map { |track| track.last&.last || 0 }
    end

    # The scoring plays in games.scoring_summary's shape ("time" is the snap), each touchdown merged with the try after it.
    def scoring
      @scoring ||= begin
        entries = []
        merged = Set.new
        plays.each_with_index do |play, index|
          points = play["points"]
          next if points.blank? || merged.include?(index)

          side = points[0].positive? ? 0 : 1
          scored = points[side]
          try_index = try_after(index, side) if scored == 6
          try = plays[try_index] if try_index
          merged << try_index if try_index
          extra_points = try ? (try["points"] || [ 0, 0 ])[side] : 0
          kind = scoring_kind(play, side, scored)
          after = try ? try["score_after"] : play["score_after"]
          entries << {
            "time" => play["snap"], "end" => play["end"], "quarter" => play["quarter"], "clock" => play["clock"],
            "team" => team(side), "kind" => kind, "points" => scored + extra_points.to_i,
            "extra" => (extra_label(try, extra_points) if scored == 6),
            "home_score" => after[home_index], "away_score" => after[1 - home_index]
          }.compact
        end
        entries
      end
    end

    # Interceptions and lost fumbles, by the team that gave the ball up. The reader can't always tell an interception from
    # a missed 4th-down snap, so anything without a FUMBLE label is just a "Turnover" (GameScoring::Recordings names the
    # interceptions from the box score). A kick-off is under the kicking team, so there the other team lost it.
    def turnovers
      plays.select { |play| %w[scrimmage kickoff].include?(play["kind"]) && TURNOVER_RESULTS.include?(play["result"]) && play["side"] }.map do |play|
        kickoff = play["kind"] == "kickoff"
        side = kickoff ? 1 - side_index(play["side"]) : side_index(play["side"])
        fumble = play["result"] == "fumble lost" || Array(play["flags"]).include?("fumble")
        before = play["score_before"]
        { "time" => play["snap"], "end" => play["end"], "quarter" => play["quarter"], "clock" => play["clock"],
          "team" => team(side), "kind" => fumble ? "Fumble" : "Turnover", "lost" => (true if fumble), "kickoff" => (true if kickoff),
          "home_score" => before[home_index], "away_score" => before[1 - home_index] }.compact
      end
    end

    ONSIDE_RESULTS = { "onside kick" => false, "onside kick recovered" => true }.freeze
    # The log's time for an onside kick is when the ball was recovered (the scoreboard's ball marker moves then), a second
    # or two after the kick, so its clip starts earlier.
    ONSIDE_LEAD = 6

    # Onside kicks, by the kicking team ("recovered": whether it got the ball back).
    def onside_kicks
      plays.select { |play| play["kind"] == "kickoff" && ONSIDE_RESULTS.key?(play["result"]) && play["side"] }.map do |play|
        before = play["score_before"]
        side = side_index(play["side"])
        recovered = ONSIDE_RESULTS[play["result"]]
        { "time" => play["snap"], "end" => play["end"], "quarter" => play["quarter"], "clock" => play["clock"],
          "team" => team(side), "kind" => "Onside kick", "recovered" => recovered, "recovered_by" => team(recovered ? side : 1 - side),
          "home_score" => before[home_index], "away_score" => before[1 - home_index] }.compact
      end
    end

    # A gain this long is a game event of its own (BIG_PLAY is enough for a highlight clip).
    KEY_GAIN = 40

    # The other plays that swung the game: turnovers on downs, missed field goals, 4th-down conversions that mattered (in
    # the 4th quarter or overtime, or on a drive that ended in a touchdown) and gains of KEY_GAIN+ yards. A play that
    # scored is left out, since the score is already an event. "text" is the whole line after the clock.
    def key_plays
      plays.each_with_index.filter_map do |play, index|
        next unless play["kind"] == "scrimmage" && play["side"]

        kind, text = key_play(play, index)
        next unless kind

        before = play["score_before"]
        { "time" => play["snap"], "quarter" => play["quarter"], "clock" => play["clock"], "team" => offense(play), "kind" => kind,
          "text" => text, "home_score" => before[home_index], "away_score" => before[1 - home_index] }.compact
      end
    end

    # The plays a highlights video shows: every score, turnover and onside kick, every try that isn't a made extra point (2-point tries
    # and missed kicks), every 4th-down conversion or stop, and every gain of BIG_PLAY yards or more. Each is { time:, lead:, tail:, label: } (seconds of video around the snap) for
    # Highlights::Builder; `label` is a Formatter line for scores and turnovers, so the chapters read like the summary.
    def moments(summary)
      picked = {}
      scoring.each { |entry| picked[entry["time"]] = moment(entry, "#{quarter(entry)} #{Formatter.line(summary, entry)}") }
      # the game-ending touchdown the scoreboard never showed (GameScoring::Recordings adds it to the summary)
      summary["plays"].to_a.select { |entry| [ WALK_OFF, TIME_EXPIRED ].include?(entry["extra"]) && entry["time"] }.each do |entry|
        play = plays.find { |candidate| candidate["snap"] == entry["time"] }
        picked[entry["time"]] = moment(entry.merge("end" => play&.dig("end") || entry["time"]), "#{quarter(entry)} #{Formatter.line(summary, entry)}")
      end
      # the summary's copy of a turnover knows whether it was an interception (GameScoring::Recordings)
      named = summary["turnovers"].to_a.index_by { |event| event["time"] }
      turnovers.map { |event| event.merge(named[event["time"]] || {}) }.each { |event| picked[event["time"]] ||= moment(event, "#{quarter(event)} #{Formatter.line(summary, event)}") }
      onside_kicks.each { |event| picked[event["time"]] ||= moment(event, "#{quarter(event)} #{Formatter.line(summary, event)}", lead: ONSIDE_LEAD) }
      tries.each { |try, label| picked[try["snap"]] ||= moment(try.merge("time" => try["snap"]), "#{quarter(try)} #{try['clock'] || '?'} #{label}") }
      plays.each do |play|
        next if picked.key?(play["snap"]) || play["kind"] != "scrimmage" || play["side"].nil?

        label = fourth_down_label(play) || big_play_label(play)
        picked[play["snap"]] = moment(play.merge("time" => play["snap"]), "#{quarter(play)} #{play['clock'] || '?'} #{label}") if label
      end
      picked.values.sort_by { |event| event[:time] }
    end

    # Every possession in order, for the recap prompt (GameScoring::DriveChart checks the results against the box score):
    #   { "team", "quarter", "clock", "start", "end" (yards to the goal), "plays" (snaps, not counting ones a penalty wiped
    #     out), "result", "home_score"/"away_score" (as the drive began), "notable" (gains of NOTABLE_GAIN+ yards, losses of
    #     NOTABLE_LOSS+, and every 4th-down try) }
    # A result is one of DRIVE_RESULTS, "end of half", "end of regulation" (overtime next), "end of game", or nil when the ball changed hands without the log
    # seeing how.
    def drives
      @drives ||= begin
        out = []
        current = nil
        plays.each_with_index do |play, index|
          if play["kind"] == "kickoff" || play["kind"] == "pat"
            if current
              current["result"] ||= period_end(current) if play["quarter"].to_i > current["quarter"].to_i && current["quarter"].to_i.even?
              out << current
            end
            current = nil
            next
          end
          next unless play["kind"] == "scrimmage" && play["side"]

          if current && (current["side"] != play["side"] || new_half?(current, play))
            current["result"] ||= period_end(current) if new_half?(current, play)
            out << current
            current = nil
          end
          current ||= new_drive(play)
          add_to_drive(current, play, plays[index + 1])
          if DRIVE_RESULTS.include?(play["result"])
            out << current
            current = nil
          end
        end
        if current
          current["result"] ||= "end of game" if current["quarter"].to_i >= 4
          out << current
        end
        out.map { |drive| drive.except("side", "half") }
      end
    end

    # Whether the log runs from the opening kickoff to the final whistle, so counting its punts or turnovers means something.
    def complete?
      return false if @log["gaps"].present? # joined from two recordings, with the time between them missing

      first = plays.find { |play| %w[kickoff scrimmage].include?(play["kind"]) }
      last = plays.reverse.find { |play| play["kind"] == "scrimmage" }
      first && first["kind"] == "kickoff" && first["quarter"].to_i == 1 && first["score_before"] == [ 0, 0 ] &&
        last && last["quarter"].to_i >= 4 && last["score_after"] == final_score
    end

    # The recording's last snap (seconds), where an overtime walk-off the scoreboard never showed is placed.
    def last_snap
      plays.last&.dig("snap")
    end

    private

    DRIVE_RESULTS = [ "touchdown", "field goal", "punt", "turnover on downs", "interception", "fumble lost",
                      "defensive touchdown", "punt return touchdown", "safety" ].freeze
    NOTABLE_GAIN = 20
    NOTABLE_LOSS = -10

    # Why a drive stopped when the half did: the 4th quarter running out means overtime is next (a game tied at the end
    # of regulation; one that wasn't tied has no plays after it).
    def period_end(drive)
      drive["quarter"].to_i == 4 ? "end of regulation" : "end of half"
    end

    def new_half?(drive, play)
      half(play) != drive["half"]
    end

    def half(play)
      quarter = play["quarter"].to_i
      quarter <= 2 ? 1 : (quarter <= 4 ? 2 : quarter) # each overtime period is its own
    end

    def new_drive(play)
      before = play["score_before"]
      { "team" => offense(play), "side" => play["side"], "half" => half(play), "quarter" => play["quarter"],
        "clock" => play["clock"], "start" => play["ytg"], "end" => play["ytg"], "plays" => 0, "result" => nil,
        "home_score" => before[home_index], "away_score" => before[1 - home_index], "notable" => [] }
    end

    def add_to_drive(drive, play, following)
      drive["plays"] += 1 unless play["result"] == "penalty"
      yards = play["yards"]
      drive["end"] = play["ytg"] && yards ? play["ytg"] - yards : play["ytg"] || drive["end"]
      drive["end"] = 0 if play["result"] == "touchdown"
      drive["result"] = play["result"] if DRIVE_RESULTS.include?(play["result"])
      drive["result"] = "fumble lost" if play["result"] == "interception" && Array(play["flags"]).include?("fumble")

      yards = nil unless yards_fit?(play, following)
      fourth = play["down"] == 4 && (CONVERTED.include?(play["result"]) || play["result"] == "turnover on downs" || TURNOVER_RESULTS.include?(play["result"]))
      return unless fourth || (yards && (yards >= NOTABLE_GAIN || yards <= NOTABLE_LOSS))

      drive["notable"] << { "quarter" => play["quarter"], "clock" => play["clock"], "down" => play["down"],
                            "dist" => play["dist"], "yards" => yards, "result" => play["result"] }.compact
    end

    # Whether a play's yards (the change in the ball's spot) agree with the downs: the next snap's distance (3rd & 7 then
    # 4th & 2 is 5 yards), or a first down being at least the distance. A misread yard-line number ("13" for 43) fails
    # this; a touchdown's yards are its distance to the goal, so they stand.
    def yards_fit?(play, following)
      return true if play["result"] == "touchdown" || play["yards"].nil?
      return false unless following && following["kind"] == "scrimmage" && following["side"] == play["side"]

      yards = play["yards"]
      dist, next_dist = [ play["dist"], following["dist"] ].map { |d| d.is_a?(Integer) ? d : (d == "inches" ? 0.5 : nil) }
      if following["down"] == 1
        dist.nil? || (yards >= dist - 1 && !(following["dist"].is_a?(Integer) && following["ytg"].to_i < following["dist"]))
      elsif following["down"] == play["down"].to_i + 1 && dist && next_dist
        (yards - (dist - next_dist)).abs <= 3
      else
        false
      end
    end

    def plays
      @log["plays"]
    end

    def home_index
      @home_is_left ? 0 : 1
    end

    def side_index(side)
      side == "L" ? 0 : 1
    end

    def team(index)
      (index == home_index) ? @game.home_college.name : @game.away_college.name
    end

    def offense(play)
      team(side_index(play["side"]))
    end

    # The try after the touchdown at `index`: the next PAT play, or whatever play the 1 or 2 points landed on (the try's
    # own snap can be missed), before the next real play.
    def try_after(index, side)
      (index + 1...plays.size).each do |k|
        play = plays[k]
        return k if play["kind"] == "pat"
        return k if play["kind"] != "kickoff" && [ 1, 2 ].include?(play.dig("points", side))
        return nil if %w[scrimmage kickoff].include?(play["kind"])
      end
      nil
    end

    # [try play, label] for every 2-point try and missed extra point. The board shows "2PT" or "PAT" over a try.
    def tries
      plays.each_with_index.filter_map do |play, index|
        next unless play["kind"] == "pat" && play["snap"] && play["side"]

        two = Array(play["labels"]).include?("2PT")
        points = Array(play["points"]).sum
        next if points == 1 && !two

        team = offense(play)
        label = if two
          points == 2 ? "#{team} 2-point conversion good" : "#{team} 2-point try fails"
        else
          "#{team} misses the extra point"
        end
        [ play, label ]
      end
    end

    def scoring_kind(play, side, scored)
      return "Safety" if scored == 2 && play["kind"] != "pat" # outside a try, 2 points is only ever a safety
      return "Field goal" if scored == 3
      return "Touchdown" if scored >= 6

      "Score"
    end

    def extra_label(try, points)
      return nil unless try

      { 0 => "no extra point", 1 => "extra point", 2 => "2-point conversion" }[points]
    end

    def moment(event, label, lead: LEAD)
      held = [ event["end"].to_f - event["time"].to_f, MAX_HOLD ].min
      { time: event["time"].to_f, lead: lead, tail: held + after_whistle(event["time"].to_f + held), label: label }
    end

    # How much of the AFTER_WHISTLE seconds to keep: up to the first sampled frame showing a play-call or stats menu.
    def after_whistle(whistle)
      return AFTER_WHISTLE unless @video&.file?

      step = AFTER_WHISTLE / AFTER_WHISTLE_STEPS
      kept = 0.0
      (1..AFTER_WHISTLE_STEPS).each do |k|
        break if MenuFrame.menu?(@video, whistle + k * step)

        kept = k * step
      end
      kept
    end

    def fourth_down_label(play)
      return nil unless play["down"] == 4

      distance = play["dist"].is_a?(Integer) ? play["dist"] : play["dist"].to_s.capitalize
      if CONVERTED.include?(play["result"])
        gain = " (#{play['yards']} yards)" if play["yards"].to_i.positive?
        "#{offense(play)} converts 4th & #{distance}#{gain}"
      elsif play["result"] == "turnover on downs"
        case stop_or_kick(play)
        when :kick then "#{offense(play)} misses a #{play['ytg'].to_i + KICK_DISTANCE}-yard field goal"
        when :unclear then "#{offense(play)} comes up empty on 4th & #{distance} (stopped, or it kicked or punted: don't say which)"
        else "#{offense(play)} stopped on 4th & #{distance}"
        end
      end
    end

    # A field goal is about 17 yards longer than the line of scrimmage is from the goal line (7 back, 10 of end zone).
    KICK_DISTANCE = 17

    # A 4th-down stop, a missed field goal and a short punt can look the same on the scoreboard, so the box score decides
    # (as in DriveChart). :kick when this team failed no 4th downs and missed at least as many kicks as it has "stops";
    # :unclear when it has more "stops" than failed 4th downs, so one was a kick or a punt; else :stop. With 4th & 1 or
    # inches it surely went for it.
    MAX_KICK_SPOT = 48

    def stop_or_kick(play)
      failed, missed = fourth_downs_and_kicks(play["side"])
      return :stop unless failed && play["dist"].to_i > 1

      kickable = missed.positive? && play["ytg"].to_i <= MAX_KICK_SPOT
      stops = plays.count { |other| other["side"] == play["side"] && other["result"] == "turnover on downs" }
      return :kick if kickable && failed.zero? && stops <= missed

      stops > failed && (kickable || missed.zero?) ? :unclear : :stop
    end

    # [failed 4th downs (nil without a box score), missed field goals] for the team on one side of the scoreboard.
    def fourth_downs_and_kicks(side)
      @fourth_downs_and_kicks ||= {}
      @fourth_downs_and_kicks[side] ||= begin
        college = side_index(side) == home_index ? @game.home_college_id : @game.away_college_id
        box = @game.college_game_stats.find { |stat| stat.college_id == college }
        kicks = @game.student_game_stats.select { |stat| stat.kicking_fga.to_i.positive? && stat.student_season.college_season.college_id == college }
        [ (box.fourth_down_attempts - box.fourth_down_conversions.to_i if box&.fourth_down_attempts),
          kicks.sum { |stat| stat.kicking_fga.to_i - stat.kicking_fgm.to_i } ]
      end
    end

    # [kind, line] when this play is one of #key_plays.
    def key_play(play, index)
      if play["down"] == 4 && play["result"] == "turnover on downs"
        distance = "4th & #{play['dist'].is_a?(Integer) ? play['dist'] : play['dist'].to_s.capitalize}"
        case stop_or_kick(play)
        when :kick then [ "Missed field goal", "#{offense(play)} misses a #{play['ytg'].to_i + KICK_DISTANCE}-yard field goal" ]
        when :unclear then [ "Turnover on downs", "#{offense(play)} comes up empty on #{distance}#{field_position(play)}" ]
        else [ "Turnover on downs", "#{offense(play)} stopped on #{distance}#{field_position(play)}" ]
        end
      elsif play["down"] == 4 && play["result"] == "first down" && (play["quarter"].to_i >= 4 || touchdown_drive?(index))
        [ "4th-down conversion", "#{fourth_down_label(play)}#{field_position(play)}" ]
      elsif [ "first down", "short" ].include?(play["result"]) && play["yards"].to_i >= KEY_GAIN && yards_fit?(play, plays[index + 1])
        [ "Big play", "#{big_play_label(play)}#{" to the #{opponent(play)} #{play['ytg'] - play['yards']}" if play['ytg'].to_i > play['yards']}" ]
      end
    end

    # Whether the possession this play belongs to ended in a touchdown.
    def touchdown_drive?(index)
      plays[index + 1..].each do |play|
        return false unless play["kind"] == "scrimmage" && play["side"] == plays[index]["side"]
        return play["result"] == "touchdown" if DRIVE_RESULTS.include?(play["result"])
      end
      false
    end

    def opponent(play)
      team(1 - side_index(play["side"]))
    end

    # " at its own 34", " at the LSU 30", " at midfield"
    def field_position(play)
      ytg = play["ytg"].to_i
      return "" unless ytg.between?(1, 99)
      return " at midfield" if ytg == 50

      ytg > 50 ? " at its own #{100 - ytg}" : " at the #{opponent(play)} #{ytg}"
    end

    def big_play_label(play)
      yards = play["yards"].to_i
      return nil unless yards >= BIG_PLAY && [ "first down", "short", "touchdown" ].include?(play["result"])

      "#{offense(play)} #{yards}-yard gain"
    end

    def quarter(event)
      number = event["quarter"].to_i
      number <= 4 ? "Q#{number}" : "OT#{number - 4}"
    end
  end
end
