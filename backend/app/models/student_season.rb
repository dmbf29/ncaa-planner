class StudentSeason < ApplicationRecord
  belongs_to :student
  belongs_to :college_season
  has_many :student_game_stats, dependent: :destroy
  has_many :all_americans, dependent: :destroy
  has_many :heisman_candidates, dependent: :destroy
  has_many :players_of_the_week, class_name: "PlayerOfTheWeek", dependent: :destroy
  has_many :injuries, dependent: :destroy
  has_many :season_awards, dependent: :destroy

  # Dynasty Rewired's rating codes (the `ratings` column) => our names. Identified by averaging each code
  # by position across every imported player (PTHP is ~85 for QBs and ~25 for everyone else, ...). Codes
  # left out are hidden or unused: they're flat across positions (PLCF, POIN, POVM, PRSE), always 0
  # (PMOR, PODR, POPD, POPH, POSZ), the old single throw accuracy (PTHA, ~25 even for QBs), or unclear (LONG).
  # The six athletic ratings also have their own columns, which are what the app reads.
  RATING_CODES = {
    "PSPD" => "speed", "PACC" => "acceleration", "PAGI" => "agility", "CODR" => "change_of_direction",
    "PSTR" => "strength", "PAWR" => "awareness", "PJMP" => "jumping", "PSTA" => "stamina", "PINJ" => "injury",
    "PTGH" => "toughness",
    "PCAR" => "carrying", "PBCV" => "ball_carrier_vision", "PBTK" => "break_tackle", "PLTR" => "trucking",
    "PLSA" => "stiff_arm", "PLJM" => "juke_move", "PLSM" => "spin_move",
    "PCTH" => "catching", "PLCI" => "catch_in_traffic", "PLSC" => "spectacular_catch", "PLRL" => "release",
    "PRRS" => "short_route_running", "PRRM" => "medium_route_running", "PRRD" => "deep_route_running",
    "PKRT" => "kick_return",
    "PTHP" => "throw_power", "PTAS" => "short_accuracy", "PTAM" => "medium_accuracy", "PTAD" => "deep_accuracy",
    "PTOR" => "throw_on_the_run", "PTUP" => "throw_under_pressure", "PPLA" => "play_action", "PBSK" => "break_sack",
    "PPBK" => "pass_block", "PPBP" => "pass_block_power", "PPBF" => "pass_block_finesse", "PRBK" => "run_block",
    "PRBP" => "run_block_power", "PRBF" => "run_block_finesse", "PLBK" => "lead_block", "PLIB" => "impact_blocking",
    "PTAK" => "tackle", "PLHT" => "hit_power", "PLPU" => "pursuit", "PLPR" => "play_recognition",
    "PBSG" => "block_shedding", "PLPM" => "power_moves", "PFMS" => "finesse_moves", "PLMC" => "man_coverage",
    "PLZC" => "zone_coverage", "PLPE" => "press",
    "PKPR" => "kick_power", "PKAC" => "kick_accuracy"
  }.freeze

  # Every rating Dynasty Rewired has for this player under our names; empty for players added any other way.
  def named_ratings
    RATING_CODES.each_with_object({}) do |(code, name), result|
      result[name] = ratings[code] if ratings&.key?(code)
    end
  end

  validates :student_id, uniqueness: { scope: :college_season_id }
  validates :class_year, presence: true
  validates :position, presence: true
end
