# Renders the TeamBreakdownSerializer payload as Markdown, meant for feeding
# into an LLM-based podcast generator (e.g. NotebookLM) rather than JSON.
# Shape of the episode: a "where each team stands" opening, one short segment
# per position room, then a closing where the hosts debate their verdicts.
# It covers the roster after offseason progression only — recruiting classes
# belong to the signing day episode and departures to Portal Preview.
class TeamBreakdownMarkdownPresenter
  # The app never picks one of these — see VERDICT_RULES. Ordered weakest to
  # strongest purely for reference in this file; nothing programmatic depends
  # on the order.
  VERDICT_TAGS = [
    "UNDER CONSTRUCTION — too many rooms are still a work in progress",
    "MOVE-IN READY — livable and sturdy, with a few rooms still to furnish",
    "FULLY FURNISHED — strong rooms nearly everywhere, nothing major missing",
    "PENTHOUSE — the best roster in the building, top-shelf from top to bottom"
  ].freeze

  ROSTER_RULES = [
    "It's the end of April, right after spring practice, and the new season is still ahead (see the broadcast " \
    "date and year at the top). This is the roster AFTER the offseason's progression. It is not a recruiting or portal episode: don't " \
    "discuss recruiting classes or who left (other shows cover those), only the roster as it stands now.",
    "Each room is judged on its STARTERS (quarterback 1, running backs 2, receivers 3, tight end 1, offensive " \
    "line 5, defensive line 4, linebackers 3, secondary 4). Never judge a room by its " \
    "backups. Starter average is shown to one decimal, so a tie really is a tie.",
    "Open every position with the headline (strongest of ours, weakest of ours, most improved), then pick two " \
    "or three storylines for the room and move on. Do not read the tables, and do not cover every team's " \
    "every bullet.",
    "'Vs. last year' compares a room's starters now to the same program's starters a year ago, and the riser " \
    "and faller are the starters whose rating moved most. If no comparison is listed, don't invent one.",
    "ALWAYS say where a player came from when it's listed: 'transferred from X' and 'true freshman'. Mention " \
    "it every time one of those players is named, since it's part of who they are.",
    "A line reading 'Biggest room jump on the roster' or 'Biggest room drop on the roster' marks the room that " \
    "improved the most, or fell the most, for that team from last year. When it appears, make a point of it " \
    "and say what's driving it (a transfer, a graduated starter, a riser).",
    "Last Season's Production is only available for our own teams: the room's top returning producer and the " \
    "top producer who left. Use it for what the team gains and loses. Never quote stats for another school, " \
    "and never invent any.",
    "NIL is shown in dollars with its rank in the conference. Worth a line when spending and results line up " \
    "or clash (a big spender with a weak room, a bargain with a strong one); skip it otherwise.",
    "Besides the conference, rooms, NIL and team ratings are measured against three national yardsticks: all of FBS " \
    "(every school with a roster on file: where a team stands in the whole country), the Power 4 (every ACC, Big 12, " \
    "Big Ten and SEC college) and the Top 25 (the latest poll). A team in one of those groups is " \
    "ranked inside it; a team outside it gets a rank like '8th of 68' that means where it would slot in. Their " \
    "purpose is perspective for coaches with playoff ambitions: a room can be the best in the conference and still " \
    "short of what a playoff team fields, or a dollar figure that looks huge in a smaller conference can be middle " \
    "of the pack nationally. Say which yardstick you mean every time ('in the country' for all of FBS, 'among the " \
    "Power 4', 'among Top 25 teams'), and lead with the conference story, using a national one for the 'but how does " \
    "that travel?' beat. Don't read every cohort for every team. National All-Americans are listed for each position " \
    "from every school, so the hosts can say who the best in the country are.",
    "A team marked 'New conference' is in its first season in its current league. Mention it when the team is " \
    "introduced and wherever 'the conference' comes up for them: its conference record last season was earned in " \
    "the old league, its room 'conference rank' is among new rivals, and it has no history in this league.",
    "The conference line is one beat of context, not a segment. Ratings are only reliable for colleges with a " \
    "roster on file (listed under Data Coverage). Nobody's hidden potential is known, so never speculate about it."
  ].freeze

  VERDICT_RULES = [
    "After the quarterbacks, wrap up the episode with a real debate (no new data, just what's been covered): " \
    "the hosts rank our teams' rosters from worst to best and each " \
    "gives every team a one-line tag picked from: #{VERDICT_TAGS.map { |t| t.split(' — ').first }.join(', ')} " \
    "(strongest). They don't have to agree on the order or a tag — a split verdict is good radio.",
    "Nobody has handed the hosts a ranking and there is no scoreboard: they argue it out from everything " \
    "covered in the show. Real arguments to make: last season's record against the new roster rating (a team " \
    "that won big and now rates low, or the reverse), each team's biggest room jump and drop, how many " \
    "rooms rank near the top or bottom of the conference, and who is leaning on transfers or true " \
    "freshmen. Each host should defend a position and concede a point."
  ].freeze

  def initialize(data)
    @data = data
  end

  def to_markdown
    lines = []
    lines.concat(PodcastShow.directive_lines(show_name: show_name))
    lines.concat(rule_lines("## 🏈 ROSTER BREAKDOWN FORMAT (PRODUCER NOTE, DO NOT READ ALOUD)", ROSTER_RULES + conference_rules))
    lines.concat(rule_lines("## 🏠 VERDICT FORMAT (PRODUCER NOTE, DO NOT READ ALOUD)", VERDICT_RULES))
    lines.concat(PodcastShow.opening_script_lines(show_name: show_name, framing_hint: "the #{year} roster, position by position, right after spring practice"))
    lines.concat(PodcastShow.run_of_show_lines(segments))
    lines << "# 🏈 ROSTER BREAKDOWN: #{show_name} — #{year} SEASON"
    lines << ""
    lines << "> #{timing_note}"
    lines << ""
    lines.concat(data_coverage_section)
    lines.concat(realignment_section)
    lines.concat(standing_section)
    @data[:positions].each { |position| lines.concat(position_section(position)) }
    lines.join("\n")
  end

  private

  def show_name
    @data[:season][:dynasty]
  end

  def year
    @data[:season][:year]
  end

  # Anchors the hosts in time: a concrete date, the new season's year, and
  # which season "last year" means, so they don't treat the previous
  # season's results as this one's or talk as if games have been played.
  def timing_note
    pretty = Date.parse(@data[:broadcast_date]).strftime("%A, %B %-d, %Y")
    "**Broadcast date:** #{pretty} — the end of April, right after spring practice. This is the #{year} season: " \
      "it hasn't started and no #{year} games have been played. 'Last season' and 'last year' mean #{@data[:last_season_year]}. " \
      "Anchor every 'when' reference (this spring, this summer, this fall, the opener) to this date."
  end

  def conferences
    @data[:conferences] || []
  end

  def multiple_conferences? = conferences.size > 1

  # Extra rules when our teams are split across leagues (each is ranked only among its own conference's teams)
  # or all changed leagues at once (one opening beat, not a reminder in every segment).
  def conference_rules
    rules = []
    if multiple_conferences?
      rules << "Our teams play in #{conferences.size} different conferences (#{conferences.to_sentence}). Every " \
               "conference rank, conference average and NIL rank is within that team's OWN league (e.g. '3rd of 18 in the " \
               "SEC'). Never call two of our teams in different leagues 'the conference', never compare their conference " \
               "ranks as if they were one table ('second and third in the conference'), and say 'in the SEC' / 'in " \
               "the Big Ten' rather than 'in the conference' whenever it could be unclear. To compare our teams with " \
               "each other, use starter averages or a national yardstick, which every team shares."
    end
    if @data.dig(:realignment, :all_moved)
      rules << "Every one of our programs changed conferences this offseason (see Conference Realignment). Tell that " \
               "story once, in the opening and Where Each Team Stands: who went where and why. After that it's " \
               "understood: don't re-announce 'first year in the SEC' every segment. Bring it back only when it " \
               "adds something (a room that would have led the old league and is middle of the pack in the new one, " \
               "or a first look at a new rival)."
    end
    rules
  end

  def realignment_section
    realignment = @data[:realignment]
    return [] unless realignment

    lines = [ "## 🔀 CONFERENCE REALIGNMENT", "" ]
    lines << "- #{realignment[:story]}" if realignment[:story]
    realignment[:moves].each { |move| lines << "- #{move[:college]}: #{move[:from]} → #{move[:to]}" }
    lines << ""
    lines
  end

  def rule_lines(title, rules)
    [ title, "", *rules.map { |rule| "- #{rule}" }, "" ]
  end

  def segments
    [ "Where Each Team Stands" ] + @data[:positions].map { |p| p[:position_group] } + [ "Wrap-Up: Ranking Our Rosters" ]
  end

  def data_coverage_section
    coverage = @data[:data_coverage]
    lines = [ "## 📋 DATA COVERAGE (PRODUCER NOTE, DO NOT READ ALOUD)", "" ]
    lines << "> #{coverage[:note]}"
    lines << ">"
    lines << "> **Rosters we have:** #{coverage[:rostered_colleges].join(', ')}"
    (coverage[:national_benchmarks] || {}).each do |cohort, bench|
      lines << "> **National yardstick, #{COHORT_LABELS.fetch(cohort.to_sym)}:** #{bench[:colleges]} colleges with rosters on file"
    end
    lines << "> **Last season on record:** #{coverage[:last_season_available] ? 'yes' : 'no — skip every comparison to last year'}"
    lines << ""
    lines
  end

  # ---- opening: where each team stands -----------------------------------

  def standing_section
    lines = [ "---", "", "## 📍 WHERE EACH TEAM STANDS", "" ]
    @data[:teams].each { |team| lines.concat(standing_lines(team)) }
    lines
  end

  def standing_lines(team)
    ratings = team[:ratings]
    lines = [ "### #{team[:college][:name]} (Coach: #{team[:coach][:name]})" ]
    if team[:new_conference_from]
      lines << "- 🆕 **New conference:** first season in the #{team[:college][:conference]}, after #{team[:new_conference_from]}. " \
               "Last season's record below was played in the #{team[:new_conference_from]}, not the #{team[:college][:conference]}."
    end
    lines << "- Team ratings: #{ratings[:overall] || '—'} overall (#{ratings[:offense] || '—'} offense, #{ratings[:defense] || '—'} defense)" \
             "#{rank_text(ratings[:conference_rank], ", ", " in the #{team[:college][:conference]}")}#{change_text(ratings[:change_from_last_year], ' from last year')}"
    lines << last_season_arc_line(ratings) if ratings[:last_season_start]
    benchmarks = (ratings[:benchmarks] || {}).filter_map do |cohort, bench|
      bench && "would rank #{ordinal(bench[:rank])} of #{bench[:of]} among #{COHORT_LABELS.fetch(cohort.to_sym)} (average #{bench[:cohort_average]})"
    end
    lines << "- Nationally: #{benchmarks.join('; ')}" if benchmarks.any?
    last = team[:last_season]
    lines << "- Last season: #{record(last[:wins], last[:losses])}#{conference_record(last, team[:new_conference_from])}" if last && last[:wins]
    lineup = team[:starting_lineup]
    if lineup[:transfers].positive? || lineup[:true_freshmen].positive? || lineup[:returning].positive?
      lines << "- Starting lineup (#{lineup[:total]} starters across every room): #{lineup[:returning]} returning, " \
               "#{lineup[:transfers]} transfer#{'s' unless lineup[:transfers] == 1}, " \
               "#{lineup[:true_freshmen]} true freshm#{lineup[:true_freshmen] == 1 ? 'an' : 'en'}"
    end
    lines << ""
    lines
  end

  def record(wins, losses)
    "#{wins}-#{losses}"
  end

  # A team that changed leagues earned last season's conference record in the old one, so it's named.
  def conference_record(last, old_conference = nil)
    return "" unless last[:conference_wins]

    " (#{record(last[:conference_wins], last[:conference_losses])} in #{old_conference ? "the #{old_conference}" : 'conference'})"
  end

  # ---- positions -------------------------------------------------------------

  def position_section(position)
    lines = [ "---", "", "## 🎯 #{position[:position_group].upcase}", "" ]
    lines.concat(headline_lines(position))
    position[:our_teams].each { |team| lines.concat(team_room_lines(team)) }
    (position[:conferences] || []).each { |conference| lines.concat(conference_lines(conference)) }
    lines.concat(national_lines(position[:national]))
    lines
  end

  def headline_lines(position)
    lines = []
    lines << "- 💪 **Strongest of ours:** #{headline_team(position[:strongest_of_ours])}" if position[:strongest_of_ours]
    lines << "- ⚠️ **Weakest of ours:** #{headline_team(position[:weakest_of_ours])}" if position[:weakest_of_ours]
    if position[:most_improved]
      lines << "- 📈 **Most improved:** #{position[:most_improved][:college][:name]} (#{signed(position[:most_improved][:change])} vs. last year's starters)"
    end
    lines << ""
    lines
  end

  def headline_team(entry)
    "#{entry[:college][:name]} (#{entry[:starter_average]} starter average#{rank_text(entry[:conference_rank], ', ', in_conference(entry[:college]))})"
  end

  # " in the SEC", or " in the conference" for an older payload without each team's conference.
  def in_conference(college)
    conference = college[:conference]
    conference.present? ? " in the #{conference}" : " in the conference"
  end

  def team_room_lines(team)
    lines = [ "**#{team[:college][:name]}** (Coach: #{team[:coach][:name]})" ]
    if team[:starters].empty?
      return lines + [ "- No rated starters on file.", "" ]
    end

    lines << "- Starters: #{team[:starters].map { |p| starter_text(p) }.join('; ')}"
    lines << "- Starter average #{team[:starter_average]}#{rank_text(team[:conference_rank], ' — ', in_conference(team[:college]))}" \
             "#{last_year_text(team[:last_year])}"
    lines.concat(room_benchmark_lines(team[:benchmarks]))
    lines.concat(room_change_lines(team[:team_biggest_room_change], team[:last_year]))
    lines.concat(mover_lines(team[:movers]))
    lines << "- NIL: #{nil_text(team[:nil_spend], in_conference(team[:college]))}" if team[:nil_spend]
    lines << "- All-Americans: #{team[:all_americans].map { |aa| "#{aa[:name]} (#{honor_label(aa)}#{origin_suffix(aa[:origin])})" }.join(', ')}" if team[:all_americans].any?
    lines.concat(production_lines(team[:last_season_production]))
    lines << ""
    lines
  end

  # "vs. the Power 4 (67 colleges): would rank 8th of 68, 3.2 above their 81.3 average" per cohort.
  def room_benchmark_lines(benchmarks)
    benchmarks.filter_map do |cohort, bench|
      next unless bench

      gap = bench[:our_gap_to_average]
      relation = gap.zero? ? "right at" : "#{gap.abs} #{gap.positive? ? 'above' : 'below'}"
      "- Nationally, vs. #{COHORT_LABELS.fetch(cohort.to_sym)}: would rank #{ordinal(bench[:rank])} of #{bench[:of]}, " \
        "#{relation} their #{bench[:cohort_average]} average; best room is #{bench[:cohort_best][:college][:name]} (#{bench[:cohort_best][:average]})"
    end
  end

  def starter_text(player)
    "#{player[:name]} (#{player[:overall]} OVR, #{player[:class_year]}#{origin_suffix(player[:origin])})"
  end

  # "transferred from X" / "true freshman" — a returning or unknown origin
  # adds nothing worth saying.
  def origin_suffix(origin)
    return "" unless origin

    case origin[:type]
    when "transfer" then ", transferred from #{origin[:from_college]}"
    when "true_freshman" then ", true freshman"
    else ""
    end
  end

  def last_year_text(last_year)
    return "" unless last_year && last_year[:change]
    return " (unchanged from last year's starters)" if last_year[:change].zero?

    " (#{signed(last_year[:change])} vs. last year's starters, who averaged #{last_year[:starter_average]})"
  end

  # A team's best / worst year-over-year room, flagged inside that room's block.
  def room_change_lines(flag, last_year)
    return [] unless flag && last_year && last_year[:change]

    label = flag == :jump ? "Biggest room jump" : "Biggest room drop"
    [ "- #{flag == :jump ? '📈' : '📉'} #{label} on the roster: this room (#{signed(last_year[:change])})" ]
  end

  COHORT_LABELS = { fbs: "all of FBS", p4: "the Power 4", ranked: "the Top 25" }.freeze

  FALLER_THRESHOLD = -3

  def mover_lines(movers)
    lines = []
    riser = movers[:riser]
    lines << "- Biggest riser among the starters: #{mover_text(riser)}" if riser
    faller = movers[:faller]
    lines << "- Biggest drop among the starters: #{mover_text(faller)}" if faller && faller[:overall_change] <= FALLER_THRESHOLD
    lines
  end

  def mover_text(player)
    "#{player[:name]} (#{player[:position]}, #{signed(player[:overall_change])} to #{player[:overall]} OVR#{origin_suffix(player[:origin])})"
  end

  def nil_text(nil_spend, where)
    text = "#{currency(nil_spend[:dollars])} — #{ordinal(nil_spend[:rank])} of #{nil_spend[:of]}#{where} (average #{currency(nil_spend[:conference_average])})"
    national = (nil_spend[:benchmarks] || {}).filter_map do |cohort, bench|
      bench && "#{ordinal(bench[:rank])} of #{bench[:of]} vs. #{COHORT_LABELS.fetch(cohort.to_sym)} (average #{currency(bench[:cohort_average])})"
    end
    national.empty? ? text : "#{text}; nationally it would be #{national.join(', ')}"
  end

  def production_lines(production)
    return [] unless production

    lines = []
    returning = production[:returning_leader]
    lines << "- Last season's top returning producer: #{producer_text(returning)}" if returning
    lost = production[:lost_leader]
    lines << "- Last season's top producer who is gone: #{producer_text(lost)}" if lost
    lines
  end

  def producer_text(producer)
    now = producer[:current_overall] ? ", now #{producer[:current_overall]} OVR #{producer[:current_class_year]}" : ""
    "#{producer[:name]} (#{producer[:position]}) — #{producer[:stat_line]}#{now}"
  end

  def conference_lines(conference)
    lines = [ "**Around the #{conference[:conference]}:**" ]
    if conference[:top_rooms].present?
      lines << "- Best rooms: #{conference[:top_rooms].map { |r| "#{r[:college][:name]} (#{r[:average]})#{r[:coached_by_us] ? ' — ours' : ''}" }.join(', ')}"
    end
    if (best = conference[:best_player])
      lines << "- Best player on file: #{best[:name]}, #{best[:college][:name]} (#{best[:overall]} OVR#{origin_suffix(best[:origin])})#{best[:coached_by_us] ? ' — ours' : ''}"
    end
    if conference[:all_americans].present?
      lines << "- All-Americans: #{conference[:all_americans].map { |aa| "#{aa[:name]} (#{aa[:college][:name]}, #{honor_label(aa)}#{origin_suffix(aa[:origin])})" }.join(', ')}"
    end
    if conference[:nil_leaders].present?
      lines << "- NIL spend leaders: #{conference[:nil_leaders].map { |e| "#{e[:college][:name]} (#{currency(e[:amount])})" }.join(', ')}"
    end
    lines << ""
    lines
  end

  def national_lines(national)
    lines = [ "**Nationally:**" ]
    if national[:all_americans].present?
      lines << "- National All-Americans: #{national[:all_americans].map { |aa| "#{aa[:name]} (#{aa[:college][:name]}, #{honor_label(aa)}#{origin_suffix(aa[:origin])})" }.join(', ')}"
    end
    (national[:cohorts] || {}).each do |cohort, national|
      label = COHORT_LABELS.fetch(cohort.to_sym)
      if national[:top_rooms].present?
        lines << "- Best rooms in #{label}: #{national[:top_rooms].map { |r| "#{r[:college][:name]} (#{r[:average]})" }.join(', ')}"
      end
      if national[:nil_leaders].present?
        lines << "- NIL spend leaders in #{label}: #{national[:nil_leaders].map { |e| "#{e[:college][:name]} (#{currency(e[:amount])})" }.join(', ')}; average #{currency(national[:nil_average])}"
      end
    end
    lines << ""
    lines
  end

  def honor_label(all_american)
    scope = all_american[:national] ? "National" : all_american[:conference]
    tier = all_american[:tier] == 1 ? "1st Team" : "2nd Team"
    preseason = all_american[:preseason] ? "Preseason " : ""
    "#{preseason}#{scope} #{tier}"
  end

  # ---- formatting helpers ----------------------------------------------------

  # " — 2nd of 14 in the conference", or "" when there's no rank.
  def rank_text(rank, prefix, suffix = "")
    return "" unless rank

    "#{prefix}#{'tied for ' if rank[:tied]}#{ordinal(rank[:rank])} of #{rank[:of]}#{suffix}"
  end

  # How last season's rating moved from the first week to the last, and where that leaves this year's team.
  def last_season_arc_line(ratings)
    start = ratings.dig(:last_season_start, :overall)
    finish = ratings.dig(:last_season_end, :overall)
    arc = finish && finish != start ? "started last season at #{start} overall and finished at #{finish} (#{finish > start ? 'up' : 'down'} #{(finish - start).abs} over the year)" : "started and finished last season at #{start} overall"
    from_start = ratings[:change_from_last_season_start]
    now = from_start && from_start != 0 ? "; this year's team is #{from_start.positive? ? 'up' : 'down'} #{from_start.abs} from where last year's began" : ""
    "- Last season's arc: #{arc}#{now}"
  end

  def change_text(change, suffix)
    return "" if change.nil?

    "; #{change.zero? ? 'unchanged' : "#{change.positive? ? 'up' : 'down'} #{change.abs}"}#{suffix}"
  end

  def signed(number)
    number.positive? ? "+#{number}" : number.to_s
  end

  def ordinal(number)
    return "#{number}th" if (11..13).cover?(number % 100)

    "#{number}#{{ 1 => 'st', 2 => 'nd', 3 => 'rd' }.fetch(number % 10, 'th')}"
  end

  def currency(amount)
    return "—" if amount.blank?

    ActiveSupport::NumberHelper.number_to_currency(amount, precision: 0)
  end
end
