module DynastyApi
  # DynastyRewired::Sync reading Dynasty API instead: the same sections, preview JSON and import rules (nothing saved
  # is ever overwritten; see the parent's comment for each section), with Dynasty API's data reshaped into the datasets
  # the translators read (Datasets). What differs:
  #
  #   box_scores - every game Dynasty API has a box score for, CPU-vs-CPU games included (League Pro), players matched
  #                by player key. Only games we don't have stats for are fetched (one call each). AI narratives are
  #                still only written for games a user coach played.
  #   rankings   - one Top 25 per period Dynasty API has seen (no coaches poll, no previous ranks), saved as the media
  #                poll before CFP_FIRST_WEEK and the CFP poll from then on.
  #   portal     - matched by name and the school left (DynastyApi::TransferPortal).
  #
  # And six sections Dynasty Rewired didn't have:
  #
  #   heisman        - the Heisman Watch's top 4 for each week Dynasty API has seen (HeismanWatch)
  #   injuries       - every injured player league-wide, against the game he was hurt in (Injuries)
  #   all_americans  - national and coached conferences' All-American teams, preseason and final (AllAmericans)
  #   team_stats     - every FBS team's season-to-date stats for each week Dynasty API has seen (TeamStats); unlike
  #                    the rest, a week already saved is updated, since the current week's totals grow during the week
  #   recruit_interest - every recruit's top 5 schools, influence and stage for each period Dynasty API has seen
  #                    (RecruitInterest, saved as RecruitSnapshot rows); a saved period is updated like team_stats
  #   bowl_projections - the projected bowl and playoff matchups for the current week (ProjectedBowls)
  class Sync < DynastyRewired::Sync
    BOX_SCORE_THREADS = 4
    EXTRA_SECTIONS = %w[heisman injuries all_americans team_stats recruit_interest bowl_projections].freeze
    SECTIONS = (DynastyRewired::Sync::SECTIONS + EXTRA_SECTIONS).freeze

    def preview
      super.merge(heisman: heisman_json, injuries: injuries_json, all_americans: all_americans_json, team_stats: team_stats_json,
                  recruit_interest: recruit_interest_json, bowl_projections: bowl_projections_json)
    end

    def initialize(season, client: Client.new)
      super
      @datasets = Datasets.new(client, season)
    end

    def apply(sections, narratives: false)
      sections = Array(sections).map(&:to_s)
      # The parent fetches the signing day data from Dynasty Rewired; it's done here, after the signings are saved.
      saved = super(sections - [ "signing_day" ], narratives: narratives)
      if sections.include?("signing_day")
        saved[:signing_day] = DynastyRewired::SigningDayDetails.commit(signing_day_details, @season)
        @season.touch
      end
      saved[:heisman] = HeismanWatch.commit(extra[:heisman]) if sections.include?("heisman")
      # Worked out again now that the results are saved: a game this sync just created (a bowl) may be where he was hurt.
      saved[:injuries] = Injuries.commit(Injuries.new(@client, @season).call) if sections.include?("injuries")
      saved[:all_americans] = AllAmericans.commit(extra[:all_americans][:rows]) if sections.include?("all_americans")
      saved[:team_stats] = TeamStats.commit(extra[:team_stats]) if sections.include?("team_stats")
      saved[:recruit_interest] = RecruitInterest.commit(extra[:recruit_interest], @season) if sections.include?("recruit_interest")
      saved[:bowl_projections] = ProjectedBowls.commit(extra[:bowl_projections]) if sections.include?("bowl_projections")
      @season.touch if (sections & EXTRA_SECTIONS).any?
      @plan = nil
      @extra = nil
      @datasets = Datasets.new(@client, @season)
      saved
    end

    # The narrative pass for games whose stats are already saved (LeagueSync::Auto writes it once the recording is in).
    # => [written, errors]
    def write_narratives_for(games)
      write_narratives(games)
    end

    private

    def plan
      @plan ||= begin
        colleges = DynastyRewired::CollegeLookup.new
        schedule = @datasets.schedule
        awards = @datasets.awards
        recruiting = @datasets.recruiting
        portal = TransferPortal.new(@client.recruits(type: "transfers"), season: @season, colleges: colleges)
        {
          stage: schedule.dig("currentStage", "label"),
          results: week_results(schedule, colleges, DynastyRewired::CfpRounds.new),
          byes: DynastyRewired::ByeWeeks.new(schedule, season: @season, colleges: colleges).call,
          box_scores: box_score_plans(colleges),
          rankings: ranking_plans(@datasets.rankings, colleges),
          recruiting: DynastyRewired::ClassRankings.new(recruiting, season: @season, colleges: colleges).call,
          signings: DynastyRewired::RecruitSignings.new(recruiting, season: @season, colleges: colleges).call,
          awards: DynastyRewired::AwardWinners.new(awards, season: @season, colleges: colleges).call,
          weekly: DynastyRewired::WeeklyAwards.new(awards, season: @season, colleges: colleges).call,
          team_ratings: DynastyRewired::TeamRatings.new(schedule, season: @season, colleges: colleges).call,
          conferences: DynastyRewired::Conferences.new(schedule, season: @season, colleges: colleges).call,
          portal: portal.call,
          signing_day: signing_day_details(portal, colleges)
        }
      end
    end

    def extra
      @extra ||= {
        heisman: HeismanWatch.new(@client, @season, datasets: @datasets).call,
        injuries: Injuries.new(@client, @season, datasets: @datasets).call,
        all_americans: AllAmericans.new(@client, @season, datasets: @datasets).call,
        team_stats: TeamStats.new(@client, @season, datasets: @datasets).call,
        recruit_interest: RecruitInterest.new(@client, @season, datasets: @datasets).call,
        bowl_projections: ProjectedBowls.new(@season, datasets: @datasets).call
      }
    end

    def heisman_json
      extra[:heisman].map do |row|
        { week_number: row.week.number, status: row.status, players: row.players.map { |ss| player_label(ss) },
          saved: row.saved.map { |ss| player_label(ss) }, unmatched: row.unmatched }
      end
    end

    def injuries_json
      result = extra[:injuries]
      { week_number: result.week&.number, already: result.already, unmatched: result.unmatched, no_game: result.no_game,
        new: result.rows.sort_by { |row| [ row.student_season.college_season.college.name, -row.weeks_out ] }.map do |row|
          { player: player_label(row.student_season), description: row.description, weeks_out: row.weeks_out,
            coached: row.student_season.college_season.coach_id.present?, game_week: row.game.week.number }
        end }
    end

    def all_americans_json
      rows = extra[:all_americans][:rows]
      groups = rows.group_by { |row| [ row.preseason, row.national ? "National" : row.conference, row.tier ] }
      { new: rows.count { |row| row.status == :new }, same: rows.count { |row| row.status == :same },
        differs: rows.select { |row| row.status == :differs }.map { |row| player_label(row.student_season) },
        groups: groups.select { |_, list| list.any? { |row| row.status == :new } }.map do |(preseason, scope, tier), list|
          { preseason: preseason, scope: scope, tier: tier, new: list.count { |row| row.status == :new } }
        end,
        unmatched: extra[:all_americans][:unmatched].size }
    end

    def team_stats_json
      extra[:team_stats].map do |week|
        { week_number: week.week.number, status: week.status, teams: week.rows.size,
          new: week.new_rows.size, changed: week.changed_rows.size, unmatched: week.unmatched }
      end
    end

    def recruit_interest_json
      extra[:recruit_interest].map do |period|
        { label: period.label, week_number: period.week&.number, status: period.status, recruits: period.rows.size, changed: period.changed }
      end
    end

    # nil outside the weeks the game projects bowls. `ours`: the coached teams' projected games.
    def bowl_projections_json
      result = extra[:bowl_projections] or return
      coached = @season.college_seasons.where.not(coach_id: nil).pluck(:college_id)
      names = College.where(id: result.rows.flat_map { |row| row.values_at(:home_college_id, :away_college_id) }).pluck(:id, :name).to_h
      ours = result.rows.select { |row| coached.intersect?(row.values_at(:home_college_id, :away_college_id)) }
      { week_number: result.week.number, status: result.status, bowls: result.rows.size, unmatched: result.unmatched,
        ours: ours.map { |row| "#{row[:bowl_name]}: #{names[row[:away_college_id]] || 'TBD'} vs #{names[row[:home_college_id]] || 'TBD'}" } }
    end

    def player_label(student_season)
      "#{student_season.student.name} (#{student_season.position}, #{student_season.college_season.college.name})"
    end

    def signing_day_details(portal = nil, colleges = DynastyRewired::CollegeLookup.new)
      portal ||= TransferPortal.new(@client.recruits(type: "transfers"), season: @season, colleges: colleges).tap(&:call)
      SigningDayDetails.new(portal.matched, season: @season, client: @client, colleges: colleges).call
    end

    # Every played game with a box score that we have a game for but no stats yet, fetched a few at a time.
    def box_score_plans(colleges)
      games = Game.joins(:week).where(weeks: { season_id: @season.id }).includes(:week).to_a
      ours = games.group_by { |game| [ game.home_college_id, game.away_college_id ] }
      with_stats = CollegeGameStat.where(game_id: games.map(&:id)).where.not(total_offense: nil).distinct.pluck(:game_id).to_set

      wanted = @datasets.api_schedule.select { |game| game["played"] && game["has_box_score"] }
      saved, to_fetch = wanted.partition do |api_game|
        home = colleges.find(api_game.dig("home", "team"))
        away = colleges.find(api_game.dig("away", "team"))
        number = DynastyRewired::WeekResults.game_week_number(api_game["displayed_week"])
        matches = home && away ? Array(ours[[ home.id, away.id ]]) : []
        game = matches.one? ? matches.first : matches.find { |g| g.week.number == number }
        game && with_stats.include?(game.id)
      end

      players = @datasets.players_by_key
      fetched = fetch_games(to_fetch)
      fetched.map do |api_game|
        mapped = BoxScoreMapper.new(api_game, season: @season, players_by_key: players, colleges: colleges).call
        label = "#{api_game.dig('away', 'team')} @ #{api_game.dig('home', 'team')}"
        status, reason =
          if mapped.game.nil? then [ :problem, "No game between these teams in this season's schedule" ]
          elsif mapped.unmatched.any? then [ :attention, "Players whose key isn't on their school's roster (import the roster first)" ]
          else [ :new, nil ]
          end
        { box: api_game, mapped: mapped, label: label, status: status, reason: reason }
      end + saved.map { |api_game| { status: :saved, label: "#{api_game.dig('away', 'team')} @ #{api_game.dig('home', 'team')}" } }
    end

    def fetch_games(api_games)
      queue = Queue.new
      api_games.each { |game| queue << game }
      results = Queue.new
      threads = Array.new([ BOX_SCORE_THREADS, api_games.size ].min) do
        Thread.new do
          client = Client.new # a client per thread: its memo isn't shared
          while (api_game = (queue.pop(true) rescue nil))
            results << client.game(api_game["key"], @season.year)
          end
        end
      end
      threads.each(&:join)
      Array.new(results.size) { results.pop }.select { |game| game["box_score"].present? }
    end

    # Narratives only for games a user coach played: a CPU game's box score is saved, but isn't written up.
    def write_narratives(games)
      coached = @season.college_seasons.where.not(coach_id: nil).pluck(:college_id).to_set
      super(games.select { |game| coached.include?(game.home_college_id) || coached.include?(game.away_college_id) })
    end
  end
end
