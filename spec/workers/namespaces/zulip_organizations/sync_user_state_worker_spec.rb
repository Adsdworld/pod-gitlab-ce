# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Namespaces::ZulipOrganizations::SyncUserStateWorker, feature_category: :user_management do
  let_it_be(:user) { create(:user, :blocked) }

  before do
    allow(Gitlab::Zulip::Config).to receive(:enabled?).and_return(true)
  end

  it 'deactivates the accounts of a blocked user' do
    expect_next_instance_of(Gitlab::Zulip::Client) do |client|
      expect(client).to receive(:set_user_state).with(email: user.email, active: false)
    end

    described_class.new.perform(user.id, user.email)
  end
end
