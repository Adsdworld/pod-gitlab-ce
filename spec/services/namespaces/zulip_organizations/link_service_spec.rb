# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Namespaces::ZulipOrganizations::LinkService, feature_category: :groups_and_projects do
  let_it_be(:owner) { create(:user) }
  let_it_be(:maintainer) { create(:user) }
  let_it_be(:group) { create(:group, owners: owner, maintainers: maintainer) }

  let(:user) { owner }
  let(:url) { 'https://zulip.example.com' }

  subject(:result) { described_class.new(group: group, current_user: user, params: { url: url }).execute }

  it 'links the organization' do
    expect(result).to be_success
    expect(group.reload.zulip_organization).to have_attributes(url: url, source: 'linked', status: 'ready')
  end

  context 'when the user is not an owner' do
    let(:user) { maintainer }

    it 'is refused' do
      expect(result.reason).to eq(:forbidden)
      expect(group.reload.zulip_organization).to be_nil
    end
  end

  context 'when the address is invalid' do
    let(:url) { 'zulip' }

    it 'returns the error' do
      expect(result.reason).to eq(:invalid)
    end
  end
end
