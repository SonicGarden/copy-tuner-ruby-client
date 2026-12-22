require 'spec_helper'

describe CopyTunerClient do
  before do
    allow(described_class.configuration).to receive_messages(cache: 'cache', client: 'client')
  end

  it 'delegates cache to the configuration object' do
    expect(described_class.cache).to eq('cache')
    expect(described_class.configuration).to have_received(:cache).once
  end

  it 'delegates client to the configuration object' do
    expect(described_class.client).to eq('client')
    expect(described_class.configuration).to have_received(:client).once
  end

  describe '.configure' do
    it 'yields and save a configuration when configuring' do
      yielded_configuration = nil

      described_class.configure(apply: false) do |config|
        yielded_configuration = config
      end

      expect(yielded_configuration).to be_a(CopyTunerClient::Configuration)
      expect(described_class.configuration).to eq(yielded_configuration)
    end

    it 'does not apply the configuration when asked not to' do
      logger = FakeLogger.new
      described_class.configure(apply: false) { |config| config.logger = logger }
      expect(described_class.configuration).not_to be_applied
      expect(logger.entries[:info]).to be_empty
    end

    it 'does not remove existing config options when configuring twice' do
      first_config = nil

      described_class.configure(apply: false) do |config|
        first_config = config
      end

      described_class.configure(apply: false) do |config|
        expect(config).to eq(first_config)
      end
    end

    it 'ブロック内で明示指定した middleware_position が既定値より優先される' do
      stub_const('Warden::Manager', Class.new)
      stub_const('Devise', Module.new)
      other = Class.new

      described_class.configure(apply: false) do |config|
        config.middleware_position = { before: other }
      end

      expect(described_class.configuration.middleware_position).to eq({ before: other })
    end
  end
end
