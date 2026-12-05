namespace :scheduling do
  desc "Clear coaches' non-conference picks (and any games/byes a confirm made) for a season, or one team with TEAM=name"
  task :reset_picks, [ :season_id ] => :environment do |_task, args|
    season = args[:season_id] ? Season.find(args[:season_id]) : Season.order(:year).last
    scope = season.college_seasons.where.not(coach_id: nil).includes(:college)
    scope = scope.joins(:college).where("colleges.name ILIKE ?", "%#{ENV['TEAM']}%") if ENV["TEAM"].present?
    abort "No coached team matches #{ENV['TEAM'].inspect}." if scope.empty?

    scope.each do |college_season|
      picks = college_season.schedule_picks.count
      Scheduling::PickRules.new(college_season).reset!
      puts "#{college_season.college.name}: cleared #{picks} pick#{'s' unless picks == 1}"
    end
  end
end
