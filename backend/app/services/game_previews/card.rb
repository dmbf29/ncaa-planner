# One Game Preview card: a portrait (phone-shaped) TV scouting graphic of a game, from GamePreviews::Report, laid out
# in card.html.erb and screenshotted with headless Chrome the same way as the podcast covers (Podcast::Cover gives the
# team colors, the cached logos and the screenshot). Away team on the left, home on the right, all the way down.
#
# Like the covers, each render also writes <card>_cover.html next to the PNG, to open in a browser when tweaking.
module GamePreviews
  class Card < Podcast::Cover
    WIDTH = 1080
    HEIGHT = 2340 # the usual height (a phone screen); a card with more to show comes out taller
    TEMPLATE = File.expand_path("card.html.erb", __dir__)
    PANEL = "#101C38"

    def initialize(report:, out_path:)
      super(out_path: out_path)
      @r = report
    end

    # Renders at the usual phone height, or taller when this game's content needs it (so nothing is ever cut off):
    # a first headless pass reads the content height the template's script measures.
    def call
      html_path = @out_path.sub(/\.png\z/, "_cover.html")
      File.write(html_path, html)
      @height = [ least_height, content_height(html_path) ].max
      screenshot(html_path)
      @out_path
    end

    # The whole page comes from the card's own template (no shared cover frame).
    def html
      ERB.new(File.read(TEMPLATE), trim_mode: "-").result(binding)
    end

    private

    # The styles and the fit-the-text script, shared with the Game Review card (GameReviews::Card). They get an output
    # buffer of their own: with the default one, a partial would wipe the page rendered so far.
    def partial(file, template_binding)
      ERB.new(File.read(File.expand_path(file, __dir__)), trim_mode: "-", eoutvar: "@partial_out").result(template_binding)
    end

    def least_height = HEIGHT

    def window_size = "#{WIDTH},#{@height || least_height}"

    def content_height(html_path)
      dom, _err, status = Open3.capture3(CHROME, "--headless=new", "--disable-gpu", "--allow-file-access-from-files",
                                         "--window-size=#{WIDTH},#{least_height}", "--virtual-time-budget=3000", "--dump-dom", "file://#{html_path}")
      status.success? ? dom[/data-content-height="(\d+)"/, 1].to_i : 0
    end

    def sides = [ @r[:away], @r[:home] ]

    def style(side)
      @styles ||= {}
      @styles[side[:side]] ||= begin
        base = team(side[:college])
        base.merge(accent: accent(base[:primary], base[:secondary]))
      end
    end

    # The team color that shows up on the dark panels: its primary unless that is too dark (navy, black), then the
    # secondary, then a lightened primary.
    def accent(primary, secondary)
      return primary if contrast(primary, PANEL) >= 2.4
      return secondary if contrast(secondary, PANEL) >= 2.4 && secondary.upcase != "#FFFFFF"

      lighten(primary, 0.45)
    end

    def lighten(hex, amount)
      "#" + hex.delete("#").scan(/../).map { |c| format("%02X", (c.to_i(16) + (255 - c.to_i(16)) * amount).round) }.join
    end

    def record_text(record) = record ? "#{record[:wins]}-#{record[:losses]}" : "0-0"

    def conference_short(name)
      name.to_s.sub(/\A(Conference USA)\z/, "C-USA").upcase
    end

    def kickoff_text
      return nil unless @r[:kickoff]

      @r[:kickoff].strftime("%a %b %-d · %-l:%M %p ET").upcase
    end

    def favorite_abbrev
      line = @r[:line] or return nil
      style(@r[line[:favorite_side]])[:abbrev]
    end

    def win_probability(side)
      probability = @r.dig(:line, :home_win_probability) or return nil
      ((side[:side] == :home ? probability : 1 - probability) * 100).round
    end

    def pct(share) = share && "#{(share * 100).round}%"

    # Rank text with a medal tint: top 25 nationally is gold, bottom 25 is red.
    def rank_class(row, teams)
      return "" unless row && row[:rank]
      return "good" if row[:rank] <= Report::STANDOUT_RANK
      return "bad" if row[:rank] > teams - Report::STANDOUT_RANK

      ""
    end

    def ordinal(number)
      suffix = (11..13).cover?(number % 100) ? "th" : { 1 => "st", 2 => "nd", 3 => "rd" }.fetch(number % 10, "th")
      "#{number}#{suffix}"
    end

    # Which side of a tape row is better: :away, :home, or nil for a tie (or a side without the stat).
    def better(key)
      a = @r.dig(:away, :stats, :rows, key)
      b = @r.dig(:home, :stats, :rows, key)
      return nil unless a && b && a[:value] != b[:value]

      better_away = a[:direction] == :desc ? a[:value] > b[:value] : a[:value] < b[:value]
      better_away ? :away : :home
    end

    TAPE_ROWS = %i[points points_allowed yards_per_play passing rushing passing_allowed rushing_allowed third_down red_zone turnover_margin].freeze

    def tape_rows
      TAPE_ROWS.filter_map do |key|
        label = (@r.dig(:away, :stats, :rows, key) || @r.dig(:home, :stats, :rows, key))&.dig(:label)
        label && [ key, label ]
      end
    end

    def tape_teams = [ @r.dig(:away, :stats, :teams), @r.dig(:home, :stats, :teams) ].compact.max || 0

    def series_text
      series = @r[:series] or return nil
      return "FIRST MEETING" if series[:first_meeting]

      wins = series[:wins] || {}
      leader, count = wins.max_by { |_name, w| w }
      trailer = wins.except(leader).values.first.to_i
      lead = count == trailer ? "SERIES TIED #{count}-#{trailer}" : "#{leader.upcase} LEADS #{count}-#{trailer}"
      "#{lead} · LAST: #{series[:last].upcase}"
    end

    def position_label(position)
      { "LEDG" => "EDGE", "REDG" => "EDGE", "HB" => "RB", "SAM" => "LB", "MIKE" => "LB", "WILL" => "LB" }.fetch(position, position)
    end

    def rating_class(value)
      return "elite" if value.to_i >= 90
      return "low" if value.to_i < 70

      ""
    end

    # Only the traits worth calling out (Normal is most of the roster).
    def dev_label(trait)
      trait.present? && !trait.to_s.casecmp?("normal") ? trait.to_s.upcase : nil
    end

    def edge_text(edge)
      edge[:label].to_s.gsub(/\bthe /, "").upcase
    end

    # "(6-2, was #1)": the opponent's record now, and its rank when they played if that has changed since.
    def resume_note(entry)
      was = entry[:opponent_rank_then] ? "was ##{entry[:opponent_rank_then]}" : "was unranked"
      was = nil if entry[:opponent_rank_then] == entry[:opponent_rank]
      note = [ entry[:opponent_record], was ].compact.join(", ")
      note.empty? ? nil : "(#{note})"
    end

    def resume_text(entry)
      rank = entry[:opponent_rank] ? "##{entry[:opponent_rank]} " : ""
      "#{entry[:score]} #{entry[:at]} #{rank}#{entry[:opponent]}"
    end
  end
end
