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
    AFTER_WHISTLE = 1.0
    AFTER_WHISTLE_STEPS = 4

    TURNOVER_RESULTS = %w[interception fumble\ lost defensive\ touchdown].freeze
    CONVERTED = [ "first down", "touchdown" ].freeze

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
    # a missed 4th-down snap, so anything without a FUMBLE label is just a "Turnover".
    def turnovers
      plays.select { |play| play["kind"] == "scrimmage" && TURNOVER_RESULTS.include?(play["result"]) && play["side"] }.map do |play|
        fumble = play["result"] == "fumble lost" || Array(play["flags"]).include?("fumble")
        before = play["score_before"]
        { "time" => play["snap"], "end" => play["end"], "quarter" => play["quarter"], "clock" => play["clock"],
          "team" => team(side_index(play["side"])), "kind" => fumble ? "Fumble" : "Turnover", "lost" => (true if fumble),
          "home_score" => before[home_index], "away_score" => before[1 - home_index] }.compact
      end
    end

    # The plays a highlights video shows: every score and turnover, every try that isn't a made extra point (2-point tries
    # and missed kicks), every 4th-down conversion or stop, and every gain of BIG_PLAY yards or more. Each is { time:, lead:, tail:, label: } (seconds of video around the snap) for
    # Highlights::Builder; `label` is a Formatter line for scores and turnovers, so the chapters read like the summary.
    def moments(summary)
      picked = {}
      scoring.each { |entry| picked[entry["time"]] = moment(entry, "#{quarter(entry)} #{Formatter.line(summary, entry)}") }
      turnovers.each { |event| picked[event["time"]] ||= moment(event, "#{quarter(event)} #{Formatter.line(summary, event)}") }
      tries.each { |try, label| picked[try["snap"]] ||= moment(try.merge("time" => try["snap"]), "#{quarter(try)} #{try['clock'] || '?'} #{label}") }
      plays.each do |play|
        next if picked.key?(play["snap"]) || play["kind"] != "scrimmage" || play["side"].nil?

        label = fourth_down_label(play) || big_play_label(play)
        picked[play["snap"]] = moment(play.merge("time" => play["snap"]), "#{quarter(play)} #{play['clock'] || '?'} #{label}") if label
      end
      picked.values.sort_by { |event| event[:time] }
    end

    private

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

    def moment(event, label)
      held = [ event["end"].to_f - event["time"].to_f, MAX_HOLD ].min
      { time: event["time"].to_f, lead: LEAD, tail: held + after_whistle(event["time"].to_f + held), label: label }
    end

    # How much of the second after the whistle to keep: up to the first sampled frame showing a play-call or stats menu.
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
        "#{offense(play)} stopped on 4th & #{distance}"
      end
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
