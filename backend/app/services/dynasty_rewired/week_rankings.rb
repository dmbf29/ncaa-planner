module DynastyRewired
  # One poll from the rankings dataset as CollegeWeekRanking rows. That table holds a single Top 25 per
  # week with no poll type, so the caller picks which poll that is ("media", "coaches" or "playoff").
  # Every available poll also comes back in `polls` for PollRanking, which keeps all of them (the CFP
  # show compares the committee's rankings with the media poll).
  # A poll's `previousRank` column is the same poll one week earlier, which is how week-to-week
  # continuity with the rankings already saved can be checked before importing. The weeks are labelled
  # like the schedule's ("Week 12", "Conf Championships", "Bowl Week 1"), and a week's polls are the
  # ones entering that week, as everywhere else.
  class WeekRankings
    Result = Struct.new(:week, :rows, :unmatched, :continuity_mismatches, :polls, keyword_init: true)

    def initialize(rankings_week, poll:, season:, colleges: CollegeLookup.new)
      @rankings_week = rankings_week
      @poll_name = poll
      @season = season
      @colleges = colleges
    end

    def call
      number = self.class.week_number(@rankings_week["stage"]) or raise ArgumentError, "#{@rankings_week.dig('stage', 'label')} isn't a game week"
      week = @season.weeks.find_by!(number: number)
      poll = @rankings_week["polls"].find { |p| p["poll"] == @poll_name }
      raise ArgumentError, "no #{@poll_name} poll for Week #{number} yet" unless poll && poll["state"] == "available"

      result = Result.new(week: week, rows: [], unmatched: [], continuity_mismatches: [], polls: {})
      poll["rows"].each do |row|
        college = @colleges.find(row["school"])
        next result.unmatched << row unless college

        result.rows << { college: college, ranking: row["rank"], school: row["school"], previous_rank: row["previousRank"] }
      end
      result.continuity_mismatches = continuity_mismatches(week, result.rows)
      result.polls = all_polls
      result
    end

    # The preseason poll comes as a "preseason" stage whose label may still be a placeholder ("Preseason · week label
    # pending"); it is the poll entering week 0.
    def self.week_number(stage)
      WeekResults.game_week_number(stage&.dig("label")) || (0 if stage&.dig("phase") == "preseason")
    end

    def self.commit(week, rows)
      ActiveRecord::Base.transaction do
        CollegeWeekRanking.where(week: week).delete_all
        rows.each { |row| CollegeWeekRanking.create!(week: week, college: row[:college], ranking: row[:ranking]) }
      end
    end

    # Saves every poll of the week (replacing that week's PollRankings). A team that can't be matched is
    # left out of its poll rather than failing the week.
    def self.commit_polls(week, polls)
      ActiveRecord::Base.transaction do
        PollRanking.where(week: week).delete_all
        polls.each do |poll, rows|
          rows.each { |row| PollRanking.create!(week: week, college: row[:college], poll: poll, ranking: row[:ranking]) }
        end
      end
    end

    private

    # { "media" => [{ college:, ranking: }, ...], "coaches" => ..., "playoff" => ... } for every poll that
    # has been captured.
    def all_polls
      @rankings_week["polls"].select { |p| p["state"] == "available" && PollRanking::POLLS.include?(p["poll"]) }.to_h do |p|
        rows = p["rows"].filter_map do |row|
          college = @colleges.find(row["school"])
          { college: college, ranking: row["rank"] } if college
        end
        [ p["poll"], rows ]
      end
    end

    def continuity_mismatches(week, rows)
      earlier = @season.weeks.find_by(number: week.number - 1)
      saved = CollegeWeekRanking.where(week: earlier).index_by(&:ranking)
      rows.select { |row| row[:previous_rank] && saved[row[:previous_rank]]&.college_id != row[:college].id }
    end
  end
end
