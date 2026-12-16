module DynastyRewired
  # Where every recruit signed, from the recruiting dataset's `recruit_status` capture (the season's latest
  # weekly status, read at every stage through National Signing Day): one entry per recruit in the pool
  # (`recruitId` "rank:N") with EA's recruiting stage (0 Top 10, 1 Top 5, 2 Top 3, 3 Battle, 4 soft commit,
  # 5 hard commit, 6 signed). Only signed recruits (stage 6) are saved; they carry their school in captures
  # since November 27, 2026, so earlier ones have nothing to import. A signing is recorded at the week its
  # `committedSince` names (EA's stage text of the first weekly status that showed the commitment), else the
  # capture's week, else the season's last week for an offseason capture. The recruit's details (name,
  # position, stars, ranks) come from the `all_recruits` pool in the same response. Only high school
  # signees: transfers aren't in the pool.
  #
  # A signing already saved for the same school is left as it is (a coach may have placed an "ATH" or
  # filled in an overall), and one saved for a different school is reported, never moved.
  class RecruitSignings
    Row = Struct.new(:college_season, :recruit, :week, :status, :saved_with, keyword_init: true)
    Result = Struct.new(:stage, :captured_at, :week, :rows, :unmatched, :missing_recruits, keyword_init: true)

    def initialize(captures, season:, colleges: CollegeLookup.new)
      @captures = Array(captures)
      @season = season
      @colleges = colleges
    end

    def call
      capture = @captures.select { |c| c["dataset"] == "recruit_status" }.max_by { |c| c["capturedAt"].to_i }
      return Result.new(rows: [], unmatched: [], missing_recruits: 0) unless capture

      pool = RecruitPool.parse(@captures).index_by { |recruit| recruit[:rank] }
      college_seasons = @season.college_seasons.includes(:college).index_by(&:college_id)
      capture_week = week_for(capture)
      unmatched = Set.new
      missing = 0
      rows = Array(capture["status"]).filter_map do |entry|
        next unless entry["stage"] == RecruitPool::SIGNED_STAGE && entry["school"]

        recruit = pool[entry["recruitId"].to_s.delete_prefix("rank:").to_i]
        next missing += 1 unless recruit

        school = entry.dig("school", "name")
        college_season = @colleges.find(school)&.then { |college| college_seasons[college.id] }
        next unmatched << school unless college_season

        row(college_season, recruit, week_named(entry["committedSince"]) || capture_week)
      end
      Result.new(stage: capture.dig("stage", "label"), captured_at: capture["capturedAt"], week: capture_week,
                 rows: rows, unmatched: unmatched.to_a.sort, missing_recruits: missing)
    end

    # Saves the new signings, school by school; returns how many were saved.
    def self.commit(result)
      new_rows = result.rows.select { |row| row.status == :new }
      warnings = new_rows.group_by { |row| [ row.college_season, row.week ] }.flat_map do |(college_season, week), rows|
        RecruitmentTrail::CommitService.new(college_season, week).call(rows.map { |row| RecruitPool.signing_row(row.recruit) })
      end
      new_rows.size - warnings.size
    end

    private

    def row(college_season, recruit, week)
      saved = saved_signing(college_season, recruit)
      status =
        if saved.nil? then :new
        elsif saved.college_season_id == college_season.id then :same
        else :differs
        end
      Row.new(college_season: college_season, recruit: recruit, week: week, status: status, saved_with: saved && saved.college_season.college.name)
    end

    # The saved signing for this recruit at any school: by Dynasty API's recruit id, else by national rank, or for
    # one recorded without a rank, by last name and state at this school.
    def saved_signing(college_season, recruit)
      (saved_by_key[recruit[:prospect_key]] if recruit[:prospect_key]) ||
        saved_by_rank[recruit[:rank]]&.first ||
        saved_without_rank[[ college_season.id, RecruitPool.normalize(recruit[:last_name]), recruit[:state].presence ]]
    end

    def saved_signings
      @saved_signings ||= SignedRecruit.joins(:college_season).where(college_seasons: { season_id: @season.id }, transfer: false)
                                       .includes(college_season: :college).to_a
    end

    def saved_by_key
      @saved_by_key ||= saved_signings.select(&:dynasty_api_prospect_key).index_by(&:dynasty_api_prospect_key)
    end

    def saved_by_rank
      @saved_by_rank ||= saved_signings.select(&:national_rank).group_by(&:national_rank)
    end

    def saved_without_rank
      @saved_without_rank ||= saved_signings.reject(&:national_rank)
                                            .index_by { |sr| [ sr.college_season_id, RecruitPool.normalize(sr.last_name), sr.state.presence ] }
    end

    def week_for(capture)
      week_named(capture.dig("stage", "label")) || weeks.max_by(&:number)
    end

    # This season's week for EA stage text ("Week 5", "Bowl Week 1"), or nil (offseason stages, blank).
    def week_named(label)
      number = WeekResults.game_week_number(label.to_s)
      number && weeks.find { |week| week.number == number }
    end

    def weeks
      @weeks ||= @season.weeks.to_a
    end
  end
end
