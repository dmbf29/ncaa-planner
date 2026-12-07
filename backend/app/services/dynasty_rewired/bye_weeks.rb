module DynastyRewired
  # Each school's bye weeks, worked out from the schedule dataset: the API sends the whole season's slate
  # (every game, every week, from Week 0 on), so a school with no game in a regular-season week is on a bye. The
  # app only believes the byes it has recorded (CollegeSeason#bye_week_ids): without a full slate "no game" could
  # just mean "not uploaded yet", which is what the schedule screenshots left open. Weeks 0 through the last
  # "Week N" the API lists all count, as the coached teams' byes always have (Win Totals ignores Week 0's when it
  # picks a first bye).
  #
  # A coached team's byes come from the in-app schedule setup, which records them for the weeks it still has open
  # (a confirmed schedule's unpicked weeks). So for a coached team only the weeks the setup doesn't own are added
  # here: a locked week (a game set in the game) that has no game, which the setup would otherwise never record.
  # The five generic FCS opponents aren't in the API's school list, so they get none. Byes are only ever added: one
  # already recorded stays.
  class ByeWeeks
    Row = Struct.new(:college_season, :week_ids, :week_numbers, keyword_init: true)

    def initialize(schedule, season:, colleges: CollegeLookup.new)
      @schedule = schedule
      @season = season
      @colleges = colleges
    end

    # The teams that have a bye to record: [Row].
    def call
      weeks = regular_weeks
      return [] if weeks.empty?

      playing = weeks.to_h { |number, api_week| [ number, teams_playing(api_week) ] }
      week_ids = @season.weeks.where(number: weeks.keys).pluck(:number, :id).to_h
      college_seasons = @season.college_seasons.includes(:college).index_by { |cs| cs.college.name }

      Array(@schedule["teams"]).filter_map do |team|
        college_season = @colleges.find(team["name"])&.then { |college| college_seasons[college.name] } or next
        byes = weeks.keys.select { |number| week_ids[number] && playing[number].exclude?(team["name"]) }
        byes = byes.select { |number| college_season.schedule_locked_week_ids.include?(week_ids[number]) } if college_season.coach_id
        new_ids = byes.map { |number| week_ids[number] } - college_season.bye_week_ids
        next if new_ids.empty?

        Row.new(college_season: college_season, week_ids: new_ids, week_numbers: byes.select { |number| new_ids.include?(week_ids[number]) })
      end
    end

    # Adds the byes; returns how many bye weeks were recorded.
    def self.commit(rows)
      CollegeSeason.transaction do
        rows.each { |row| row.college_season.update!(bye_week_ids: row.college_season.bye_week_ids + row.week_ids) }
      end
      rows.sum { |row| row.week_ids.size }
    end

    private

    # "Week 0", "Week 1" ... that have games: number => the API's week.
    def regular_weeks
      Array(@schedule["weeks"]).filter_map do |week|
        number = WeekResults.week_number(week["label"])
        [ number, week ] if number && Array(week["games"]).any?
      end.to_h
    end

    def teams_playing(api_week)
      api_week["games"].flat_map { |game| [ game["homeName"], game["awayName"] ] }.to_set
    end
  end
end
