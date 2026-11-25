module DynastyRewired
  # Players of the Week from the awards dataset's `weekly` list, as the slots we keep: the national offensive
  # and defensive winners of each week plus the conference winners for the conferences a user coach plays in
  # (the API has every conference's winners). A week's label picks our week ("Bowl Week 1" is our week 16,
  # "Conf Championships" is 15), and each winner is matched to exactly one player on their school's roster by
  # full name. A slot already saved is never overwritten: a different winner comes back as `differs`.
  class WeeklyAwards
    Slot = Struct.new(:week, :national, :conference, :side, :winner, :school, :position, :stat_line, :status, :commit, :saved, keyword_init: true)

    SIDES = { "Offensive Player of the Week" => "offensive", "Defensive Player of the Week" => "defensive" }.freeze

    def initialize(awards, season:, colleges: CollegeLookup.new)
      @weekly = Array(awards["weekly"])
      @season = season
      @colleges = colleges
    end

    def call
      weeks = @season.weeks.index_by(&:number)
      saved = PlayerOfTheWeek.where(week: weeks.values).includes(student_season: :student).index_by { |p| [ p.week_id, p.national, p.conference, p.side ] }
      @weekly.flat_map do |entry|
        week = weeks[WeekResults.game_week_number(entry["label"])] or next []

        entry["awards"].filter_map { |award| slot(week, award, saved) }
      end
    end

    # Saves the slots that are new; returns the warnings the commit service reports.
    def self.commit(slots)
      groups = slots.select { |slot| slot.status == :new }.group_by { |slot| [ slot.week, slot.national, slot.conference ] }
      ::PlayersOfTheWeek::CommitService.new(slots.first&.week&.season).call(
        groups.map { |(week, national, conference), rows| { week_id: week.id, national: national, conference: conference, rows: rows.map(&:commit) } }
      )
    end

    private

    def slot(week, award, saved)
      side = SIDES[award["award"]] or return
      national = award["conference"] == "National"
      conference = national ? nil : coached_conferences[award["conference"].to_s.downcase]
      return unless national || conference

      slot = Slot.new(week: week, national: national, conference: conference, side: side, winner: award["name"], school: award["school"],
                      position: award["position"], stat_line: award["statLine"].to_s.strip.gsub(/\s*\n\s*/, ", ").presence)
      resolve(slot, award, saved[[ week.id, national, conference, side ]])
    end

    def resolve(slot, award, current)
      college = @colleges.find(award["school"])
      college_season = college && CollegeSeason.find_by(season: @season, college: college)
      return slot.tap { |s| s.status = :unmatched_school } unless college_season

      key = Student.match_key(award["name"])
      fits = college_season.student_seasons.includes(:student).select { |ss| Student.match_key(ss.student.name) == key }
      return slot.tap { |s| s.status = fits.empty? ? :no_player : :several_players } unless fits.one?

      slot.commit = { college_id: college.id, first_name: award["firstName"], last_name: award["lastName"], side: slot.side, stat_line: slot.stat_line }
      slot.status = :new
      return slot unless current

      slot.saved = current.student_season.student.name
      slot.status = current.student_season_id == fits.first.id ? :same : :differs
      slot
    end

    # Conference names in the form we save them ("SUN BELT"), keyed by the API's spelling lowercased.
    def coached_conferences
      @coached_conferences ||= @season.college_seasons.where.not(coach_id: nil).pluck(:conference).compact.uniq.to_h { |name| [ name.downcase, name.upcase ] }
    end
  end
end
