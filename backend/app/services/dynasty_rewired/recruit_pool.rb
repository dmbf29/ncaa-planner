module DynastyRewired
  # The season's recruit pool (Dynasty Rewired's `all_recruits` capture, about 4,100 recruits taken once a
  # season) for the public Recruits page and for filling in a signed recruit's details. It isn't saved: the parsed pool is
  # cached for an hour (per server), so a page load doesn't re-download ~1 MB or spend API calls.
  #
  # Each recruit's current recruiting stage comes from the `recruit_status` capture (read weekly through
  # National Signing Day), cached with the pool (#statuses). A committed or signed recruit carries the school,
  # a signed one only since November 27, 2026; RecruitSignings saves the signings, and a signing can also be
  # recorded by hand here (see #match and Api::V1::RecruitPoolsController). A recruit's API position is often
  # "ATH" (undecided); the coach places them after they sign.
  class RecruitPool
    CACHE_TTL = 1.hour # the status moves every week the league advances
    # EA stage 0 is "Top 10": a list of schools the recruit prefers, but nothing is locked and anyone can sign
    # them, so it's shown as Open. Top 5, Top 3 and Battle shut out schools not on the list.
    STAGE_LABELS = { 0 => "Open", 1 => "Top 5", 2 => "Top 3", 3 => "Battle", 4 => "Soft commit", 5 => "Hard commit", 6 => "Signed" }.freeze
    SIGNED_STAGE = 6

    def initialize(season, client: Client.new)
      @season = season
      @client = client
    end

    def all
      cached[:recruits]
    end

    # rank => { stage:, label:, school: (the API's name), committed_since: }, from the latest status capture; a
    # recruit it doesn't list (or a season without one) is missing.
    def statuses
      cached[:statuses]
    end

    def refresh
      Rails.cache.delete(cache_key)
      all
    end

    def find(rank)
      all.find { |recruit| recruit[:rank] == rank.to_i }
    end

    # The one recruit a signing-screen row ("G. Cushenberry", state, national rank) refers to, or nil when
    # none or more than one fits. The national rank, when the row has it, settles same-name recruits.
    def match(first_initial:, last_name:, state: nil, national_rank: nil)
      last = self.class.normalize(last_name)
      initial = first_initial.to_s.strip[0].to_s.downcase
      return if last.blank?

      fits = all.select { |r| self.class.normalize(r[:last_name]) == last && (initial.blank? || r[:first_name].to_s.downcase.start_with?(initial)) }
      fits = fits.select { |r| r[:rank] == national_rank.to_i } if fits.many? && national_rank.present?
      fits = fits.select { |r| r[:state] == state } if fits.many? && state.present?
      fits.first if fits.one?
    end

    def self.normalize(text)
      text.to_s.unicode_normalize(:nfkd).downcase.gsub(/[^a-z ]/, "").squeeze(" ").strip
    end

    # A pool recruit as a RecruitmentTrail::CommitService row (a high school signee).
    def self.signing_row(recruit)
      {
        first_name: recruit[:first_name], last_name: recruit[:last_name], position: recruit[:position], state: recruit[:state],
        star_rating: recruit[:stars], national_rank: recruit[:rank], position_rank: recruit[:position_rank],
        state_rank: recruit[:state_rank], transfer: false, dynasty_api_prospect_key: recruit[:prospect_key]
      }
    end

    # The pool from a recruiting response (the latest `all_recruits` capture in it).
    def self.parse(captures)
      capture = Array(captures).select { |c| c["dataset"] == "all_recruits" }.max_by { |c| c["capturedAt"].to_i }
      Array(capture&.dig("recruits")).map do |recruit|
        first, last = Student.split_full_name(recruit["name"])
        {
          rank: recruit["rank"], name: recruit["name"], first_name: first, last_name: last, search_name: normalize(recruit["name"]),
          stars: recruit["stars"], position: recruit["position"], state: recruit["state"], hometown: recruit["hometown"],
          height_inches: recruit["height"], weight_lbs: recruit["weight"], state_rank: recruit["stateRank"],
          position_rank: recruit["positionRank"], pipeline: recruit["pipeline"], archetype: recruit["archetype"],
          # Only Dynasty API has these: its recruit id, HS or JUCO ("HS", "JC (SO)", "JC (JR)"), the one thing the
          # recruit cares most about, his NIL ask, and his top 5 schools by influence
          # ([{ team_id:, name:, influence:, influence_this_week: }], the API's school names).
          prospect_key: recruit["prospectKey"], class_year: recruit["class"], dealbreaker: recruit["dealbreaker"],
          desired_nil: recruit["desiredNil"],
          top_schools: Array(recruit["topSchools"]).map do |school|
            { team_id: school["team_id"], name: school["name"], influence: school["influence"], influence_this_week: school["influence_this_week"] }
          end
        }
      end
    end

    # The latest `recruit_status` capture's entries by national rank.
    def self.parse_statuses(captures)
      capture = Array(captures).select { |c| c["dataset"] == "recruit_status" }.max_by { |c| c["capturedAt"].to_i }
      Array(capture&.dig("status")).to_h do |entry|
        stage = entry["stage"]
        [ entry["recruitId"].to_s.delete_prefix("rank:").to_i,
          { stage: stage, label: STAGE_LABELS[stage], school: entry.dig("school", "name"), committed_since: entry["committedSince"] } ]
      end
    end

    private

    def cache_key
      "dynasty_rewired/recruit_pool/v3/#{@season.year}"
    end

    def cached
      Rails.cache.fetch(cache_key, expires_in: CACHE_TTL, race_condition_ttl: 30.seconds) { load }
    end

    def load
      captures = @client.recruiting(@season.year)
      { recruits: self.class.parse(captures), statuses: self.class.parse_statuses(captures) }
    end
  end
end
