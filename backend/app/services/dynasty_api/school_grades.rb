module DynastyApi
  # How each school grades on what a recruit cares most about (his `dealbreaker`), from Dynasty API's recruiting-pitch
  # grades for every school: /school-grades (school categories, plus Conference Prestige by conference),
  # /school-grades/pro-potential (by position group) and /school-grades/playing-style (by archetype). Read live and
  # cached for an hour like the recruit pool; nothing is saved, since most grades move weekly and only the current
  # ones matter.
  #
  # A good grade is a lean, not a lock: in 2029 Wk 4 the schools clearly leading a recruit graded better on his
  # dealbreaker than on their other categories (about 1.2 grade steps for Coach Prestige, 0.6 for Brand Exposure,
  # barely any for Championship Contender), but schools graded D or F on it still had 100+ influence on him.
  #
  # Proximity To Home and Playing Time aren't graded by any of these, nor are ATH recruits for Playing Style and Pro
  # Potential (no position group or archetype prefix yet), so #fit is nil for them.
  class SchoolGrades
    CACHE_TTL = 1.hour
    LETTERS = %w[F D- D D+ C- C C+ B- B B+ A- A A+].freeze
    SCHOOL_CATEGORIES = [ "Brand Exposure", "Championship Contender", "Coach Prestige" ].freeze

    # Recruit position => Pro Potential position group.
    POSITION_GROUPS = {
      "QB" => "QB", "HB" => "RB", "FB" => "RB", "WR" => "WR", "TE" => "TE",
      "LT" => "OL", "LG" => "OL", "C" => "OL", "RG" => "OL", "RT" => "OL",
      "LEDG" => "DL", "REDG" => "DL", "DT" => "DL", "SAM" => "LB", "MIKE" => "LB", "WILL" => "LB",
      "CB" => "DB", "FS" => "DB", "SS" => "DB", "K" => "K", "P" => "P"
    }.freeze

    # Recruit position => the prefix of Playing Style's archetype names ("OLB - Signal Caller" for a SAM).
    ARCHETYPE_PREFIXES = {
      "QB" => "QB", "HB" => "HB", "FB" => "FB", "WR" => "WR", "TE" => "TE", "LT" => "OT", "RT" => "OT",
      "LG" => "G", "RG" => "G", "C" => "C", "LEDG" => "EDGE", "REDG" => "EDGE", "DT" => "DT",
      "SAM" => "OLB", "WILL" => "OLB", "MIKE" => "MIKE", "CB" => "CB", "FS" => "S", "SS" => "S", "K" => "KP", "P" => "KP"
    }.freeze

    def initialize(season, client: Client.new, colleges: DynastyRewired::CollegeLookup.new)
      @season = season
      @client = client
      @colleges = colleges
    end

    # The school's grade on the recruit's dealbreaker: { letter: "B+", basis: "what was graded" }, or nil when that
    # isn't graded. `school` is our college name (or the API's for a school we don't have).
    def fit(recruit, school)
      grades = cached
      case (dealbreaker = recruit[:dealbreaker])
      when *SCHOOL_CATEGORIES
        letter = grades[:schools].dig(school, dealbreaker)
        letter && { letter: letter, basis: dealbreaker }
      when "Conference Prestige"
        conference = grades[:conferences][school]
        letter = conference && grades[:conference_grades][conference]
        letter && { letter: letter, basis: "Conference Prestige" }
      when "Pro Potential"
        group = POSITION_GROUPS[recruit[:position]]
        letter = group && grades[:pro].dig(group, school)
        letter && { letter: letter, basis: "#{group} draft picks" }
      when "Playing Style"
        style = grades[:style]["#{ARCHETYPE_PREFIXES[recruit[:position]]} - #{recruit[:archetype]}"]
        letter = style && style[:grades][school]
        letter && { letter: letter, basis: style[:stat] }
      end
    end

    private

    def cache_key
      "dynasty_api/school_grades/v1/#{@season.year}"
    end

    def cached
      @cached ||= Rails.cache.fetch(cache_key, expires_in: CACHE_TTL, race_condition_ttl: 30.seconds) { load }
    end

    def load
      by_name = ->(rows) { rows.to_h { |row| [ name_for(row["name"]), row["letter"] ] } }
      grades = @client.school_grades["data"]
      conference_row = grades.find { |grade| grade["grade"] == "Conference Prestige" }
      {
        schools: grades.excluding(conference_row).each_with_object({}) do |grade, schools|
          grade["rows"].each { |row| (schools[name_for(row["name"])] ||= {})[grade["grade"]] = row["letter"] }
        end,
        conference_grades: Array(conference_row&.dig("rows")).to_h { |row| [ row["name"], row["letter"] ] },
        # Standings name divisions ("SEC (East)"); the grades name the conference.
        conferences: @client.standings["data"].to_h { |team| [ name_for(team["name"]), team["conference"].to_s.sub(/ \((East|West)\)\z/, "") ] },
        pro: @client.pro_potential_grades["data"].to_h { |group| [ group["position_group"], by_name.call(group["rows"]) ] },
        style: @client.playing_style_grades["data"].each_with_object({}) do |ranking, styles|
          ranking["archetypes"].each { |archetype| styles[archetype] = { stat: ranking["stat"], grades: by_name.call(ranking["rows"]) } }
        end
      }
    end

    def name_for(api_name)
      @colleges.find(api_name)&.name || api_name
    end
  end
end
