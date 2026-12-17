namespace :highlights do
  desc "Render a game's highlights as the classic studio show (backend/tmp/classic/game-ID/classic.mp4). UPLOAD=1 also " \
       "puts it on YouTube as unlisted (not attached to the game, no playlist or Discord post), the intro card as its " \
       "thumbnail: rake highlights:classic[GAME_ID]"
  task :classic, [ :game_id ] => :environment do |_task, args|
    classic = Highlights::Classic.new(Game.find(args[:game_id]))
    path = classic.call
    puts path
    puts "https://youtu.be/#{classic.upload(path)}" if ENV["UPLOAD"] == "1"
  end

  desc "Set a classic-show video's YouTube thumbnail to the game's intro card: rake highlights:classic_thumbnail[GAME_ID,VIDEO_ID]"
  task :classic_thumbnail, %i[game_id video_id] => :environment do |_task, args|
    Highlights::Classic.new(Game.find(args[:game_id])).set_thumbnail(args[:video_id])
    puts "Thumbnail set on https://youtu.be/#{args[:video_id]}"
  end

  desc "Make a game's Highlights Show and swap it in for the quick cut (YouTube, game page, Discord; the quick cut is " \
       "deleted). Started automatically after a quick cut uploads; one runs at a time: rake highlights:show[GAME_ID]"
  task :show, [ :game_id ] => :environment do |_task, args|
    Highlights::ShowPublisher.new(Game.find(args[:game_id])).call
  end
end
