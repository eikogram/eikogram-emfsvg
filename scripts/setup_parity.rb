# frozen_string_literal: true

require "fileutils"
require "rbconfig"
require "tmpdir"
require_relative "../spec/support/parity_corpus"
require_relative "support/portable_font_inputs"

# Provision external test data only on explicit request. Specs never download it.
class ParitySetup
  Corpus = Eikogram::Emfsvg::SpecSupport::ParityCorpus
  REPOSITORY = "https://github.com/eikogram/eikogram-emf-ruby.git"

  def initialize(directory: Corpus::LOCAL_DIRECTORY, manifest: Corpus::MANIFEST_PATH, project: Corpus::PROJECT_ROOT)
    @directory = directory
    @paths = Corpus.setup_paths(directory)
    @root = @paths.fetch("EMF_FIXTURE_ROOT")
    @contract = @paths.fetch("EMFSVG_FONT_CONTRACT")
    @corpus = Corpus.new(root: @root, manifest_path: manifest, project_root: project)
  end

  def run(corpus_only: false)
    FileUtils.mkdir_p(@directory)
    checkout unless File.exist?(@root)
    @corpus.verify!
    return @paths.slice("EMF_FIXTURE_ROOT") if corpus_only

    qualify_fonts
    @paths
  end

  private

  def checkout
    pin = @corpus.manifest.fetch("provenance").fetch("corpus")
    revision = pin.fetch("revision")
    raise "Unexpected corpus repository" unless pin.fetch("repository") == REPOSITORY
    raise "Expected a full lowercase corpus SHA" unless /\A[0-9a-f]{40}\z/.match?(revision)

    Dir.mktmpdir("checkout-", @directory) do |stage|
      root = File.join(stage, "corpus")
      system("git", "init", "--quiet", root, exception: true)
      system("git", "-C", root, "fetch", "--quiet", "--depth", "1", REPOSITORY, revision, exception: true)
      system("git", "-C", root, "-c", "core.autocrlf=false", "checkout", "--quiet", "--detach", revision,
             exception: true)
      File.rename(root, @root)
    end
  end

  def qualify_fonts
    unless File.exist?(@contract)
      options = { "staging_directory" => @directory, "corpus_root" => @root,
                  "output_directory" => File.join(@directory, "qualified"), "contract_path" => @contract }
      PortableFontInputs.new(options).provision
    end
    system(RbConfig.ruby, File.join(__dir__, "qualify_fonts.rb"), @contract, "--ruby-only", exception: true)
  end
end

if $PROGRAM_NAME == __FILE__
  unless ARGV.empty? || ARGV == ["--corpus-only"]
    abort "Usage: bundle exec ruby scripts/setup_parity.rb [--corpus-only]"
  end

  begin
    directory = if ENV.key?("GITHUB_ENV")
                  File.expand_path("emfsvg-parity", ENV.fetch("RUNNER_TEMP"))
                else
                  ParitySetup::Corpus::LOCAL_DIRECTORY
                end
    paths = ParitySetup.new(directory: directory).run(corpus_only: ARGV.include?("--corpus-only"))
    paths.each { |key, path| puts "#{key}=#{path}" }
    if ENV.key?("GITHUB_ENV")
      File.open(ENV.fetch("GITHUB_ENV"), "a") { |file| paths.each { |key, path| file.puts "#{key}=#{path}" } }
    end
  rescue StandardError => e
    abort "Parity setup failed: #{e.message}"
  end
end
