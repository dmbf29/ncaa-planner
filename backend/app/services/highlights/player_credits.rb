require "open3"

module Highlights
  # Who made a play, worked out from evidence rather than guessed: the player banners the game shows after some plays
  # (tools/scouting/banners.py reads them into <recording>.banners.json) and the final box score.
  #
  # * A banner right after the play names the player in it: "KEVIN BOJORQUEZ  CATCH 2  YDS 30" caught it, a passer's
  #   banner (YDS/TDS) threw it, "MATT HILL  TACKLE 5" made the tackle. A catch also names the team's quarterback when
  #   only one of its players threw a pass.
  # * Touchdowns get the celebration, not a banner, so they're worked out from running totals: a quarterback's TDS on his
  #   banners (0 at kick-off, his box score at the end) brackets every touchdown. If his count went up by exactly the
  #   number of his team's touchdowns in between, they were all his throws; if it didn't move, none were. The scorer is
  #   then the one teammate with a touchdown of that kind (or whose longest of that kind is exactly that long).
  # * Otherwise the old rule: the one player whose longest run or catch is exactly the gain (and no other play by his
  #   team gained the same).
  #
  # #credits(play) returns phrases for the script's "Name:" fact; #quarterback(side) the team's only passer.
  class PlayerCredits
    NAME_SUFFIX = /\A(Jr\.?|Sr\.?|I{2,3}|IV)\z/
    PYTHON = ScheduleStats::LocalSchedule::PYTHON
    SCANNER = Rails.root.join("..", "tools", "scouting", "banners.py").expand_path

    def initialize(game, plays)
      @game = game
      @plays = plays
      @home_is_left = game.scoring_summary["home_is_left"]
    end

    def credits(play)
      return [] unless play && play["kind"] == "scrimmage"

      out = banner_credits(play)
      out += touchdown_credits(play) if play["result"] == "touchdown" && out.empty?
      out += longest_credit(play) if out.empty?
      out.uniq
    end

    # The team's quarterback when exactly one of its players threw a pass.
    def quarterback(side)
      passers = rows(side).select { |row| row.passing_attempts.to_i.positive? }
      passers.one? ? name(passers.first) : nil
    end

    def banners
      @banners ||= begin
        path = scan_banners
        path ? JSON.parse(File.read(path))["banners"].filter_map { |banner| with_player(banner) } : []
      end
    end

    # The recording's .banners.json, scanned now (tools/scouting/banners.py, ~1 minute) when it's missing or older than
    # the play log. nil when there's no recording to scan.
    def scan_banners
      plays = GameScoring::PlayLog.path(@game.scoring_summary["source"]).to_s
      path = plays.sub(/\.plays\.json\z/, ".banners.json")
      return path if File.exist?(path) && File.mtime(path) >= File.mtime(plays)

      video = plays.sub(/\.plays\.json\z/, ".ts")
      unless File.exist?(video)
        warn "No recording to read player banners from (#{video}); clips will name only kickers and quarterbacks"
        return File.exist?(path) ? path : nil
      end
      warn "Reading player banners from #{File.basename(video)}..."
      status, err = run_scanner(video)
      if status.nil? && File.exist?(path)
        # its worker pool once sat idle for 7 hours (a run by hand takes under a minute); the old scan reads the same video
        warn "banners.py ran over #{SCAN_LIMIT / 60} minutes; using the previous scan"
        return path
      end
      raise "banners.py failed: #{err.lines.last(5).join}" unless status&.success?

      path
    end

    SCAN_LIMIT = 600

    # [exit status, stderr]; the status is nil when it ran past SCAN_LIMIT and was stopped, worker processes included
    def run_scanner(video)
      Open3.popen3(PYTHON, SCANNER.to_s, video, pgroup: true) do |stdin, stdout, stderr, thread|
        stdin.close
        out = Thread.new { stdout.read }
        err = Thread.new { stderr.read }
        unless thread.join(SCAN_LIMIT)
          Process.kill("KILL", -thread.pid)
          thread.join
          return [ nil, err.value ]
        end
        out.join
        [ thread.value, err.value ]
      end
    end

    private

    def banner_credits(play)
      banners.select { |banner| banner["play"] == play["n"] }.filter_map do |banner|
        stats = banner["stats"]
        who = name(banner[:row])
        if banner["side"] == play["side"]
          if stats.key?("CATCH")
            qb = quarterback(play["side"])
            qb && qb != who ? "#{qb} threw it, #{who} caught it" : "#{who} caught it"
          elsif stats.key?("RUSH")
            "#{who} ran it"
          elsif stats.key?("TDS") || stats.key?("INTS") || stats.key?("COMP")
            "#{who} threw it"
          end
        elsif stats.key?("SACK") || stats.key?("SACKS")
          "#{who} (defense) sacked the quarterback"
        elsif stats.key?("INT") || stats.key?("INTS")
          "#{who} (defense) intercepted it"
        elsif stats.key?("TACKLE") || stats.key?("TACKLES")
          "#{who} (defense) made the tackle"
        end
      end
    end

    def touchdown_credits(play)
      side = play["side"]
      passer = rows(side).select { |row| row.passing_attempts.to_i.positive? }
      return [] unless passer.one?

      qb = passer.first
      thrown = thrown_touchdown?(play, qb)

      runners = scorers(play, :rushing)
      catchers = scorers(play, :receiving)
      thrown = true if thrown.nil? && runners.empty? && qb.passing_tds.to_i.positive?
      thrown = false if thrown.nil? && catchers.empty? && runners.any?
      return [] if thrown.nil?

      candidates = thrown ? catchers : runners
      kind = thrown ? :receiving : :rushing
      candidates = candidates.select { |row| row.public_send("#{kind}_longest").to_i == play["yards"].to_i } unless candidates.one?
      scorer = candidates.one? ? name(candidates.first) : nil
      if thrown
        [ scorer ? "#{name(qb)} threw the touchdown to #{scorer}" : "#{name(qb)} threw the touchdown (receiver unknown)" ]
      else
        [ scorer ? "#{scorer} ran it in" : "a run, not a pass (runner unknown)" ]
      end
    end

    # The team's players with a touchdown of that kind who could have scored on this play: not ruled out by their own
    # banners, i.e. their carries (or catches) on the banners either side of it went up by no more than the plays those
    # banners themselves were for.
    def scorers(play, kind)
      label = kind == :rushing ? "RUSH" : "CATCH"
      rows(play["side"]).select do |row|
        next false unless row.public_send("#{kind}_tds").to_i.positive?

        marks = [ [ -1.0, 0 ] ] + banners.select { |b| b[:row] == row && b["stats"].key?(label) }.map { |b| [ b["t"].to_f, b["stats"][label].to_i ] }
        before = marks.select { |t, _| t < play["snap"].to_f }.max_by(&:first)
        after = marks.select { |t, _| t > play["end"].to_f }.min_by(&:first)
        next true unless before && after

        shown = banners.count { |b| b[:row] == row && b["stats"].key?(label) && b["t"].to_f > before.first && b["t"].to_f <= after.first }
        after.last - before.last > shown
      end
    end

    # true / false when the quarterback's touchdown count settles it, nil when it can't.
    def thrown_touchdown?(play, qb)
      marks = [ [ -1.0, 0 ] ] +
              banners.select { |b| b[:row] == qb && b["stats"].key?("TDS") }.map { |b| [ b["t"].to_f, b["stats"]["TDS"].to_i ] } +
              [ [ Float::INFINITY, qb.passing_tds.to_i ] ]
      marks.sort_by!(&:first)
      before = marks.select { |t, _| t < play["snap"].to_f }.last
      after = marks.find { |t, _| t > play["end"].to_f }
      return nil unless before && after

      touchdowns = @plays.count do |other|
        other["kind"] == "scrimmage" && other["side"] == play["side"] && other["result"] == "touchdown" &&
          other["snap"].to_f > before.first && other["end"].to_f < after.first
      end
      gained = after.last - before.last
      return true if gained == touchdowns && touchdowns.positive?
      return false if gained.zero?

      nil
    end

    def longest_credit(play)
      yards = play["yards"].to_i
      return [] if yards < 15
      return [] if @plays.count { |other| other["kind"] == "scrimmage" && other["side"] == play["side"] && other["yards"].to_i == yards } > 1

      touchdown = play["result"] == "touchdown"
      matches = rows(play["side"]).flat_map do |row|
        [ [ :rushing, "run" ], [ :receiving, "catch" ] ].filter_map do |kind, word|
          next unless row.public_send("#{kind}_longest").to_i == yards
          next if touchdown && row.public_send("#{kind}_tds").to_i.zero?

          "#{name(row)} (his #{yards}-yard #{word})"
        end
      end
      matches.one? ? matches : []
    end

    def with_player(banner)
      row = match(banner["name"], banner["side"])
      row && banner.merge(row: row)
    end

    # The player on that side's team whose name the banner shows: an exact match, else the closest within two letters.
    def match(text, side)
      wanted = text.to_s.upcase.gsub(/[^A-Z ]/, "")
      scored = rows(side).map { |row| [ distance(plain(name(row)), wanted), row ] }.min_by(&:first)
      scored && scored.first <= 2 ? scored.last : nil
    end

    def plain(text) = text.upcase.split.reject { |part| part.match?(NAME_SUFFIX) }.join(" ").gsub(/[^A-Z ]/, "")

    def distance(a, b)
      prev = (0..b.length).to_a
      a.each_char.with_index(1) do |ca, i|
        cur = [ i ]
        b.each_char.with_index(1) { |cb, j| cur << [ prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (ca == cb ? 0 : 1) ].min }
        prev = cur
      end
      prev.last
    end

    def rows(side)
      college_id = (side == "L") == @home_is_left ? @game.home_college_id : @game.away_college_id
      all_rows.select { |row| row.student_season.college_season.college_id == college_id }
    end

    def all_rows
      @all_rows ||= @game.student_game_stats.includes(student_season: [ :student, :college_season ]).to_a
    end

    def name(row) = row.student_season.student.name
  end
end
