require "open3"

module Highlights
  # Local-only: a game's highlights redone as a late-'90s/early-2000s TV highlight segment. The studio anchor opens the
  # show at his desk (Highlights::Anchor), then come the same clips Highlights::Builder cuts (untouched) with his
  # voice-over, a final scoreboard card with each team's leaders and a scrolling ticker of the week's scores under his
  # recap, and a quick cut back to him for the sign-off. Without the studio anchor (not set up, or his render failed) an
  # intro card with both teams opens the show instead and it ends on the scoreboard. That intro card is always the
  # YouTube thumbnail.
  #
  # The anchor is an original character in that style (no real broadcaster's voice or catchphrases): Gemini voice
  # Umbriel, script by the default RubyLLM model from the play log's clip labels, the drive chart and the box score.
  # Players are named only where the stats leave no doubt (a team's only kicker on a field goal, the one player whose
  # longest run or catch matches a play's yards).
  #
  # Everything is cached in WORK_DIR/game-<id> (script.json, voice/*.wav, the cards, the cut clips), so a re-render
  # after a tweak doesn't pay for the script or the voice again; delete a file to redo that step.
  class Classic
    WORK_DIR = Rails.root.join("tmp", "classic")
    WIDTH = 1280
    HEIGHT = 720
    FPS = "30000/1001"
    TICKER_HEIGHT = 44
    TICKER_LABEL_WIDTH = 150
    TICKER_SPEED = 150 # px per second
    MAX_TEMPO = 1.25 # a line a little too long for its clip is sped up, never more than this
    LINE_DELAY = 0.3 # earliest the anchor starts in a clip (seconds)
    # Stuart Scott's lines the writer may borrow (sparingly) for the moments they fit.
    SIGNATURE_LINES = [
      [ "Boo-yah!", "a spectacular play" ],
      [ "As cool as the other side of the pillow.", "a player staying composed under pressure, a clutch kick" ],
      [ "He must be the bus driver, 'cause he was takin' him to school!", "a player embarrassing a defender" ],
      [ "Just call him butter, 'cause he's on a roll.", "a player named in several clips, on a hot streak" ],
      [ "You ain't gotta go home, but you gotta get the heck up outta here.", "a big stop or stuff at the line" ],
      [ "Holla at a playa when you see him in the street!", "giving a player recognition" ],
      [ "He must be jelly, 'cause jam don't shake like that!", "a nasty juke or cut" ],
      [ "Can I get a witness from the congregation?", "right after an incredible play" ],
      [ "And the Lord said you got to rise up!", "a leaping catch or play" ],
      [ "He treats him like a dog. Sit. Stay.", "leaving a defender helpless" ],
      [ "See... what had happened was...", "a team's embarrassing mistake (a stop on 4th down, a turnover)" ],
      [ "Like gravy on a biscuit, it's all good!", "everything going right for a team" ],
      [ "Everybody better recognize!", "a player or team making a statement" ],
      [ "It's your world, kid! The rest of us are just paying rent.", "a player making a spectacular play" ],
      [ "Breaks off something proper!", "a big run" ],
      [ "Call him carwash, 'cause he's automatic!", "a reliable kicker or quarterback" ],
      [ "Doing it, doing it, doing it well.", "a player having a big day" ],
      [ "Make all the kinfolk proud!", "a big touchdown" ],
      [ "Got to drop some knowledge.", "introducing an impressive stat that's given in the facts" ]
    ].freeze
    # Lines in his cadence for the writer to get the feel from; they're checked so none is copied into a script.
    CADENCE_EXAMPLES = [
      "Second and long, nobody home in the secondary... and he don't need an invitation. Gone! Cash money!",
      "Smooth. Like Sunday morning. Twenty-two yards and he didn't even untuck his jersey.",
      "Fourth and one. You know it, I know it, the guy selling hot dogs knows it. Doesn't matter. Moving the chains.",
      "The defense had him wrapped up like a Christmas present... and he still found the exit. Nasty!",
      "Oh, that's a grown-man play right there. Somebody tell the Rebels they can sit down now.",
      "Kicker trots out, cool as you like, forty-four yards... and that's money. Ching!",
      "Stuffed! Shut the door, lock it, throw away the key.",
      "Eagles going to the house — and they're not knocking, they're kicking the door in!"
    ].freeze
    # Words of a signature line that mustn't appear without the rest of it.
    SIGNATURE_FRAGMENTS = [
      [ "butter", "call him butter" ], [ "biscuit", "gravy on a biscuit" ], [ "bus driver", "must be the bus driver" ],
      [ "carwash", "call him carwash" ], [ "jelly", "must be jelly" ], [ "pillow", "other side of the pillow" ]
    ].freeze
    DECIDING_LEAD = 4.0 # extra seconds before the deciding play's snap, for its setup
    SETUP_AFTER = 6.0 # a clip whose play is over this many seconds in gets a scene-setter before the snap
    PAYOFF_AFTER_WHISTLE = 0.8 # a line ends this long after the clip's last play is over
    MUSIC = Rails.root.join("..", "pod", "raw_audio", "podcast_intro_outro.mp3").expand_path
    # The anchor's voice: the user's own, cloned locally by Chatterbox from REFERENCE (free, ~50 s a line on this Mac's GPU,
    # every take checked with Whisper; tools/chatterbox/voice.py). CLASSIC_VOICE=gemini uses Gemini's Algieba instead.
    CHATTERBOX_PYTHON = Rails.root.join("tools", "chatterbox", "venv", "bin", "python")
    CHATTERBOX = Rails.root.join("tools", "chatterbox", "voice.py")
    REFERENCE = Rails.root.join("..", "pod", "voice.mp3").expand_path
    ENGINE = ENV.fetch("CLASSIC_VOICE") { File.executable?(CHATTERBOX_PYTHON) && REFERENCE.exist? ? "chatterbox" : "gemini" }
    VOICE_GAIN = ENGINE == "chatterbox" ? 1.0 : 1.6
    WORDS_PER_SECOND = ENGINE == "chatterbox" ? 2.4 : 3.0 # the cloned voice measured 2.6 words a second, Gemini ~3
    LATE_CALL = 1.0 # seconds a call may land after its ideal moment to leave room for the setup
    # Like a studio highlight show: the anchor over a music bed that never stops, no game audio (some streams carry the
    # game's own commentators). GAME_AUDIO > 0 brings the game sound back under the anchor at that level.
    GAME_AUDIO = 0.0
    STATS_SECONDS = 13 # the least the box score card stays up, long enough to read
    QUARTER_MINUTES = 6 # the dynasty's game setting
    MUSIC_BED = 0.22 # the bed's level between lines; it ducks further while the anchor talks
    VOICE = {
      "ANCHOR" => {
        name: "Anchor", voice: "Algieba",
        style: "A late-night highlight-show anchor in the spirit of Stuart Scott: cool, conversational setups, hip-hop and church cadence, and a big, joyful burst on the payoff — never rushed or shrill."
      }
    }.freeze

    def initialize(game)
      @game = game
      @dir = WORK_DIR.join("game-#{game.id}")
      FileUtils.mkdir_p(@dir.join("voice"))
    end

    def call(output = @dir.join("classic.mp4"))
      prepare_voices
      clips = windows.each_with_index.map { |window, index| clip_segment(window, index) }
      # everything else is made the clips' size: recordings are 720p or 1080p
      @frame_size = video_size(clips.first) if clips.any?
      opening, ending = anchor_segments || card_segments
      join([ *opening, *clips, *ending ], output)
      output
    end

    # Uploads the rendered video to the channel on its own: not attached to the game, not in a playlist, no Discord post.
    # The intro card (both teams) is its thumbnail. Returns the YouTube video id.
    def upload(path = @dir.join("classic.mp4"), privacy: "unlisted")
      raise ArgumentError, "No such file: #{path}" unless File.file?(path)

      week = @game.week
      video = Google::Apis::YoutubeV3::Video.new(
        snippet: Google::Apis::YoutubeV3::VideoSnippet.new(
          title: "#{@game.away_college.name} at #{@game.home_college.name} - #{week.season.year} #{week.name || "Week #{week.number}"} " \
                 "Highlights (Classic Studio Show)",
          description: "The #{week.name || "Week #{week.number}"} highlights as a late-90s studio highlight show.", category_id: "20"),
        status: Google::Apis::YoutubeV3::VideoStatus.new(privacy_status: privacy, self_declared_made_for_kids: false))
      id = youtube.insert_video("snippet,status", video, upload_source: path.to_s, content_type: "video/*").id
      begin
        set_thumbnail(id)
      rescue Google::Apis::ClientError => e
        # custom thumbnails need the channel's feature eligibility (Studio > Settings > Channel > Feature eligibility)
        warn "Uploaded #{id}, but the thumbnail failed: #{e.message}. Thumbnail file: #{@dir.join('thumbnail.jpg')}"
      end
      id
    end

    # The intro card as a YouTube video's thumbnail (YouTube wants 1280x720 under 2 MB; the card is 1280x720).
    def set_thumbnail(video_id)
      card = @dir.join("intro.png").exist? ? @dir.join("intro.png") : render_card("intro")
      thumb = @dir.join("thumbnail.jpg")
      run("ffmpeg", "-nostdin", "-v", "error", "-y", "-i", card.to_s, "-q:v", "2", thumb.to_s)
      youtube.set_thumbnail(video_id, upload_source: thumb.to_s, content_type: "image/jpeg")
    end

    def script
      @script ||= begin
        path = @dir.join("script.json")
        path.write(JSON.pretty_generate(write_script)) unless path.exist?
        JSON.parse(path.read)
      end
    end

    # A fresh script from the writer, checked (names, facts) and rewritten up to twice; not saved.
    # Written by Claude Code on this Mac (the plan, not API credits) like the podcast scripts (Podcast::Llm), or the API
    # with structured output on a server or with PODCAST_LLM=api.
    def write_script
      chat = Podcast::Llm.api? ? RubyLLM.chat.with_schema(script_schema) : Podcast::Llm.chat
      reply = parse(chat.ask(script_prompt + json_format).content)
      problems = name_problems(reply) + fact_problems(reply)
      2.times do
        break if problems.empty?

        warn "Rewriting: #{problems.join('; ')}"
        reply = parse(chat.ask("Fix these lines (keep every other line as it is) and return the whole script again: " \
                               "#{problems.join('; ')}#{' Reply with only the JSON object.' unless Podcast::Llm.api?}").content)
        problems = name_problems(reply) + fact_problems(reply)
      end
      warn "Left in the script: #{problems.join('; ')}" if problems.any?
      reply
    end

    def script_prompt
      clips = windows.each_with_index.map do |window, index|
        seconds = window[:finish] - window[:start]
        budget = [ ((seconds - 1.2) * WORDS_PER_SECOND).floor, 30 ].min
        whistle = whistle_at(window)
        setup = whistle >= SETUP_AFTER ? [ ((whistle - 3.5) * WORDS_PER_SECOND).floor, 16 ].min : 0
        room = setup.positive? ? "the play is over #{whistle.round(1)} s in; setup at most #{setup} words, call at most #{[ budget - setup, 14 ].min} words" : "no setup, call at most #{budget} words"
        decider = index == deciding_clip ? " THE DECIDING PLAY: the game was won here." : ""
        "#{index}. #{seconds.round(1)} s clip (#{room}): #{window[:events].map { |event| event[:label] }.join(' / ')}. #{clip_facts(window)}#{decider}"
      end
      <<~PROMPT
        You're writing the voice-over for a college football highlight segment in the style of a late-1990s / early-2000s
        late-night TV highlight show, and the anchor's voice is modeled on Stuart Scott: hip-hop and Black-church cadence,
        street-smart slang next to polished broadcast diction, pop-culture similes and wordplay, rhythm and repetition
        ("doing it, doing it, doing it well"), cool and conversational on the setup, then a big, joyful burst on the payoff.
        He talks to the viewer like a friend on the couch, gives players their flowers, and never sounds rushed or shrill.
        Don't say his name or any network's on air; it's an homage, not an impersonation.

        His signature lines, for the moments they fit (#{SIGNATURE_LINES.size} below). Use two to four in the whole segment,
        each at most once, only where the play truly matches the moment described, and adapt the pronoun or wording to
        the clip. The facts rules below still win: "call him carwash" needs a player the facts name on a sure thing (a
        kicker who made every kick, a quarterback credited more than once); "butter, on a roll" needs a player named in
        two or more clips; "drop some knowledge" must be followed by a stat that's given. Don't stack two in one line,
        and the rest of the writing should still be fresh lines in that same voice, not just catchphrases.
        #{SIGNATURE_LINES.map { |line, moment| "- \"#{line}\" (#{moment})" }.join("\n        ")}

        The clip marked THE DECIDING PLAY gets the biggest call of the show: the most energy, his best line, and save
        your strongest catchphrase for it. Build to it; don't spend the big stuff on a first-quarter play.

        Every call needs at least one flourish of his, not just the facts: a simile ("like a cheat code"), a rhythm
        repeat ("gone, gone, gone"), a nickname riffed off a player's name, slang ("cash money", "nasty", "filthy",
        "smooth like Sunday morning", "that's a grown-man play"), a church-call ("somebody say amen"), or talking straight
        to a player ("young man, you can't do that!"). Short bursts, not long sentences; let the payoff hit last. The
        setups stay cool and conversational, like he's leaning back before the punchline. Examples of the cadence
        (for the feel only; never reuse a phrase of four or more words from them, and their facts are made up):
        #{CADENCE_EXAMPLES.map { |line| "- \"#{line}\"" }.join("\n        ")}
        These flourishes are style only: they never add facts. "He didn't even untuck his jersey" is fine, "he broke
        three tackles" is a fact and needs to be given. A quarterback named only as "on the field" is never the one who
        "picks up" yards, "tucks it", "keeps it" or "takes off" unless "Name" says he ran it. Never invent stakes
        ("season on the line", "must-win", "trophy").

        The game: #{facts}

        The segment, in order:
        - "open": the anchor at his desk, talking to the camera (about 7 seconds, 16-22 words): set the scene, tease the
          drama, don't give away the final score.
        - "clips": one call per highlight clip below, in order (exactly #{windows.size} strings). Each clip starts about
          2.5 seconds before the snap; the call is timed to END just as the play ends, so it lands the payoff.
        - "setups": one per clip, same order (exactly #{windows.size} strings): a short scene-setter spoken from the
          clip's first second, before the snap, for clips that allow one (empty string for "no setup"). Set the table the
          way a studio anchor does: the time and quarter, who has it, the down, where they are ("Under three minutes to go in
          the first, Georgia Southern at their own forty-two...", "Fourth and one for Alabama, two-fifty left in the
          half..."). Vary them; don't start every one with the clock. Don't repeat in the call what the setup said. Stay under
          each clip's word limit; a shorter line that leaves room for the crowd is better than a crammed one, and an
          empty string is fine for a clip that speaks for itself. A clip label like "Q2 4:55" is the quarter and the clock
          (time LEFT in the quarter);
          scores after "-" are the score after the play (use them, don't recompute). A setup is spoken before the snap,
          so any score in it is the score BEFORE the play.
        - "close": over the final scoreboard card (about 9 seconds, 20-26 words): the final and the hero. No goodbye here.
        - "signoff": back at the desk for the last word, 3 to 6 words, his goodbye to the viewer ("Stay up, y'all.",
          "Y'all be easy, goodnight!"). No names, scores or facts.

        Facts only from what's given here. Each clip says who may be named: its quarterback on the field, and "Name: ..."
        for who made the play (say exactly what it says: who threw, caught, ran, tackled). With "Name: nobody else", name
        no one but the quarterback, and don't say whether it was a run or a pass ("a thirty-six-yard
        gain", "they rip off thirty-six", "the Eagles bust loose" are fine). Never invent: kick distances not given, hash
        marks, crowd sizes, weather, timeouts, injuries, play types, formations or records. Talk about the team ("the
        Eagles", "the Tide") and what happened. Every touchdown is followed by its extra point; you don't
        need to mention kicks after touchdowns. Quarters are #{QUARTER_MINUTES} minutes long, so "Q4 5:03" is early in the
        fourth; mind the clock before saying time is short. No trophies, rivalries or stakes that aren't given. Write numbers as words where a broadcaster would say them ("fourth and
        inches", "thirty-six yards"). No stage directions, no sound effects, no emoji.

        Highlight clips:
        #{clips.join("\n")}
      PROMPT
    end

    private

    # Claude Code has no structured output, so the prompt asks for the JSON object and it's read out of the reply.
    def json_format
      return "" if Podcast::Llm.api?

      <<~FORMAT

        Reply with only a JSON object, no other text: {"open": "...", "clips": ["...", ...], "setups": ["...", ...],
        "close": "...", "signoff": "..."}, with exactly #{windows.size} clips and #{windows.size} setups ("" for a setup where none fits).
      FORMAT
    end

    def parse(reply)
      reply = JSON.parse(reply[/\{.*\}/m] || reply) if reply.is_a?(String)
      raise "The script has #{reply['clips'].size} clip lines for #{windows.size} clips" unless reply["clips"].size == windows.size
      raise "The script has #{reply['setups'].size} setups for #{windows.size} clips" unless reply["setups"].size == windows.size

      reply
    end

    # "Name: ..." for one clip: who the stats say made the play, worked out here rather than left to the writer. A field
    # goal is the team's only kicker's (with the distance when he made just one); a gain or touchdown is the one player on
    # that team whose longest run or catch is exactly that many yards. Anyone else: nobody.
    def clip_facts(window)
      named = window[:events].flat_map { |event| play_credit(event) }.compact
      situation = window[:events].filter_map { |event| situation(event) }
      play = play_at(window[:events].last[:time])
      qb = play && play["kind"] == "scrimmage" && credits.quarterback(play["side"])
      "#{"Situation: #{situation.join('; ')}. " if situation.any?}" \
        "#{"Quarterback on the field: #{qb} (may be named as running the offense; say he threw or ran only if Name says so). " if qb}" \
        "#{named.any? ? "Name: #{named.join('; ')}" : 'Name: nobody else'}"
    end

    def credits
      @credits ||= PlayerCredits.new(@game, plays)
    end

    # Seconds from the clip's start to its last play's whistle.
    def whistle_at(window)
      event = window[:events].last
      play = play_at(event[:time])
      return event[:whistle] - window[:start] if event[:whistle]

      event[:time] - window[:start] + (play ? [ play["end"].to_f - play["snap"].to_f, 0 ].max : 3)
    end

    # "3rd & 10, 36 yards" from the play log: the clip labels don't carry the down.
    def situation(event)
      play = play_at(event[:time])
      return nil unless play && play["down"]

      dist = play["dist"].is_a?(Integer) ? play["dist"] : play["dist"].to_s
      yards = " for #{play['yards']} yards" if play["yards"].to_i.positive? && play["result"] != "touchdown"
      "#{offense_team(play)} ball, #{play['down'].to_i.ordinalize} & #{dist}#{field_position(play)}#{yards}#{score_before(play)}"
    end

    # ", score before the snap: Alabama 7, Georgia Southern 0" (the clip labels carry the score after the play).
    def score_before(play)
      left, right = play["score_before"]
      return "" unless left && right

      home, away = @game.scoring_summary["home_is_left"] ? [ left, right ] : [ right, left ]
      ", score before the snap: #{@game.away_college.name} #{away}, #{@game.home_college.name} #{home}#{' (tied)' if home == away}"
    end

    # ", on the Alabama 33" / ", at their own 17" from the play log's yards to the goal.
    def field_position(play)
      ytg = play["ytg"].to_i
      return "" unless ytg.between?(1, 99)
      return ", at midfield" if ytg == 50

      defense = offense_team(play) == @game.home_college.name ? @game.away_college.name : @game.home_college.name
      ytg < 50 ? ", on the #{defense} #{ytg}" : ", at their own #{100 - ytg}"
    end

    def play_credit(event)
      play = play_at(event[:time])
      return nil unless play
      return credits.credits(play) unless play["result"] == "field goal" || event[:label].include?("field goal")

      team = data.values_at(:away, :home).find { |t| t[:name] == offense_team(play) }
      return nil unless team

      if play["result"] == "field goal" || event[:label].include?("field goal")
        kicker = team[:kicker_rows].one? && team[:kicker_rows].first
        return nil unless kicker

        made = kicker.kicking_fgm.to_i
        "#{kicker.student_season.student.name} kicked it#{" (#{kicker.kicking_fg_longest} yards)" if made == 1}"
      end
    end

    # Every player named in the script must be named in his own clip's facts (or in the open/close, where the box
    # score leaders and kickers may be mentioned).
    def name_problems(reply)
      everyone = data.values_at(:away, :home).flat_map { |team| team[:roster_names] }
      allowed_anywhere = data.values_at(:away, :home).flat_map { |team| team[:leaders].map { |l| l[:full_name] } + team[:kicker_rows].map { |r| r.student_season.student.name } }
      problems = []
      reply["clips"].zip(reply["setups"]).each_with_index do |(call, setup), index|
        line = "#{setup} #{call}"
        allowed = clip_facts(windows[index])
        everyone.each do |name|
          last = name.split.reject { |part| part.match?(/\A(Jr\.?|Sr\.?|I{2,3}|IV)\z/) }.last
          next unless last && line.match?(/\b#{Regexp.escape(last)}\b/i) && !allowed.include?(name)
          # a teammate or opponent who shares the last name with someone allowed ("Matt Hill" vs "Justin Hill") only
          # counts when his full name is used
          next if allowed.match?(/\b#{Regexp.escape(last)}\b/) && !line.match?(/\b#{Regexp.escape(name.split.first)}\s+#{Regexp.escape(last)}\b/i)

          problems << "clip #{index} names #{name}, but its facts say #{allowed}"
        end
      end
      [ reply["open"], reply["close"], reply["signoff"].to_s ].each do |line|
        everyone.each do |name|
          last = name.split.last
          problems << "the open/close names #{name}, who isn't a leader or kicker" if line.match?(/\b#{Regexp.escape(last)}\b/i) && !allowed_anywhere.include?(name)
        end
      end
      problems
    end

    # Each clip's setup and call checked against its play: quarter, time left, down & distance, field position.
    def fact_problems(reply)
      reply["clips"].zip(reply["setups"]).each_with_index.flat_map do |(call, setup), index|
        line_check(windows[index]).problems(setup, call).map { |problem| "clip #{index}: #{problem}" }
      end + copy_problems(reply) + signature_problems(reply) + early_end_problems(reply)
    end

    # Each signature line at most once in the whole script, and only whole (not "butter on biscuits").
    def signature_problems(reply)
      text = [ reply["open"], *reply["setups"], *reply["clips"], reply["close"], reply["signoff"] ].join(" ").downcase
      SIGNATURE_LINES.filter_map do |line, _|
        key = line.downcase.scan(/[a-z']+/).first(3).join(" ")
        count = text.scan(/\b#{Regexp.escape(key).gsub('\\ ', '[^a-z]+')}\b/).size
        "\"#{line}\" is used #{count} times; keep it for one moment" if count > 1
      end + SIGNATURE_FRAGMENTS.filter_map do |fragment, whole|
        "\"#{fragment}\" mixes up the line \"#{whole}\"; say it as written or drop it" if text.include?(fragment) && !text.include?(whole.downcase)
      end
    end

    # "That's the ball game" before the last clip.
    def early_end_problems(reply)
      last = reply["clips"].size - 1
      reply["clips"].zip(reply["setups"]).each_with_index.filter_map do |(call, setup), index|
        next if index >= last

        said = "#{setup} #{call}".downcase[/\b(ball ?game|game over|that's the game|ices it|puts it away|for real for real)\b/]
        "clip #{index} says '#{said}', but the game isn't over yet" if said
      end
    end

    # A run of four words lifted from one of the cadence examples (the signature lines may be quoted; these may not).
    def copy_problems(reply)
      words = ->(text) { text.to_s.downcase.scan(/[a-z']+/) }
      runs = CADENCE_EXAMPLES.flat_map { |line| words.(line).each_cons(4).map { |run| [ run, line ] } }
      lines = { "the open" => reply["open"], "the close" => reply["close"], "the signoff" => reply["signoff"] }
      reply["setups"].each_with_index { |text, index| lines["clip #{index}'s setup"] = text }
      reply["clips"].each_with_index { |text, index| lines["clip #{index}"] = text }
      lines.flat_map do |where, text|
        said = words.(text).each_cons(4).to_a
        runs.select { |run, _| said.include?(run) }.map { |run, _| "#{where} copies \"#{run.join(' ')}\" from an example line; write your own" }
      end.uniq
    end

    # The clip that decided the game: the last one when it's a one-score game's final two minutes (a walk-off kick,
    # a goal-line stand), else the one where the winner took the lead for good.
    def deciding_clip
      @deciding_clip ||= deciding_index(windows)
    end

    def deciding_index(list)
      final = plays.reverse_each.find { |play| play["score_after"]&.compact&.size == 2 }&.dig("score_after") || [ 0, 0 ]
      winner_left = final[0] > final[1]
      lead = ->(score) { score && (winner_left ? score[0] - score[1] : score[1] - score[0]) }
      clip_plays = list.map { |window| play_at(window[:events].last[:time]) }
      last = clip_plays.last
      minutes, seconds = last&.dig("clock").to_s.split(":").map(&:to_i)
      if last && last["quarter"].to_i >= 4 && (final[0] - final[1]).abs <= 8 && minutes.to_i * 60 + seconds.to_i <= 120
        clip_plays.size - 1
      else
        clip_plays.rindex { |play| play && lead.(play["score_before"]).to_i <= 0 && lead.(play["score_after"]).to_i.positive? }
      end
    end

    def line_check(window)
      play = play_at(window[:events].last[:time])
      offense = play && offense_team(play)
      defense = offense == @game.home_college.name ? @game.away_college.name : @game.home_college.name
      LineCheck.new(play, offense: offense, defense: defense)
    end

    def plays
      @plays ||= begin
        summary = @game.scoring_summary
        JSON.parse(GameScoring::PlayLog.path(summary["source"]).read)["plays"]
      end
    end

    def play_at(time)
      plays.find { |play| play["snap"].to_f == time.to_f }
    end

    def offense_team(play)
      home_is_left = @game.scoring_summary["home_is_left"]
      (play["side"] == "L") == home_is_left ? @game.home_college.name : @game.away_college.name
    end

    def builder
      @builder ||= Builder.new(@game)
    end

    # Builder's clips, cached in windows.json: working them out checks each clip's ending for menus, which is slow.
    def windows
      @windows ||= begin
        path = @dir.join("windows.json")
        path.write(JSON.generate(builder.windows)) unless path.exist?
        lengthen_deciding(JSON.parse(path.read, symbolize_names: true))
      end
    end

    # The deciding play's clip starts up to DECIDING_LEAD seconds earlier (never into the play before it), so its setup
    # has room to build the moment.
    def lengthen_deciding(list)
      index = deciding_index(list)
      return list unless index

      window = list[index]
      snap = window[:events].first[:time]
      before = plays.select { |play| play["snap"].to_f < snap.to_f }.map { |play| play["end"].to_f }.max.to_f
      window[:start] = [ window[:start], [ window[:start] - DECIDING_LEAD, before + 0.3 ].max ].min
      list
    end

    def script_schema
      Class.new(RubyLLM::Schema) do
        string :open, description: "The anchor's opening line, to the camera"
        array :clips, of: :string, description: "One call per highlight clip, in order (may be empty)"
        array :setups, of: :string, description: "One scene-setter per highlight clip, in order (empty where none fits)"
        string :close, description: "Voice-over for the final scoreboard card"
        string :signoff, description: "The anchor's goodbye, to the camera"
      end
    end

    # Everything the writer may use, as plain text.
    def facts
      away, home = data.values_at(:away, :home)
      lines = []
      lines << "#{away[:name]} (#{away[:conference]} #{away[:division]}, #{away[:record_before]} coming in) at #{home[:name]} " \
               "(#{home[:conference]} #{home[:division]}, #{home[:record_before]} coming in), #{data[:week_label]} of the " \
               "#{@game.week.season.year} season#{", a #{home[:conference]} conference game" if conference_game?(@game)}. " \
               "Conferences are this season's (realignment): use only these, never what you remember." \
               "#{" #{away[:name]} ranked No. #{away[:rank]}." if away[:rank]}#{" #{home[:name]} ranked No. #{home[:rank]}." if home[:rank]}"
      lines << "Final: #{data[:winner][:name]} #{data[:winner][:score]}, #{data[:loser][:name]} #{data[:loser][:score]}."
      [ away, home ].each do |team|
        lines << "#{team[:name]}: #{team[:box]} Leaders: #{team[:leaders].map { |leader| "#{leader[:full_name]} #{leader[:line]}" }.join('; ')}."
        lines << "#{team[:name]} field goals: #{team[:kickers].join(', ')}." if team[:kickers].any?
      end
      lines << data[:last_meeting]
      chart = GameScoring::DriveChart.for_game(@game).text
      lines << chart if chart
      lines.compact.join("\n")
    end

    # ---- data ---------------------------------------------------------------------------------------------------------

    def data
      @data ||= begin
        stats = @game.college_game_stats.index_by(&:college_id)
        raise "Game #{@game.id} has no box score yet" unless stats.size == 2

        away = team_data(@game.away_college, stats)
        home = team_data(@game.home_college, stats)
        winner, loser = away[:score] > home[:score] ? [ away, home ] : [ home, away ]
        winner[:won] = true
        week = @game.week
        { away: away, home: home, winner: winner, loser: loser,
          week_label: week.name.presence || "Week #{week.number}", ticker: ticker, last_meeting: last_meeting }
      end
    end

    def team_data(college, stats)
      mine = stats[college.id]
      theirs = stats.values.find { |stat| stat.college_id != college.id }
      players = @game.student_game_stats.includes(student_season: [ :student, { college_season: :college } ])
                     .select { |row| row.student_season.college_season.college_id == college.id }
      colors = Podcast::Cover.team_colors.fetch(college.name, Podcast::Cover::FALLBACK_COLORS)
      wins, losses = record(college, before: true)
      after_wins, after_losses = record(college, before: false)
      conf_wins, conf_losses = record(college, before: false, conference: true)
      {
        name: college.name, short: college.alternate_name.presence || college.name, abbrev: college.abbrev.to_s.upcase,
        conference: conference(college), division: season_of(college)&.division, rank: rank(college), score: mine.final_score.to_i,
        record_before: "#{wins}-#{losses}", record_after: "#{after_wins}-#{after_losses}",
        conference_record: "#{conf_wins}-#{conf_losses}",
        primary: colors["primary"], secondary: colors["secondary"], logo: logo(college),
        total_yards: mine.total_offense.to_i, rush_yards: mine.rushing_yards.to_i, pass_yards: mine.passing_yards.to_i,
        turnovers: mine.turnovers.to_i,
        box: "#{mine.total_offense} total yards (#{mine.rushing_yards} rushing, #{mine.passing_yards} passing), " \
             "#{mine.turnovers.to_i} turnovers, by quarter #{(1..4).map { |q| mine.public_send("points_in_quarter_#{q}").to_i }.join('-')}" \
             "#{", allowed #{theirs.final_score}" if theirs}.",
        leaders: leaders(players), kickers: kickers(players), next_game: next_game(college),
        kicker_rows: players.select { |row| row.kicking_fga.to_i.positive? },
        longest_rows: players.flat_map { |row| longest_rows(row) },
        roster_names: players.map { |row| row.student_season.student.name }
      }
    end

    def leaders(players)
      passer = players.select { |row| row.passing_attempts.to_i.positive? }.max_by { |row| row.passing_yards.to_i }
      rusher = players.select { |row| row.rushing_carries.to_i.positive? }.max_by { |row| row.rushing_yards.to_i }
      catcher = players.select { |row| row.receiving_receptions.to_i.positive? }.max_by { |row| row.receiving_yards.to_i }
      [
        passer && leader(passer, "#{passer.passing_completions}-#{passer.passing_attempts}, #{passer.passing_yards} yds" \
                                 "#{tds(passer.passing_tds)}#{", #{passer.passing_interceptions} INT" if passer.passing_interceptions.to_i.positive?}"),
        rusher && leader(rusher, "#{rusher.rushing_carries} car, #{rusher.rushing_yards} yds#{tds(rusher.rushing_tds)}"),
        catcher && leader(catcher, "#{catcher.receiving_receptions} rec, #{catcher.receiving_yards} yds#{tds(catcher.receiving_tds)}")
      ].compact
    end

    def leader(row, line)
      name = row.student_season.student.name
      first, *rest = name.split
      { full_name: name, short_name: rest.any? ? "#{first[0]}. #{rest.join(' ')}" : name, line: line }
    end

    def tds(count)
      count = count.to_i
      return "" if count.zero?

      count == 1 ? ", TD" : ", #{count} TD"
    end

    def kickers(players)
      players.select { |row| row.kicking_fga.to_i.positive? }.map do |row|
        "#{row.student_season.student.name} #{row.kicking_fgm}/#{row.kicking_fga} (long #{row.kicking_fg_longest})" \
          "#{' - the team\'s only kicker, so every field goal is his' if players.count { |r| r.kicking_fga.to_i.positive? } == 1}"
      end
    end

    def longest_rows(row)
      name = row.student_season.student.name
      [ ({ name: name, kind: "run", yards: row.rushing_longest.to_i, tds: row.rushing_tds.to_i } if row.rushing_longest.to_i.positive?),
        ({ name: name, kind: "catch", yards: row.receiving_longest.to_i, tds: row.receiving_tds.to_i } if row.receiving_longest.to_i.positive?) ].compact
    end

    def season_games
      @season_games ||= Game.joins(:week).where(weeks: { season_id: @game.week.season_id })
                            .includes(:week, :college_game_stats, :home_college, :away_college).to_a
    end

    # The college's season row: its conference this season, which can differ from College#conference (realignment).
    def season_of(college)
      (@season_rows ||= {})[college.id] ||= CollegeSeason.find_by(season_id: @game.week.season_id, college_id: college.id)
    end

    def conference(college)
      season_of(college)&.conference.presence || college.conference
    end

    def conference_game?(game)
      conference(game.home_college) == conference(game.away_college)
    end

    # [wins, losses] before this game (before: true) or through it; conference: true counts conference games only.
    def record(college, before:, conference: false)
      results = season_games.select do |game|
        [ game.home_college_id, game.away_college_id ].include?(college.id) && game.college_game_stats.size == 2 &&
          (before ? game.week.number < @game.week.number : game.week.number <= @game.week.number) &&
          (!conference || conference_game?(game))
      end.map do |game|
        mine = game.college_game_stats.find { |stat| stat.college_id == college.id }.final_score.to_i
        theirs = game.college_game_stats.find { |stat| stat.college_id != college.id }.final_score.to_i
        mine > theirs
      end
      [ results.count(true), results.count(false) ]
    end

    def rank(college)
      CollegeWeekRanking.find_by(week_id: @game.week_id, college_id: college.id)&.ranking
    end

    def next_game(college)
      game = season_games.select { |g| [ g.home_college_id, g.away_college_id ].include?(college.id) && g.week.number > @game.week.number }
                         .min_by { |g| g.week.number }
      return nil unless game

      home = game.home_college_id == college.id
      opponent = home ? game.away_college : game.home_college
      "#{home ? 'vs' : 'at'} #{opponent.alternate_name.presence || opponent.name}"
    end

    def last_meeting
      ids = [ @game.home_college_id, @game.away_college_id ]
      game = Game.joins(week: :season).where(home_college_id: ids, away_college_id: ids).where.not(id: @game.id)
                 .where(seasons: { dynasty_id: @game.week.season.dynasty_id })
                 .where("seasons.year < ?", @game.week.season.year).includes(:college_game_stats, week: :season)
                 .select { |g| g.college_game_stats.size == 2 }.max_by { |g| [ g.week.season.year, g.week.number ] }
      return "First-ever meeting between these two." unless game

      stats = game.college_game_stats.sort_by { |stat| -stat.final_score.to_i }
      winner = College.find(stats.first.college_id)
      "#{winner.name} won the last meeting #{stats.map(&:final_score).join('-')} in #{game.week.season.year}."
    end

    def ticker
      ranks = CollegeWeekRanking.where(week_id: @game.week_id).pluck(:college_id, :ranking).to_h
      @game.week.games.includes(:college_game_stats, :home_college, :away_college).filter_map do |game|
        next if game.id == @game.id || game.college_game_stats.size != 2
        next if [ game.home_college, game.away_college ].any? { |college| college.abbrev.to_s.start_with?("FCS") }

        score = ->(college) { game.college_game_stats.find { |stat| stat.college_id == college.id }.final_score }
        label = ->(college) { "#{"#{ranks[college.id]} " if ranks[college.id]}#{(college.alternate_name.presence || college.name).upcase}" }
        { text: "#{label.(game.away_college)} #{score.(game.away_college)}   #{label.(game.home_college)} #{score.(game.home_college)}",
          ranked: [ game.home_college_id, game.away_college_id ].any? { |id| ranks[id] } }
      end.sort_by { |item| item[:ranked] ? 0 : 1 }.first(24).map { |item| item[:text] }
    end

    def logo(college)
      Podcast::Cover.new(out_path: @dir.join("unused.png").to_s).send(:logo_file, college)
    end

    # ---- graphics -----------------------------------------------------------------------------------------------------

    def render_card(name, template: name, transparent: false, width: WIDTH, height: HEIGHT)
      png = @dir.join("#{name}.png")
      html = @dir.join("#{name}.html")
      source = File.read(File.expand_path("classic_#{template}.html.erb", __dir__))
      html.write(ERB.new(source, trim_mode: "-").result(binding))
      flags = [ "--headless=new", "--disable-gpu", "--hide-scrollbars", "--force-device-scale-factor=1",
                "--allow-file-access-from-files", "--window-size=#{width},#{height}", "--virtual-time-budget=3000",
                "--screenshot=#{png}" ]
      flags << "--default-background-color=00000000" if transparent
      _out, err, status = Open3.capture3(Podcast::Cover::CHROME, *flags, "file://#{html}")
      raise "Chrome failed to render #{name}: #{err}" unless status.success? && png.exist?

      png
    end

    def ticker_strip
      @ticker_strip ||= begin
        @strip_width = [ data[:ticker].sum { |text| text.size * 13 + 60 } + 200, 1400 ].max
        render_card("ticker", transparent: true, width: @strip_width, height: TICKER_HEIGHT)
      end
    end

    def file_url(path) = "file://#{ERB::Util.url_encode(path.to_s).gsub('%2F', '/')}"

    def h(text) = ERB::Util.h(text)

    # ---- voice --------------------------------------------------------------------------------------------------------

    def voice(name, text)
      return nil if text.blank?

      path = voice_path(name)
      unless path.exist?
        File.binwrite(path, Podcast::GeminiSpeech.call([ { speaker: "ANCHOR", text: text } ], speakers: VOICE))
      end
      path
    end

    def voice_path(name) = @dir.join(ENGINE == "chatterbox" ? "voice_chatterbox" : "voice", "#{name}.wav")

    # Every line voiced up front in one Chatterbox run (the model loads once). Gemini voices line by line in #voice.
    def prepare_voices
      return unless ENGINE == "chatterbox"

      FileUtils.mkdir_p(@dir.join("voice_chatterbox"))
      reference = @dir.join("reference.wav")
      run("ffmpeg", "-nostdin", "-v", "error", "-y", "-i", REFERENCE.to_s, "-ac", "1", "-ar", "24000", reference.to_s) unless reference.exist?
      jobs = [ [ "intro", script["open"], "card" ], [ "final", script["close"], "card" ],
               [ "signoff", script["signoff"], "card" ] ]
      script["clips"].each_index do |index|
        jobs << [ format("setup%02d", index), script["setups"][index], "setup" ]
        jobs << [ format("clip%02d", index), script["clips"][index], "call" ]
      end
      jobs = jobs.reject { |name, text, _| text.blank? || voice_path(name).exist? }
                 .map { |name, text, style| { path: voice_path(name).to_s, text: text, style: style } }
      return if jobs.empty?

      list = @dir.join("voice_jobs.json")
      list.write(JSON.generate(jobs))
      warn "Voicing #{jobs.size} lines with Chatterbox (about #{(jobs.size * 55 / 60.0).ceil} minutes)..."
      Open3.popen2e(CHATTERBOX_PYTHON.to_s, CHATTERBOX.to_s, reference.to_s, list.to_s) do |_stdin, output, thread|
        log = []
        output.each_line do |line|
          result = begin
            JSON.parse(line)
          rescue JSON::ParserError
            log = (log << line.strip).last(15)
            next
          end
          note = result["missing"].any? ? " — still missing #{result['missing'].join(', ')} (heard: #{result['heard']})" : ""
          warn "  #{File.basename(result['path'])}: #{result['tries']} take(s), #{result['seconds']} s#{note}"
        end
        raise "Chatterbox failed (exit #{thread.value.exitstatus}):\n#{log.join("\n")}" unless thread.value.success?
      end
      jobs.each { |job| trim_silence(job[:path]) }
    end

    # Chatterbox leaves a little silence at either end of a take; it would only crowd the line's timing.
    def trim_silence(path)
      return unless File.exist?(path)

      trimmed = "#{path}.trim.wav"
      edge = "silenceremove=start_periods=1:start_threshold=-45dB:start_silence=0.05"
      run("ffmpeg", "-nostdin", "-v", "error", "-y", "-i", path, "-af", "#{edge},areverse,#{edge},areverse", trimmed)
      File.rename(trimmed, path)
    end

    def duration(path)
      out, = Open3.capture2("ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", path.to_s)
      out.to_f
    end

    # ---- video --------------------------------------------------------------------------------------------------------

    # The show with the studio anchor: him opening it, then after the clips the box score card under his recap and a quick
    # cut back to him for the sign-off (a script without one ends on the box score). Returns [ opening, ending ], or nil
    # when he isn't available or anything about him fails, so the show still goes out with its cards.
    def anchor_segments
      return unless Anchor.available? && script["open"].present?

      lines = { "open" => [ padded("intro", script["open"], lead: 0.5, tail: 0.7), studio_screen(:matchup) ] }
      if script["signoff"].present?
        lines["signoff"] = [ padded("signoff", script["signoff"], lead: 0.35, tail: 1.1), studio_screen(:final) ]
      end
      shots = Anchor.new(@dir).shots(lines).to_h { |name, shot| [ name, anchor_segment(name, shot) ] }
      [ [ shots["open"] ], [ card_segment("final", voice("final", script["close"]), min_seconds: STATS_SECONDS), shots["signoff"] ].compact ]
    rescue StandardError => e
      warn "No studio anchor, using the graphics cards: #{e.message}"
      nil
    end

    # The show without him: the matchup card under the open, the box score card under the close and the sign-off.
    def card_segments
      [ [ card_segment("intro", voice("intro", script["open"]), min_seconds: 6) ],
        [ card_segment("final", closing_voice, min_seconds: STATS_SECONDS) ] ]
    end

    # The close and the sign-off as one recording.
    def closing_voice
      close = voice("final", script["close"])
      signoff = voice("signoff", script["signoff"])
      return close || signoff unless close && signoff

      both = @dir.join("closing.wav")
      run("ffmpeg", "-nostdin", "-v", "error", "-y", "-i", close.to_s, "-i", signoff.to_s, "-filter_complex",
          "[0:a]apad=pad_dur=0.35[close];[close][1:a]concat=n=2:v=0:a=1[a]", "-map", "[a]", both.to_s)
      both
    end

    # A line with silence either side, so he isn't already talking when the shot starts or cut off as it ends.
    def padded(name, text, lead:, tail:)
      out = @dir.join("#{name}_padded.wav")
      run("ffmpeg", "-nostdin", "-v", "error", "-y", "-i", voice(name, text).to_s,
          "-af", "adelay=#{(lead * 1000).round}:all=1,apad=pad_dur=#{tail}", "-ar", "24000", "-ac", "1", out.to_s)
      out
    end

    def studio_screen(kind)
      @screen = kind
      width, height = Anchor::SCREEN_SIZE
      render_card("screen_#{kind}", template: "screen", width: width, height: height)
    end

    # The winner was ranked below the loser, or wasn't ranked at all.
    def upset?
      winner, loser = data.values_at(:winner, :loser).map { |team| team[:rank] }
      loser.present? && (winner.nil? || winner > loser)
    end

    def anchor_segment(name, shot)
      out = @dir.join("segment_#{name}.mp4")
      run("ffmpeg", "-nostdin", "-v", "error", "-y", "-i", shot.video.to_s, "-i", shot.overlay.to_s, "-i", shot.voice.to_s, "-filter_complex",
          "[0:v][1:v]overlay,#{Anchor::LOOK},scale=#{frame_size.join(':')}:flags=bicubic,setsar=1,format=yuv420p[v];" \
          "[2:a]aresample=48000,pan=stereo|c0=c0|c1=c0,volume=#{VOICE_GAIN},adelay=#{(Anchor::VOICE_DELAY * 1000).round}:all=1,apad[a]",
          "-map", "[v]", "-map", "[a]", "-t", duration(shot.voice).round(3).to_s, *encode, out.to_s)
      out
    end

    def frame_size = @frame_size || [ WIDTH, HEIGHT ]

    def video_size(path)
      out, = Open3.capture2("ffprobe", "-v", "error", "-select_streams", "v:0", "-show_entries", "stream=width,height", "-of", "csv=p=0:s=x", path.to_s)
      out.strip.split("x").map(&:to_i)
    end

    # A graphics card held while the anchor reads, the ticker scrolling along the bottom; a little noise for that
    # broadcast-tape look.
    def card_segment(name, narration, min_seconds: 6)
      card = render_card(name)
      strip = ticker_strip
      seconds = [ (narration ? duration(narration) + 1.6 : 0), min_seconds ].max
      out = @dir.join("segment_#{name}.mp4")
      silent = @dir.join("segment_#{name}_video.mp4")
      label_y = HEIGHT - TICKER_HEIGHT
      video = "[0:v]split[bg][cut];[cut]crop=#{TICKER_LABEL_WIDTH}:#{TICKER_HEIGHT}:0:#{label_y}[label];" \
              "[bg][1:v]overlay=x='#{WIDTH}-t*#{TICKER_SPEED}':y=#{label_y}:eof_action=pass[moving];[moving][label]overlay=0:#{label_y}," \
              "scale=#{frame_size.join(':')}:flags=lanczos,setsar=1,noise=alls=7:allf=t,fade=t=in:st=0:d=0.3,fade=t=out:st=#{(seconds - 0.3).round(2)}:d=0.3,format=yuv420p[v]"
      # Step 1, the picture alone: the looped card and ticker, cut to length.
      run("ffmpeg", "-nostdin", "-v", "error", "-y", "-loop", "1", "-framerate", FPS, "-i", card.to_s,
          "-loop", "1", "-framerate", FPS, "-i", strip.to_s, "-filter_complex", video, "-map", "[v]", "-an",
          "-t", seconds.round(3).to_s, "-r", FPS, "-c:v", "libx264", "-preset", "veryfast", "-crf", "20", silent.to_s)
      # Step 2, the sound: the anchor (and the music bed under the intro), padded with silence to the picture's length.
      inputs = []
      parts = []
      if narration
        inputs += [ "-i", narration.to_s ]
        parts << "[#{inputs.count('-i')}:a]aresample=48000,pan=stereo|c0=c0|c1=c0,volume=#{VOICE_GAIN},adelay=500|500[voice]"
      end
      labels = parts.map { |part| part[/\[(\w+)\]\z/, 1] }
      audio = if labels.empty?
        "anullsrc=r=48000:cl=stereo,atrim=0:#{seconds.round(3)}[a]"
      else
        "#{parts.join(';')};#{labels.map { |l| "[#{l}]" }.join}amix=inputs=#{labels.size}:duration=longest:normalize=0,apad=whole_dur=#{seconds.round(3)},atrim=0:#{seconds.round(3)}[a]"
      end
      run("ffmpeg", "-nostdin", "-v", "error", "-y", "-i", silent.to_s, *inputs, "-filter_complex", audio,
          "-map", "0:v", "-map", "[a]", "-t", seconds.round(3).to_s, "-c:v", "copy",
          "-c:a", "aac", "-b:a", "192k", "-ar", "48000", "-ac", "2", out.to_s)
      out
    end

    # One highlight clip as Builder cuts it, the anchor's line over it and the game audio ducked while he talks.
    def clip_segment(window, index)
      raw = @dir.join(format("clip%02d.mp4", index))
      builder.cut_clip(window, raw.to_s) unless raw.exist?
      out = @dir.join(format("segment_clip%02d.mp4", index))
      narration = voice(format("clip%02d", index), script["clips"][index])
      setup = voice(format("setup%02d", index), script["setups"]&.dig(index))
      narration, setup = setup, nil if narration.nil? && setup
      unless narration
        run("ffmpeg", "-nostdin", "-v", "error", "-y", "-i", raw.to_s, "-af", "volume=#{GAME_AUDIO}", "-vf", "format=yuv420p", *encode, out.to_s)
        return out
      end

      clip_seconds = duration(raw)
      spoken = duration(narration)
      room = clip_seconds - LINE_DELAY - 0.5
      tempo = (spoken / room).clamp(1.0, MAX_TEMPO)
      warn "clip #{index}: the line runs #{(spoken / tempo - room).round(1)} s past its clip" if spoken / tempo > room + 0.05
      start = line_start(window, spoken / tempo, clip_seconds)
      inputs = [ "-i", narration.to_s ]
      lines = "[1:a]aresample=48000,pan=stereo|c0=c0|c1=c0,atempo=#{tempo.round(3)},volume=#{VOICE_GAIN},adelay=#{(start * 1000).round}|#{(start * 1000).round}[call]"
      if setup
        # the setup from the start, the call after it; squeeze the setup a little if they'd overlap, else drop it
        setup_seconds = duration(setup)
        # no room before the call: let the call land up to LATE_CALL later, if it still ends inside the clip
        wanted = LINE_DELAY + setup_seconds / MAX_TEMPO + 0.25
        latest = clip_seconds - 0.4 - spoken / tempo
        if wanted > start && wanted - start <= LATE_CALL && wanted <= latest
          start = wanted
          lines = lines.sub(/adelay=\d+\|\d+/, "adelay=#{(start * 1000).round}|#{(start * 1000).round}")
        end
        setup_tempo = (setup_seconds / [ start - LINE_DELAY - 0.25, 0.1 ].max).clamp(1.0, 10)
        if setup_tempo <= MAX_TEMPO
          inputs += [ "-i", setup.to_s ]
          lines += ";[2:a]aresample=48000,pan=stereo|c0=c0|c1=c0,atempo=#{setup_tempo.round(3)},volume=#{VOICE_GAIN}," \
                   "adelay=#{(LINE_DELAY * 1000).round}|#{(LINE_DELAY * 1000).round}[setup];[call][setup]amix=inputs=2:duration=longest:normalize=0[lines]"
        else
          warn "clip #{index}: no room for its setup (#{duration(setup).round(1)} s before #{start.round(1)} s)"
        end
      end
      lines += ";[call]anull[lines]" unless lines.include?("[lines]")
      audio = "#{lines};[lines]apad,asplit=2[key][voice];" \
              "[0:a]aresample=48000,volume=#{GAME_AUDIO}[game];[game][key]sidechaincompress=threshold=0.015:ratio=12:attack=10:release=450[ducked];" \
              "[ducked][voice]amix=inputs=2:duration=first:normalize=0,alimiter=limit=0.95[a]"
      run("ffmpeg", "-nostdin", "-v", "error", "-y", "-i", raw.to_s, *inputs, "-filter_complex", audio,
          "-map", "0:v", "-map", "[a]", "-vf", "format=yuv420p", *encode, out.to_s)
      out
    end

    # When the anchor starts: so his line ends PAYOFF_AFTER_WHISTLE after the clip's last play is over (the call lands as
    # the play does), but never before LINE_DELAY or so late it runs off the end of the clip.
    def line_start(window, spoken, clip_seconds)
      whistle = whistle_at(window)
      (whistle + PAYOFF_AFTER_WHISTLE - spoken).clamp(LINE_DELAY, [ clip_seconds - 0.4 - spoken, LINE_DELAY ].max)
    end

    def encode
      [ "-r", FPS, "-c:v", "libx264", "-preset", "veryfast", "-crf", "20", "-pix_fmt", "yuv420p",
        "-c:a", "aac", "-b:a", "192k", "-ar", "48000", "-ac", "2" ]
    end

    # The segments end to end, then the music bed under all of it (looped, ducked while the anchor talks, faded in
    # and out), levelled to YouTube's loudness.
    def join(segments, output)
      list = @dir.join("segments.txt")
      list.write(segments.map { |segment| "file '#{segment}'\n" }.join)
      joined = @dir.join("joined.mp4")
      run("ffmpeg", "-nostdin", "-v", "error", "-y", "-f", "concat", "-safe", "0", "-i", list.to_s, "-c", "copy", joined.to_s)
      total = duration(joined).round(3)
      audio = "[1:a]aresample=48000,aformat=channel_layouts=stereo,atrim=0:#{total},volume=#{MUSIC_BED}," \
              "afade=t=in:d=0.6,afade=t=out:st=#{(total - 2.5).round(3)}:d=2.5[bed];" \
              "[0:a]asplit=2[key][show];[bed][key]sidechaincompress=threshold=0.02:ratio=5:attack=25:release=600[ducked];" \
              "[show][ducked]amix=inputs=2:duration=first:normalize=0,loudnorm=I=-14:TP=-1.5:LRA=11[a]"
      run("ffmpeg", "-nostdin", "-v", "error", "-y", "-i", joined.to_s, "-stream_loop", "-1", "-i", MUSIC.to_s,
          "-filter_complex", audio, "-map", "0:v", "-map", "[a]", "-t", total.to_s, "-c:v", "copy",
          "-c:a", "aac", "-b:a", "192k", "-ar", "48000", "-movflags", "+faststart", output.to_s)
    end

    def youtube
      require "google/apis/youtube_v3"
      @youtube ||= Google::Apis::YoutubeV3::YouTubeService.new.tap { |service| service.authorization = Youtube::Credentials.authorized_client }
    end

    def run(*command)
      system(*command) || raise("#{command.first} failed: #{command.join(' ')[0, 300]}")
    end
  end
end
