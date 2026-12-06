module Scheduling
  # Hand-editing one open week's possible opponents, for when the commissioner only wants to add a couple of teams
  # instead of recording the in-game picker: the week's current options, every team that could be one (the season's
  # colleges minus this team and other coaches' teams, whose games are set in the game), and add / remove one.
  class WeekOptions
    def initialize(college_season, week)
      @cs = college_season
      @week = week
      @season = college_season.season
    end

    def as_json(*)
      options = @cs.schedule_options.where(week: @week).includes(opponent_college: { logo_attachment: :blob }).to_a
      {
        options: options.sort_by { |option| option.opponent_college.name }
                        .map { |option| CollegeJson.call(option.opponent_college).merge(suggested: option.suggested) },
        colleges: candidates.map { |college| CollegeJson.call(college) }
      }
    end

    def add(college_id)
      raise ActiveRecord::RecordNotFound, "Not a team that can be picked." unless candidates.any? { |college| college.id == college_id }

      option = @cs.schedule_options.find_or_initialize_by(week: @week, opponent_college_id: college_id)
      option.update!(ranked: ranked_ids.include?(college_id)) if option.new_record?
    end

    def remove(college_id)
      @cs.schedule_options.where(week: @week, opponent_college_id: college_id).destroy_all
    end

    private

    def candidates
      @candidates ||= begin
        coached = @season.college_seasons.where.not(coach_id: nil).pluck(:college_id)
        College.where(id: @season.college_seasons.select(:college_id)).where.not(id: coached)
               .includes(logo_attachment: :blob).order(:name).to_a
      end
    end

    # Ranked in the latest imported Top 25 (the coach page shows poll ranks itself; this only matters without a poll).
    def ranked_ids
      week = @season.weeks.joins(:college_week_rankings).order(number: :desc).first
      week ? CollegeWeekRanking.where(week: week).pluck(:college_id) : []
    end
  end
end
