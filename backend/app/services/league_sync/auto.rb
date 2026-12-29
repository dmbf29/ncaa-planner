module LeagueSync
  # Local-only: the League Sync page's import, run on its own (rake league_sync:auto, from launchd every 10 minutes and
  # from tools/scouting/scout_watch.py as soon as a recording is scanned). Each run looks at where things stand and does
  # whatever is due, so it doesn't matter whether a game's box score or its stream recording comes in first, or how
  # many runs were missed while the Mac slept:
  #
  #   1. import  - when Dynasty API has synced since the last run, every section in SECTIONS (box scores for every game,
  #                coached ones included, but no narratives here). Existing players' ratings are updated once per game
  #                week (no players are created). Signings, the portal and signing day stay on the page.
  #   2. attach  - a game a user coach played that has its box score but no recording gets the recording whose final score
  #                matches (GameScoring::Inbox's score match: that coach's channel, scanned, not attached elsewhere). With
  #                two (both coaches streamed), the one whose play log adds up wins, then the longer one. Attaching starts
  #                the highlights / YouTube / Discord run, as the game page does. A recording attached by hand before the
  #                box score (provisional) is rebuilt against it.
  #   3. narrate - once a coached game has its box score and its recording, its narrative is written, once. A game whose
  #                recording hasn't come NO_RECORDING_WAIT after its box score is written without one.
  #
  # AUTO_SYNC=0 turns it off. What each run did is kept in STATE for the League Sync page (LeagueSync::Auto.status).
  class Auto
    SECTIONS = %w[results box_scores rankings recruiting awards weekly team_ratings conferences heisman injuries all_americans
                  team_stats recruit_interest bowl_projections].freeze
    NO_RECORDING_WAIT = 4.hours
    NARRATIVE_ATTEMPTS = 3
    STATE = Rails.root.join("tmp", "league_auto", "state.json")
    LOCK = Rails.root.join("tmp", "league_auto", "run.lock")
    RECENT_RUNS = 20

    Busy = Class.new(StandardError)

    def self.enabled?
      ENV["AUTO_SYNC"] != "0"
    end

    # Runs the block holding the same lock as an automatic run, so the page's import and a run never write at once.
    # Raises Busy when a run holds it.
    def self.exclusively
      FileUtils.mkdir_p(LOCK.dirname)
      File.open(LOCK, File::RDWR | File::CREAT) do |file|
        raise Busy, "An automatic sync is running right now; try again in a minute." unless file.flock(File::LOCK_EX | File::LOCK_NB)

        yield
      end
    end

    def self.status
      state = read_state
      { enabled: enabled?, runs: Array(state["runs"]).last(5).reverse }
    end

    def self.read_state
      STATE.exist? ? JSON.parse(STATE.read) : {}
    rescue JSON::ParserError
      {}
    end

    def initialize(season = Season.order(:year).last, client: DynastyApi::Client.new, dry_run: false, force: false, log: $stdout)
      @season = season
      @client = client
      @dry_run = dry_run
      @force = force
      @log = log
      @state = self.class.read_state
      @actions = []
      @errors = []
    end

    # => { actions: [...], errors: [...] }. Raises Busy when another run (or the page's import) holds the lock.
    def call
      self.class.exclusively do
        import
        refresh_provisional
        attach_recordings
        write_narratives
        record_run unless @dry_run
      end
      { actions: @actions, errors: @errors }
    end

    private

    # 1. ------------------------------------------------------------------------------------------------------------
    def import
      league = @client.league
      synced = league["last_sync_at"].to_s
      return say("Dynasty API hasn't synced since the last run (#{synced}).") if synced == @state["last_sync_at"] && !@force

      sync = DynastyApi::Sync.new(@season, client: @client)
      preview = sync.preview
      due = SECTIONS.select { |section| due?(section, preview) }
      if due.any?
        if @dry_run
          act("would import #{due.join(', ')}")
        else
          saved = sync.apply(due, narratives: false)
          act("imported #{saved.compact.reject { |_, count| count.respond_to?(:zero?) && count.zero? }.map { |key, count| "#{key} #{count}" }.join(', ')}")
        end
      end
      update_rosters(preview[:stage])
      @state["last_sync_at"] = synced unless @dry_run
    rescue *LeagueSync.errors => e
      @errors << "Dynasty API: #{e.message}"
    end

    # Whether the preview has anything new for a section (the same tests the page uses to tick its boxes).
    def due?(section, preview)
      case section
      when "results"
        results = preview[:results]
        (results[:new_games] + results[:scheduled_games] + results[:tagged_games] + results[:bye_weeks]).positive?
      when "box_scores" then preview[:box_scores][:new].any?
      when "rankings" then preview[:rankings].any? { |item| item[:status] == "new" || item[:status] == :new }
      when "recruiting" then (preview[:recruiting][:new] + preview[:recruiting][:changed]).positive?
      when "awards" then preview[:awards][:new].any?
      when "weekly" then preview[:weekly][:new].any?
      when "team_ratings" then (preview[:team_ratings][:new] + preview[:team_ratings][:changed].size).positive?
      when "conferences" then preview[:conferences][:changed].any?
      when "heisman" then preview[:heisman].any? { |week| week[:status] == :new }
      when "injuries" then preview[:injuries][:new].any?
      when "all_americans" then preview[:all_americans][:new].positive?
      when "team_stats" then preview[:team_stats].any? { |week| (week[:new] + week[:changed]).positive? }
      when "recruit_interest" then preview[:recruit_interest].any? { |period| period[:status] != :same && period[:status] != "same" }
      when "bowl_projections" then preview[:bowl_projections]&.dig(:status) == :new
      else false
      end
    end

    # Ratings move once a week, and checking every school reads the whole league's roster, so it's done when the game
    # week changes. Only players already on a roster are updated; new players are left for the page.
    def update_rosters(stage)
      return if stage.blank? || (stage == @state["roster_stage"] && !@force)

      plan = DynastyApi::Rosters.new(@season, client: @client).plan
      schools = plan.map { |school| school.dup.tap { |copy| copy.creates = [] } }
      updates = schools.sum { |school| school.updates.size }
      waiting = plan.sum { |school| school.creates.size }
      if @dry_run
        act("would update #{updates} players' ratings (#{stage})")
      else
        DynastyApi::Rosters.commit(schools) if updates.positive?
        @season.touch if updates.positive?
        act("updated #{updates} players' ratings (#{stage})") if updates.positive?
        @state["roster_stage"] = stage
      end
      say("#{waiting} new players are waiting for the roster import on the League Sync page.") if waiting.positive?
    end

    # 2. ------------------------------------------------------------------------------------------------------------
    def coached_games
      coached = @season.college_seasons.where.not(coach_id: nil).pluck(:college_id)
      Game.joins(:week).where(weeks: { season_id: @season.id })
          .where("home_college_id IN (:ids) OR away_college_id IN (:ids)", ids: coached)
          .includes(:week, :home_college, :away_college, :college_game_stats)
          .select(&:played?)
    end

    def refresh_provisional
      coached_games.select { |game| game.scoring_summary&.dig("provisional") }.each do |game|
        next act("would rebuild #{label(game)}'s provisional recording against its box score") if @dry_run

        GameScoring::Recordings.new(game).refresh
        act("rebuilt #{label(game)}'s recording against its box score") unless game.reload.scoring_summary["provisional"]
      end
    end

    def attach_recordings
      matches = GameScoring::Inbox.new(@season.dynasty).call.select { |recording| recording[:matched] }
      matches.group_by { |recording| recording.dig(:suggestion, :game_id) }.each do |game_id, recordings|
        game = Game.find(game_id)
        next unless game.scoring_summary.nil?

        recordings = recordings.map do |recording|
          [ recording, GameScoring::Recordings.new(game).build(recording[:id]) ]
        rescue GameScoring::Recordings::Error => e
          @errors << "#{label(game)}: #{recording[:id]}: #{e.message}"
          nil
        end.compact
        next if recordings.empty?

        recording, summary = recordings.max_by { |rec, built| [ built["play_log"] && built["verified"] ? 1 : 0, built["verified"] ? 1 : 0, rec[:plays].to_i, rec[:id] ] }
        others = recordings.size > 1 ? " (over #{(recordings.map { |rec, _| rec[:id] } - [ recording[:id] ]).join(', ')})" : ""
        next act("would attach #{recording[:id]} to #{label(game)}#{others}") if @dry_run

        game.update!(scoring_summary: summary)
        LeagueSync::Publisher.start(game)
        act("attached #{recording[:id]} to #{label(game)}#{others} and started the video upload")
      end
    end

    # 3. ------------------------------------------------------------------------------------------------------------
    def write_narratives
      attempts = (@state["narrative_attempts"] ||= {})
      due = coached_games.select do |game|
        next false if game.narrative_summary.present? || attempts[game.id.to_s].to_i >= NARRATIVE_ATTEMPTS

        game.scoring_summary.present? || box_score_saved_at(game) <= NO_RECORDING_WAIT.ago
      end
      return if due.empty?
      return act("would write the narrative for #{due.map { |game| label(game) }.join(', ')}") if @dry_run

      due.each { |game| attempts[game.id.to_s] = attempts[game.id.to_s].to_i + 1 }
      written, errors = DynastyApi::Sync.new(@season, client: @client).write_narratives_for(due)
      act("wrote #{written} narrative#{'s' unless written == 1}: #{due.map { |game| "#{label(game)}#{game.scoring_summary ? '' : ' (no recording)'}" }.join(', ')}") if written.positive?
      errors.each { |error| @errors << "narrative: #{error}" }
      @season.touch if written.positive?
    end

    def box_score_saved_at(game)
      game.college_game_stats.map(&:created_at).max
    end

    # ---------------------------------------------------------------------------------------------------------------
    def label(game)
      "week #{game.week.number} #{game.away_college.name} @ #{game.home_college.name}"
    end

    def act(message)
      @actions << message
      say(message)
    end

    def say(message)
      @log&.puts("[#{Time.now.strftime('%F %T')}] #{message}")
    end

    def record_run
      @state["runs"] = (Array(@state["runs"]) + [ { "at" => Time.current.iso8601, "actions" => @actions, "errors" => @errors } ]).last(RECENT_RUNS)
      FileUtils.mkdir_p(STATE.dirname)
      STATE.write(JSON.pretty_generate(@state))
    end
  end
end
