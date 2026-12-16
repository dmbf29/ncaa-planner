module DynastyApi
  # The transfer portal from Dynasty API's recruits list (`type=transfers`, read during the offseason recruiting weeks):
  # every player who entered, as DynastyRewired::TransferPortal's Result, so its commit and the sync preview are shared.
  # A portal entry carries the school the player left and his name, not his roster key, so he's matched to exactly one
  # player of that name on that school's roster this season; anyone else is listed as unmatched.
  #
  # Like Dynasty Rewired's capture, the list is read after the "players leaving" stage, so a coached-team player whose
  # uploaded PortalStatus says "transfer" but who isn't in it was persuaded to stay. That's only decided once the list
  # has entries (in season it's empty, and nobody is moved).
  class TransferPortal
    Result = DynastyRewired::TransferPortal::Result

    # Every entry matched to a roster player ({ entry:, student_season: }), flagged already or not; set by #call.
    attr_reader :matched

    def initialize(transfers, season:, colleges: DynastyRewired::CollegeLookup.new)
      @transfers = transfers
      @season = season
      @colleges = colleges
    end

    def call
      entries = Array(@transfers&.dig("data"))
      matched, unmatched = [], []
      entries.each do |entry|
        player = find_player(entry)
        next unmatched << "#{entry['first_name']} #{entry['last_name']} (#{entry['transfer_from']})" unless player

        matched << { entry: { "stars" => entry["stars"], "nationalRank" => entry["national_rank"], "positionRank" => entry["position_rank"] },
                     student_season: player }
      end
      @matched = matched
      flagged, new = matched.partition { |row| row[:student_season].in_portal }
      Result.new(stage: @transfers&.dig("period", "season_text"), captured_at: @transfers&.dig("period", "last_seen_at"),
                 entries: entries.size, new: new, flagged: flagged.size, unmatched: unmatched,
                 stayed: entries.any? ? stayed(matched.map { |row| row[:student_season].id }) : [])
    end

    private

    def find_player(entry)
      college = @colleges.find(entry["transfer_from"]) or return
      name = DynastyRewired::BoxScoreMapper.normalize("#{entry['first_name']} #{entry['last_name']}")
      fits = (roster_by_college[college.id] || []).select { |ss| DynastyRewired::BoxScoreMapper.normalize(ss.student.name) == name }
      fits = fits.select { |ss| ss.position == entry["position"] } if fits.many?
      fits.first if fits.one?
    end

    def roster_by_college
      @roster_by_college ||= StudentSeason.joins(:college_season).where(college_seasons: { season_id: @season.id })
                                          .includes(:student, :college_season).group_by { |ss| ss.college_season.college_id }
    end

    def stayed(entered_ids)
      PortalStatus.joins(:college_season)
                  .where(status: "transfer", college_seasons: { season_id: @season.id })
                  .where.not(student_season_id: entered_ids)
                  .includes({ student_season: :student }, college_season: :college).to_a
    end
  end
end
