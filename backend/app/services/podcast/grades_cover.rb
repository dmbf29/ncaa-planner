# Cover for the report card shows (see Cover): a table with a row per coached team (logo, record) and a column per
# host, under his photo, with the letter grade he gave it in the episode (HostGrades). Records come from the episode's own
# source document, not today's data: a cover drawn again weeks later must still show the record that was graded.
module Podcast
  class GradesCover < ShowCover
    TEMPLATE = File.expand_path("grades_cover.html.erb", __dir__)

    def initialize(grades:, recap_path:, **)
      super(**)
      @grades = grades
      @recap_path = recap_path
    end

    private

    def hosts
      HostGrades::HOSTS.map do |name|
        photo = File.join(HOSTS_DIR, "#{name.downcase}.png")
        { name: name, photo: File.exist?(photo) && file_url(photo) }
      end
    end

    def rows
      data[:teams].map { |row| row.dig(:college, :name) }.zip(panels).filter_map do |name, panel|
        panel&.merge(record: records.fetch(name, panel[:stat][:value]), grades: @grades.fetch(name).values_at(*HostGrades::HOSTS))
      end
    end

    # { "UL Monroe" => "6-0" }, from each team's "## 📋 UL Monroe (Coach: ...)" section and its "**Record:** 6-0" line.
    def records
      @records ||= File.read(@recap_path).split(/^## /).filter_map do |section|
        name = section[/\A📋 (.+?) \(Coach:/, 1]
        record = section[/^\*\*Record:\*\* (\d+-\d+)/, 1]
        [ name, record ] if name && record
      end.to_h
    end

    # "B+" as its letter and its sign (a true minus, which lines up with the plus).
    def letter_and_sign(grade) = [ grade[0], grade[1..].tr("-", "−") ]
  end
end
