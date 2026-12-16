module DynastyApi
  # Dynasty API box score stat name => our column (the same columns as DynastyRewired::StatMap). A team's line is
  # `Home`/`Away` `Stats`, plus `Quarters` ([Q1, Q2, Q3, Q4, OT]) and `Score`; a player's is `Players[].Stats`.
  # Checked value by value against the 2029 user-game box scores already saved from Dynasty Rewired.
  module StatMap
    COLLEGE = {
      first_downs: "offFirstdown", total_offense: "offYardsGained", total_plays: "totalPlays", yards_per_play: "offYardsPerPlay",
      rushes: "rushes", rushing_yards: "offRushYards", rushing_tds: "offRushTD", yards_per_rush: "yardsPerRush",
      passing_completions: "completions", passing_attempts: "passAttempts", passing_tds: "passTD", yards_per_pass: "yardsPerPass",
      passing_yards: "offPassYards",
      third_down_conversions: "thirdDownConversions", third_down_attempts: "thirdDowns",
      fourth_down_conversions: "fourthDownConversions", fourth_down_attempts: "fourthDowns",
      two_point_conversions: "twoPointConversions", two_point_attempts: "twoPointConversionsAttempted",
      red_zone_tds: "redZoneOffTD", red_zone_field_goals: "redZoneOffFG", red_zone_success_percentage: "redZoneOffPercentage",
      turnovers: "turnovers", fumbles_lost: "fumblesLost", interceptions_thrown: "interceptions",
      punt_return_yards: "puntReturnYards", kick_return_yards: "kickReturnYards",
      total_yards: "totalYardsGained", punts: "teamPunts", penalties: "penalties", penalty_yards: "penaltyYards",
      time_of_possession: "possessionSeconds"
    }.freeze

    QUARTERS = %i[points_in_quarter_1 points_in_quarter_2 points_in_quarter_3 points_in_quarter_4 points_in_overtime].freeze

    PLAYER = {
      passing_rating: "passerRating", passing_yards: "passYards", passing_tds: "passTD", passing_interceptions: "passINT",
      passing_longest: "passLongest", passing_sacks_taken: "passSacks", passing_completions: "passCompletion",
      passing_attempts: "passAttempts", passing_avg: "passCompPerc",
      rushing_carries: "rushAttempts", rushing_yards: "rushYards", rushing_avg: "rushAvg", rushing_tds: "rushTD",
      rushing_fumbles: "rushFumbles", rushing_yac: "rushYardsAfterFirstHit", rushing_longest: "rushLong",
      receiving_receptions: "receiveReceptions", receiving_yards: "receivingYards", receiving_avg: "receiveAvgYdsPerReception",
      receiving_tds: "receiveTouchdowns", receiving_rac: "receiveYardsAfterCatch", receiving_longest: "receiveLongReception",
      receiving_drop: "receiveDropPasses",
      defense_solo_tackles: "defenseTacklesSolo", defense_assist_tackles: "defenseTacklesAssists", defense_tackles: "defenseTotalTackles",
      defense_tfl: "defenseTacklesForLoss", defense_sacks: "defenseSacks",
      defense_interceptions: "defenseInterceptions", defense_interceptions_longest: "defenseIntReturnLong",
      defense_interceptions_yards: "defenseIntReceptionYards", defense_interceptions_avg: "defenseIntReturnAverage",
      defense_deflections: "defensePassDeflections", defense_forced_fumbles: "defenseFumbleForced",
      defense_fumble_recoveries: "defenseFumbleRecoveries", defense_fumble_return_yards: "defenseFumbleReturnYards",
      defense_blocks: "defenseBlockKicks", defense_safeties: "defenseSafety", defense_touchdowns: "defenseTouchdowns",
      kicking_fgm: "kickFieldGoalsMade", kicking_fga: "kickFieldGoalAttempts", kicking_fg_longest: "kickFieldGoalLong",
      kicking_xpm: "kickXPMade", kicking_xpa: "kickXPAttempts",
      punting_punts: "punts", punting_yards: "puntYards", punting_longest: "puntsLong", punting_inside_20: "puntsDownIn20",
      punting_touchbacks: "puntsTouchback",
      kick_returns: "kickReturnAttempts", kick_return_yards: "kickReturnYards", kick_return_tds: "kickReturnTouchdowns",
      kick_return_longest: "kickReturnLong",
      punt_returns: "puntReturnAttempts", punt_return_yards: "puntReturnYards", punt_return_tds: "puntReturnTouchdown",
      punt_return_longest: "puntReturnLong",
      blocking_pancakes: "blockPancakes", blocking_sacks_allowed: "blockSacksAllowed"
    }.freeze
  end
end
