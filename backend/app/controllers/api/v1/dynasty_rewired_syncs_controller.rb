module Api
  module V1
    # Pulls a season's results, box scores, Top 25 and the rest from the league sync's source (LeagueSync: Dynasty API,
    # or Dynasty Rewired): #show reads the API and returns what would change, #create saves the sections the user
    # ticked (see DynastyApi::Sync / DynastyRewired::Sync).
    class DynastyRewiredSyncsController < BaseController
      skip_after_action :verify_policy_scoped
      skip_after_action :verify_authorized
      before_action :set_season

      def show
        render json: LeagueSync.sync(@season).preview.merge(source: LeagueSync.label, auto: auto_status)
      rescue *LeagueSync.errors => e
        render json: { error: e.message, code: "league_sync_error" }, status: :bad_gateway
      end

      def create
        sync = LeagueSync.sync(@season)
        # The automatic sync (LeagueSync::Auto) holds the same lock, so the two never import at the same time.
        saved = LeagueSync::Auto.exclusively { sync.apply(params[:sections], narratives: ActiveModel::Type::Boolean.new.cast(params[:narratives])) }
        render json: { saved: saved, preview: sync.preview.merge(source: LeagueSync.label, auto: auto_status) }
      rescue LeagueSync::Auto::Busy => e
        render json: { error: e.message, code: "auto_sync_running" }, status: :conflict
      rescue *LeagueSync.errors => e
        render json: { error: e.message, code: "league_sync_error" }, status: :bad_gateway
      end

      private

      # The automatic sync only runs on this Mac (local development).
      def auto_status
        LeagueSync::Auto.status if Rails.env.development? && LeagueSync.source == "dynasty_api"
      end

      def set_season
        dynasty = policy_scope(Dynasty).find(params[:dynasty_id])
        @season = dynasty.seasons.find(params[:season_id])
        authorize @season, :show?
      end
    end
  end
end
