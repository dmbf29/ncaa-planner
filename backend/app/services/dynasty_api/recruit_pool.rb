module DynastyApi
  # DynastyRewired::RecruitPool (the season's recruit pool for the Recruits page and for filling in a signed recruit's
  # details) read from Dynasty API's recruits list, reshaped by Datasets into the same captures. Dynasty API reads the
  # pool every week, so it's always current; it's cached for an hour like the parent's.
  class RecruitPool < DynastyRewired::RecruitPool
    def initialize(season, client: Client.new)
      super
    end

    private

    def cache_key
      "dynasty_api/recruit_pool/v1/#{@season.year}"
    end

    def load
      captures = Datasets.new(@client, @season).recruiting
      recruits = self.class.parse(captures).map { |recruit| recruit.merge(pipeline: self.class.pipeline_for(recruit[:state], recruit[:hometown])) }
      { recruits: recruits, statuses: self.class.parse_statuses(captures) }
    end

    public

    # Dynasty API doesn't name a recruit's pipeline, so it's looked up from where he lives
    # (config/recruiting_pipelines.yml, built from Dynasty Rewired's pools): by state where the state has one pipeline,
    # else by hometown. A hometown the file doesn't have leaves it blank.
    def self.pipeline_for(state, hometown)
      PIPELINES["states"][state.to_s] || PIPELINES["towns"]["#{state}|#{hometown.to_s.strip}"]
    end

    PIPELINES = YAML.load_file(Rails.root.join("config/recruiting_pipelines.yml")).freeze
  end
end
