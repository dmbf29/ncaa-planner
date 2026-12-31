namespace :db do
  desc "Publishes the local dynasty tables to the Aiven production DB; accounts and planner tables there are left alone"
  task push: :environment do
    target = ENV.fetch("AIVEN_DATABASE_URL") # full Aiven service URI, keep ?sslmode=require
    source = ActiveRecord::Base.connection_db_config.database
    split = DatabaseSplit.new(source: source, target: target)
    tables = split.dynasty_tables
    check_migrations!(split.migration_differences, local: :source, production: :target)

    print "Push local dynasty data to production (planner tables stay as they are there)? [y/N] "
    abort "Aborted." unless $stdin.gets&.strip&.downcase == "y"

    # The local one matters most: that's where the dynasty work happens. The production one undoes this push, and is
    # also the only backup of what coaches have built in the planner.
    back_up("local", source)
    back_up("prod_before_push", target)

    new_signees = split.new_signed_recruit_ids
    puts "-----> pushing #{tables.size} dynasty tables to production..."
    split.copy(tables)

    puts "-----> adding new signees to planner teams with auto-import on..."
    import_signees(target, new_signees)

    prune_old_backups(db_backup_dir)
    puts "-----> done."
  end

  # A SignedRecruit normally adds itself to linked planner teams when it's saved, but pushed rows skip that, so it's
  # done here, on production. Only recruits new in this push: one a coach has since deleted isn't brought back.
  def import_signees(target, ids)
    ActiveRecord::Base.establish_connection(target)
    schools = Team.where(auto_import_signed_recruits: true).where.not(dynasty_id: nil).select(:college_id)
    before = Player.count
    SignedRecruit.joins(:college_season).where(id: ids, college_seasons: { college_id: schools }).find_each do |recruit|
      TeamDynastySync.import_signed_recruit(recruit)
    rescue StandardError => e
      puts "       couldn't add #{recruit.name}: #{e.message} (Sync on the team page will pick it up)"
    end
    puts "       #{Player.count - before} added"
  ensure
    ActiveRecord::Base.establish_connection
  end

  # Only rows are copied between the databases, so their tables have to match.
  def check_migrations!(differences, local:, production:)
    if differences[local].any?
      abort "Production hasn't run #{differences[local].join(', ')}. Deploy the backend first (that runs migrations)."
    elsif differences[production].any?
      abort "Your local DB hasn't run #{differences[production].join(', ')}. Run bin/rails db:migrate first."
    end
  end

  def db_backup_dir
    ENV.fetch("DB_BACKUP_DIR", "tmp/db_backups")
  end

  def back_up(name, database)
    FileUtils.mkdir_p(db_backup_dir)
    path = "#{db_backup_dir}/#{name}_#{Time.now.strftime('%Y%m%d%H%M%S')}.sql"
    puts "-----> backing up to #{path}..."
    run %(pg_dump --no-owner --no-privileges --no-comments "#{database}" > #{path})
  end

  # Keeps the 5 most recent of each backup type — this runs often now, no
  # reason to let tmp/db_backups grow forever.
  def prune_old_backups(dir, keep: 5)
    %w[local prod_before_push local_before_planner_pull].each do |prefix|
      files = Dir.glob("#{dir}/#{prefix}_[0-9]*.sql").sort
      files.first(files.size - keep).each { |f| File.delete(f) } if files.size > keep
    end
  end

  def run(cmd)
    system(cmd)
    raise "Command #{cmd.inspect} failed!" unless $?.success?
  end
end
