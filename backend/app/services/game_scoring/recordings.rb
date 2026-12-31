module GameScoring
  # Local-only: the scouting pipeline (tools/scouting/scout.py) leaves a <recording>.scout.json next to every stream
  # recording in streams/, including the scoring plays it read off the broadcast scoreboard. This finds the reports that
  # are about one Game and turns the chosen one into the summary stored on games.scoring_summary.
  #
  # A recording belongs to a game when its last scoreboard reading equals the game's recorded final score (either way
  # round, since the scoreboard's left side isn't always the home team). That also settles which side is which when
  # both teams print the same name (Bulls vs Bulls). `verified` says the plays themselves add up to the final score.
  #
  # A game with no box score yet (a recording attached the day it was played, see Inbox) has no final score to match, so
  # the broadcast's usual layout is assumed (away team on the left) and the summary is marked `provisional` until the box
  # score is saved and it is built again (see refresh). A provisional attach is refused when the recording's final score
  # matches another game of the same college this season that has a box score but no recording: that's its game.
  #
  # When the recording also has a play-by-play log (PlayLog) that ends on the same score, the scores and turnovers come
  # from it (`play_log` is set) instead of the report's scoring list and the key-plays file.
  class Recordings
    STREAMS_DIR = Rails.root.join("..", "streams").expand_path
    # A recording has a keyframe every 2 s, and a plain `-ss T -i recording` sometimes lands on the keyframe after T: up to
    # ~1.6 s late (measured on a 2029 recording). Seeking SEEK_PREROLL seconds earlier and trimming the rest after the input
    # lands exactly on T.
    SEEK_PREROLL = 3

    # ffmpeg arguments that start reading a recording at exactly `at` seconds: [before "-i", right after "-i"].
    def self.exact_seek(at)
      pre = [ at.to_f, SEEK_PREROLL ].min
      [ [ "-ss", (at.to_f - pre).round(3).to_s ], [ "-ss", pre.round(3).to_s ] ]
    end
    ID_FORMAT = %r{\A[\w-]+/[\w-]+\z}

    Error = Class.new(StandardError)

    # Every attached recording so far has the away team on the scoreboard's left.
    PROVISIONAL_HOME_IS_LEFT = false

    def initialize(game)
      @game = game
    end

    def candidates
      return [] unless final_scores

      Dir[STREAMS_DIR.join("*/*.scout.json")].sort.reverse.filter_map do |path|
        report = JSON.parse(File.read(path))
        next if orientation(report).nil?

        id = recording_id(path)
        { id: id, channel: id.split("/").first, teams: report["teams"], verified: verified?(report), **tally(report) }
      end
    end

    def build(recording_id)
      raise Error, "Unknown recording." unless recording_id.to_s.match?(ID_FORMAT)

      path = STREAMS_DIR.join("#{recording_id}.scout.json")
      raise Error, "No scouting report for that recording." unless path.exist?

      report = JSON.parse(path.read)
      home_is_left = final_scores ? orientation(report) : PROVISIONAL_HOME_IS_LEFT
      raise Error, "That recording's final score doesn't match this game." if home_is_left.nil?

      other = final_scores ? nil : matching_scored_game(report)
      raise Error, "That recording's final score matches week #{other.week.number}: #{other.away_college.name} at #{other.home_college.name}." if other

      summary = {
        "source" => recording_id,
        "verified" => verified?(report),
        "provisional" => final_scores ? nil : true,
        "home" => @game.home_college.name,
        "away" => @game.away_college.name,
        "home_is_left" => home_is_left
      }
      log = play_log(recording_id, home_is_left)
      if log
        plays = log.scoring.map { |play| play.except("end") }
        final_touchdown = walk_off_play(report, log, home_is_left) if walk_off(report)
        plays << final_touchdown if final_touchdown
        summary.merge("play_log" => true, "verified" => log_verified?(plays), "plays" => plays, "turnovers" => name_interceptions(log.turnovers.map { |event| event.except("end") }),
                      "onside_kicks" => log.onside_kicks.map { |event| event.except("end") },
                      "key_plays" => log.key_plays,
                      "drives" => drives(log, final_touchdown), "drives_complete" => log.complete?)
      else
        summary.merge("plays" => [ *report["scoring"].map { |play| play_json(play, home_is_left) }, (walk_off_play(report, nil, home_is_left) if walk_off(report)) ].compact,
                      "turnovers" => name_interceptions(Turnovers.new(@game, report, STREAMS_DIR.join("#{recording_id}.keyplays.json"), home_is_left).call))
      end
    end

    # The recording's play-by-play log (tools/scouting/plays.py) when there is one and it ends on the same score as the
    # scouting report; its scores come with the snap of the play that scored, and its turnovers with the play itself.
    def play_log(recording_id, home_is_left)
      log = PlayLog.for(recording_id, @game, home_is_left)
      return nil unless log

      report = JSON.parse(STREAMS_DIR.join("#{recording_id}.scout.json").read)
      log if scoreboard_pairs(report).include?(log.final_score)
    end

    # Whether the recording's final score is this game's (needs the box score). LeagueSync::Auto attaches on this alone, so a
    # touchdown on regulation's last play, which is inferred, doesn't count here: that recording is attached by hand.
    def matches?(report)
      !orientation(report, inferred: false).nil?
    end

    # How many scoring plays the recording has and the score they end on (left, right), counting a game-ending touchdown the
    # scoreboard never showed (last_play_touchdown: true; see walk_off).
    def tally(report)
      score = report["scoring"].last&.dig("score")
      final = final_after_last_play(report)
      { plays: report["scoring"].size + (final ? 1 : 0), final_score: final || score, last_play_touchdown: final.present? }
    end

    # Builds the game's summary again from its own recording, once the box score is in (a provisional one assumed the layout).
    # Keeps the old summary when the recording doesn't match the box score.
    def refresh
      summary = @game.scoring_summary
      return unless summary&.dig("provisional") && final_scores

      @game.update!(scoring_summary: build(summary["source"]))
    rescue Error
      nil
    end

    private

    # Marks each "Turnover" the box score proves was an interception: the team's lost fumbles are all accounted for by
    # events with a FUMBLE label or on a kick-off, and it threw at least as many picks as there are turnovers left.
    def name_interceptions(events)
      events.group_by { |event| event["team"] }.each do |team, mine|
        box = @game.college_game_stats.find { |stat| stat.college.name == team }
        next unless box&.interceptions_thrown && box.fumbles_lost

        unnamed = mine.select { |event| event["kind"] == "Turnover" }
        fumbles = mine.count { |event| event["kind"] == "Fumble" && event["lost"] }
        next unless fumbles == box.fumbles_lost && unnamed.size <= box.interceptions_thrown

        unnamed.each { |event| event["interception"] = true }
      end
      events
    end

    # Another game this season of either college with a box score, no recording, and the recording's final score.
    def matching_scored_game(report)
      Game.joins(:week).where(weeks: { season_id: @game.week.season_id }, scoring_summary: nil).where.not(id: @game.id)
          .where("home_college_id IN (:ids) OR away_college_id IN (:ids)", ids: [ @game.home_college_id, @game.away_college_id ])
          .includes(:home_college, :away_college, :college_game_stats, :week)
          .find { |game| game.played? && Recordings.new(game).matches?(report) }
    end

    def final_scores
      @final_scores ||= begin
        by_college = @game.college_game_stats.to_h { |stat| [ stat.college_id, stat.final_score ] }
        home, away = by_college.values_at(@game.home_college_id, @game.away_college_id)
        [ home, away ] if home && away
      end
    end

    # true: scoreboard left = home team, false: left = away team, nil: this recording isn't of this game. The last
    # scoreboard reading can be stale or misread (27-17 when the game ended 27-24), so the score after the last
    # scoring play counts too.
    def orientation(report, inferred: true)
      return nil unless final_scores

      scoreboard_pairs(report).each do |pair|
        return true if pair == final_scores
        return false if pair == final_scores.reverse
      end
      walk_off(report, regulation: inferred)&.first
    end

    # A touchdown that ends the game (an overtime walk-off, or one on the 4th quarter's last play) is never shown on the
    # scoreboard: there's no try, so the broadcast cuts away with the board's last score 6 short for the team that won.
    # Returns [home_is_left, scoring side (0 left, 1 right)] or nil.
    def walk_off(report, regulation: true)
      return nil unless final_scores

      overtime = report["scoring"].last&.dig("quarter").to_i >= 5
      last_side = last_play_side(report) if regulation && !overtime
      return nil unless overtime || last_side

      scoreboard_pairs(report).each do |left, right|
        [ [ true, final_scores ], [ false, final_scores.reverse ] ].each do |home_is_left, (final_left, final_right)|
          return [ home_is_left, 0 ] if final_left == left + 6 && final_right == right && (overtime ? left <= right : last_side.zero? && final_left > final_right && scored_from?(report, home_is_left))
          return [ home_is_left, 1 ] if final_right == right + 6 && final_left == left && (overtime ? right <= left : last_side == 1 && final_right > final_left && scored_from?(report, !home_is_left))
        end
      end
      nil
    end

    # The final score (left, right) when the scoring plays stop exactly one game-ending touchdown short of it, else nil.
    def final_after_last_play(report)
      home_is_left, side = walk_off(report)
      return nil unless side

      final = home_is_left ? final_scores : final_scores.reverse
      before = final.dup
      before[side] -= 6
      final if report["scoring"].last&.dig("score") == before
    end

    LAST_PLAY_CLOCK = 10

    # The side (0 left, 1 right) that had the ball when a recording's play log stops on a snap in the 4th quarter's last
    # LAST_PLAY_CLOCK seconds, under a banner (TOUCHDOWN covers the board); nil otherwise. Most recordings end that way (a kneel-down), so
    # in regulation that and a score 6 short prove nothing on their own: scored_from? has to hold too.
    def last_play_side(report)
      play = last_logged_play(report)
      return nil unless play && play["kind"] == "scrimmage" && play["quarter"] == 4 && play["result"].nil? && play["end_reason"] == "banner" && play["side"]

      minutes, seconds = play["clock"].to_s.split(":").map(&:to_i)
      return nil unless seconds && minutes * 60 + seconds <= LAST_PLAY_CLOCK

      play["side"] == "L" ? 0 : 1
    end

    # Whether the box score has someone on that team (home: true for the home team) who could have scored from where the last
    # play began: a touchdown, and a longest run or catch of at least that many yards.
    def scored_from?(report, home)
      yards = last_logged_play(report)["ytg"] or return false
      college_id = home ? @game.home_college_id : @game.away_college_id
      @game.student_game_stats.includes(student_season: :college_season).any? do |row|
        row.student_season.college_season.college_id == college_id &&
          %w[rushing receiving].any? { |kind| row["#{kind}_tds"].to_i.positive? && row["#{kind}_longest"].to_i >= yards }
      end
    end

    def last_logged_play(report)
      return nil if report["file"].blank?

      path = PlayLog.path("#{File.basename(File.dirname(report["file"]))}/#{File.basename(report["file"], ".*")}")
      path.file? ? JSON.parse(path.read)["plays"]&.last : nil
    end

    # The game-ending touchdown the scoreboard never showed, as a scoring play on the recording's last snap.
    def walk_off_play(report, log, home_is_left)
      _, side = walk_off(report)
      return nil unless side

      home, away = final_scores
      overtime = report["scoring"].last["quarter"].to_i >= 5
      { "kind" => "Touchdown", "team" => (side.zero? == home_is_left ? @game.home_college.name : @game.away_college.name),
        "time" => log&.last_snap, "quarter" => overtime ? report["scoring"].last["quarter"] : 4,
        "clock" => (last_logged_play(report)["clock"] unless overtime), "points" => 6,
        "extra" => overtime ? PlayLog::WALK_OFF : PlayLog::TIME_EXPIRED, "home_score" => home, "away_score" => away }.compact
    end

    # The log's drives, with the one the game-ending touchdown finished ending in it (the log stops at its snap).
    def drives(log, final_touchdown)
      list = log.drives
      last = list.last
      return list unless final_touchdown && last && last["team"] == final_touchdown["team"] && [ nil, "end of game" ].include?(last["result"])

      [ *list[0...-1], last.merge("result" => "touchdown", "end" => 0) ]
    end

    def scoreboard_pairs(report)
      last = report["last_score"]
      [ last && [ last["left"], last["right"] ], report["scoring"].last&.dig("score") ].compact
    end

    def log_verified?(plays)
      last = plays.last
      return false unless last

      score = [ last["home_score"], last["away_score"] ]
      final_scores ? score == final_scores : true
    end

    def verified?(report)
      last_play = report["scoring"].last
      return false unless last_play
      return scoreboard_pairs(report).first == last_play["score"] unless final_scores

      [ final_scores, final_scores.reverse ].include?(last_play["score"]) || final_after_last_play(report).present?
    end

    def recording_id(path)
      "#{File.basename(File.dirname(path))}/#{File.basename(path, '.scout.json')}"
    end

    def play_json(play, home_is_left)
      left_score, right_score = play["score"]
      home_scored = (play["side"] == 0) == home_is_left
      {
        "time" => play["time"], "quarter" => play["quarter"], "clock" => play["clock"], "team" => home_scored ? @game.home_college.name : @game.away_college.name,
        "kind" => play["kind"], "points" => play["points"], "extra" => play["extra"], "approx" => play["approx"] || nil,
        "home_score" => home_is_left ? left_score : right_score, "away_score" => home_is_left ? right_score : left_score
      }.compact
    end
  end
end
