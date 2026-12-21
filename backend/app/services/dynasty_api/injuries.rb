module DynastyApi
  # Every injured player on Dynasty API's rosters (all FBS teams; the player card's injury type and "OUT N WEEKS") as
  # Injury rows. An injury needs the game it happened in: the in-game injury report lists one the week after it happens,
  # so a player first seen injured in the current week was hurt in his team's latest game before it, and
  # `weeks_out` is set so Injury#return_week_number is this week plus the card's count. (An injury already on the card
  # the first time Dynasty API read the league, in 2029 Week 3, is put on the team's game before that week even if it
  # happened earlier; its return week is still right.)
  # A player who already has an injury that is still active this week is skipped (the same injury, seen again on a
  # later sync); a healed player isn't touched, since injuries are history. So is one whose same injury already had him
  # out for that latest game: he can't have been hurt in it, the roster is just a sync behind the week.
  class Injuries
    # EA's injury type => the wording of the game's injury report (the descriptions saved from its screenshots).
    DESCRIPTIONS = {
      "AnkleAchillesTear" => "Torn Achilles", "AnkleDislocated" => "Dislocated Ankle", "ArmTornBicep" => "Torn Bicep",
      "ArmTornTricep" => "Torn Tricep", "BackRupturedDisk" => "Ruptured Disk", "ElbowDislocate" => "Dislocated Elbow",
      "ElbowDislocated" => "Dislocated Elbow", "ElbowFracture" => "Fractured Elbow", "FootBrokenToe" => "Broken Toe",
      "FootFracture" => "Fractured Foot", "HandThumbBroken" => "Broken Thumb", "HandWristBroken" => "Broken Wrist",
      "HipDislocation" => "Dislocated Hip", "HipFracture" => "Fractured Hip", "HipTailboneBroken" => "Broken Tailbone",
      "KneeACLCompleteTear" => "Torn ACL", "KneeACLPartialTear" => "Partial ACL Tear", "KneeCartilageTear" => "Knee Cartilage Tear",
      "KneeMCLTear" => "Torn MCL", "KneePCLPartialTear" => "Partial PCL Tear", "LegFibulaBroken" => "Broken Fibula",
      "LegGroinPull" => "Pulled Groin", "LegHamstringTear" => "Torn Hamstring", "LegQuadTear" => "Torn Quad",
      "RibBrokenRibs" => "Broken Ribs", "RibCollarboneBroken" => "Broken Collarbone", "RibPectoralTear" => "Torn Pectoral",
      "ShoulderBladeFracture" => "Fractured Shoulder Blade", "ShoulderRotatorCuffTear" => "Torn Rotator Cuff",
      "ShoulderTear" => "Torn Shoulder"
    }.freeze
    # Length variants of the same injury ("HipDislocationCoupleGames").
    LENGTH_SUFFIX = /(SeveralGames|CoupleGames|Couple|Season)\z/

    Row = Struct.new(:student_season, :game, :description, :weeks_out, keyword_init: true)
    Result = Struct.new(:week, :rows, :already, :no_game, :unmatched, keyword_init: true)

    def self.describe(type)
      base = type.to_s.sub(LENGTH_SUFFIX, "")
      DESCRIPTIONS[base] || base.gsub(/([a-z])([A-Z])/, '\1 \2').gsub(/([A-Z]+)([A-Z][a-z])/, '\1 \2')
    end

    def initialize(client, season, datasets: Datasets.new(client, season))
      @client = client
      @season = season
      @datasets = datasets
    end

    def call
      number = DynastyRewired::WeekResults.game_week_number(@datasets.current_label)
      week = number && @season.weeks.find_by(number: number)
      result = Result.new(week: week, rows: [], already: 0, no_game: [], unmatched: [])
      return result unless week

      players = @datasets.players_by_key
      @client.rosters(@season.year).select { |player| player["injured"] && player["injury"] }.each do |player|
        student_season = players[player["player_key"].to_s]
        next result.unmatched << "#{player['first_name']} #{player['last_name']}" unless student_season
        next result.already += 1 if student_season.injuries.any? { |injury| injury.active_as_of?(week) }

        game = last_game(student_season.college_season.college_id, week)
        description = self.class.describe(player.dig("injury", "type"))
        next result.no_game << "#{student_season.student.name} (#{description})" unless game
        next result.already += 1 if already_out?(student_season, description, game)

        # The card counts from this week; Injury counts from the week after the game. After a bye those differ.
        weeks_out = [ player.dig("injury", "weeks_out").to_i, 1 ].max + (week.number - 1 - game.week.number)
        result.rows << Row.new(student_season: student_season, game: game, description: description, weeks_out: weeks_out)
      end
      result
    end

    def self.commit(result)
      result.rows.each do |row|
        row.student_season.injuries.create!(game: row.game, description: row.description, weeks_out: row.weeks_out)
      end
      result.rows.size
    end

    private

    # Hurt before `game` with the same injury and not back until after it.
    def already_out?(student_season, description, game)
      student_season.injuries.any? do |injury|
        injury.description == description && injury.game.week.number < game.week.number && injury.active_as_of?(game.week)
      end
    end

    # The college's latest game before `week`. Its score isn't required: the league has moved on, so it was played,
    # and its result may be waiting in this same sync.
    def last_game(college_id, week)
      games.select { |game| game.week.number < week.number && [ game.home_college_id, game.away_college_id ].include?(college_id) }
                  .max_by { |game| game.week.number }
    end

    def games
      @games ||= Game.joins(:week).where(weeks: { season_id: @season.id }).includes(:week).to_a
    end
  end
end
