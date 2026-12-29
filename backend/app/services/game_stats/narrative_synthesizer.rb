module GameStats
  # Text-only pass over already-extracted stats to synthesize the game's
  # narrative summary and offense/defense player-of-the-game picks. Runs
  # after BoxScoreExtractor / PlayerCategoryExtractor, not against the
  # images themselves. Runs on Claude Code on this Mac, the API on a deployed server (Podcast::Llm).
  #
  # Env: NARRATIVE_CLAUDE_MODEL (Claude Code's model). Opus by default: on the same games Sonnet miscounted turnovers and
  # ran separate plays together once it was asked for a full story.
  class NarrativeSynthesizer
    MODEL = "claude-opus-5-6".freeze

    SYSTEM_PROMPT = <<~PROMPT.freeze
      You are the college football beat writer whose game story runs the morning after. You write from the box score,
      the scoring log and the drive chart, and readers come to you for the story of the game, not a list of its numbers.
      A podcast's writers also build their review of the game from your story, so it has to hold everything worth telling.

      How you write the story:
      - Open on what made this game this game: the comeback, the collapse, the upset, the one play or stretch it turned
        on. The first sentence is also printed alone as the game's headline line, so it must work by itself, name the
        winner and stay under 30 words.
      - Then tell it in order, with cause and effect: what a turnover, a stop or a long drive led to. Slow down on the
        sequence that decided the game and give its details (down and distance, how far the drive went, how little time
        separated two scores). Cover every score and every turning point, near misses included (a failed fourth down, a
        drive that died in the red zone).
      - Take the length the game deserves: a wild one runs long, a dull one is short. Never pad.
      - Name the players who made the difference, and say what they did.
      - Use a number only when it carries the story. Never string team totals together.
      - Vary the sentences, use strong plain verbs, and let the tone fit the game: a rout reads differently from a
        last-minute win. End on what settled it or on a telling detail, not on a summary.
      - No clichés ("when the dust settled", "proved to be the difference", "a tale of two halves").

      Everything you state must be in the data or follow directly from it. The drama comes from choosing and ordering
      real events: never invent crowd, weather, time of day, quotes, emotions, motives, or how a play looked.
    PROMPT

    # `neutral_site: true` (bowls, conference title games, CFP rounds after the first) drops the home/away labels, so
    # the recap doesn't call a bowl win a "road win".
    def initialize(home_college:, away_college:, neutral_site: false)
      @home_college = home_college
      @away_college = away_college
      @neutral_site = neutral_site
    end

    def call(college_stats:, player_stats:, additional_context: nil, scoring_summary: nil)
      raw = chat.ask(prompt(college_stats, player_stats, additional_context, scoring_summary)).content
      offense_ids = ids_for(player_stats) { |row| row[:category].to_s != "defense" }
      defense_ids = ids_for(player_stats) { |row| row[:category].to_s == "defense" }

      {
        narrative_summary: raw["narrative_summary"],
        offense_player_of_game_id: valid_id(raw["offense_player_of_game_student_season_id"], offense_ids),
        offense_player_stat_line: raw["offense_player_stat_line"],
        defense_player_of_game_id: valid_id(raw["defense_player_of_game_student_season_id"], defense_ids),
        defense_player_stat_line: raw["defense_player_stat_line"]
      }
    end

    private

    # The model has picked a QB as defensive player of the game (right name in
    # the stat line, wrong id), so each pick must come from a stat row of the
    # matching side — offense = passing/rushing/receiving, defense = defense.
    def ids_for(player_stats, &block)
      player_stats.select(&block).filter_map { |row| row[:student_season_id] }.to_set
    end

    def valid_id(id, valid_ids)
      id if id && valid_ids.include?(id)
    end

    def chat
      model = ENV.fetch("NARRATIVE_CLAUDE_MODEL", MODEL) unless Podcast::Llm.api?
      Podcast::Llm.chat(model).with_instructions(SYSTEM_PROMPT).with_schema(schema)
    end

    def schema
      RubyLLM::Schema.create do
        string :narrative_summary,
               description: "The full game story, as long as the game deserves, in plain paragraphs without headings. Ground every claim " \
                            "in the scoring log, drive chart and stats given below; don't invent plays that aren't in the data."
        integer :offense_player_of_game_student_season_id, required: false,
                description: "student_season_id of the best offensive performer, from either team. " \
                             "Only set this if that player has a student_season_id in the data given below."
        string :offense_player_stat_line, required: false,
               description: "Short human-readable stat line without the player's name, e.g. '18 carries, 142 yards, 2 TD'"
        integer :defense_player_of_game_student_season_id, required: false,
                description: "student_season_id of the best defensive performer, from either team. " \
                             "Only set this if that player has a student_season_id in the data given below."
        string :defense_player_stat_line, required: false,
               description: "Short human-readable stat line without the player's name, e.g. '9 tackles, 1 INT'"
      end
    end

    def prompt(college_stats, player_stats, additional_context = nil, scoring_summary = nil)
      progression = scoring_progression(college_stats)
      drives = GameScoring::DriveChart.new(scoring_summary, college_stats, player_stats).text if scoring_summary

      <<~PROMPT
        #{matchup_line}

        #{progression}
        #{scoring_plays_section(scoring_summary)}#{"#{drives}\n\n" if drives}Team totals:
        #{college_stats.map { |row| team_line(row) }.join("\n")}

        Player stat lines:
        #{player_stats.map { |row| player_line(row) }.join("\n")}

        #{context_section(additional_context)}Pick the offense and defense players of the game from either team. If the standout player has no
        student_season_id listed above, you may still mention them by name in the narrative summary, but
        leave the corresponding *_student_season_id field unset rather than guessing an id.
        #{drives ? drive_rules : NO_DRIVES} A lead is the margin written next to the running score — use it as is.
        Do not describe any quarter or half as "scoreless" or a team as "shut out" over a span unless the
        running score line above shows no change for that team across that exact span — check it, don't
        infer it from the final margin.
      PROMPT
    end

    NO_DRIVES = 'There is no drive or possession data: never count possessions or drives ("four straight possessions", ' \
                '"every drive of the second half").'

    # The drive chart says who had the ball, from where, for how many snaps and how it ended — not who carried, threw or
    # caught anything, or whether a play was a run or a pass.
    def drive_rules
      <<~RULES.squish
        Use the drive chart for the game's flow: long drives, quick stops, field position, fourth-down decisions, how
        each half ended. Count drives only from the chart. It doesn't say who ran, threw or caught anything, or whether
        a play was a run or a pass: don't attach a player or a play type to a drive or a notable play unless the player
        stat lines leave no other possibility (say, a 76-yard touchdown and the only 76-yard long in the stat lines).
        An ending marked "?" couldn't be confirmed against the box score: don't state it as fact.
      RULES
    end

    def matchup_line
      return "#{@home_college.name} vs #{@away_college.name} (neutral site: neither team is home or away)" if @neutral_site

      "#{@home_college.name} (home) vs #{@away_college.name} (away)"
    end

    # Overtime only when someone scored in it: imported box scores carry a 0 for every game, which the model read as
    # the game going to overtime.
    def overtime?(fields) = fields[:points_in_overtime].to_i.positive?

    # The box score gives red-zone TDs, FGs and the success rate but not the trips, so work them out (5 TD at 83% =
    # 6 trips) instead of letting the model assume every trip scored.
    def red_zone_trips(fields)
      percentage = fields[:red_zone_success_percentage].to_f
      return nil unless percentage.positive?

      ((fields[:red_zone_tds].to_i + fields[:red_zone_field_goals].to_i) * 100 / percentage).round
    end

    # Who scored and who gave the ball away, when, read off the broadcast scoreboard from the stream recording
    # (GameScoring). Clock times are approximate; the plays only say touchdown / field goal / safety, and a turnover is
    # an interception or a lost fumble (the team totals say how many of each) — not how it happened.
    def scoring_plays_section(scoring_summary)
      return "" if scoring_summary.blank? || scoring_summary["plays"].blank?

      turnovers = scoring_summary["turnovers"].present?
      <<~SECTION
        Game events in order (from the game broadcast; clock times are approximate; it says who scored#{" or gave the ball away" if turnovers}
        and the kind of #{turnovers ? "event" : "score"}, not how it happened — don't invent the play behind a score#{" or a turnover" if turnovers}.
        #{"An event that only says turnover is an interception or a lost fumble; the team totals below say how many of each. A fumble marked recovered did not change possession." if turnovers}
        #{"A team that \"comes up empty\" on 4th down was stopped, or missed a kick, or punted: the broadcast can't tell, so don't say which." if scoring_summary["key_plays"].to_a.any? { |play| play["text"].include?("comes up empty") }}
        #{GameScoring::Formatter.text(scoring_summary)}

      SECTION
    end

    # The coach's own eyewitness notes (last-play finishes, walk-off kicks, etc.)
    # that a box score can't show. Treated as true, but only as an addition to the stats-driven recap.
    def context_section(additional_context)
      return "" unless present?(additional_context)

      <<~SECTION
        Coach's eyewitness notes (things the box score can't show):
        #{additional_context.to_s.strip}

        These notes are supplemental, not the whole story. Still write the full recap described above —
        the game's flow, turning points, standout stats and the final margin, grounded in the data — and
        weave these notes in where they fit (e.g. how the game ended) as true facts. Don't just restate
        or polish the notes.
      SECTION
    end

    # Per-quarter point totals are correct in the data but the model has
    # repeatedly failed to *sum* them correctly on its own (e.g. calling a
    # half "scoreless" when a team scored in Q1) — so we do the addition
    # ourselves and hand over an unambiguous running score instead of
    # trusting the model to add four numbers per team.
    def scoring_progression(college_stats)
      quarter_keys = [ :points_in_quarter_1, :points_in_quarter_2, :points_in_quarter_3, :points_in_quarter_4 ]
      teams = college_stats.filter_map do |row|
        f = row[:fields]
        next unless quarter_keys.any? { |key| present?(f[key]) }

        quarters = quarter_keys.map { |key| f[key].to_i }
        { team: row[:team], quarters: quarters, overtime: f[:points_in_overtime].to_i }
      end
      return "" if teams.size < 2

      teams.each { |t| t[:quarters] << t[:overtime] } if teams.any? { |t| t[:overtime].positive? }

      labels = [ "after Q1", "after Q2 (halftime)", "after Q3", "after Q4" ]
      running = Hash.new(0)
      lines = (0...teams.map { |t| t[:quarters].size }.max).map do |i|
        scores = teams.map { |t| "#{t[:team]} #{running[t[:team]] += t[:quarters][i].to_i}" }.join(" - ")
        "#{labels[i] || "after OT"}: #{scores} (#{lead_text(teams, running)})"
      end

      "Running score by quarter:\n#{lines.join("\n")}\n"
    end

    # Emit as much of the team's box score as we actually have — the
    # narrative pass gets no images and no play-by-play, so this line is
    # the model's only source of substance. Quarter-by-quarter scoring in
    # particular is what lets it write an honest "turning point" / "pulled
    # away late" sentence instead of guessing from total yards. Blank
    # fields are dropped so a partial extraction doesn't emit "/ yds".
    def team_line(row)
      f = row[:fields]
      parts = []

      if present?(f[:final_score])
        quarters = [ :points_in_quarter_1, :points_in_quarter_2, :points_in_quarter_3, :points_in_quarter_4 ]
                     .map { |key| f[key] }
        quarters << f[:points_in_overtime] if overtime?(f)
        by_quarter = " (by quarter: #{quarters.map { |q| q || 0 }.join('-')})" if quarters.any? { |q| present?(q) }
        parts << "final #{f[:final_score]}#{by_quarter}"
      end

      # Total offense, not total_yards (which adds kick and punt returns and made recaps overstate a team's yardage).
      offense = present?(f[:total_offense]) ? f[:total_offense] : f[:total_yards]
      if present?(offense)
        yardage = "#{offense} yards of total offense"
        yardage << " on #{f[:total_plays]} plays (#{f[:yards_per_play]}/play)" if present?(f[:total_plays])
        parts << yardage
      end
      parts << "#{f[:first_downs]} first downs" if present?(f[:first_downs])

      if present?(f[:rushing_yards])
        parts << "rush #{f[:rushing_yards]} yds/#{f[:rushes]} car (#{f[:yards_per_rush]} avg), #{f[:rushing_tds].to_i} TD"
      end
      if present?(f[:passing_yards])
        parts << "pass #{f[:passing_completions]}/#{f[:passing_attempts]} for #{f[:passing_yards]} yds, #{f[:passing_tds].to_i} TD"
      end

      parts << "3rd down #{f[:third_down_conversions]}/#{f[:third_down_attempts]}" if present?(f[:third_down_attempts])
      parts << "4th down #{f[:fourth_down_conversions]}/#{f[:fourth_down_attempts]}" if present?(f[:fourth_down_attempts])
      if present?(f[:red_zone_tds]) || present?(f[:red_zone_field_goals])
        trips = red_zone_trips(f)
        parts << "red zone #{f[:red_zone_tds].to_i} TD/#{f[:red_zone_field_goals].to_i} FG#{" on #{trips} trips" if trips} (#{f[:red_zone_success_percentage]}%)"
      end

      if present?(f[:turnovers])
        parts << "#{f[:turnovers]} turnovers (#{f[:fumbles_lost].to_i} fum lost, #{f[:interceptions_thrown].to_i} INT)"
      end
      parts << "time of possession #{clock(f[:time_of_possession])}" if present?(f[:time_of_possession])
      parts << "#{f[:penalties]} pen for #{f[:penalty_yards]} yds" if present?(f[:penalties])

      "#{row[:team]} — #{parts.join('; ')}"
    end

    # "Delaware leads by 7" / "tied", worked out here so the model never has to subtract.
    def lead_text(teams, running)
      a, b = teams.map { |t| [ t[:team], running[t[:team]] ] }
      return "tied" if a.last == b.last

      leader, trailer = [ a, b ].max_by(&:last), [ a, b ].min_by(&:last)
      "#{leader.first} leads by #{leader.last - trailer.last}"
    end

    # Time of possession is stored in seconds; "16:38" reads right where "998s" got misread.
    def clock(seconds)
      total = seconds.to_i
      format("%d:%02d", total / 60, total % 60)
    end

    def present?(value)
      !value.nil? && value.to_s.strip != ""
    end

    def player_line(row)
      stats = row[:fields].map { |key, value| "#{key}=#{value}" }.join(", ")
      id_note = row[:student_season_id] ? " [student_season_id=#{row[:student_season_id]}]" : " [no student_season_id]"
      "#{row[:display_name]} (#{row[:team]}, #{row[:category]})#{id_note}: #{stats}"
    end
  end
end
