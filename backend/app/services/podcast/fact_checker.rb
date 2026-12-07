# Checks a Podcast::ScriptWriter script against the Markdown sources it was written from and rewrites any turn that
# says something the sources don't support (a wrong score, record or ranking, a home/away mix-up, a stat credited to
# the wrong player, an invented storyline). NotebookLM is grounded in its sources by construction; a model writing
# free-form dialogue isn't, so this is the second pair of eyes before anything is voiced.
#
# The script is checked in numbered chunks of turns, each against the full sources. The checker answers in plain
# ISSUE blocks (not structured output, for the same variable-length-array reason as the script itself) and must
# quote the source line that contradicts the turn; an issue without that evidence is dropped, so the checker can't
# "correct" a true statement on a hunch.
module Podcast
  class FactChecker
    CHUNK_TURNS = 25

    # A fix of exactly this deletes the turn (it was written into the wrong segment and belongs nowhere here).
    CUT = "CUT".freeze

    # Every flag the second reviewer confirms is applied, whatever its type: the Export page runs straight through to
    # the voices, so a fix left for a human was a fix nobody made (a confirmed "invented" title-game win went out on
    # air). The Export page lists every flag with Undo / Use this fix buttons instead. Only a fix that repeats a
    # neighboring turn is held back for a human.

    Issue = Struct.new(:turn, :type, :claim, :evidence, :fix, :rejection, keyword_init: true) do
      def cut? = fix.to_s.strip == CUT

      # previous: the turn before it, so a cut can be undone by putting the line back after it.
      def to_h_for(turns, kind)
        original = turns[turn - 1]
        before = turn > 1 ? turns[turn - 2] : nil
        { kind: kind, turn: turn, speaker: original[:speaker], said: original[:text], type: type, problem: claim,
          source: evidence, fix: fix, reason: rejection.presence, applied: kind == "fixed",
          previous: (before ? "#{before[:speaker]}: #{before[:text]}" : nil) }
      end
    end

    SYSTEM_PROMPT = <<~PROMPT.freeze
      You are the fact-checker for a two-host sports audio show. You are given the source documents the script was
      written from and a numbered run of dialogue turns. Find every turn that states something the sources contradict
      or do not support, and write a corrected version of that turn.

      SCOPE
      - The episode is ONE show named "#{ScriptWriter::SHOW_NAME}" that combines a recap and a preview. The sources
        were written for separate shows, so IGNORE everything in them about show names, hosts' openings and sign-offs,
        "Next Episode" teases, broadcast dates, run-of-show and any "DO NOT READ ALOUD" producer notes. Those are
        directions, not facts, and the script intentionally departs from them. Never "fix" the show name, an
        introduction, a sign-off, or a weekday/date omission.

      CHECK
      - Scores, records, rankings (CFP rank vs. poll rank are different things), streaks, standings, stats and who did what.
      - Home vs. away: "A @ B" means A is the road team and B is the home team. "vs" means the first team is at home.
      - Which team a player belongs to, positions, and who a coach is.
      - Betting lines, totals and each host's bet in the preview: they must match the source's lines and Call lines.
      - Anything specific (a play, a quote, a trend, a head-to-head result, a "first time since") that the sources do
        not state. Invented specifics are errors even if they sound plausible.
      - Spoken numbers: the dialogue spells numbers out ("two hundred thirty-four"); convert them before comparing.

      DO NOT FLAG
      - Real-world public knowledge about the real schools and the sport: where a university is located (Marshall
        is in Huntington, Coastal Carolina in Conway), mascots, stadium cities, how football works. The show treats
        this as real college football, so ordinary real-world knowledge is expected and is NOT an invented fact.
      - Spoken betting phrasing. "A field goal and a half" is three and a half points (a field goal plus a half
        point). Only flag a line if the number it means differs from the source's number.
      - A matchup claim the sources simply don't rate (for example a hosts' take on a team's offensive line when the
        source only lists other matchups) unless the sources contradict it. Football reasoning is not an error.
      - Opinion, analysis, rhetorical flourish, banter, predictions, or reasonable inferences that follow from the
        numbers (e.g. "that's a big margin", "momentum swung").
      - Rounding a number naturally ("nearly forty-seven points a game" for 46.9).
      - Anything you are unsure about. Only flag what the sources clearly contradict or clearly do not contain.
      - Style. Do not flag how something is phrased.

      FIXING
      - FIX is the COMPLETE replacement text for the turn (not a diff), in the same speaker's voice, spoken style,
        number-words and length. It replaces ONLY that one turn: never copy wording from the turns before or after it. Change as little as possible: correct the fact, or remove the unsupported specific
        and keep the rest of the line. If the whole turn is unsupported, write a short natural line in its place.
      - A fix must never add a new specific of its own (a play, a sequence, a stat, a reason) that the sources don't
        state. Use only wording and numbers the sources support, or generalize ("held scoreless in the fourth").
      - If the turn is about players or a team from a DIFFERENT game than the turns around it (it was written into the
        wrong segment), do not re-attribute it: set FIX to exactly `CUT` and the turn is deleted.
      - Never flag or change the hosts' tease of the next episode ("we're back next week", "later this week to react"):
        when it is said is not a fact in the sources.
      - Each issue MUST include a SOURCE line quoting the source text that contradicts the turn, or, for an invented
        specific, quoting the closest source text showing it is absent. Without one, do not report it.

      LEAGUE HISTORY
      - A source named history.md, when present, is the league's record of earlier seasons and counts as a source. Claims
        about earlier seasons, "first time" / "second time" / "reigning champion" / series records must match its
        tallies; a "first" the history contradicts is a wrong_number, and a historic claim it doesn't contain is invented.

      SOURCE QUIRKS
      - In a team's "THIS WEEK AT A GLANCE" row, "Record Entering" is the record BEFORE that week's game, while the
        "Ranking" column (e.g. "#10 (up from #11)", "Just cracked the Top 25 at #24") is the poll ranking AFTER the
        week. The CFP rankings table is a separate ranking with its own trend arrows. Do not mix the two.

      OUTPUT FORMAT. Give a verdict for EVERY turn, in order: for a turn with nothing wrong, the single line
      `<turn number>: OK`. For a turn with a problem, one block (and no OK line for it):

      ISSUE
      TURN: <turn number>
      TYPE: <wrong_number | wrong_team | home_away | wrong_player | wrong_line | invented | other>
      CLAIM: <what the turn says that is wrong, one short sentence>
      SOURCE: <quoted source text>
      FIX: <complete replacement turn text, without the speaker label>
      END

      Check every turn's claims one at a time before giving its verdict; do not skim.
    PROMPT

    CONFIRM_PROMPT = <<~PROMPT.freeze
      You are the second reviewer on a sports-show fact-check. A first reviewer flagged one line of dialogue as
      contradicting the source documents. Decide whether the LINE is wrong. Be skeptical: reject the flag if the line
      is supported by the sources under a reasonable reading, or if the reviewer misread the source. Judge the line,
      not the fix: if the line is wrong but the proposed fix adds a detail (a play, a sequence, a reason, a number) the
      sources don't state, the flag is still CONFIRMED and you write a better fix yourself. Also reject any flag
      about a show name, an introduction or sign-off, a "Next Episode" tease, or a date or weekday: the episode is one
      show named "#{ScriptWriter::SHOW_NAME}" and the sources' show directives intentionally don't apply. Note that in a "THIS WEEK AT A GLANCE" row, "Record Entering"
      is the record before the game and "Ranking" is the poll ranking after the week; the CFP table is separate.

      A proposed fix of exactly CUT means delete the line, because it describes players or a team from a different game
      than the lines around it: reply `CONFIRMED` (no FIX line) only if that is really so, otherwise `REJECTED`.

      Answer with nothing but your verdict, no reasoning before it:
      - `CONFIRMED` when the line is wrong and the proposed fix is fine;
      - `CONFIRMED` and, on the next line, `FIX: <complete replacement turn text>` when the line is wrong but the
        proposed fix adds something the sources don't state (change as little of the line as possible);
      - `REJECTED: <reason>` when the line is supported by the sources.
    PROMPT

    def initialize(turns:, source_paths:, model: nil)
      @turns = turns
      @sources = source_paths.map { |path| [ File.basename(path), File.read(path) ] }
      @model = model
    end

    # Returns [issues, corrected_turns].
    def call
      issues = []
      numbered_chunks.each_with_index do |chunk, index|
        $stderr.puts "[factcheck] chunk #{index + 1}/#{numbered_chunks.size}"
        issues.concat(check(chunk))
      end
      issues = issues.uniq(&:turn).reject { |issue| teaser_turn?(turns[issue.turn - 1][:text]) }
      @issue_count = issues.size
      confirmed, @rejected = issues.partition { |issue| confirmed?(issue) }
      fixed, @needs_review = confirmed.partition { |issue| own_words?(issue) }
      @needs_review.each { |issue| issue.claim = "#{issue.claim} (NOT applied: the proposed fix repeats a neighboring turn's wording)" }
      [ fixed, apply(fixed) ]
    end

    # Every flag with the line as written and the fix, for the Export page's fact-check list (factcheck.json).
    def self.issues_json(fixed, turns, needs_review = [], rejected = [])
      fixed.map { |issue| issue.to_h_for(turns, "fixed") } +
        needs_review.map { |issue| issue.to_h_for(turns, "needs_review") } +
        rejected.map { |issue| issue.to_h_for(turns, "rejected") }
    end

    def self.report(fixed, turns, needs_review = [], rejected = [])
      sections = []
      sections << "# Fixed automatically\n\n#{fixed.map { |issue| entry(issue, turns, "Fixed") }.join("\n")}" if fixed.any?
      if needs_review.any?
        sections << "# Needs your call (NOT changed)\n\n#{needs_review.map { |issue| entry(issue, turns, "Suggested fix") }.join("\n")}"
      end
      if rejected.any?
        skipped = rejected.map { |issue| "- Turn #{issue.turn}: #{issue.claim} (not changed: #{issue.rejection})" }
        sections << "# Flagged but NOT changed (second reviewer disagreed)\n\n#{skipped.join("\n")}"
      end
      sections.empty? ? "No issues found.\n" : "#{sections.join("\n\n")}\n"
    end

    def self.entry(issue, turns, fix_label)
      original = turns[issue.turn - 1]
      <<~ENTRY
        ## Turn #{issue.turn} (#{original[:speaker]}) — #{issue.type}
        **Said:** #{original[:text]}
        **Problem:** #{issue.claim}
        **Source:** #{issue.evidence}
        **#{fix_label}:** #{issue.fix}
      ENTRY
    end

    # Flags the second reviewer threw out, kept so the report can show them for a human look.
    attr_reader :rejected

    # Confirmed issues of a judgment-call type, reported but not applied.
    attr_reader :needs_review

    private

    attr_reader :turns, :sources, :model

    def numbered_chunks
      @numbered_chunks ||= turns.each_with_index.map { |turn, index| [ index + 1, turn ] }.each_slice(CHUNK_TURNS).to_a
    end

    def chat
      chat = model ? RubyLLM.chat(model: model) : RubyLLM.chat
      chat.with_instructions(SYSTEM_PROMPT)
    end

    def check(chunk)
      parse(chat.ask(with_sources(check_request(chunk), cache: numbered_chunks.many?)).content, chunk.map(&:first))
    end

    # Second opinion on a single flagged turn, so a misreading by the first pass doesn't rewrite a true statement.
    def confirmed?(issue)
      $stderr.puts "[factcheck] confirming turn #{issue.turn}"
      reply = confirm_chat.ask(with_sources(<<~PROMPT, cache: @issue_count > 1)).content
        Flagged line: #{turns[issue.turn - 1][:text]}
        Reviewer's claim: #{issue.claim}
        Reviewer's source quote: #{issue.evidence}
        Reviewer's proposed fix: #{issue.fix}
      PROMPT
      verdict(issue, reply)
    end

    # The reviewer is told to answer with the verdict alone but sometimes reasons first, so the LAST verdict word in
    # the reply counts (a reply that argued its way to "CONFIRMED" was once read as a rejection).
    def verdict(issue, reply)
      last = reply.scan(/\b(CONFIRMED|REJECTED)\b:?[ \t]*(.*)$/).last
      unless last
        issue.rejection = "the second reviewer gave no verdict: #{reply.strip.truncate(200)}"
        return false
      end

      if last.first == "REJECTED"
        issue.rejection = last.last.presence || "no reason given"
        return false
      end

      issue.rejection = nil
      better = reply[/^FIX:[ \t]*(.+)\z/m, 1]&.strip&.sub(/\A(ARLIS|TY):\s*/, "")&.tr("\n", " ")
      issue.fix = better if better.present?
      true
    end

    def confirm_chat
      chat = model ? RubyLLM.chat(model: model) : RubyLLM.chat
      chat.with_instructions(CONFIRM_PROMPT)
    end

    def sources_block
      sources.map { |name, text| "<source name=\"#{name}\">\n#{text}\n</source>" }.join("\n\n")
    end

    # Every check, and every confirmation, opens with the same sources (close to 30k tokens), so they go in a block of their
    # own that Anthropic caches for 5 minutes, renewed by each call that reads it: the first call pays 1.25x to write it
    # and the rest pay 0.1x. The cache matches from the start of the request, system prompt included, so checks and
    # confirmations each have their own, and anything that varies has to come after the sources. A single call has
    # nothing to share, so it isn't cached. Look for cache_read in the [LLM] log lines.
    def with_sources(request, cache:)
      RubyLLM::Content::Raw.new([
        *RubyLLM::Providers::Anthropic::Content.new(sources_block, cache: cache).value,
        { type: "text", text: request }
      ])
    end

    def check_request(chunk)
      lines = chunk.map { |number, turn| "[#{number}] #{turn[:speaker]}: #{turn[:text]}" }.join("\n")
      <<~PROMPT
        Check these turns of the script (turn numbers are in brackets):

        #{lines}
      PROMPT
    end

    def parse(raw, valid_turns)
      raw.scan(/^ISSUE\s*\n(.*?)^END\s*$/m).filter_map do |(block)|
        fields = block.scan(/^(TURN|TYPE|CLAIM|SOURCE|FIX):[ \t]*(.*?)(?=^(?:TURN|TYPE|CLAIM|SOURCE|FIX):|\z)/m).to_h { |key, value| [ key, value.strip ] }
        turn = fields["TURN"].to_i
        next unless valid_turns.include?(turn) && fields["FIX"].present? && fields["SOURCE"].present?

        Issue.new(turn: turn, type: fields["TYPE"], claim: fields["CLAIM"], evidence: fields["SOURCE"],
                  fix: fields["FIX"].sub(/\A(ARLIS|TY):\s*/, "").tr("\n", " "))
      end
    end

    # A fix replaces one turn, so it must not say what a neighboring turn already says. (A fix once came back as the
    # next turn's text with a correction added, and the hosts read the same lines twice in a row.)
    def own_words?(issue)
      neighbors = turns.each_with_index.select { |_turn, index| (index - (issue.turn - 1)).abs.between?(1, 2) }.map { |turn, _| turn[:text] }
      (spoken_sentences(issue.fix) & neighbors.flat_map { |text| spoken_sentences(text) }).empty?
    end

    def spoken_sentences(text)
      text.split(/(?<=[.!?])\s+/).map { |sentence| sentence.downcase.scan(/[a-z0-9']+/) }.select { |words| words.size >= 7 }.map { |words| words.join(" ") }
    end

    # The hosts' tease of the next episode is not a fact in the sources, so it is never checked or rewritten.
    def teaser_turn?(text)
      text.match?(/\b(next week|later this week)\b/i) && text.match?(/\b(react|recap|reactions|episode|tune in|catch|how (it|they|these games?) (all )?(went|played))/i)
    end

    def apply(issues)
      fixes = issues.to_h { |issue| [ issue.turn, issue.fix ] }
      turns.each_with_index.filter_map do |turn, index|
        fix = fixes[index + 1]
        if fix.nil? then turn
        elsif fix.strip == CUT then nil
        else turn.merge(text: fix)
        end
      end
    end
  end
end
