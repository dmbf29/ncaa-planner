module DynastyRewired
  # Each school's conference and division from the schedule dataset's `teams` list (all 138 FBS schools), as of
  # the latest capture (taken when the league advances, so an in-game realignment shows up from the next week).
  # The API puts the division in brackets after the conference ("SEC (West)", plain "Sun Belt" for a conference
  # without divisions) and abbreviates some names, mapped here to ours (NAMES). The API's values replace ours,
  # division included: a conference that drops its divisions clears them. Schools the API doesn't list (our FCS
  # schools) are left alone.
  class Conferences
    NAMES = { "American" => "AAC", "CUSA" => "Conference USA", "MWC" => "Mountain West", "Pac-12" => "Pac 12" }.freeze

    Row = Struct.new(:college_season, :status, :changes, keyword_init: true)
    Result = Struct.new(:captured_at, :rows, :unmatched, keyword_init: true)

    def initialize(schedule, season:, colleges: CollegeLookup.new)
      @schedule = schedule
      @season = season
      @colleges = colleges
    end

    def call
      college_seasons = @season.college_seasons.includes(:college).index_by(&:college_id)
      unmatched = []
      rows = Array(@schedule["teams"]).filter_map do |team|
        next if team["conference"].blank?

        college_season = @colleges.find(team["name"])&.then { |college| college_seasons[college.id] }
        next unmatched << team["name"] unless college_season

        row(college_season, *self.class.parse(team["conference"]))
      end
      Result.new(captured_at: @schedule["teamsCapturedAt"], rows: rows, unmatched: unmatched)
    end

    # "Big Ten (East)" => ["Big Ten", "East"]; "MWC" => ["Mountain West", nil].
    def self.parse(label)
      conference, division = label.to_s.strip.match(/\A(.*?)(?:\s*\(([^)]+)\))?\z/).captures
      [ NAMES.fetch(conference, conference), division.presence ]
    end

    # Saves the schools whose conference or division changed; returns how many.
    def self.commit(rows)
      changed = rows.select { |row| row.status == :changed }
      CollegeSeason.transaction do
        changed.each { |row| row.college_season.update!(row.changes.transform_values(&:last)) }
      end
      changed.size
    end

    private

    # changes: { column => [saved, api] } for each value that differs.
    def row(college_season, conference, division)
      changes = { conference: conference, division: division }.filter_map do |column, incoming|
        current = college_season[column].presence
        [ column, [ current, incoming ] ] unless current == incoming
      end.to_h
      Row.new(college_season: college_season, status: changes.empty? ? :same : :changed, changes: changes)
    end
  end
end
