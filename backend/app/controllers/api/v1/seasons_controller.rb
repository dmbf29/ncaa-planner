module Api
  module V1
    class SeasonsController < BaseController
      skip_after_action :verify_policy_scoped
      skip_after_action :verify_authorized
      before_action :set_dynasty
      before_action :set_season, except: :create
      before_action :require_local_capture, only: %i[capture_schedule_start capture_schedule_status capture_schedule_stop capture_top25_start capture_top25_status capture_top25_stop]

      def show
        authorize @season
        render json: ::SeasonDashboardSerializer.cached(@season)
      end

      def create
        @season = @dynasty.seasons.new(season_params)
        authorize @season
        @season.save!
        render json: { id: @season.id, year: @season.year }, status: :created
      rescue ActiveRecord::RecordInvalid => e
        render json: { error: e.message, code: "unprocessable_entity" }, status: :unprocessable_entity
      end

      # Backgrounded — see ScheduleAnalysisJob for why. Uploads the
      # screenshots as blobs right away (fast, no LLM call) and hands their
      # signed_ids to the job; the frontend polls #analyze_schedule_status
      # with the returned token for the result.
      def analyze_schedule
        authorize @season
        token = SecureRandom.uuid
        blobs = BlobUploader.attach_blobs(Array(params[:images]))

        AnalysisStatus.pending!(token)
        ScheduleAnalysisJob.perform_later(token: token, season_id: @season.id, image_signed_ids: blobs.map(&:signed_id))
        render json: { token: token, status: "pending" }, status: :accepted
      end

      def analyze_schedule_status
        authorize @season
        status = AnalysisStatus.read(params[:token])

        case status[:status]
        when "completed"
          render json: { status: "completed", analysis: status[:result] }
        when "failed"
          render json: { status: "failed", error: status[:error], code: "extraction_failed" }, status: :unprocessable_entity
        when "not_found"
          render json: { status: "failed", error: "Analysis expired or not found — try again.", code: "extraction_failed" },
                 status: :unprocessable_entity
        else
          render json: { status: "pending" }
        end
      end

      def commit_schedule
        authorize @season
        week = @season.weeks.find(params[:week_id])
        warnings = ScheduleStats::CommitService.new(week).call(commit_rows)
        render json: { week_id: week.id, warnings: warnings }
      rescue ActiveRecord::RecordInvalid => e
        render json: { error: e.message, code: "unprocessable_entity" }, status: :unprocessable_entity
      end

      # Local-only recording of the weekly schedule from PS Remote Play (see ScheduleCapture::Session).
      def capture_schedule_start
        authorize @season
        render json: ScheduleCapture::Session.new(@season).start!
      end

      def capture_schedule_status
        authorize @season
        render json: ScheduleCapture::Session.new(@season).status
      end

      # Stops the watcher and reads what it saved in the background; poll #analyze_schedule_status with the token.
      def capture_schedule_stop
        authorize @season
        result = ScheduleCapture::Session.new(@season).stop!
        paths = result.delete(:paths)
        if paths.empty?
          return render json: { error: "No schedule screens were captured — open Scores/Schedules in Remote Play and scroll the list.", code: "capture_failed" },
                        status: :unprocessable_entity
        end

        token = SecureRandom.uuid
        AnalysisStatus.pending!(token)
        ScheduleCaptureAnalysisJob.perform_later(token: token, season_id: @season.id, paths: paths)
        render json: result.merge(token: token), status: :accepted
      end

      # Local-only recording of the Top 25 poll from PS Remote Play (see Top25Capture::Session). Reading it needs no
      # week: the review screen asks which week the poll belongs to.
      def capture_top25_start
        authorize @season
        render json: Top25Capture::Session.new(@season).start!
      end

      def capture_top25_status
        authorize @season
        render json: Top25Capture::Session.new(@season).status
      end

      # Stops the watcher and reads what it saved in the background; poll #analyze_schedule_status with the token.
      def capture_top25_stop
        authorize @season
        result = Top25Capture::Session.new(@season).stop!
        paths = result.delete(:paths)
        if paths.empty?
          return render json: { error: "No screens were captured — open the Top 25 in Remote Play and scroll the list.", code: "capture_failed" },
                        status: :unprocessable_entity
        end

        token = SecureRandom.uuid
        AnalysisStatus.pending!(token)
        Top25CaptureAnalysisJob.perform_later(token: token, paths: paths)
        render json: result.merge(token: token), status: :accepted
      end

      def analyze_all_americans
        authorize @season
        result = AllAmericans::Extractor.new.call(Array(params[:images]))
        render json: result
      rescue RubyLLM::Error => e
        render json: { error: "AI extraction failed: #{e.message}", code: "extraction_failed" }, status: :unprocessable_entity
      end

      def commit_all_americans
        authorize @season
        warnings = AllAmericans::CommitService.new(@season).call(commit_groups)
        render json: { season_id: @season.id, warnings: warnings }
      rescue ActiveRecord::RecordInvalid => e
        render json: { error: e.message, code: "unprocessable_entity" }, status: :unprocessable_entity
      end

      def analyze_nil_spend
        authorize @season
        result = NilSpend::Extractor.new.call(Array(params[:images]))
        render json: result
      rescue RubyLLM::Error => e
        render json: { error: "AI extraction failed: #{e.message}", code: "extraction_failed" }, status: :unprocessable_entity
      end

      def commit_nil_spend
        authorize @season
        warnings = NilSpend::CommitService.new(@season).call(commit_rows)
        render json: { season_id: @season.id, warnings: warnings }
      rescue ActiveRecord::RecordInvalid => e
        render json: { error: e.message, code: "unprocessable_entity" }, status: :unprocessable_entity
      end

      def analyze_injuries
        authorize @season
        render json: Injuries::Extractor.new(@season).call(Array(params[:images]))
      rescue RubyLLM::Error => e
        render json: { error: "AI extraction failed: #{e.message}", code: "extraction_failed" }, status: :unprocessable_entity
      end

      def commit_injuries
        authorize @season
        warnings = Injuries::CommitService.new(@season).call(commit_rows)
        render json: { season_id: @season.id, warnings: warnings }
      rescue ActiveRecord::RecordInvalid => e
        render json: { error: e.message, code: "unprocessable_entity" }, status: :unprocessable_entity
      end

      def team_attributes
        authorize @season
        render json: ::TeamAttributesSerializer.new(@season).as_json
      end

      # Recomputes the starter-based ratings from the current rosters for every
      # team in the season and saves them.
      def calculate_team_ratings
        authorize @season
        @season.college_seasons.includes(:student_seasons).find_each do |college_season|
          ratings = StarterRatings.for(college_season)
          college_season.update!(starter_overall: ratings[:overall], starter_offense: ratings[:offense],
                                 starter_defense: ratings[:defense])
        end
        render json: ::TeamRatingsSerializer.new(@season).as_json
      end

      def coach_info
        authorize @season
        render json: ::SeasonCoachInfoSerializer.new(@season).as_json
      end

      def analyze_team_stats
        authorize @season
        extractor = params[:stat_type] == "defense" ? TeamStats::DefenseExtractor.new : TeamStats::OffenseExtractor.new
        result = extractor.call(Array(params[:images]))
        render json: result
      rescue RubyLLM::Error => e
        render json: { error: "AI extraction failed: #{e.message}", code: "extraction_failed" }, status: :unprocessable_entity
      end

      def commit_team_stats
        authorize @season
        warnings = TeamStats::CommitService.new(@season, params[:stat_type]).call(commit_rows)
        render json: { season_id: @season.id, warnings: warnings }
      rescue ActiveRecord::RecordInvalid => e
        render json: { error: e.message, code: "unprocessable_entity" }, status: :unprocessable_entity
      end

      def analyze_players_of_the_week
        authorize @season
        result = PlayersOfTheWeek::LocalReader.new.call(Array(params[:images]), season: @season)
        render json: result
      rescue RubyLLM::Error => e
        render json: { error: "AI extraction failed: #{e.message}", code: "extraction_failed" }, status: :unprocessable_entity
      end

      def commit_players_of_the_week
        authorize @season
        warnings = PlayersOfTheWeek::CommitService.new(@season).call(commit_groups)
        render json: { season_id: @season.id, warnings: warnings }
      rescue ActiveRecord::RecordInvalid => e
        render json: { error: e.message, code: "unprocessable_entity" }, status: :unprocessable_entity
      end

      def analyze_recruiting
        authorize @season
        result = Recruiting::Extractor.new.call(Array(params[:images]))
        render json: result
      rescue RubyLLM::Error => e
        render json: { error: "AI extraction failed: #{e.message}", code: "extraction_failed" }, status: :unprocessable_entity
      end

      def commit_recruiting
        authorize @season
        warnings = Recruiting::CommitService.new(@season).call(commit_rows)
        render json: { season_id: @season.id, warnings: warnings }
      rescue ActiveRecord::RecordInvalid => e
        render json: { error: e.message, code: "unprocessable_entity" }, status: :unprocessable_entity
      end

      def analyze_recruitment_trail
        authorize @season
        result = RecruitmentTrail::Extractor.new.call(Array(params[:images]), season: @season)
        render json: RecruitmentTrail::PoolDetails.new(@season).call(result)
      rescue RubyLLM::Error => e
        render json: { error: "AI extraction failed: #{e.message}", code: "extraction_failed" }, status: :unprocessable_entity
      end

      def commit_recruitment_trail
        authorize @season
        college_season = @season.college_seasons.find_by!(college_id: params[:college_id])
        week = @season.weeks.find_by!(number: params[:week_number])
        warnings = RecruitmentTrail::CommitService.new(college_season, week).call(commit_rows)
        # The dashboard payload is cached on season.updated_at; without this the recruits list stays stale.
        @season.touch
        render json: { college_season_id: college_season.id, warnings: warnings }
      rescue ActiveRecord::RecordInvalid => e
        render json: { error: e.message, code: "unprocessable_entity" }, status: :unprocessable_entity
      end

      # Coached teams' signees for the hand-entry overall page. Transfers are
      # listed too (read-only) with the overall found via their linked
      # StudentSeason this season, so a missing/wrong match is visible.
      def signed_recruit_overalls
        authorize @season
        render json: { teams: SignedRecruitOverallsSerializer.new(@season).as_json }
      end

      def commit_signed_recruit_overalls
        authorize @season
        warnings = SignedRecruitOveralls::CommitService.new(@season).call(commit_rows)
        render json: { season_id: @season.id, warnings: warnings }
      end

      def destroy
        authorize @season
        @season.destroy
        head :no_content
      end

      # Local-only: shells out to tools/roster_video (OCR on a screen recording)
      # instead of paying for AI vision. Backgrounded like analyze_schedule; the
      # frontend polls #roster_video_status with the returned token.
      def start_roster_video
        authorize @season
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
        authorize @season
        return render_roster_video_dev_only unless Rails.env.development?

        status = AnalysisStatus.read(params[:token])
        case status[:status]
        when "completed"
          render json: { status: "completed", analysis: status[:result] }
        when "failed"
          render json: { status: "failed", error: status[:error], code: "extraction_failed" }, status: :unprocessable_entity
        when "not_found"
          render json: { status: "failed", error: "Video job expired or not found — try again.", code: "extraction_failed" },
                 status: :unprocessable_entity
        else
          render json: { status: "pending", progress: status[:progress] }
        end
      end

      # Local-only, like #start_roster_video: tools/transfer_video reads a recording of the "players leaving" screen
      # and returns only the Transfer rows. The status poll matches them to this season's rosters (nothing saved yet).
      def start_transfer_video
        authorize @season
        return render_roster_video_dev_only unless Rails.env.development?

        video = params[:video]
        return render json: { error: "No video uploaded", code: "missing_video" }, status: :unprocessable_entity unless video.respond_to?(:tempfile)

        token = SecureRandom.uuid
        path = TransferVideoJob.stash_upload(token, video)
        AnalysisStatus.pending!(token)
        TransferVideoJob.perform_later(token: token, path: path.to_s)
        render json: { token: token, status: "pending" }, status: :accepted
      end

      def transfer_video_status
        authorize @season
        return render_roster_video_dev_only unless Rails.env.development?

        status = AnalysisStatus.read(params[:token])
        case status[:status]
        when "completed"
          render json: { status: "completed", analysis: PortalTransfers::Matcher.new(@season).call(status[:result]) }
        when "failed"
          render json: { status: "failed", error: status[:error], code: "extraction_failed" }, status: :unprocessable_entity
        when "not_found"
          render json: { status: "failed", error: "Video job expired or not found — try again.", code: "extraction_failed" },
                 status: :unprocessable_entity
        else
          render json: { status: "pending", progress: status[:progress] }
        end
      end

      def commit_transfers
        authorize @season
        rows = Array(params[:rows]).map { |row| row.to_unsafe_h.deep_symbolize_keys }
        warnings = PortalTransfers::CommitService.new(@season).call(rows, clear_first: ActiveModel::Type::Boolean.new.cast(params[:clear_first]))
        render json: { season_id: @season.id, warnings: warnings }
      end

      # Local-only: turns a recording of a team's full roster table (scrolled across every column) into a Team Builder
      # Unleashed CSV via tools/team_builder_csv. Same background/poll shape as #start_roster_video, but nothing is
      # saved to the dynasty -- the result is a CSV for the browser to download.
      def start_team_builder_export
        authorize @season
        return render_roster_video_dev_only unless Rails.env.development?

        video = params[:video]
        return render json: { error: "No video uploaded", code: "missing_video" }, status: :unprocessable_entity unless video.respond_to?(:tempfile)

        college_season = @season.college_seasons.find_by!(id: params[:college_season_id])
        token = SecureRandom.uuid
        path = RosterVideoJob.stash_upload(token, video)
        AnalysisStatus.pending!(token)
        TeamBuilderExportJob.perform_later(token: token, path: path.to_s, college_season_id: college_season.id)
        render json: { token: token, status: "pending" }, status: :accepted
      end

      # The Team Builder CSV straight from the roster imported from Dynasty Rewired (TeamBuilderCsv); no video needed.
      def team_builder_csv
        authorize @season
        college_season = @season.college_seasons.find_by!(id: params[:college_season_id])
        result = TeamBuilderCsv.new(college_season).call
        render json: result.to_h
      end

      def team_builder_export_status
        authorize @season
        return render_roster_video_dev_only unless Rails.env.development?

        status = AnalysisStatus.read(params[:token])
        case status[:status]
        when "completed"
          render json: { status: "completed", analysis: status[:result] }
        when "failed"
          render json: { status: "failed", error: status[:error], code: "extraction_failed" }, status: :unprocessable_entity
        when "not_found"
          render json: { status: "failed", error: "Export job expired or not found — try again.", code: "extraction_failed" },
                 status: :unprocessable_entity
        else
          render json: { status: "pending", progress: status[:progress] }
        end
      end

      def analyze_roster_import
        authorize @season
        college_season = @season.college_seasons.find_by!(id: params[:college_season_id])
        result = RosterImport::Analyzer.new(college_season).call(commit_players)
        render json: { players: result }
      end

      def commit_roster_import
        authorize @season
        college_season = @season.college_seasons.find_by!(id: params[:college_season_id])
        warnings = RosterImport::CommitService.new(college_season).call(commit_players)
        render json: { college_season_id: college_season.id, warnings: warnings }
      rescue ActiveRecord::RecordInvalid => e
        render json: { error: e.message, code: "unprocessable_entity" }, status: :unprocessable_entity
      end

      def search_previous_students
        authorize @season
        college_season = @season.college_seasons.find_by!(id: params[:college_season_id])
        results = RosterImport::PreviousSeasonSearch.new(college_season).call(params[:q])
        render json: { students: results }
      end

      def analyze_portal_preview
        authorize @season
        result = PortalPreview::Extractor.new.call(Array(params[:images]))
        college_season = @season.college_seasons.find_by(college_id: result[:college_id])
        result[:players] = PortalPreview::Matcher.new(college_season).resolve_each(result[:players]) if college_season
        render json: result
      rescue RubyLLM::Error => e
        render json: { error: "AI extraction failed: #{e.message}", code: "extraction_failed" }, status: :unprocessable_entity
      end

      def commit_portal_preview
        authorize @season
        college_season = @season.college_seasons.find_by!(college_id: params[:college_id])
        # Not commit_rows: that helper hard-requires a non-empty :rows, but
        # deleting every remaining row for a team (removed_ids only, rows
        # legitimately []) is a normal thing to save here.
        rows = Array(params[:rows]).map { |row| row.to_unsafe_h.deep_symbolize_keys }
        warnings = PortalPreview::CommitService.new(college_season).call(rows, removed_ids: Array(params[:removed_ids]))
        render json: { college_season_id: college_season.id, warnings: warnings }
      rescue ActiveRecord::RecordInvalid => e
        render json: { error: e.message, code: "unprocessable_entity" }, status: :unprocessable_entity
      end

      def portal_statuses
        authorize @season
        college_season = @season.college_seasons.find_by!(college_id: params[:college_id])
        current_statuses = PortalPreview::CurrentStatuses.new
        render json: { players: current_statuses.call(college_season), roster: current_statuses.roster(college_season) }
      end

      # The programs our coaches run for the offseason (portal, signing day): a coach who moved schools is listed at
      # their new program, not the one they coached during the season.
      def offseason_teams
        authorize @season
        college_seasons = @season.college_seasons.offseason_coached.includes(:college).references(:colleges).order("colleges.name")
        render json: { teams: college_seasons.map { |cs| { college: { id: cs.college.id, name: cs.college.name } } } }
      end

      def coach_assignments
        authorize @season
        render json: SeasonCoachAssignmentsSerializer.new(@season).as_json
      end

      def commit_coach_assignments
        authorize @season
        warnings = CoachContinuity::CommitService.new(@season).call(commit_assignments)
        render json: { season_id: @season.id, warnings: warnings }
      rescue ActiveRecord::RecordInvalid => e
        render json: { error: e.message, code: "unprocessable_entity" }, status: :unprocessable_entity
      end

      # Moves one of our coaches to a new program for the offseason (portal,
      # signing day) without touching who coached the season itself. A nil
      # college_id clears the move.
      def assign_offseason_coach
        authorize @season
        result = OffseasonCoach::AssignService.new(@season).call(coach_id: params[:coach_id], college_id: params[:college_id])
        if result[:error]
          render json: { error: result[:error], code: "unprocessable_entity" }, status: :unprocessable_entity
        else
          render json: { season_id: @season.id, coach_id: result[:coach_id], college_id: result[:college_id] }
        end
      end

      def award_winners
        authorize @season
        render json: SeasonAwardWinnersSerializer.new(@season).as_json
      end

      def commit_award_winners
        authorize @season
        warnings = AwardWinners::CommitService.new(@season).call(commit_rows)
        render json: { season_id: @season.id, warnings: warnings }
      rescue ActiveRecord::RecordInvalid => e
        render json: { error: e.message, code: "unprocessable_entity" }, status: :unprocessable_entity
      end

      private

      # The watcher drives the developer's own Mac (screen capture + a process spawn), so it must never be
      # reachable outside local dev.
      def require_local_capture
        render json: { error: "Capture is only available in local development.", code: "not_available" }, status: :not_found unless Rails.env.development?
      end

      def set_dynasty
        @dynasty = policy_scope(Dynasty).find(params[:dynasty_id])
      end

      def set_season
        @season = @dynasty.seasons.find(params[:id])
      end

      def season_params
        params.require(:season).permit(:year)
      end

      def commit_rows
        params.require(:rows)
        params[:rows].map { |row| row.to_unsafe_h.deep_symbolize_keys }
      end

      def commit_groups
        params.require(:groups)
        params[:groups].map { |group| group.to_unsafe_h.deep_symbolize_keys }
      end

      def commit_assignments
        params.require(:assignments)
        params[:assignments].map { |assignment| assignment.to_unsafe_h.deep_symbolize_keys }
      end

      def render_roster_video_dev_only
        render json: { error: "Roster video import only runs on a local development server", code: "dev_only" }, status: :forbidden
      end

      def commit_players
        params.require(:players)
        params[:players].map { |player| player.to_unsafe_h.deep_symbolize_keys }
      end

      def team_stats_params
        return {} unless params[:team_stats]

        params[:team_stats].to_unsafe_h.deep_symbolize_keys
      end
    end
  end
end
