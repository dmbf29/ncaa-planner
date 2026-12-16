module DynastyApi
  # The league sync's Recruit Interest section: every high school/JUCO recruit's top 5 schools (with each school's
  # influence), stage and commitment as RecruitSnapshot rows, one set per period of the season Dynasty API has
  # recruits for. Like TeamStats, a saved period is brought up to date (the current period can change until the league
  # advances); earlier periods normally come back the same.
  #
  # Recording a period that's an in-season week also squashes earlier seasons to one final row per recruit
  # (RecruitSnapshot.squash_before!), so only the class being recruited is kept week by week. Offseason periods
  # (signing day and the like) never squash, so the class just finished isn't squashed before it's done.
  class RecruitInterest
    Period = Struct.new(:period_id, :label, :week, :rows, :saved_count, :changed, keyword_init: true) do
      def status = saved_count.zero? ? :new : changed.positive? ? :changed : :same
    end

    COMPARED = %w[national_rank stage signed committed_college_id top_schools].freeze

    def initialize(client, season, datasets: Datasets.new(client, season), colleges: DynastyRewired::CollegeLookup.new)
      @client = client
      @season = season
      @datasets = datasets
      @colleges = colleges
    end

    def call
      weeks = @season.weeks.index_by(&:number)
      @client.periods.select { |period| period["season"] == @season.year }.filter_map do |period|
        body = recruits_for(period["id"]) or next
        recruits = body["data"]
        next if recruits.blank?

        number = DynastyRewired::WeekResults.game_week_number(@datasets.period_label(period))
        rows = recruits.map { |recruit| attributes(recruit, period, number && weeks[number]) }
        saved = RecruitSnapshot.where(season: @season, dynasty_api_period_id: period["id"])
                               .pluck(:prospect_key, *COMPARED).to_h { |key, *values| [ key, COMPARED.zip(values).to_h ] }
        changed = rows.count do |row|
          old = saved[row[:prospect_key]]
          old.nil? || COMPARED.any? { |column| old[column] != row[column.to_sym] }
        end
        Period.new(period_id: period["id"], label: period["season_text"], week: number && weeks[number], rows: rows,
                   saved_count: saved.size, changed: saved.empty? ? 0 : changed)
      end
    end

    # Writes every period that isn't already saved as-is; returns how many recruit rows were written.
    def self.commit(periods, season)
      written = periods.reject { |period| period.status == :same }.sum do |period|
        updated = period.rows.first.keys - %i[season_id prospect_key dynasty_api_period_id]
        RecruitSnapshot.transaction do
          period.rows.each_slice(1000) do |slice|
            RecruitSnapshot.upsert_all(slice, unique_by: :index_recruit_snapshots_uniqueness, update_only: updated)
          end
        end
        period.rows.size
      end
      RecruitSnapshot.squash_before!(season) if periods.any?(&:week)
      written
    end

    private

    # The period's recruits, or nil when Dynasty API has none for it (it may answer with another period instead).
    def recruits_for(period_id)
      body = @client.recruits(period: period_id)
      body if body.dig("period", "id").to_i == period_id.to_i
    rescue Client::NotFound
      nil
    end

    def attributes(recruit, period, week)
      {
        season_id: @season.id, week_id: week&.id, dynasty_api_period_id: period["id"], period_label: period["season_text"],
        prospect_key: recruit["prospect_key"], national_rank: recruit["national_rank"],
        name: "#{recruit['first_name']} #{recruit['last_name']}".strip, position: recruit["position"], stars: recruit["stars"],
        stage: recruit["signed"] ? "Signed" : recruit["stage"], signed: recruit["signed"] ? true : false,
        committed_college_id: recruit.dig("school", "name")&.then { |name| @colleges.find(name)&.id },
        top_schools: Array(recruit["top_schools"]).map do |school|
          college = @colleges.find(school["name"])
          { "college_id" => college&.id, "name" => college&.name || school["name"], "influence" => school["influence"],
            "gain" => school["influence_this_week"] }
        end
      }
    end
  end
end
