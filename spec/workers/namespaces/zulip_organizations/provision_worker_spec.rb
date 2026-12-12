# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Namespaces::ZulipOrganizations::ProvisionWorker, feature_category: :groups_and_projects do
  let_it_be(:owner) { create(:user) }
  let_it_be(:group) { create(:group, owners: owner) }

  let(:organization) do
    create(:namespace_zulip_organization, namespace: group, source: :created, status: :pending, created_by: owner)
  end

  it 'marks the organization ready' do
    expect_next_instance_of(Gitlab::Zulip::Client) { |client| expect(client).to receive(:create_organization) }

    described_class.new.perform(organization.id)

    expect(organization.reload).to be_status_ready
  end

  it 'keeps a refusal of Zulip' do
    expect_next_instance_of(Gitlab::Zulip::Client) do |client|
      expect(client).to receive(:create_organization).and_raise(Gitlab::Zulip::Client::Rejected, 'refused')
    end

    described_class.new.perform(organization.id)

    expect(organization.reload).to have_attributes(status: 'failed', last_error: 'refused')
  end

  it 'stays pending and is retried when Zulip cannot be reached' do
    expect_next_instance_of(Gitlab::Zulip::Client) do |client|
      expect(client).to receive(:create_organization).and_raise(Gitlab::Zulip::Client::Error, 'down')
    end

    expect { described_class.new.perform(organization.id) }.to raise_error(Gitlab::Zulip::Client::Error)
    expect(organization.reload).to have_attributes(status: 'pending', last_error: 'down')
  end
end
