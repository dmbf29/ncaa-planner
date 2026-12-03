module Api
  module V1
    # Public, unauthenticated endpoints powering the shareable dynasty dashboard —
    # anyone with a dynasty/season id can read this data, same as SeasonBroadcastsController.
    # Editing/uploading dynasty data still requires auth and goes through the
    # BaseController-backed controllers elsewhere in this namespace.
    class DynastyPortalsController < ApplicationController
      def show
        dynasty = Dynasty.find(params[:id])
        render json: {
          id: dynasty.id,
          name: dynasty.name,
          seasons: dynasty.seasons.order(year: :desc).as_json(only: %i[id year])
        }
      end

      def dashboard
        render json: ::SeasonDashboardSerializer.cached(set_season)
      end

      def standings
        render json: ::ConferenceStandingsSerializer.new(set_season).as_json
      end

      def team_ratings
        render json: ::TeamRatingsSerializer.new(set_season).as_json
      end

      def rankings
        season = set_season
        week = season.weeks.find_by!(number: params[:week_number])
        render json: ::WeekRankingsSerializer.new(week).as_json
      end

      def all_americans
        render json: ::SeasonAllAmericansSerializer.new(set_season).as_json
      end

      def roster
        college_season = set_season.college_seasons.find(params[:college_season_id])
        render json: ::CollegeSeasonRosterSerializer.new(college_season).as_json
      end

      def signing_class
        college_season = set_season.college_seasons.find(params[:college_season_id])
        render json: ::SigningClassSerializer.new(college_season).as_json
      end

      def teams
        dynasty = Dynasty.find(params[:dynasty_id])
        render json: ::DynastyTeamsSerializer.new(dynasty).as_json
      end

      def player_stats
        dynasty = Dynasty.find(params[:dynasty_id])

        case params[:scope]
        when "conference"
          render json: ::PlayerStatsSerializer.new(dynasty, conference: params[:conference]).as_json
        when "national"
          render json: ::PlayerStatsSerializer.new(dynasty).as_json
        when "coached"
          render json: ::PlayerStatsSerializer.new(dynasty, coached: true).as_json
        else
          college = College.find(params[:college_id])
          render json: ::PlayerStatsSerializer.new(dynasty, college: college).as_json
        end
      end

      def rivals
        dynasty = Dynasty.find(params[:dynasty_id])
        render json: ::RivalsSerializer.new(dynasty).as_json
      end

      def week_games
        season = set_season
        week = season.weeks.find_by!(number: params[:week_number])
        render json: ::WeekGamesSerializer.new(week).as_json
      end

      def videos
        render json: ::DynastyVideosSerializer.new(Dynasty.find(params[:dynasty_id])).as_json
      end

      def student_seasons
        render json: ::SeasonStudentSeasonsSerializer.new(set_season).as_json
      end

      # The season's recruit pool from Dynasty Rewired (cached, see DynastyRewired::RecruitPool), each recruit
      # with their current recruiting stage (`status`, school names as ours) and where they signed:
      #   signed_with    - the saved signing's school, else the school the latest status has them signed with
      #   signing_saved  - a signing is saved here (the owner's Sign button is offered only when not)
      #   signed_by_user - signed_with is a user-coached school (user_teams lists them, for the page's filter)
      def recruits
        season = set_season
        pool = DynastyRewired::RecruitPool.new(season)
        saved = SignedRecruit.joins(college_season: :college)
                             .where(college_seasons: { season_id: season.id }, transfer: false)
                             .where.not(national_rank: nil)
                             .pluck(:national_rank, "colleges.name").to_h
        coached = season.college_seasons.where.not(coach_id: nil).joins(:college).pluck("colleges.name").to_set
        colleges = DynastyRewired::CollegeLookup.new
        school_name = Hash.new { |names, name| names[name] = colleges.find(name)&.name || name }
        statuses = pool.statuses

        recruits = pool.all.map do |recruit|
          status = statuses[recruit[:rank]]&.then { |s| s.merge(school: s[:school] && school_name[s[:school]]) }
          signed_with = saved[recruit[:rank]] || (status[:school] if status && status[:stage] == DynastyRewired::RecruitPool::SIGNED_STAGE)
          recruit.except(:search_name).merge(
            status: status, signed_with: signed_with, signing_saved: saved.key?(recruit[:rank]),
            signed_by_user: coached.include?(signed_with)
          )
        end
        render json: { season: { id: season.id, year: season.year }, has_status: statuses.any?, user_teams: coached.sort, recruits: recruits }
      rescue DynastyRewired::Client::Error => e
        render json: { error: e.message, code: "dynasty_rewired_error" }, status: :bad_gateway
      end

      private

      def set_season
        dynasty = Dynasty.find(params[:dynasty_id])
        dynasty.seasons.find(params[:season_id])
      end
    end
  end
end
