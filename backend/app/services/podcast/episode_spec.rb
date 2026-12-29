# Which episode the Export page is working on: the weekly recap + preview of a given week, or one of the season-long
# shows (win totals, roster breakdown, report cards, portal preview, signing day). Everything that differs between them
# lives here: the slug used in URLs and folder names, the feed key, the title, how long the show runs, the source
# markdown, and what the cover art should say. EpisodeRun, EpisodeStatus and the controller all take a spec.
module Podcast
  class EpisodeSpec
    # kind => title, art headline, target minutes, the serializer/presenter that builds its source markdown, and any
    # per-show rules carried over from the old NotebookLM prompts (the markdown's own producer notes cover the rest).
    SHOWS = {
      "win_totals" => {
        title: ->(year) { "#{year} Preseason Win Totals - Vegas Over/Under" },
        headline: ->(year) { "#{year} WIN TOTALS: OVER/UNDER" },
        minutes: 22, serializer: "WinTotalsSerializer", presenter: "WinTotalsMarkdownPresenter",
        art_facts: "each team's name and its Vegas win total (for example \"OVER/UNDER 7.5\")",
        art_reference: "*win_totals*",
        rules: <<~TEXT
          For each team: read the full schedule game by game in the document's order. LIKELY WIN and LIKELY LOSS games get a
          quick line and move on. Every COIN FLIP stops for a real debate where one host argues win and the other argues
          loss, citing something concrete, alternating who takes which side. Then both hosts give their over/under call on
          the Vegas line, then the Hot Seat Check on the head coach using the thermometer reading (never the percentage).
          Never say a team's Vegas win total before that team's own segment: the opening and the handoffs name teams but
          never numbers. When a team's segment starts, reveal its line as what Vegas set ("Vegas has them at seven and a
          half", "the over/under is seven and a half"), never as wins the team already has ("sitting at", "wins on the
          board", "has seven and a half wins").
          In Conference Champion Predictions, a conference with divisions gets its predicted winner named for EACH division
          before the title game matchup, and the title game is those two division winners.
        TEXT
      },
      "roster_breakdown" => {
        title: ->(year) { "#{year} Spring Practice: Who's Built to Win?" },
        headline: ->(year) { "#{year} ROSTER BREAKDOWN" },
        minutes: 22, serializer: "TeamBreakdownSerializer", presenter: "TeamBreakdownMarkdownPresenter",
        art_facts: "each team's name",
        art_reference: "*Spring Practice*", rules: ""
      },
      "midseason_report_cards" => {
        title: ->(year) { "#{year} Midseason Report Cards" },
        headline: ->(year) { "#{year} MIDSEASON REPORT CARDS" },
        minutes: 16, serializer: "MidseasonReportCardSerializer", presenter: "MidseasonReportCardMarkdownPresenter",
        art_facts: "each team's name and its record so far (the record only: no over/under or other numbers)",
        art_reference: "*Midseason*",
        rules: <<~TEXT
          In every team's segment Arlis and Ty must each state their OWN letter grade (A+ through F) out loud, with real
          reasoning. They don't have to agree; a split grade is good radio. Arlis grades on the eye test and the
          storyline, Ty on the scoreboard and the pace. Treat a team coming off a bye as having fewer games on the board.
          Talk about the preseason number in plain studio language ("on pace", "ahead of schedule"), never "probability",
          "model" or "algorithm".
        TEXT
      },
      "end_of_season_report_cards" => {
        title: ->(year) { "#{year} End of Season Report Cards" },
        headline: ->(year) { "#{year} END OF SEASON REPORT CARDS" },
        minutes: 20, serializer: "EndOfSeasonReportCardSerializer", presenter: "EndOfSeasonReportCardMarkdownPresenter",
        art_facts: "each team's name and its final record (the record only: no over/under or other numbers)",
        art_reference: "*Midseason*",
        rules: <<~TEXT
          In every team's segment Arlis and Ty must each state their OWN letter grade (A+ through F) out loud, with real
          reasoning; a split grade is good radio. Talk about the preseason number in plain studio language, never
          "probability", "model" or "algorithm".
        TEXT
      },
      "portal_preview" => {
        title: ->(year) { "#{year} Portal Preview: Who's Leaving & Staying?" },
        headline: ->(year) { "#{year} PORTAL PREVIEW" },
        minutes: 22, serializer: "PortalPreviewSerializer", presenter: "PortalPreviewMarkdownPresenter",
        art_facts: "each team's name", art_reference: nil,
        rules: <<~TEXT
          Depth: never say "minimum", "target", "floor" or any target headcount on air; it isn't a number teams aim for.
          That includes working it out: never say how many a group needs in total ("they needed seven", "against a need
          for twelve"); say only how many bodies short it is. Use the document's verdict on each position group as
          written. A position group not listed under a team's Position Needs has enough bodies and no starter leaving:
          never call it thin. A group marked TOO THIN is left too thin /
          short-handed (say how many bodies short if useful) and is never called fine, clean, solid, a floor, an anchor
          or something to build from. A group marked "enough bodies to get by" has enough bodies; its departing starters
          are still a quality problem. Talk about every group marked TOO THIN in that team's segment, naming who left it.
          Overall comparisons: always say the player's overall and the conference average as two separate numbers ("an
          eighty-three against a conference average of seventy-eight"), never in a way that could pin the average on him.
          A player with 0 GP never got on the field: don't call his loss lost production or a starting unit walking out.
          A starter who is both leaving and below the conference average is still a hole to fill; it is also a chance to
          come out better at that spot.
          Roster math: say which limit actually binds. Plenty of scholarships but few roster spots means the roster room is
          the squeeze, not the scholarships (and vice versa).
          Say nothing about any player beyond what the document states (no claims about who has or hasn't started, been
          tested, or how good the backups are).
          Hosts never correct themselves mid-line ("wait, no"); get it right the first time.
          In Who Got Hit Hardest, if a host says he disagrees with the data order, he moves at least one team and says
          where; the final order they land on reflects any move they agree on. Don't announce a disagreement and then
          rank the teams exactly as the data did. If their final order matches the data, they never say "push back",
          "disagree" or "want to move" anyone; they say it's closer than it looks instead.
        TEXT
      },
      # One episode per CFP release (slug "cfp-week-14": the rankings entering Week 14), not one a season.
      "cfp_rankings_reveal" => {
        per_week: "cfp-week",
        title: ->(year, label, final) { final ? "#{year} Final CFP Rankings Reveal: The Playoff Field" : "#{year} CFP Rankings Reveal | #{label}" },
        headline: ->(year, _label, final) { final ? "#{year} FINAL CFP RANKINGS" : "#{year} CFP RANKINGS REVEAL" },
        minutes: 24, serializer: "CfpRankingsRevealSerializer", presenter: "CfpRankingsRevealMarkdownPresenter",
        art_facts: "its College Football Playoff ranking written as \"CFP #7\", or \"NOT RANKED\" if the rankings list doesn't include it",
        art_reference: "*cfp_week*",
        description: "This is a reaction show to the College Football Playoff committee's newest rankings. Cover the biggest " \
                     "surprises, what the committee chair said and where the hosts disagree, the bubble, where our teams stand, and the hosts' predictions.",
        rules: <<~TEXT
          Hunter Yurachek, chair of the College Football Playoff selection committee, explained the rankings to Rece Davis
          on ESPN. The hosts report and react to what the document says he said ("Yurachek told Rece Davis..."); they never
          invent anything else he said, how he said it, or anything about the interview itself. They are hosts reacting
          to his interview, not people who were in it.
          Every bracket, seed and bubble spot in the document is "if the season ended today" unless the document says the
          rankings are final; say so on air rather than talking as if the field were set.
          Quality wins and losses are judged against this week's rankings, not the rankings when the game was played.
          The playoff rules in the document are the only rules: never mention any other format (no four-team playoff, no
          byes reserved for conference champions).
        TEXT
      },
      "nsd_breakdown" => {
        title: ->(year) { "#{year} National Signing Day Special" },
        headline: ->(year) { "#{year} NATIONAL SIGNING DAY" },
        minutes: 20, serializer: "NsdBreakdownSerializer", presenter: "NsdBreakdownMarkdownPresenter",
        art_facts: "each team's name and its signing class rank if the document gives one",
        art_reference: "*Signing Day*", rules: ""
      }
    }.freeze

    KINDS = ([ "weekly" ] + SHOWS.keys).freeze

    # The standalone preview-only episode of Week 0's games, for a season in which our teams play in Week 0 (when they
    # don't, "week-0" is the opener and previews Week 1; see weekly).
    OPENER_SLUG = "season-opener".freeze

    # Returns nil for a slug that isn't an episode ("week-11" or one of SHOWS' keys). Pass the season so a weekly
    # episode previews the next week our teams actually play (see PreviewWeek) instead of blindly week + 1.
    def self.for(year:, slug:, season: nil)
      slug = slug.to_s
      if slug == OPENER_SLUG
        weekly(year: year, week: 0, season: season, season_opener: true) if season && PreviewWeek.week_zero_games?(season)
      elsif (match = slug.match(/\Aweek-(\d+)\z/))
        weekly(year: year, week: match[1].to_i, season: season)
      elsif (kind, = SHOWS.find { |_, show| show[:per_week] && slug.match?(/\A#{show[:per_week]}-\d+\z/) })
        week = slug[/\d+\z/].to_i
        record = season&.weeks&.find_by(number: week)
        label = season ? CfpRankingsRevealSerializer.release_label(season, week) : "Week #{week}"
        new(year: year, kind: kind, week: week, recap_label: label, recap_postseason: record&.post_season)
      elsif SHOWS.key?(slug) && !SHOWS[slug][:per_week]
        new(year: year, kind: slug)
      end
    end

    # A weekly episode: the recap of `week` and the preview of the next week our teams play. The season opener is the one
    # without a recap: with no coached game in Week 0 it is "week-0" and previews Week 1; with one it is its own
    # episode ("season-opener") that previews Week 0, and "week-0" is then an ordinary recap of Week 0 plus Week 1.
    def self.weekly(year:, week:, season:, season_opener: false)
      key = "rising-in-the-sun-belt-#{year}-#{season_opener ? OPENER_SLUG : "week-#{week}"}"
      previewed = season ? PreviewWeek.previewed_game_ids(season, exclude_key: key) : []
      searching_after = season_opener ? week - 1 : week
      preview = if season
        PreviewWeek.for(season, searching_after, skip_game_ids: previewed)
      else
        PreviewWeek::Result.new(number: searching_after + 1, numbers: [ searching_after + 1 ], label: "Week #{searching_after + 1}")
      end
      record = season&.weeks&.find_by(number: week)
      opener = season_opener || (week.zero? && !(season && PreviewWeek.week_zero_games?(season)))
      new(year: year, kind: "weekly", week: week, recap_label: (PreviewWeek.label(record) if record),
          recap_postseason: record&.post_season, recap_conference_championship: record&.conference_championship, preview_week: preview&.number, preview_weeks: preview&.numbers,
          preview_label: preview&.label, preview_postseason: preview&.postseason, scoreboard_week: preview&.scoreboard_week,
          previewed_game_ids: previewed, champion: champion_of(record), opener: opener, season_opener: season_opener)
    end
    private_class_method :weekly

    attr_reader :year, :kind, :week, :preview_week, :preview_weeks, :preview_label, :scoreboard_week, :recap_postseason, :recap_conference_championship,
                :preview_postseason, :previewed_game_ids, :champion

    def initialize(year:, kind:, week: nil, recap_label: nil, recap_postseason: nil, recap_conference_championship: nil, preview_week: nil, preview_weeks: nil, preview_label: nil,
                   preview_postseason: nil, scoreboard_week: nil, previewed_game_ids: [], champion: nil, opener: false, season_opener: false)
      @year = year.to_i
      @kind = kind
      @week = week
      @recap_label = recap_label
      @preview_week = preview_week
      @preview_weeks = preview_weeks || (Array(preview_week) if preview_week)
      @preview_label = preview_label
      @scoreboard_week = scoreboard_week
      @recap_postseason = recap_postseason
      @recap_conference_championship = recap_conference_championship
      @preview_postseason = preview_postseason
      @previewed_game_ids = previewed_game_ids
      @champion = champion
      @opener = opener
      @season_opener = season_opener
    end

    # Nothing new to preview (it was all previewed already), but the hosts' bets still get graded.
    def scoreboard_only? = weekly? && preview_week.nil? && scoreboard_week.present?

    # What the recapped week is called: "Week 13", "Conference Championship", "Bowl Week 1".
    def recap_label = @recap_label.presence || "Week #{week}"

    # Who won the national championship, when the recapped week is the one it was played in and it has been played.
    def self.champion_of(record)
      return nil unless record&.post_season

      final = Game.where(week_id: record.id, cfp_round: "championship").includes(:college_game_stats, :home_college, :away_college).first
      return nil unless final

      scores = final.college_game_stats.index_by(&:college_id)
      home = scores[final.home_college_id]&.final_score
      away = scores[final.away_college_id]&.final_score
      return nil unless home && away && home != away

      (home > away ? final.home_college : final.away_college).name
    end

    # The national championship episode: the title game and the champion's road to it, with a champion cover.
    def championship? = weekly? && champion.present?

    def weekly? = kind == "weekly"

    # A preview-only episode of the season's first games, with no recap (nothing has been played yet).
    def opener? = weekly? && @opener && preview_week.present?

    # The opener that previews Week 0's own games (see OPENER_SLUG), as opposed to "week-0" doubling as the opener.
    def season_opener? = weekly? && @season_opener

    def slug
      return OPENER_SLUG if season_opener?
      return "week-#{week}" if weekly?
      return "#{show[:per_week]}-#{week}" if per_week?

      kind
    end

    # A season-long show made once per week it applies to (the CFP Rankings Reveal), keyed by that week.
    def per_week? = !weekly? && show[:per_week].present?

    # The CFP Rankings Reveal's final rankings (set after the conference title games, in the first postseason week).
    def final_rankings? = per_week? && recap_postseason.present?

    def show = SHOWS.fetch(kind)

    # The shows where each host grades every team; their cover is those grades (GradesCover).
    def report_cards? = kind.end_with?("_report_cards")

    def dir = File.join(Show::ROOT, "episodes", "#{year}_#{slug}")

    # The feed guid. Weekly keeps the keys already published ("...-2027-week-11").
    def key = "rising-in-the-sun-belt-#{year}-#{slug.tr('_', '-')}"

    def art_path
      File.join(Show::ART_DIR, "#{file_stem}_episode.png")
    end

    def final_audio_path
      File.join(Show::ROOT, "podcast_audio", "#{file_stem}_episode.mp3")
    end

    def file_stem
      return "#{year}_season_opener" if season_opener?
      return format("%<y>d_%<w>02d", y: year, w: week) if weekly?
      return format("%<y>d_%<s>s_%<w>02d", y: year, s: show[:per_week].tr("-", "_"), w: week) if per_week?

      "#{year}_#{kind}"
    end

    # Title without needing a script (weekly adds the preview unless there is none to preview).
    def title(recap_only: false)
      return show[:title].call(year, recap_label, final_rankings?) if per_week?
      return show[:title].call(year) unless weekly?
      return "#{year} Season Opener | #{preview_label} Preview" if opener?
      return "#{year} National Championship Reactions | National Champions: #{champion}" if championship?

      parts = [ "#{year} #{recap_label} Reactions" ]
      parts << "#{preview_label} Preview" unless recap_only || preview_week.nil?
      parts.join(" | ")
    end

    # The cover's big lettering.
    def headline = per_week? ? show[:headline].call(year, recap_label, final_rankings?) : show[:headline].call(year)

    def minutes = show[:minutes]

    # The show-specific rules ported from the old NotebookLM prompts ("" when the markdown's own notes cover it).
    def rules = show[:rules]
  end
end
