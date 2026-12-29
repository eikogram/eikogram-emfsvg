# frozen_string_literal: true

require "spec_helper"
require_relative "../scripts/setup_parity"
require_relative "../scripts/support/font_qualification"

RSpec.describe ParitySetup do
  include Eikogram::Emfsvg::SpecSupport::ParityInventoryFixture
  include Eikogram::Emfsvg::SpecSupport::FontQualificationFixture

  it "prepares the pinned checkout and qualified fonts for CI and local specs, then rechecks both offline" do
    with_parity_inventory do |root, project, manifest, data|
      stub_const("ParitySetup::REPOSITORY", root)
      data.fetch("provenance").fetch("corpus")["repository"] = root
      File.write(manifest, YAML.dump(data))
      directory = File.join(project, "parity")
      setup = described_class.new(directory: directory, project: project, manifest: manifest)
      corpus = File.join(directory, "corpus")
      contract = File.join(directory, "contract.json")
      expect(setup.run(corpus_only: true)).to eq("EMF_FIXTURE_ROOT" => corpus)
      expect(File).not_to exist(contract)

      options = { "corpus_root" => corpus, "staging_directory" => directory,
                  "output_directory" => File.join(directory, "qualified"), "contract_path" => contract }
      provisioner = PortableFontInputs.new(options)
      expect(PortableFontInputs).to receive(:new).with(options).once.and_return(provisioner)
      expect(provisioner).to receive(:provision).once do
        File.write(contract, JSON.generate(options.merge(qualification_contract(directory))))
      end
      paths = nil
      expect { paths = setup.run }.to output(/ruby_vectors/).to_stdout_from_any_process
      expect(paths).to eq("EMF_FIXTURE_ROOT" => corpus, "EMFSVG_FONT_CONTRACT" => contract)
      expect { setup.run }.to output(/ruby_vectors/).to_stdout_from_any_process
      local = {}
      described_class::Corpus.use_local_defaults(local, directory: directory)
      expect(local).to eq(paths)
      expect(FontQualification.for_corpus(local.fetch("EMFSVG_FONT_CONTRACT")).ruby_vectors.size).to eq(5)

      File.write(File.join(corpus, data.fetch("fixtures").first.dig("source", "path")), "changed")
      expect { setup.run }.to raise_error(described_class::Corpus::SetupError, /SHA-256/)
    end
  end

  it "leaves absent paths unset and respects explicit overrides" do
    Dir.mktmpdir do |directory|
      local = {}
      described_class::Corpus.use_local_defaults(local, directory: directory)
      expect(local).to be_empty
      expect { FontQualification.for_corpus(nil) }.to raise_error(%r{bundle exec ruby scripts/setup_parity\.rb})

      Dir.mkdir(File.join(directory, "corpus"))
      File.write(File.join(directory, "contract.json"), "{}")
      overrides = { "EMF_FIXTURE_ROOT" => "explicit", "EMFSVG_FONT_CONTRACT" => "other.json" }
      local = overrides.dup
      described_class::Corpus.use_local_defaults(local, directory: directory)
      expect(local).to eq(overrides)
    end
  end
end
