# Cover for the season-long shows (see Cover): one panel per coached team with the one number the show is about
# (its win total, record, CFP rank, class rank, ...), read from the same serializer hash the show's markdown is built
# from, so the cover and the episode can't disagree.
module Podcast
  class ShowCover < Cover
    TEMPLATE = File.expand_path("show_cover.html.erb", __dir__)

    SUBHEADS = {
      "win_totals" => "PRESEASON  •  VEGAS OVER/UNDER",
      "roster_breakdown" => "SPRING PRACTICE: WHO'S BUILT TO WIN?",
      "midseason_report_cards" => "GRADING THE FIRST HALF",
      "end_of_season_report_cards" => "GRADING THE FULL SEASON",
      "portal_preview" => "WHO'S LEAVING & WHO'S STAYING?",
      "nsd_breakdown" => "GRADING EVERY SIGNING CLASS"
    }.freeze

    def initialize(spec:, data:, out_path:)
      super(out_path: out_path)
      @spec = spec
      @data = data
    end

    private

    attr_reader :spec, :data

    def eyebrow = spec.per_week? ? "#{spec.year}  •  #{spec.recap_label.upcase}" : "#{spec.year} SEASON"

    def headline = spec.headline.sub(/\A#{spec.year}\s+/, "")

    def subhead
      return SUBHEADS[spec.kind] unless spec.kind == "cfp_rankings_reveal"

      spec.final_rankings? ? "THE PLAYOFF FIELD IS SET" : "WHERE OUR TEAMS STAND"
    end

    def panels
      @panels ||= begin
        rows = spec.kind == "cfp_rankings_reveal" ? data[:coached] : data[:teams]
        colleges = College.where(id: rows.map { |row| college_id(row) }).index_by(&:id)
        rows.filter_map do |row|
          college = colleges[college_id(row)] or next
          team(college).merge(coach: coach_name(row)&.upcase, stat: stat(row))
        end
      end
    end

    def college_id(row) = row.dig(:college, :id) || row[:id]

    def coach_name(row) = row[:coach].is_a?(Hash) ? row[:coach][:name] : row[:coach]

    # { label:, value:, note: } for the panel's big number.
    def stat(row)
      case spec.kind
      when "win_totals"
        { label: "WIN TOTAL", value: row[:vegas_win_total] ? format_line(row[:vegas_win_total]) : "—", note: "OVER / UNDER" }
      when "roster_breakdown"
        ratings = row[:ratings] || {}
        { label: "TEAM OVERALL", value: ratings[:overall].to_s, note: "OFF #{ratings[:offense]}  •  DEF #{ratings[:defense]}" }
      when "midseason_report_cards", "end_of_season_report_cards"
        record = row[:record] || {}
        { label: spec.kind.start_with?("midseason") ? "RECORD SO FAR" : "FINAL RECORD",
          value: "#{record[:wins]}-#{record[:losses]}",
          note: record[:conference_wins] && "#{record[:conference_wins]}-#{record[:conference_losses]} IN CONFERENCE" }
      when "portal_preview"
        summary = row[:summary] || {}
        counts = %i[graduating_seniors declaring_early transferring].map { |key| summary[key].to_i }
        { label: "DEPARTURES", value: counts.sum.to_s, note: "#{counts[0]} GRAD  •  #{counts[1]} EARLY  •  #{counts[2]} PORTAL" }
      when "cfp_rankings_reveal"
        { label: "CFP RANKING", value: row[:rank] ? "##{row[:rank]}" : "NR",
          note: [ row[:record], (row[:seed] && "SEED #{row[:seed]}") ].compact.join("  •  ") }
      when "nsd_breakdown"
        rank = data[:class_comparison]&.find { |entry| entry.dig(:college, :id) == college_id(row) }&.dig(:national_ranking)
        { label: "CLASS RANK", value: rank ? "##{rank}" : "—", note: "#{row[:total_signed].to_i} SIGNED" }
      else
        { label: nil, value: nil, note: nil }
      end
    end
  end
end
