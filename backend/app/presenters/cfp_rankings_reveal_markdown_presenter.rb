# Renders CfpRankingsRevealSerializer's payload as the source document for the CFP Rankings Reveal show: the hosts react
# to one release of the College Football Playoff committee's rankings (the order, the bracket if the season ended
# today, risers and fallers, the chair's explanations from his ESPN interview, the bubble, our teams, and what the
# week ahead could change). Podcast::ShowScriptWriter follows the producer notes and the run-of-show below.
class CfpRankingsRevealMarkdownPresenter
  def initialize(data)
    @data = data
  end

  def to_markdown
    lines = []
    lines.concat(PodcastShow.directive_lines(show_name: show_name))
    lines.concat(PodcastShow.opening_script_lines(show_name: show_name, framing_hint: framing_hint))
    lines.concat(format_note)
    lines.concat(chair_note)
    lines.concat(PodcastShow.run_of_show_lines(segments))
    lines << "# 🏈 #{headline} — #{@data[:season][:year]}"
    lines << ""
    lines.concat(rules_section)
    lines.concat(rankings_section)
    lines.concat(bracket_section)
    lines.concat(title_games_section)
    lines.concat(movement_section)
    lines.concat(chair_section)
    lines.concat(head_to_head_section)
    lines.concat(bubble_section)
    lines.concat(group_race_section)
    lines.concat(our_teams_section)
    lines.concat(week_ahead_section) unless final?
    lines.concat(resumes_section)
    lines.join("\n")
  end

  private

  def show_name = Podcast::ScriptWriter::SHOW_NAME

  def final? = @data[:week][:final]

  def debut? = @data[:week][:debut]

  def media_poll = @data[:media_poll]

  # "the media poll", or "last week's media poll" when this release has none of its own.
  def media_poll_name = media_poll[:same_week] ? "the media poll" : "last week's media poll"

  def chair = @data[:chair]

  def interviewer = @data[:interviewer]

  def headline
    return "THE FINAL COLLEGE FOOTBALL PLAYOFF RANKINGS" if final?
    return "THE FIRST COLLEGE FOOTBALL PLAYOFF RANKINGS" if debut?

    "COLLEGE FOOTBALL PLAYOFF RANKINGS REVEAL (#{@data[:week][:label].upcase})"
  end

  def framing_hint
    return "the final College Football Playoff rankings and the field of twelve that was just set" if final?
    return "the committee's first College Football Playoff rankings of the season" if debut?

    "the College Football Playoff committee's newest rankings"
  end

  # The field is set only in the final rankings; every earlier release is a projection.
  def if_today = final? ? "the field" : "the field if the season ended today"

  def segments
    list = [
      "The Reveal: Twenty-Five Down to One",
      final? ? "The Field of Twelve and the Bracket" : "The Bracket If the Season Ended Today",
      (debut? ? ("The Committee vs. #{media_poll[:same_week] ? 'the' : "Last Week's"} Media Poll" if media_poll) : "Risers and Fallers"),
      "The Chair on ESPN: What Was the Committee Thinking?",
      "Bubble Watch: Last Four In, First Four Out",
      "Our Teams in the Playoff Picture"
    ].compact
    list << (final? ? "The Snubs and the First-Round Games" : "What the Week Ahead Could Change")
    list
  end

  def format_note
    reveal = final? ? "These are the FINAL rankings: the field of twelve is set, nothing is projected any more." :
                      "These rankings are not final: every bracket and bubble in this document is \"if the season ended today\"."
    [
      "## 🎙️ PRODUCER NOTE: SHOW FORMAT (DO NOT READ ALOUD)",
      "> This is a reaction show to the College Football Playoff committee's rankings, released this week. #{reveal}",
      "> - **The Reveal:** Count the Top 25 down from 25 to 1, like a reveal show. Move briskly through 25 to 13 (a few teams " \
      "per turn, with each team's record and a quick note on a big move), then slow down for 12 to 1, a beat on each: the " \
      "record, the movement since the last rankings, and a first reaction. Save the deep explanations for later segments.",
      "> - **The Bracket:** Walk through #{if_today}: the four byes, the four first-round games (the higher seed hosts " \
      "on campus), and who waits in each quarterfinal. Explain the automatic bids, and any team bumped out by an " \
      "automatic qualifier seeded at the bottom. The rules are in THE PLAYOFF RULES; follow them exactly.",
      (debut? ? debut_comparison_note :
                "> - **Risers and Fallers:** The biggest moves up and down, the new arrivals and the teams that dropped out, each " \
                "tied to the result that caused it (the résumés have every game)." \
                "#{media_poll ? ' Mention the media-poll disagreements here too.' : " #{NO_MEDIA_POLL}"}"),
      "> - **The Chair on ESPN:** See the next producer note. This is the heart of the show: the surprises, and whether the " \
      "committee's reasons hold up.",
      "> - **Bubble Watch:** The last four teams in and the first four out, each with its best win, its losses and what " \
      "is left on its schedule, plus the race for the one automatic bid outside the power conferences.",
      "> - **Our Teams:** Every team coached by one of our rivals (OUR TEAMS): where it sits, whether it is in, and what it " \
      "needs from here#{final? ? ' (or how it got in or missed out)' : ''}.",
      (final? ? "> - **The Snubs and the First-Round Games:** Who has the best case that it got left out, which seeding " \
                "call will be argued about all offseason, and the first-round games the hosts most want to see. End with the sign-off." :
                "> - **What the Week Ahead Could Change:** The games in THE WEEK AHEAD, biggest stakes first: what each result " \
                "would do to the bracket, the byes and the bubble, and the upset alerts. Lines may be said in plain words (\"a " \
                "touchdown favorite\"). Talk in scenarios (\"if Marshall wins, ...\"), never announce a result. End with the sign-off."),
      "> - **Automatic bids:** follow THE PLAYOFF RULES exactly. A power conference's bid belongs only to the team that wins " \
      "its title game; before that game is played no team has it, and the bracket's bid holder is a projection. No title " \
      "game outside the power conferences awards a bid. Never say a game is a rematch unless the document says REMATCH, " \
      "and never say two teams \"meet again\" or \"see each other again\" unless the document says they already played.",
      "> - **Byes and the bracket:** a team with a first-round bye does not play in the first round. Two teams can meet " \
      "only where THE FIELD OF TWELVE puts them: a bye team and a first-round team meet no earlier than the quarterfinal, " \
      "and only if the first-round team wins. When a conference champion outside the power conferences is left out of the " \
      "field (it is ranked below the bid holder), say once in The Bracket that its title earns no bid, and do not tease " \
      "it with \"we will get to that\" unless the later segment really does.",
      "> - **Quality wins and losses** are judged against THESE rankings, the way the committee does: a win over a team " \
      "ranked today counts, no matter what that team was ranked when they played. A bad loss is a loss to an unranked " \
      "team with a .500 record or worse.",
      "> - **Stick to the document.** Use only facts, records, scores and counts that are written here (earlier seasons come " \
      "only from the league history), and no numbers you work out yourself. Counts come from " \
      "the lists (OUR TEAMS has every record: count its teams with winning records before saying \"three of four\"), and a " \
      "résumé's W and L are the truth: a game marked L is a loss, never a win. When you say how many teams share a spot " \
      "(\"three SEC teams in a row\"), count them in THE RANKINGS. \"Biggest fallers\" means teams still ranked; a team that " \
      "dropped out is a separate item.",
      "> - Say ranks and records in words (\"number seven\", \"twelve and oh\"). The opponents' winning percentage is " \
      "backstage: say \"one of the toughest schedules in the Top 25\", never a percentage.",
      ""
    ]
  end

  NO_MEDIA_POLL = "There is no media poll in this document: do not mention one or guess where it has a team.".freeze

  def debut_comparison_note
    intro = "This is the first release, so there is no movement yet: never say the committee moved a team up or down."
    return "> - **First release:** #{intro} #{NO_MEDIA_POLL}" unless media_poll
    if media_poll[:same_week]
      return "> - **The Committee vs. the Media Poll:** #{intro} Compare the committee's order with the media poll the same " \
             "week (CFP VS. MEDIA POLL): where did the committee disagree, and why?"
    end

    "> - **The Committee vs. Last Week's Media Poll:** #{intro} Compare the committee's order with the #{media_poll[:label]} " \
      "media poll (CFP VS. LAST WEEK'S MEDIA POLL), the last one we have. It came out BEFORE the #{media_poll[:label]} games, so always " \
      "call it \"last week's media poll\" and never say the media has a team at that spot now. Each team's latest " \
      "result is listed: say when a loss or a win explains the difference, and save the debate for the ones it doesn't."
  end

  def chair_note
    [
      "## 🎙️ PRODUCER NOTE: THE CHAIR'S INTERVIEW (DO NOT READ ALOUD)",
      "> After the rankings came out, #{chair}, the chair of the College Football Playoff selection committee, sat down " \
      "with #{interviewer} on ESPN to explain them. THE CHAIR ON ESPN lists what he said, topic by topic.",
      "> - The hosts report what he said (\"#{chair} told #{interviewer} the committee valued...\") and can quote a short " \
      "phrase, then react: agree, pick it apart, or call out what he didn't say.",
      "> - Where a topic is marked **THE RÉSUMÉ SAYS OTHERWISE**, the chair leaned on the committee's eye test while the " \
      "other team has the stronger case on paper. That is the debate: one host tries to explain what the committee saw, " \
      "the other is not buying it.",
      "> - Never put words in his mouth beyond these points, and never make up his tone or a moment from the interview.",
      ""
    ]
  end

  # ---- sections ----------------------------------------------------------------------

  def rules_section
    [ "## THE PLAYOFF RULES", *@data[:rules].map { |rule| "- #{rule}" }, "" ]
  end

  def rankings_section
    lines = [ "## THE RANKINGS: #{@data[:week][:label].upcase} RELEASE" ]
    lines << "> Previous rankings: #{@data[:previous_label]}." if @data[:previous_label] && !debut?
    @data[:rankings].each do |team|
      parts = [ "**#{team[:rank]}. #{team[:name]}** (#{team[:record]}, #{team[:conference]} #{team[:conference_record]})" ]
      parts << movement(team) unless debut?
      parts << (team[:media_rank] ? "#{media_poll_name.delete_prefix('the ')}: #{team[:media_rank]}" : "unranked in #{media_poll_name}") if media_poll
      parts << (team[:seed] ? "seed #{team[:seed]}, #{team[:field_status]}" : "out of the field")
      parts << "coached by our rival #{team[:coach]}" if team[:coached_by_us]
      lines << "- #{parts.join(' · ')}"
    end
    lines << ""
  end

  def movement(team)
    prev = team[:previous_rank]
    return "NEW to the rankings" unless prev
    return "no change" if prev == team[:rank]

    prev > team[:rank] ? "up #{prev - team[:rank]} (was #{prev})" : "down #{team[:rank] - prev} (was #{prev})"
  end

  def seed_text(line) = line ? "No. #{line[:seed]} seed #{line[:name]} (ranked #{line[:rank] || 'unranked'}, #{line[:record]})" : "TBD"

  def bracket_section
    field = @data[:field]
    lines = [ "## #{final? ? 'THE FIELD OF TWELVE' : 'THE BRACKET IF THE SEASON ENDED TODAY'}" ]
    if field[:projected]
      lines << "> The conference title games haven't been played yet, so NO team holds an ACC, Big Ten, Big 12 or SEC automatic " \
               "bid. Each bid goes to the winner of that conference's title game; until then this bracket slots the conference's " \
               "highest-ranked team into the spot as a stand-in. Say \"projected\" or \"if the season ended today\", never that a " \
               "team \"has\" or \"holds\" a power-conference bid."
    end
    lines << "**Automatic bids:**"
    field[:automatic_bids].each do |bid|
      lines << "- #{bid[:projected] ? 'PROJECTED, not won yet: ' : ''}#{bid[:bid]}: #{bid[:name]} (#{bid[:rank] ? "No. #{bid[:rank]}" : 'unranked'}, #{bid[:record]})"
    end
    lines << "**First-round byes:**"
    field[:byes].each { |line| lines << "- #{seed_text(line)}" }
    lines << "**First round (on the higher seed's campus):**"
    field[:first_round].each do |game|
      lines << "- #{seed_text(game[:away])} at #{seed_text(game[:home])}. #{game[:meeting] ? "REMATCH: #{game[:meeting]}." : 'They have not played this season.'} " \
               "The winner plays #{seed_text(game[:next_opponent])}, who has a first-round bye, in the quarterfinal."
    end
    lines << "**Quarterfinals:**"
    field[:quarterfinals].each do |qf|
      rematch = qf[:possible_rematches].any? ? " Possible rematch: #{qf[:possible_rematches].join('; ')}." : ""
      lines << "- #{seed_text(qf[:waiting])} plays the winner of #{qf[:winner_of]}.#{rematch}"
    end
    lines << "**Semifinals:** #{field[:semifinals].join('; ')}."
    field[:seeded_below_rank].each { |team| lines << "- Seeded at the bottom: No. #{team[:rank]} #{team[:name]} (#{team[:bid]}), ranked outside the top 12." }
    field[:bumped].each { |team| lines << "- **Bumped out:** No. #{team[:rank]} #{team[:name]} (#{team[:record]}) is in the top 12 but misses the field because of an automatic qualifier." }
    lines << ""
  end

  def title_games_section
    games = @data[:title_games] || []
    return [] if games.empty?

    lost_but_in = games.count { |g| g[:loser][:seed] }
    lines = [ "## THE CONFERENCE TITLE GAMES (results)" ]
    lines << "> Only the ACC, Big Ten, Big 12 and SEC title games handed out an automatic bid, to the winner. Losing a title " \
             "game does not by itself knock a team out of the field: #{lost_but_in} of the #{games.size} losers #{lost_but_in == 1 ? 'is' : 'are'} still in it."
    games.each do |g|
      stakes = g[:power] ? "#{g[:winner][:name]} wins the #{g[:conference]}'s automatic bid." : "No automatic bid was at stake."
      lines << "- **#{g[:conference]}:** #{title_team_text(g[:winner])} beat #{title_team_text(g[:loser])} #{g[:score]}. #{stakes} " \
               "#{g[:winner][:name]}: #{title_status(g[:winner])}. #{g[:loser][:name]}: #{title_status(g[:loser])}."
    end
    lines << ""
  end

  def title_team_text(team) = "#{team[:rank] ? "No. #{team[:rank]} " : ''}#{team[:name]} (#{team[:record]})"

  def title_status(team)
    return "in the field as the No. #{team[:seed]} seed, #{team[:bid]}" if team[:seed]

    team[:rank] ? "out of the field at No. #{team[:rank]}" : "unranked, out of the field"
  end

  def movement_section
    movers = @data[:movers]
    lines = []
    unless debut?
      lines << "## RISERS AND FALLERS (since the #{@data[:previous_label]} rankings)"
      lines << "**Biggest risers:**"
      lines.concat(mover_lines(movers[:risers]) { |m| "up #{m[:change]}: #{m[:name]} to No. #{m[:rank]} (was #{m[:previous_rank]})" })
      lines << "**Biggest fallers:**"
      lines.concat(mover_lines(movers[:fallers]) { |m| "down #{-m[:change]}: #{m[:name]} to No. #{m[:rank]} (was #{m[:previous_rank]})" })
      lines << "**New to the rankings:**"
      lines.concat(mover_lines(movers[:new]) { |m| "#{m[:name]} at No. #{m[:rank]}" })
      lines << "**Dropped out:**"
      lines.concat(mover_lines(movers[:dropped]) { |m| "#{m[:name]} (was No. #{m[:previous_rank]}, now #{m[:record]})" })
      lines << ""
    end
    return lines unless media_poll

    lines << if media_poll[:same_week]
      "## CFP VS. MEDIA POLL (same week)"
    else
      "## CFP VS. LAST WEEK'S MEDIA POLL (#{media_poll[:label]}'s, from before the #{media_poll[:label]} games)"
    end
    if @data[:media_gaps].empty?
      lines << "- No big disagreements between the committee and #{media_poll_name}."
    else
      @data[:media_gaps].each do |gap|
        lines << "- #{gap[:name]}: committee #{gap[:cfp] ? "No. #{gap[:cfp]}" : 'unranked'}, #{media_poll[:same_week] ? 'media' : "last week's media poll"} #{gap[:media] ? "No. #{gap[:media]}" : 'unranked'} (#{gap[:note]})#{media_gap_result(gap)}"
      end
    end
    lines << ""
  end

  # What the team did between last week's media poll and this release.
  def media_gap_result(gap)
    return "" if media_poll[:same_week]

    last_week_text(gap[:last_week])
  end

  def mover_lines(list)
    return [ "- None." ] if list.empty?

    list.map do |m|
      "- #{yield(m)}#{last_week_text(m[:last_week])}"
    end
  end

  def last_week_text(games)
    last = games.map { |g| "#{g[:result] == 'W' ? 'beat' : 'lost to'} #{opponent_text(g)} #{g[:score]}" }
    last.any? ? "; last week: #{last.join(', ')}" : "; did not play last week"
  end

  def opponent_text(game)
    rank = game[:opponent_rank] ? "No. #{game[:opponent_rank]} " : ""
    "#{rank}#{game[:opponent]} (#{game[:opponent_record]})"
  end

  def chair_section
    lines = [ "## THE CHAIR ON ESPN: #{chair.upcase} WITH #{interviewer.upcase}" ]
    @data[:chair_remarks].each do |topic|
      c = topic[:comparison]
      lines << "### #{topic[:topic]}: No. #{c[:higher_rank]} #{c[:higher]} over No. #{c[:lower_rank]} #{c[:lower]}"
      if c[:favors_higher].any?
        lines << "- #{chair} said what put #{c[:higher]} ahead is that it has #{sentence(c[:favors_higher])}."
      else
        lines << "- #{chair} said the committee saw the two teams as very close and that #{c[:higher]} passed the eye test: how it plays, more than any one number."
      end
      lines << "- He acknowledged that #{c[:lower]} has #{sentence(c[:favors_lower])}." if c[:favors_lower].any?
      lines << "- **THE RÉSUMÉ SAYS OTHERWISE:** on paper #{c[:lower]} has the stronger case here." if c[:eye_test]
    end
    lines << ""
  end

  def sentence(items)
    items.size <= 1 ? items.first.to_s : "#{items[0..-2].join(', ')} and #{items.last}"
  end

  def head_to_head_section
    lines = [ "## HEAD-TO-HEAD: RANKED BELOW A TEAM IT BEAT" ]
    if @data[:head_to_head].empty?
      lines << "- None: every ranked team that won a head-to-head game is ranked above the team it beat."
    else
      @data[:head_to_head].each do |pair|
        lines << "- No. #{pair[:winner_rank]} #{pair[:winner]} beat No. #{pair[:loser_rank]} #{pair[:loser]} #{pair[:score]} (#{pair[:week]}, #{pair[:site]}) but is ranked below them."
      end
    end
    lines << ""
  end

  def bubble_section
    lines = [ "## BUBBLE WATCH" ]
    { "Last four in (the last at-large teams in the field, last one in first)" => :last_four_in,
      "First four out" => :first_four_out }.each do |title, key|
      lines << "**#{title}:**"
      @data[:bubble][key].each do |team|
        lines << "- No. #{team[:rank]} #{team[:name]} (#{team[:record]}, #{team[:conference]}). Best win: #{team[:best_win] || 'none'}. " \
                 "Losses: #{team[:losses].any? ? team[:losses].join('; ') : 'none'}. #{remaining_text(team[:remaining])}"
      end
    end
    lines << ""
  end

  def remaining_text(games)
    return "Regular season finished." if games.empty?

    "Still to play: #{games.map { |g| upcoming_text(g) }.join('; ')}."
  end

  def upcoming_text(game)
    rank = game[:opponent_rank] ? "No. #{game[:opponent_rank]} " : ""
    where = game[:site] == "neutral site" ? "vs" : (game[:site] == "home" ? "vs" : "at")
    "#{game[:week]} #{where} #{rank}#{game[:opponent]} (#{game[:opponent_record]})#{game[:conference_title_game] ? ', conference title game, neutral site' : ''}"
  end

  def group_race_section
    lines = [ "## THE RACE FOR THE AUTOMATIC BID OUTSIDE THE POWER CONFERENCES" ]
    lines << "> Only one team from the American, Conference USA, the MAC, the Mountain West, the Pac-12 and the Sun Belt gets " \
             "the automatic bid: the highest-ranked team among them, whether or not it wins its conference. Every other team " \
             "from those conferences gets in the same way as everyone else, at-large: by staying inside the top 12 once the " \
             "automatic bids are placed. It does not need to pass the bid holder. The only catch is that each automatic " \
             "qualifier ranked outside the top 12 takes a spot, bumping the lowest-ranked at-large team out. A team ranked " \
             "well outside the top 12 has no way in, even if it wins its conference."
    @data[:group_race].each do |team|
      status = if team[:holds_bid] then "holds the automatic bid"
      elsif team[:in_field] then "in the field at-large"
      else "out of the field"
      end
      title = team[:title_game]
      title_text = if title.nil? then "not in its conference title game"
      elsif title[:result] then "#{title[:result][:result] == 'W' ? 'won' : 'lost'} its conference title game against #{title[:opponent]} #{title[:result][:score]}"
      else "plays #{title[:opponent_rank] ? "No. #{title[:opponent_rank]} " : ''}#{title[:opponent]} in its conference title game"
      end
      lines << "- No. #{team[:rank]} #{team[:name]} (#{team[:record]}, #{team[:conference]}): #{status}; #{title_text}."
    end
    lines << ""
  end

  def our_teams_section
    lines = [ "## OUR TEAMS (coached by our rivals)" ]
    @data[:coached].each do |team|
      place = team[:rank] ? "No. #{team[:rank]}" : "unranked"
      field = team[:seed] ? "in #{if_today} as the No. #{team[:seed]} seed, #{team[:field_status]}" : "out of #{if_today}"
      lines << "- **#{team[:name]}** (coach #{team[:coach]}): #{place}, #{team[:record]} (#{team[:conference]} #{team[:conference_record]}), #{field}. " \
               "#{remaining_text(team[:remaining])}"
    end
    lines << ""
  end

  def week_ahead_section
    lines = [ "## THE WEEK AHEAD: GAMES THAT CAN CHANGE THE RANKINGS" ]
    lines << "> Matchups only: these games have not been played yet."
    titles = @data[:week_ahead].select { |game| game[:title_game] }
    if titles.any?
      power = titles.count { |game| game[:power_title_game] }
      lines << "> #{titles.size} conference title games. Only #{power} of them (the ACC, Big Ten, Big 12 and SEC) hand out an " \
               "automatic bid, to the winner. The other #{titles.size - power} decide a conference title and nothing else for the " \
               "playoff: they matter only through what they do to the rankings."
    end
    if @data[:week_ahead].empty?
      lines << "- No games with ranking stakes before the next rankings."
    end
    @data[:week_ahead].each do |game|
      title = game[:title_game] ? "#{game[:title_game]} (neutral site): " : ""
      sep = game[:neutral] ? "vs" : "at"
      lines << "- **#{game[:week]}: #{title}#{matchup_text(game[:away])} #{sep} #{matchup_text(game[:home])}**" \
               "#{game[:line] ? ". Line: #{game[:line]}" : ''}#{game[:upset_alert] ? ". UPSET ALERT: #{game[:upset_alert]}" : ''}."
      lines << "  - #{game[:meeting] ? "REMATCH: #{game[:meeting]}" : 'First meeting this season'}."
      lines << "  - Stakes: #{game[:stakes].join('; ')}."
    end
    lines << ""
  end

  def matchup_text(team)
    "#{team[:rank] ? "No. #{team[:rank]} " : ''}#{team[:name]} (#{team[:record]})"
  end

  # Every ranked team, then any coached team outside the Top 25: the full schedule, judged against these rankings.
  def resumes_section
    lines = [ "## TEAM RÉSUMÉS (every game, opponents' ranks as of THIS release)" ]
    teams = @data[:rankings] + @data[:coached].reject { |team| team[:rank] }
    teams.each do |team|
      r = team[:resume]
      lines << "### #{team[:rank] ? "No. #{team[:rank]} " : ''}#{team[:name]} (#{team[:record]}, #{team[:conference]} #{team[:conference_record]})"
      summary = [
        "Wins over teams ranked today: #{r[:top_25_wins]} (#{r[:top_10_wins]} in the top 10)",
        "wins over teams with winning records: #{r[:winning_record_wins]}",
        "best win: #{r[:best_win] || 'none'}",
        "quality losses: #{r[:quality_losses].any? ? r[:quality_losses].join('; ') : 'none'}",
        "bad losses: #{r[:bad_losses].any? ? r[:bad_losses].join('; ') : 'none'}",
        "schedule strength: #{sos_words(r[:sos_rank])}#{r[:fcs_games].positive? ? " (#{r[:fcs_games]} FCS opponent#{'s' if r[:fcs_games] > 1})" : ''}",
        "games against power-conference teams: #{r[:power_opponents]}",
        "average margin of victory (points scored minus points allowed, per game): #{r[:average_margin]} points"
      ]
      lines << "- #{summary.join('. ')}."
      r[:games].each do |game|
        lines << "  - #{game[:week]} (#{game[:site]}): #{game[:result]} #{game[:score]} vs #{opponent_text(game)}#{game[:conference_title_game] ? ', conference title game' : ''}"
      end
      team[:remaining].each { |game| lines << "  - Up next: #{upcoming_text(game)}" }
    end
    lines << ""
  end

  def sos_words(rank)
    return "not ranked against the Top 25" unless rank

    "number #{rank} of the 25 ranked teams (1 = toughest)"
  end
end
