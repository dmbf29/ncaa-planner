module DynastyRewired
  # Which College Football Playoff round a bowl-week game is, from the postseason bracket. The API lists the
  # bracket's slots in order: four first-round games, the four quarterfinal bowls, two semifinals, then the
  # national championship. A game is looked up by the id its slot shares with the schedule; the bowl name
  # is the fallback for the rounds that are named ("CFP First Round", "National Championship"). Dynasty API has no
  # bracket: its games come with the round already worked out (`cfpRound`, DynastyApi::Datasets#cfp_round).
  class CfpRounds
    ROUNDS = %w[first_round first_round first_round first_round quarterfinal quarterfinal quarterfinal quarterfinal semifinal semifinal championship].freeze

    def initialize(postseason = nil)
      @by_game_id = Array(postseason && postseason["slots"]).each_with_index.filter_map do |slot, index|
        [ slot["gameId"].to_s, ROUNDS[index] ] if slot["gameId"].present? && ROUNDS[index]
      end.to_h
    end

    def for(game)
      game["cfpRound"] || @by_game_id[game["gameId"].to_s] || { "CFP First Round" => "first_round", "National Championship" => "championship" }[game["bowlName"]]
    end
  end
end
