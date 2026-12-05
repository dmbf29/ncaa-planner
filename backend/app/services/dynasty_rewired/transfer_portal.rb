module DynastyRewired
  # The transfer portal from the recruiting dataset's `transfer_portal` capture (taken during the offseason
  # recruiting weeks): every player who entered, keyed by the same playerId the roster import saves on each
  # StudentSeason (dynasty_rewired_player_id), so each entry is matched to its player exactly, no names
  # involved. Saving flags those players in_portal, the flag the transfer video used to set. Ratings come from
  # the roster import, and nobody is un-flagged: a player who commits somewhere stays in the capture.
  #
  # The capture is taken after the "players leaving" stage, when coaches have had their chance to talk players
  # out of leaving. So a coached-team player whose uploaded PortalStatus says "transfer" but who isn't in the
  # capture was persuaded to stay: saving moves him to "staying" (the Portal Preview's close calls). Only
  # rows matched to a roster player with a Dynasty Rewired id are touched, and only once a capture exists.
  class TransferPortal
    Result = Struct.new(:stage, :captured_at, :entries, :new, :flagged, :unmatched, :stayed, keyword_init: true)

    def initialize(captures, season:)
      @capture = Array(captures).select { |c| c["dataset"] == "transfer_portal" }.max_by { |c| c["capturedAt"].to_i }
      @season = season
    end

    def call
      entries = Array(@capture&.dig("portal"))
      ids = entries.map { |entry| entry["playerId"].to_s }
      players = StudentSeason.joins(:college_season).where(college_seasons: { season_id: @season.id }, dynasty_rewired_player_id: ids)
                             .includes(:student, college_season: :college).index_by(&:dynasty_rewired_player_id)
      matched = entries.filter_map { |entry| (player = players[entry["playerId"].to_s]) && { entry: entry, student_season: player } }
      flagged, new = matched.partition { |row| row[:student_season].in_portal }
      Result.new(stage: @capture&.dig("stage", "label"), captured_at: @capture&.dig("capturedAt"), entries: entries.size,
                 new: new, flagged: flagged.size, unmatched: ids - players.keys, stayed: stayed(ids))
    end

    def self.commit(result)
      flagged = StudentSeason.where(id: result.new.map { |row| row[:student_season].id }).update_all(in_portal: true, updated_at: Time.current)
      stayed = PortalStatus.where(id: result.stayed.map(&:id), status: "transfer").update_all(status: "staying", updated_at: Time.current)
      flagged + stayed
    end

    private

    def stayed(ids)
      return [] if @capture.nil?

      PortalStatus.joins(:college_season, :student_season)
                  .where(status: "transfer", college_seasons: { season_id: @season.id })
                  .where.not(student_seasons: { dynasty_rewired_player_id: [ nil, *ids ] })
                  .includes({ student_season: :student }, college_season: :college).to_a
    end
  end
end
