module DynastyRewired
  # What the Signing Day Breakdown needs that the recruiting data doesn't have, read from NEXT season's roster
  # capture (Dynasty Rewired's preseason rosters, there as soon as the game rolls over) for the programs our
  # coaches run this offseason:
  #
  # - Transfers in. Dynasty Rewired keeps a player's id across seasons, so a player on a coached team's
  #   next-season roster whose id was on a different school's roster this season transferred in. He's saved as
  #   a transfer signing linked to this season's Student, which is how the breakdown finds his overall and the
  #   school he left (the overall isn't copied: it's read from this season's StudentSeason, before
  #   progression). Stars and portal rank come from the transfer portal capture by the same id; the NIL is
  #   next season's compensation. The portal capture alone can't do this: it's taken before Signing Day, most
  #   entries show no commitment, and schools there are bare team indexes.
  # - High school signee overalls. A signee isn't on any roster this season, and freshmen don't progress
  #   before their first season, so the overall on next season's roster is the one the signing screen showed.
  #   It fills SignedRecruit#overall only where it's blank, and only when exactly one newcomer on that roster
  #   fits the name (position settles a tie); the rest are listed instead of guessed.
  #
  # One API call per coached school plus one for the capture list, cached like Rosters.
  class SigningDayDetails
    TIERS = Rosters::TIERS

    Transfer = Struct.new(:college_season, :player, :previous, :portal_entry, :status, keyword_init: true)
    Overall = Struct.new(:college_season, :signed_recruit, :player, keyword_init: true)
    Result = Struct.new(:year, :stage, :message, :transfers, :overalls, :unmatched_signees, :already_rated, keyword_init: true) do
      def available? = message.nil?
    end

    def initialize(captures, season:, client: Client.new, colleges: CollegeLookup.new)
      @portal = Array(captures).select { |c| c["dataset"] == "transfer_portal" }.max_by { |c| c["capturedAt"].to_i }
      @season = season
      @client = client
      @colleges = colleges
    end

    def call
      runs = next_season_runs
      return unavailable("Dynasty Rewired has no #{next_year} rosters yet; they appear once the game reaches the next season.") if runs.empty?

      schools = runs.flat_map { |run| run["schools"] }.uniq { |school| school["teamId"] }
      result = Result.new(year: next_year, stage: runs.last.dig("stage", "label"), transfers: [], overalls: [], unmatched_signees: [], already_rated: 0)
      coached_college_seasons.each do |college_season|
        school = schools.find { |s| @colleges.find(s["name"])&.id == college_season.college_id } or next
        players = Array(roster(school["teamId"])["players"])
        add_transfers(result, college_season, players)
        add_overalls(result, college_season, players.reject { |player| this_season_players.key?(player["playerId"].to_s) })
      end
      result
    rescue Client::Error => e
      unavailable(e.message)
    end

    # Saves the new transfers and the overalls; returns how many rows changed.
    def self.commit(result, season)
      return 0 unless result.available?

      week = season.weeks.max_by(&:number)
      new_transfers = result.transfers.select { |row| row.status == :new }
      new_transfers.each do |row|
        previous = row.previous
        SignedRecruit.create!(
          college_season: row.college_season, week: week, transfer: true, student: previous.student,
          first_name: previous.student.first_name, last_name: previous.student.last_name,
          position: Rosters::POSITIONS[row.player["positionCode"].to_i] || previous.position,
          class_year: "TR (#{previous.class_year.to_s[/FR|SO|JR|SR/] || previous.class_year})",
          star_rating: row.portal_entry&.dig("stars").presence_in(1..5), # the portal has 0-star players
          national_rank: row.portal_entry&.dig("nationalRank"),
          position_rank: row.portal_entry&.dig("positionRank"), nil_amount: row.player["nilCompensation"]
        )
      end
      result.overalls.each { |row| row.signed_recruit.update!(overall: row.player["overall"]) }
      new_transfers.size + result.overalls.size
    end

    private

    def unavailable(message)
      Result.new(year: next_year, message: message, transfers: [], overalls: [], unmatched_signees: [], already_rated: 0)
    end

    def next_year = @season.year + 1

    def next_season_runs
      Array(Rails.cache.fetch("dynasty_rewired/rosters/#{next_year}", expires_in: Rosters::ROSTER_CACHE_TTL) { @client.rosters(next_year) }["runs"])
        .select { |run| run["state"] == "complete" }
    rescue Client::Error
      []
    end

    def roster(team_id)
      Rails.cache.fetch("dynasty_rewired/roster/#{next_year}/#{team_id}", expires_in: Rosters::ROSTER_CACHE_TTL) do
        @client.roster(next_year, team_id)
      end
    end

    def coached_college_seasons
      @season.college_seasons.offseason_coached.preload(:college, :signed_recruits).joins(:college).order("colleges.name")
    end

    # dynasty_rewired_player_id => this season's StudentSeason, league-wide.
    def this_season_players
      @this_season_players ||= StudentSeason.joins(:college_season)
                                            .where(college_seasons: { season_id: @season.id })
                                            .where.not(dynasty_rewired_player_id: nil)
                                            .includes(:student, college_season: :college)
                                            .index_by(&:dynasty_rewired_player_id)
    end

    def portal_entries
      @portal_entries ||= Array(@portal&.dig("portal")).index_by { |entry| entry["playerId"].to_s }
    end

    def add_transfers(result, college_season, players)
      saved = college_season.signed_recruits.select(&:transfer)
      players.each do |player|
        previous = this_season_players[player["playerId"].to_s]
        next unless previous && previous.college_season.college_id != college_season.college_id

        already = saved.any? do |recruit|
          recruit.student_id ? recruit.student_id == previous.student_id : normalize(recruit.last_name) == normalize(previous.student.last_name)
        end
        result.transfers << Transfer.new(college_season: college_season, player: player, previous: previous,
                                         portal_entry: portal_entries[player["playerId"].to_s], status: already ? :same : :new)
      end
    end

    def add_overalls(result, college_season, newcomers)
      signees = college_season.signed_recruits.reject(&:transfer)
      result.already_rated += signees.count(&:overall)
      used = Set.new
      signees.reject(&:overall).each do |recruit|
        fits = newcomers.select { |player| !used.include?(player["playerId"]) && same_name?(player, recruit) }
        fits = fits.select { |player| Rosters::POSITIONS[player["positionCode"].to_i] == recruit.position } if fits.many?
        next result.unmatched_signees << [ college_season, recruit ] unless fits.one?

        used << fits.first["playerId"]
        result.overalls << Overall.new(college_season: college_season, signed_recruit: recruit, player: fits.first)
      end
    end

    # Same last name, and the full first name when the signing has one (else its initial).
    def same_name?(player, recruit)
      return false unless normalize(player["lastName"]) == normalize(recruit.last_name)

      first = normalize(recruit.first_name)
      first.blank? || normalize(player["firstName"]) == first || (first.size == 1 && normalize(player["firstName"]).start_with?(first))
    end

    def normalize(text) = RecruitPool.normalize(text)
  end
end
