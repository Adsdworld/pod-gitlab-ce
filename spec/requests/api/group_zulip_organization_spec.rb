# frozen_string_literal: true

require 'spec_helper'

RSpec.describe API::GroupZulipOrganization, feature_category: :groups_and_projects do
  let_it_be(:owner) { create(:user) }
  let_it_be(:member) { create(:user) }
  let_it_be(:group) { create(:group, :private, owners: owner, developers: member) }

  let(:path) { "/groups/#{group.id}/zulip_organization" }

  it 'lets an owner link, and a member read' do
    put api(path, owner), params: { url: 'https://zulip.example.com' }
    expect(response).to have_gitlab_http_status(:ok)

    get api(path, member)
    expect(json_response['url']).to eq('https://zulip.example.com')
  end

  it 'refuses the change of a member' do
    put api(path, member), params: { url: 'https://zulip.example.com' }

    expect(response).to have_gitlab_http_status(:forbidden)
  end

  it 'unlinks' do
    create(:namespace_zulip_organization, namespace: group)

    delete api(path, owner)

    expect(response).to have_gitlab_http_status(:no_content)
    expect(group.reload.zulip_organization).to be_nil
  end
end
