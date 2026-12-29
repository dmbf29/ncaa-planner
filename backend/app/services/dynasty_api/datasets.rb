module DynastyApi
  # Dynasty API's data reshaped into the datasets Dynasty Rewired's translators read (DynastyRewired::WeekResults,
  # ByeWeeks, TeamRatings, Conferences, WeekRankings, WeeklyAwards, AwardWinners, ClassRankings, RecruitSignings,
  # RecruitPool), so the matching and saving rules stay in one place. Only the keys those classes read are filled.
  #
  # Weeks: Dynasty API numbers a season's weeks from 1 (`week` 1 is the game's "Week 0", its `displayed_week`), and a
  # period's season_text uses that number ("2029 Wk 4" is the game's Week 3). Players of the week are numbered from 0
  # like the game (award week 0 is "Week 0"). Every label passed on is the game's own, which is what the translators
  # expect ("Week 3", and for the postseason whatever the schedule's displayed_week says).
  class Datasets
    def initialize(client, season)
      @client = client
      @season = season
    end

    def api_schedule
      @api_schedule ||= @client.schedule(@season.year)
    end

    # schedule week number => the game's label ("Week 0", ...).
    def week_labels
      @week_labels ||= api_schedule.each_with_object({}) { |game, labels| labels[game["week"]] ||= game["displayed_week"] }
    end

    def standings
      @standings ||= @client.standings
    end

    # The postseason's games (a "Bowl Season N" week and later). From about Week 10 they are listed with PROJECTED teams,
    # looking just like scheduled games.
    def bowl_games
      @bowl_games ||= api_schedule.select { |game| DynastyRewired::WeekResults.game_week_number(game["displayed_week"]).to_i > Week::BOWL_WEEK_OFFSET }
    end

    # Whether the bowl matchups are the real ones: the league has reached the first bowl week, or a bowl has been
    # played. Until then they are projections (ProjectedBowls) and never become games.
    def bowls_set?
      return true if bowl_games.any? { |game| game["played"] }

      number = @client.league.dig("current_period", "season_text").to_s[/Wk (\d+)/, 1]
      first = bowl_games.map { |game| game["week"] }.min
      number.present? && first.present? && number.to_i >= first && schedule_current?
    end

    # Whether the bowl games were read since the league reached its current week, so a schedule read just before an
    # advance isn't taken for the new week's.
    def schedule_current?
      read_at = bowl_games.filter_map { |game| game["updated_at"] }.max
      week_began = @client.league.dig("current_period", "first_seen_at")
      read_at.present? && week_began.present? && Time.zone.parse(read_at) >= Time.zone.parse(week_began)
    end

    def cfp_round(game)
      CfpRoundInference.call(game["bowl_name"], week_number: DynastyRewired::WeekResults.game_week_number(game["displayed_week"]))
    end

    # Dynasty Rewired's schedule dataset: { "weeks" => [{ "id", "label", "games" }], "teams", "teamsCapturedAt", "currentStage" }.
    # A game's id is its Dynasty API key, and a week's id its Dynasty API week number (box scores use both). Bowl weeks
    # are left out while their games are only projections.
    def schedule
      @schedule ||= {
        "currentStage" => { "label" => current_label },
        "weeks" => (bowls_set? ? api_schedule : api_schedule - bowl_games).group_by { |game| game["week"] }.sort.map do |number, games|
          { "id" => number, "label" => week_labels[number], "games" => games.map { |game| schedule_game(game) } }
        end,
        "teams" => standings["data"].map do |team|
          { "name" => team["name"], "conference" => team["conference"], "overall" => team["overall"], "offense" => team["offense"],
            "defense" => team["defense"], "prestigeStars" => team["prestige_stars"] }
        end,
        "teamsCapturedAt" => standings.dig("period", "last_seen_at")
      }
    end

    # The game's label for the league's current period ("2029 Wk 4" => "Week 3"); the season_text itself when it
    # isn't a numbered week.
    def current_label
      period_label(@client.league["current_period"]) || @client.league["season_text"]
    end

    # Dynasty Rewired's rankings dataset, one entry per period of this season Dynasty API has standings for. Its one
    # Top 25 (the `rank` of the teams ranked 1-25) is passed on as the poll the week uses: the media poll before
    # CFP_FIRST_WEEK, the CFP poll from then on. There is no coaches poll and no previous rank.
    def rankings
      weeks = @client.periods.select { |period| period["season"] == @season.year }.filter_map do |period|
        label = period_label(period) or next
        number = DynastyRewired::WeekResults.game_week_number(label)
        rows = @client.standings(period: period["id"])["data"].select { |team| team["rank"].to_i.between?(1, 25) }
                     .sort_by { |team| team["rank"] }.map { |team| { "school" => team["name"], "rank" => team["rank"], "previousRank" => nil } }
        poll = number && number >= LeagueSync::CFP_FIRST_WEEK ? "playoff" : "media"
        { "stage" => { "label" => label, "phase" => "season" }, "polls" => [ { "poll" => poll, "state" => rows.size == 25 ? "available" : "pending", "rows" => rows } ] }
      end
      { "weeks" => weeks }
    end

    # Dynasty Rewired's awards dataset: weekly Players of the Week and the season's award winners (from League History,
    # which lists an award once it's given).
    def awards
      @awards ||= {
        "weekly" => @client.weekly_awards(@season.year).group_by { |award| award["week"] }.sort.map do |index, list|
          { "label" => week_labels[index + 1] || "Week #{index}",
            "awards" => list.map do |award|
              first, last = names_for(award["player_key"], award["name"])
              { "award" => award["award"], "conference" => award["conference"], "name" => award["name"], "firstName" => first,
                "lastName" => last, "school" => award["team_name"], "position" => award["position"], "statLine" => award["stat_line"] }
            end }
        end,
        "winners" => season_award_winners,
        "state" => season_award_winners.any? ? "available" : "pending"
      }
    end

    # Dynasty Rewired's recruiting captures: `top_classes`, `all_recruits` and `recruit_status`.
    def recruiting
      @recruiting ||= begin
        recruits = @client.recruits
        stage = { "label" => period_label(recruits["period"]) || recruits.dig("period", "season_text") }
        captured_at = Time.zone.parse(recruits.dig("period", "last_seen_at").to_s).to_i
        [ top_classes(stage, captured_at), all_recruits(recruits["data"], stage, captured_at), recruit_status(recruits["data"], stage, captured_at) ]
      end
    end

    # [first, last] for a player: the roster's, when the player key is on one this season, else split from the name.
    def names_for(player_key, name)
      player = roster_players[player_key.to_i]
      player ? [ player["first_name"], player["last_name"] ] : Student.split_full_name(name)
    end

    def roster_players
      @roster_players ||= @client.rosters(@season.year).index_by { |player| player["player_key"].to_i }
    end

    # dynasty_api_player_key => this season's StudentSeason (set by the roster import), league-wide.
    def players_by_key
      @players_by_key ||= StudentSeason.joins(:college_season).where(college_seasons: { season_id: @season.id })
                                       .where.not(dynasty_api_player_key: nil)
                                       .includes(:student, :injuries, :college_season).index_by(&:dynasty_api_player_key)
    end

    # The game's label for a period, or anything with a season_text: "2029 Wk 4" is the schedule's week 4.
    def period_label(period)
      number = period&.dig("season_text").to_s[/Wk (\d+)/, 1] or return
      week_labels[number.to_i]
    end

    private

    def schedule_game(game)
      { "gameId" => game["key"], "status" => game["played"] ? "final" : "scheduled",
        "homeName" => game.dig("home", "team"), "awayName" => game.dig("away", "team"),
        "homeScore" => game.dig("home", "score"), "awayScore" => game.dig("away", "score"),
        "bowlName" => game["bowl_name"], "cfpRound" => cfp_round(game) }
    end

    def season_award_winners
      @season_award_winners ||= @client.history.select { |row| row["kind"] == "award" && row["season"] == @season.year }.map do |row|
        { "award" => row["title"], "winner" => row["name"], "school" => row.dig("team", "name"), "position" => row["position"] }
      end
    end

    def top_classes(stage, captured_at)
      classes = @client.recruit_classes(type: "recruits")["data"]
      { "dataset" => "top_classes", "classYear" => classes.first&.dig("class_year") || @season.year, "capturedAt" => captured_at,
        "stage" => stage, "finalized" => false,
        "classes" => classes.map do |entry|
          commits = entry["commits"] || {}
          { "school" => entry["name"], "rank" => entry["rank"], "points" => entry["points"], "commits" => commits["total"],
            "five" => commits["five_star"], "four" => commits["four_star"], "three" => commits["three_star"],
            "two" => commits["two_star"], "one" => commits["one_star"] }
        end }
    end

    def all_recruits(recruits, stage, captured_at)
      { "dataset" => "all_recruits", "capturedAt" => captured_at, "stage" => stage,
        "recruits" => recruits.map do |recruit|
          { "rank" => recruit["national_rank"], "name" => "#{recruit['first_name']} #{recruit['last_name']}".strip,
            "stars" => recruit["stars"], "position" => recruit["position"], "state" => recruit["state"],
            "hometown" => recruit["hometown"], "height" => recruit["height"], "weight" => recruit["weight"],
            "stateRank" => recruit["state_rank"], "positionRank" => recruit["position_rank"], "archetype" => recruit["archetype"],
            # Dynasty API only (DynastyRewired::RecruitPool.parse leaves these nil for Rewired's captures).
            "prospectKey" => recruit["prospect_key"], "class" => recruit["class"], "dealbreaker" => recruit["dealbreaker"].presence,
            "desiredNil" => recruit["desired_nil"], "topSchools" => recruit["top_schools"] }
        end }
    end

    # EA's recruiting stage as Dynasty Rewired numbers it (DynastyRewired::RecruitPool::STAGE_LABELS): Dynasty API says
    # "Verbal" for a soft commit and "Committed" for a hard one.
    STAGES = { "Open" => 0, "Top 10" => 0, "Top 5" => 1, "Top 3" => 2, "Battle" => 3, "Verbal" => 4, "Committed" => 5, "Signed" => 6 }.freeze

    def recruit_status(recruits, stage, captured_at)
      commits = commit_weeks
      { "dataset" => "recruit_status", "capturedAt" => captured_at, "stage" => stage,
        "status" => recruits.map do |recruit|
          number = recruit["signed"] ? 6 : STAGES.fetch(recruit["stage"], 0)
          school = recruit.dig("school", "name")
          { "recruitId" => "rank:#{recruit['national_rank']}", "stage" => number, "school" => school && { "name" => school },
            "committedSince" => commits[recruit["prospect_key"]] }
        end }
    end

    # prospect_key => the game's label for the week the current commitment was first seen (events come newest first).
    # Commitments made before Dynasty API's first recruit sync have none; RecruitSignings then uses the capture's week.
    def commit_weeks
      @client.recruit_commits(season: @season.year).reverse.each_with_object({}) do |change, weeks|
        key = change["prospect_key"]
        case change["kind"]
        when "commit" then weeks[key] = period_label(change)
        when "decommit" then weeks.delete(key)
        end
      end
    end
  end
end
