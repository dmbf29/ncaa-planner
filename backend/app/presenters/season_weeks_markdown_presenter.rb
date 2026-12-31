# Renders the SeasonWeeksSerializer payload as Markdown, meant for feeding
# into an LLM-based podcast generator (e.g. NotebookLM) rather than JSON.
class SeasonWeeksMarkdownPresenter
  # The College Football Playoff selection committee releases its first Top 25
  # in the poll that comes out AFTER Week 9's games — i.e. the Week 10 poll,
  # which is what a Week 9 recap surfaces (see
  # SeasonWeeksSerializer#top_25_for_week for the N+1 convention). From that
  # poll on, the national rankings are the committee's CFP Top 25, not the
  # regular in-season media poll, so the broadcast should name them that way.
  CFP_RANKINGS_FIRST_POLL_WEEK = 10

  # Listeners can't see the position code, and a name with stars means little without it.
  RECRUIT_POSITION_NOTE = "Say the position of EVERY recruit you name, the way it is written here (\"a four-star wide " \
    "receiver\" and then his name), never just a name and stars.".freeze

  # The game's position codes as a host says them. Codes that aren't here are already words or never recruited.
  SPOKEN_POSITIONS = {
    "QB" => "quarterback", "HB" => "running back", "RB" => "running back", "FB" => "fullback", "WR" => "wide receiver",
    "TE" => "tight end", "LT" => "left tackle", "RT" => "right tackle", "OT" => "offensive tackle", "LG" => "left guard",
    "RG" => "right guard", "OG" => "guard", "C" => "center", "LEDG" => "edge rusher", "REDG" => "edge rusher",
    "EDGE" => "edge rusher", "DT" => "defensive tackle", "SAM" => "outside linebacker", "WILL" => "outside linebacker",
    "MIKE" => "middle linebacker", "CB" => "cornerback", "FS" => "free safety", "SS" => "strong safety", "K" => "kicker",
    "P" => "punter", "ATH" => "athlete, no set position yet"
  }.freeze

  # The one week the before and after rankings are different polls.
  FIRST_CFP_POLL_NOTE = "> **Producer note (do not read aloud):** These are the committee's FIRST rankings of the season. Every " \
    "trend and \"up from / down from\" in this document compares them with last week's media poll, a different set of " \
    "voters. Say it that way (\"number twelve in last week's media poll, number nine in the committee's first rankings\"), " \
    "and never say the committee moved, dropped or kept a team, because it had no earlier rankings.".freeze

  def initialize(data)
    @data = data
  end

  def to_markdown
    lines = []
    lines.concat(PodcastShow.directive_lines(show_name: show_name))
    lines.concat(PodcastShow.opening_script_lines(show_name: show_name, framing_hint: opening_framing_hint))
    lines.concat(PodcastShow.run_of_show_lines(segments))
    lines << "# 🎙️ WEEKLY BROADCAST DATA"
    lines << ""
    if (date_line = broadcast_date_line)
      lines << date_line
      lines << ""
    end
    lines << "> #{producer_note}"
    lines << ""

    @data[:weeks].each_with_index do |week_data, index|
      lines.concat(week_section(week_data, primary: index.zero?))
    end

    lines.concat(sign_off_lines)

    lines.join("\n")
  end

  private

  def primary_week
    @data[:weeks].first
  end

  def show_name
    @data[:season][:dynasty]
  end

  def opening_framing_hint
    reviewed_weeks_label
  end

  # "Week 13" for a single-week review; "Weeks 13–14" (or "Weeks 11, 13 &
  # 14" when non-contiguous) when several weeks are bundled, so the opening
  # and the run-of-show make the episode's scope clear rather than naming
  # only the most recent week.
  def reviewed_weeks_label
    weeks = @data[:weeks]
    return "this week's show" if weeks.blank?
    return week_label(weeks.first[:week]) if weeks.size == 1

    numbers = weeks.map { |week_data| week_data[:week][:number] }.sort
    return "Weeks #{numbers.first}–#{numbers.last}" if numbers.each_cons(2).all? { |a, b| b == a + 1 }

    "Weeks #{numbers[0..-2].join(', ')} & #{numbers.last}"
  end

  def producer_note
    note = "PRODUCER NOTE: Welcome back to the studio, team. Below are your pre-show game notes for today's " \
           "taping — results and standings movement for our guys. Next week's games are NOT previewed here; " \
           "they belong to the Big Game Breakdown (see the sign-off at the bottom)."
    if postseason?
      note = "PRODUCER NOTE: Welcome back to the studio, team. It's the postseason, so below are your pre-show game " \
             "notes for today's taping: the games our teams played and the College Football Playoff results. There " \
             "is NO conference standings or poll talk this week (the conference race is over): talk only about the " \
             "games, the bracket and what each result means from here. Next week's games are NOT previewed here."
    end

    if championship_week?
      note = "PRODUCER NOTE: Welcome back to the studio, team. It's conference championship week, so below are your " \
             "pre-show game notes for today's taping: the conference title games our teams played. Teams that were not " \
             "in a title game are NOT covered. There is NO conference standings talk this week (the regular season is " \
             "over and the title games settled it): talk only about the championship games and what each result means " \
             "from here. These games are at neutral sites: nobody is home or away. Next week's games are NOT previewed here."
    end

    older_weeks = @data[:weeks][1..]
    if older_weeks.present?
      labels = older_weeks.map { |week_data| week_label(week_data[:week]) }.join(", ")
      note +=
        if primary_week_has_results?
          " #{labels} #{older_weeks.size == 1 ? 'is' : 'are'} included further down purely for background — " \
            "don't dwell on it."
        else
          " #{week_label(primary_week[:week])} had no games for our teams, so #{labels} " \
            "#{older_weeks.size == 1 ? 'is' : 'are'} where the results are — cover #{older_weeks.size == 1 ? 'it' : 'them'} fully."
        end
    end

    note
  end

  def primary_week_has_results?
    primary_week && primary_week[:teams].any? { |team| team[:game][:status] == "final" }
  end

  # A concrete in-world date so the hosts know "when" they are and can
  # anchor time references ("this weekend", "last night") consistently. nil
  # when the serializer had no game time to anchor to (see
  # SeasonWeeksSerializer#podcast_date_json).
  def broadcast_date_line
    info = @data[:podcast_date]
    return nil if info.blank?

    pretty = Date.parse(info[:date]).strftime("%A, %B %-d, %Y")
    context =
      if info[:position] == "after"
        "the Monday after Week #{info[:anchor_week]}'s games"
      else
        "the day before Week #{info[:anchor_week]} kicks off"
      end
    "**Broadcast date:** #{pretty} (#{context}). Anchor every \"when\" reference — " \
      "\"this weekend\", \"last night\", \"next Saturday\" — to this date."
  end

  # Injury Report and Recruitment Trail only make the run-of-show when this
  # week actually has fresh material — otherwise the hosts, told a segment
  # is coming, feel obligated to fill it by re-litigating an injury or a
  # signing from a prior episode. A lingering injury still gets a brief
  # mention (see #next_up_lines), and a past signing was already covered in
  # its own week — neither needs a whole segment revisited.
  # The reviewed week is a bowl / College Football Playoff week.
  def postseason?
    primary_week.present? && primary_week[:week][:post_season]
  end

  # The conference championship week: the regular season is over, so only the games actually played get covered
  # and there is no standings talk (the title game itself is what settled them).
  def championship_week?
    primary_week.present? && primary_week[:week][:conference_championship]
  end

  def segments
    return postseason_segments if postseason?

    next_number = primary_week ? primary_week[:week][:number] + 1 : 1
    current_label = primary_week ? reviewed_weeks_label : "This Week"
    poll_watch_label = cfp_poll?(next_number) ? "CFP Rankings Watch" : "Top 25 Poll Watch"

    [
      "#{current_label} Kickoff & Headlines",
      *game_segments,
      "Around the #{conference_label} — Quick hits on other conference games: the score, and a standout's name " \
        "and line when one is listed. A sentence or two a game, not a breakdown.",
      injury_report_segment,
      recruitment_trail_segment(next_number),
      "#{poll_watch_label} — Discuss rankings and national standing shifts (if focused teams are included)",
      sign_off_segment
    ].compact
  end

  # Bowl / CFP weeks: the games our teams played, the CFP roundup, and the sign-off. No conference round-up, no
  # poll watch.
  def postseason_segments
    return championship_segments if primary_week[:championship]

    cfp_games = primary_week[:cfp_games]
    around_cfp =
      if cfp_games.present? && cfp_games.all? { |game| game[:ours] }
        "The Bracket — Every playoff game this week was ours and already had its own segment: do NOT recap them " \
          "again. Just say who's left and what's set up next. No standings, no poll."
      else
        "Around the CFP — Every College Football Playoff result of the week and what it means for the " \
          "bracket. No standings, no poll."
      end
    [
      "#{primary_week ? reviewed_weeks_label : 'This Week'} Kickoff & Headlines",
      *game_segments,
      (around_cfp if cfp_games.present?),
      injury_report_segment,
      sign_off_segment
    ].compact
  end

  # The national championship episode: the title game, then the champion's road to it.
  def championship_segments
    champ = primary_week[:championship]
    [
      "#{reviewed_weeks_label} Kickoff & Headlines",
      "The National Championship — #{champ[:champion]} over #{champ[:runner_up]}: how the title game was won, the key " \
      "moments and the players of the game",
      "The Road to the Title — Every playoff game #{champ[:champion]} won on the way, and the moments that stood out",
      sign_off_segment
    ].compact
  end

  # One segment per game our teams played. Games between two of our coaches
  # (the rivals) lead the show and get a longer slot; the rest run closest
  # final margin first so the most compelling games come next. A single catch-all "results" segment
  # let the hosts skim past a game entirely, so every game is named and gets
  # its own slot. Reviews the primary week's games; when that week had none
  # (all byes), falls back to every reviewed week, same as the producer note.
  def game_segments
    games = recap_games.sort_by { |entry| [ entry[:head_to_head] ? 0 : 1, entry[:margin] ] }
    games.map { |entry| game_segment(entry) }
  end

  def recap_games
    weeks = primary_week_has_results? ? [ primary_week ] : @data[:weeks]
    seen = {}

    weeks.flat_map do |week_data|
      week_data[:teams].filter_map do |team|
        game = team[:game]
        next unless game[:status] == "final"

        # Two of our coaches facing each other show up once per team; cover it once.
        key = [ week_data[:week][:number], [ team[:college][:id], game[:opponent][:id] ].sort ]
        # The second sighting of the same game is the other coach's side: a rivals matchup.
        if seen[key]
          seen[key][:head_to_head] = true
          next
        end

        seen[key] = { team: team, game: game, week: week_data[:week], head_to_head: false,
                      margin: (game[:result][:team_score] - game[:result][:opponent_score]).abs }
      end
    end
  end

  def game_segment(entry)
    team, game, week = entry.values_at(:team, :game, :week)
    result = game[:result]
    tag = @data[:weeks].size > 1 ? " (#{week_label(week)})" : ""
    high, low = [ result[:team_score], result[:opponent_score] ].minmax.reverse
    label = entry[:head_to_head] ? "Rivals Showdown" : "Game Recap"
    "#{label}#{tag}: #{team[:college][:name]} #{result[:won] ? 'def.' : 'lost to'} #{game[:opponent][:name]} " \
      "#{high}-#{low} — " \
      "#{head_to_head_clause(entry)}A full segment on this game alone: how it was won or lost, the key moments, the standout performers and what " \
      "it means for the season. Do not fold it into another segment." \
      "#{defining_storyline_clause(game)}"
  end

  # Two of our coaches played each other, so one side's win is the other's loss: the show's biggest
  # story of the week. Opens the game segments and gets the most airtime.
  def head_to_head_clause(entry)
    return "" unless entry[:head_to_head]

    "Our two rivals went head to head, so this is the headline game of the show and gets the longest " \
      "segment of the episode, roughly double a normal game recap: cover both coaches' perspectives, the " \
      "swing for each team's season, and what it means for the rivalry. "
  end

  # Games where the studio flagged a storyline (a last-play finish, a coaching decision that cost a
  # game) make it the spine of the segment, without scripting what the hosts say about it.
  def defining_storyline_clause(game)
    return "" if game[:defining_storyline].blank?

    # Spelled out here, not just in the game's data section further down: the run-of-show is the part the
    # hosts reliably follow, and the same text sits ~200 lines below, where it was ignored.
    " DEFINING STORYLINE — this is the heart of the game, so the segment must spend real time on it, in your " \
      "own words and with your own takes: #{game[:defining_storyline].to_s.squish}"
  end

  # Scans every reviewed week, not just the primary one: when Week 13 + Week
  # 14 are bundled, the fresh material (injuries, and — combined onto the
  # primary week — signings) can belong to the earlier week.
  def any_new_injuries?
    all_teams.any? { |team| team[:injury_report].present? }
  end

  def any_new_recruits?
    all_teams.any? { |team| team[:recruiting_trail].present? }
  end

  def all_teams
    @data[:weeks].flat_map { |week_data| week_data[:teams] }
  end

  # The Review no longer previews next week's games; it hands off to the Big
  # Game Breakdown instead.
  def sign_off_segment
    episode = @data[:next_episode]
    return nil if episode.blank?

    "Sign-Off — Tease #{episode[:show]}#{teaser_when(episode)}: name the games, no analysis and no predictions"
  end

  def injury_report_segment
    return nil unless any_new_injuries?

    "Injury Report — Who's banged up this week, who's expected back, and how it affects the depth chart: weigh each " \
      "injury by whether the player is a starter, his overall rating and season production, and the drop-off to his " \
      "replacement."
  end

  def recruitment_trail_segment(next_number)
    return nil unless any_new_recruits?

    if all_teams.flat_map { |team| team[:recruiting_trail] || [] }.any? { |recruit| unsigned_commitment?(recruit) }
      return "Recruitment Trail — Keep it brief, about 30 seconds total: name the new commitments and the highest-rated " \
        "one or two, then move on. Say \"committed\" or \"verbally committed\" as each is listed; nobody listed that way " \
        "has signed yet. #{RECRUIT_POSITION_NOTE} No position-group or depth-chart breakdown."
    end

    "Recruitment Trail — Keep it brief, about 30 seconds total: name the new signees and the highest-rated one or " \
      "two, mention a notable NIL figure only if it stands out, then move on. #{RECRUIT_POSITION_NOTE} No position-group or depth-chart " \
      "breakdown."
  end

  # Whether the poll released in the given season week is a CFP committee
  # ranking rather than the regular in-season media poll.
  def cfp_poll?(poll_week_number)
    poll_week_number.present? && poll_week_number >= CFP_RANKINGS_FIRST_POLL_WEEK
  end

  def conference_label
    conferences = @data[:season][:coached_conferences]
    conferences.blank? ? "Conference" : conferences.join(" / ")
  end

  def week_section(week_data, primary:)
    week = week_data[:week]
    return postseason_week_section(week_data, primary: primary) if week[:post_season]

    lines = [ "---", "", "# 🏈 #{week_label(week).upcase}#{primary ? ' (CURRENT)' : ''}", "" ]
    # A team that sat out the conference championship week gets no section, same as the bowl weeks.
    teams = week[:conference_championship] ? played_teams(week_data[:teams]) : week_data[:teams]
    lines.concat(at_a_glance_table(teams))
    lines.concat(top_25_poll_lines(week_data[:top_25], week[:number] + 1))
    lines.concat(bowl_projections_lines(week_data[:bowl_projections]))

    teams.each { |team| lines.concat(team_week_section(team)) }

    if week_data[:coached_matchups].any?
      lines << "## 🆚 MATCHUPS BETWEEN OUR COACHES THIS WEEK"
      lines << ""
      lines.concat(matchups_table(week_data[:coached_matchups]))
    end

    if week_data[:conference_results].present?
      lines << "## 🌴 AROUND THE #{conference_label.upcase}"
      lines << ""
      lines.concat(conference_scoreboard_lines(week_data[:conference_results]))
    end

    lines.concat(conference_standings_lines(week_data[:conference_standings])) unless week[:conference_championship]
    lines.concat(conference_championship_lines(week_data[:conference_championships]))
    lines.concat(conference_top_25_lines(week_data[:conference_top_25], week_data[:recap_poll_week_number]))
    lines.concat(conference_heisman_lines(week_data[:conference_heisman_watch]))

    lines
  end

  # A bowl / College Football Playoff week: just the games. Our teams that played get their usual game sections
  # (a team on a bye gets none at all), the CFP games get a roundup, and nothing about conference standings, the
  # poll or rankings, the championship picture, or the rest of the conference, which no longer matter.
  def postseason_week_section(week_data, primary:)
    week = week_data[:week]
    teams = played_teams(week_data[:teams])
    lines = [ "---", "", "# 🏈 #{week_label(week).upcase}#{primary ? ' (CURRENT)' : ''}", "" ]
    lines.concat(at_a_glance_table(teams, postseason: true))
    teams.each { |team| lines.concat(team_week_section(team, postseason: true)) }

    if week_data[:coached_matchups].any?
      lines << "## 🆚 MATCHUPS BETWEEN OUR COACHES THIS WEEK"
      lines << ""
      lines.concat(matchups_table(week_data[:coached_matchups]))
    end

    if week_data[:championship]
      lines.concat(championship_lines(week_data[:championship]))
    else
      lines.concat(cfp_games_lines(week_data[:cfp_games], week_data[:cfp_bracket]))
    end
    lines
  end

  # The title game and the champion's road to it (see SeasonWeeksSerializer#championship_json).
  def championship_lines(champ)
    winner_score, loser_score = [ champ[:home_score], champ[:away_score] ].max, [ champ[:home_score], champ[:away_score] ].min
    lines = [ "## 🏆 THE NATIONAL CHAMPIONSHIP — #{champ[:bowl]}", "",
              "**#{champ[:champion].upcase} ARE THE NATIONAL CHAMPIONS.** Final: #{champ[:champion]} #{winner_score}, " \
              "#{champ[:runner_up]} #{loser_score}. #{champ[:away]} vs #{champ[:home]} (neutral site).", "" ]
    champ[:team_stats].each do |stats|
      next unless stats[:total_yards]

      lines << "- #{stats[:team]}: #{stats[:total_yards]} total yards (#{stats[:passing_yards]} passing, #{stats[:rushing_yards]} rushing), " \
               "#{stats[:turnovers]} turnover#{'s' unless stats[:turnovers] == 1}"
    end
    lines << "- Player of the game, offense: #{champ[:offensive_player_of_game]}" if champ[:offensive_player_of_game]
    lines << "- Player of the game, defense: #{champ[:defensive_player_of_game]}" if champ[:defensive_player_of_game]
    lines << ""
    if champ[:narrative]
      lines.concat([ "### 📖 How the title game went", champ[:narrative], "" ])
    end

    lines.concat([ "## 🛣️ THE ROAD TO THE TITLE: #{champ[:champion].upcase}", "",
                   "Every College Football Playoff game #{champ[:champion]} won to get here, in order, with the key moments from each:", "" ])
    champ[:road].each do |game|
      round = game[:round].to_s.tr("_", " ").titleize
      lines << "- **#{round}#{" (#{game[:bowl]})" if game[:bowl].present? && game[:bowl] != "CFP First Round"}** — #{game[:won] ? 'beat' : 'lost to'} " \
               "#{game[:opponent]} #{game[:team_score]}-#{game[:opponent_score]} #{game[:neutral_site] ? 'at a neutral site' : (game[:home] ? 'at home' : 'on the road')}"
      lines << "  - Key moments: #{game[:narrative].squish}" if game[:narrative]
    end
    lines << ""
    lines
  end

  def played_teams(teams)
    teams.reject { |team| team[:game][:status] == "bye" }
  end

  # "## 🏆 AROUND THE CFP": every playoff game of the week with its score and winner, so the hosts can talk about the
  # bracket without standings or poll talk.
  def cfp_games_lines(games, bracket = nil)
    return [] if games.blank?

    lines = [ "## 🏆 AROUND THE CFP", "",
              "Every College Football Playoff game this week, the winner and the score. Our teams' own games also have a "               "full section above: for those, one line is enough here.", "" ]
    games.each do |game|
      label = game[:bowl].presence || game[:round].to_s.tr("_", " ").titleize
      score = game[:winner] ? " — #{game[:winner]} won, #{[ game[:home_score], game[:away_score] ].max}-#{[ game[:home_score], game[:away_score] ].min}" : " — not yet played"
      seeded = ->(team, seed) { seed ? "No. #{seed} #{team}" : team }
      line = "- [#{label}] #{seeded.call(game[:away], game[:away_seed])} #{game[:neutral_site] ? 'vs' : '@'} " \
             "#{seeded.call(game[:home], game[:home_seed])}#{score}#{' (our team)' if game[:ours]}"
      line += ". #{game[:winner] || 'The winner'} plays #{game[:next][:against]} in the #{game[:next][:round_name]}" if game[:next]
      lines << line
    end
    lines.concat(cfp_bracket_lines(bracket))
    lines << ""
    lines
  end

  # Who's left (the byes too) and when our teams could meet, so the hosts never have to work the bracket out.
  def cfp_bracket_lines(bracket)
    return [] unless bracket

    lines = [ "", "**Still alive:** #{bracket[:alive].map { |t| "No. #{t[:seed]} #{t[:name]}#{' (our team)' if t[:ours]}" }.join(', ')}. " \
              "That is the whole field that's left: never say only this week's winners remain." ]
    bracket[:our_paths].each do |path|
      a, b = path[:teams]
      where =
        if path[:round] == "championship"
          "They are on opposite sides of the bracket, so they can only meet in the national championship game."
        else
          "They are on the same side of the bracket and would meet in the #{path[:round_name]} if both keep winning."
        end
      line = "- **#{a} and #{b} are both still alive.** #{where}"
      line += " Earlier this season: #{path[:earlier_meetings].join('; ')}." if path[:earlier_meetings].any?
      lines << line
    end
    lines
  end

  # From the Week 11 recap on (see
  # SeasonWeeksSerializer::MIN_WEEK_NUMBER_FOR_CHAMPIONSHIP_PROJECTION), one
  # block per coached conference: CONFIRMED once the Week 15 game is on the
  # schedule (with the final if it's been played), PROJECTED off the current
  # standings until then. Only rendered for the primary (most recent)
  # reviewed week.
  def conference_championship_lines(entries)
    return [] if entries.blank?

    lines = []
    entries.each do |entry|
      confirmed = entry[:status] == "confirmed"
      lines << "## 🏆 #{confirmed ? 'CONFIRMED' : 'PROJECTED'} #{entry[:conference].upcase} CHAMPIONSHIP"
      lines << ""
      lines << "- The #{entry[:conference]} title game pits the two division winners; a team only gets there by winning its division." if entry[:format] == "division_winners"
      lines << "- #{championship_matchup_line(entry[:teams])}"
      if confirmed
        lines << "- #{championship_result_line(entry[:result])}" if entry[:result]
      elsif entry[:tiebreaker_note].present?
        lines << "- #{entry[:tiebreaker_note]}"
      end
      lines.concat(division_race_lines(entry[:division_races])) unless championship_week?
      lines << ""
    end
    lines
  end

  # Settled division races, spelled out so a team that cannot win its division (tiebreakers included) is never
  # described as still in it.
  def division_race_lines(races)
    Array(races).filter_map do |race|
      next if race[:eliminated].blank? && !race[:clinched]

      line = "- #{race[:division]} division: "
      line += race[:clinched] ? "#{race[:leader]} has clinched the division title." : "#{race[:leader]} leads."
      line += " Eliminated from the division race (cannot catch the leader, tiebreakers included): #{race[:eliminated].join(', ')}." if race[:eliminated].present?
      line += " Still alive: #{race[:alive].join(', ')}." if race[:alive].present?
      line
    end
  end

  def championship_matchup_line(teams)
    teams.map { |team| championship_team(team) }.join(" vs ")
  end

  def championship_team(team)
    star = team[:coached_by_us] ? " ⭐" : ""
    division = team[:division].present? ? "#{team[:division]} division, " : ""
    overall = record_str(team[:overall_record][:wins], team[:overall_record][:losses])
    # In championship week the title game is the story, so no conference record (that's standings talk).
    return "#{team[:college][:name]}#{star} (#{division}#{overall} overall)" if championship_week?

    conf = record_str(team[:conference_record][:wins], team[:conference_record][:losses])
    "#{team[:college][:name]}#{star} (#{division}#{conf} conf, #{overall} overall)"
  end

  def championship_result_line(result)
    "Final: #{result[:winner]} def. #{result[:loser]} #{result[:winner_score]}-#{result[:loser_score]}"
  end

  # Only present from Week 4 on (see
  # SeasonWeeksSerializer::MIN_WEEK_NUMBER_FOR_SEASON_STATS), and only for
  # the conference(s) our coached teams play in — one table per conference,
  # in case our coached teams span more than one.
  def conference_standings_lines(conferences)
    return [] if conferences.blank?

    lines = []
    conferences.each do |conference_data|
      lines << "## 🏟️ #{conference_data[:conference]} STANDINGS"
      lines << ""
      divisions = conference_data[:teams].group_by { |team| team[:division] }.reject { |division, _| division.blank? }
      if divisions.size >= 2
        lines << "The #{conference_data[:conference]} has two divisions, and the division winners meet in the conference championship game. " \
                 "The first team listed in each division is its current leader."
        lines << ""
        divisions.sort.each do |division, teams|
          lines << "### #{division} Division"
          lines << ""
          lines.concat(conference_standings_table(teams))
        end
      else
        lines.concat(conference_standings_table(conference_data[:teams]))
      end
      lines.concat(standings_tie_lines(conference_data[:tie_notes]))
    end
    lines
  end

  # What separates teams on the same conference record, so the hosts never guess at a tiebreaker.
  def standings_tie_lines(notes)
    return [] if notes.blank?

    [ "**Ties** (broken by #{ConferenceTiebreaker::RULE}; never by overall record or points):", *notes.map { |note| "- #{note}" }, "" ]
  end

  def conference_standings_table(teams)
    lines = [ "| Team | Conf | Overall | Conf PF-PA | Overall PF-PA |", "| --- | --- | --- | --- | --- |" ]
    teams.each { |team| lines << conference_standings_row(team) }
    lines << ""
    lines
  end

  def conference_standings_row(team)
    name = "#{team[:rank] ? "##{team[:rank]} " : ''}#{team[:college][:name]}#{team[:coached_by_us] ? ' ⭐' : ''}"
    "| #{name} | #{record_str(team[:conference_wins], team[:conference_losses])} | " \
      "#{record_str(team[:wins], team[:losses])} | #{pf_pa_str(team[:conference_points_for], team[:conference_points_against])} | " \
      "#{pf_pa_str(team[:points_for], team[:points_against])} |"
  end

  def record_str(wins, losses)
    return "—" if wins.nil? && losses.nil?

    "#{wins || 0}-#{losses || 0}"
  end

  def pf_pa_str(points_for, points_against)
    return "—" if points_for.nil? && points_against.nil?

    "#{points_for || 0}-#{points_against || 0}"
  end

  # Each score with the game's standouts (either side), so a rival's result has a name attached ("Troy's quarterback
  # threw for 340 in the upset").
  def conference_scoreboard_lines(results)
    lines = []
    results.each do |game|
      lines << "- #{game[:away][:name]} #{game[:result][:away_score]} @ #{game[:home][:name]} #{game[:result][:home_score]}"
      Array(game[:standouts]).each do |player|
        lines << "  - Standout: #{player[:name]} (#{player[:position]}, #{player[:college]}) — #{PodcastShow.stat_text(player[:stats])}"
      end
    end
    lines << ""
    lines
  end

  # Only rendered when a conference rival actually moved in the poll this
  # week — silent otherwise, per producer note: no filler when there's
  # nothing to report. poll_week_number is the poll the serializer actually
  # compared (week N+1's, or week N's when the post-games poll isn't in yet).
  def conference_top_25_lines(rankings, poll_week_number)
    return [] if rankings.blank?

    poll_label = cfp_poll?(poll_week_number) ? "CFP RANKINGS WATCH" : "TOP 25 WATCH"
    lines = [ "## 🏆 #{poll_label} — AROUND THE #{conference_label.upcase}", "" ]
    rankings.each { |ranking| lines << "- #{ranking[:college][:name]}: #{ranking_line(ranking)}" }
    lines << ""
    lines
  end

  # Only rendered when a conference rival's player actually joined or left
  # the Heisman watch this week — silent otherwise.
  def conference_heisman_lines(candidates)
    return [] if candidates.blank?

    lines = [ "## 🎖️ HEISMAN WATCH — AROUND THE #{conference_label.upcase}", "" ]
    candidates.each do |candidate|
      lines << "- #{candidate[:student][:name]} (#{candidate[:student][:position]}, #{candidate[:college][:name]}): " \
               "#{heisman_status_line(candidate[:status])}"
    end
    lines << ""
    lines
  end

  def heisman_status_line(status)
    case status
    when "added" then "Added to the Heisman watch this week"
    when "dropped" then "Dropped off the Heisman watch"
    else "Still in the Heisman conversation"
    end
  end

  def week_label(week)
    return "the Conference Championship" if week[:conference_championship]
    return week[:name] || "the postseason" if week[:post_season]

    "Week #{week[:number]}"
  end

  def at_a_glance_table(teams, postseason: false)
    lines = [ "## 📊 THIS WEEK AT A GLANCE", "" ]
    lines << (postseason ? "| Team | Record Entering | Result |" : "| Team | Record Entering | Ranking | Result |")
    lines << (postseason ? "| --- | --- | --- |" : "| --- | --- | --- | --- |")
    teams.each do |team|
      record = team[:record_entering_week]
      ranking = postseason ? "" : "#{ranking_line(team[:ranking])} | "
      lines << "| #{team[:college][:name]} | #{record[:wins]}-#{record[:losses]} | #{ranking}#{glance_result(team[:game])} |"
    end
    lines << ""
    lines
  end

  # The full national Top 25 poll released after this week's games (not just
  # conference rivals — see conference_top_25_lines) — silent when that next
  # poll hasn't been entered yet, same convention as every other optional
  # section. From the Week 10 poll on (a Week 9 recap and later) this is the
  # CFP selection committee's ranking, not the regular media poll.
  def top_25_poll_lines(rankings, poll_week_number)
    return [] if rankings.blank?

    heading = cfp_poll?(poll_week_number) ? "## 🏆 CFP RANKINGS (SELECTION COMMITTEE TOP 25)" : "## 🏆 TOP 25 (LATEST MEDIA POLL)"
    lines = [ heading, "" ]
    lines.push(FIRST_CFP_POLL_NOTE, "") if poll_week_number == CFP_RANKINGS_FIRST_POLL_WEEK
    lines << "| Rank | Team | Record | Trend |"
    lines << "| --- | --- | --- | --- |"
    rankings.each { |ranking| lines << top_25_poll_row(ranking) }
    lines << ""
    lines
  end

  def top_25_poll_row(ranking)
    record = ranking[:record]
    name = "#{ranking[:college][:name]}#{ranking[:coached_by_us] ? ' ⭐' : ''}"
    "| ##{ranking[:rank]} | #{name} | #{record[:wins]}-#{record[:losses]} | #{top_25_trend(ranking)} |"
  end

  def top_25_trend(ranking)
    case ranking[:status]
    when "entered_top_25" then "NEW"
    when "moved_up" then "↑#{ranking[:previous_rank] - ranking[:rank]}"
    when "moved_down" then "↓#{ranking[:rank] - ranking[:previous_rank]}"
    else "—"
    end
  end

  # Whichever bowl/CFP matchups were projected going into the NEXT week
  # (see SeasonWeeksSerializer#bowl_projections_for_week for the N+1
  # convention, same as the Top 25 poll above) — silent otherwise, same
  # convention as every other optional section. Only ever present for a
  # handful of weeks (see BowlProjection's doc comment), so this shows up
  # rarely, right when it's actually newsworthy.
  def bowl_projections_lines(projections)
    return [] if projections.blank?

    lines = [ "## 🏆 BOWL PROJECTIONS", "" ]
    lines << "| Bowl | Round | Projected Matchup | Date |"
    lines << "| --- | --- | --- | --- |"
    projections.each { |projection| lines << bowl_projection_row(projection) }
    lines << ""
    lines
  end

  def bowl_projection_row(projection)
    round = projection[:cfp_round].present? ? projection[:cfp_round].tr("_", " ").upcase : "—"
    away = projection[:projected_away] || "TBD"
    home = projection[:projected_home] || "TBD"
    date = projection[:time].present? ? projection[:time].in_time_zone(PodcastShow::TIME_ZONE).strftime("%a %b %-d, %-I:%M %p ET") : "—"
    "| #{projection[:bowl_name]} | #{round} | #{away} @ #{home} | #{date} |"
  end

  def glance_result(game)
    case game[:status]
    when "bye" then "Bye"
    when "scheduled" then "#{opponent_line(game[:opponent])} (upcoming)"
    when "final"
      result = game[:result]
      "#{result[:won] ? 'W' : 'L'} #{result[:team_score]}-#{result[:opponent_score]} #{opponent_line(game[:opponent])}"
    end
  end

  def team_week_section(team, postseason: false)
    record = team[:record_entering_week]
    lines = [ "## #{team[:college][:name]} (Coach: #{team[:coach][:name]})" ]
    scheme_line = coach_scheme_line(team[:coach])
    lines << "*#{scheme_line}*" if scheme_line
    lines << "**Record entering week:** #{record[:wins]}-#{record[:losses]}"
    lines << "**Ranking:** #{ranking_line(team[:ranking])}" unless postseason
    lines << ""

    lines << "### 🏆 Result"
    lines << "- #{game_result_line(team[:game])}"
    lines << ""

    lines.concat(team_stats_lines(team))

    if team[:game][:defining_storyline].present?
      lines << "### 🎯 Defining Storyline"
      lines << "*The storyline of this game as the studio saw it — the main talking point of the segment.*"
      lines << team[:game][:defining_storyline]
      lines << ""
    end

    if team[:game][:narrative_summary].present?
      lines << "### 📖 Narrative"
      lines << team[:game][:narrative_summary]
      lines << ""
    end

    if team[:game][:scoring_summary]
      lines << "### 🏈 Game Events"
      lines << "*Every score#{" and turnover" if team[:game][:scoring_summary]["turnovers"].present?}#{" and onside kick" if team[:game][:scoring_summary]["onside_kicks"].present?}#{", plus the stops on downs, missed field goals, big 4th-down conversions and long gains," if team[:game][:scoring_summary]["key_plays"].present?} in order, read from the game broadcast. Clock times are approximate.*"
      GameScoring::Formatter.quarters(team[:game][:scoring_summary]).each do |heading, plays|
        lines << "**#{heading}**"
        plays.each { |play| lines << "- #{play}" }
      end
      lines << ""
    end

    if team[:game][:offensive_player_of_game] || team[:game][:defensive_player_of_game]
      lines << "### 🌟 Player of the Game"
      if team[:game][:offensive_player_of_game]
        lines << "- **Offense:** #{player_of_game_line(team[:game][:offensive_player_of_game])}"
      end
      if team[:game][:defensive_player_of_game]
        lines << "- **Defense:** #{player_of_game_line(team[:game][:defensive_player_of_game])}"
      end
      lines << ""
    end

    lines.concat(player_of_the_week_lines(team[:players_of_the_week]))
    lines.concat(top_performers_lines(team[:top_performers]))
    # The Heisman is awarded after the conference championships, so a bowl or playoff game has no Heisman angle.
    lines.concat(heisman_in_game_lines(team[:heisman_in_game])) unless postseason
    lines.concat(injury_report_lines(team[:injury_report]))
    lines.concat(recruiting_trail_lines(team[:recruiting_trail]))
    lines.concat(season_stats_lines(team[:season_stats]))

    lines << "### 📅 Next Up"
    lines.concat(next_up_lines(team[:next_game], team[:lingering_injuries], team[:season_outlook]))
    lines << ""
    lines
  end

  def coach_scheme_line(coach)
    parts = []
    parts << "Offensive Scheme: #{coach[:offensive_scheme]}" if coach[:offensive_scheme].present?
    parts << "Defensive Scheme: #{coach[:defensive_scheme]}" if coach[:defensive_scheme].present?
    return nil if parts.empty?

    parts.join(" | ")
  end

  def ranking_line(ranking)
    case ranking[:status]
    when "entered_top_25" then "Just cracked the Top 25 at ##{ranking[:current_rank]}"
    when "dropped_out_of_top_25" then "Fell out of the Top 25 (was ##{ranking[:previous_rank]})"
    when "moved_up" then "##{ranking[:current_rank]} (up from ##{ranking[:previous_rank]})"
    when "moved_down" then "##{ranking[:current_rank]} (down from ##{ranking[:previous_rank]})"
    when "steady" then "##{ranking[:current_rank]} (unchanged)"
    else "Unranked"
    end
  end

  def game_result_line(game)
    case game[:status]
    when "bye"
      "Bye week — no game."
    when "scheduled"
      "#{opponent_line(game[:opponent])} — not yet played."
    when "final"
      result = game[:result]
      outcome = result[:won] ? "W" : "L"
      "#{outcome} #{result[:team_score]}-#{result[:opponent_score]} #{opponent_line(game[:opponent])}"
    end
  end

  # Only rendered for a played game — silent for a bye/scheduled week, same
  # convention as narrative/player-of-the-game. Covers every CollegeGameStat
  # column (grouped into the usual box-score combo rows, e.g. "25/27" for
  # completions/attempts) rather than a curated subset.
  def team_stats_lines(team)
    stats = team[:game][:team_stats]
    if stats.blank?
      return [] unless team[:game][:status] == "final"

      return [ "### 📊 Team Stats", "",
               "No box score for this game: only the final score is known. Don't describe how it went (who led, " \
               "momentum, drives, who was shut down) beyond what this document lists.", "" ]
    end

    team_name = team[:college][:name]
    opponent_name = team[:game][:opponent][:name]

    lines = [ "### 📊 Team Stats", "", "| Stat | #{team_name} | #{opponent_name} |", "| --- | --- | --- |" ]
    team_stats_rows.each do |label, formatter|
      cells = [ stats[:team], stats[:opponent] ].map { |side| side ? formatter.call(side) : "n/a" }
      lines << "| #{label} | #{cells.join(' | ')} |"
    end
    missing = [ (team_name unless stats[:team]), (opponent_name unless stats[:opponent]) ].compact
    lines << "" << "No box score for #{missing.join(' or ')}'s side (an FCS team): don't describe its yardage or how " \
                     "the other side's defense held it, beyond the final score." if missing.any?
    lines << ""
    lines
  end

  def team_stats_rows
    [
      [ "First Downs", ->(s) { s[:first_downs] } ],
      [ "Total Offense", ->(s) { s[:total_offense] } ],
      [ "Total Plays", ->(s) { s[:total_plays] } ],
      [ "Yards / Play", ->(s) { s[:yards_per_play] } ],
      [ "Rushing", ->(s) { "#{s[:rushes]}-#{s[:rushing_yards]}-#{s[:rushing_tds]} TD (#{s[:yards_per_rush]} avg)" } ],
      [ "Passing", ->(s) { "#{s[:passing_completions]}/#{s[:passing_attempts]}-#{s[:passing_yards]}-#{s[:passing_tds]} TD (#{s[:yards_per_pass]} avg)" } ],
      [ "Turnovers", ->(s) { "#{s[:turnovers]} (#{s[:fumbles_lost]} FUM, #{s[:interceptions_thrown]} INT)" } ],
      [ "3rd Down", ->(s) { "#{s[:third_down_conversions]}/#{s[:third_down_attempts]}" } ],
      [ "4th Down", ->(s) { "#{s[:fourth_down_conversions]}/#{s[:fourth_down_attempts]}" } ],
      [ "Red Zone", ->(s) { "#{s[:red_zone_tds]} TD, #{s[:red_zone_field_goals]} FG (#{percentage_line(s[:red_zone_success_percentage])})" } ],
      [ "2-Point Conversions", ->(s) { "#{s[:two_point_conversions]}/#{s[:two_point_attempts]}" } ],
      [ "Punts", ->(s) { s[:punts] } ],
      [ "Punt Return Yards", ->(s) { s[:punt_return_yards] } ],
      [ "Kick Return Yards", ->(s) { s[:kick_return_yards] } ],
      [ "Penalties", ->(s) { "#{s[:penalties]}-#{s[:penalty_yards]} yds" } ],
      [ "Time of Possession", ->(s) { time_of_possession_line(s[:time_of_possession]) } ],
      [ "Points by Quarter", ->(s) { points_by_quarter_line(s) } ],
      [ "Final Score", ->(s) { s[:final_score] } ]
    ]
  end

  # Mirrors TeamDashboardCard.jsx's STAT_LEADER_LABELS so the podcast notes
  # read the same way the dashboard card does.
  SEASON_STAT_LEADER_LABELS = {
    passing: [ "Passing", "Yds" ], rushing: [ "Rushing", "Yds" ], receiving: [ "Receiving", "Yds" ],
    sacks: [ "Sacks", "Sck" ], tackles: [ "Tackles", "Tkl" ], interceptions: [ "INT (Def)", "Int" ]
  }.freeze

  SEASON_TEAM_STAT_LABELS = {
    passing_offense: "Pass Offense", rushing_offense: "Rush Offense",
    passing_defense: "Pass Defense", rushing_defense: "Rush Defense",
    points_per_game: "Points/Game", points_against_per_game: "Points Allowed/Game"
  }.freeze

  SEASON_TEAM_TOTAL_LABELS = {
    passing_offense: "Pass Offense", rushing_offense: "Rush Offense",
    passing_defense: "Pass Defense", rushing_defense: "Rush Defense",
    points_for: "Points For", points_against: "Points Against",
    turnovers: "Turnovers", takeaways: "Takeaways", turnover_margin: "Turnover Margin",
    fumbles_lost: "Fumbles Lost", fumbles_recovered: "Fumbles Recovered",
    sacks: "Sacks", defensive_interceptions: "Interceptions (Taken Away)"
  }.freeze

  # Same season-to-date numbers shown on the dashboard's team card, expanded
  # with multiple leaders per category and season totals — only present from
  # Week 4 on (see SeasonWeeksSerializer::MIN_WEEK_NUMBER_FOR_SEASON_STATS),
  # and silent before either side has any data yet, same convention as the
  # rest of these optional sections.
  def season_stats_lines(season_stats)
    return [] if season_stats.blank?

    lines = season_leaders_lines(season_stats[:stat_leaders])
    lines.concat(season_team_stats_lines(season_stats[:team_stats]))
    lines.concat(season_team_totals_lines(season_stats[:team_totals]))
    lines
  end

  def season_leaders_lines(leaders)
    return [] if leaders.blank?

    lines = [ "### 📈 Season Stat Leaders", "" ]
    SEASON_STAT_LEADER_LABELS.each do |category, (label, unit)|
      entries = leaders[category]
      next if entries.blank?

      lines << "- #{label}: #{entries.map { |entry| season_leader_entry_line(entry, unit) }.join('; ')}"
    end
    lines << ""
    lines
  end

  def season_leader_entry_line(entry, unit)
    "#{entry[:name]} (#{entry[:position]}) — #{entry[:value]} #{unit}"
  end

  def season_team_stats_lines(stats)
    return [] if stats.blank?

    lines = [ "### 📊 Season Team Stats (Per Game)", "" ]
    SEASON_TEAM_STAT_LABELS.each do |key, label|
      lines << "- #{label}: #{stats[key]}" if stats[key]
    end
    lines << ""
    lines
  end

  def season_team_totals_lines(totals)
    return [] if totals.blank?

    lines = [ "### 📋 Season Team Totals", "" ]
    SEASON_TEAM_TOTAL_LABELS.each do |key, label|
      value = totals[key]
      next if value.nil?

      value = format("%+d", value) if key == :turnover_margin
      lines << "- #{label}: #{value}"
    end
    lines << "- Third Down %: #{percentage_line(totals[:third_down_percentage])}" if totals[:third_down_percentage]
    lines << "- Points by Quarter: #{season_points_by_quarter_line(totals[:points_by_quarter])}" if totals[:points_by_quarter]
    lines << ""
    lines
  end

  def season_points_by_quarter_line(quarters)
    parts = [ quarters[:quarter_1], quarters[:quarter_2], quarters[:quarter_3], quarters[:quarter_4] ]
      .map { |points| points || 0 }.join("-")
    overtime = quarters[:overtime]
    overtime.present? && overtime != 0 ? "#{parts}-#{overtime} (OT)" : parts
  end

  def percentage_line(value)
    value.present? ? "#{value}%" : "—"
  end

  def points_by_quarter_line(side)
    quarters = [ side[:points_in_quarter_1], side[:points_in_quarter_2], side[:points_in_quarter_3], side[:points_in_quarter_4] ]
      .map { |points| points || 0 }.join("-")
    overtime = side[:points_in_overtime]
    overtime.present? ? "#{quarters}-#{overtime} (OT)" : quarters
  end

  def time_of_possession_line(seconds)
    return "—" if seconds.blank?

    format("%d:%02d", seconds / 60, seconds % 60)
  end

  def opponent_line(opponent)
    where = opponent[:home] || opponent[:neutral_site] ? "vs" : "@"
    tag = opponent[:user_coached] ? " [fellow user-coached team]" : ""
    # Spelled out both ways: a bare "vs" read as neutral turned a first-round home playoff game into a neutral-site one.
    site = if opponent[:neutral_site] then " (neutral site)"
    elsif opponent[:home] then " (home)"
    else ""
    end
    "#{where} #{opponent[:name]}#{site}#{tag}"
  end

  def next_up_lines(next_game, lingering_injuries, season_outlook)
    lines =
      if next_game
        next_game_pointer_lines(next_game)
      elsif season_outlook
        season_outlook_lines(season_outlook)
      else
        [ "- Nothing scheduled beyond this point yet." ]
      end
    lines.concat(lingering_injury_lines(lingering_injuries))
    lines
  end

  # Shown once a team's season is finished (see
  # SeasonWeeksSerializer#season_outlook_json). Bowl-eligible teams sit and
  # wait for an invite — with the current projection if there is one — and
  # everyone else is done for the year.
  def season_outlook_lines(outlook)
    record = record_str(outlook[:wins], outlook[:losses])
    if (post = outlook[:postseason])
      return [ "- Season over — national champions at #{record}." ] if post[:champion]
      return [ "- Still alive in the College Football Playoff at #{record}; the next game isn't on the schedule yet." ] if post[:cfp_alive]

      return [ "- Season over — finished #{record}." ]
    end
    return [ "- Season over — finished #{record}, short of bowl eligibility." ] unless outlook[:bowl_eligible]

    lines = [ "- Regular season done at #{record} — bowl eligible, waiting to get invited to a bowl." ]
    lines << "  - Currently projected: #{projected_bowl_text(outlook[:projected_bowl])}" if outlook[:projected_bowl]
    lines
  end

  def projected_bowl_text(bowl)
    round = bowl[:cfp_round].present? ? " (#{bowl[:cfp_round].tr('_', ' ').upcase})" : ""
    matchup = bowl[:opponent] ? " #{bowl[:home] ? 'vs' : '@'} #{bowl[:opponent]}" : ""
    "#{bowl[:bowl_name]}#{round}#{matchup}"
  end

  # Just who's next, nothing more: the opponent's record, schedule and
  # scouting report, and any prediction, are saved for the Big Game Breakdown.
  def next_game_pointer_lines(next_game)
    [ "- Week #{next_game[:week_number]} — #{opponent_line(next_game[:opponent])} " \
      "(name the opponent only; the preview and any predictions are saved for #{BigGameBreakdown::SHOW_NAME})" ]
  end

  # The close of the show: when the Big Game Breakdown airs and which games it
  # covers.
  def sign_off_lines
    episode = @data[:next_episode]
    return [] if episode.blank?

    games = episode[:games].map { |game| "#{game[:away]} #{game[:neutral_site] ? 'vs' : '@'} #{game[:home]}" }
    [ "---", "",
      "## 👋 NEXT EPISODE — #{episode[:show].upcase}", "",
      "End the show by telling listeners to catch #{episode[:show]}#{teaser_when(episode)}, where we preview " \
      "Week #{episode[:week_number]}'s games: #{games.join(', ')}. Name the games and nothing more: no analysis, no " \
      "predictions, and no lines.", "" ]
  end

  def teaser_when(episode)
    return "" if episode[:date].blank?

    " on #{Date.parse(episode[:date]).strftime('%A, %B %-d')}"
  end

  # Injuries carried over from an earlier week (see
  # SeasonWeeksSerializer#injury_report_json) get one brief line here rather
  # than a full Injury Report segment — they're still relevant to know
  # about, but already got their moment in the episode they happened in.
  def lingering_injury_lines(injuries)
    return [] if injuries.blank?

    injuries.map { |injury| "  - OLD INJURY, not new news (already covered in an earlier episode; at most a passing mention that he's still out): #{lingering_injury_line(injury)}" }
  end

  def lingering_injury_line(injury)
    status = injury[:status] == "out_for_season" ? "out for the season" : injury[:status].tr("_", " ")
    "#{injury[:name]} (#{injury[:position]}) — #{injury[:description]} (hurt back in Week #{injury[:injured_week_number]}; #{status})"
  end

  # Only rendered when this team actually won a National/Conference Player
  # of the Week award this week — silent otherwise, same convention as
  # every other optional section.
  def player_of_the_week_lines(players_of_the_week)
    return [] unless players_of_the_week[:offensive] || players_of_the_week[:defensive]

    lines = [ "### 🏅 Player of the Week" ]
    lines << "- **Offense:** #{player_of_the_week_line(players_of_the_week[:offensive])}" if players_of_the_week[:offensive]
    lines << "- **Defense:** #{player_of_the_week_line(players_of_the_week[:defensive])}" if players_of_the_week[:defensive]
    lines << ""
    lines
  end

  def player_of_the_week_line(player)
    scope = player[:national] ? "National" : "#{player[:conference]} Conference"
    base = "#{scope} Player of the Week — #{player[:name]} (#{player[:position]})"
    player[:stat_line].present? ? "#{base}: #{player[:stat_line]}" : base
  end

  # Only rendered when this team suffered a NEW injury this week (see
  # SeasonWeeksSerializer#injury_report_json) — silent otherwise, same
  # convention as every other optional section. An injury still active from
  # an earlier week gets a brief mention under Next Up instead (see
  # #lingering_injury_lines), not a full segment revisit.
  def injury_report_lines(injury_report)
    return [] if injury_report.blank?

    lines = [ "### 🚑 Injury Report" ]
    injury_report.each { |injury| lines << "- #{injury_report_line(injury)}" }
    lines << ""
    lines
  end

  def injury_report_line(injury)
    status = injury[:status] == "out_for_season" ? "out for the season" : injury[:status].tr("_", " ")
    role = injury[:starter] ? "starter" : "backup"
    ovr = injury[:overall] ? ", #{injury[:overall]} OVR" : ""
    headline = "#{injury[:name]} (#{injury[:position]}#{ovr}, #{role}) — " \
               "#{injury[:description]} (hurt back in Week #{injury[:injured_week_number]}; #{status})"

    sub_lines = []
    stat_line = injury_season_stats_line(injury[:season_stats])
    sub_lines << "  - Season so far: #{stat_line}" if stat_line
    sub_lines << "  - #{injury_replacement_line(injury)}" if injury[:replacement]

    ([ headline ] + sub_lines).join("\n")
  end

  # "Next up" when the injured player is the starter; when he's a backup the
  # replacement field carries the starter ahead of him instead (see
  # SeasonWeeksSerializer#injury_report_entry_json), so frame it that way.
  def injury_replacement_line(injury)
    replacement = injury[:replacement]
    ovr = replacement[:overall] ? " (#{replacement[:overall]} OVR)" : ""
    label = injury[:starter] ? "Next man up" : "Starter ahead of him"
    "#{label}: #{replacement[:name]}#{ovr}"
  end

  def injury_season_stats_line(season_stats)
    return nil if season_stats.blank?

    parts = []
    if (p = season_stats[:passing])
      rating = p[:rating] ? ", #{p[:rating]} rtg" : ""
      parts << "#{p[:completions]}/#{p[:attempts]} passing, #{p[:yards]} yds, #{p[:tds]} TD, #{p[:interceptions]} INT#{rating}"
    end
    if (r = season_stats[:rushing])
      parts << "#{r[:carries]} car, #{r[:yards]} rush yds, #{r[:tds]} TD (#{r[:avg]} avg)"
    end
    if (rec = season_stats[:receiving])
      parts << "#{rec[:receptions]} rec, #{rec[:yards]} yds, #{rec[:tds]} TD (#{rec[:avg]} avg)"
    end
    if (d = season_stats[:defense])
      defense = []
      defense << "#{d[:tackles]} tkl" if d[:tackles].to_i.positive?
      defense << "#{d[:tfl]} TFL" if d[:tfl].to_i.positive?
      defense << "#{d[:sacks]} sacks" if d[:sacks].to_f.positive?
      defense << "#{d[:interceptions]} INT" if d[:interceptions].to_i.positive?
      parts << defense.join(", ")
    end
    return nil if parts.empty?

    games = season_stats[:games_played]
    "#{parts.join('; ')} in #{games} game#{'s' unless games == 1}"
  end

  # Only rendered when this team signed or got a commitment from at least one recruit that was first
  # recorded in the preview week (see SeasonWeeksSerializer#recruiting_trail_json
  # for the N+1 convention) — silent otherwise, same convention as every
  # other optional section.
  def recruiting_trail_lines(recruiting_trail)
    return [] if recruiting_trail.blank?

    lines = [ "### 🖊️ Recruitment Trail", "_Brief mention only — don't dwell on this section._" ]
    recruiting_trail.each { |recruit| lines << "- #{recruit_line(recruit)}" }
    lines << ""
    lines
  end

  def unsigned_commitment?(recruit)
    %w[verbal committed].include?(recruit[:status])
  end

  # A commitment comes from the weekly snapshot, which doesn't say HS or JUCO, so its status goes in that spot.
  def recruit_line(recruit)
    descriptor =
      if unsigned_commitment?(recruit)
        recruit[:status] == "verbal" ? "verbally committed" : "committed"
      else
        recruit_descriptor(recruit)
      end
    parts = [ "#{recruit[:name]} (#{spoken_position(recruit)}, #{descriptor})" ]
    parts << "#{recruit[:star_rating]}★" if recruit[:star_rating]
    ranks = []
    ranks << "#{ordinalize(recruit[:national_rank])} nationally" if recruit[:national_rank]
    ranks << "#{ordinalize(recruit[:position_rank])} at his position" if recruit[:position_rank]
    if recruit[:state_rank] && recruit[:state].present?
      ranks << "#{ordinalize(recruit[:state_rank])} in #{recruit[:state]}"
    end
    parts << "(#{ranks.join(', ')})" if ranks.any?
    parts << "— NIL #{currency(recruit[:nil_amount])}" if recruit[:nil_amount]
    headline = parts.join(" ")

    sub_lines = recruit_context_lines(recruit[:roster_context])
    return headline if sub_lines.empty?

    ([ headline ] + sub_lines).join("\n")
  end

  def spoken_position(recruit)
    SPOKEN_POSITIONS.fetch(recruit[:position].to_s.upcase.strip, recruit[:position])
  end

  # "HS" / "JUCO (JR)" for a traditional signee, "transfer, JR" for a portal
  # add (class_year is the player's year at his previous school). class_year
  # off the recruiting screen is "HS", "JC (..)", or a plain year — see
  # SignedRecruit.
  def recruit_descriptor(recruit)
    year = recruit[:class_year].to_s.strip
    return year.present? ? "transfer, #{year}" : "transfer" if recruit[:transfer]
    return "JUCO (#{year})" if year.upcase.start_with?("JC")

    "HS"
  end

  # Indented context on the position group the signee is joining — silent
  # when SeasonWeeksSerializer couldn't map his position or the team has no
  # scraped roster there.
  def recruit_context_lines(context)
    return [] if context.blank?

    lines = [ "  - #{recruit_depth_line(context)}" ]
    nil_line = recruit_nil_line(context[:nil_vs_roster])
    lines << "  - #{nil_line}" if nil_line
    lines
  end

  def recruit_depth_line(context)
    base = "#{context[:position_group]}: #{context[:players_in_group]} on the roster now, " \
           "#{context[:returning_next_season]} back next season"

    seniors = context[:seniors_departing]
    if seniors.present?
      shown = seniors.first(3).map do |senior|
        ovr = senior[:overall] ? ", #{senior[:overall]} OVR" : ""
        "#{senior[:name]} (#{senior[:position]}#{ovr})"
      end
      remaining = seniors.size - shown.size
      shown << "+#{remaining} more" if remaining.positive?
      label = seniors.size == 1 ? "senior" : "seniors"
      base += " — replacing graduating #{label} #{shown.join(', ')}"
    else
      base += " (no seniors graduating out of the group)"
    end

    signees = context[:signees_in_group_this_cycle].to_i
    base += "; this class has signed #{signees} to the group" if signees > 1

    base
  end

  # How the signee's NIL number compares to what the position group's
  # veterans are already paid. That baseline skews high (established players
  # out-earn incoming freshmen), so the verdict is framed as relative to the
  # going rate, with a dedicated line for when nobody in the group carries
  # NIL at all. nil when there's nothing to compare.
  def recruit_nil_line(comparison)
    return nil if comparison.blank?

    recruit = currency(comparison[:recruit])
    if comparison[:standing] == "all_unpaid"
      return "NIL #{recruit} — the group's veterans aren't on NIL deals#{comparison[:recruit].zero? ? ' either' : ''}"
    end

    verdict =
      case comparison[:standing]
      when "below" then "a bargain"
      when "above" then "a premium"
      else "right in line"
      end
    "NIL #{recruit} vs. the group's veterans (avg #{currency(comparison[:average])}, " \
      "range #{currency(comparison[:low])}–#{currency(comparison[:high])}) — #{verdict}"
  end

  def currency(amount)
    ActiveSupport::NumberHelper.number_to_currency(amount, precision: 0)
  end

  def ordinalize(number)
    ActiveSupport::Inflector.ordinalize(number)
  end

  def player_of_game_line(player)
    base = "#{player[:name]} (#{player[:position]}, #{player[:college]})"
    player[:stat_line].present? ? "#{base}: #{player[:stat_line]}" : base
  end

  def top_performers_lines(top_performers)
    return [] if top_performers.blank?

    groups = [ top_performers[:team], top_performers[:opponent] ].compact.reject { |group| group[:performers].blank? }
    return [] if groups.empty?

    lines = [ "### ⭐ Top Performers" ]
    groups.each do |group|
      lines << "**#{group[:college][:name]}:**"
      group[:performers].each { |performer| lines << "- #{performer_line(performer)}" }
    end
    lines << ""
    lines
  end

  # Only when a Heisman watch candidate played in this team's game, whether
  # he's ours or the opponent's; silent otherwise.
  def heisman_in_game_lines(candidates)
    return [] if candidates.blank?

    lines = [ "### 🎖️ Heisman Watch In This Game" ]
    candidates.each do |candidate|
      side = candidate[:ours] ? "one of ours" : "the opponent's"
      stat_line = candidate[:stats].map { |key, value| "#{value} #{key.to_s.tr('_', ' ')}" }.join(", ")
      lines << "- #{candidate[:name]} (#{candidate[:position]}, #{candidate[:college][:name]}, #{side}): " \
               "#{stat_line.presence || 'no stats recorded in this game'}"
    end
    lines << "Make it a storyline: did he live up to the Heisman hype, or did the other side's defense (or offense) shut him down?"
    lines << ""
    lines
  end

  def performer_line(performer)
    stat_line = performer[:stats].map { |key, value| "#{value} #{key.to_s.tr('_', ' ')}" }.join(", ")
    "#{performer[:name]} (#{performer[:position]}): #{stat_line}"
  end

  def matchups_table(matchups)
    lines = [ "| Home | Away | Result |", "| --- | --- | --- |" ]
    matchups.each { |m| lines << "| #{m[:home][:name]} | #{m[:away][:name]} | #{matchup_result(m)} |" }
    lines << ""
    lines
  end

  def matchup_result(matchup)
    return "Upcoming" unless matchup[:result]

    "#{matchup[:result][:team_score]} - #{matchup[:result][:opponent_score]}"
  end
end
