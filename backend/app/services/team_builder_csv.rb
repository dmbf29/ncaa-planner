require "csv"

# Builds a Team Builder Unleashed CSV (teamcrafters.net's browser extension for EA's Team Builder) from a school's
# roster as imported from Dynasty Rewired, so the team can be played outside the dynasty. Format and roster rules
# come from the extension's csv-import.js (copy in tools/team_builder_csv/ref/).
#
# The API's ratings use EA's internal codes; RATING_CODES maps each CSV column to one. Every pairing was found by
# matching 82 UL Monroe 2028 players' API ratings against the same players read off a screen recording: for each
# column one code agreed far more often than any other (most for nearly all 82; the lower ones are ratings that
# moved between the API capture and the recording, e.g. awareness).
#
# Not available from the API, and optional to the importer (it keeps its template's value): handedness, hometown,
# skin tone/portrait and dev trait.
class TeamBuilderCsv
  RATING_CODES = {
    "SPD" => "PSPD", "STR" => "PSTR", "AGI" => "PAGI", "ACC" => "PACC", "AWR" => "PAWR", "BTK" => "PBTK",
    "TRK" => "PLTR", "COD" => "CODR", "BCV" => "PBCV", "SFA" => "PLSA", "SPM" => "PLSM", "JKM" => "PLJM",
    "CAR" => "PCAR", "CTH" => "PCTH", "SRR" => "PRRS", "MRR" => "PRRM", "DRR" => "PRRD", "CIT" => "PLCI",
    "SPC" => "PLSC", "RLS" => "PLRL", "JMP" => "PJMP", "THP" => "PTHP", "SAC" => "PTAS", "MAC" => "PTAM",
    "DAC" => "PTAD", "RUN" => "PTOR", "TUP" => "PTUP", "BSK" => "PBSK", "PAC" => "PPLA", "TAK" => "PTAK",
    "POW" => "PLHT", "PMV" => "PLPM", "FMV" => "PFMS", "BSH" => "PBSG", "PUR" => "PLPU", "PRC" => "PLPR",
    "MCV" => "PLMC", "ZCV" => "PLZC", "PRS" => "PLPE", "PBK" => "PPBK", "PBP" => "PPBP", "PBF" => "PPBF",
    "RBK" => "PRBK", "RBP" => "PRBP", "RPF" => "PRBF", "LBK" => "PLBK", "IBL" => "PLIB", "KPW" => "PKPR",
    "KAC" => "PKAC", "RET" => "PKRT", "STA" => "PSTA", "INJ" => "PINJ", "TGH" => "PTGH", "LSP" => "LONG"
  }.freeze
  BIO_COLUMNS = %w[firstName lastName position jerseyNumber classYear heightInches weightLbs isLefty skinTone
                   portraitId devTrait homeTown homeTownState].freeze
  HEADER = BIO_COLUMNS + RATING_CODES.keys

  # The game now shows EDG/MIKE/WILL/SAM; the importer only accepts EA's older position codes.
  POSITIONS = { "LEDG" => "LE", "REDG" => "RE", "MIKE" => "MLB", "WILL" => "LOLB", "SAM" => "ROLB" }.freeze
  MIN_PLAYERS = 45
  MAX_PLAYERS = 85
  POSITION_MINIMUMS = {
    "QB" => 2, "HB" => 3, "WR" => 5, "TE" => 2, "LT" => 1, "LG" => 1, "C" => 1, "RG" => 1, "RT" => 1, "LE" => 2,
    "RE" => 2, "DT" => 3, "LOLB" => 1, "ROLB" => 1, "MLB" => 2, "CB" => 2, "FS" => 2, "SS" => 1, "K" => 1, "P" => 1
  }.freeze
  GROUP_MINIMUMS = { "LT+LG+C+RG+RT" => [ %w[LT LG C RG RT], 8 ], "LOLB+ROLB" => [ %w[LOLB ROLB], 3 ] }.freeze

  Result = Struct.new(:csv, :filename, :player_count, :skipped, :problems, keyword_init: true)

  def initialize(college_season)
    @college_season = college_season
  end

  def call
    usable, unusable = @college_season.student_seasons.includes(:student).partition { |ss| complete?(ss) }
    rows = usable.sort_by { |ss| -ss.overall.to_i }.map { |ss| row(ss) }
    Result.new(
      csv: CSV.generate { |csv| ([ HEADER ] + rows).each { |r| csv << r } },
      filename: "#{@college_season.college.name.parameterize}-team-builder.csv",
      player_count: rows.size,
      skipped: unusable.map { |ss| "#{ss.student.name}: no ratings from the Dynasty Rewired import" },
      problems: roster_problems(rows)
    )
  end

  private

  def complete?(ss)
    RATING_CODES.values.all? { |code| ss.ratings[code].is_a?(Integer) }
  end

  def row(ss)
    bio = [ ss.student.first_name, ss.student.last_name, POSITIONS.fetch(ss.position, ss.position), ss.jersey,
            ss.class_year.to_s[/FR|SO|JR|SR/], ss.height_inches, ss.weight_lbs, nil, nil, nil, nil, nil, nil ]
    bio + RATING_CODES.values.map { |code| ss.ratings[code].clamp(0, 99) }
  end

  # The importer refuses the whole file over any of these, so say so up front (a thin in-game roster needs
  # fill-in players added by hand).
  def roster_problems(rows)
    counts = rows.map { |r| r[2] }.tally
    problems = []
    problems << "Only #{rows.size} players; the importer needs at least #{MIN_PLAYERS}." if rows.size < MIN_PLAYERS
    problems << "#{rows.size} players; the importer allows at most #{MAX_PLAYERS}." if rows.size > MAX_PLAYERS
    POSITION_MINIMUMS.each do |position, min|
      have = counts.fetch(position, 0)
      problems << "#{position}: has #{have}, needs #{min}." if have < min
    end
    GROUP_MINIMUMS.each do |label, (positions, min)|
      have = positions.sum { |position| counts.fetch(position, 0) }
      problems << "#{label}: has #{have}, needs #{min}." if have < min
    end
    problems
  end
end
