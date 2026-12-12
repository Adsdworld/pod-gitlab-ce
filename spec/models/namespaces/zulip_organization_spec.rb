# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Namespaces::ZulipOrganization, feature_category: :groups_and_projects do
  subject(:organization) { build(:namespace_zulip_organization) }

  it { is_expected.to belong_to(:namespace).class_name('Group') }

  %w[https://zulip.example.com https://chat.example.co.uk/path].each do |value|
    it { is_expected.to allow_value(value).for(:url) }
  end

  ['', 'zulip.example.com', 'http://zulip.example.com', 'https://user:secret@zulip.example.com',
    'https://zulip.example.com/?a=1', "https://#{'a' * 250}.com"].each do |value|
    it { is_expected.not_to allow_value(value).for(:url) }
  end

  it 'stores the address without spaces around it and without a final slash' do
    organization.url = ' https://zulip.example.com/ '

    expect(organization.url).to eq('https://zulip.example.com')
  end

  it 'is refused for a subgroup' do
    organization.namespace = build(:group, :nested)

    expect(organization).not_to be_valid
  end
end
