require "json"

# One podcast episode, step by step: the weekly recap + preview of a week, or one of the season-long shows (see
# EpisodeSpec). The Export page drives these through Podcast::EpisodeStatus and PodcastEpisodeJob;
# `bin/rails "podcast:episode_run[YEAR,SLUG]"` drives the same steps from a terminal.
#
#   make          prepare + produce in one go
#   edit          the last read by headless Claude Code (see ScriptEditor), again, with any new notes
#   prepare       source markdown (from the app's own serializers), cover art, script, fact-check, edit. Cheap, and
#                 ends with a pause for the human to review. The report card shows' art comes last: it's their grades.
#   produce       voices and mix, then the description. Costs real money, so it only runs once approved.
#   publish       adds the episode to the feed (uploads when live: true, otherwise a dry run).
#   regenerate_art
#   game_previews       the Game Preview cards (GamePreviews::Run); publishing makes them too, for Discord
#   share_game_previews those cards to Discord (GamePreviews::DiscordShare)
#
# Everything lands in pod/episodes/<year>_<slug>/ and each step skips work whose output is already there, so a
# failed or interrupted run resumes where it stopped.
module Podcast
  class EpisodeRun
    def initialize(spec:, season_id: nil, episode: nil, live: false, force: false, model: nil, status: nil, notes: nil)
      @notes = notes
      @spec = spec
      @year = spec.year
      @week = spec.week
      @season = season_id.present? ? Season.find(season_id) : Season.where(year: @year).order(:id).last
      raise "No season found for #{@year}" unless @season

      @episode = episode.presence&.to_i
      @live = live
      @model = model
      @status = status || EpisodeStatus.new(spec: spec)
      @dir = @status.dir
      FileUtils.rm_rf(@dir) if force
      FileUtils.mkdir_p(@dir)
    end

    # Only the source markdown, so it can be read before the script is written.
    def build_sources = write_markdown

    def prepare
      write_markdown
      make_art unless @spec.report_cards?
      write_script
      fact_check
      edit_script
      make_grades_art if @spec.report_cards?
    end

    # Runs the edit even though it has run before: for a note added after reading the script.
    def edit
      raise "Write the script first" unless File.exist?(path("script.checked.txt"))

      FileUtils.rm_f(path("edit.md"))
      edit_script
      refresh_grades_art
    end

    # Everything up to a finished, listenable episode in one go (the Export page's single button). Publishing stays
    # separate: it's the step that goes live.
    def make
      prepare
      produce(redo_audio: @status.audio_stale?)
    end

    def produce(redo_audio: false)
      refresh_grades_art
      clear_audio if redo_audio
      produce_audio
      description_info.description
    end

    def regenerate_art
      return make_grades_art(redraw: true) if @spec.report_cards?

      FileUtils.rm_f(art_path)
      make_art
    end

    # The Game Preview card of every game the episode previews (see GamePreviews::Run). Free: no API calls.
    def game_previews
      GamePreviews::Run.new(spec: @spec, season: @season, log: method(:log)).call
    end

    # Those cards on Discord: attached to the episode's announcement, or a message of their own (GamePreviews::DiscordShare).
    def share_game_previews
      log "Putting the game previews on Discord"
      GamePreviews::DiscordShare.new(spec: @spec).call
    end

    # Returns the feed address. Raises unless the audio has been produced.
    def publish
      raise "Voices haven't been produced yet" unless File.exist?(path("episode.mp3"))

      refresh_grades_art
      log "adding the episode to the feed#{' (dry run)' unless @live}"
      info = description_info
      final = @spec.final_audio_path
      FileUtils.mkdir_p(File.dirname(final))
      FileUtils.cp(path("episode.mp3"), final)
      publisher = Publisher.new(live: @live)
      new_episode = @live && !publisher.published?(@spec.key)
      season = Show.season_for(@year)
      episode = @episode || @status.to_h[:suggested_episode]
      feed = publisher.publish(
        key: @spec.key, title: info.title, description: info.description,
        season: season, episode: episode,
        audio_path: final, art_path: art_path, preview_weeks: (@spec.preview_weeks || [] if @spec.weekly?),
        previewed_game_ids: (previewed_game_ids if @spec.weekly?)
      )
      announce(info.title, season, episode) if new_episode
      PodcastYoutubeJob.perform_later(@spec.key) if @live && YoutubeEpisode.configured?
      feed
    end

    # The terminal flow: prepare, pause for review unless approved, then produce and publish.
    def call(approve: false)
      prepare
      return pause unless approve

      produce
      result = publish
      puts "#{@live ? 'PUBLISHED' : 'DRY RUN (nothing uploaded)'}: #{description_info.title}\n  Feed: #{result}"
      puts(@live ? "Spotify picks it up from the feed on its own." : "Re-run with CONFIRM=1 to publish for real.")
      :done
    end

    private

    # Tells Discord about a first-time publish (not a "publish again" that replaces an episode), with the episode's Game
    # Preview cards attached (more than Discord's 10 go in a follow-up message). A Discord problem never fails the publish.
    def announce(title, season, episode)
      cards = announcement_cards
      message_id = Discord::PodcastEpisodePost.new(title: title, season: season, episode: episode)
                                              .call(files: cards.first(Discord::Webhook::MAX_FILES))
      return unless message_id

      overflow = cards.drop(Discord::Webhook::MAX_FILES).each_slice(Discord::Webhook::MAX_FILES).map do |files|
        Discord::Webhook.new.post("🏈 More game previews", files: files)
      end
      GamePreviews::DiscordShare.remember(@spec, podcast_message_id: message_id, card_message_ids: (cards.any? ? [ message_id, *overflow ] : nil))
      PodcastEpisodeLinkJob.perform_later(message_id: message_id, title: title, season: season, episode: episode) if Spotify::Episodes.configured?
    rescue StandardError => e
      log "Discord post failed: #{e.message}"
    end

    # The cards for the games this episode previews, drawn now if they haven't been yet. None for a recap-only
    # episode, and none (rather than no announcement) if drawing them fails.
    def announcement_cards
      return [] unless preview? && Discord::Webhook.configured?

      GamePreviews::Run.new(spec: @spec, season: @season, log: method(:log)).call if GamePreviews::Run.paths(@spec).empty?
      GamePreviews::Run.paths(@spec)
    rescue StandardError => e
      log "Game previews skipped: #{e.message}"
      []
    end

    def path(name) = File.join(@dir, name)

    def log(message)
      $stderr.puts("[weekly] #{message}")
      @status.progress!(message)
    end

    def preview? = @spec.weekly? && File.exist?(path("preview.md"))

    # An episode with nothing new to preview but a scoreboard of the hosts' bets (see PreviewWeek).
    def scoreboard? = @spec.weekly? && File.exist?(path("scoreboard.md"))

    def art_path = @spec.art_path

    # The ids of the games this episode's preview covered (none for a recap-only or scoreboard-only episode).
    def previewed_game_ids
      file = path("previewed_game_ids.json")
      File.exist?(file) ? JSON.parse(File.read(file)) : []
    end

    def description_info
      EpisodeInfo.new(script_path: path("script.checked.txt"), spec: @spec, recap_only: @spec.weekly? && !preview?, model: @model)
    end

    # ---- prepare ---------------------------------------------------------------------

    def write_markdown
      write_history
      return write_show_markdown unless @spec.weekly?

      unless @spec.opener? || File.exist?(path("recap.md"))
        log "Building the Week #{@week} recap from the app's data"
        data = SeasonWeeksSerializer.new(@season, [ @week ]).as_json
        File.write(path("recap.md"), SeasonWeeksMarkdownPresenter.new(data).to_markdown)
      end
      return if File.exist?(path("preview.md")) || File.exist?(path("scoreboard.md")) || File.exist?(path("no_preview"))

      check_next_cfp_round
      return write_final_scoreboard if @spec.championship?
      return write_scoreboard if @spec.scoreboard_only?

      if @spec.preview_week.nil?
        raise "No coached team plays after Week #{@week}: there is nothing to preview" if @spec.opener?

        log "None of our coached teams plays again: this will be a recap-only episode"
        return FileUtils.touch(path("no_preview"))
      end

      log "Building the #{@spec.preview_label} preview (this locks those games' lines and picks, as the old export did)"
      data = merged_preview_data
      if data[:games].present?
        File.write(path("preview.md"), BigGameBreakdownMarkdownPresenter.new(data).to_markdown)
        write_proving(data) if @spec.opener?
      else
        raise "No coached team plays in #{@spec.preview_label}: there is nothing to preview" if @spec.opener?

        log "No coached team plays in #{@spec.preview_label}: this will be a recap-only episode"
        FileUtils.touch(path("no_preview"))
      end
    end

    # Once a CFP round is fully played, the next one has to be on the schedule before the episode is made, or the
    # preview half silently drops it (the 2028 semifinal recap aired with no title-game preview because the game
    # hadn't been synced yet). Nothing is previewed or locked until it is.
    def check_next_cfp_round
      record = @season.weeks.find_by(number: @week)
      return unless record&.post_season

      # Results through the recapped week only, so an older week's episode isn't judged by later rounds.
      bracket = CfpBracket.new(@season, before_week: @week + 1)
      return unless bracket.available? && bracket.alive_ids.size > 1

      latest = CfpBracket::ROUNDS.reverse.find { |round| bracket.games_in(round).any? { |game| game.week_id == record.id } }
      return unless latest && bracket.games_in(latest).all? { |game| bracket.winner_of(game) }

      upcoming = CfpBracket::ROUNDS[CfpBracket::ROUNDS.index(latest) + 1]
      return if upcoming.nil? || bracket.games_in(upcoming).any?

      raise "The CFP #{bracket.round_name(upcoming)} isn't on the schedule yet, so it can't be previewed. Sync the " \
            "results from Dynasty Rewired (it adds the scheduled games), then make the episode again."
    end

    # The opener's "Something to Prove" fact sheet: last season's losses and rankings for the coached teams on the card.
    def write_proving(data)
      return if File.exist?(path("proving.md"))

      coached = data[:games].flat_map { |game| [ game[:away], game[:home] ] }.select { |team| team[:user_coached] }
      markdown = SomethingToProveMarkdownPresenter.new(SomethingToProveSerializer.new(@season, coached.map { |team| team[:college][:id] }).as_json).to_markdown
      File.write(path("proving.md"), markdown) if markdown.present?
    end

    # The league's earlier seasons as background for the hosts (see DynastyHistorySerializer). A weekly episode only gets
    # seasons before this one; an offseason show also gets this season once its national title game has been played.
    def write_history
      return if File.exist?(path("history.md"))

      include_current = !@spec.weekly? && EpisodeSpec.champion_of(@season.weeks.find_by(number: 19)).present?
      write_chronicles(include_current)
      markdown = DynastyHistoryMarkdownPresenter.new(DynastyHistorySerializer.new(@season, include_current: include_current).as_json).to_markdown
      log "Building the league history (#{markdown.empty? ? 'no earlier seasons yet' : "through #{include_current ? @year : @year - 1}"})"
      File.write(path("history.md"), markdown)
    end

    # Each finished season in the history gets its chronicle written the first time an episode needs it. A failure only
    # costs that season its storylines (the facts still go in), so it never blocks the episode.
    def write_chronicles(include_current)
      seasons = DynastyHistorySerializer.new(@season, include_current: include_current).seasons
      seasons.select { |season| season.chronicle.blank? && EpisodeSpec.champion_of(season.weeks.find_by(number: 19)).present? }.each do |season|
        log "Writing the #{season.year} season chronicle"
        SeasonChronicle::Writer.new(season, model: @model).call
      rescue StandardError => e
        log "Couldn't write the #{season.year} chronicle (#{e.message}); continuing without it"
      end
    end

    def history_path = (path("history.md") if File.size?(path("history.md")))

    # Everything still to be played was already previewed in an earlier episode, so this one has no preview. It keeps
    # the scoreboard of the hosts' bets on the week just recapped, read (never locked) from the next week's preview data.
    def write_scoreboard
      log "Everything left to play was already previewed: this episode recaps the week and grades the hosts' bets"
      data = BigGameBreakdownSerializer.new(@season, @spec.scoreboard_week, lock: false).as_json
      markdown = BigGameBreakdownMarkdownPresenter.new(data).scoreboard_markdown
      return FileUtils.touch(path("no_preview")) if markdown.blank?

      File.write(path("scoreboard.md"), markdown)
    end

    # The national championship episode: there's no next week whose preview would grade the title-game bets, so they
    # and the hosts' final season records are read straight from the scorecard.
    def write_final_scoreboard
      scorecard = BigGameBreakdown::Scorecard.new(@season)
      data = { week: { number: @week + 1 },
               pick_ledger: { season_record: scorecard.record(through_week_number: @week), last_week_number: @week,
                              last_week: scorecard.week_results(@week), label: "the national championship game's" } }
      markdown = BigGameBreakdownMarkdownPresenter.new(data).scoreboard_markdown
      return FileUtils.touch(path("no_preview")) if markdown.blank?

      log "Grading the hosts' national championship bets"
      File.write(path("scoreboard.md"), markdown)
    end

    # One Big Game Breakdown document for everything previewed. Usually that's a single week; for the postseason it is
    # every bowl week with one of our games, concatenated in the order they're played (the first week supplies the
    # scoreboard of last week's bets and the show header). allow_played_picks: the preview is written as if the games
    # hadn't happened yet, even if they already have.
    def merged_preview_data
      datas = @spec.preview_weeks.map do |number|
        BigGameBreakdownSerializer.new(@season, number, lock: true, allow_played_picks: true,
                                                        exclude_game_ids: @spec.previewed_game_ids).as_json
      end
      # What this episode previews, remembered with the episode when it is published so later ones skip these games.
      File.write(path("previewed_game_ids.json"), JSON.generate(datas.flat_map { |data| data[:games].pluck(:id) }))
      return datas.first if datas.size == 1

      also_on = datas.flat_map { |data| data[:also_on] }.uniq.first(BigGameBreakdownSerializer::ALSO_ON_LIMIT)
      datas.first.merge(games: datas.flat_map { |data| data[:games] }, also_on: also_on)
    end

    # The season-long shows: one document from the app's own serializer and presenter, the same as the old export.
    def write_show_markdown
      return if File.exist?(path("recap.md"))

      # A show that needs hand-uploaded data (the report cards' conference team stats) says so instead of quietly
      # using whatever was uploaded last.
      missing = show_serializer.missing_inputs_message if show_serializer.respond_to?(:missing_inputs_message)
      raise missing if missing

      log "Building the #{@spec.title} source from the app's data"
      File.write(path("recap.md"), @spec.show[:presenter].constantize.new(show_data).to_markdown)
    end

    # The season-long show's serializer hash: the source of both its markdown and its cover.
    def show_data
      @show_data ||= show_serializer.as_json
    end

    def show_serializer
      @show_serializer ||= begin
        serializer = @spec.show[:serializer].constantize
        @spec.per_week? ? serializer.new(@season, @week) : serializer.new(@season)
      end
    end

    def make_art
      return if File.exist?(art_path)

      unless @spec.weekly?
        log "Rendering the cover art"
        return ShowCover.new(spec: @spec, data: show_data, out_path: art_path).call
      end

      if @spec.championship?
        log "Rendering the national champions cover"
        return ChampionshipCover.new(champion: @spec.champion, year: @year, out_path: art_path).call
      end

      unless preview?
        FileUtils.cp(Cover::LOGO, art_path) # recap-only: the show logo
        return
      end

      log "Rendering the cover art"
      PreviewCover.new(game_ids: previewed_game_ids, out_path: art_path, opener: @spec.opener?, year: @year,
                       recap_label: @spec.recap_label, preview_label: @spec.preview_label.presence || "Week #{@spec.preview_week}").call
    end

    # The report card shows' cover is the grades the hosts give, so it's drawn from the reviewed script, after everything
    # else, and drawn again whenever the script has changed since (even if "keep cover" left an old one there).
    def make_grades_art(redraw: false)
      raise "Write the script first: this cover shows the hosts' grades" unless File.exist?(path("script.checked.txt"))
      return if !redraw && File.exist?(art_path) && host_grades.current?

      log "Reading the hosts' grades from the script"
      FileUtils.rm_f(art_path) # so a failed render is drawn again on the next run
      grades = host_grades.call
      missing = grades.flat_map { |team, given| given.select { |_host, grade| grade.nil? }.keys.map { |host| "#{host.capitalize} on #{team}" } }
      Rails.logger.warn("[podcast] No grade in the script from #{missing.join(', ')}") if missing.any?
      log "Rendering the cover art"
      GradesCover.new(spec: @spec, data: show_data, grades: grades, recap_path: path("recap.md"), out_path: art_path).call
    end

    # After a hand edit. Episodes made before the grades cover have no saved grades and keep the art they went out with.
    def refresh_grades_art
      make_grades_art if @spec.report_cards? && File.exist?(path(HostGrades::FILE))
    end

    def host_grades
      HostGrades.new(dir: @dir, teams: show_data[:teams].map { |row| row.dig(:college, :name) }, model: @model)
    end

    def write_script
      return if File.exist?(path("script.txt"))

      log "Writing the script (about 5 minutes)"
      writer = if @spec.weekly?
        ScriptWriter.new(markdown_path: (path("recap.md") unless @spec.opener?), opener: @spec.opener?, proving_path: (path("proving.md") if @spec.opener? && File.exist?(path("proving.md"))),
                         preview_markdown_path: (path("preview.md") if preview?) || (path("scoreboard.md") if scoreboard?),
                         history_path: history_path,
                         scoreboard_only: scoreboard?, postseason_recap: @spec.recap_postseason, conference_championship_recap: @spec.recap_conference_championship, postseason_preview: @spec.preview_postseason,
                         championship: @spec.championship?,
                         year: @year, week_number: @week, recap_label: @spec.recap_label,
                         preview_label: @spec.preview_label, model: @model)
      else
        ShowScriptWriter.new(markdown_path: path("recap.md"), spec: @spec, history_path: history_path, model: @model)
      end
      turns = writer.call
      File.write(path("script.txt"), ScriptWriter.to_text(turns))
    end

    def fact_check
      return if File.exist?(path("script.checked.txt"))

      log "Fact-checking the script (about 6 minutes)"
      turns = File.readlines(path("script.txt"), chomp: true).filter_map do |line|
        match = /\A(ARLIS|TY):\s*(.+)\z/.match(line)
        { speaker: match[1], text: match[2] } if match
      end
      checker = FactChecker.new(turns: turns, source_paths: source_paths, model: @model)
      fixed, corrected = checker.call
      File.write(path("factcheck.md"), FactChecker.report(fixed, turns, checker.needs_review, checker.rejected))
      File.write(path("factcheck.json"), JSON.generate(fixed: fixed.size, needs_review: checker.needs_review.size,
                                                      rejected: checker.rejected.size,
                                                      issues: FactChecker.issues_json(fixed, turns, checker.needs_review, checker.rejected)))
      File.write(path("script.checked.txt"), ScriptWriter.to_text(corrected))
    end

    def source_paths
      [ (path("recap.md") unless @spec.opener?), (path("preview.md") if preview?), (path("proving.md") if File.exist?(path("proving.md"))), (path("scoreboard.md") if scoreboard?), history_path ].compact
    end

    # The last read before voicing. edit.md marks it done; a failure raises, so "make" stops before spending voice
    # credits and the script is left as the fact-check wrote it. New notes run it again.
    def edit_script
      save_notes
      return if File.exist?(path("edit.md")) || !ScriptEditor.enabled?

      log "Claude Code is checking the script (a few minutes)"
      script = path("script.checked.txt")
      result = ScriptEditor.new(script_path: script, source_paths: source_paths, notes: saved_notes).call
      FileUtils.cp(script, path("script.before-edit.txt"))
      File.write(script, "#{result.lines.join("\n")}\n")
      File.write(path("edit.md"), "#{result.report}\n")
      FileUtils.rm_f(path("script.checked.description.txt"))
    end

    def save_notes
      return if @notes.nil? || @notes.strip == saved_notes.to_s

      File.write(path("notes.txt"), @notes.strip)
      FileUtils.rm_f(path("edit.md"))
    end

    def saved_notes = (File.read(path("notes.txt")).strip if File.exist?(path("notes.txt")))

    def pause
      words = File.read(path("script.checked.txt")).split.size
      puts <<~TEXT

        Paused for your review. Nothing has been voiced or published.
          Script (#{words} words, ~#{(words / 189.0).round} min): #{path('script.checked.txt')}
          Fact-check report: #{path('factcheck.md')}
        Read the "Needs your call" section, edit script.checked.txt if you want, then continue with:
          APPROVE=1 bin/rails "podcast:episode_run[#{@year},#{@spec.slug}]"
        (add CONFIRM=1 to actually publish; without it the run ends with a dry-run feed preview)
      TEXT
      :paused
    end

    # ---- produce ---------------------------------------------------------------------

    def produce_audio
      return if File.exist?(path("episode.mp3"))

      log "Voicing and mixing the episode (about 10 minutes)"
      EpisodeProducer.new(script_path: path("script.checked.txt"), out_dir: @dir, name: "episode").call
      Dir[path("episode_chunk*.wav")].each { |chunk| FileUtils.rm_f(chunk) }
    end

    # After the script was edited: the old voices, mix and description no longer match it.
    def clear_audio
      FileUtils.rm_f(Dir[path("episode*.wav"), path("episode.mp3"), path("script.checked.description.txt")])
    end
  end
end
