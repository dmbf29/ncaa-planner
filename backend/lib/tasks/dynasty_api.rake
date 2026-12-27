namespace :dynasty_api do
  # Writes only student_seasons.archetype, so it's safe mid-season: unlike the roster import (League Sync → Rosters),
  # nothing else on a player (ratings, NIL, jersey, ...) is touched and no player is created. Players are matched by
  # dynasty_api_player_key, which the roster import sets; a player without one is left alone.
  desc "Fill a season's player archetypes from Dynasty API, and nothing else: rake dynasty_api:archetypes[YEAR] " \
       "(default: the latest season). Only blanks are filled; OVERWRITE=1 also replaces archetypes that differ " \
       "from the API's. DRY_RUN=1 shows the counts without saving."
  task :archetypes, [ :year ] => :environment do |_task, args|
    season = args[:year] ? Season.find_by!(year: args[:year]) : Season.order(:year).last
    overwrite = ENV["OVERWRITE"] == "1"
    dry_run = ENV["DRY_RUN"] == "1"

    archetypes = DynastyApi::Client.new.rosters(season.year)
                                   .to_h { |player| [ player["player_key"].to_s, player["archetype"].presence ] }
    abort "Dynasty API has no #{season.year} rosters." if archetypes.empty?

    student_seasons = StudentSeason.joins(:college_season).where(college_seasons: { season_id: season.id })
    keyed = student_seasons.where.not(dynasty_api_player_key: nil)
    rows = keyed.pluck(:id, :dynasty_api_player_key, :archetype)
    changes = rows.filter_map do |id, key, current|
      incoming = archetypes[key]
      next if incoming.nil? || incoming == current
      next if current.present? && !overwrite

      [ id, incoming ]
    end
    kept = rows.count { |_id, key, current| current.present? && archetypes[key] && archetypes[key] != current } unless overwrite

    puts "#{season.year}: #{student_seasons.count} players, #{keyed.count} with a Dynasty API key, #{changes.size} archetype(s) to write" \
         "#{kept&.positive? ? " (#{kept} that differ from the API kept; OVERWRITE=1 replaces them)" : ''}."
    next puts("DRY_RUN: nothing saved.") if dry_run || changes.empty?

    StudentSeason.transaction do
      changes.group_by(&:last).each { |archetype, group| StudentSeason.where(id: group.map(&:first)).update_all(archetype: archetype) }
    end
    puts "Saved. #{student_seasons.where.not(archetype: nil).count} of #{student_seasons.count} #{season.year} players now have an archetype."
  end

  # Writes only students.home_state and hometown, matched by dynasty_api_player_key like the task above. The roster
  # import keeps them current; this fills them in without changing anyone's ratings. A player who has left every roster
  # isn't in the API, so his can't be filled in.
  desc "Fill in players' home state and hometown from Dynasty API, and nothing else: rake dynasty_api:homes[YEAR] " \
       "(default: the latest season). DRY_RUN=1 shows the counts without saving."
  task :homes, [ :year ] => :environment do |_task, args|
    season = args[:year] ? Season.find_by!(year: args[:year]) : Season.order(:year).last
    homes = DynastyApi::Client.new.rosters(season.year)
                              .to_h { |player| [ player["player_key"].to_s, DynastyApi::Rosters.home(player) ] }
    abort "Dynasty API has no #{season.year} rosters." if homes.empty?

    keyed = StudentSeason.joins(:college_season).where(college_seasons: { season_id: season.id })
                         .where.not(dynasty_api_player_key: nil).includes(:student)
    changes = keyed.filter_map do |student_season|
      student = student_season.student
      home = (homes[student_season.dynasty_api_player_key] || {}).reject { |column, value| student[column] == value }
      [ student, home ] if home.any?
    end

    puts "#{season.year}: #{keyed.size} players with a Dynasty API key, #{changes.size} home(s) to write."
    next if changes.empty?
    next puts("DRY_RUN: nothing saved.") if ENV["DRY_RUN"] == "1"

    Student.transaction { changes.each { |student, home| student.update!(home) } }
    missing = keyed.map(&:student_id).uniq.size - Student.where(id: keyed.map(&:student_id)).where.not(home_state: nil).count
    puts "Saved. #{missing} of them still have no home state (the API has none for them)."
  end
end
