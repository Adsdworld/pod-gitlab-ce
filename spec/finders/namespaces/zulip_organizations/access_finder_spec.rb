# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Namespaces::ZulipOrganizations::AccessFinder, feature_category: :groups_and_projects do
  let_it_be(:user) { create(:user) }
  let_it_be(:owned) { create(:group, owners: user) }
  let_it_be(:joined) { create(:group, developers: user) }
  let_it_be(:other) { create(:group) }

  subject(:access) { described_class.new(user).execute }

  before_all do
    [owned, joined, other].each do |group|
      create(:namespace_zulip_organization, namespace: group, source: :created, status: :ready)
    end
  end

  it 'gives the role of the user in the organizations of their groups' do
    expect(access).to contain_exactly(
      { url: owned.zulip_organization.url, role: 'owner' },
      { url: joined.zulip_organization.url, role: 'member' }
    )
  end

  it 'does not make an administrator the owner of a group they only develop' do
    user.update!(admin: true)

    expect(access).to include({ url: joined.zulip_organization.url, role: 'member' })
  end

  it 'ignores an address that was linked by hand' do
    owned.zulip_organization.update!(source: :linked)

    expect(access.pluck(:url)).to eq([joined.zulip_organization.url])
  end
end
