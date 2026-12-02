# The weekly recap + preview cover (see Cover): the recap's label as the headline and one panel per previewed game,
# with the locked spread and total and each host's pick, all read from the games and their GamePicks.
module Podcast
  class PreviewCover < Cover
    TEMPLATE = File.expand_path("preview_cover.html.erb", __dir__)
    HOST_ORDER = %w[Arlis Ty].freeze

    def initialize(game_ids:, out_path:, recap_label:, preview_label:, opener: false, year: nil)
      super(out_path: out_path)
      @game_ids = game_ids
      @recap_label = recap_label
      @preview_label = preview_label
      @opener = opener
      @year = year
    end

    private

    def eyebrow = "BIG GAME BREAKDOWN"

    def headline = @opener ? "#{@year} SEASON OPENER" : @recap_label.upcase

    def subhead = @opener ? "#{@preview_label.upcase} PREVIEW" : "REACTIONS + #{@preview_label.upcase} PREVIEW"

    def panels
      @panels ||= begin
        games = Game.where(id: @game_ids).includes(:week, :home_college, :away_college).index_by(&:id)
        picks = GamePick.where(game_id: @game_ids).group_by(&:game_id)
        @game_ids.filter_map { |id| games[id] && panel(games[id], picks.fetch(id, [])) }
      end
    end

    def panel(game, picks)
      line = picks.first
      neutral = game.week.post_season || game.bowl_name.present?
      {
        away: ranked_team(game.away_college, game.week),
        home: ranked_team(game.home_college, game.week),
        joiner: neutral ? "vs" : "@",
        label: [ game.bowl_name&.upcase, kickoff(game) ].compact.join("  •  "),
        spread: line && spread_text(game, line.spread_line),
        total: line && format_line(line.total_line),
        picks: picks.sort_by { |pick| HOST_ORDER.index(pick.host) || 99 }.map { |pick| pick_json(pick, game) }
      }
    end

    # The poll entering the game's week.
    def ranked_team(college, week)
      team(college).merge(rank: CollegeWeekRanking.find_by(week_id: week.id, college_id: college.id)&.ranking)
    end

    def kickoff(game)
      return nil unless game.time

      game.time.in_time_zone(PodcastShow::TIME_ZONE).strftime("%a, %b %-d  •  %-l:%M %p ET").upcase
    end

    # `spread_line` is from the home side: negative means home is favored.
    def spread_text(game, spread_line)
      favorite = spread_line.negative? ? game.home_college : game.away_college
      "#{favorite.abbrev.upcase} -#{format_line(spread_line.abs)}"
    end

    def pick_json(pick, game)
      text = if pick.market == "total"
        "#{pick.side.upcase} #{format_line(pick.total_line)}"
      else
        college = pick.side == "home" ? game.home_college : game.away_college
        line = pick.side == "home" ? pick.spread_line : -pick.spread_line
        "#{short_name(college).upcase} #{line.positive? ? '+' : '-'}#{format_line(line.abs)}"
      end
      photo = File.join(HOSTS_DIR, "#{pick.host.downcase}.png")
      { host: pick.host.upcase, text: text, photo: File.exist?(photo) && file_url(photo) }
    end
  end
end
