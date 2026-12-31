namespace :db do
  desc 'Drops the development DB (dynasty work included) and replaces it with the Aiven production DB; see db:pull_planner'
  task pull: :environment do
    source = ENV.fetch('AIVEN_DATABASE_URL') # full Aiven service URI, keep ?sslmode=require
    target = 'ncaa_planner_dev'

    puts '-----> Setting the environment...'
    run 'RAILS_ENV=development rails db:environment:set'

    puts '-----> dropping & recreating the local DB...'
    run 'rails db:drop db:create'

    puts '-----> pulling the DB from Aiven...'
    # pg_dump 17+ emits `SET transaction_timeout` (unknown to the local PG 15 server); strip it.
    run %(bash -c 'set -o pipefail; pg_dump --no-owner --no-privileges --no-comments "#{source}" | sed -e "/^SET transaction_timeout/d" | psql --quiet --set ON_ERROR_STOP=1 "#{target}"')
  end

  desc "Refreshes the local copy of the planner tables (accounts, teams, players...) from production"
  task pull_planner: :environment do
    target = ActiveRecord::Base.connection_db_config.database
    split = DatabaseSplit.new(source: ENV.fetch("AIVEN_DATABASE_URL"), target: target)
    check_migrations!(split.migration_differences, local: :target, production: :source)

    print "Replace local planner tables with production's (local planner edits are lost)? [y/N] "
    abort "Aborted." unless $stdin.gets&.strip&.downcase == "y"

    back_up("local_before_planner_pull", target)
    puts "-----> pulling the planner tables..."
    split.copy(DatabaseSplit::PLANNER_TABLES)
    prune_old_backups(db_backup_dir)
    puts "-----> done."
  end

  def run(cmd)
    system(cmd)
    raise "Command #{cmd.inspect} failed!" unless $?.success?
  end
end
