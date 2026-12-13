# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Namespaces::AgentFleets::CreateService, feature_category: :groups_and_projects do
  let_it_be(:maintainer) { create(:user) }
  let_it_be(:developer) { create(:user) }
  let_it_be_with_reload(:group) { create(:group, maintainers: maintainer, developers: developer) }

  let(:current_user) { maintainer }
  let(:params) { {} }

  subject(:result) { described_class.new(group: group, current_user: current_user, params: params).execute }

  it 'saves a pending fleet and provisions it' do
    expect(Namespaces::AgentFleets::ProvisionWorker).to receive(:perform_async)

    expect(result).to be_success
    expect(result.payload[:fleet]).to be_status_pending
  end

  context 'with a developer' do
    let(:current_user) { developer }

    it { expect(result.reason).to eq(:forbidden) }
  end

  context 'with another provider' do
    let(:params) { { provider: 'gemini' } }

    it { expect(result.reason).to eq(:invalid) }
  end

  context 'when a name is taken' do
    before do
      create(:project, path: 'agents', group: group)
    end

    it { expect(result.message).to include('agents') }
  end
end
