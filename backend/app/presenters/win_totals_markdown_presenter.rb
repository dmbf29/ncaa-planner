# Renders the WinTotalsSerializer payload as Markdown, meant for feeding
# into an LLM-based podcast generator (e.g. NotebookLM) rather than JSON.
# Unlike the other broadcast shows, this one is scripted as a schedule
# read-through — game by game, in order — rather than a big-picture team
# overview. Most games get called outright (LIKELY WIN / LIKELY LOSS); only
# the COIN FLIP games are actual debates. See DEBATE_RULES below.
class WinTotalsMarkdownPresenter
  PROJECTION_LABELS = {
    likely_win: "✅ LIKELY WIN",
    likely_loss: "❌ LIKELY LOSS",
    coin_flip: "🎲 COIN FLIP"
  }.freeze

  DEBATE_RULES = [
    "When you reach a team, read their full schedule aloud in order — every week, every opponent, home or away " \
    "— together with the Vegas win total line. This is a schedule preview, not a big-picture overview: don't " \
    "skip straight to a summary.",
    "Move through the schedule in the order it's listed. Every game already tagged LIKELY WIN or LIKELY LOSS " \
    "below is NOT up for debate — call it out in a sentence or two each (why it's basically locked in) and keep moving.",
    "Every game tagged COIN FLIP is a real debate: stop on it. One host argues it's a win, the other argues " \
    "it's a loss, each citing something concrete — the ratings gap, home/away, a specific player matchup, or a " \
    "past head-to-head result. No vague \"I just have a good feeling.\"",
    "Alternate which host takes which side from coin-flip to coin-flip (and from team to team) so it doesn't " \
    "always break the same way — nobody should be able to predict a host's side before they open their mouth.",
    "Once the full schedule is read, both hosts state whether they land over or under the Vegas line based on " \
    "how they see that team's coin-flip games breaking — that's the only resolution for the schedule portion. " \
    "Then close the team's segment with the Hot Seat Check on its head coach (see the hot seat rules below)."
  ].freeze

  # The line is the payoff of each team's segment, so the opening can't give it away, and the way it's spoken
  # matters: a win total is a number Vegas sets, not a record the team has earned.
  WIN_TOTAL_RULES = [
    "DO NOT reveal any team's Vegas win total before that team's own segment. The cold open, the show setup and " \
    "every handoff may name the teams and tease storylines, but must not say any team's number, not even " \
    "approximately (no \"nine and a half\", no \"double-digit wins\", no \"a big number\" that gives it away). " \
    "Each team's line is revealed once, at the top of that team's segment, so the listener waits for it.",
    "Most lines end in .5, so one side always wins. When a team's header says WHOLE-NUMBER LINE, finishing " \
    "with exactly that many wins is a push: the bet is refunded and nobody wins. Say so once in that team's " \
    "segment, treat \"lands right on the number\" as its own outcome, and use the push chance in the Outlook.",
    "Talk about the line as what Vegas has set, never as wins the team already has. Say \"Vegas has them at seven " \
    "and a half\", \"the number is seven and a half\", \"the over/under is seven and a half\", or \"oddsmakers " \
    "set the line at seven and a half.\" NEVER say a team is \"sitting at\", \"sitting on\", or \"has\" some " \
    "number of wins, or has wins \"on the board\", \"in the bank\" or \"posted\": no games have been played, " \
    "and that language makes a projection sound like a record.",
    "The line only shows up outside a team's own segment in 'Around the' conference sections and the closing " \
    "predictions, where it is fine to state it as Vegas's number."
  ].freeze

  NEW_CONFERENCE_RULES = [
    "A team tagged NEW CONFERENCE is playing its first season in its current league. Mention it when you open the " \
    "team, and remember its last-season and conference records came against a different set of opponents, so " \
    "don't treat them as a baseline for this schedule. The same goes for teams marked NEW in 'Around the' " \
    "conference sections."
  ].freeze

  HOT_SEAT_RULES = [
    "Every team's segment ends with a Hot Seat Check on its head coach: how safe his job is if the team hits " \
    "the number, and what happens if it doesn't. Do it AFTER the over/under call, using the Hot Seat " \
    "Thermometer block under each team.",
    "Say the thermometer reading out loud — ICE COLD, COOL, WARM, HOT, or ON FIRE. Never say the job-security " \
    "percentage; it's backstage. Talk like a sportsbook that also tracks coaching changes: 'if he goes under, " \
    "he's most likely out of a job at the end of the year.'",
    "Be definitive where the block is. If it says finishing under the number puts him OUT, say he's most " \
    "likely out. If it says hitting the number leaves him HOT, say a .500-type year doesn't save him. Use the " \
    "'wins needed to keep his job' number as the headline.",
    "The buyout is the cost of firing him. Give it in dollars and compare it to the other coaches' buyouts: a " \
    "big number can buy a struggling coach another year, a small one makes the move easy.",
    "The Early Test only appears when the coach could be shown the door early. Name the opening games and the " \
    "bye week, and say what a loss means: 'drop either one and he could be out by the Week 3 bye.' When the " \
    "block says EASY START, make a point that a loss in those games would be damning.",
    "When a team's header carries a NEW JOB line, open that team's segment with the new coach: where he came " \
    "from, how it ended there, and what his record at his previous stop says about whether this line is " \
    "realistic. A coach staying put only gets his record at the program if it matters to the over/under.",
    "A coach reading ICE COLD or COOL gets one quick line and the buyout, nothing more. Don't invent drama " \
    "that isn't in the block, and don't speculate about boosters, contracts or anything not listed here."
  ].freeze

  # This show kept coming out sounding like a data-science readout instead
  # of a betting show — hosts would literally say "the model" and "the
  # algorithm." These rules exist specifically to kill that.
  VEGAS_TONE_RULES = [
    "This is a Vegas sportsbook debate show, not a stats presentation. The words \"model,\" \"algorithm,\" " \
    "\"data,\" \"formula,\" \"probability,\" and \"rating system\" DO NOT EXIST in this universe and must never " \
    "be said out loud. Everything in this document is backstage prep for the hosts, not a script to read from.",
    "Never say a percentage or a rating number out loud. Translate it into how oddsmakers and bettors actually " \
    "talk: a lopsided game is a \"lock\" or a \"lay-it-down favorite,\" a sneaky-tough one is a \"trap game\" or " \
    "a \"letdown spot,\" a close one is a \"pick 'em.\"",
    "Point spreads ARE betting language, so use them: every game carries the line (favored by 7.5, underdog " \
    "by 3.5, pick 'em). Say 'a touchdown favorite' or 'getting a field goal and a half' instead of reading " \
    "decimals aloud, and let the spread set how loud the call is: a double-digit favorite is a lock, a field " \
    "goal either way is a real fight.",
    "Build arguments out of scouting and betting language, not stats-speak: schedule spots, revenge games, " \
    "get-right games, home cooking, a defense that travels well, a shaky line on the road, a team that's live " \
    "underdog value. If a host would sound like a broadcast from a research lab, rewrite the line."
  ].freeze

  def initialize(data)
    @data = data
  end

  def to_markdown
    lines = []
    lines.concat(PodcastShow.directive_lines(show_name: show_name))
    lines.concat(debate_format_lines)
    lines.concat(hot_seat_format_lines)
    lines.concat(vegas_tone_lines)
    lines.concat(PodcastShow.opening_script_lines(show_name: show_name, framing_hint: "how many games each of our teams will actually win"))
    lines.concat(PodcastShow.run_of_show_lines(segments))
    lines << "# 🥊 WIN TOTALS: OVER/UNDER — #{show_name} — #{@data[:season][:year]}"
    lines << ""
    lines << "> #{producer_note}"
    lines << ""

    @data[:teams].each { |team| lines.concat(team_section(team)) }

    lines.concat(conference_landscape_section)
    lines.concat(champion_predictions_section)

    lines.join("\n")
  end

  private

  def show_name
    @data[:season][:dynasty]
  end

  def producer_note
    "PRODUCER NOTE: This is a schedule preview, not a big-picture team overview — for each team, read the full " \
      "schedule game by game. Every game is pre-tagged LIKELY WIN, LIKELY LOSS, or COIN FLIP by the house. Called " \
      "games get a quick line, coin flips get a real debate — see the tone notes above before you write a word " \
      "of script. The Vegas win total is usually a half-point so there's a clean over/under, but a team whose " \
      "line is a whole number (marked in its header) pushes if it lands exactly on it, and " \
      "each team closes with a Hot Seat Check on its head coach. No " \
      "games have been played yet — this is pure preseason projection. Last season's record is included " \
      "wherever we have one (won't show up for a program's first season on the show, but will from year two onward)."
  end

  def debate_format_lines
    lines = [ "## 🥊 DEBATE FORMAT (PRODUCER NOTE, DO NOT READ ALOUD)", "" ]
    (DEBATE_RULES + WIN_TOTAL_RULES + NEW_CONFERENCE_RULES).each { |rule| lines << "- #{rule}" }
    lines << ""
    lines
  end

  def hot_seat_format_lines
    lines = [ "## 🌡️ HOT SEAT FORMAT (PRODUCER NOTE, DO NOT READ ALOUD)", "" ]
    HOT_SEAT_RULES.each { |rule| lines << "- #{rule}" }
    lines << ""
    lines
  end

  def vegas_tone_lines
    lines = [ "## 🎰 TONE — THIS IS A SPORTSBOOK, NOT A LAB (PRODUCER NOTE, DO NOT READ ALOUD)", "" ]
    VEGAS_TONE_RULES.each { |rule| lines << "- #{rule}" }
    lines << ""
    lines
  end

  def segments
    team_segments = @data[:teams].map do |t|
      coin_flips = t[:schedule_summary][:coin_flips]
      "#{t[:college][:name]} — Schedule Read + #{pluralize(coin_flips, 'Coin-Flip Debate')} + Hot Seat Check"
    end
    team_segments + [ "Around the Conference: Other Win Totals", "Conference Champion Predictions" ]
  end

  def team_section(team)
    lines = []
    lines << "---"
    lines << ""
    lines << "## 🎯 #{team[:college][:name]} (Coach: #{team[:coach][:name]}) — VEGAS LINE: #{format_line(team[:vegas_win_total])}"
    if whole_line?(team[:vegas_win_total])
      lines << "**WHOLE-NUMBER LINE:** exactly #{team[:vegas_win_total].to_i} wins is a push (bets refunded), not an over or an under."
    end
    lines << "**Conference:** #{team[:college][:conference]}" if team[:college][:conference]
    if team[:new_conference_from]
      lines << "**🆕 NEW CONFERENCE:** First season in the #{team[:college][:conference]}, after #{team[:new_conference_from]}. " \
               "Last season's record (conference record included) was played in the #{team[:new_conference_from]}, " \
               "so it says little about how they'll fare against #{team[:college][:conference]} opponents."
    end
    lines << "**Ratings:** #{ratings_line(team[:ratings])}"
    last_season = record_line(team[:previous_season_record])
    lines << "**Last Season:** #{last_season}" if last_season
    lines.concat(history_lines(team))
    lines << "**Schedule Snapshot:** #{schedule_summary_line(team[:schedule_summary])}"
    outlook = outlook_line(team[:outlook])
    lines << "**Outlook:** #{outlook}" if outlook
    lines << ""

    lines.concat(schedule_section(team[:schedule]))
    lines.concat(key_players_section(team[:key_players]))
    lines.concat(position_group_section(team[:position_group_averages]))
    lines.concat(hot_seat_section(team[:hot_seat]))

    lines
  end

  OUTCOME_PHRASES = { "fired" => "was fired after the season", "left" => "left the program after the season",
                      "continued" => "stayed on" }.freeze

  def history_lines(team)
    lines = []
    program = team[:program_history]
    if program.present? && program.size > 1
      lines << "**Program, Recent Seasons:** #{program.map { |s| "#{s[:year]} #{record_line(s)}" }.join('; ')}"
    end

    coach = team[:coach_history]
    return lines if coach.blank?

    if coach[:new_job]
      lines << "**🆕 NEW JOB:** Coach #{team[:coach][:name]} is brand new to this program. Last season he was at " \
               "#{coach[:previous_college]}, where he #{OUTCOME_PHRASES.fetch(coach[:previous_outcome], 'was the head coach')}."
    end
    if coach[:seasons].present?
      stops = coach[:seasons].map { |s| "#{s[:year]} #{s[:college]} #{record_line(s)}" }.join("; ")
      lines << "**Coach's Record in Our League:** #{stops}"
    end
    lines.concat(track_record_lines(team[:coach_track_record]))
    lines
  end

  # Below this many points a game, a coach's history vs. their rosters is noise
  # the hosts needn't mention (the line already reflects it either way).
  TRACK_RECORD_NOTABLE_POINTS = 4.0

  def track_record_lines(record)
    return [] if record.nil? || record[:points_vs_roster].abs < TRACK_RECORD_NOTABLE_POINTS

    verdict = record[:points_vs_roster].positive? ? "has beaten what the rosters say they should" : "has fallen short of what the rosters say they should"
    [ "**Coach vs. the Roster (already priced into the line):** In our league this coach #{verdict}, over #{record[:games]} games. " \
      "Treat it as the coach, not the roster: it's why this line sits #{record[:margin_adjustment].positive? ? 'above' : 'below'} what the " \
      "players alone would suggest (backstage: #{record[:points_vs_roster].positive? ? '+' : ''}#{record[:points_vs_roster]} points a " \
      "game vs. expectation)" ]
  end

  def outlook_line(outlook)
    return nil unless outlook

    "#{likelihood(outlook[:chance_over])} to go over the line, #{push_phrase(outlook)}#{likelihood(outlook[:chance_bowl_eligible])} " \
      "to reach bowl eligibility (6 wins), #{likelihood(outlook[:chance_losing_season])} to finish with a losing record " \
      "(backstage: about #{outlook[:expected_wins]} expected wins)"
  end

  # Only a whole-number line can push; worth saying when it's a real possibility.
  def push_phrase(outlook)
    return "" unless outlook[:chance_push].to_f >= PUSH_WORTH_MENTIONING

    "#{outlook[:chance_push] >= PUSH_REAL_CHANCE ? 'a real chance' : 'a small chance'} of a push by landing exactly on it, "
  end

  PUSH_WORTH_MENTIONING = 0.1
  PUSH_REAL_CHANCE = 0.25

  # Plain-English odds for the hosts; the exact percentage stays backstage.
  def likelihood(chance)
    case chance
    when 0.85.. then "a near-lock"
    when 0.65...0.85 then "likely"
    when 0.35...0.65 then "a toss-up"
    when 0.15...0.35 then "unlikely"
    else "a long shot"
    end
  end

  def hot_seat_section(hot_seat)
    return [] unless hot_seat

    coach = hot_seat[:coach]
    lines = [ "### 🌡️ Hot Seat Thermometer — #{coach[:name]}", "" ]
    lines << "- **Reading right now: #{coach[:reading]}** (the game lists his job security as #{coach[:label]}; " \
             "backstage: #{coach[:job_security]}%)"
    lines << buyout_line(coach)
    number = hot_seat[:number]
    lines << "- The number: #{format_line(number[:line])} — he has to win #{number[:wins_to_hit]} to hit it"
    lines << "- **Wins needed to keep his job: #{hot_seat[:wins_needed_to_keep_job]}**"
    lines << "- If he hits the number (#{record(hot_seat[:at_the_number])}): #{seat_result(hot_seat[:at_the_number])}"
    if hot_seat[:one_win_under]
      lines << "- If he finishes one win under (#{record(hot_seat[:one_win_under])}): #{seat_result(hot_seat[:one_win_under])}"
    end
    lines << "- Chance he finishes under the number: #{likelihood(hot_seat[:chance_of_finishing_under])}"
    lines << "- Where each finish leaves him:"
    likeliest = hot_seat[:ladder].max_by { |o| o[:probability] }
    hot_seat[:ladder].each do |o|
      note = o.equal?(likeliest) ? " — the single most likely finish" : ""
      lines << "  - #{record(o)}: #{o[:reading]} (#{o[:label]})#{note}"
    end
    lines.concat(early_test_lines(hot_seat[:early_test], coach))
    lines << ""
    lines
  end

  def record(outcome)
    "#{outcome[:wins]}-#{outcome[:losses]}"
  end

  def seat_result(outcome)
    return "#{outcome[:reading]} — most likely out of a job at the end of the season" if outcome[:out]

    survives = case outcome[:label]
    when "Hot Seat" then "survives, but the seat is still hot"
    when "Low" then "survives, but the seat is still warm"
    else "keeps his job comfortably"
    end
    "#{outcome[:reading]} (#{outcome[:label]}) — #{survives}"
  end

  # The buyout is what it would cost to move on from him, ranked against our
  # other coaches so the hosts can compare.
  def buyout_line(coach)
    return "- Buyout: not available" unless coach[:buyout_dollars]

    buyouts = @data[:teams].filter_map { |t| t.dig(:hot_seat, :coach, :buyout_dollars) }.sort
    rank = buyouts.index(coach[:buyout_dollars]) + 1
    placement = buyouts.size > 1 ? (rank == 1 ? " — the cheapest of our coaches" : (rank == buyouts.size ? " — the most expensive of our coaches" : "")) : ""
    "- Buyout: #{currency(coach[:buyout_dollars])}#{placement}"
  end

  def early_test_lines(early, coach)
    return [] unless early

    games = early[:games].map do |g|
      "Week #{g[:week_number]} #{g[:home] ? 'vs' : '@'} #{g[:opponent]} (#{PROJECTION_LABELS.fetch(g[:projection], '')}, #{spread_phrase(g[:point_spread])})"
    end
    point = early[:decision_point]
    # The stretch ends at the first bye, or after a set number of games when the bye comes later.
    bye = point[:kind] == "bye"
    window = bye ? "before the Week #{point[:week]} bye" : "through Week #{point[:week]}"
    deadline = bye ? "the Week #{point[:week]} bye" : "the end of Week #{point[:week]}"
    stakes =
      if early[:allowed_losses].zero?
        "he can't afford to lose any of them"
      else
        "he can lose at most #{early[:allowed_losses]} of them"
      end
    lines = [ "- **Early test (#{window}):** #{games.join('; ')}" ]
    lines << "  - #{stakes} — he needs #{early[:wins_needed]} of #{early[:games].size}; drop more and he could be out of a job by #{deadline}"
    lines << "  - EASY START: every game in this stretch is a likely win, so a loss here would be damning" if early[:easy_start]
    lines << "  - Chance he's gone by then: #{likelihood(early[:chance_of_exit])}"
    lines
  end

  def currency(amount)
    ActiveSupport::NumberHelper.number_to_currency(amount, precision: 0)
  end

  def schedule_summary_line(summary)
    return "—" unless summary

    "#{pluralize(summary[:likely_wins], 'likely win')}, #{pluralize(summary[:likely_losses], 'likely loss', 'likely losses')}, " \
      "#{pluralize(summary[:coin_flips], 'coin-flip game')}"
  end

  def pluralize(count, singular, plural = nil)
    word = count == 1 ? singular : (plural || "#{singular}s")
    "#{count} #{word}"
  end

  def ratings_line(ratings)
    return "—" unless ratings

    "Overall #{ratings[:overall]}, Offense #{ratings[:offense]}, Defense #{ratings[:defense]}"
  end

  def key_players_section(key_players)
    lines = [ "### 🔑 Key Players", "", "**Offense:**" ]
    lines.concat(player_bullets(key_players[:offense]))
    lines << ""
    lines << "**Defense:**"
    lines.concat(player_bullets(key_players[:defense]))
    lines << ""
    lines
  end

  def player_bullets(players)
    return [ "- None listed" ] if players.blank?

    players.map { |p| "- #{p[:name]} (#{p[:position]}, #{p[:overall]} OVR, #{p[:class_year]})" }
  end

  def position_group_section(averages)
    return [] if averages.blank?

    lines = [ "### 📊 Position Group Averages", "" ]
    averages.each { |group, average| lines << "- #{group}: #{average} avg" }
    lines << ""
    lines
  end

  def schedule_section(schedule)
    lines = [ "### 🗓️ Full Schedule", "" ]
    return lines + [ "- Schedule not yet set.", "" ] if schedule.blank?

    schedule.each { |game| lines.concat(game_bullets(game)) }
    lines << ""
    lines
  end

  def game_bullets(game)
    where = game[:home] ? "vs" : "@"
    opp_ratings = game[:opponent_ratings]
    opp_summary = opp_ratings ? "#{opp_ratings[:overall]} OVR (#{opp_ratings[:offense]} OFF / #{opp_ratings[:defense]} DEF)" : "no rating data"
    last_season = record_line(game[:opponent_previous_season_record])
    last_season_note = last_season ? ", last season #{last_season}" : ""
    lean = game[:win_probability] ? "house lean: #{(game[:win_probability] * 100).round}%" : "house lean unknown"
    label = PROJECTION_LABELS.fetch(game[:projection], "")

    lines = []
    lines << "- #{label} (#{spread_phrase(game[:point_spread])}) — **Week #{game[:week_number]} #{where} #{game[:opponent][:name]}** " \
             "— #{opp_summary}#{last_season_note} — #{lean}"
    lines.concat(opponent_key_players_bullets(game[:opponent_key_players]))
    lines.concat(previous_meetings_bullets(game[:previous_meetings]))
    lines
  end

  # The game's line from our team's side, in sportsbook terms.
  def spread_phrase(spread)
    return "line unknown" if spread.nil?
    return "pick 'em" if spread.abs <= 0.5

    spread.positive? ? "favored by #{format_spread(spread)}" : "underdog by #{format_spread(spread.abs)}"
  end

  def format_spread(spread)
    spread % 1 == 0 ? spread.to_i.to_s : spread.to_s
  end

  def opponent_key_players_bullets(key_players)
    return [] if key_players.blank?

    offense = key_players[:offense].first(2).map { |p| "#{p[:name]} (#{p[:position]}, #{p[:overall]})" }.join(", ")
    defense = key_players[:defense].first(2).map { |p| "#{p[:name]} (#{p[:position]}, #{p[:overall]})" }.join(", ")
    lines = []
    lines << "  - Their offense: #{offense}" if offense.present?
    lines << "  - Their defense: #{defense}" if defense.present?
    lines
  end

  def previous_meetings_bullets(meetings)
    return [] if meetings.blank?

    lines = [ "  - Previous meetings:" ]
    meetings.each do |m|
      lines << "    - #{m[:year]}: #{m[:home][:name]} #{m[:home][:score]} — #{m[:away][:name]} #{m[:away][:score]}"
    end
    lines
  end

  def conference_landscape_section
    return [] if @data[:conference_landscape].blank?

    lines = []
    @data[:conference_landscape].each do |group|
      next if group[:teams].blank?

      lines << "---"
      lines << ""
      lines << "## 🏟️ AROUND THE #{group[:conference].upcase}"
      lines << ""
      lines << "Brief mention only — projected win totals for the rest of the #{group[:conference]}, for context. " \
               "A team marked NO LINE YET doesn't have its full schedule on file, so don't invent a win total for it; " \
               "place it by its power rating and last season instead:"
      lines << ""
      group[:teams].each do |team|
        last_season = record_line(team[:previous_season_record])
        last_season_note = last_season ? ", last season #{last_season}" : ""
        detail = "#{team[:overall]} OVR, #{team[:power_rating]} power rating#{last_season_note}"
        line = team[:vegas_win_total] ? format_line(team[:vegas_win_total]) : "NO LINE YET"
        new_league = team[:new_conference_from] ? " — NEW to the #{group[:conference]}, from the #{team[:new_conference_from]}" : ""
        lines << "- #{team[:college][:name]}: #{line} (#{detail})#{new_league}"
      end
      lines << ""
    end
    lines
  end

  def champion_predictions_section
    return [] if @data[:champion_predictions].blank?

    lines = [ "---", "", "## 🏆 CONFERENCE CHAMPION PREDICTIONS", "" ]
    lines << "For each conference, name the two teams that meet in the championship game, then say who the " \
             "favorite is and how big a favorite (see below). The title-game teams are the two strongest in the conference, " \
             "except in a conference with divisions, where they are the two division winners: for those, name each division's " \
             "predicted winner out loud (with the other contenders it has to beat) before the matchup."
    lines << ""
    @data[:champion_predictions].each { |prediction| lines.concat(champion_prediction_bullets(prediction)) }
    lines
  end

  EDGE_WORDS = {
    "clear" => "a clear favorite",
    "slight" => "a slight favorite",
    "pick_em" => "barely a favorite — this one is a pick 'em"
  }.freeze

  # Each conference gets a championship game: the two strongest teams, then
  # who the hosts should call the favorite.
  def champion_prediction_bullets(prediction)
    lines = [ "**#{prediction[:conference]} Championship Game#{' (division winners)' if prediction[:divided]}:**" ]
    lines.concat(division_race_lines(prediction[:division_races])) if prediction[:divided]
    game = prediction[:championship_game]

    if game
      first, second = game[:teams]
      lines << "- The matchup: #{first[:college][:name]}#{" (#{first[:division]} champion)" if first[:division] && prediction[:divided]} vs. " \
               "#{second[:college][:name]}#{" (#{second[:division]} champion)" if second[:division] && prediction[:divided]}"
      game[:teams].each { |team| lines << "  - #{finalist_line(team)}" }
      favorite = game[:favorite][:college][:name]
      lines << "- **Favorite: #{favorite}** — #{EDGE_WORDS.fetch(game[:edge])} over #{game[:underdog][:college][:name]} " \
               "(backstage: about #{(game[:favorite_chance] * 100).round}%)"
    end

    shot = prediction[:our_best_shot]
    if shot
      last_season = record_line(shot[:previous_season_record])
      last_season_note = last_season ? ", last season #{last_season}" : ""
      scope = prediction[:divided] && shot[:division] ? "the #{shot[:division]} division" : "the conference"
      lines << "- Best of ours, but not in the title game: #{shot[:college][:name]} " \
               "(#{ordinal(shot[:rank])}-strongest in #{scope}, #{shot[:team_strength]} power rating#{last_season_note})"
    end

    lines << ""
    lines
  end

  # The race inside each division: the predicted winner (the strongest team) and the closest challengers.
  def division_race_lines(races)
    Array(races).map do |race|
      winner, *rest = race[:contenders]
      challengers = rest.map { |team| "#{team[:college][:name]} (#{team[:team_strength]})" }.join(", ")
      "- #{race[:division]} division: predicted winner #{winner[:college][:name]} (#{winner[:team_strength]} power rating)" \
        "#{"; chasing: #{challengers}" if rest.any?}"
    end
  end

  def finalist_line(team)
    last_season = record_line(team[:previous_season_record])
    last_season_note = last_season ? ", last season #{last_season}" : ""
    coach = team[:coach] ? ", Coach #{team[:coach][:name]}" : ""
    note = team[:coached_by_us] ? " — one of ours!" : ""
    "#{team[:college][:name]} (#{team[:team_strength]} power rating#{last_season_note}#{coach})#{note}"
  end

  def ordinal(number)
    return "#{number}th" if (11..13).cover?(number % 100)

    "#{number}#{{ 1 => 'st', 2 => 'nd', 3 => 'rd' }.fetch(number % 10, 'th')}"
  end

  def record_line(record)
    return nil unless record

    conf = record[:conference_wins].present? && record[:conference_losses].present? ? " (#{record[:conference_wins]}-#{record[:conference_losses]} conf)" : ""
    "#{record[:wins]}-#{record[:losses]}#{conf}"
  end

  def format_line(number)
    return "—" unless number

    whole_line?(number) ? number.to_i.to_s : number.to_s
  end

  def whole_line?(number)
    !number.nil? && number % 1 == 0
  end
end
