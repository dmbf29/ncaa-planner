require "json"
require "digest"

# The letter grade each host gave each coached team in a report card show, read out of the reviewed script by Claude
# (the hosts phrase them too many ways to match by pattern, and mention each other's grades and hypothetical ones).
# grades.json in the episode's folder keeps them with a digest of the script they came from, so an unchanged script is
# never read twice and an edited one always is.
module Podcast
  class HostGrades
    class Error < StandardError; end

    FILE = "grades.json"
    HOSTS = %w[ARLIS TY].freeze
    GRADE = /\A(?:[A-D][+-]?|F)\z/
    INSTRUCTIONS = <<~TEXT.freeze
      You read a football podcast script in which two hosts, ARLIS and TY, each give every team a letter grade. Report
      the grade each host personally gives each team for this season so far (or the finished season).

      - Only count a host's own grade, from his own lines. A host often repeats or teases the other host's grade.
      - Ignore grades a team could move to later, grades from other seasons, and grades for one unit (offense, defense).
      - If a host changes his mind about his grade, report the one he ends on.
      - "A minus" and "A-minus" are "A-"; "B-plus" is "B+"; a "solid" or "straight" A is "A".
      - Use null when a host never gives that team a grade. Never guess.

      Reply with only a JSON object, using the team names exactly as given:
      {"<team>": {"ARLIS": "A-", "TY": "B+"}}
    TEXT

    def initialize(dir:, teams:, model: nil)
      @dir = dir
      @teams = teams
      @model = model
    end

    # False once the script (or the list of teams) has changed since the grades were read, or if they never were.
    def current? = saved.present? && saved["digest"] == digest

    # { "Marshall" => { "ARLIS" => "B", "TY" => "C+" } }; a grade is nil when the host never gave one.
    def call
      return saved["grades"] if current?

      grades = read
      File.write(file, JSON.pretty_generate(digest: digest, grades: grades))
      @saved = nil
      grades
    end

    private

    def file = File.join(@dir, FILE)

    def script = @script ||= File.read(File.join(@dir, "script.checked.txt"))

    def digest = @digest ||= Digest::SHA256.hexdigest([ script, *@teams.sort ].join("\n"))

    def saved
      @saved ||= File.exist?(file) ? JSON.parse(File.read(file)) : {}
    rescue JSON::ParserError
      {}
    end

    # One retry, told what was wrong with the first reply.
    def read
      chat = Llm.chat(@model).with_instructions(INSTRUCTIONS)
      request = "<teams>\n#{@teams.join("\n")}\n</teams>\n\n<script>\n#{script}\n</script>"
      2.times do |attempt|
        grades = parse(chat.ask(request).content)
        return grades
      rescue Error => e
        raise if attempt.positive?

        request = "That reply can't be used: #{e.message}. Reply again with only the JSON object."
      end
    end

    def parse(reply)
      data = JSON.parse(reply[/\{.*\}/m].to_s)
      @teams.index_with do |name|
        given = data[name]
        raise Error, "#{name} is missing" unless given.is_a?(Hash)

        HOSTS.index_with do |host|
          raise Error, "#{name} has no #{host} entry" unless given.key?(host)

          grade = given[host]&.to_s&.strip&.tr("−–", "--")
          raise Error, "#{grade.inspect} isn't a letter grade" unless grade.nil? || grade.match?(GRADE)

          grade
        end
      end
    rescue JSON::ParserError
      raise Error, "it isn't valid JSON"
    end
  end
end
