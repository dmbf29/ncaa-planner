require "json"

# What the Export page shows about one week's podcast episode: which steps have produced their files (read straight
# from pod/episodes/<year>_week-<N>/, so a retry or a restart never loses track), and which background job, if any,
# is running. The running-job marker is a small status.json in the same folder rather than the cache: the dev cache
# can be a null store, and a step whose process is gone must show as interrupted, not running. It holds the pid of the
# step's process: its own (StepProcess), or the server's where steps run inside it.
module Podcast
  class EpisodeStatus
    FILES = {
      markdown: "recap.md", script: "script.txt", fact_check: "script.checked.txt", audio: "episode.mp3"
    }.freeze

    def initialize(spec:)
      @spec = spec
      @dir = spec.dir
    end

    attr_reader :dir, :spec

    def path(name) = File.join(@dir, name)

    # ---- the running job ---------------------------------------------------------

    def start_job!(name, message)
      raise AlreadyRunning, "#{current_job[:name]} is already running for this episode" if running?

      FileUtils.mkdir_p(@dir)
      write(name: name, state: "running", message: message, error: nil, started_at: Time.current.iso8601, pid: Process.pid)
    end

    # The step runs in a process of its own (StepProcess), not this one.
    def runs_in!(pid)
      write(read.merge(pid: pid))
    end

    # Cutting these off could leave the feed or Discord half updated.
    UNSTOPPABLE = %w[publish share_game_previews].freeze

    def stoppable?
      job = current_job
      job[:state] == "running" && UNSTOPPABLE.exclude?(job[:name]) && StepProcess.alive?(job[:pid])
    end

    # Ends the running step. What it had finished stays, so running it again picks up from there.
    def stop_job!
      job = current_job
      raise NotStoppable, "Nothing is running for this episode." unless job[:state] == "running"
      raise NotStoppable, "This step can't be stopped partway; wait for it to finish." unless stoppable?

      StepProcess.stop(job[:pid])
      ended = read # one that finished just before it was stopped has already said how it went
      write(ended.merge(state: "stopped", message: nil, error: nil)) if ended[:state] == "running"
    end

    def progress!(message)
      write(read.merge(message: message))
    end

    def finish_job!
      write(read.merge(state: "idle", message: nil, error: nil))
    end

    def fail_job!(error)
      write(read.merge(state: "failed", error: error.to_s))
    end

    def running?
      current_job[:state] == "running"
    end

    # A job marked running whose process is gone was cut off (a crash, a restart of the Mac or of the server it ran in).
    def current_job
      job = read
      return { name: nil, state: "idle" } if job.empty?
      return job if job[:state] != "running" || job[:pid] == Process.pid || StepProcess.alive?(job[:pid])

      # It may have finished between reading the file and looking for the process.
      job = read
      return job unless job[:state] == "running"

      job.merge(state: "interrupted", message: "It ended before it was done: run the step again to resume.")
    end

    class AlreadyRunning < StandardError; end
    class NotStoppable < StandardError; end
    class FixNotApplicable < StandardError; end

    # ---- what exists on disk -----------------------------------------------------

    def to_h
      published = published_entry
      {
        kind: @spec.kind, slug: @spec.slug, year: @spec.year, week_number: @spec.week, preview_week: @spec.preview_week, preview_label: @spec.preview_label, recap_label: (@spec.recap_label if @spec.weekly? || @spec.per_week?),
        job: current_job.slice(:name, :state, :message, :error, :started_at).merge(stoppable: stoppable?),
        steps: {
          markdown: File.exist?(path(FILES[:markdown])) || File.exist?(path("preview.md")),
          art: File.exist?(@spec.art_path),
          script: File.exist?(path(FILES[:script])),
          fact_check: File.exist?(path(FILES[:fact_check])),
          edit: File.exist?(path("edit.md")),
          audio: File.exist?(path(FILES[:audio])),
          published: published.present?
        },
        audio_stale: audio_stale?,
        recap_only: recap_only?, scoreboard_only: @spec.scoreboard_only?, championship: @spec.championship?, opener: @spec.opener?,
        champion: @spec.champion,
        postseason: @spec.weekly? && (@spec.recap_postseason || @spec.preview_postseason) ? true : false,
        script_words: script_words,
        fact_check: fact_check_json,
        edit: { enabled: ScriptEditor.enabled?, report: read_text("edit.md"), notes: read_text("notes.txt"),
                can_undo: File.exist?(path("script.before-edit.txt")) },
        title: published&.fetch("title") || @spec.title(recap_only: recap_only?),
        description: published&.fetch("description", nil) || read_text("script.checked.description.txt"),
        season_number: Show.season_for(@spec.year),
        suggested_episode: suggested_episode,
        published: published && published.slice("episode", "season", "title", "published_at"),
        feed_url: Show::FEED_URL,
        game_previews: game_previews_json
      }
    end

    # The weekly episode's Game Preview cards (GamePreviews::Run) and whether they're on Discord. nil for other shows.
    def game_previews_json
      return nil unless @spec.weekly?

      cards = GamePreviews::Run.list(@spec)
      {
        available: Array(@spec.preview_weeks).any?,
        cards: cards.map { |card| { game_id: card["game_id"], title: card["title"], week_number: card["week_number"] } },
        made_at: cards.any? ? File.mtime(File.join(GamePreviews::Run.dir(@spec), GamePreviews::Run::MANIFEST)).iso8601 : nil,
        on_discord: GamePreviews::DiscordShare.record(@spec)["card_message_ids"].present?,
        announcement_posted: GamePreviews::DiscordShare.record(@spec)["podcast_message_id"].present?,
        discord_configured: Discord::Webhook.configured?
      }
    end

    def script_text = read_text(FILES[:fact_check]) || read_text(FILES[:script])

    # The markdown the script is written (and fact-checked) from, in the order the hosts get it. Only the ones this
    # episode has built so far are listed.
    SOURCES = [
      [ "recap.md", "Recap" ], [ "preview.md", "Preview" ], [ "scoreboard.md", "Scoreboard" ],
      [ "proving.md", "Something to Prove" ], [ "history.md", "League history" ]
    ].freeze

    def sources
      SOURCES.filter_map do |file, label|
        text = read_text(file)
        { file: file, label: (file == "recap.md" && !@spec.weekly? ? @spec.title : label), markdown: text } if text.present?
      end
    end

    def fact_check_report = read_text("factcheck.md")

    def audio_path = path(FILES[:audio])

    def art_file = @spec.art_path

    # The script was edited after the voices were made.
    def audio_stale?
      return false unless File.exist?(path(FILES[:audio])) && File.exist?(path(FILES[:fact_check]))

      File.mtime(path(FILES[:audio])) < File.mtime(path(FILES[:fact_check]))
    end

    # Back to the script as it was before the last edit. edit.md stays, so making the audio doesn't edit it again.
    def undo_edit!
      before = path("script.before-edit.txt")
      raise FixNotApplicable, "There's no edit to undo." unless File.exist?(before)

      File.write(path(FILES[:fact_check]), File.read(before))
      FileUtils.rm_f([ before, path("script.checked.description.txt") ])
      File.write(path("edit.md"), "Undone: the script is as it was before this edit.\n\n#{read_text('edit.md')}")
    end

    # Puts one fact-check fix into the reviewed script (applied: true) or puts the line back as it was written
    # (applied: false). The turn is found by its text, so a line edited by hand since then is left alone.
    def set_fact_check_fix!(index, applied:)
      summary = JSON.parse(File.read(path("factcheck.json")))
      issue = index && summary.fetch("issues", [])[index]
      raise FixNotApplicable, "That fact-check item doesn't exist." unless issue
      raise FixNotApplicable, "That item has no suggested fix." if issue["fix"].blank?
      return if issue["applied"] == applied

      lines = File.readlines(path(FILES[:fact_check]), chomp: true)
      if issue["fix"].strip == FactChecker::CUT
        cut_or_restore_line!(lines, issue, applied)
      else
        from, to = applied ? issue.values_at("said", "fix") : issue.values_at("fix", "said")
        at = lines.index("#{issue['speaker']}: #{from}")
        raise FixNotApplicable, "That line was changed in the script since; edit it in the script instead." unless at

        lines[at] = "#{issue['speaker']}: #{to}"
      end
      File.write(path(FILES[:fact_check]), "#{lines.join("\n")}\n")
      FileUtils.rm_f(path("script.checked.description.txt"))
      issue["applied"] = applied
      File.write(path("factcheck.json"), JSON.generate(summary))
    end

    private

    # A fix that deletes the line: applying removes it; undoing puts it back right after the turn that came before it.
    def cut_or_restore_line!(lines, issue, applied)
      said = "#{issue['speaker']}: #{issue['said']}"
      if applied
        at = lines.index(said)
        raise FixNotApplicable, "That line was changed in the script since; edit it in the script instead." unless at

        lines.delete_at(at)
      else
        before = issue["previous"].presence && lines.index(issue["previous"])
        raise FixNotApplicable, "Can't tell where that line went; add it back by hand." if issue["previous"].present? && before.nil?

        lines.insert(before ? before + 1 : 0, said)
      end
    end

    def read_text(name)
      File.exist?(path(name)) ? File.read(path(name)) : nil
    end

    def script_words
      text = script_text
      text && text.split.size
    end

    def fact_check_json
      summary = File.exist?(path("factcheck.json")) ? JSON.parse(File.read(path("factcheck.json")), symbolize_names: true) : nil
      return nil unless summary || fact_check_report

      (summary || {}).merge(report: fact_check_report)
    end

    # A weekly episode with nothing to preview (none of our teams plays again): recap-only.
    def recap_only? = @spec.weekly? && (@spec.preview_week.nil? || File.exist?(path("no_preview")))

    def manifest
      file = Publisher::MANIFEST
      File.exist?(file) ? JSON.parse(File.read(file)) : []
    end

    def published_entry
      manifest.find { |entry| entry["key"] == @spec.key }
    end

    # The next episode number in this season's feed.
    def suggested_episode
      season = Show.season_for(@spec.year)
      manifest.select { |entry| entry["season"] == season }.map { |entry| entry["episode"] }.max.to_i + 1
    end

    def read
      file = path("status.json")
      File.exist?(file) ? JSON.parse(File.read(file), symbolize_names: true) : {}
    rescue JSON::ParserError
      {}
    end

    def write(data)
      FileUtils.mkdir_p(@dir)
      tmp = path("status.json.tmp")
      File.write(tmp, JSON.generate(data.merge(updated_at: Time.current.iso8601)))
      File.rename(tmp, path("status.json"))
    end
  end
end
