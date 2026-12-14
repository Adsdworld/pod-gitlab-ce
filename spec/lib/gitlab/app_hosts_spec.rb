# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Gitlab::AppHosts, feature_category: :deployment_management do
  let(:directory) { Dir.mktmpdir }

  before do
    stub_const("#{described_class}::DIRECTORY", directory)
  end

  after do
    FileUtils.remove_entry(directory)
  end

  it 'adds a group once, one name by line' do
    described_class.add('first')
    described_class.add('second')
    described_class.add('first')

    expect(File.read(File.join(directory, 'groups')).split).to eq(%w[first second])
  end

  it 'does nothing without the volume' do
    stub_const("#{described_class}::DIRECTORY", File.join(directory, 'missing'))

    expect { described_class.add('first') }.not_to raise_error
  end
end
