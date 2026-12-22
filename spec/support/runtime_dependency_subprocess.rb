# frozen_string_literal: true

if $PROGRAM_NAME == __FILE__
  require "bundler/setup"
  require "eikogram-emf"
  require "json"
  require "open3"

  lockfile, expected_revision, expected_remote = ARGV
  locked = Bundler::LockfileParser.new(Bundler.read_file(lockfile)).specs.find { |spec| spec.name == "eikogram-emf" }
  source = locked&.source
  loaded = Gem.loaded_specs.fetch("eikogram-emf")
  loaded_source = loaded.source
  if expected_remote == "https://rubygems.org"
    unless source.is_a?(Bundler::Source::Rubygems) && source.remotes.map(&:to_s).include?("#{expected_remote}/") &&
           locked.version.to_s == "0.2.1"
      abort "eikogram-emf lock source must be #{expected_remote} at version 0.2.1"
    end
    unless loaded_source.is_a?(Bundler::Source::Rubygems) && loaded.version == locked.version
      abort "loaded eikogram-emf does not match the locked release"
    end
    # The renamed gem does not carry the old gem's emf_revision metadata.
    # Verify it when present; otherwise the lock/load version match is the contract.
    actual = loaded.metadata["emf_revision"]
    if actual && actual != expected_revision
      abort "loaded eikogram-emf revision #{actual.inspect} differs from #{expected_revision}"
    end
  else
    unless source.is_a?(Bundler::Source::Git) && source.uri == expected_remote &&
           source.revision == expected_revision && source.ref == expected_revision
      abort "eikogram-emf lock source must be #{expected_remote} at full ref/revision #{expected_revision}"
    end
    unless loaded_source.is_a?(Bundler::Source::Git) && loaded_source.uri == expected_remote
      abort "loaded eikogram-emf is not from #{expected_remote}"
    end
    actual, error, status = Open3.capture3("git", "-C", loaded.full_gem_path, "rev-parse", "HEAD")
    unless status.success? && actual.strip == expected_revision
      abort "loaded eikogram-emf revision #{actual.strip.inspect} differs from #{expected_revision}: #{error.strip}"
    end
  end
  feature = $LOADED_FEATURES.find { |path| path.end_with?("/eikogram-emf.rb") }
  unless feature && File.realpath(feature) == File.realpath(File.join(loaded.full_gem_path, "lib/eikogram-emf.rb"))
    abort "eikogram-emf entry point was not loaded from the pinned checkout: " \
          "expected #{File.join(loaded.full_gem_path, 'lib/eikogram-emf.rb').inspect}, " \
          "candidates #{$LOADED_FEATURES.grep(/eikogram-emf\.rb\z/).inspect}"
  end
  puts JSON.generate("revision" => actual&.strip, "version" => loaded.version.to_s, "remote" => expected_remote,
                     "gem_path" => loaded.full_gem_path, "entry_point" => feature)
end
