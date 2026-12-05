module Scheduling
  # The college fields every scheduling screen shows: name, short name for small tiles, and logo.
  module CollegeJson
    def self.call(college)
      { id: college.id, name: college.name, abbrev: college.abbrev, logo_url: (college.logo.url if college.logo.attached?) }
    end
  end
end
