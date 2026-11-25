module DynastyRewired
  # Each school's team ratings (overall, offense, defense) and prestige from the schedule dataset's `teams`
  # list, which holds all 138 schools: EA's own numbers, the ones the team attributes page has you enter by
  # hand. Prestige comes as stars (0.5 steps), the form we save. The API's values replace ours: EA's ratings
  # move during the season, and a rating that differs here is just an older reading. The starter-based ratings
  # we calculate from rosters (StarterRatings) are separate and untouched. Before anything is replaced, the
  # first import of a season keeps the ratings as they were as that season's preseason_* ratings, which are
  # never overwritten (the recap and next season's preview compare against them).
  class TeamRatings
    FIELDS = { overall: "overall", offense: "offense", defense: "defense", prestige: "prestigeStars" }.freeze

    Row = Struct.new(:college_season, :status, :changes, keyword_init: true)
    Result = Struct.new(:captured_at, :rows, :unmatched, keyword_init: true)

    def initialize(schedule, season:, colleges: CollegeLookup.new)
      @schedule = schedule
      @season = season
      @colleges = colleges
    end

    def call
      unmatched = []
      rows = Array(@schedule["teams"]).filter_map do |team|
        college = @colleges.find(team["name"])
        college_season = college && CollegeSeason.find_by(season: @season, college: college)
        next unmatched << team["name"] unless college_season

        row(college_season, team)
      end
      Result.new(captured_at: @schedule["teamsCapturedAt"], rows: rows, unmatched: unmatched)
    end

    # Saves the rows that are new or changed; returns how many schools were updated.
    def self.commit(rows)
      changed = rows.select { |row| row.status != :same }
      CollegeSeason.transaction do
        rows.each { |row| snapshot_preseason(row.college_season) }
        changed.each { |row| row.college_season.update!(row.changes.transform_values(&:last)) }
      end
      changed.size
    end

    # Keeps the saved ratings as the preseason ones, once.
    def self.snapshot_preseason(college_season)
      attributes = %i[overall offense defense].filter_map do |field|
        [ :"preseason_#{field}", college_season[field] ] if college_season[:"preseason_#{field}"].nil? && !college_season[field].nil?
      end.to_h
      college_season.update!(attributes) if attributes.any?
    end

    private

    # changes: { column => [saved, api] } for each value that differs; a value the API lacks is left alone.
    def row(college_season, team)
      changes = FIELDS.filter_map do |column, key|
        incoming = team[key]
        next if incoming.nil?

        current = college_season[column]
        [ column, [ current, incoming ] ] unless current.to_f == incoming.to_f && !current.nil?
      end.to_h
      status = changes.empty? ? :same : changes.values.all? { |from, _| from.nil? } ? :new : :changed
      Row.new(college_season: college_season, status: status, changes: changes)
    end
  end
end
