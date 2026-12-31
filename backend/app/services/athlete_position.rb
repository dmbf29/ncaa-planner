# The position an "ATH" recruit really plays, read from his archetype. Most archetypes belong to one position (Dual
# Threat is a QB); the ones several share (Agile, Speed Rusher, Physical Route Runner) are settled by size, against the
# recruits in the same pool who have that archetype and a real position.
#
# Positions a coach moves players between freely (the line, the two ends, the linebackers) come back together: the
# archetype can't tell a left guard from a right one, so the caller picks among them.
class AthletePosition
  INTERCHANGEABLE = [ %w[LT LG C RG RT], %w[LEDG REDG], %w[MIKE SAM WILL] ].freeze
  MIN_SPREAD = 1.0 # so a group that's all one size doesn't divide by zero

  # recruits: the whole pool, as RecruitPool#all gives it.
  def initialize(recruits)
    known = recruits.reject { |r| r[:position] == "ATH" || r[:archetype].blank? || !r[:height_inches] || !r[:weight_lbs] }
    @profiles = known.group_by { |r| r[:archetype] }.transform_values do |same|
      same.group_by { |r| group_of(r[:position]) }.transform_values do |rows|
        %i[height_inches weight_lbs].to_h { |field| [ field, spread(rows.map { |r| r[field] }) ] }
      end
    end
  end

  # The position codes he fits, or [] when his archetype isn't one the pool knows.
  def call(recruit)
    groups = @profiles[recruit[:archetype]] || {}
    return groups.keys.first || [] if groups.size < 2
    return [] unless recruit[:height_inches] && recruit[:weight_lbs]

    groups.min_by do |_, sizes|
      sizes.sum { |field, (mean, deviation)| ((recruit[field] - mean) / deviation)**2 + 2 * Math.log(deviation) }
    end.first
  end

  private

  def group_of(position)
    INTERCHANGEABLE.find { |group| group.include?(position) } || [ position ]
  end

  def spread(values)
    mean = values.sum.to_f / values.size
    [ mean, [ Math.sqrt(values.sum { |v| (v - mean)**2 } / values.size), MIN_SPREAD ].max ]
  end
end
