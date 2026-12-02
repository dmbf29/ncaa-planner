# Cover for the national championship episode (see Cover): just the champion, in its own colors, under
# "NATIONAL CHAMPIONS". No game panels or picks.
module Podcast
  class ChampionshipCover < Cover
    TEMPLATE = File.expand_path("championship_cover.html.erb", __dir__)

    def initialize(champion:, year:, out_path:)
      super(out_path: out_path)
      @champion = champion
      @year = year
    end

    private

    def eyebrow = "#{@year} COLLEGE FOOTBALL PLAYOFF"

    def headline = "NATIONAL CHAMPIONSHIP"

    def subhead = "SEASON FINALE"

    def champion
      @champion_team ||= begin
        college = College.find_by(name: @champion) or raise "No college named #{@champion.inspect}"
        team(college)
      end
    end

    # Confetti pieces, laid out the same way every render.
    def confetti
      random = Random.new(@year.to_i)
      colors = [ champion[:secondary], "#FFB547", "#F7F5F0", champion[:secondary], "#F26B1D" ]
      pieces = []
      while pieces.size < 90
        left, top = random.rand(100), random.rand(100)
        next if left.between?(18, 82) && top.between?(8, 92) # keep the middle clear for the crest and the name

        pieces << { left: left, top: top, rotate: random.rand(360), width: 8 + random.rand(10), height: 16 + random.rand(18),
                    color: colors[random.rand(colors.size)], opacity: (0.55 + random.rand * 0.45).round(2) }
      end
      pieces
    end
  end
end
