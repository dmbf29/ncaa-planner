# Which service the league sync reads: Dynasty API (DynastyApi, the default since December 2026) or Dynasty Rewired
# (DynastyRewired, kept so the app can go back to it). Set LEAGUE_SYNC_SOURCE=dynasty_rewired in backend/.env to switch;
# both namespaces offer the same Sync, Rosters and RecruitPool classes, so callers go through here.
module LeagueSync
  SOURCES = { "dynasty_api" => "Dynasty API", "dynasty_rewired" => "Dynasty Rewired" }.freeze
  # The first week whose Top 25 is the CFP poll rather than the media poll.
  CFP_FIRST_WEEK = 10

  def self.source
    ENV["LEAGUE_SYNC_SOURCE"].presence_in(SOURCES.keys) || "dynasty_api"
  end

  def self.label
    SOURCES.fetch(source)
  end

  def self.namespace
    source == "dynasty_rewired" ? DynastyRewired : DynastyApi
  end

  def self.sync(season) = namespace::Sync.new(season)
  def self.rosters(season) = namespace::Rosters.new(season)
  def self.recruit_pool(season) = namespace::RecruitPool.new(season)

  # Every school's recruiting-pitch grades (DynastyApi::SchoolGrades); Dynasty Rewired has none, so nil there.
  def self.school_grades(season) = source == "dynasty_api" ? DynastyApi::SchoolGrades.new(season) : nil

  # Either client's error, for controllers to rescue whichever source is on.
  def self.errors
    [ DynastyApi::Client::Error, DynastyRewired::Client::Error ]
  end
end
