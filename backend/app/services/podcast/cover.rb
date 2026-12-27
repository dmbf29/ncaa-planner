require "erb"
require "open3"

# Episode cover art laid out from HTML templates and screenshotted with headless Chrome, instead of having an image
# model draw it. Every word and number comes from the app's own data, so nothing can be misspelled or invented, and
# every episode looks like part of one broadcast graphics package.
#
# cover_layout.html.erb is the shared frame (background, show badge, headline, footer); each subclass renders its own
# body template into it:
#   PreviewCover       weekly recap + preview: one panel per previewed game, with lines and both hosts' picks
#   ShowCover          season-long shows (win totals, signing day, ...): one panel per coached team
#   GradesCover        the report card shows: the letter grade each host gave each coached team
#   ChampionshipCover  the national champion
#
# Assets, all optional except the show logo:
#   Show::COVER_SOURCE                    show logo (the header badge and the blurred background glow)
#   pod/art/hosts/<host>.png              host headshots (arlis.png, ty.png); an initial is shown without one
#   College#logo                          team logos (cached locally in tmp/cover_logos); the abbreviation is shown without one
#   config/team_colors.yml                each team's tile colors
#
# Each render also writes <cover>_cover.html next to the PNG, to open in a browser when tweaking the design.
module Podcast
  class Cover
    SIZE = 1536 # Spotify/Apple want square art of at least 1400px
    LAYOUT = File.expand_path("cover_layout.html.erb", __dir__)
    CHROME = ENV.fetch("CHROME_PATH", "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome")
    LOGO = Show::COVER_SOURCE
    HOSTS_DIR = File.join(Show::ART_DIR, "hosts")
    LOGO_CACHE = Rails.root.join("tmp/cover_logos")
    FALLBACK_COLORS = { "primary" => "#1B2A4A", "secondary" => "#FFFFFF" }.freeze

    def self.team_colors
      @team_colors ||= YAML.load_file(Rails.root.join("config/team_colors.yml"))
    end

    def initialize(out_path:)
      @out_path = out_path
    end

    def call
      html_path = @out_path.sub(/\.png\z/, "_cover.html")
      File.write(html_path, html)
      screenshot(html_path)
      @out_path
    end

    def html
      body = ERB.new(File.read(self.class::TEMPLATE), trim_mode: "-").result(binding)
      ERB.new(File.read(LAYOUT), trim_mode: "-").result(binding)
    end

    private

    # Subclasses give the header text.
    def eyebrow = nil
    def headline = raise(NotImplementedError)
    def subhead = nil

    def team(college)
      colors = self.class.team_colors.fetch(college.name, FALLBACK_COLORS)
      logo = logo_file(college)
      {
        name: short_name(college).upcase,
        full_name: college.name.upcase,
        abbrev: college.abbrev.to_s.upcase,
        primary: colors["primary"],
        secondary: colors["secondary"],
        ink: contrast(colors["primary"], colors["secondary"]) >= 3 ? colors["secondary"] : "#FFFFFF",
        logo: logo && file_url(logo),
        outline: blends_in?(colors["primary"], logo)
      }
    end

    # The college's attached logo as a local PNG (Chrome renders from local files), or nil if it has none. Cached by
    # the blob's checksum, so a replaced logo is fetched again.
    def logo_file(college)
      blob = college.logo.attached? && college.logo.blob
      return nil unless blob

      path = LOGO_CACHE.join("#{college.id}-#{blob.checksum.delete('/+=')}.png").to_s
      unless File.exist?(path)
        FileUtils.mkdir_p(LOGO_CACHE)
        source = LOGO_CACHE.join("#{college.id}-source#{File.extname(blob.filename.to_s)}").to_s
        File.binwrite(source, blob.download)
        _out, err, status = Open3.capture3("magick", source, "-trim", "+repage", "-filter", "Lanczos", "-resize", "400x400", path)
        FileUtils.rm_f(source)
        raise "Couldn't convert #{college.name}'s logo: #{err}" unless status.success?
      end
      path
    end

    # True when a logo would disappear on its team's own color (ULM's maroon logo on maroon). The card keeps the team
    # color and the logo gets a white outline instead, like a sticker on a TV graphic. Judged from the logo's average color.
    def blends_in?(primary, logo_path)
      return false unless logo_path

      average = logo_average(logo_path)
      average.present? && contrast(primary, average) < 1.8
    end

    # The average color of a logo's visible pixels ("#RRGGBB"), or nil if ImageMagick can't read it.
    def logo_average(path)
      (@logo_averages ||= {})[path] ||= begin
        premultiplied, = Open3.capture2("magick", path, "-resize", "64x64", "-background", "black", "-alpha", "remove",
                                        "-format", "%[fx:mean.r] %[fx:mean.g] %[fx:mean.b]", "info:")
        alpha, = Open3.capture2("magick", path, "-resize", "64x64", "-alpha", "extract", "-format", "%[fx:mean]", "info:")
        coverage = alpha.to_f
        if coverage.positive? && premultiplied.split.size == 3
          "#" + premultiplied.split.map { |value| format("%02X", (value.to_f / coverage * 255).clamp(0, 255).round) }.join
        end
      end
    end

    # Long names ("Florida International") use the game's own short form so a title fits on one line.
    def short_name(college)
      college.name.length > 14 ? (college.alternate_name.presence || college.abbrev) : college.name
    end

    # WCAG contrast ratio between two "#RRGGBB" colors: the abbreviation uses the team's second color only when it
    # reads clearly on the tile (Liberty's red on navy doesn't), otherwise white.
    def contrast(a, b)
      la, lb = [ a, b ].map { |hex| luminance(hex) }.sort.reverse
      (la + 0.05) / (lb + 0.05)
    end

    def luminance(hex)
      r, g, b = hex.delete("#").scan(/../).map { |c| c.to_i(16) / 255.0 }.map { |c| c <= 0.03928 ? c / 12.92 : ((c + 0.055) / 1.055)**2.4 }
      0.2126 * r + 0.7152 * g + 0.0722 * b
    end

    def format_line(number) = number.to_f.to_s.sub(/\.0\z/, "")

    def file_url(path) = "file://#{ERB::Util.url_encode(path).gsub('%2F', '/')}"

    def logo_url = file_url(LOGO)

    def h(text) = ERB::Util.h(text)

    # "width,height" of the screenshot; covers are square, other graphics (GamePreviews::Card) aren't.
    def window_size = "#{SIZE},#{SIZE}"

    def screenshot(html_path)
      _out, err, status = Open3.capture3(CHROME, "--headless=new", "--disable-gpu", "--hide-scrollbars",
                                         "--force-device-scale-factor=1", "--allow-file-access-from-files",
                                         "--window-size=#{window_size}", "--virtual-time-budget=3000",
                                         "--screenshot=#{@out_path}", "file://#{html_path}")
      raise "Chrome failed to render the cover: #{err}" unless status.success? && File.exist?(@out_path)
    end
  end
end
