module DynastyRewired
  # The season's award winners from the awards dataset, matched to our Award rows by name and to a player
  # on the winner's school's roster (full name, exactly one match) or, for the coach awards, to the
  # dynasty's coach of that name (one is created, as the awards page does, when there isn't one). A winner
  # already saved is never overwritten: a different one is returned as `differs` for review.
  class AwardWinners
    Row = Struct.new(:award, :winner, :school, :position, :status, :commit, :saved, keyword_init: true)
    Result = Struct.new(:state, :expected, :rows, keyword_init: true)

    def initialize(awards, season:, colleges: CollegeLookup.new)
      @data = awards
      @season = season
      @colleges = colleges
    end

    def call
      awards = Award.all.index_by { |award| normalize(award.name) }
      saved = @season.season_awards.includes(:award, :coach, student_season: :student).index_by(&:award_id)
      rows = Array(@data["winners"]).map { |winner| row(winner, awards[normalize(winner["award"])], saved) }
      Result.new(state: @data["state"], expected: @data["expected"], rows: rows)
    end

    def self.commit(season, rows)
      ::AwardWinners::CommitService.new(season).call(rows.select { |row| row.status == :new }.map(&:commit))
    end

    private

    def row(winner, award, saved)
      row = Row.new(award: award, winner: winner["winner"], school: winner["school"], position: winner["position"])
      return row.tap { |r| r.status = :unknown_award } unless award

      current = saved[award.id]
      row.commit, row.status = recipient(winner, award)
      return row unless row.status == :new && current

      row.saved = current.recipient_name
      row.status = same_recipient?(current, row.commit, winner) ? :same : :differs
      row
    end

    # [commit row, status]: :new, or why it can't be matched.
    def recipient(winner, award)
      return [ { award_id: award.id, coach_name: winner["winner"] }, :new ] if award.coach_award?

      college = @colleges.find(winner["school"]) or return [ nil, :unmatched_school ]
      college_season = CollegeSeason.find_by(season: @season, college: college) or return [ nil, :unmatched_school ]
      name = normalize(winner["winner"])
      fits = college_season.student_seasons.includes(:student).select { |ss| normalize(ss.student.name) == name }
      return [ nil, :no_player ] if fits.empty?
      return [ nil, :several_players ] if fits.many?

      [ { award_id: award.id, student_season_id: fits.first.id }, :new ]
    end

    def same_recipient?(current, commit, winner)
      return normalize(current.coach&.name) == normalize(winner["winner"]) if commit[:coach_name]

      current.student_season_id == commit[:student_season_id]
    end

    def normalize(text)
      DynastyRewired::Rosters.normalize(text.to_s)
    end
  end
end
