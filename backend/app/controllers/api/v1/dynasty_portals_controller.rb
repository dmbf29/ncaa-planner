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

      def schedule
        college_season = set_season.college_seasons.find(params[:college_season_id])
        render json: ::CollegeSeasonScheduleSerializer.new(college_season).as_json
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

      # The season's recruit pool from the league sync's source (cached, see LeagueSync / DynastyApi::RecruitPool), each recruit
      # with their current recruiting stage (`status`, school names as ours) and where they signed:
      #   signed_with    - the saved signing's school, else the school the latest status has them signed with
      #   signing_saved  - a signing is saved here (the owner's Sign button is offered only when not)
      #   signed_by_user - signed_with is a user-coached school (user_teams lists them, for the page's filter)
      def recruits
        season = set_season
        pool = LeagueSync.recruit_pool(season)
        signings = SignedRecruit.joins(college_season: :college)
                                .where(college_seasons: { season_id: season.id }, transfer: false)
                                .pluck(:national_rank, :dynasty_api_prospect_key, "colleges.name")
        saved_by_rank = signings.select(&:first).to_h { |rank, _, name| [ rank, name ] }
        saved_by_key = signings.select { |row| row[1] }.to_h { |_, key, name| [ key, name ] }
        coached_colleges = season.college_seasons.where.not(coach_id: nil).joins(:college).pluck("colleges.name", "colleges.abbrev")
        coached = coached_colleges.map(&:first).to_set
        colleges = DynastyRewired::CollegeLookup.new
        school_name = Hash.new { |names, name| names[name] = colleges.find(name)&.name || name }
        statuses = pool.statuses
        grades = LeagueSync.school_grades(season)

        recruits = pool.all.map do |recruit|
          status = statuses[recruit[:rank]]&.then { |s| s.merge(school: s[:school] && school_name[s[:school]]) }
          saved = (saved_by_key[recruit[:prospect_key]] if recruit[:prospect_key]) || saved_by_rank[recruit[:rank]]
          signed_with = saved || (status[:school] if status && status[:stage] == DynastyRewired::RecruitPool::SIGNED_STAGE)
          top_schools = recruit[:top_schools].map do |school|
            name = school_name[school[:name]]
            { name: name, influence: school[:influence], gain: school[:influence_this_week], coached: coached.include?(name),
              fit: grades&.fit(recruit, name)&.dig(:letter) }
          end
          # Each user team's grade on what the recruit cares most about (only for dealbreakers the grades cover), and
          # what that grade is of ("LB draft picks", "Receptions", ...).
          fits = grades ? coached.to_h { |team| [ team, grades.fit(recruit, team) ] }.compact : {}
          recruit.except(:search_name).merge(
            top_schools: top_schools, fits: fits.transform_values { |fit| fit[:letter] }.presence,
            fit_basis: fits.values.first&.dig(:basis), status: status, signed_with: signed_with, signing_saved: saved.present?,
            signed_by_user: coached.include?(signed_with)
          )
        end
        render json: { season: { id: season.id, year: season.year }, has_status: statuses.any?, user_teams: coached.sort,
                       # Short names for the dealbreaker grades on each row ("ULM", "MRSH").
                       user_team_abbrevs: coached_colleges.sort.map { |name, abbrev| { name: name, abbrev: abbrev.presence || name } },
                       recruits: recruits }
      rescue *LeagueSync.errors => e
        render json: { error: e.message, code: "league_sync_error" }, status: :bad_gateway
      end

      # One recruit's saved weekly snapshots (RecruitSnapshot, recorded by the league sync's Recruit Interest section),
      # oldest first: how his top 5 and stage moved over the season.
      def recruit_history
        season = set_season
        coached = season.college_seasons.where.not(coach_id: nil).pluck(:college_id).to_set
        snapshots = RecruitSnapshot.where(season: season, prospect_key: params[:prospect_key]).includes(:week, :committed_college)
                                   .order(:dynasty_api_period_id)
        render json: {
          snapshots: snapshots.map do |snapshot|
            { label: snapshot.week ? Week::POSTSEASON_NAMES.fetch(snapshot.week.number, "Week #{snapshot.week.number}") : snapshot.period_label, week_number: snapshot.week&.number,
              stage: snapshot.stage, signed: snapshot.signed, committed_to: snapshot.committed_college&.name, final: snapshot.final,
              top_schools: snapshot.top_schools.map do |school|
                { name: school["name"], influence: school["influence"], gain: school["gain"], coached: coached.include?(school["college_id"]) }
              end }
          end
        }
      end

      # Each coached team's member status from the league sync's source (DynastyApi::Members): ready to advance,
      # this week's result, recruiting hours left. Live, so it isn't part of the cached dashboard; kept a minute so a
      # busy page doesn't spend the API's rate limit. Dynasty Rewired has no such data, so nothing there.
      def members
        season = set_season
        return render(json: { period: nil, members: {} }) unless LeagueSync.source == "dynasty_api"

        render json: Rails.cache.fetch([ "dynasty_api_members", season.id ], expires_in: 1.minute) { DynastyApi::Members.new(season).call }
      rescue *LeagueSync.errors => e
        render json: { error: e.message, code: "league_sync_error" }, status: :bad_gateway
      end

      # What the Top 25 ceiling page needs (PollPredictor): every team's points after a win, a loss and a bye, and this
      # week's games. `projection` is null for a season or week with nothing to project.
      def poll_predictor
        season = set_season
        return render(json: { projection: nil }) unless LeagueSync.source == "dynasty_api"

        projection = Rails.cache.fetch([ "poll_predictor", season.id ], expires_in: 5.minutes) { PollPredictor.new(season).call }
        render json: { projection: projection }
      rescue *LeagueSync.errors => e
        render json: { error: e.message, code: "league_sync_error" }, status: :bad_gateway
      end

      private

      def set_season
        dynasty = Dynasty.find(params[:dynasty_id])
        dynasty.seasons.find(params[:season_id])
      end
    end
  end
end
