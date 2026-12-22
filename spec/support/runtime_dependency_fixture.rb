# frozen_string_literal: true

require "open3"
require "rbconfig"
require "tmpdir"
require "json"

module Eikogram
  module Emfsvg
    module SpecSupport
      module RuntimeDependencyFixture
        RUNTIME_REVISION = "2af82ffaf73640f0042070f02c099edf41f61eba"
        RUNTIME_REMOTE = "https://github.com/eikogram/eikogram-emf-ruby.git"
        LOCKFILE = File.expand_path("../../Gemfile.lock", __dir__)

        def runtime_dependency_observation(lockfile: LOCKFILE, revision: RUNTIME_REVISION,
                                           remote: "https://rubygems.org", load_path: nil)
          ruby_options = load_path ? ["-I", load_path] : []
          Open3.capture3({ "EMF_FIXTURE_ROOT" => "/unavailable/emf-corpus" }, RbConfig.ruby,
                         *ruby_options, File.join(__dir__, "runtime_dependency_subprocess.rb"),
                         lockfile, revision, remote)
        end

        def with_runtime_dependency_lock(revision: RUNTIME_REVISION, remote: RUNTIME_REMOTE)
          Dir.mktmpdir("runtime-dependency") do |directory|
            lockfile = File.join(directory, "Gemfile.lock")
            contents = File.read(LOCKFILE).sub(/^    eikogram-emf \(0\.2\.1\)\n/, "")
            git = "GIT\n  remote: #{remote}\n  revision: #{revision}\n  ref: #{revision}\n  " \
                  "specs:\n    eikogram-emf (0.2.1)\n\n"
            contents = git + contents
            File.write(lockfile, contents)
            yield lockfile
          end
        end

        def with_runtime_dependency_version(version)
          Dir.mktmpdir("runtime-dependency-version") do |directory|
            lockfile = File.join(directory, "Gemfile.lock")
            contents = File.read(LOCKFILE).sub(/^    eikogram-emf \(0\.2\.1\)\n/,
                                               "    eikogram-emf (#{version})\n")
            File.write(lockfile, contents)
            yield lockfile
          end
        end
      end
    end
  end
end
