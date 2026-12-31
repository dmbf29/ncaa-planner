require "open3"
require "tempfile"

# Local and production each own part of the database, so publishing one side never overwrites the other:
# - production owns the planner tables (accounts and everything coaches build on the site)
# - this Mac owns every other table (the dynasty side), which `db:push` replaces on production
# - some tables are each database's own (background jobs, migration history) and are never copied
#
# #copy moves one side's tables in one transaction: all of it lands or nothing changes. It copies rows only, never
# the table definitions, so both databases must be on the same migrations (#migration_differences).
class DatabaseSplit
  PLANNER_TABLES = %w[users teams squads position_boards players roster_slots flags player_flags].freeze
  UNSHARED_TABLES = /\A(solid_queue_|schema_migrations\z|ar_internal_metadata\z)/
  # The only dynasty-side column allowed to point at a planner table.
  KNOWN_LINKS_TO_PLANNER = [ "dynasties.user_id" ].freeze

  def initialize(source:, target:)
    @source = source
    @target = target
  end

  # Every shared table production doesn't own. A new table lands here by default; one that points at a planner table
  # is probably a planner table itself, and pushing it would wipe what coaches saved, so that stops the push.
  def dynasty_tables
    tables = query(@source, "SELECT tablename FROM pg_tables WHERE schemaname = 'public' ORDER BY 1")
             .reject { |table| table.match?(UNSHARED_TABLES) } - PLANNER_TABLES
    links = query(@source, <<~SQL)
      SELECT c.conrelid::regclass || '.' || a.attname
      FROM pg_constraint c JOIN pg_attribute a ON a.attrelid = c.conrelid AND a.attnum = c.conkey[1]
      WHERE c.contype = 'f' AND c.confrelid::regclass::text IN (#{quoted(PLANNER_TABLES)})
        AND c.conrelid::regclass::text IN (#{quoted(tables)})
    SQL
    unknown = links - KNOWN_LINKS_TO_PLANNER
    return tables if unknown.empty?

    raise "#{unknown.join(', ')} points at a planner table. Add its table to PLANNER_TABLES in lib/database_split.rb " \
          "if production should own it, or the column to KNOWN_LINKS_TO_PLANNER if this Mac should."
  end

  # Migrations only one of the two databases has run: { source: [...], target: [...] }
  def migration_differences
    source, target = [ @source, @target ].map { |db| query(db, "SELECT version FROM schema_migrations ORDER BY 1") }
    { source: source - target, target: target - source }
  end

  # Signed recruits the target doesn't have yet.
  def new_signed_recruit_ids
    source, target = [ @source, @target ].map { |db| query(db, "SELECT id FROM signed_recruits") }
    (source - target).map(&:to_i)
  end

  # Replaces these tables' rows in the target with the source's. Links from the target's other tables are kept; one
  # whose row no longer exists is blanked (and reported), e.g. a planner player linked to a deleted student.
  def copy(tables)
    Tempfile.create([ "database_split", ".sql" ]) do |file|
      file.write(before_sql(tables))
      file.flush
      # Dumped to a file first, so the target's tables are only locked while the rows load. Tables are named with
      # --table, not left out with --exclude-table: that would still copy the left-out tables' ID counters.
      dump = [ "pg_dump", "--data-only", "--no-owner", "--no-privileges", "--no-comments",
               *tables.map { |table| "--table=public.#{table}" }, @source ]
      statuses = Open3.pipeline(dump, [ "sed", "/^SET transaction_timeout/d" ], out: [ file.path, "a" ])
      raise "pg_dump failed; nothing was changed" unless statuses.all?(&:success?)

      File.write(file.path, after_sql(tables), mode: "a")
      ok = system("psql", "--no-psqlrc", "--quiet", "--single-transaction", "--set", "ON_ERROR_STOP=1",
                  "--output=/dev/null", "--file=#{file.path}", @target)
      raise "Copy failed; nothing was changed" unless ok
    end
  end

  private

  # Foreign keys touching the tables are set aside while the rows are swapped, then put back exactly as they were.
  def before_sql(tables)
    <<~SQL
      SET lock_timeout = '30s';
      CREATE TEMP TABLE saved_foreign_keys AS
        SELECT c.conrelid::regclass::text AS from_table, a.attname AS from_column,
               c.confrelid::regclass::text AS to_table, fa.attname AS to_column,
               c.conname AS name, pg_get_constraintdef(c.oid) AS definition
        FROM pg_constraint c
        JOIN pg_namespace n ON n.oid = c.connamespace AND n.nspname = 'public'
        JOIN pg_attribute a ON a.attrelid = c.conrelid AND a.attnum = c.conkey[1]
        JOIN pg_attribute fa ON fa.attrelid = c.confrelid AND fa.attnum = c.confkey[1]
        WHERE c.contype = 'f'
          AND (c.conrelid::regclass::text IN (#{quoted(tables)}) OR c.confrelid::regclass::text IN (#{quoted(tables)}));
      DO $$
      DECLARE r record;
      BEGIN
        FOR r IN SELECT * FROM saved_foreign_keys LOOP
          EXECUTE format('ALTER TABLE %I DROP CONSTRAINT %I', r.from_table, r.name);
        END LOOP;
      END $$;
      TRUNCATE #{tables.map { |table| %("#{table}") }.join(', ')};
    SQL
  end

  def after_sql(tables)
    <<~SQL
      SET search_path = public;
      SET client_min_messages = notice;
      DO $$
      DECLARE r record; cleared bigint;
      BEGIN
        FOR r IN SELECT * FROM saved_foreign_keys
                 WHERE from_table NOT IN (#{quoted(tables)}) AND to_table IN (#{quoted(tables)}) LOOP
          EXECUTE format('UPDATE %1$I t SET %2$I = NULL WHERE t.%2$I IS NOT NULL AND NOT EXISTS (SELECT 1 FROM %3$I x WHERE x.%4$I = t.%2$I)',
                         r.from_table, r.from_column, r.to_table, r.to_column);
          GET DIAGNOSTICS cleared = ROW_COUNT;
          IF cleared > 0 THEN
            RAISE NOTICE 'cleared % %.% link(s) to rows that no longer exist', cleared, r.from_table, r.from_column;
          END IF;
        END LOOP;
        FOR r IN SELECT * FROM saved_foreign_keys LOOP
          EXECUTE format('ALTER TABLE %I ADD CONSTRAINT %I %s', r.from_table, r.name, r.definition);
        END LOOP;
      END $$;
    SQL
  end

  def quoted(names)
    names.map { |name| "'#{name}'" }.join(", ")
  end

  def query(database, sql)
    out, status = Open3.capture2("psql", "--no-psqlrc", "--tuples-only", "--no-align", "--set", "ON_ERROR_STOP=1",
                                 "--command=#{sql}", database)
    raise "Couldn't read the #{database == @source ? 'source' : 'target'} database" unless status.success?

    out.split("\n")
  end
end
