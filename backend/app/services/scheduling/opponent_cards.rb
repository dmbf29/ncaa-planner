module Scheduling
  # Turns the team cards read from an opponent-picker recording (tools/capture/read_card_video.py) into colleges.
  # The card prints the school name in capitals ("FLORIDA INTERNATIONAL"), which matches the colleges' names
  # case-insensitively. A ranked team's rank digit is sometimes glued to the front of the name as a stray letter
  # ("SINDIANA"), so a name that matches nothing is retried without its first character and flagged rank-unread. The
  # team is still ranked then; only the number is unknown.
  # A name that still matches nothing is likely a one- or two-letter misread ("VAB" for UAB): it goes to the one college
  # whose name is that close and whose imported ratings equal the card's OVR/OFF/DEF. Without a ratings match only a
  # long name (6+ letters) with a single close candidate is accepted, since short names and abbrevs sit close together.
  # See #without_city for a name that came back joined to the city line.
  class OpponentCards
    include CollegeMatching

    def initialize(season)
      @season = season
    end

    def call(raw_cards)
      cards = Array(raw_cards).map { |raw| match(raw) }
      { cards: cards, colleges: colleges_json, unmatched: cards.count { |card| card[:college_id].nil? } }
    end

    private

    # With logos, for the commissioner's review grid.
    def colleges
      @colleges ||= College.with_attached_logo.order(:name).to_a
    end

    def colleges_json
      colleges.map { |college| CollegeJson.call(college) }
    end

    def near_match(name, raw)
      name = name.strip.downcase
      return nil if name.length < 3

      limit = name.length <= 5 ? 1 : 2
      candidates = colleges_by_downcased_name.select { |key, _college| DidYouMean::Levenshtein.distance(name, key) <= limit }.values.uniq
      return nil if candidates.empty?

      ratings = [ raw["overall"], raw["offense"], raw["defense"] ]
      rated = ratings.all?(&:present?) ? candidates.select { |college| season_ratings[college.id] == ratings } : []
      return rated.first if rated.one?

      candidates.first if rated.empty? && candidates.one? && name.length >= 6
    end

    # Mid-animation, Vision can join the name to the city line under it ("NOTRE DAME SOUTH BEND, INDIANA"). Only then (a
    # comma is the city's) are words dropped from the end until a college matches, so "TEXAS STATE" never becomes Texas.
    def without_city(name)
      return nil unless name.include?(",")

      words = name.split
      (words.size - 1).downto(1).each do |count|
        college = resolve_college(words.first(count).join(" ").delete_suffix(","))
        return college if college
      end
      nil
    end

    def season_ratings
      @season_ratings ||= @season.college_seasons.pluck(:college_id, :overall, :offense, :defense).to_h { |id, *values| [ id, values ] }
    end

    def match(raw)
      name = raw["name"].to_s
      college = resolve_college(name)
      rank_unread = raw["rank_unread"]
      if college.nil? && name.length > 3
        college = resolve_college(name[1..])
        rank_unread ||= college.present?
      end
      college ||= resolve_college_misread(name)
      college ||= without_city(name)
      college ||= near_match(name, raw)

      {
        college_id: college&.id, raw_name: name, rank: raw["rank"], rank_unread: rank_unread && raw["rank"].nil?,
        overall: raw["overall"], offense: raw["offense"], defense: raw["defense"], prestige: raw["prestige"]
      }
    end
  end
end
