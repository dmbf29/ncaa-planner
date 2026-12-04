namespace :db do
  desc "Pushes the local development DB to the Aiven production DB — your normal publish step, since friends are read-only there"
  task push: :environment do
    target = ENV.fetch("AIVEN_DATABASE_URL") # full Aiven service URI, keep ?sslmode=require
    source = "ncaa_planner_dev"
    backup_dir = "tmp/db_backups"
    timestamp = Time.now.strftime("%Y%m%d%H%M%S")

    FileUtils.mkdir_p(backup_dir)
    local_backup = "#{backup_dir}/local_#{timestamp}.sql"
    prod_backup = "#{backup_dir}/prod_before_push_#{timestamp}.sql"

    print "Push local DB to production? [y/N] "
    abort "Aborted." unless $stdin.gets&.strip&.downcase == "y"

    # The one that actually matters: local is where the real work happens
    # (production's too slow to edit in directly), so this is the backup
    # worth keeping if anything ever goes wrong locally.
    puts "-----> backing up local DB to #{local_backup}..."
    run %(pg_dump --no-owner --no-privileges --no-comments "#{source}" > #{local_backup})

    # Secondary: lets you undo *this specific push* without having to figure
    # out which local backup was the last good one.
    puts "-----> backing up current production DB to #{prod_backup}..."
    run %(pg_dump --no-owner --no-privileges --no-comments "#{target}" > #{prod_backup})

    puts "-----> pushing local DB to production..."
    # pg_dump 17+ emits `SET transaction_timeout`; strip it defensively in case of a version mismatch
    # the other direction (see db:pull) — harmless no-op when it's not present.
    #
    # `--clean` only drops objects that exist *locally*, so a foreign key production still has but local
    # has since removed (e.g. a migration dropped a reference) blocks dropping the table/pkey it points
    # at. The prelude drops every foreign key in production's public schema first; the dump recreates
    # the ones local has. `--single-transaction` makes the whole thing all-or-nothing, so a failure
    # leaves production exactly as it was instead of half-cleaned.
    prelude = "#{backup_dir}/push_prelude_#{timestamp}.sql"
    File.write(prelude, <<~SQL)
      DO $$
      DECLARE r record;
      BEGIN
        FOR r IN
          SELECT c.conrelid::regclass AS tbl, c.conname
          FROM pg_constraint c JOIN pg_namespace n ON n.oid = c.connamespace
          WHERE c.contype = 'f' AND n.nspname = 'public'
        LOOP
          EXECUTE format('ALTER TABLE %s DROP CONSTRAINT IF EXISTS %I', r.tbl, r.conname);
        END LOOP;
      END $$;
    SQL
    begin
      run %(bash -c 'set -o pipefail; pg_dump --no-owner --no-privileges --no-comments --clean --if-exists "#{source}" | sed -e "/^SET transaction_timeout/d" | psql --quiet --single-transaction --set ON_ERROR_STOP=1 -f "#{prelude}" -f - "#{target}"')
    ensure
      File.delete(prelude) if File.exist?(prelude)
    end

    puts "-----> tagging the pushed data as production (it was dumped from a development DB)..."
    run %(psql --quiet "#{target}" -c "update ar_internal_metadata set value = 'production' where key = 'environment';")

    prune_old_backups(backup_dir)
    puts "-----> done."
  end

  # Keeps the 5 most recent of each backup type — this runs often now, no
  # reason to let tmp/db_backups grow forever.
  def prune_old_backups(dir, keep: 5)
    %w[local prod_before_push].each do |prefix|
      files = Dir.glob("#{dir}/#{prefix}_*.sql").sort
      files.first(files.size - keep).each { |f| File.delete(f) } if files.size > keep
    end
  end

  def run(cmd)
    system(cmd)
    raise "Command #{cmd.inspect} failed!" unless $?.success?
  end
end
