module Api
  module V1
    class TeamsController < BaseController
      before_action :set_team, only: %i[show update destroy import_roster analyze_roster_update commit_roster_update start_roster_video roster_video_status dynasty_sync apply_dynasty_sync recruit_suggestions add_recruit_suggestions dismiss_recruit_suggestion]

      def index
        teams = policy_scope(Team.includes(:squads).where(user: current_user))
        render json: teams.as_json(include: { squads: { only: %i[id name] } })
      end

      def show
        authorize @team
        render json: team_json(@team)
      end

      def create
        team = current_user.teams.build(team_params)
        authorize team

        if team.save
          team.squads.find_or_create_by!(name: "Offense")
          team.squads.find_or_create_by!(name: "Defense")
          render json: team.as_json(include: { squads: { only: %i[id name] } }), status: :created
        else
          render json: { error: team.errors.full_messages.to_sentence, code: "unprocessable_entity" }, status: :unprocessable_entity
        end
      end

      def update
        authorize @team
        if @team.update(team_params)
          # Turning auto-import on also catches up on the recruits already signed.
          if @team.saved_change_to_auto_import_signed_recruits?(to: true) && @team.dynasty_connected?
            TeamDynastySync.new(@team).apply("recruits")
          end
          render json: @team
        else
          render json: { error: @team.errors.full_messages.to_sentence, code: "unprocessable_entity" }, status: :unprocessable_entity
        end
      end

      def destroy
        authorize @team
        @team.destroy
        head :no_content
      end

      def import_roster
        authorize @team
        ScrapePlayersJob.perform_now(team_id: @team.id, college_id: params[:college_id])
        render json: team_json(@team.reload)
      end

      def analyze_roster_update
        authorize @team
        result = RosterUpdates::Extractor.new.call(@team, Array(params[:images]))
        render json: result
      rescue RubyLLM::Error => e
        render json: { error: "AI extraction failed: #{e.message}", code: "extraction_failed" }, status: :unprocessable_entity
      end

      # Local-only alternative to #analyze_roster_update: OCRs a screen recording of the roster via
      # tools/roster_video (no AI API) in the background. The frontend polls #roster_video_status.
      def start_roster_video
        authorize @team
        return render_roster_video_dev_only unless Rails.env.development?

        video = params[:video]
        return render json: { error: "No video uploaded", code: "missing_video" }, status: :unprocessable_entity unless video.respond_to?(:tempfile)

        token = SecureRandom.uuid
        path = RosterVideoJob.stash_upload(token, video)
        AnalysisStatus.pending!(token)
        RosterVideoJob.perform_later(token: token, path: path.to_s)
        render json: { token: token, status: "pending" }, status: :accepted
      end

      def roster_video_status
        authorize @team
        return render_roster_video_dev_only unless Rails.env.development?

        status = AnalysisStatus.read(params[:token])
        case status[:status]
        when "completed"
          analysis = RosterUpdates::Extractor.new.call_from_video(@team, status[:result]["players"])
          render json: { status: "completed", analysis: analysis.merge(summary: status[:result]["summary"]) }
        when "failed"
          render json: { status: "failed", error: status[:error], code: "extraction_failed" }, status: :unprocessable_entity
        when "not_found"
          render json: { status: "failed", error: "Video job expired or not found — try again.", code: "extraction_failed" },
                 status: :unprocessable_entity
        else
          render json: { status: "pending", progress: status[:progress] }
        end
      end

      def commit_roster_update
        authorize @team
        warnings = RosterUpdates::CommitService.new(@team).call(
          rows: commit_rows,
          missing_player_actions: commit_missing_player_actions
        )
        render json: { team: team_json(@team.reload), warnings: warnings }
      rescue ActiveRecord::RecordInvalid => e
        render json: { error: e.message, code: "unprocessable_entity" }, status: :unprocessable_entity
      end

      # Every dynasty (the user's own first) and the schools coached in each, for connecting a team (new or existing).
      def dynasty_options
        authorize Team
        render json: dynasty_options_json
      end

      # The team's dynasty link (which dynasty/school it follows, the schools to pick from) and a preview of every
      # sync action. Nothing is saved; see TeamDynastySync.
      def dynasty_sync
        authorize @team
        render json: dynasty_sync_json
      end

      # Applies one sync action (params[:kind]) for the previewed rows the user kept (params[:keys], all when absent).
      def apply_dynasty_sync
        authorize @team
        kind = params[:kind].to_s
        unless TeamDynastySync::KINDS.include?(kind)
          return render json: { error: "Unknown sync action", code: "unprocessable_entity" }, status: :unprocessable_entity
        end
        if kind != "seniors" && !@team.dynasty_connected?
          return render json: { error: "Connect a dynasty school first", code: "unprocessable_entity" }, status: :unprocessable_entity
        end

        # No keys sent (the new-team import) means every planned row; an empty list means none.
        keys = params.key?(:keys) ? Array(params[:keys]) : nil
        applied = TeamDynastySync.new(@team).apply(kind, keys)
        render json: dynasty_sync_json.merge(applied: applied, kind: kind)
      rescue ActiveRecord::RecordInvalid => e
        render json: { error: e.message, code: "unprocessable_entity" }, status: :unprocessable_entity
      end

      # Recruits the team's school looks to be recruiting who aren't on the team yet, and targets who committed
      # elsewhere; see RecruitSuggestions.
      def recruit_suggestions
        authorize @team
        render json: RecruitSuggestions.new(@team).as_json
      rescue *LeagueSync.errors => e
        render_league_sync_error(e)
      end

      # params[:recruits]: [{ prospect_key, position_board_id }]
      def add_recruit_suggestions
        authorize @team
        rows = params.permit(recruits: %i[prospect_key position_board_id])[:recruits] || []
        added = RecruitSuggestions.new(@team).add(rows.to_h { |row| [ row[:prospect_key].to_s, row[:position_board_id] ] })
        render json: RecruitSuggestions.new(@team.reload).as_json.merge(added: added)
      rescue RecruitSuggestions::NoBoard, ActiveRecord::RecordInvalid => e
        render json: { error: e.message, code: "unprocessable_entity" }, status: :unprocessable_entity
      rescue *LeagueSync.errors => e
        render_league_sync_error(e)
      end

      # Stops suggesting params[:prospect_key], or with dismissed: false brings him back.
      def dismiss_recruit_suggestion
        authorize @team
        RecruitSuggestions.new(@team).dismiss(params.require(:prospect_key), dismissed: params[:dismissed] != false)
        render json: RecruitSuggestions.new(@team).as_json
      rescue *LeagueSync.errors => e
        render_league_sync_error(e)
      end

      private

      def render_league_sync_error(error)
        render json: { error: error.message, code: "league_sync_error" }, status: :bad_gateway
      end

      def dynasty_sync_json
        @team.reload
        sync = TeamDynastySync.new(@team)
        {
          dynasty_id: @team.dynasty_id,
          college_id: @team.college_id,
          college_name: @team.college&.name,
          dynasty_name: @team.dynasty&.name,
          auto_import_signed_recruits: @team.auto_import_signed_recruits,
          roster_updated_at: sync.roster_college_season&.student_seasons&.maximum(:updated_at),
          dynasties: dynasty_options_json
        }.merge(sync.plan)
      end

      # Every dynasty, the user's own first, with the schools user coaches have had in it (latest first), so the
      # usual pick is one click; any other school can still be chosen from the full college list. Open to any
      # signed-in user so the other coaches in a save can build a team from it: importing only reads the dynasty
      # and writes to the user's own team.
      def dynasty_options_json
        Dynasty.order(Arel.sql(Dynasty.sanitize_sql_array([ "dynasties.user_id = ? DESC, dynasties.id", current_user.id ]))).map do |dynasty|
          coached = CollegeSeason.joins(:season, :college, :coach)
                                 .where(seasons: { dynasty_id: dynasty.id })
                                 .order("seasons.year DESC")
                                 .pluck("colleges.id", "colleges.name", "coaches.name", "seasons.year")
          colleges = coached.uniq(&:first).map { |id, name, coach, year| { id: id, name: name, coach: coach, year: year } }
          { id: dynasty.id, name: dynasty.name, coached_colleges: colleges }
        end
      end

      def render_roster_video_dev_only
        render json: { error: "Roster video import only runs on a local development server", code: "dev_only" }, status: :forbidden
      end

      def set_team
        @team = policy_scope(Team).find(params[:id])
      end

      def team_params
        params.require(:team).permit(:name, :college_id, :dynasty_id, :auto_import_signed_recruits)
      end

      def commit_rows
        Array(params[:rows]).map { |row| row.to_unsafe_h.deep_symbolize_keys }
      end

      def commit_missing_player_actions
        Array(params[:missing_player_actions]).map { |action| action.to_unsafe_h.deep_symbolize_keys }
      end

      def team_json(team)
        team.as_json(
          include: {
            squads: {
              include: {
                position_boards: {
                  include: {
                    players: { only: %i[id name status class_year dev_trait archetype overall attributes tags] }
                  }
                }
              }
            }
          }
        ).merge(
          "college_name" => team.college&.name,
          "college_logo_url" => (team.college.logo.url if team.college&.logo&.attached?)
        )
      end
    end
  end
end
