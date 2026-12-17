namespace :league_sync do
  desc "Import what's new from Dynasty API, attach scanned stream recordings to their games and write narratives " \
       "(LeagueSync::Auto). Run by launchd every 10 minutes and by tools/scouting/scout_watch.py after each recording. " \
       "DRY_RUN=1 shows what it would do; FORCE=1 imports even when Dynasty API hasn't synced since the last run; " \
       "AUTO_SYNC=0 turns it off."
  task auto: :environment do
    abort "Automatic sync is off (AUTO_SYNC=0)." unless LeagueSync::Auto.enabled?
    abort "Automatic sync only reads Dynasty API (LEAGUE_SYNC_SOURCE=#{LeagueSync.source})." unless LeagueSync.source == "dynasty_api"

    result = LeagueSync::Auto.new(dry_run: ENV["DRY_RUN"] == "1", force: ENV["FORCE"] == "1").call
    result[:errors].each { |error| warn "[#{Time.now.strftime('%F %T')}] ERROR #{error}" }
    if result[:errors].any? && ENV["DRY_RUN"] != "1"
      message = result[:errors].first.truncate(180).gsub(/["\\]/, "")
      system("osascript", "-e", %(display notification "#{message}" with title "League sync" subtitle "#{result[:errors].size} problem(s), see log/league_auto.log"))
    end
  rescue LeagueSync::Auto::Busy => e
    puts "[#{Time.now.strftime('%F %T')}] #{e.message}"
  end
end
