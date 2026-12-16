module DynastyApi
  # A season's All-American and all-conference teams (preseason 1st/2nd, then the final 1st/2nd) as AllAmerican rows,
  # matched by player key. Like the screenshots saved before, only the national teams and the conferences a user coach
  # plays in are kept; the Freshman team has no tier here and is skipped. An honor already saved with a different tier
  # comes back as `differs` and isn't changed.
  class AllAmericans
    TEAM = /\A(?<preseason>Preseason )?(?<tier>1st|2nd) Team/
    Row = Struct.new(:student_season, :national, :conference, :preseason, :tier, :status, :name, keyword_init: true)

    def initialize(client, season, datasets: Datasets.new(client, season))
      @client = client
      @season = season
      @datasets = datasets
    end

    # rows: [Row] (status :new, :same or :differs); unmatched: names whose key isn't on a roster this season.
    def call
      players = @datasets.players_by_key
      saved = AllAmerican.joins(student_season: :college_season).where(college_seasons: { season_id: @season.id })
                         .index_by { |honor| [ honor.student_season_id, honor.national, honor.conference, honor.preseason ] }
      rows, unmatched = [], []
      @client.all_americans(@season.year).each do |team|
        match = TEAM.match(team["team"]) or next
        national = team["conference"] == "National"
        conference = national ? nil : coached_conferences[DynastyRewired::Conferences.parse(team["conference"].to_s).first.to_s.downcase]
        next unless national || conference

        team["players"].each do |player|
          student_season = players[player["player_key"].to_s]
          next unmatched << "#{player['name']} (#{player['team_name']})" unless student_season

          row = Row.new(student_season: student_season, national: national, conference: conference, preseason: match[:preseason].present?,
                        tier: match[:tier] == "1st" ? 1 : 2, name: student_season.student.name)
          honor = saved[[ student_season.id, national, conference, row.preseason ]]
          row.status = honor.nil? ? :new : honor.tier == row.tier ? :same : :differs
          rows << row
        end
      end
      { rows: rows, unmatched: unmatched }
    end

    def self.commit(rows)
      rows.select { |row| row.status == :new }.each do |row|
        AllAmerican.create!(student_season: row.student_season, national: row.national, conference: row.conference,
                            preseason: row.preseason, tier: row.tier)
      end.size
    end

    private

    # Our conference name lowercased (the API's, through DynastyRewired::Conferences.parse) => the spelling our coached
    # teams' college seasons use.
    def coached_conferences
      @coached_conferences ||= @season.college_seasons.where.not(coach_id: nil).pluck(:conference).compact.uniq.to_h { |name| [ name.downcase, name ] }
    end
  end
end
