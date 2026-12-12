# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Namespaces::ZulipOrganizations::CreateService, feature_category: :groups_and_projects do
  let_it_be(:owner) { create(:user) }
  let_it_be(:group) { create(:group, path: 'acme', owners: owner) }

  subject(:result) { described_class.new(group: group, current_user: owner).execute }

  before do
    allow(Gitlab::Zulip::Config).to receive(:settings)
      .and_return('host_pattern' => 'zulip.{}.example.com', 'api_url' => 'https://zulip.example.com/api', 'secret' => 's')
  end

  it 'records the organization and queues its creation' do
    expect(Namespaces::ZulipOrganizations::ProvisionWorker).to receive(:perform_async)

    expect(result).to be_success
    expect(group.reload.zulip_organization).to have_attributes(url: 'https://zulip.acme.example.com',
      source: 'created', status: 'pending')
  end

  it 'is refused when the instance has no Zulip' do
    allow(Gitlab::Zulip::Config).to receive(:settings).and_return({})

    expect(result.reason).to eq(:invalid)
  end
end
