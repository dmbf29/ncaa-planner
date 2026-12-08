module GameScoring
  # Local-only: whether a frame of a stream recording shows the game's menus (play call, stats comparison, kicker range)
  # instead of the field. Every one of those screens has a dark gray panel of play cards across the lower part of the
  # frame; the field, crowd and replays there are green, colored or lit. Checked on 39 clip ends from two 2029 games:
  # menus fill 43-79% of the band with dark gray, field shots at most 26%.
  module MenuFrame
    WIDTH = 64
    HEIGHT = 36
    BAND = (0.58..0.80)
    THRESHOLD = 0.35

    def self.menu?(video, at)
      raw = IO.popen([ "ffmpeg", "-v", "error", "-ss", at.round(3).to_s, "-i", video.to_s, "-frames:v", "1",
                       "-vf", "scale=#{WIDTH}:#{HEIGHT}", "-f", "rawvideo", "-pix_fmt", "rgb24", "-" ], "rb", &:read)
      return false if raw.bytesize < WIDTH * HEIGHT * 3

      rows = (HEIGHT * BAND.begin).to_i...(HEIGHT * BAND.end).to_i
      pixels = rows.flat_map { |y| (0...WIDTH).map { |x| raw.byteslice((y * WIDTH + x) * 3, 3).bytes } }
      dark = pixels.count { |rgb| rgb.max < 70 && rgb.max - rgb.min < 18 }
      dark.fdiv(pixels.size) > THRESHOLD
    end
  end
end
