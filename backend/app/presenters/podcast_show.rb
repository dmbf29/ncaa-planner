# Shared "show bible" for the dynasty podcast — host personas, ground rules,
# opening script, and tone that both Markdown presenters prepend as a
# system-instruction block for the LLM generating the episode. Single-sourced
# here so the branding/hosts only need updating in one place.
module PodcastShow
  HOSTS = [
    {
      name: "Arlis Boardingham",
      style: "Narrative-driven, big-picture, emotional, former Heisman winning tight end at Bowling Green."
    },
    {
      name: "Ty Simpson",
      style: "Stat-driven, analytical, tactical, expert analyst, former college quarterback at Western Michigan."
    }
  ].freeze

  RULES = [
    "NEVER use video game terminology (call human coaches \"the rivals\", NOT \"users\"). " \
    "Frame everything as real college football with national stakes.",
    "NEVER call this a \"simulation,\" \"sim,\" \"dynasty,\" \"dynasty mode,\" \"franchise mode,\" or a \"game\" " \
    "being played by someone. As far as the broadcast is concerned, every result and projection here is real — " \
    "this is an actual season of college football that is actually happening, full stop."
  ].freeze

  # Every kickoff time on the shows is Eastern (see config.time_zone). Presenters and the schedule convert to
  # this explicitly rather than trusting the process's zone, so a stale or differently configured server can't
  # print the wrong clock.
  TIME_ZONE = ActiveSupport::TimeZone["Eastern Time (US & Canada)"]

  TONE = "Energetic, sharp, humorous ESPN-style studio show banter.".freeze

  module_function

  def host_first_names
    HOSTS.map { |host| host[:name].split.first }
  end

  def directive_lines(show_name:)
    lines = []
    lines << "# 🎙️ SHOW DIRECTIVE & SYSTEM INSTRUCTIONS"
    lines << "> **CRITICAL INSTRUCTIONS FOR AUDIO HOSTS (DO NOT READ ALOUD):**"
    lines << "> - **Podcast Name:** \"#{show_name}\""
    HOSTS.each_with_index { |host, index| lines << "> - **Host #{index + 1}:** #{host[:name]} (#{host[:style]})" }
    lines << "> - **Rules:** #{RULES.join(' ')}"
    lines << "> - **Tone:** #{TONE}"
    lines << ""
    lines
  end

  # Scripted first 30 seconds so the hosts self-introduce and say the show
  # name instead of rambling into vague framing, per listener feedback.
  def opening_script_lines(show_name:, framing_hint:)
    narrator, co_host = HOSTS

    lines = []
    lines << "## 🎬 MANDATORY SHOW OPENING (FIRST 30 SECONDS)"
    lines << "> **You MUST start the audio episode following this exact structure:**"
    lines << "> 1. **#{narrator[:name].split.first}:** Opens with a brief, cinematic line setting the stakes for " \
             "#{framing_hint}, then says: *\"Welcome back to #{show_name}, I'm #{narrator[:name]}...\"*"
    lines << "> 2. **#{co_host[:name].split.first}:** Follows up immediately with: *\"...and I'm #{co_host[:name]}.\"*"
    lines << "> 3. Do NOT skip these self-introductions or the show name under any circumstances."
    lines << ""
    lines
  end

  def run_of_show_lines(segments)
    lines = [ "## 📺 TODAY'S BROADCAST RUN-OF-SHOW" ]
    segments.each_with_index { |segment, index| lines << "- **Segment #{index + 1}:** #{segment}" }
    lines << ""
    lines
  end

  # A PlayerSeasonStats line ("17/28, 184 yds, 1 TD, 0 INT; 15 carries for 35 yds (2.3), 1 TD in 2 games"). Without
  # games_played (one game's line) it stops before the "in N games".
  def stat_text(stats)
    return nil unless stats

    parts = []
    passing = stats[:passing]
    parts << "#{passing[:completions]}/#{passing[:attempts]}, #{passing[:yards]} yds, #{passing[:tds]} TD, #{passing[:interceptions]} INT" if passing
    rushing = stats[:rushing]
    parts << "#{rushing[:carries]} carries for #{rushing[:yards]} yds (#{rushing[:avg]}), #{rushing[:tds]} TD" if rushing
    receiving = stats[:receiving]
    parts << "#{receiving[:receptions]} catches for #{receiving[:yards]} yds, #{receiving[:tds]} TD" if receiving
    defense = stats[:defense]
    parts << "#{defense[:tackles].to_i} tackles, #{defense[:tfl].to_f} TFL, #{defense[:sacks].to_f} sacks, #{defense[:interceptions].to_i} INT" if defense
    return nil if parts.empty?

    games = stats[:games_played]
    games ? "#{parts.join('; ')} in #{games} #{games == 1 ? 'game' : 'games'}" : parts.join("; ")
  end
end
