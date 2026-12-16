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
        render json: LeagueSync.sync(@season).preview.merge(source: LeagueSync.label)
      rescue *LeagueSync.errors => e
        render json: { error: e.message, code: "league_sync_error" }, status: :bad_gateway
      end

      def create
        sync = LeagueSync.sync(@season)
        saved = sync.apply(params[:sections], narratives: ActiveModel::Type::Boolean.new.cast(params[:narratives]))
        render json: { saved: saved, preview: sync.preview.merge(source: LeagueSync.label) }
      rescue *LeagueSync.errors => e
        render json: { error: e.message, code: "league_sync_error" }, status: :bad_gateway
      end

      private

      def set_season
        dynasty = policy_scope(Dynasty).find(params[:dynasty_id])
        @season = dynasty.seasons.find(params[:season_id])
        authorize @season, :show?
      end
    end
  end
end
