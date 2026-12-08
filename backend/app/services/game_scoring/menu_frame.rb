module GameScoring
  # Local-only: whether a frame of a stream recording shows the game's menus (play call, stats comparison, kicker range)
  # instead of the field. Every one of those screens has dark gray panels across the lower part of the frame: the play
  # cards (BANDS.first) and the strip under them (BANDS.last). The score is the share of dark gray pixels in each band,
  # added up. Checked on 105 clip ends from three 2029 games: menus score 0.99-1.79, field shots at most 0.79 (Marshall's
  # black end zone and dark crowd; most fields stay under 0.3).
  module MenuFrame
    WIDTH = 64
    HEIGHT = 36
    BANDS = [ 0.58..0.80, 0.82..0.90 ].freeze
    THRESHOLD = 0.9

    def self.menu?(video, at)
      seek, trim = Recordings.exact_seek(at)
      raw = IO.popen([ "ffmpeg", "-v", "error", *seek, "-i", video.to_s, *trim, "-frames:v", "1",
                       "-vf", "scale=#{WIDTH}:#{HEIGHT}", "-f", "rawvideo", "-pix_fmt", "rgb24", "-" ], "rb", &:read)
      return false if raw.bytesize < WIDTH * HEIGHT * 3

      BANDS.sum { |band| dark_share(raw, band) } > THRESHOLD
    end

    def self.dark_share(raw, band)
      rows = (HEIGHT * band.begin).to_i...(HEIGHT * band.end).to_i
      pixels = rows.flat_map { |y| (0...WIDTH).map { |x| raw.byteslice((y * WIDTH + x) * 3, 3).bytes } }
      pixels.count { |rgb| rgb.max < 70 && rgb.max - rgb.min < 18 }.fdiv(pixels.size)
    end
  end
end
