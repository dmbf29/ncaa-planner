module DynastyApi
  # The Heisman Watch (top 4, from the game's League Awards screen) as HeismanCandidate rows, one list per week Dynasty
  # API has a period for: the period "2029 Wk 4" is the game's Week 3, which is the week the Heisman Watch screenshots
  # were saved against (checked: 2029 Week 3's saved list is the same four players). Players are matched by player key.
  # A week that already has candidates is left alone: a different list comes back as `differs`.
  class HeismanWatch
    Row = Struct.new(:week, :status, :players, :saved, :unmatched, keyword_init: true)

    def initialize(client, season, datasets: Datasets.new(client, season))
      @client = client
      @season = season
      @datasets = datasets
    end

    def call
      weeks = @season.weeks.index_by(&:number)
      players = @datasets.players_by_key
      @client.periods.select { |period| period["season"] == @season.year }.filter_map do |period|
        number = DynastyRewired::WeekResults.game_week_number(@datasets.period_label(period)) or next
        week = weeks[number] or next
        list = @client.heisman(period: period["id"])["data"]
        next if list.empty?

        matched = list.sort_by { |entry| entry["rank"].to_i }.map { |entry| [ entry, players[entry["player_key"].to_s] ] }
        found = matched.filter_map(&:last)
        saved = HeismanCandidate.where(week: week).includes(student_season: :student).map(&:student_season)
        status =
          if matched.any? { |_, ss| ss.nil? } then :attention
          elsif saved.empty? then :new
          elsif saved.map(&:id).sort == found.map(&:id).sort then :same
          else :differs
          end
        Row.new(week: week, status: status, players: found, saved: saved,
                unmatched: matched.filter_map { |entry, ss| "#{entry['name']} (#{entry['team_name']})" unless ss })
      end
    end

    def self.commit(rows)
      rows.select { |row| row.status == :new }.sum do |row|
        row.players.each { |student_season| HeismanCandidate.find_or_create_by!(week: row.week, student_season: student_season) }
        row.players.size
      end
    end
  end
end
