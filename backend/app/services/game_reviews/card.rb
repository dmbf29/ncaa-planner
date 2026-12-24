# One Game Review card: the Game Preview card's counterpart for a finished game (GameReviews::Report), a portrait PNG in
# the same look, attached to the game's Discord post (Discord::GameVideoPost). Shares the preview's styles, team colors
# and rendering; its own layout is card.html.erb here. Away team on the left, home on the right.
#
# FILE_PREFIX: Discord blurs an image whose file name starts with SPOILER_ until it's clicked. The post hides the score
# the same way, so the card must never go out under another name.
module GameReviews
  class Card < GamePreviews::Card
    TEMPLATE = File.expand_path("card.html.erb", __dir__)
    HEIGHT = 1920 # the least it can be; most games come out taller
    FILE_PREFIX = "SPOILER_".freeze
    CHART = { width: 1024, height: 244, top: 26, bottom: 54, left: 104 }.freeze
    KINDS = { "Touchdown" => "TD", "Field goal" => "FG" }.freeze

    # Draws the game's card into `dir` and returns its path.
    def self.draw(game, dir:)
      FileUtils.mkdir_p(dir)
      path = File.join(dir, "#{FILE_PREFIX}game_review_#{game.id}.png")
      new(report: Report.new(game).as_hash, out_path: path).call
      FileUtils.rm_f(path.sub(/\.png\z/, "_cover.html")) unless ENV["KEEP_CARD_HTML"]
      path
    end

    # GamePreviews::Card's, with this card's own template and least height.
    def html = ERB.new(File.read(TEMPLATE), trim_mode: "-").result(binding)

    private

    def least_height = HEIGHT

    def side_abbrev(side) = style(@r[side])[:abbrev]

    # The lead chart: x along the game clock, y the away team's lead (up) or the home team's (down).
    def chart
      @chart ||= begin
        flow = @r[:flow]
        plot = CHART[:height] - CHART[:top] - CHART[:bottom]
        margins = flow[:scores].map { |entry| entry[:away] - entry[:home] }
        high = [ margins.max, 3 ].max
        low = [ margins.min, -3 ].min
        x = ->(at) { (CHART[:left] + at / flow[:length].to_f * (CHART[:width] - CHART[:left])).round(1) }
        y = ->(margin) { (CHART[:top] + (high - margin) * plot / (high - low).to_f).round(1) }
        ends = flow[:scores].drop(1).pluck(:at) + [ flow[:length] ]
        steps = flow[:scores].each_with_index.map do |entry, index|
          { from: x.(entry[:at]), to: x.(ends[index]), y: y.(margins[index]), margin: margins[index], side: entry[:side],
            leader: margins[index].zero? ? nil : (margins[index].positive? ? :away : :home) }
        end
        { steps: steps, zero: y.(0), x: x, high: high, low: low, peaks: peaks(steps) }
      end
    end

    # The steps worth a number: each side's biggest lead.
    def peaks(steps)
      %i[away home].filter_map { |side| steps.select { |step| step[:leader] == side }.max_by { |step| step[:margin].abs } }
    end

    def quarter_labels
      labels = [ "1ST", "2ND", "3RD", "4TH" ].each_with_index.map { |label, index| [ label, index, index + 1 ] }
      labels << [ "OT", 4, @r[:flow][:length] ] if @r[:flow][:length] > 4
      labels
    end

    def score_label(entry)
      label = KINDS.fetch(entry[:kind], entry[:kind].to_s.upcase)
      entry[:kind] == "Touchdown" && entry[:points] == 8 ? "TD + 2PT" : label
    end

    def drive_text(drive) = drive && "#{drive[:plays]} PLAY#{'S' unless drive[:plays] == 1}, #{drive[:yards]} YDS"

    def score_clock(entry) = entry[:quarter] > 4 ? "OT" : "Q#{entry[:quarter]} #{entry[:clock]}".strip

    def next_text(team)
      return nil unless team[:next_game]

      "#{style(team)[:abbrev]} #{team[:next_game][:at]} #{short_name(team[:next_game][:opponent])}".upcase
    end
  end
end
