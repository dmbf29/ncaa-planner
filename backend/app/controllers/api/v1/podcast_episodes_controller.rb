module Api
  module V1
    # A podcast episode, driven from the Export page: the weekly recap + preview ("week-11" recaps Week 11 and
    # previews Week 12) or one of the season-long shows ("win_totals", ...; see Podcast::EpisodeSpec). Owner-only:
    # unlike the public broadcast endpoints, these spend API credits and publish to the podcast feed. Each step runs
    # as a background job (PodcastEpisodeJob), in development in its own process (Podcast::StepProcess); the page polls #show.
    class PodcastEpisodesController < BaseController
      skip_after_action :verify_policy_scoped
      skip_after_action :verify_authorized
      before_action :set_season
      before_action :set_status

      def show
        authorize @season, :show_podcast_episode?
        render json: @status.to_h
      end

      # Prepare and produce in one background job: the Export page's main button. Publishing is separate.
      def make
        authorize @season, :manage_podcast_episode?
        start("make", "Starting", notes: params[:notes]&.to_s)
      end

      # Only the source markdown (no script, no voices), so it can be read before making the episode. For the weekly
      # episode this locks the previewed games' lines and picks, the same as Write the script does.
      def build_sources
        authorize @season, :manage_podcast_episode?
        start("sources", "Building the source documents")
      end

      def prepare
        authorize @season, :manage_podcast_episode?
        start("prepare", "Starting", notes: params[:notes]&.to_s)
      end

      # Claude Code's last read of the script again, usually with a new note (Podcast::ScriptEditor).
      def edit
        authorize @season, :manage_podcast_episode?
        return render_error("Write the script first.") unless @status.to_h[:steps][:fact_check]

        start("edit", "Starting", notes: params[:notes]&.to_s)
      end

      # Ends the running step; what it had finished is kept.
      def stop
        authorize @season, :manage_podcast_episode?
        @status.stop_job!
        render json: @status.to_h
      rescue Podcast::EpisodeStatus::NotStoppable => e
        render_error(e.message, :conflict)
      end

      # Puts the script back as it was before the last edit.
      def undo_edit
        authorize @season, :manage_podcast_episode?
        return render_error("A step is running; wait for it to finish.", :conflict) if @status.running?

        @status.undo_edit!
        render json: @status.to_h
      rescue Podcast::EpisodeStatus::FixNotApplicable => e
        render_error(e.message)
      end

      def produce
        authorize @season, :manage_podcast_episode?
        return render_error("Prepare the episode (script and fact-check) first.") unless @status.to_h[:steps][:fact_check]

        redo_audio = params[:redo].to_s == "true"
        if @status.to_h[:steps][:audio] && !redo_audio && !@status.audio_stale?
          return render_error("The audio is already produced.")
        end

        start("produce", "Starting", redo_audio: redo_audio || @status.audio_stale?)
      end

      def publish
        authorize @season, :manage_podcast_episode?
        return render_error("Produce the audio first.") unless @status.to_h[:steps][:audio]
        return render_error("The script was edited after the audio was made: produce it again first.") if @status.audio_stale?

        start("publish", "Starting", episode: Integer(params[:episode], exception: false))
      end

      def regenerate_art
        authorize @season, :manage_podcast_episode?
        start("regenerate_art", "Starting")
      end

      # Draws the Game Preview card of every game the weekly episode previews (GamePreviews::Run). Free to run again.
      def game_previews
        authorize @season, :manage_podcast_episode?
        return render_error("Only the weekly episode has game previews.") unless @spec.weekly?
        return render_error("#{@spec.recap_label}'s episode previews no games.") if Array(@spec.preview_weeks).empty?

        start("game_previews", "Drawing the game previews")
      end

      # Puts the cards on Discord: on the episode's announcement if publishing posted one, else in their own message.
      def share_game_previews
        authorize @season, :manage_podcast_episode?
        return render_error("Discord isn't set up (DISCORD_WEBHOOK_URL).") unless Discord::Webhook.configured?
        return render_error("Make the game previews first.") if GamePreviews::Run.paths(@spec).empty?

        start("share_game_previews", "Putting the game previews on Discord")
      end

      # One card's PNG.
      def game_preview
        authorize @season, :show_podcast_episode?
        card = GamePreviews::Run.list(@spec).find { |entry| entry["game_id"].to_s == params[:game_id].to_s }
        return render_error("Not generated yet.", :not_found) unless card

        send_episode_file(File.join(GamePreviews::Run.dir(@spec), card["file"]), "image/png")
      end

      # Throws away an episode's working files and cover so it can be made again from scratch (for example after the
      # source data was fixed). `keep_art: true` keeps the cover (the art step skips a cover that's already there), for
      # when the games and picks it shows haven't changed. A published episode stays live in the feed until publishing
      # again replaces it.
      def reset
        authorize @season, :manage_podcast_episode?
        return render_error("A step is running; wait for it to finish.", :conflict) if @status.running?

        # discord.json stays: it says which Discord messages carry the game previews, so sharing them again edits
        # those instead of posting duplicates (see GamePreviews::DiscordShare).
        Dir.glob(File.join(@status.dir, "*"), File::FNM_DOTMATCH).each do |path|
          FileUtils.rm_rf(path) unless %w[. ..].include?(File.basename(path)) || File.basename(path) == GamePreviews::DiscordShare::RECORD
        end
        FileUtils.rm_f(@status.art_file) unless ActiveModel::Type::Boolean.new.cast(params[:keep_art])
        render json: @status.to_h
      end

      def art
        authorize @season, :show_podcast_episode?
        send_episode_file(@status.art_file, "image/png")
      end

      def audio
        authorize @season, :show_podcast_episode?
        send_episode_file(@status.audio_path, "audio/mpeg")
      end

      # The "before you record" checklist: when the show is made and whether its data is in (see Podcast::Readiness).
      # Separate from #show, which the page polls every few seconds while a step runs.
      def readiness
        authorize @season, :show_podcast_episode?
        render json: Podcast::Readiness.new(spec: @spec, season: @season).to_h
      end

      def sources
        authorize @season, :show_podcast_episode?
        render json: { sources: @status.sources }
      end

      def script
        authorize @season, :show_podcast_episode?
        render json: { script: @status.script_text }
      end

      # Hand edits to the reviewed script. The old voices no longer match it, so #show reports audio_stale.
      def update_script
        authorize @season, :manage_podcast_episode?
        return render_error("A step is running; wait for it to finish.", :conflict) if @status.running?

        text = params[:script].to_s
        lines = text.lines.map(&:strip).reject(&:empty?)
        return render_error("The script is empty.") if lines.empty?

        bad = lines.index { |line| !line.match?(/\A(ARLIS|TY): \S/) }
        return render_error("Line #{bad + 1} must start with \"ARLIS: \" or \"TY: \".") if bad

        File.write(@status.path("script.checked.txt"), "#{lines.join("\n")}\n")
        FileUtils.rm_f(@status.path("script.checked.description.txt"))
        render json: @status.to_h
      end

      # Uses or undoes one fact-check fix (params[:issue] is its index in factcheck.json): swaps that turn of the
      # reviewed script between the line as written and the fix. Like a hand edit, it leaves the audio stale.
      def update_fact_check_issue
        authorize @season, :manage_podcast_episode?
        return render_error("A step is running; wait for it to finish.", :conflict) if @status.running?

        @status.set_fact_check_fix!(Integer(params[:issue], exception: false), applied: params[:applied].to_s == "true")
        render json: @status.to_h
      rescue Podcast::EpisodeStatus::FixNotApplicable => e
        render_error(e.message)
      end

      private

      def set_season
        dynasty = policy_scope(Dynasty).find(params[:dynasty_id])
        @season = dynasty.seasons.find(params[:season_id])
        @spec = Podcast::EpisodeSpec.for(year: @season.year, slug: params[:slug], season: @season)
        return render_error("Unknown episode \"#{params[:slug]}\".", :not_found) unless @spec

        # Every step spends API credits, so a week that isn't on this season's calendar is refused up front.
        if @spec.weekly? && !@season.weeks.exists?(number: @spec.week)
          render_error("Week #{@spec.week} isn't in the #{@season.year} season.", :not_found)
        elsif @spec.per_week? && !CfpRankingsRevealSerializer.release?(@season, @spec.week)
          render_error("No new CFP rankings came out for #{@spec.recap_label}: sync the rankings first, or pick a week whose rankings changed.", :not_found)
        end
      end

      def set_status
        @status = Podcast::EpisodeStatus.new(spec: @spec)
      end

      def start(step, message, **options)
        @status.start_job!(step, message)
        arguments = { season_id: @season.id, year: @season.year, slug: @spec.slug, step: step, **options }
        if Podcast::StepProcess.separate?
          begin
            @status.runs_in!(Podcast::StepProcess.start(**arguments))
          rescue SystemCallError => e
            @status.fail_job!("Couldn't start the step: #{e.message}")
          end
        else
          PodcastEpisodeJob.perform_later(**arguments)
        end
        render json: @status.to_h, status: :accepted
      rescue Podcast::EpisodeStatus::AlreadyRunning => e
        render_error(e.message, :conflict)
      end

      def send_episode_file(path, type)
        return render_error("Not generated yet.", :not_found) unless File.exist?(path)

        send_file path, type: type, disposition: "inline"
      end

      def render_error(message, status = :unprocessable_entity)
        render json: { error: message, code: status.to_s }, status: status
      end
    end
  end
end
