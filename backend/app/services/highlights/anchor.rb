require "digest"

module Highlights
  # The Highlights Show's studio anchor, on this Mac only: an invented man at a desk (PICTURE, one still) lip-synced to his
  # own lines by tools/talkinghead/anchor.py (free, about a minute for his open and sign-off), with the game's graphic on
  # the studio screen beside him. Classic falls back to its graphics cards when he isn't available or fails.
  #
  # PICTURE must stay an invented person, front-facing with his mouth closed. A new picture with the screen somewhere
  # else needs new SCREEN_CORNERS.
  class Anchor
    PICTURE = Rails.root.join("..", "pod", "art", "hosts", "anchor.png").expand_path
    PYTHON = Rails.root.join("tools", "talkinghead", "venv", "bin", "python")
    SCRIPT = Rails.root.join("tools", "talkinghead", "anchor.py")
    TIMEOUT = 15 * 60 # seconds; a normal game takes one or two minutes
    # Top left, top right, bottom right, bottom left of the studio screen, as fractions of the picture.
    SCREEN_CORNERS = [ [ 0.2201, 0.1180 ], [ 0.4025, 0.1297 ], [ 0.4025, 0.6918 ], [ 0.2201, 0.7014 ] ].freeze
    SCREEN_SIZE = [ 608, 1086 ].freeze
    # A touch softer than the render, like standard-definition TV: takes the computer-made edge off his mouth.
    LOOK = "scale=960:540:flags=bilinear,format=yuv444p,gblur=sigma=1.4:sigmaV=0.4:planes=6," \
           "eq=contrast=0.97:brightness=0.01:saturation=1.08,noise=c0s=5:c0f=t".freeze
    VOICE_DELAY = 0.06 # his mouth runs a frame or two behind the sound

    # voice: his line; video, overlay: what's made for it
    Shot = Struct.new(:voice, :screen, :video, :overlay)

    # HIGHLIGHTS_ANCHOR=0 turns him off.
    def self.available?
      ENV["HIGHLIGHTS_ANCHOR"] != "0" && PICTURE.exist? && File.executable?(PYTHON)
    end

    def initialize(dir)
      @dir = dir.join("anchor")
      FileUtils.mkdir_p(@dir)
    end

    # lines: { "open" => [ voice wav (with its silence), screen png ], ... }. Returns { "open" => Shot, ... }. A shot is
    # kept until its voice or the picture changes.
    def shots(lines)
      picture = Digest::MD5.file(PICTURE).hexdigest
      made = lines.to_h do |name, (voice, screen)|
        key = Digest::MD5.hexdigest(picture + Digest::MD5.file(voice).hexdigest)[0, 10]
        [ name, Shot.new(voice, screen, @dir.join("#{name}-#{key}.mp4"), @dir.join("#{name}-screen.png")) ]
      end
      jobs = @dir.join("jobs.json")
      jobs.write(JSON.generate(picture: PICTURE.to_s, corners: SCREEN_CORNERS, shots: made.values.map do |shot|
        { audio: shot.voice.to_s, video: shot.video.to_s, screen: shot.screen.to_s, overlay: shot.overlay.to_s }
      end))
      render(jobs)
      made.each_value { |shot| raise "no video for #{shot.voice}" unless shot.video.exist? && shot.overlay.exist? }
      made
    end

    private

    def render(jobs)
      log = @dir.join("anchor.log")
      pid = Process.spawn(PYTHON.to_s, SCRIPT.to_s, jobs.to_s, out: log.to_s, err: [ :child, :out ], pgroup: true)
      status = wait(pid)
      raise "the anchor render #{status ? "failed (#{status})" : "took over #{TIMEOUT / 60} minutes"}: #{log.read.lines.last(5).join.strip}" unless status&.success?
    end

    # The finished process's status, or nil after killing one that ran past TIMEOUT.
    def wait(pid)
      deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + TIMEOUT
      until Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
        _, status = Process.wait2(pid, Process::WNOHANG)
        return status if status

        sleep 0.5
      end
      Process.kill("KILL", -pid)
      Process.wait(pid)
      nil
    end
  end
end
