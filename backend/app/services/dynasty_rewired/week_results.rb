module DynastyRewired
  # Final scores for one regular-season week from the schedule dataset, matched to our Game rows. A
  # game with no saved score gets a CollegeGameStat holding just final_score, which is all we keep for
  # games no user coach played. Nothing already saved is overwritten: a score that disagrees with ours
  # is returned in `conflicts` for review instead. "Bowl Week N" is our week 15 + N (Season#create_weeks
  # numbers them 16-19).
  #
  # The API has the whole season's schedule from Week 0 on (every game "scheduled" until played), so a game
  # we don't have yet is built (not saved) into `scheduled`, or into `new_scores` when it's already final, and
  # saved with the import: that is how the CPU games are set up, no schedule screenshots needed. The API has no
  # kickoff times, so a built game has none. A matchup is skipped when either team already has a game that
  # week (a disagreeing schedule isn't duplicated). In the regular season a game involving a coached team is
  # never built: those come from the in-app schedule setup, so a final one we lack comes back in `unmatched`
  # and an unplayed one is left alone. Conference championship and bowl games are built for coached teams too,
  # as soon as the API has them (a bowl opponent still "TBD" waits), and each bowl game gets its bowl name and,
  # for the playoff, its CFP round (CfpRounds); `tagged` lists existing games that only had those filled in. A
  # name or round already saved is never changed.
  class WeekResults
    Result = Struct.new(:week_number, :new_scores, :same, :conflicts, :unmatched, :not_final, :scheduled, :tagged, keyword_init: true)

    BOWL_WEEK_OFFSET = Week::BOWL_WEEK_OFFSET
    CONFERENCE_CHAMPIONSHIP_WEEK = 15
    NATIONAL_CHAMPIONSHIP_WEEK = BOWL_WEEK_OFFSET + 4

    def self.week_number(label)
      label.to_s[/\AWeek (\d+)\z/, 1]&.to_i
    end

    # Like week_number, but "Bowl Week N" (Dynasty API: "Bowl SeasonN") counts too. Rankings still use week_number: their weeks differ.
    # The API labels the title game's week "National Championship" rather than "Bowl Week 4".
    def self.game_week_number(label)
      week_number(label) || conference_championship_label?(label) && CONFERENCE_CHAMPIONSHIP_WEEK ||
        national_championship_label?(label) && NATIONAL_CHAMPIONSHIP_WEEK ||
        label.to_s[/\ABowl (?:Week|Season) ?(\d+)\z/, 1]&.to_i&.+(BOWL_WEEK_OFFSET)
    end

    def self.national_championship_label?(label)
      label.to_s.match?(/\ANational Championship\z/i)
    end

    def self.conference_championship_label?(label)
      label.to_s.match?(/\AConf(erence)? Championships?\z/i)
    end

    def initialize(schedule_week, season:, colleges: CollegeLookup.new, rounds: CfpRounds.new)
      @week_data = schedule_week
      @season = season
      @colleges = colleges
      @rounds = rounds
    end

    def call
      number = self.class.game_week_number(@week_data["label"]) or raise ArgumentError, "#{@week_data['label']} isn't a game week"
      result = Result.new(week_number: number, new_scores: [], same: [], conflicts: [], unmatched: [], not_final: [], scheduled: [], tagged: [])
      week = @season.weeks.find_by!(number: number)
      games = Game.where(week: week).index_by { |game| [ game.home_college_id, game.away_college_id ] }
      saved = CollegeGameStat.where(game_id: games.values.map(&:id)).pluck(:game_id, :college_id, :final_score).to_h { |g, c, s| [ [ g, c ], s ] }
      built = {}

      @week_data["games"].each do |game|
        final = game["status"] == "final"
        home = @colleges.find(game["homeName"])
        away = @colleges.find(game["awayName"])
        next result.not_final << game if !final && regular_season_user_game?(week, home, away) # the schedule setup's
        next result.not_final << game if !final && (home.nil? || away.nil?) && week.post_season # an opponent still "TBD"

        ours = home && away && (games[[ home.id, away.id ]] || new_game(week, home, away, games, built))
        tag(result, ours, game) if ours && week.post_season
        next schedule_new_game(result, ours, game) unless final
        next result.unmatched << game unless ours

        { home => game["homeScore"], away => game["awayScore"] }.each do |college, score|
          existing = saved[[ ours.id, college.id ]]
          row = { game: ours, college: college, score: score, saved: existing, label: "#{game['awayName']} @ #{game['homeName']}" }
          (existing.nil? ? result.new_scores : existing == score ? result.same : result.conflicts) << row
        end
      end
      result
    end

    # A game we don't have yet is built (not saved) so it can be reviewed and saved with its scores, if any; a bowl's
    # name and CFP round come from the postseason bracket. Only when neither team already has a game that week, so
    # a matchup that disagrees with one we saved isn't duplicated, and never a regular-season game of a coached team.
    def new_game(week, home, away, games, built)
      return if regular_season_user_game?(week, home, away)
      return if games.keys.flatten.intersect?([ home.id, away.id ])

      built[[ home.id, away.id ]] ||= Game.new(week: week, home_college: home, away_college: away)
    end
    private :new_game

    # A regular-season game with a coached team in it: the schedule setup owns those.
    def regular_season_user_game?(week, home, away)
      return false if week.conference_championship || week.post_season

      [ home, away ].compact.any? { |college| coached_college_ids.include?(college.id) }
    end
    private :regular_season_user_game?

    def coached_college_ids
      @coached_college_ids ||= @season.college_seasons.where.not(coach_id: nil).pluck(:college_id).to_set
    end
    private :coached_college_ids

    # Fills in a bowl game's name and CFP round when it has none yet.
    def tag(result, ours, game)
      name = game["bowlName"].presence
      round = @rounds.for(game)
      ours.bowl_name = name if ours.bowl_name.blank? && name
      ours.cfp_round = round if ours.cfp_round.nil? && round
      result.tagged << ours if ours.persisted? && ours.changed? && result.tagged.exclude?(ours)
    end
    private :tag

    # A game still to be played: only worth reporting when we don't have it yet (it's a new record).
    def schedule_new_game(result, ours, game)
      result.scheduled << { game: ours, label: "#{game['awayName']} @ #{game['homeName']}" } if ours&.new_record?
      result.unmatched << game unless ours
    end
    private :schedule_new_game

    def self.commit(rows, scheduled = [], tagged = [])
      ActiveRecord::Base.transaction do
        tagged.each(&:save!)
        scheduled.each { |row| row[:game].save! if row[:game].new_record? }
        rows.each do |row|
          row[:game].save! if row[:game].new_record?
          CollegeGameStat.find_or_initialize_by(game: row[:game], college: row[:college]).update!(final_score: row[:score])
        end
      end
    end
  end
end
