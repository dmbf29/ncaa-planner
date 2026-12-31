class TeamPolicy < ApplicationPolicy
  class Scope < Scope
    def resolve
      @scope.where(user: @user)
    end
  end

  def index?
    true
  end

  def create?
    true
  end

  def dynasty_options?
    true
  end

  def import_roster?
    owner?
  end

  def analyze_roster_update?
    owner?
  end

  def start_roster_video?
    owner?
  end

  def roster_video_status?
    owner?
  end

  def commit_roster_update?
    owner?
  end

  def dynasty_sync?
    owner?
  end

  def apply_dynasty_sync?
    owner?
  end

  def recruit_suggestions?
    owner?
  end

  def add_recruit_suggestions?
    owner?
  end

  def dismiss_recruit_suggestion?
    owner?
  end
end
