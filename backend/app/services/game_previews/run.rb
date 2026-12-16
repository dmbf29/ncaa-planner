# Renders a Game Preview card (GamePreviews::Card) for every game a weekly episode previews, into
# pod/episodes/<year>_week-N/game_previews/, with game_previews.json listing them in the pod's running order. The
# Export page makes them (PodcastEpisodeJob step "game_previews"), and publishing makes them on its own when they're
# missing, so they can go out with the Discord announcement (see GamePreviews::DiscordShare).
#
# The games are the ones the episode's preview covers (previewed_game_ids.json, written when its sources are built);
# before that, the games its preview weeks would cover, less those an earlier episode already previewed. Rendering
# replaces the whole folder, so a re-run after a roster or stats fix never leaves a stale card behind.
module GamePreviews
  class Run
    MANIFEST = "game_previews.json"

    def self.dir(spec) = File.join(spec.dir, "game_previews")

    # [{ "game_id", "file", "title", "week_number" }, ...] of the cards on disk, or [] before any are made.
    def self.list(spec)
      path = File.join(dir(spec), MANIFEST)
      File.exist?(path) ? JSON.parse(File.read(path)) : []
    end

    def self.paths(spec) = list(spec).map { |entry| File.join(dir(spec), entry["file"]) }.select { |path| File.exist?(path) }

    def initialize(spec:, season:, log: ->(_message) { })
      @spec = spec
      @season = season
      @log = log
    end

    def call
      raise "Only the weekly episode has game previews" unless @spec.weekly?
      raise "#{@spec.recap_label} previews no games" if Array(@spec.preview_weeks).empty?

      dir = self.class.dir(@spec)
      FileUtils.rm_rf(dir)
      FileUtils.mkdir_p(dir)
      entries = Array(@spec.preview_weeks).flat_map { |week_number| render_week(week_number, dir) }
      raise "No games to preview in #{@spec.preview_label}" if entries.empty?

      File.write(File.join(dir, MANIFEST), JSON.pretty_generate(entries))
      entries
    end

    private

    def render_week(week_number, dir)
      report = Report.new(@season, week_number)
      ids = report.game_ids.select { |id| wanted?(id) }
      ids.each_with_index.map do |id, index|
        data = report.for_game(id)
        title = "#{data[:away][:name]} #{data[:neutral] ? 'vs' : 'at'} #{data[:home][:name]}"
        @log.call("Drawing game preview #{index + 1} of #{ids.size}: #{title}")
        file = format("week_%<w>02d_game_%<id>d.png", w: week_number, id: id)
        Card.new(report: data, out_path: File.join(dir, file)).call
        FileUtils.rm_f(File.join(dir, file.sub(/\.png\z/, "_cover.html"))) unless ENV["KEEP_CARD_HTML"]
        { game_id: id, file: file, title: title, week_number: week_number }
      end
    end

    def wanted?(game_id)
      previewed = previewed_game_ids
      previewed ? previewed.include?(game_id) : !@spec.previewed_game_ids.include?(game_id)
    end

    # The episode's own list once its sources are built (nil before).
    def previewed_game_ids
      return @previewed if defined?(@previewed)

      path = File.join(@spec.dir, "previewed_game_ids.json")
      @previewed = File.exist?(path) ? JSON.parse(File.read(path)) : nil
    end
  end
end
