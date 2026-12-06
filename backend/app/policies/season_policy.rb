class SeasonPolicy < ApplicationPolicy
  def show?
    owner?
  end

  def create?
    owner?
  end

  def destroy?
    owner?
  end

  def assign_offseason_coach?
    owner?
  end

  def analyze_schedule?
    owner?
  end

  def capture_schedule_start?
    owner?
  end

  def capture_schedule_status?
    owner?
  end

  def capture_schedule_stop?
    owner?
  end

  def capture_top25_start?
    owner?
  end

  def capture_top25_status?
    owner?
  end

  def capture_top25_stop?
    owner?
  end

  def analyze_schedule_status?
    owner?
  end

  def commit_schedule?
    owner?
  end

  def analyze_all_americans?
    owner?
  end

  def commit_all_americans?
    owner?
  end

  def analyze_nil_spend?
    owner?
  end

  def commit_nil_spend?
    owner?
  end

  def analyze_injuries?
    owner?
  end

  def commit_injuries?
    owner?
  end

  def team_attributes?
    owner?
  end

  def calculate_team_ratings?
    owner?
  end

  def analyze_team_stats?
    owner?
  end

  def commit_team_stats?
    owner?
  end

  def analyze_recruiting?
    owner?
  end

  def commit_recruiting?
    owner?
  end

  def analyze_recruitment_trail?
    owner?
  end

  def commit_recruitment_trail?
    owner?
  end

  def signed_recruit_overalls?
    owner?
  end

  def commit_signed_recruit_overalls?
    owner?
  end

  def analyze_players_of_the_week?
    owner?
  end

  def commit_players_of_the_week?
    owner?
  end

  def start_roster_video?
    owner?
  end

  def roster_video_status?
    owner?
  end

  def start_transfer_video?
    owner?
  end

  def transfer_video_status?
    owner?
  end

  def commit_transfers?
    owner?
  end

  def start_team_builder_export?
    owner?
  end

  def team_builder_export_status?
    owner?
  end

  def team_builder_csv?
    owner?
  end

  def analyze_roster_import?
    owner?
  end

  def commit_roster_import?
    owner?
  end

  def search_previous_students?
    owner?
  end

  def analyze_portal_preview?
    owner?
  end

  def commit_portal_preview?
    owner?
  end

  def portal_statuses?
    owner?
  end

  def offseason_teams?
    owner?
  end

  def coach_assignments?
    owner?
  end

  def commit_coach_assignments?
    owner?
  end

  def coach_info?
    owner?
  end

  def award_winners?
    owner?
  end

  def commit_award_winners?
    owner?
  end

  def show_podcast_episode?
    owner?
  end

  # Prepare / produce / publish / edit the script: these spend API credits and publish to the feed.
  def manage_podcast_episode?
    owner?
  end

  def owner?
    record.dynasty.user == user
  end
end
