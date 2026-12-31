# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.0].define(version: 2026_12_31_120000) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "active_storage_attachments", force: :cascade do |t|
    t.string "name", null: false
    t.string "record_type", null: false
    t.bigint "record_id", null: false
    t.bigint "blob_id", null: false
    t.datetime "created_at", null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", force: :cascade do |t|
    t.string "key", null: false
    t.string "filename", null: false
    t.string "content_type"
    t.text "metadata"
    t.string "service_name", null: false
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.datetime "created_at", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "all_americans", force: :cascade do |t|
    t.bigint "student_season_id", null: false
    t.boolean "national", default: false, null: false
    t.string "conference"
    t.integer "tier", null: false
    t.boolean "preseason", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["student_season_id", "national", "conference", "preseason"], name: "index_all_americans_on_student_season_and_category", unique: true
    t.index ["student_season_id"], name: "index_all_americans_on_student_season_id"
  end

  create_table "awards", force: :cascade do |t|
    t.string "name", null: false
    t.text "description"
    t.string "recipient_type", default: "player", null: false
    t.integer "sort_order", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["name"], name: "index_awards_on_name", unique: true
  end

  create_table "bowl_projections", force: :cascade do |t|
    t.bigint "week_id", null: false
    t.string "bowl_name", null: false
    t.integer "cfp_round"
    t.bigint "projected_home_college_id"
    t.bigint "projected_away_college_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "time"
    t.index ["projected_away_college_id"], name: "index_bowl_projections_on_projected_away_college_id"
    t.index ["projected_home_college_id"], name: "index_bowl_projections_on_projected_home_college_id"
    t.index ["week_id"], name: "index_bowl_projections_on_week_id"
  end

  create_table "coaches", force: :cascade do |t|
    t.string "name", null: false
    t.bigint "dynasty_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "offensive_scheme"
    t.string "defensive_scheme"
    t.integer "nil_amount"
    t.integer "job_security"
    t.string "twitch_name"
    t.index "dynasty_id, lower((name)::text)", name: "index_coaches_on_dynasty_id_and_lower_name", unique: true
    t.index ["dynasty_id"], name: "index_coaches_on_dynasty_id"
  end

  create_table "college_game_stats", force: :cascade do |t|
    t.bigint "game_id", null: false
    t.bigint "college_id", null: false
    t.integer "first_downs"
    t.integer "total_offense"
    t.integer "total_plays"
    t.float "yards_per_play"
    t.integer "rushes"
    t.integer "rushing_yards"
    t.integer "rushing_tds"
    t.float "yards_per_rush"
    t.integer "passing_completions"
    t.integer "passing_attempts"
    t.integer "passing_yards"
    t.integer "passing_tds"
    t.float "yards_per_pass"
    t.integer "third_down_conversions"
    t.integer "third_down_attempts"
    t.integer "fourth_down_conversions"
    t.integer "fourth_down_attempts"
    t.integer "two_point_attempts"
    t.integer "two_point_conversions"
    t.integer "red_zone_tds"
    t.integer "red_zone_field_goals"
    t.float "red_zone_success_percentage"
    t.integer "turnovers"
    t.integer "fumbles_lost"
    t.integer "interceptions_thrown"
    t.integer "punt_return_yards"
    t.integer "kick_return_yards"
    t.integer "total_yards"
    t.integer "punts"
    t.integer "penalties"
    t.integer "penalty_yards"
    t.integer "time_of_possession"
    t.integer "points_in_quarter_1"
    t.integer "points_in_quarter_2"
    t.integer "points_in_quarter_3"
    t.integer "points_in_quarter_4"
    t.integer "final_score"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.float "points_per_game"
    t.float "yards_per_game"
    t.float "passing_yards_per_game"
    t.float "rushing_yards_per_game"
    t.integer "points_in_overtime"
    t.index ["college_id"], name: "index_college_game_stats_on_college_id"
    t.index ["game_id", "college_id"], name: "index_college_game_stats_on_game_and_college", unique: true
    t.index ["game_id"], name: "index_college_game_stats_on_game_id"
  end

  create_table "college_seasons", force: :cascade do |t|
    t.integer "offense"
    t.integer "defense"
    t.float "prestige"
    t.bigint "college_id", null: false
    t.bigint "coach_id"
    t.bigint "season_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "overall"
    t.integer "wins"
    t.integer "losses"
    t.integer "nil_spend"
    t.jsonb "nil_spend_by_position", default: {}, null: false
    t.integer "conference_wins"
    t.integer "conference_losses"
    t.integer "conference_points_for"
    t.integer "conference_points_against"
    t.integer "points_for"
    t.integer "points_against"
    t.integer "home_wins"
    t.integer "home_losses"
    t.jsonb "bye_week_ids", default: [], null: false
    t.string "conference"
    t.integer "coach_outcome"
    t.bigint "offseason_coach_id"
    t.string "division"
    t.float "starter_overall"
    t.float "starter_offense"
    t.float "starter_defense"
    t.string "schedule_token"
    t.datetime "schedule_uploaded_at"
    t.datetime "schedule_confirmed_at"
    t.jsonb "schedule_locked_week_ids", default: [], null: false
    t.integer "preseason_overall"
    t.integer "preseason_offense"
    t.integer "preseason_defense"
    t.decimal "preseason_win_total", precision: 4, scale: 1
    t.index ["coach_id"], name: "index_college_seasons_on_coach_id"
    t.index ["college_id"], name: "index_college_seasons_on_college_id"
    t.index ["offseason_coach_id"], name: "index_college_seasons_on_offseason_coach_id"
    t.index ["schedule_token"], name: "index_college_seasons_on_schedule_token", unique: true
    t.index ["season_id"], name: "index_college_seasons_on_season_id"
  end

  create_table "college_week_rankings", force: :cascade do |t|
    t.bigint "college_id", null: false
    t.bigint "week_id", null: false
    t.integer "ranking", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["college_id"], name: "index_college_week_rankings_on_college_id"
    t.index ["week_id", "college_id"], name: "index_college_week_rankings_on_week_and_college", unique: true
    t.index ["week_id"], name: "index_college_week_rankings_on_week_id"
  end

  create_table "colleges", force: :cascade do |t|
    t.string "name"
    t.integer "api_id"
    t.float "prestige"
    t.integer "overall"
    t.integer "offense"
    t.integer "defense"
    t.string "conference"
    t.integer "nil_total"
    t.integer "capacity"
    t.integer "pipeline_ranking"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "alternate_name"
    t.string "abbrev"
  end

  create_table "dynasties", force: :cascade do |t|
    t.string "name", null: false
    t.bigint "user_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id"], name: "index_dynasties_on_user_id"
  end

  create_table "flags", force: :cascade do |t|
    t.string "name", null: false
    t.string "icon", null: false
    t.string "color", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["name"], name: "index_flags_on_name", unique: true
  end

  create_table "game_picks", force: :cascade do |t|
    t.bigint "game_id", null: false
    t.string "host", null: false
    t.string "market", null: false
    t.string "side", null: false
    t.decimal "spread_line", precision: 4, scale: 1, null: false
    t.decimal "total_line", precision: 4, scale: 1, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["game_id", "host"], name: "index_game_picks_on_game_id_and_host", unique: true
    t.index ["game_id"], name: "index_game_picks_on_game_id"
  end

  create_table "game_videos", force: :cascade do |t|
    t.bigint "game_id", null: false
    t.string "provider", null: false
    t.string "source", null: false
    t.string "title"
    t.integer "duration_seconds"
    t.string "source_twitch_vod_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "kind", default: "full", null: false
    t.index ["game_id"], name: "index_game_videos_on_game_id"
    t.index ["source_twitch_vod_id"], name: "index_game_videos_on_source_twitch_vod_id", unique: true, where: "(source_twitch_vod_id IS NOT NULL)"
  end

  create_table "games", force: :cascade do |t|
    t.bigint "week_id", null: false
    t.datetime "time"
    t.bigint "home_college_id", null: false
    t.bigint "away_college_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "narrative_summary"
    t.bigint "offensive_player_of_game_id"
    t.string "offensive_player_stat_line"
    t.bigint "defensive_player_of_game_id"
    t.string "defensive_player_stat_line"
    t.string "bowl_name"
    t.integer "cfp_round"
    t.text "additional_context"
    t.jsonb "scoring_summary"
    t.string "discord_message_id"
    t.index ["away_college_id"], name: "index_games_on_away_college_id"
    t.index ["defensive_player_of_game_id"], name: "index_games_on_defensive_player_of_game_id"
    t.index ["home_college_id"], name: "index_games_on_home_college_id"
    t.index ["offensive_player_of_game_id"], name: "index_games_on_offensive_player_of_game_id"
    t.index ["week_id"], name: "index_games_on_week_id"
    t.check_constraint "home_college_id <> away_college_id", name: "games_home_away_college_different"
  end

  create_table "heisman_candidates", force: :cascade do |t|
    t.bigint "week_id", null: false
    t.bigint "student_season_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["student_season_id"], name: "index_heisman_candidates_on_student_season_id"
    t.index ["week_id", "student_season_id"], name: "index_heisman_candidates_on_week_and_student_season", unique: true
    t.index ["week_id"], name: "index_heisman_candidates_on_week_id"
  end

  create_table "injuries", force: :cascade do |t|
    t.bigint "student_season_id", null: false
    t.bigint "game_id", null: false
    t.string "description", null: false
    t.integer "weeks_out", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["game_id"], name: "index_injuries_on_game_id"
    t.index ["student_season_id"], name: "index_injuries_on_student_season_id"
  end

  create_table "player_flags", force: :cascade do |t|
    t.bigint "player_id", null: false
    t.bigint "flag_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["flag_id"], name: "index_player_flags_on_flag_id"
    t.index ["player_id", "flag_id"], name: "index_player_flags_on_player_id_and_flag_id", unique: true
    t.index ["player_id"], name: "index_player_flags_on_player_id"
  end

  create_table "players", force: :cascade do |t|
    t.string "name", null: false
    t.string "class_year"
    t.string "dev_trait"
    t.string "archetype"
    t.integer "status", default: 0, null: false
    t.integer "star_rating"
    t.string "eval_status"
    t.integer "overall"
    t.jsonb "attribute_values", default: {}, null: false
    t.jsonb "abilities", default: [], null: false
    t.jsonb "tags", default: [], null: false
    t.text "notes"
    t.boolean "pursued", default: false, null: false
    t.boolean "signed", default: false, null: false
    t.boolean "position_change_needed", default: false, null: false
    t.bigint "team_id", null: false
    t.bigint "squad_id"
    t.bigint "position_board_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "recruit_status", default: 0, null: false
    t.integer "nil_amount"
    t.bigint "student_id"
    t.bigint "signed_recruit_id"
    t.integer "height_inches"
    t.integer "weight_lbs"
    t.index ["position_board_id", "status"], name: "index_players_on_position_board_id_and_status"
    t.index ["position_board_id"], name: "index_players_on_position_board_id"
    t.index ["recruit_status"], name: "index_players_on_recruit_status"
    t.index ["signed_recruit_id"], name: "index_players_on_signed_recruit_id"
    t.index ["squad_id"], name: "index_players_on_squad_id"
    t.index ["student_id"], name: "index_players_on_student_id"
    t.index ["team_id", "status"], name: "index_players_on_team_id_and_status"
    t.index ["team_id"], name: "index_players_on_team_id"
  end

  create_table "players_of_the_week", force: :cascade do |t|
    t.bigint "week_id", null: false
    t.bigint "student_season_id", null: false
    t.string "side", null: false
    t.boolean "national", default: false, null: false
    t.string "conference"
    t.string "stat_line"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["student_season_id"], name: "index_players_of_the_week_on_student_season_id"
    t.index ["week_id", "national", "conference", "side"], name: "index_players_of_the_week_on_slot", unique: true
    t.index ["week_id"], name: "index_players_of_the_week_on_week_id"
  end

  create_table "poll_rankings", force: :cascade do |t|
    t.bigint "week_id", null: false
    t.bigint "college_id", null: false
    t.string "poll", null: false
    t.integer "ranking", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["college_id"], name: "index_poll_rankings_on_college_id"
    t.index ["week_id", "poll", "college_id"], name: "index_poll_rankings_on_week_id_and_poll_and_college_id", unique: true
    t.index ["week_id", "poll", "ranking"], name: "index_poll_rankings_on_week_id_and_poll_and_ranking", unique: true
    t.index ["week_id"], name: "index_poll_rankings_on_week_id"
  end

  create_table "portal_statuses", force: :cascade do |t|
    t.bigint "college_season_id", null: false
    t.bigint "student_season_id"
    t.string "first_initial"
    t.string "last_name", null: false
    t.string "position", null: false
    t.string "class_year"
    t.integer "overall"
    t.string "status", null: false
    t.string "transfer_reason"
    t.integer "projected_draft_round"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["college_season_id"], name: "index_portal_statuses_on_college_season_id"
    t.index ["student_season_id"], name: "index_portal_statuses_on_student_season_id"
  end

  create_table "position_boards", force: :cascade do |t|
    t.string "name", null: false
    t.integer "slots_count", default: 0, null: false
    t.jsonb "highlighted_attributes", default: [], null: false
    t.jsonb "target_archetypes", default: [], null: false
    t.text "notes"
    t.bigint "team_id", null: false
    t.bigint "squad_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "sort_order", default: 0, null: false
    t.integer "priorities", default: 0, null: false
    t.integer "starters_count", default: 1, null: false
    t.index ["squad_id", "sort_order"], name: "index_position_boards_on_squad_id_and_sort_order"
    t.index ["squad_id"], name: "index_position_boards_on_squad_id"
    t.index ["team_id"], name: "index_position_boards_on_team_id"
  end

  create_table "recruit_snapshots", force: :cascade do |t|
    t.bigint "season_id", null: false
    t.bigint "week_id"
    t.integer "dynasty_api_period_id", null: false
    t.string "period_label", null: false
    t.bigint "prospect_key", null: false
    t.integer "national_rank"
    t.string "name"
    t.string "position"
    t.integer "stars"
    t.string "stage"
    t.boolean "signed", default: false, null: false
    t.bigint "committed_college_id"
    t.jsonb "top_schools", default: [], null: false
    t.boolean "final", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["committed_college_id"], name: "index_recruit_snapshots_on_committed_college_id"
    t.index ["season_id", "dynasty_api_period_id"], name: "index_recruit_snapshots_on_season_id_and_dynasty_api_period_id"
    t.index ["season_id", "prospect_key", "dynasty_api_period_id"], name: "index_recruit_snapshots_uniqueness", unique: true
    t.index ["season_id"], name: "index_recruit_snapshots_on_season_id"
    t.index ["week_id"], name: "index_recruit_snapshots_on_week_id"
  end

  create_table "recruiting_seasons", force: :cascade do |t|
    t.bigint "college_season_id", null: false
    t.integer "ranking"
    t.float "points"
    t.integer "total_signed"
    t.integer "nil_spent"
    t.integer "five_stars"
    t.integer "four_stars"
    t.integer "three_stars"
    t.integer "two_stars"
    t.integer "one_stars"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["college_season_id"], name: "index_recruiting_seasons_on_college_season_id", unique: true
  end

  create_table "roster_slots", force: :cascade do |t|
    t.bigint "position_board_id", null: false
    t.bigint "player_id", null: false
    t.integer "slot_number", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["player_id"], name: "index_roster_slots_on_player_id"
    t.index ["position_board_id", "player_id"], name: "index_roster_slots_on_position_board_id_and_player_id", unique: true
    t.index ["position_board_id", "slot_number"], name: "index_roster_slots_on_position_board_id_and_slot_number", unique: true
    t.index ["position_board_id"], name: "index_roster_slots_on_position_board_id"
  end

  create_table "schedule_options", force: :cascade do |t|
    t.bigint "college_season_id", null: false
    t.bigint "week_id", null: false
    t.bigint "opponent_college_id", null: false
    t.integer "rank"
    t.boolean "suggested", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "ranked", default: false, null: false
    t.index ["college_season_id", "week_id", "opponent_college_id"], name: "index_schedule_options_uniqueness", unique: true
    t.index ["college_season_id"], name: "index_schedule_options_on_college_season_id"
    t.index ["opponent_college_id"], name: "index_schedule_options_on_opponent_college_id"
    t.index ["week_id"], name: "index_schedule_options_on_week_id"
  end

  create_table "schedule_picks", force: :cascade do |t|
    t.bigint "college_season_id", null: false
    t.bigint "week_id", null: false
    t.bigint "opponent_college_id", null: false
    t.boolean "is_away", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["college_season_id", "week_id"], name: "index_schedule_picks_on_college_season_id_and_week_id", unique: true
    t.index ["college_season_id"], name: "index_schedule_picks_on_college_season_id"
    t.index ["opponent_college_id"], name: "index_schedule_picks_on_opponent_college_id"
    t.index ["week_id"], name: "index_schedule_picks_on_week_id"
  end

  create_table "season_awards", force: :cascade do |t|
    t.bigint "season_id", null: false
    t.bigint "award_id", null: false
    t.bigint "student_season_id"
    t.bigint "coach_id"
    t.string "stat_line"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["award_id"], name: "index_season_awards_on_award_id"
    t.index ["coach_id"], name: "index_season_awards_on_coach_id"
    t.index ["season_id", "award_id"], name: "index_season_awards_on_season_id_and_award_id", unique: true
    t.index ["season_id"], name: "index_season_awards_on_season_id"
    t.index ["student_season_id"], name: "index_season_awards_on_student_season_id"
    t.check_constraint "(student_season_id IS NOT NULL) <> (coach_id IS NOT NULL)", name: "season_awards_exactly_one_recipient"
  end

  create_table "seasons", force: :cascade do |t|
    t.integer "year", null: false
    t.bigint "dynasty_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.text "chronicle"
    t.index ["dynasty_id"], name: "index_seasons_on_dynasty_id"
  end

  create_table "signed_recruits", force: :cascade do |t|
    t.bigint "college_season_id", null: false
    t.bigint "week_id", null: false
    t.bigint "student_id"
    t.string "first_name"
    t.string "last_name", null: false
    t.string "position", null: false
    t.integer "star_rating"
    t.integer "nil_amount"
    t.integer "national_rank"
    t.integer "position_rank"
    t.integer "state_rank"
    t.string "state"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "transfer", default: false, null: false
    t.string "class_year"
    t.integer "overall"
    t.bigint "dynasty_api_prospect_key"
    t.index ["college_season_id"], name: "index_signed_recruits_on_college_season_id"
    t.index ["dynasty_api_prospect_key"], name: "index_signed_recruits_on_dynasty_api_prospect_key"
    t.index ["student_id"], name: "index_signed_recruits_on_student_id"
    t.index ["week_id"], name: "index_signed_recruits_on_week_id"
  end

  create_table "solid_queue_blocked_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.string "queue_name", null: false
    t.integer "priority", default: 0, null: false
    t.string "concurrency_key", null: false
    t.datetime "expires_at", null: false
    t.datetime "created_at", null: false
    t.index ["concurrency_key", "priority", "job_id"], name: "index_solid_queue_blocked_executions_for_release"
    t.index ["expires_at", "concurrency_key"], name: "index_solid_queue_blocked_executions_for_maintenance"
    t.index ["job_id"], name: "index_solid_queue_blocked_executions_on_job_id", unique: true
  end

  create_table "solid_queue_claimed_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.bigint "process_id"
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_claimed_executions_on_job_id", unique: true
    t.index ["process_id", "job_id"], name: "index_solid_queue_claimed_executions_on_process_id_and_job_id"
  end

  create_table "solid_queue_failed_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.text "error"
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_failed_executions_on_job_id", unique: true
  end

  create_table "solid_queue_jobs", force: :cascade do |t|
    t.string "queue_name", null: false
    t.string "class_name", null: false
    t.text "arguments"
    t.integer "priority", default: 0, null: false
    t.string "active_job_id"
    t.datetime "scheduled_at"
    t.datetime "finished_at"
    t.string "concurrency_key"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["active_job_id"], name: "index_solid_queue_jobs_on_active_job_id"
    t.index ["class_name"], name: "index_solid_queue_jobs_on_class_name"
    t.index ["finished_at"], name: "index_solid_queue_jobs_on_finished_at"
    t.index ["queue_name", "finished_at"], name: "index_solid_queue_jobs_for_filtering"
    t.index ["scheduled_at", "finished_at"], name: "index_solid_queue_jobs_for_alerting"
  end

  create_table "solid_queue_pauses", force: :cascade do |t|
    t.string "queue_name", null: false
    t.datetime "created_at", null: false
    t.index ["queue_name"], name: "index_solid_queue_pauses_on_queue_name", unique: true
  end

  create_table "solid_queue_processes", force: :cascade do |t|
    t.string "kind", null: false
    t.datetime "last_heartbeat_at", null: false
    t.bigint "supervisor_id"
    t.integer "pid", null: false
    t.string "hostname"
    t.text "metadata"
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.index ["last_heartbeat_at"], name: "index_solid_queue_processes_on_last_heartbeat_at"
    t.index ["name", "supervisor_id"], name: "index_solid_queue_processes_on_name_and_supervisor_id", unique: true
    t.index ["supervisor_id"], name: "index_solid_queue_processes_on_supervisor_id"
  end

  create_table "solid_queue_ready_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.string "queue_name", null: false
    t.integer "priority", default: 0, null: false
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_ready_executions_on_job_id", unique: true
    t.index ["priority", "job_id"], name: "index_solid_queue_poll_all"
    t.index ["queue_name", "priority", "job_id"], name: "index_solid_queue_poll_by_queue"
  end

  create_table "solid_queue_recurring_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.string "task_key", null: false
    t.datetime "run_at", null: false
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_recurring_executions_on_job_id", unique: true
    t.index ["task_key", "run_at"], name: "index_solid_queue_recurring_executions_on_task_key_and_run_at", unique: true
  end

  create_table "solid_queue_recurring_tasks", force: :cascade do |t|
    t.string "key", null: false
    t.string "schedule", null: false
    t.string "command", limit: 2048
    t.string "class_name"
    t.text "arguments"
    t.string "queue_name"
    t.integer "priority", default: 0
    t.boolean "static", default: true, null: false
    t.text "description"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["key"], name: "index_solid_queue_recurring_tasks_on_key", unique: true
    t.index ["static"], name: "index_solid_queue_recurring_tasks_on_static"
  end

  create_table "solid_queue_scheduled_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.string "queue_name", null: false
    t.integer "priority", default: 0, null: false
    t.datetime "scheduled_at", null: false
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_scheduled_executions_on_job_id", unique: true
    t.index ["scheduled_at", "priority", "job_id"], name: "index_solid_queue_dispatch_all"
  end

  create_table "solid_queue_semaphores", force: :cascade do |t|
    t.string "key", null: false
    t.integer "value", default: 1, null: false
    t.datetime "expires_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["expires_at"], name: "index_solid_queue_semaphores_on_expires_at"
    t.index ["key", "value"], name: "index_solid_queue_semaphores_on_key_and_value"
    t.index ["key"], name: "index_solid_queue_semaphores_on_key", unique: true
  end

  create_table "squads", force: :cascade do |t|
    t.string "name", null: false
    t.bigint "team_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["team_id", "name"], name: "index_squads_on_team_id_and_name", unique: true
    t.index ["team_id"], name: "index_squads_on_team_id"
  end

  create_table "student_game_stats", force: :cascade do |t|
    t.bigint "game_id", null: false
    t.bigint "student_season_id", null: false
    t.float "passing_rating"
    t.integer "passing_yards"
    t.integer "passing_tds"
    t.integer "passing_interceptions"
    t.integer "passing_longest"
    t.integer "passing_sacks_taken"
    t.integer "passing_completions"
    t.integer "passing_attempts"
    t.float "passing_avg"
    t.integer "rushing_carries"
    t.integer "rushing_yards"
    t.float "rushing_avg"
    t.integer "rushing_tds"
    t.integer "rushing_fumbles"
    t.integer "rushing_yac"
    t.integer "rushing_longest"
    t.integer "receiving_receptions"
    t.integer "receiving_yards"
    t.float "receiving_avg"
    t.integer "receiving_tds"
    t.integer "receiving_rac"
    t.integer "receiving_longest"
    t.integer "receiving_drop"
    t.integer "defense_solo_tackles"
    t.integer "defense_assist_tackles"
    t.integer "defense_tackles"
    t.integer "defense_tfl"
    t.float "defense_sacks"
    t.integer "defense_interceptions"
    t.integer "defense_interceptions_longest"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "defense_interceptions_yards"
    t.float "defense_interceptions_avg"
    t.integer "defense_deflections"
    t.integer "defense_forced_fumbles"
    t.integer "defense_fumble_recoveries"
    t.integer "defense_fumble_return_yards"
    t.integer "defense_blocks"
    t.integer "defense_safeties"
    t.integer "defense_touchdowns"
    t.integer "kicking_fgm"
    t.integer "kicking_fga"
    t.integer "kicking_fg_longest"
    t.integer "kicking_xpm"
    t.integer "kicking_xpa"
    t.integer "punting_punts"
    t.integer "punting_yards"
    t.integer "punting_longest"
    t.integer "punting_inside_20"
    t.integer "punting_touchbacks"
    t.integer "kick_returns"
    t.integer "kick_return_yards"
    t.integer "kick_return_tds"
    t.integer "kick_return_longest"
    t.integer "punt_returns"
    t.integer "punt_return_yards"
    t.integer "punt_return_tds"
    t.integer "punt_return_longest"
    t.integer "blocking_pancakes"
    t.integer "blocking_sacks_allowed"
    t.index ["game_id", "student_season_id"], name: "index_student_game_stats_on_game_and_student_season", unique: true
    t.index ["game_id"], name: "index_student_game_stats_on_game_id"
    t.index ["student_season_id"], name: "index_student_game_stats_on_student_season_id"
  end

  create_table "student_seasons", force: :cascade do |t|
    t.string "class_year", null: false
    t.string "position", null: false
    t.integer "overall"
    t.integer "nil_amount"
    t.string "dev_trait"
    t.integer "speed"
    t.bigint "student_id", null: false
    t.bigint "college_season_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "acceleration"
    t.integer "agility"
    t.integer "change_of_direction"
    t.integer "strength"
    t.integer "awareness"
    t.boolean "in_portal", default: false, null: false
    t.jsonb "ratings", default: {}, null: false
    t.string "archetype"
    t.integer "height_inches"
    t.integer "weight_lbs"
    t.string "dynasty_rewired_player_id"
    t.integer "jersey"
    t.string "dynasty_api_player_key"
    t.index ["college_season_id"], name: "index_student_seasons_on_college_season_id"
    t.index ["dynasty_api_player_key"], name: "index_student_seasons_on_dynasty_api_player_key"
    t.index ["dynasty_rewired_player_id"], name: "index_student_seasons_on_dynasty_rewired_player_id"
    t.index ["student_id", "college_season_id"], name: "index_student_seasons_on_student_id_and_college_season_id", unique: true
    t.index ["student_id"], name: "index_student_seasons_on_student_id"
  end

  create_table "students", force: :cascade do |t|
    t.string "first_name"
    t.string "last_name"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "home_state"
    t.string "hometown"
  end

  create_table "team_stat_snapshots", force: :cascade do |t|
    t.bigint "college_season_id", null: false
    t.bigint "week_id"
    t.string "source", null: false
    t.integer "dynasty_api_period_id"
    t.integer "games_played", null: false
    t.float "yards_per_play"
    t.integer "points_scored"
    t.integer "total_offensive_yards"
    t.integer "passing_yards"
    t.integer "passing_touchdowns"
    t.integer "rushing_yards"
    t.integer "rushing_touchdowns"
    t.integer "first_downs"
    t.integer "sacks_allowed"
    t.integer "points_allowed"
    t.integer "total_yards_allowed"
    t.integer "passing_yards_allowed"
    t.integer "rushing_yards_allowed"
    t.integer "defensive_sacks"
    t.integer "defensive_interceptions"
    t.integer "fumble_recoveries"
    t.integer "third_down_conversions"
    t.integer "third_down_attempts"
    t.integer "fourth_down_conversions"
    t.integer "fourth_down_attempts"
    t.integer "two_point_conversions"
    t.integer "two_point_attempts"
    t.integer "red_zone_trips"
    t.integer "red_zone_touchdowns"
    t.integer "red_zone_field_goals"
    t.integer "red_zone_trips_allowed"
    t.integer "red_zone_touchdowns_allowed"
    t.integer "red_zone_field_goals_allowed"
    t.integer "penalties"
    t.integer "penalty_yards"
    t.integer "giveaways"
    t.integer "takeaways"
    t.integer "fumbles_lost"
    t.integer "interceptions_thrown"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["college_season_id", "week_id"], name: "index_team_stat_snapshots_on_college_season_id_and_week_id", unique: true
    t.index ["college_season_id"], name: "index_team_stat_snapshots_on_college_season_id"
    t.index ["week_id"], name: "index_team_stat_snapshots_on_week_id"
  end

  create_table "teams", force: :cascade do |t|
    t.string "name", null: false
    t.bigint "user_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "college_id"
    t.bigint "dynasty_id"
    t.boolean "auto_import_signed_recruits", default: false, null: false
    t.jsonb "dismissed_prospects", default: [], null: false
    t.index ["college_id"], name: "index_teams_on_college_id"
    t.index ["dynasty_id"], name: "index_teams_on_dynasty_id"
    t.index ["user_id", "name"], name: "index_teams_on_user_id_and_name", unique: true
    t.index ["user_id"], name: "index_teams_on_user_id"
  end

  create_table "users", force: :cascade do |t|
    t.string "name"
    t.string "email", default: "", null: false
    t.string "encrypted_password", default: "", null: false
    t.string "jti", default: "", null: false
    t.string "reset_password_token"
    t.datetime "reset_password_sent_at"
    t.datetime "remember_created_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["email"], name: "index_users_on_email", unique: true
    t.index ["jti"], name: "index_users_on_jti", unique: true
    t.index ["reset_password_token"], name: "index_users_on_reset_password_token", unique: true
  end

  create_table "weeks", force: :cascade do |t|
    t.integer "number", null: false
    t.string "name"
    t.bigint "season_id", null: false
    t.boolean "conference_championship", default: false, null: false
    t.boolean "post_season", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["season_id"], name: "index_weeks_on_season_id"
  end

  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "all_americans", "student_seasons"
  add_foreign_key "bowl_projections", "colleges", column: "projected_away_college_id"
  add_foreign_key "bowl_projections", "colleges", column: "projected_home_college_id"
  add_foreign_key "bowl_projections", "weeks"
  add_foreign_key "coaches", "dynasties"
  add_foreign_key "college_game_stats", "colleges"
  add_foreign_key "college_game_stats", "games"
  add_foreign_key "college_seasons", "coaches"
  add_foreign_key "college_seasons", "coaches", column: "offseason_coach_id"
  add_foreign_key "college_seasons", "colleges"
  add_foreign_key "college_seasons", "seasons"
  add_foreign_key "college_week_rankings", "colleges"
  add_foreign_key "college_week_rankings", "weeks"
  add_foreign_key "dynasties", "users"
  add_foreign_key "game_picks", "games"
  add_foreign_key "game_videos", "games"
  add_foreign_key "games", "colleges", column: "away_college_id"
  add_foreign_key "games", "colleges", column: "home_college_id"
  add_foreign_key "games", "student_seasons", column: "defensive_player_of_game_id"
  add_foreign_key "games", "student_seasons", column: "offensive_player_of_game_id"
  add_foreign_key "games", "weeks"
  add_foreign_key "heisman_candidates", "student_seasons"
  add_foreign_key "heisman_candidates", "weeks"
  add_foreign_key "injuries", "games"
  add_foreign_key "injuries", "student_seasons"
  add_foreign_key "player_flags", "flags"
  add_foreign_key "player_flags", "players"
  add_foreign_key "players", "position_boards"
  add_foreign_key "players", "signed_recruits", on_delete: :nullify
  add_foreign_key "players", "squads"
  add_foreign_key "players", "students", on_delete: :nullify
  add_foreign_key "players", "teams"
  add_foreign_key "players_of_the_week", "student_seasons"
  add_foreign_key "players_of_the_week", "weeks"
  add_foreign_key "poll_rankings", "colleges"
  add_foreign_key "poll_rankings", "weeks"
  add_foreign_key "portal_statuses", "college_seasons"
  add_foreign_key "portal_statuses", "student_seasons"
  add_foreign_key "position_boards", "squads"
  add_foreign_key "position_boards", "teams"
  add_foreign_key "recruit_snapshots", "colleges", column: "committed_college_id"
  add_foreign_key "recruit_snapshots", "seasons"
  add_foreign_key "recruit_snapshots", "weeks"
  add_foreign_key "recruiting_seasons", "college_seasons"
  add_foreign_key "roster_slots", "players"
  add_foreign_key "roster_slots", "position_boards"
  add_foreign_key "schedule_options", "college_seasons"
  add_foreign_key "schedule_options", "colleges", column: "opponent_college_id"
  add_foreign_key "schedule_options", "weeks"
  add_foreign_key "schedule_picks", "college_seasons"
  add_foreign_key "schedule_picks", "colleges", column: "opponent_college_id"
  add_foreign_key "schedule_picks", "weeks"
  add_foreign_key "season_awards", "awards"
  add_foreign_key "season_awards", "coaches"
  add_foreign_key "season_awards", "seasons"
  add_foreign_key "season_awards", "student_seasons"
  add_foreign_key "seasons", "dynasties"
  add_foreign_key "signed_recruits", "college_seasons"
  add_foreign_key "signed_recruits", "students"
  add_foreign_key "signed_recruits", "weeks"
  add_foreign_key "solid_queue_blocked_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_claimed_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_failed_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_ready_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_recurring_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_scheduled_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "squads", "teams"
  add_foreign_key "student_game_stats", "games"
  add_foreign_key "student_game_stats", "student_seasons"
  add_foreign_key "student_seasons", "college_seasons"
  add_foreign_key "student_seasons", "students"
  add_foreign_key "team_stat_snapshots", "college_seasons"
  add_foreign_key "team_stat_snapshots", "weeks"
  add_foreign_key "teams", "colleges"
  add_foreign_key "teams", "dynasties"
  add_foreign_key "teams", "users"
  add_foreign_key "weeks", "seasons"
end
