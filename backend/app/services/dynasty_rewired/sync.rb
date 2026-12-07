module DynastyRewired
  # Compares what Dynasty Rewired has for a season with what's saved here (#preview) and saves the
  # parts of that the user ticked (#apply). Nothing is ever overwritten: a score or Top 25 that
  # disagrees with what's saved is reported, and a box score with a player who can't be matched to
  # exactly one roster spot is held back with the names listed, so it can't be half-imported.
  #
  #   results    - final scores for every game of each week, bowls included (the CPU games' only data); games not
  #                yet played are added to the schedule, and the CPU schools' bye weeks are recorded from it
  #   box_scores - team and player stats for games with a box score (user-team games)
  #   rankings   - the Top 25 for the week: media poll before CFP_FIRST_WEEK, the CFP poll from then on
  #                (every poll the API has for the week is also kept in PollRanking)
  #   recruiting - the national recruiting class rankings, kept current until the class is finalized
  #   signings   - where each high school recruit signed, every school (never moves a saved signing)
  #   awards     - the season's award winners, matched to roster players (never overwrites a saved winner)
  #   weekly     - Players of the Week: national plus the user coaches' conferences, week by week
  #   team_ratings - every school's overall/offense/defense and prestige (EA's numbers; replaces what's saved)
  #   conferences  - every school's conference and division, as the game has them now (replaces what's saved)
  #   portal     - flags every player who entered the transfer portal (matched by Dynasty Rewired player id); uploaded
  #                "transfer" statuses of coached players who never entered become "staying", and
  #                moves uploaded "transfer" statuses of players who never entered to "staying"
  #   signing_day - from next season's rosters, for the coached programs: transfers in (saved as transfer signings)
  #                and high school signees' overalls (filled where blank), for the Signing Day Breakdown
  class Sync
    SECTIONS = %w[results box_scores rankings recruiting signings awards weekly team_ratings conferences portal signing_day].freeze
    CFP_FIRST_WEEK = 10

    def initialize(season, client: Client.new)
      @season = season
      @client = client
    end

    def preview
      {
        league_id: @client.league_id,
        stage: plan[:stage],
        results: results_json,
        box_scores: box_scores_json,
        rankings: rankings_json,
        recruiting: recruiting_json,
        signings: signings_json,
        awards: awards_json,
        weekly: weekly_json,
        team_ratings: team_ratings_json,
        conferences: conferences_json,
        portal: portal_json,
        signing_day: signing_day_json
      }
    end

    # Returns how much of each ticked section was saved; call #preview again for what's left. With narratives: true,
    # each box score imported here also gets the game page's AI narrative summary and players of the game.
    def apply(sections, narratives: false)
      sections = Array(sections).map(&:to_s) & SECTIONS
      saved = {}
      if sections.include?("results")
        saved[:results] = apply_results
        saved[:byes] = ByeWeeks.commit(plan[:byes]) # after the games: a week's slate is what makes "no game" a bye
      end
      if sections.include?("box_scores")
        games = apply_box_scores
        saved[:box_scores] = games.size
        saved[:narratives], saved[:narrative_errors] = write_narratives(games) if narratives
      end
      saved[:rankings] = apply_rankings if sections.include?("rankings")
      saved[:recruiting] = apply_recruiting if sections.include?("recruiting")
      if sections.include?("signings")
        saved[:signings] = RecruitSignings.commit(plan[:signings])
        @season.touch # the dashboard payload is cached on season.updated_at
      end
      saved[:awards] = apply_awards if sections.include?("awards")
      saved[:weekly] = apply_weekly if sections.include?("weekly")
      saved[:team_ratings] = TeamRatings.commit(plan[:team_ratings].rows) if sections.include?("team_ratings")
      saved[:conferences] = Conferences.commit(plan[:conferences].rows) if sections.include?("conferences")
      saved[:portal] = TransferPortal.commit(plan[:portal]) if sections.include?("portal")
      if sections.include?("signing_day")
        # Signings saved just above aren't in the plan yet, and their overalls should land in the same import.
        details = sections.include?("signings") ? signing_day_details(@client.recruiting(@season.year)) : plan[:signing_day]
        saved[:signing_day] = SigningDayDetails.commit(details, @season)
        @season.touch # the dashboard payload is cached on season.updated_at
      end
      @plan = nil
      saved
    end

    private

    def plan
      @plan ||= begin
        colleges = CollegeLookup.new
        schedule = @client.schedule(@season.year)
        awards = @client.awards(@season.year)
        recruiting = @client.recruiting(@season.year)
        {
          stage: schedule.dig("currentStage", "label"),
          results: week_results(schedule, colleges, CfpRounds.new(@client.postseason(@season.year))),
          byes: ByeWeeks.new(schedule, season: @season, colleges: colleges).call,
          box_scores: box_score_plans(@client.box_scores(@season.year), colleges, period_weeks(schedule)),
          rankings: ranking_plans(@client.rankings(@season.year), colleges),
          recruiting: ClassRankings.new(recruiting, season: @season, colleges: colleges).call,
          signings: RecruitSignings.new(recruiting, season: @season, colleges: colleges).call,
          awards: AwardWinners.new(awards, season: @season, colleges: colleges).call,
          weekly: WeeklyAwards.new(awards, season: @season, colleges: colleges).call,
          team_ratings: TeamRatings.new(schedule, season: @season, colleges: colleges).call,
          conferences: Conferences.new(schedule, season: @season, colleges: colleges).call,
          portal: TransferPortal.new(recruiting, season: @season).call,
          signing_day: signing_day_details(recruiting, colleges)
        }
      end
    end

    def signing_day_details(recruiting, colleges = CollegeLookup.new)
      SigningDayDetails.new(recruiting, season: @season, client: @client, colleges: colleges).call
    end

    def week_results(schedule, colleges, rounds)
      schedule["weeks"].filter_map do |week|
        next unless WeekResults.game_week_number(week["label"])

        WeekResults.new(week, season: @season, colleges: colleges, rounds: rounds).call
      rescue ActiveRecord::RecordNotFound
        nil # the API has a week this season doesn't
      end
    end

    # The API's period id (a box score's periodId, the schedule week's id) to our week number: 16 is "Conf
    # Championships" (15), 21 "National Championship" (19).
    def period_weeks(schedule)
      schedule["weeks"].to_h { |week| [ week["id"].to_i, WeekResults.game_week_number(week["label"]) ] }.compact
    end

    def box_score_plans(boxes, colleges, period_weeks = {})
      with_stats = CollegeGameStat.where.not(total_offense: nil).distinct.pluck(:game_id).to_set
      boxes.map do |box|
        week_number = period_weeks[(box["periodId"] || box.dig("game", "periodId")).to_i]
        mapped = BoxScoreMapper.new(box, season: @season, colleges: colleges, week_number: week_number).call
        label = "#{box.dig('game', 'awayName')} @ #{box.dig('game', 'homeName')}"
        status, reason =
          if mapped.game.nil? then [ :problem, "No game between these teams in this season's schedule" ]
          elsif with_stats.include?(mapped.game.id) then [ :saved, nil ]
          elsif mapped.unmatched.any? || mapped.ambiguous.any? then [ :attention, "Players that don't match exactly one roster spot" ]
          else [ :new, nil ]
          end
        { box: box, mapped: mapped, label: label, status: status, reason: reason }
      end
    end

    def ranking_plans(rankings, colleges)
      rankings["weeks"].filter_map do |week|
        number = WeekRankings.week_number(week["stage"]) or next
        poll = number >= CFP_FIRST_WEEK ? "playoff" : "media"
        begin
          result = WeekRankings.new(week, poll: poll, season: @season, colleges: colleges).call
        rescue ArgumentError, ActiveRecord::RecordNotFound => e
          next { week_number: number, poll: poll, status: :unavailable, message: e.message }
        end

        saved = CollegeWeekRanking.where(week: result.week).pluck(:college_id, :ranking).to_h
        incoming = result.rows.to_h { |row| [ row[:college].id, row[:ranking] ] }
        status =
          if result.unmatched.any? || result.rows.size != 25 then :attention
          elsif saved.empty? then :new
          elsif saved == incoming then :saved
          else :differs
          end
        { week_number: number, poll: poll, status: status, result: result }
      end
    end

    def results_json
      weeks = plan[:results].filter_map do |week|
        next if week.new_scores.empty? && week.scheduled.empty? && week.tagged.empty? && week.conflicts.empty? && week.unmatched.empty?

        {
          week_number: week.week_number,
          new_games: week.new_scores.map { |row| row[:game] }.uniq.size,
          scheduled_games: week.scheduled.size,
          tagged_games: week.tagged.size,
          conflicts: week.conflicts.map { |row| { game: row[:label], team: row[:college].name, saved: row[:saved], api: row[:score] } },
          unmatched: week.unmatched.map { |game| "#{game['awayName']} @ #{game['homeName']}" }
        }
      end
      byes = plan[:byes]
      { weeks: weeks, new_games: weeks.sum { |week| week[:new_games] }, scheduled_games: weeks.sum { |week| week[:scheduled_games] }, tagged_games: weeks.sum { |week| week[:tagged_games] },
        bye_weeks: byes.sum { |row| row.week_ids.size }, bye_schools: byes.size }
    end

    def box_scores_json
      by_status = plan[:box_scores].group_by { |item| item[:status] }
      {
        new: Array(by_status[:new]).map { |item| game_json(item) },
        held: Array(by_status[:attention]).map { |item| game_json(item).merge(reason: item[:reason], players: (item[:mapped].unmatched + item[:mapped].ambiguous).map { |p| "#{p[:name]} (#{p[:team]})" }) } +
              Array(by_status[:problem]).map { |item| { label: item[:label], reason: item[:reason], players: [] } },
        saved: Array(by_status[:saved]).size
      }
    end

    def game_json(item)
      game = item[:mapped].game
      {
        game_id: game.id,
        label: item[:label],
        week_number: game.week.number,
        score: item[:mapped].college_stats.map { |stat| stat[:fields][:final_score] }.join("-"),
        player_lines: item[:mapped].player_stats.count { |row| !GameStats::StatFields.empty_line?(row[:fields]) }
      }
    end

    def rankings_json
      plan[:rankings].map do |item|
        json = item.slice(:week_number, :poll, :status, :message)
        next json unless item[:result]

        json.merge(
          top: item[:result].rows.first(5).map { |row| "#{row[:ranking]}. #{row[:college].name}" },
          unmatched_schools: item[:result].unmatched.map { |row| row["school"] },
          continuity_mismatches: item[:result].continuity_mismatches.size
        )
      end
    end

    def recruiting_json
      result = plan[:recruiting]
      by_status = result.rows.group_by { |row| row[:status] }
      {
        stage: result.stage,
        class_year: result.class_year,
        finalized: result.finalized,
        new: Array(by_status[:new]).size,
        changed: Array(by_status[:changed]).size,
        same: Array(by_status[:same]).size,
        top: result.rows.sort_by { |row| row[:entry]["rank"] }.first(5).map { |row| "#{row[:entry]['rank']}. #{row[:college].name}" },
        unmatched_schools: result.unmatched
      }
    end

    # New signings are grouped by school, coached schools first, each school's best recruits first.
    def signings_json
      result = plan[:signings]
      by_status = result.rows.group_by(&:status)
      schools = Array(by_status[:new]).group_by(&:college_season).map do |college_season, rows|
        recruits = rows.map(&:recruit).sort_by { |recruit| recruit[:rank] }
        { team: college_season.college.name, coached: college_season.coach_id.present?, count: recruits.size,
          top: recruits.first(3).map { |recruit| "#{recruit[:name]} (#{recruit[:stars]}★ #{recruit[:position]})" } }
      end
      {
        stage: result.stage,
        week_number: result.week&.number,
        new: Array(by_status[:new]).size,
        same: Array(by_status[:same]).size,
        schools: schools.sort_by { |school| [ school[:coached] ? 0 : 1, -school[:count], school[:team] ] },
        differs: Array(by_status[:differs]).map { |row| { recruit: row.recruit[:name], rank: row.recruit[:rank], school: row.college_season.college.name, saved_with: row.saved_with } },
        unmatched: result.unmatched,
        missing_recruits: result.missing_recruits
      }
    end

    def awards_json
      result = plan[:awards]
      by_status = result.rows.group_by(&:status)
      {
        state: result.state,
        expected: result.expected,
        new: Array(by_status[:new]).map { |row| award_json(row) },
        same: Array(by_status[:same]).size,
        differs: Array(by_status[:differs]).map { |row| award_json(row).merge(saved: row.saved) },
        held: (by_status.slice(:unknown_award, :unmatched_school, :no_player, :several_players).values.flatten).map { |row| award_json(row).merge(reason: AWARD_HOLD_REASONS[row.status]) }
      }
    end

    def portal_json
      result = plan[:portal]
      coached = result.new.select { |row| row[:student_season].college_season.coach_id }
      {
        stage: result.stage,
        entries: result.entries,
        new: result.new.size,
        flagged: result.flagged,
        unmatched: result.unmatched.size,
        coached: coached.sort_by { |row| [ row[:student_season].college_season.college.name, row[:entry]["nationalRank"].to_i ] }.map do |row|
          player = row[:student_season]
          { team: player.college_season.college.name, name: player.student.name, position: player.position, class_year: player.class_year,
            overall: player.overall, stars: row[:entry]["stars"], national_rank: row[:entry]["nationalRank"] }
        end,
        stayed: result.stayed.sort_by { |status| [ status.college_season.college.name, -status.student_season.overall.to_i ] }.map do |status|
          player = status.student_season
          { team: status.college_season.college.name, name: player.student.name, position: player.position, class_year: player.class_year, overall: player.overall }
        end
      }
    end

    def signing_day_json
      result = plan[:signing_day]
      by_status = result.transfers.group_by(&:status)
      {
        available: result.available?,
        message: result.message,
        year: result.year,
        stage: result.stage,
        transfers: {
          new: Array(by_status[:new]).size,
          same: Array(by_status[:same]).size,
          teams: Array(by_status[:new]).group_by(&:college_season).sort_by { |college_season, _| college_season.college.name }.map do |college_season, rows|
            { team: college_season.college.name,
              players: rows.sort_by { |row| -row.previous.overall.to_i }.map do |row|
                { name: row.previous.student.name, position: Rosters::POSITIONS[row.player["positionCode"].to_i] || row.previous.position,
                  from: row.previous.college_season.college.name, overall: row.previous.overall,
                  stars: row.portal_entry&.dig("stars").presence_in(1..5), national_rank: row.portal_entry&.dig("nationalRank") }
              end }
          end
        },
        overalls: {
          new: result.overalls.size,
          already: result.already_rated,
          teams: result.overalls.group_by(&:college_season).sort_by { |college_season, _| college_season.college.name }.map do |college_season, rows|
            { team: college_season.college.name,
              players: rows.sort_by { |row| -row.player["overall"].to_i }.map { |row| { name: row.signed_recruit.name, position: row.signed_recruit.position, overall: row.player["overall"] } } }
          end,
          unmatched: result.unmatched_signees.map { |college_season, recruit| { team: college_season.college.name, name: recruit.name, position: recruit.position } }
        }
      }
    end

    def conferences_json
      result = plan[:conferences]
      changed = result.rows.select { |row| row.status == :changed }.sort_by { |row| row.college_season.college.name }
      {
        captured_at: result.captured_at,
        same: result.rows.count { |row| row.status == :same },
        changed: changed.map do |row|
          saved = row.college_season.slice(:conference, :division).symbolize_keys
          incoming = saved.merge(row.changes.transform_values(&:last))
          { team: row.college_season.college.name, coached: row.college_season.coach_id.present?,
            from: conference_label(saved), to: conference_label(incoming), division_only: !row.changes.key?(:conference) }
        end,
        unmatched: result.unmatched
      }
    end

    def conference_label(values)
      [ values[:conference].presence || "None", values[:division].presence&.then { |division| "(#{division})" } ].compact.join(" ")
    end

    def team_ratings_json
      result = plan[:team_ratings]
      by_status = result.rows.group_by(&:status)
      {
        captured_at: result.captured_at,
        new: Array(by_status[:new]).size,
        same: Array(by_status[:same]).size,
        changed: (Array(by_status[:new]) + Array(by_status[:changed])).sort_by { |row| row.college_season.college.name }.map do |row|
          { team: row.college_season.college.name, coached: row.college_season.coach_id.present?, changes: row.changes.transform_values { |from, to| { from: from, to: to } } }
        end,
        unmatched: result.unmatched
      }
    end

    def weekly_json
      by_status = plan[:weekly].group_by(&:status)
      {
        new: Array(by_status[:new]).group_by { |slot| slot.week.number }.sort.map { |number, slots| { week_number: number, winners: slots.map { |slot| weekly_slot_json(slot) } } },
        same: Array(by_status[:same]).size,
        differs: Array(by_status[:differs]).map { |slot| weekly_slot_json(slot).merge(week_number: slot.week.number, saved: slot.saved) },
        held: by_status.slice(:unmatched_school, :no_player, :several_players).values.flatten.map { |slot| weekly_slot_json(slot).merge(week_number: slot.week.number, reason: AWARD_HOLD_REASONS[slot.status]) }
      }
    end

    def weekly_slot_json(slot)
      { slot: [ slot.national ? "National" : slot.conference.titleize, slot.side ].join(" "), winner: slot.winner, school: slot.school, position: slot.position, stat_line: slot.stat_line }
    end

    AWARD_HOLD_REASONS = {
      unknown_award: "No award with this name here",
      unmatched_school: "School not in your list",
      no_player: "No player with this name on the school's roster",
      several_players: "Several roster players share this name"
    }.freeze

    def award_json(row)
      { award: row.award&.name || "Unknown award", winner: row.winner, school: row.school, position: row.position }
    end

    def apply_results
      rows = plan[:results].flat_map(&:new_scores)
      scheduled = plan[:results].flat_map(&:scheduled)
      tagged = plan[:results].flat_map(&:tagged)
      WeekResults.commit(rows, scheduled, tagged)
      (rows.map { |row| row[:game] } + scheduled.map { |row| row[:game] } + tagged).uniq.size
    end

    def apply_box_scores
      imports = plan[:box_scores].select { |item| item[:status] == :new }
      imports.each do |item|
        mapped = item[:mapped]
        GameStats::CommitService.new(mapped.game).call(
          box_score_screenshot_signed_ids: [], home_screenshot_signed_ids: [], away_screenshot_signed_ids: [],
          narrative: nil, college_stats: mapped.college_stats, player_stats: mapped.player_stats
        )
      end
      imports.map { |item| item[:mapped].game }
    end

    # The same AI pass as the game page's "Generate" button, over the stats just saved. The calls run side by side
    # (one per game); a game whose call fails keeps its stats and is listed so it can be written from its page.
    def write_narratives(games)
      jobs = games.map do |game|
        stats = GameStats::SavedStats.new(game)
        college_stats = stats.college_stats
        player_stats = stats.player_stats
        synthesizer = GameStats::NarrativeSynthesizer.new(home_college: game.home_college, away_college: game.away_college,
                                                          neutral_site: game.neutral_site?)
        thread = Thread.new do
          Rails.application.executor.wrap do
            synthesizer.call(college_stats: college_stats, player_stats: player_stats,
                             additional_context: game.additional_context, scoring_summary: game.scoring_summary)
          end
        rescue StandardError => e
          e
        end
        [ game, thread ]
      end

      errors = []
      jobs.each do |game, thread|
        result = ActiveSupport::Dependencies.interlock.permit_concurrent_loads { thread.value }
        next errors << "#{game.away_college.name} @ #{game.home_college.name}: #{result.message}" if result.is_a?(Exception)

        game.update!(
          narrative_summary: result[:narrative_summary].presence,
          offensive_player_of_game_id: result[:offense_player_of_game_id],
          offensive_player_stat_line: result[:offense_player_stat_line].presence,
          defensive_player_of_game_id: result[:defense_player_of_game_id],
          defensive_player_stat_line: result[:defense_player_stat_line].presence
        )
      end
      [ jobs.size - errors.size, errors ]
    end

    def apply_awards
      rows = plan[:awards].rows
      importable = rows.count { |row| row.status == :new }
      importable - AwardWinners.commit(@season, rows).size
    end

    def apply_weekly
      slots = plan[:weekly]
      importable = slots.count { |slot| slot.status == :new }
      importable - WeeklyAwards.commit(slots).size
    end

    def apply_recruiting
      ClassRankings.commit(@season, plan[:recruiting].rows)
    end

    def apply_rankings
      imports = plan[:rankings].select { |item| item[:status] == :new }
      imports.each { |item| WeekRankings.commit(item[:result].week, item[:result].rows) }
      # The other polls are a straight copy of the API, so a week that has none saved yet gets them even when
      # its Top 25 was already saved (or differs and is left alone).
      with_polls = PollRanking.distinct.pluck(:week_id).to_set
      plan[:rankings].each do |item|
        result = item[:result]
        next unless result && result.polls.any? && !with_polls.include?(result.week.id)

        WeekRankings.commit_polls(result.week, result.polls)
      end
      imports.size
    end
  end
end
