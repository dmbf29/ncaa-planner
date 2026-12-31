Rails.application.routes.draw do
  devise_for :users,
             defaults: { format: :json },
             controllers: {
               sessions: "users/sessions",
               registrations: "users/registrations"
             }

  namespace :api do
    namespace :v1 do
      resources :teams, only: %i[index show create update destroy] do
        member do
          post :import_roster
          post :analyze_roster_update
          post :commit_roster_update
          post :start_roster_video
          get :roster_video_status
          get :dynasty_sync
          post :apply_dynasty_sync
          get :recruit_suggestions
          post :add_recruit_suggestions
          post :dismiss_recruit_suggestion
        end
        get :dynasty_options, on: :collection
        resources :squads, only: %i[index create update destroy]
        resources :position_boards, only: %i[index create update destroy]
        resources :players, only: %i[index create update destroy]
      end

      resources :position_boards, only: [] do
        resources :roster_slots, only: %i[create update destroy]
      end

      resources :flags, only: %i[index]

      resources :colleges, only: %i[index]

      resources :college_seasons, only: %i[update]

      resources :coaches, only: %i[update]

      resources :dynasties, only: %i[index] do
        # Local-only: scouted stream recordings not attached to a game yet. See GameScoring::Inbox.
        resources :recordings, only: :index do
          post :dismiss, on: :collection
        end
        resources :seasons, only: %i[show create destroy] do
          resource :dynasty_rewired_sync, only: %i[show create]
          resource :dynasty_rewired_roster, only: %i[show create]
          resource :recruit_pool, only: :show do
            post :sign
          end
          resource :scheduling, only: %i[show] do
            post :analyze_team
            post :commit_team
            post :start_week_video
            get :week_video_status
            post :start_week_capture
            get :week_capture_status
            post :stop_week_capture
            post :commit_week
            post :reset_picks
            get :week_options
            post :week_options, action: :add_week_option
            delete :week_options, action: :remove_week_option
          end
          member do
            get :team_attributes
            post :calculate_team_ratings
            post :analyze_schedule
            get :analyze_schedule_status
            post :commit_schedule
            # Local-only: records schedule screens with tools/capture/watch.py. See ScheduleCapture::Session.
            post :capture_schedule_start
            get :capture_schedule_status
            post :capture_schedule_stop
            # Local-only: records the Top 25 poll the same way. See Top25Capture::Session.
            post :capture_top25_start
            get :capture_top25_status
            post :capture_top25_stop
            post :analyze_all_americans
            post :commit_all_americans
            post :analyze_nil_spend
            post :commit_nil_spend
            post :analyze_injuries
            post :commit_injuries
            post :analyze_recruiting
            post :commit_recruiting
            post :analyze_recruitment_trail
            post :commit_recruitment_trail
            get :signed_recruit_overalls
            post :commit_signed_recruit_overalls
            post :analyze_players_of_the_week
            post :commit_players_of_the_week
            get :coach_assignments
            get :coach_info
            post :commit_coach_assignments
            post :assign_offseason_coach
            get :award_winners
            post :commit_award_winners
            post :start_roster_video
            get :roster_video_status
            post :start_transfer_video
            get :transfer_video_status
            post :commit_transfers
            post :start_team_builder_export
            get :team_builder_export_status
            get :team_builder_csv
            post :analyze_roster_import
            post :commit_roster_import
            get :search_previous_students
            post :analyze_portal_preview
            post :commit_portal_preview
            get :portal_statuses
            get :offseason_teams
          end

          # Podcast episodes (Export page): slug is "week-11" (recap Week 11, preview Week 12) or a show like "win_totals".
          resources :podcast_episodes, only: %i[show], param: :slug do
            member do
              post :make
              post :build_sources
              post :prepare
              post :edit
              post :undo_edit
              post :stop
              post :produce
              post :publish
              post :regenerate_art
              post :reset
              post :game_previews
              post :share_game_previews
              get "game_previews/:game_id", action: :game_preview, as: :game_preview
              get :art
              get :audio
              get :script
              get :sources
              get :readiness
              patch "script", action: :update_script
              patch "fact_check/:issue", action: :update_fact_check_issue, as: :fact_check_issue
            end
          end
        end
      end

      resources :games, only: %i[show update] do
        member do
          post :analyze
          get :analyze_status
          post :reanalyze
          post :analyze_narrative
          post :commit
          # Local-only: drives tools/capture/watch.py. See GameCapture::Session.
          post :capture_start
          get :capture_status
          post :capture_finish
          post :capture_cancel
          post :capture_mute
          # Local-only list; the summary itself lives on the game (games.scoring_summary). See GameScoring::Recordings.
          get :scoring_recordings
          post :attach_scoring_summary
          delete :detach_scoring_summary
          get :pipeline_status
          post :check_stream
        end
      end

      resources :weeks, only: [] do
        member do
          post :analyze_top_25_rankings
          post :commit_top_25_rankings
          post :analyze_heisman_candidates
          post :commit_heisman_candidates
          post :analyze_bowl_projections
          post :commit_bowl_projections
        end
        resources :bowl_projections, only: %i[index create update destroy]
      end

      resources :student_seasons, only: %i[update] do
        resources :injuries, only: %i[create update destroy]
      end

      # Public, unauthenticated broadcast data for third-party consumption (e.g. podcast generation).
      get "dynasties/:dynasty_id/seasons/:season_id/win_totals", to: "season_broadcasts#win_totals"
      get "dynasties/:dynasty_id/seasons/:season_id/weeks", to: "season_broadcasts#weeks"
      get "dynasties/:dynasty_id/seasons/:season_id/big_game_breakdown", to: "season_broadcasts#big_game_breakdown"
      get "dynasties/:dynasty_id/seasons/:season_id/team_breakdown", to: "season_broadcasts#team_breakdown"
      get "dynasties/:dynasty_id/seasons/:season_id/midseason_report_cards", to: "season_broadcasts#midseason_report_cards"
      get "dynasties/:dynasty_id/seasons/:season_id/end_of_season_report_cards", to: "season_broadcasts#end_of_season_report_cards"
      get "dynasties/:dynasty_id/seasons/:season_id/portal_preview", to: "season_broadcasts#portal_preview"
      get "dynasties/:dynasty_id/seasons/:season_id/nsd_breakdown", to: "season_broadcasts#nsd_breakdown"

      # A coach's own scheduling page, addressed by the share token on their CollegeSeason (no login).
      get "schedules/:token", to: "public_schedules#show"
      put "schedules/:token/weeks/:week_id", to: "public_schedules#pick"
      delete "schedules/:token/weeks/:week_id", to: "public_schedules#unpick"
      post "schedules/:token/confirm", to: "public_schedules#confirm"

      # Public, unauthenticated dashboard data for the shareable dynasty portal — same
      # no-ownership-check reasoning as the broadcast routes above, but shaped for the frontend UI.
      get "dynasties/:id", to: "dynasty_portals#show"
      get "dynasties/:dynasty_id/seasons/:season_id/dashboard", to: "dynasty_portals#dashboard"
      get "dynasties/:dynasty_id/seasons/:season_id/standings", to: "dynasty_portals#standings"
      get "dynasties/:dynasty_id/seasons/:season_id/team_ratings", to: "dynasty_portals#team_ratings"
      get "dynasties/:dynasty_id/seasons/:season_id/weeks/:week_number/rankings", to: "dynasty_portals#rankings"
      get "dynasties/:dynasty_id/seasons/:season_id/all_americans", to: "dynasty_portals#all_americans"
      get "dynasties/:dynasty_id/seasons/:season_id/college_seasons/:college_season_id/roster",
          to: "dynasty_portals#roster"
      get "dynasties/:dynasty_id/seasons/:season_id/college_seasons/:college_season_id/schedule",
          to: "dynasty_portals#schedule"
      get "dynasties/:dynasty_id/seasons/:season_id/college_seasons/:college_season_id/signing_class",
          to: "dynasty_portals#signing_class"
      get "dynasties/:dynasty_id/teams", to: "dynasty_portals#teams"
      get "dynasties/:dynasty_id/player_stats", to: "dynasty_portals#player_stats"
      get "dynasties/:dynasty_id/rivals", to: "dynasty_portals#rivals"
      get "dynasties/:dynasty_id/videos", to: "dynasty_portals#videos"
      get "dynasties/:dynasty_id/seasons/:season_id/student_seasons", to: "dynasty_portals#student_seasons"
      get "dynasties/:dynasty_id/seasons/:season_id/recruits", to: "dynasty_portals#recruits"
      get "dynasties/:dynasty_id/seasons/:season_id/members", to: "dynasty_portals#members"
      get "dynasties/:dynasty_id/seasons/:season_id/poll_predictor", to: "dynasty_portals#poll_predictor"
      get "dynasties/:dynasty_id/seasons/:season_id/recruits/:prospect_key/history", to: "dynasty_portals#recruit_history"
      get "dynasties/:dynasty_id/seasons/:season_id/weeks/:week_number/games", to: "dynasty_portals#week_games"
    end
  end

  get "up" => "rails/health#show", as: :rails_health_check
end
