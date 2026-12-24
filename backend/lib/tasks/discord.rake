namespace :discord do
  desc "Post to Discord every game that has a YouTube video and hasn't been posted yet, " \
       "oldest week first. DRY_RUN=1 prints the messages instead; LIMIT=<n> caps the count. Needs DISCORD_WEBHOOK_URL."
  task post_game_videos: :environment do
    abort "DISCORD_WEBHOOK_URL is not set." if ENV["DRY_RUN"].blank? && !Discord::Webhook.configured?

    games = Game.where(discord_message_id: nil).includes(:home_college, :away_college, :game_videos, :college_game_stats, week: :season)
                .select { |game| Discord::GameVideoPost.new(game).ready? }
                .sort_by { |game| [ game.week.season.year, game.week.number, game.id ] }
    games = games.first(ENV["LIMIT"].to_i) if ENV["LIMIT"].present?

    games.each do |game|
      if ENV["DRY_RUN"].present?
        puts "--- game #{game.id}", Discord::GameVideoPost.message(game)
      else
        Discord::GameVideoPost.new(game).call
        puts "POSTED game #{game.id}"
        sleep 1
      end
    end
    puts "#{games.size} game(s)#{" (dry run)" if ENV["DRY_RUN"].present?}"
  end

  desc "Draw a game's Game Review card into tmp/game_reviews and print its path: rake discord:game_review[GAME_ID]. " \
       "SEND=1 also puts it on the game's Discord post (posting the game if it isn't there yet)."
  task :game_review, [ :game_id ] => :environment do |_task, args|
    game = Game.find(args[:game_id])
    puts GameReviews::Card.draw(game, dir: Rails.root.join("tmp/game_reviews").to_s)
    next if ENV["SEND"].blank?

    puts Discord::GameVideoPost.new(game).call ? "Sent to Discord" : "Not sent: no webhook, no YouTube video yet, or a game from before the posts began"
  end
end
