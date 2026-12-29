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

namespace :coverage do
  desc "Count pinned corpus EMF records into docs/coverage/emf_records.json (requires EMF_FIXTURE_ROOT)"
  task :report do
    $LOAD_PATH.unshift(File.expand_path("lib", __dir__))
    require "eikogram/emfsvg"
    require_relative "spec/support/parity_corpus"

    paths = Eikogram::Emfsvg::SpecSupport::ParityCorpus.new.source_paths
    json = Eikogram::Emfsvg::Coverage.render_files(paths)
    File.write(File.expand_path(Eikogram::Emfsvg::Coverage::REPORT_PATH, __dir__), json)
  end
end
