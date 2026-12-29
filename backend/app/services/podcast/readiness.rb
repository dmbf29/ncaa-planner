# The "before you record" checklist the Export page shows above each show: when in the dynasty calendar the show is
# meant to be made, and whether the data its serializer reads has been uploaded/synced yet. Each item is read live
# from the database, so it is never out of step with what the source document would contain.
#
# An item is required (the show is wrong or empty without it) or not (the show is thinner without it, or it is a
# reminder that can't be verified, like a coach's job security that may be left over from last season).
# Statuses: "done", "partial" (some of it is there), "missing", and "check" (can't tell; worth a look).
module Podcast
  class Readiness
    REGULAR_SEASON_GAMES = 12
    # A rival needs this many games on file for Win Totals to give it a line (WinTotalsSerializer::MIN_GAMES_FOR_LINE).
    RIVAL_GAMES_FOR_LINE = 10
    MIDSEASON_GAMES = 6

    # Where each kind of data is entered (frontend routes). :standings and :coaches need the season's ids.
    LINKS = {
      sync: "/dynasty/updates/dynasty-rewired",
      scheduling: "/dynasty/updates/scheduling",
      nil_spend: "/dynasty/updates/nil-spend",
      all_americans: "/dynasty/updates/all-americans",
      coach_info: "/dynasty/updates/coach-info",
      coach_outcomes: "/dynasty/updates/coach-outcomes",
      heisman: "/dynasty/updates/heisman",
      injuries: "/dynasty/updates/injuries",
      award_winners: "/dynasty/updates/award-winners",
      portal_preview: "/dynasty/updates/portal-preview",
      recruit_overalls: "/dynasty/updates/recruit-overalls",
      recruiting: "/dynasty/updates/recruiting"
    }.freeze

    TIMING = {
      "weekly" => "After the week's games are played and the game is advanced to the next week. The League Sync brings " \
                  "in results, box scores, the Top 25, the Heisman watch and injuries.",
      "win_totals" => "Preseason, before any games are played, once every coached team's full schedule is set. " \
                      "CPU teams' schedules aren't required: only conference rivals' win totals need them.",
      "roster_breakdown" => "Preseason (it's framed as right after spring practice), once this season's rosters are in. " \
                            "It doesn't use schedules at all, so it can be made before the CPU schedules exist.",
      "midseason_report_cards" => "Around the midpoint of the regular season (about #{MIDSEASON_GAMES} games in), " \
                                  "once the latest week is synced.",
      "cfp_rankings_reveal" => "Each week a new CFP Top 25 comes out (Week 10 on), after syncing the rankings. " \
                               "That week's own games are treated as not played yet.",
      "end_of_season_report_cards" => "After the bowl games and the national championship, before the transfer portal opens.",
      "portal_preview" => "After the national championship, once each team's players-leaving screen is uploaded and " \
                          "before the transfer portal opens.",
      "nsd_breakdown" => "After National Signing Day, once the signings and class rankings are synced and next " \
                         "season's rosters exist (they supply transfers and signee overalls)."
    }.freeze

    def initialize(spec:, season:)
      @spec = spec
      @season = season
    end

    def to_h
      items = send("#{@spec.kind}_items").compact
      {
        timing: TIMING[@spec.kind],
        ready: items.select { |item| item[:required] }.all? { |item| item[:status] == "done" },
        items: items
      }
    end

    private

    # ---- the shows ---------------------------------------------------------------

    def roster_breakdown_items
      [
        coached_rosters_item,
        conference_rosters_item,
        team_ratings_item,
        nil_spend_item,
        all_americans_item(preseason: true, required: true),
        previous_season_item,
        preseason_item
      ]
    end

    def win_totals_items
      [
        coached_schedules_item,
        opponent_rosters_item,
        team_ratings_item,
        job_security_item,
        rival_schedules_item,
        previous_season_item,
        preseason_item
      ]
    end

    def midseason_report_cards_items
      [
        coached_results_item(weeks_before: current_week_number),
        conference_results_item(weeks_before: current_week_number),
        midseason_progress_item
      ]
    end

    def end_of_season_report_cards_items
      [
        season_finished_item,
        coached_results_item(weeks_before: nil),
        conference_championships_item,
        all_americans_item(preseason: false, required: true),
        award_winners_item,
        coach_outcomes_item
      ]
    end

    def cfp_rankings_reveal_items
      week = @season.weeks.find_by(number: @spec.week)
      [
        cfp_poll_item(week),
        media_poll_item(week),
        league_results_item(weeks_before: @spec.week)
      ]
    end

    def portal_preview_items
      [
        season_finished_item,
        coach_outcomes_item,
        players_leaving_item
      ]
    end

    def nsd_breakdown_items
      [
        class_rankings_item,
        signings_item,
        signee_overalls_item,
        transfers_in_item,
        players_leaving_item(required: false)
      ]
    end

    def weekly_items
      recap_week = @season.weeks.find_by(number: @spec.week)
      preview_numbers = Array(@spec.preview_weeks)
      [
        (week_results_item(recap_week) unless @spec.opener?),
        (week_box_scores_item(recap_week) unless @spec.opener?),
        (preview_schedule_item(preview_numbers) if preview_numbers.any?),
        (preview_poll_item(preview_numbers.first) if preview_numbers.any?),
        (heisman_item(preview_numbers.first) if preview_numbers.any? && !@spec.preview_postseason),
        (injuries_item(recap_week) unless @spec.opener?),
        (commitments_item(recap_week) unless @spec.opener?)
      ]
    end

    # ---- items -------------------------------------------------------------------

    def coached_rosters_item
      with = coached.count { |cs| roster_counts[cs.id].to_i.positive? }
      item("Coached teams' #{@season.year} rosters imported", ratio_status(with, coached.size),
           "#{with} of #{coached.size} teams#{missing_names(coached.reject { |cs| roster_counts[cs.id].to_i.positive? })}",
           :standings)
    end

    def conference_rosters_item
      with = conference_peers.count { |cs| rated_roster_ids.include?(cs.id) }
      item("Conference rosters with player ratings", ratio_status(with, conference_peers.size),
           "#{with} of #{conference_peers.size} #{coached_conferences.to_sentence} teams. Room-vs-conference comparisons only count rated rosters.",
           :standings)
    end

    def opponent_rosters_item
      opponent_ids = Game.where(week_id: regular_week_ids)
                         .where("home_college_id IN (:ids) OR away_college_id IN (:ids)", ids: coached.map(&:college_id))
                         .pluck(:home_college_id, :away_college_id).flatten.uniq - coached.map(&:college_id)
      opponents = all_college_seasons.select { |cs| opponent_ids.include?(cs.college_id) }
      with = opponents.count { |cs| rated_roster_ids.include?(cs.id) }
      item("Opponents' rosters (key players and power ratings)", ratio_status(with, opponents.size),
           "#{with} of #{opponents.size} opponents have a rated roster#{missing_names(opponents.reject { |cs| rated_roster_ids.include?(cs.id) })}",
           :standings)
    end

    def team_ratings_item
      total = all_college_seasons.size
      with = all_college_seasons.count(&:overall)
      item("Team ratings (overall, offense, defense)", ratio_status(with, total), "#{with} of #{total} teams", :sync,
           note: "Dynasty Rewired sync, team ratings")
    end

    def nil_spend_item
      with = conference_peers.count { |cs| cs.nil_spend_by_position.present? }
      item("NIL spend by position", ratio_status(with, conference_peers.size),
           "#{with} of #{conference_peers.size} conference teams", :nil_spend, required: false)
    end

    def all_americans_item(preseason:, required:)
      count = AllAmerican.joins(student_season: :college_season)
                         .where(college_seasons: { season_id: @season.id }, preseason: preseason).count
      label = preseason ? "Preseason All-Americans" : "Final All-Americans"
      item(label, count.positive? ? "done" : "missing", count.positive? ? "#{count} honorees saved" : "None saved for #{@season.year}",
           :all_americans, required: required)
    end

    def previous_season_item
      prior = @season.previous_season
      item("Last season on record", prior ? "done" : "missing",
           prior ? "#{prior.year} is used for year-over-year comparisons" : "No earlier season: year-over-year comparisons are left out",
           nil, required: false)
    end

    def preseason_item
      played = played_game_count
      item("No games played yet", played.zero? ? "done" : "check",
           played.zero? ? "Still preseason" : "#{played} games already have scores; the show is still framed as preseason",
           nil, required: false)
    end

    def coached_schedules_item
      short = coached.select { |cs| regular_game_counts[cs.college_id].to_i < REGULAR_SEASON_GAMES }
      detail = coached.map { |cs| "#{cs.college.name} #{regular_game_counts[cs.college_id].to_i}" }.join(", ")
      item("Coached teams' full schedules (#{REGULAR_SEASON_GAMES} games)", ratio_status(coached.size - short.size, coached.size),
           detail, :scheduling)
    end

    def rival_schedules_item
      rivals = conference_peers.reject { |cs| coached_college_ids.include?(cs.college_id) }
      with = rivals.count { |cs| regular_game_counts[cs.college_id].to_i >= RIVAL_GAMES_FOR_LINE }
      item("CPU conference rivals' schedules", ratio_status(with, rivals.size),
           "#{with} of #{rivals.size} rivals have #{RIVAL_GAMES_FOR_LINE}+ games. Without one, a rival gets a power rating but no win total.",
           :sync, required: false)
    end

    # Job security lives on the coach, not the season, so a number left from last year looks the same as a new one.
    def job_security_item
      coaches = coached.map(&:coach)
      blank = coaches.select { |c| c.job_security.nil? }
      return item("Coach job security", "missing", "Not entered for #{blank.map(&:name).to_sentence}", :coach_info) if blank.any?

      old = coaches.select { |c| c.updated_at < @season.created_at }
      if old.any?
        item("Coach job security", "check",
             "Last changed before the #{@season.year} season was started for #{old.map(&:name).to_sentence}: confirm it's this year's number",
             :coach_info, required: false)
      else
        item("Coach job security", "done", "Entered for every coach", :coach_info)
      end
    end

    # Every coached game in the weeks before `weeks_before` (every week when nil) has a final score and a box score.
    def coached_results_item(weeks_before:)
      weeks = weeks_before ? @season.weeks.where("number < ?", weeks_before) : @season.weeks
      games = Game.where(week_id: weeks.select(:id))
                  .where("home_college_id IN (:ids) OR away_college_id IN (:ids)", ids: coached.map(&:college_id))
                  .includes(:college_game_stats).to_a
      played = games.select(&:played?)
      boxed = played.count { |g| g.college_game_stats.all? { |s| s.total_offense.present? } }
      unplayed = weeks_before ? games.size - played.size : 0
      status = if played.empty? then "missing"
      elsif unplayed.positive? || boxed < played.size then "partial"
      else "done"
      end
      detail = "#{played.size} coached games with scores, #{boxed} with box scores"
      detail += "; #{unplayed} earlier games have no score" if unplayed.positive?
      item("Coached teams' results and box scores", status, detail, :sync)
    end

    def conference_results_item(weeks_before:)
      ids = conference_peers.map(&:college_id)
      games = Game.where(week_id: @season.weeks.where("number < ?", weeks_before).select(:id))
                  .where(home_college_id: ids).includes(:college_game_stats).to_a
      played = games.count(&:played?)
      item("Conference results (standings and ranks)", ratio_status(played, games.size),
           "#{played} of #{games.size} conference teams' home games through #{week_label_before(weeks_before)}", :sync)
    end

    def midseason_progress_item
      counts = coached.map { |cs| played_counts[cs.college_id].to_i }
      fewest = counts.min.to_i
      item("Far enough into the season", fewest >= MIDSEASON_GAMES ? "done" : (fewest.positive? ? "check" : "missing"),
           "Coached teams have played #{counts.minmax.uniq.join('-')} games (aim for about #{MIDSEASON_GAMES})", nil,
           required: false)
    end

    def season_finished_item
      unplayed = Game.where(week_id: @season.weeks.select(:id))
                     .where("home_college_id IN (:ids) OR away_college_id IN (:ids)", ids: coached.map(&:college_id))
                     .includes(:college_game_stats).reject(&:played?)
      title_game = Game.where(week_id: @season.weeks.select(:id), cfp_round: "championship").includes(:college_game_stats).first
      done = unplayed.empty? && title_game&.played?
      detail = if done then "Every coached game and the national championship have scores"
      elsif unplayed.any? then "#{unplayed.size} coached games still have no score"
      else "The national championship has no score yet"
      end
      item("Season finished", done ? "done" : "missing", detail, :sync)
    end

    def conference_championships_item
      week = @season.weeks.find_by(conference_championship: true)
      games = week ? Game.where(week: week).includes(:college_game_stats).to_a : []
      conference_of = all_college_seasons.to_h { |cs| [ cs.college_id, cs.conference ] }
      ours = games.select { |g| coached_conferences.include?(conference_of[g.home_college_id]) }
      played = ours.count(&:played?)
      item("Conference championship games", ours.empty? ? "missing" : ratio_status(played, ours.size),
           ours.empty? ? "None on file for #{coached_conferences.to_sentence}" : "#{played} of #{ours.size} played",
           :sync, required: false)
    end

    def award_winners_item
      count = @season.season_awards.count
      item("Season award winners (Heisman and the rest)", count.positive? ? "done" : "missing",
           count.positive? ? "#{count} awards saved" : "None saved yet", :sync, note: "Dynasty Rewired sync, awards")
    end

    # A blank outcome means the coach stays, so nothing is missing; it's only worth a look when nobody was marked.
    def coach_outcomes_item
      set = coached.count(&:coach_outcome)
      item("Coach outcomes (staying, fired, leaving)", set.positive? ? "done" : "check",
           set.positive? ? "#{set} of #{coached.size} coached teams marked; the rest are treated as staying" : "None marked: every coach is treated as staying",
           :coach_outcomes, required: false)
    end

    def players_leaving_item(required: true)
      teams = @season.college_seasons.offseason_coached.includes(:college, :portal_statuses).to_a
      with = teams.count { |cs| cs.portal_statuses.any? }
      item("Players leaving uploaded", ratio_status(with, teams.size),
           "#{with} of #{teams.size} teams#{missing_names(teams.reject { |cs| cs.portal_statuses.any? })}",
           :portal_preview, required: required)
    end

    def class_rankings_item
      teams = offseason_coached
      with = teams.count(&:recruiting_season)
      item("Recruiting class rankings", ratio_status(with, teams.size), "#{with} of #{teams.size} coached classes ranked",
           :sync, note: "Dynasty Rewired sync, recruiting")
    end

    def signings_item
      teams = offseason_coached
      with = teams.count { |cs| cs.signed_recruits.any? { |r| !r.transfer } }
      item("High school signings", ratio_status(with, teams.size),
           "#{with} of #{teams.size} teams#{missing_names(teams.reject { |cs| cs.signed_recruits.any? { |r| !r.transfer } })}",
           :sync, note: "Dynasty Rewired sync, signings")
    end

    def signee_overalls_item
      recruits = offseason_coached.flat_map(&:signed_recruits).reject(&:transfer)
      with = recruits.count(&:overall)
      item("Signee overalls", recruits.empty? ? "missing" : ratio_status(with, recruits.size),
           "#{with} of #{recruits.size} high school signees", :recruit_overalls, required: false,
           note: "Dynasty Rewired sync (signing day) fills these once next season's rosters exist")
    end

    def transfers_in_item
      count = offseason_coached.sum { |cs| cs.signed_recruits.count(&:transfer) }
      item("Transfers in", count.positive? ? "done" : "check",
           count.positive? ? "#{count} transfers signed" : "None saved: sync signing day once next season's rosters exist",
           :sync, required: false)
    end

    def cfp_poll_item(week)
      count = week ? PollRanking.where(week: week, poll: "playoff").count : 0
      item("CFP Top 25 for #{week ? Podcast::PreviewWeek.label(week) : "Week #{@spec.week}"}", count >= 25 ? "done" : (count.positive? ? "partial" : "missing"),
           "#{count} of 25 teams", :sync, note: "Dynasty Rewired sync, rankings")
    end

    # Dynasty API has no media poll once the CFP poll starts, so the first release is compared with the week before's
    # and later ones with none (CfpRankingsRevealSerializer#media_week).
    def media_poll_item(week)
      media = week && CfpRankingsRevealSerializer.new(@season, week.number).media_poll_json
      detail =
        if media.nil? then "None for this week: the show leaves the comparison out"
        elsif media[:same_week] then "25 of 25 teams"
        else "Using #{media[:label]}'s, the last one before the CFP poll"
        end
      item("Media poll for comparison", media ? "done" : "check", detail, :sync, required: false)
    end

    def league_results_item(weeks_before:)
      games = Game.where(week_id: @season.weeks.where("number < ?", weeks_before).select(:id)).includes(:college_game_stats).to_a
      played = games.count(&:played?)
      item("Every result before this release", ratio_status(played, games.size),
           "#{played} of #{games.size} games through #{week_label_before(weeks_before)}", :sync)
    end

    def week_results_item(week)
      games = week ? Game.where(week: week).includes(:college_game_stats).to_a : []
      played = games.count(&:played?)
      item("#{label(week)} results", games.empty? ? "missing" : ratio_status(played, games.size),
           "#{played} of #{games.size} games have scores", :sync)
    end

    def week_box_scores_item(week)
      games = week ? Game.where(week: week).where("home_college_id IN (:ids) OR away_college_id IN (:ids)", ids: coached.map(&:college_id))
                         .includes(:college_game_stats).select(&:played?) : []
      boxed = games.count { |g| g.college_game_stats.all? { |s| s.total_offense.present? } }
      item("#{label(week)} box scores for our games", games.empty? ? "missing" : ratio_status(boxed, games.size),
           games.empty? ? "No coached game has a score yet" : "#{boxed} of #{games.size} coached games", :sync)
    end

    def preview_schedule_item(numbers)
      weeks = @season.weeks.where(number: numbers)
      games = Game.where(week: weeks).where("home_college_id IN (:ids) OR away_college_id IN (:ids)", ids: coached.map(&:college_id)).count
      item("#{@spec.preview_label || "Week #{numbers.first}"} matchups on file", games.positive? ? "done" : "missing",
           "#{games} coached games to preview", :scheduling)
    end

    def preview_poll_item(number)
      week = @season.weeks.find_by(number: number)
      count = week ? week.college_week_rankings.count : 0
      item("Top 25 entering #{label(week, number)}", count >= 25 ? "done" : (count.positive? ? "partial" : "missing"),
           "#{count} of 25 teams", :sync, note: "Dynasty Rewired sync, rankings")
    end

    def heisman_item(number)
      week = @season.weeks.find_by(number: number)
      count = week ? HeismanCandidate.where(week: week).count : 0
      item("Heisman watch entering #{label(week, number)}", count.positive? ? "done" : "missing",
           count.positive? ? "#{count} candidates" : "Not uploaded", :heisman, required: false)
    end

    def injuries_item(week)
      count = week ? Injury.joins(:game).where(games: { week_id: week.id }).count : 0
      item("#{label(week)} injuries", count.positive? ? "done" : "check",
           count.positive? ? "#{count} injuries registered" : "None registered (fine if nobody got hurt)", :injuries, required: false)
    end

    # The Recruitment Trail covers commitments first seen the week after the games, and is left out without a word when
    # that week's recruits aren't synced. Bowl weeks have no such segment, and older seasons no weekly snapshots.
    def commitments_item(week)
      return if week.nil? || week.post_season || !RecruitSnapshot.exists?(season: @season, final: false)

      following = @season.weeks.find_by(number: week.number + 1) or return
      synced = RecruitSnapshot.exists?(season: @season, week: following)
      item("Recruit commitments entering #{label(following)}", synced ? "done" : "missing",
           synced ? "Synced" : "Not synced yet, so the show would have no Recruitment Trail", :sync, required: false)
    end

    # ---- helpers -------------------------------------------------------------------

    def item(label, status, detail, link, required: true, note: nil)
      { label: label, status: status, detail: detail, link: link_for(link), link_label: note, required: required }
    end

    def link_for(key)
      return nil unless key
      return "/dynasty/#{@season.dynasty_id}/seasons/#{@season.id}/standings" if key == :standings

      LINKS.fetch(key)
    end

    def ratio_status(with, total)
      return "missing" if total.zero? || with.zero?

      with >= total ? "done" : "partial"
    end

    def missing_names(college_seasons)
      names = college_seasons.map { |cs| cs.college.name }
      return "" if names.empty?

      names.size > 4 ? " (#{names.size} missing)" : " (missing #{names.to_sentence})"
    end

    def label(week, number = nil) = week ? Podcast::PreviewWeek.label(week) : "Week #{number}"

    def week_label_before(number)
      week = @season.weeks.where("number < ?", number).order(:number).last
      week ? Podcast::PreviewWeek.label(week) : "the start of the season"
    end

    def coached
      @coached ||= @season.college_seasons.where.not(coach_id: nil).includes(:college, :coach).joins(:college).order("colleges.name").to_a
    end

    def offseason_coached
      @offseason_coached ||= @season.college_seasons.offseason_coached.preload(:college, :recruiting_season, :signed_recruits).to_a
    end

    def coached_college_ids = @coached_college_ids ||= coached.map(&:college_id).to_set

    def coached_conferences = @coached_conferences ||= coached.filter_map(&:conference).uniq

    def all_college_seasons
      @all_college_seasons ||= @season.college_seasons.includes(:college).to_a
    end

    def conference_peers
      @conference_peers ||= all_college_seasons.select { |cs| coached_conferences.include?(cs.conference) }
    end

    def roster_counts
      @roster_counts ||= StudentSeason.where(college_season_id: @season.college_seasons.select(:id)).group(:college_season_id).count
    end

    def rated_roster_ids
      @rated_roster_ids ||= StudentSeason.where(college_season_id: @season.college_seasons.select(:id))
                                         .where.not(overall: nil).distinct.pluck(:college_season_id).to_set
    end

    def regular_week_ids
      @regular_week_ids ||= @season.weeks.where(post_season: [ false, nil ], conference_championship: [ false, nil ]).pluck(:id)
    end

    # college_id => regular-season games on file.
    def regular_game_counts
      @regular_game_counts ||= Game.where(week_id: regular_week_ids).pluck(:home_college_id, :away_college_id).flatten.tally
    end

    def played_games
      @played_games ||= Game.where(week_id: @season.weeks.select(:id)).includes(:college_game_stats).select(&:played?)
    end

    def played_game_count = played_games.size

    # college_id => games with a final score.
    def played_counts
      @played_counts ||= played_games.flat_map { |g| [ g.home_college_id, g.away_college_id ] }.tally
    end

    # The week the dynasty is in: the first week a coached team still has an unplayed game.
    def current_week_number
      @current_week_number ||= begin
        games = Game.where(week_id: @season.weeks.select(:id))
                    .where("home_college_id IN (:ids) OR away_college_id IN (:ids)", ids: coached.map(&:college_id))
                    .includes(:college_game_stats, :week).reject(&:played?)
        games.map { |g| g.week.number }.min || 99
      end
    end
  end
end
