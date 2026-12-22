# frozen_string_literal: true

require "bundler/gem_tasks"
require "rspec/core/rake_task"
require "rubocop/rake_task"

RSpec::Core::RakeTask.new(:spec)
RuboCop::RakeTask.new

namespace :coverage do
  desc "Write the EMF→SVG coverage report (rake coverage:emf[PATH], default tmp/coverage/emf_to_svg.json)"
  task :emf, [:path] do |_task, args|
    load File.expand_path("scripts/coverage_report.rb", __dir__)
    path = args[:path] || Eikogram::Emfsvg::CoverageReport::DEFAULT_OUTPUT
    Eikogram::Emfsvg::CoverageReport.write(path)
    puts "Wrote #{path}"
  rescue Eikogram::Emfsvg::SpecSupport::ParityCorpus::SetupError => e
    abort e.message
  end
end

task default: %i[spec rubocop]
