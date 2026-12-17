module Highlights
  # Checks one clip's voice-over (setup + call) against what the play log says about that clip's play: the quarter, the
  # time left, the down and distance, and where the ball was. Returns problems as sentences the writer can act on
  # ("says 'one minute left' but the clock was 0:26"); anything it doesn't recognise passes. Only the setup describes
  # the moment before the snap, so the time and field position are checked there; down & distance in both.
  class LineCheck
    UNITS = %w[zero one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen
               seventeen eighteen nineteen].freeze
    TENS = { "twenty" => 20, "thirty" => 30, "forty" => 40, "fifty" => 50 }.freeze
    NUMBER = /(?:#{TENS.keys.join('|')})(?:[- ](?:#{UNITS[1..9].join('|')}))?|#{UNITS.reverse.join('|')}|\d{1,2}/
    QUARTERS = { "first" => 1, "second" => 2, "third" => 3, "fourth" => 4 }.freeze
    DOWNS = QUARTERS

    def self.number(text)
      text = text.downcase.strip
      return text.to_i if text.match?(/\A\d+\z/)

      tens, unit = text.split(/[- ]/, 2)
      return UNITS.index(text) if UNITS.include?(text)

      TENS.fetch(tens, 0) + (unit ? UNITS.index(unit).to_i : 0)
    end

    # play: the play-log entry; offense / defense: team names (also matched by any word of them, "Alabama", "Southern")
    def initialize(play, offense:, defense:)
      @play = play
      @offense = offense
      @defense = defense
    end

    def problems(setup, call)
      return [] unless @play

      setup = setup.to_s
      call = call.to_s
      out = []
      out += quarter_problems(setup)
      out += clock_problems(setup)
      out += clock_problems(call, after: true)
      out += field_problems(setup)
      out += down_problems("#{setup} #{call}")
      out += score_problems(setup)
      out += red_zone_problems(setup, call)
      out += repeat_problems(setup, call)
      out += yards_problems(call)
      out += stopped_problems(call)
      out.uniq
    end

    private

    def quarter
      @play["quarter"].to_i
    end

    def clock
      m, s = @play["clock"].to_s.split(":").map(&:to_i)
      m && s ? m * 60 + s : nil
    end

    def quarter_problems(text)
      text.downcase.scan(/\b(?:in|of|to open|to start|into|left in|to go in|early|late|end of) the (first|second|third|fourth)\b(?! (?:and|down|&))|\b(first|second|third|fourth) quarter\b/).filter_map do |a, b|
        said = QUARTERS[a || b]
        "says the #{a || b} quarter, but it was Q#{quarter}" if said != quarter
      end + (text.downcase.match?(/\bthe half\b/) && ![ 2, 4 ].include?(quarter) ? [ "mentions the half, but it was Q#{quarter}" ] : []) +
        (text.downcase.match?(/\bhalftime|before the half|left in the half\b/) && quarter != 2 ? [ "mentions the half, but it was Q#{quarter}" ] : [])
    end

    # In a call (after: true) the play has run some clock, so "a minute left" may be up to 15 s under the snap's clock.
    def clock_problems(text, after: false)
      return [] unless clock

      t = text.downcase
      # what the clock could read when the line is said, and how far off a phrase may be
      now = after ? clock - 8 : clock
      slack = after ? 8 : 0
      out = []
      t.scan(/\b(#{NUMBER}) seconds? (?:left|to go|remaining)/).each do |(n)|
        said = self.class.number(n)
        out << "says '#{n} seconds left', but the clock was #{@play['clock']}" if (said - now).abs > 3 + slack
      end
      t.scan(/\bunder (#{NUMBER}|a) minutes?\b/).each do |(n)|
        said = n == "a" ? 1 : self.class.number(n)
        out << "says 'under #{n} minute(s)', but the clock was #{@play['clock']}" unless now - slack < said * 60 && now + slack >= (said - 1) * 60
      end
      t.scan(/\b(?<!under )(#{NUMBER}|a|one) minutes? (?:left|to go|remaining)/).each do |(n)|
        said = %w[a one].include?(n) ? 1 : self.class.number(n)
        out << "says '#{n} minute(s) left', but the clock was #{@play['clock']}" if (said * 60 - now).abs > 20 + slack
      end
      t.scan(/\b(one|two|three|four|five|six)[- ](#{NUMBER}) (?:left|to go|remaining)/).each do |m, s|
        said = self.class.number(m) * 60 + self.class.number(s)
        out << "says '#{m}-#{s} left', but the clock was #{@play['clock']}" if (said - now).abs > 3 + slack
      end
      out << "says 'final seconds', but the clock was #{@play['clock']}" if t.match?(/\bfinal seconds\b/) && now > 20 + slack
      out
    end

    def field_problems(text)
      ytg = @play["ytg"].to_i
      return [] unless ytg.between?(1, 99)

      t = text.downcase
      out = []
      t.scan(/\b(?:their|its) own (#{NUMBER})(?:[- ]yard[- ]line)?\b/).each do |(n)|
        said = self.class.number(n)
        out << "says 'their own #{n}', but #{@offense} were at #{spot_text(ytg)}" if (said - (100 - ytg)).abs > 1
      end
      { @defense => ytg, @offense => 100 - ytg }.each do |team, expected|
        next if expected > 50

        t.scan(/\b(?:the|at|on) #{Regexp.escape(team.downcase)} (#{NUMBER})\b/).each do |(n)|
          said = self.class.number(n)
          out << "says 'the #{team} #{n}', but the ball was at #{spot_text(ytg)}" if (said - expected).abs > 1
        end
      end
      { @defense => 100 - ytg, @offense => ytg }.each do |team, wrong|
        next if wrong > 50 || wrong == 50

        t.scan(/\b(?:the|at|on) #{Regexp.escape(team.downcase)} (#{NUMBER})\b/).each do |(n)|
          said = self.class.number(n)
          out << "says 'the #{team} #{n}', but the ball was at #{spot_text(ytg)}" if (said - wrong).abs <= 1 && (said - (team == @defense ? ytg : 100 - ytg)).abs > 1
        end
      end
      out << "says midfield, but the ball was at #{spot_text(ytg)}" if t.match?(/\bat midfield\b/) && (ytg - 50).abs > 2
      out
    end

    def down_problems(text)
      down = @play["down"].to_i
      return [] unless down.positive?

      dist = @play["dist"]
      t = text.downcase
      t.scan(/\b(first|second|third|fourth) (?:and|&) (goal|inches|#{NUMBER})\b/).filter_map do |d, n|
        said_down = DOWNS[d]
        said_dist = %w[goal inches].include?(n) ? n : self.class.number(n)
        actual_dist = dist.is_a?(Integer) ? dist : dist.to_s
        next if said_down == down && (said_dist == actual_dist || (said_dist == "inches" && actual_dist == 1))

        "says '#{d} and #{n}', but it was #{down.ordinalize} & #{actual_dist}"
      end
    end

    # The setup is before the snap: any margin or tie it states must match the score then.
    def score_problems(text)
      before = @play["score_before"]
      return [] unless before.is_a?(Array) && before.size == 2

      # "up seven, two-forty-six left" is a clock, not a score of seven to two
      t = text.downcase.gsub(/\b(?:one|two|three|four|five|six)[- ](?:#{NUMBER})\s+(?:left|to go|remaining|to play|on the clock)/, " ")
      margin = (before[0].to_i - before[1].to_i).abs
      out = []
      t.scan(/\b(?:up|leading|ahead|trailing|down|behind) by (#{NUMBER})\b/).each do |(n)|
        out << "says 'by #{n}', but the score was #{before.max}-#{before.min}" if self.class.number(n) != margin
      end
      t.scan(/\b(?:(?:leads?|leading|trails?|trailing|up|down|ahead|behind|score is|it's)\s+(#{NUMBER})[ ,]+(#{NUMBER})|(#{NUMBER}) to (#{NUMBER}))\b/).map(&:compact).each do |x, y|
        said = [ self.class.number(x), self.class.number(y) ].sort
        out << "says '#{x} to #{y}', but the score was #{before.max}-#{before.min}" if said != before.map(&:to_i).sort
      end
      if t.match?(/\b(?:tied|all square|knotted|even)\b/) && margin.positive?
        out << "says it's tied, but the score was #{before.max}-#{before.min}"
      end
      t.scan(/\btied at (#{NUMBER})\b/).each do |(n)|
        out << "says 'tied at #{n}', but the score was #{before.max}-#{before.min}" if margin.zero? && self.class.number(n) != before[0].to_i
      end
      out
    end

    # "red zone" means inside the 20: before the snap in the setup, after the play in the call.
    def red_zone_problems(setup, call)
      ytg = @play["ytg"].to_i
      return [] unless ytg.between?(1, 99)

      out = []
      out << "says red zone, but the ball was at #{spot_text(ytg)}" if setup.downcase.include?("red zone") && ytg > 20
      after = ytg - @play["yards"].to_i
      if call.downcase.include?("red zone") && @play["result"] != "touchdown" && after > 20
        out << "says the red zone, but the play ended around #{spot_text(after.clamp(1, 99))}"
      end
      out
    end

    # The call shouldn't say again the down & distance the setup just gave.
    def repeat_problems(setup, call)
      said = ->(text) { text.downcase.scan(/\b(?:first|second|third|fourth) (?:and|&) (?:goal|inches|#{NUMBER})\b/) }
      (said.(setup) & said.(call)).map { |phrase| "the call repeats '#{phrase}' from the setup; drop it from the call" }
    end

    # "fifty-eight yards" on a 48-yard play. Only lengths said as yards count; a down's distance passes too.
    def yards_problems(call)
      gained = @play["yards"]
      return [] unless gained.is_a?(Integer) && gained.positive? && @play["kind"] == "scrimmage"

      allowed = [ gained, @play["dist"].to_i ]
      call.downcase.scan(/\b(#{NUMBER})(?:[- ]yards?\b|-yarder\b)/).filter_map do |(n)|
        said = self.class.number(n)
        "says '#{n} yards', but the play went #{gained} yards" unless allowed.any? { |ok| (ok - said).abs <= 1 }
      end
    end

    # On a stop (turnover on downs) the offense is the team stopped: "Ole Miss stops them cold" when Ole Miss had the ball.
    def stopped_problems(call)
      return [] unless @play["result"].to_s == "turnover on downs"

      t = call.downcase
      stop = /\A[\s,—–-]*(?:\w+\s+){0,2}?(?:stops?|stopped|stuffs?|stuffed|holds?|held|shuts?|denies|denied)\b/
      name = @offense.to_s.downcase
      return [] if name.empty?

      t.scan(/\b#{Regexp.escape(name)}\b(.{0,40})/).filter_map do |(rest)|
        "says #{@offense} made the stop, but #{@offense} had the ball and was stopped (#{@defense} made the stop)" if rest.match?(stop)
      end
    end

    def spot_text(ytg)
      return "midfield" if ytg == 50

      ytg < 50 ? "the #{@defense} #{ytg}" : "their own #{100 - ytg}"
    end
  end
end
