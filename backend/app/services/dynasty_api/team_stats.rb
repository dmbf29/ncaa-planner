module DynastyApi
  # Every FBS team's season-to-date stats (/team-stats, the game's Team Stats screen) as TeamStatSnapshot rows, one set
  # per period of the season Dynasty API has: the period "2029 Wk 4" is the game's Week 3, so its numbers are saved
  # against Week 3 (checked: they add up exactly to the box scores of every game through Week 3).
  #
  # Unlike the other sections, a saved week is brought up to date: the current period's numbers grow as Dynasty API
  # reads more of that week's games, and they're the game's own totals, so the latest copy is always the right one.
  class TeamStats
    Week = Struct.new(:week, :period_id, :rows, :unmatched, keyword_init: true) do
      def new_rows = rows.select { |row| row.status == :new }
      def changed_rows = rows.select { |row| row.status == :changed }
      def status = new_rows.any? ? :new : changed_rows.any? ? :changed : :same
    end
    Row = Struct.new(:college, :college_season, :snapshot, :attributes, :status, keyword_init: true)

    def initialize(client, season, datasets: Datasets.new(client, season), colleges: DynastyRewired::CollegeLookup.new)
      @client = client
      @season = season
      @datasets = datasets
      @colleges = colleges
    end

    def call
      weeks = @season.weeks.index_by(&:number)
      college_seasons = @season.college_seasons.index_by(&:college_id)
      @client.periods.select { |period| period["season"] == @season.year }.filter_map do |period|
        number = DynastyRewired::WeekResults.game_week_number(@datasets.period_label(period)) or next
        week = weeks[number] or next
        teams = @client.team_stats(period: period["id"])["data"]
        next if teams.empty?

        saved = TeamStatSnapshot.where(week: week).index_by(&:college_season_id)
        unmatched = []
        rows = teams.filter_map do |team|
          college = @colleges.find(team["name"])
          unless college
            unmatched << team["name"]
            next
          end

          college_season = college_seasons[college.id]
          snapshot = college_season && saved[college_season.id]
          attributes = TeamStatSnapshot::API_FIELDS.transform_values { |key| team.dig("stats", key) }
          attributes[:games_played] ||= team["games_played"]
          status =
            if snapshot.nil? then :new
            elsif attributes.all? { |column, value| snapshot[column] == value } then :same
            else :changed
            end
          Row.new(college: college, college_season: college_season, snapshot: snapshot, attributes: attributes, status: status)
        end
        Week.new(week: week, period_id: period["id"], rows: rows, unmatched: unmatched)
      end
    end

    # Saves new weeks' rows and updates changed ones; returns how many teams' rows were written.
    def self.commit(weeks)
      weeks.sum do |week|
        rows = week.new_rows + week.changed_rows
        TeamStatSnapshot.transaction do
          rows.each do |row|
            snapshot = row.snapshot || TeamStatSnapshot.new(
              week: week.week, source: "dynasty_api",
              college_season: row.college_season || CollegeSeason.find_or_create_by!(college: row.college, season: week.week.season)
            )
            snapshot.update!(row.attributes.merge(dynasty_api_period_id: week.period_id))
          end
        end
        rows.size
      end
    end
  end
end
