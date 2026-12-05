require "open3"

module Scheduling
  # Reads a coached team's schedule-setup screenshots on this Mac with Apple Vision (tools/capture/read_team_schedule.py)
  # instead of paying for AI vision. Two screenshots cover weeks 0-13 and overlap, so rows are merged by week.
  #
  # Each week comes back as one of:
  #   locked  - padlock + opponent: a fixed game
  #   bye     - padlock + OPEN
  #   option  - opponent but no padlock: the game's suggestion for the week, which stays open for the coach
  #   open    - OPEN, no padlock
  # A game against another coached team is always locked, padlock or not: those are set in the game, not chosen here.
  # Home/away is the AT/VS cell when Vision could read it, otherwise "not the team's own stadium" (the stadium most
  # weeks share). Anything unmatched is left for the review screen rather than guessed.
  class TeamReader
    include CollegeMatching

    SCRIPT = Rails.root.join("../tools/capture/read_screens.py").expand_path
    PYTHON = ENV.fetch("ROSTER_VIDEO_PYTHON") { Rails.root.join("tools/roster_video/venv/bin/python").to_s }
    TIMEOUT = 300

    Error = Class.new(StandardError)

    def self.available?
      Rails.env.development? && File.executable?(PYTHON) && SCRIPT.exist?
    end

    def call(paths, season:)
      raise Error, "The local reader isn't available (needs development mode and the roster-video venv)." unless self.class.available?

      frames = read_frames(paths)
      raise Error, "No schedule rows could be read from those screenshots." if frames.all? { |frame| frame["rows"].blank? }

      team_name = frames.filter_map { |frame| frame["team"] }.tally.max_by(&:last)&.first
      by_week = merge_rows(frames)
      home_stadium = by_week.values.filter_map { |row| row["stadium"].presence }.tally.max_by(&:last)&.first
      week_ids = season.weeks.where(number: Rules::WEEK_NUMBERS).pluck(:number, :id).to_h
      @coached_college_ids = season.college_seasons.where.not(coach_id: nil).pluck(:college_id)

      rows = Rules::WEEK_NUMBERS.map { |number| build_row(number, week_ids[number], by_week[number], home_stadium) }
      warnings = rows.filter_map { |row| row.delete(:issue) }
      byes = rows.select { |row| row[:state] == "bye" }.map { |row| row[:week_number] }
      if byes.sort != season.schedule_bye_week_numbers.sort
        warnings << "This team's byes (weeks #{byes.join(', ').presence || 'none'}) don't match the byes set for the season " \
                    "(#{season.schedule_bye_week_numbers.sort.join(', ').presence || 'none'})."
      end

      college = resolve_college(team_name)
      { college_id: college&.id, college_raw_name: team_name, rows: rows, colleges: colleges_json, warnings: warnings,
        conference_college_ids: conference_college_ids(season, college) }
    end

    private

    def read_frames(paths)
      Dir.mktmpdir("team_schedule") do |dir|
        jobs_path = File.join(dir, "jobs.json")
        File.write(jobs_path, paths.map { |path| { file: path.to_s, kind: "team_schedule" } }.to_json)
        stdout, stderr, status = Timeout.timeout(TIMEOUT) { Open3.capture3(PYTHON, "-W", "ignore", SCRIPT.to_s, jobs_path) }
        raise Error, "The local reader failed: #{stderr.lines.last(3).join.strip.presence || "exit #{status.exitstatus}"}" unless status.success?

        JSON.parse(stdout).filter_map do |entry|
          result = entry["result"]
          result if result.is_a?(Hash) && !result["error"]
        end
      end
    end

    # The same week appears on both screenshots; keep the reading with the most information.
    def merge_rows(frames)
      frames.flat_map { |frame| Array(frame["rows"]) }.select { |row| row["week"] }.group_by { |row| row["week"] }.transform_values do |readings|
        readings.max_by { |row| [ row["opponent"].present? || row["open"] ? 1 : 0, row["location"].present? ? 1 : 0, row["locked"] ? 1 : 0 ] }
      end
    end

    def build_row(number, week_id, reading, home_stadium)
      base = { week_number: number, week_id: week_id, state: "open", opponent_college_id: nil, opponent_raw_name: nil, is_away: false }
      return base.merge(issue: "Week #{number} wasn't read from the screenshots — fill it in or upload again.") if reading.nil?
      return base.merge(state: reading["locked"] ? "bye" : "open") if reading["open"]

      opponent = resolve_opponent(reading["opponent"])
      row = base.merge(
        state: reading["locked"] || @coached_college_ids.include?(opponent&.id) ? "locked" : "option", opponent_college_id: opponent&.id, opponent_raw_name: reading["opponent"],
        is_away: away?(reading, home_stadium)
      )
      row[:issue] = "Week #{number}: couldn't match “#{reading['opponent']}” to a team." if opponent.nil?
      row
    end

    # Colleges in the team's conference this season, so the review can mark conference games (even after an edit).
    def conference_college_ids(season, college)
      conference = college && season.college_seasons.find_by(college_id: college.id)&.conference
      return [] if conference.blank?

      season.college_seasons.where(conference: conference).where.not(college_id: college.id).pluck(:college_id)
    end

    # The name can carry a Top 25 rank ("20 Miami (OH)") and, for another coach's team, an icon Vision reads as a stray
    # letter ("w 20 Miami (OH)"). Drop leading words one at a time until something matches.
    def resolve_opponent(raw)
      words = raw.to_s.split
      3.times do
        break if words.empty?
        college = resolve_college(words.join(" ")) || resolve_college_misread(words.join(" "))
        return college if college
        words = words.drop(1)
      end
      nil
    end

    def away?(reading, home_stadium)
      case reading["location"].to_s.upcase
      when "AT" then true
      when "VS" then false
      else reading["stadium"].present? && home_stadium.present? && reading["stadium"] != home_stadium
      end
    end
  end
end
