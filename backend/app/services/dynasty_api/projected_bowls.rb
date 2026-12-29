module DynastyApi
  # The game's bowl projections as BowlProjection rows, no screenshots needed: from about Week 10 the schedule lists
  # every bowl and playoff game with its projected teams (a quarterfinal's opponent is "TBD"). They are saved against
  # the league's current week, the week they were seen in, like every other weekly section; once the bowls are set
  # (Datasets#bowls_set?) those games are real ones and come in with the results instead.
  # A week that already has projections is left alone (its picture is the one entering that week): `differs` when the
  # game now shows something else.
  class ProjectedBowls
    Result = Struct.new(:week, :status, :rows, :unmatched, keyword_init: true)

    FIRST_WEEK = LeagueSync::CFP_FIRST_WEEK

    def initialize(season, datasets:, colleges: DynastyRewired::CollegeLookup.new)
      @season = season
      @datasets = datasets
      @colleges = colleges
    end

    # A Result, or nil when there is nothing to project this week.
    def call
      number = DynastyRewired::WeekResults.game_week_number(@datasets.current_label)
      return if number.nil? || number < FIRST_WEEK || @datasets.bowls_set? || !@datasets.schedule_current?

      week = @season.weeks.find_by(number: number) or return
      unmatched = []
      rows = @datasets.bowl_games.select { |game| game["bowl_name"].present? }.map { |game| row(game, unmatched) }
      return if rows.none? { |row| row[:home_college_id] && row[:away_college_id] }

      Result.new(week: week, status: status(week, rows, unmatched), rows: rows, unmatched: unmatched.uniq)
    end

    # Returns how many projections were saved.
    def self.commit(result)
      return 0 unless result&.status == :new

      errors = ::BowlProjections::CommitService.new(result.week).call(result.rows)
      result.rows.size - errors.size
    end

    private

    def row(game, unmatched)
      month, day = game["date"].to_s.match(/([A-Z][a-z]{2}) (\d{1,2})\z/)&.captures
      {
        bowl_name: game["bowl_name"],
        cfp_round: @datasets.cfp_round(game),
        home_college_id: college_id(game.dig("home", "team"), unmatched),
        away_college_id: college_id(game.dig("away", "team"), unmatched),
        month: Date::ABBR_MONTHNAMES.index(month), day: day, time_of_day: game["result"] # the kickoff until it's played
      }
    end

    def college_id(name, unmatched)
      return if name.blank? || name == "TBD"

      college = @colleges.find(name)
      unmatched << name unless college
      college&.id
    end

    def status(week, rows, unmatched)
      saved = week.bowl_projections.pluck(:bowl_name, :projected_home_college_id, :projected_away_college_id)
      if saved.any?
        saved.to_set == rows.to_set { |row| row.values_at(:bowl_name, :home_college_id, :away_college_id) } ? :same : :differs
      else
        unmatched.any? ? :attention : :new
      end
    end
  end
end
