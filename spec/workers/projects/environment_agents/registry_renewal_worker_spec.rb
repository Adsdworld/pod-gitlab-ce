# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Projects::EnvironmentAgents::RegistryRenewalWorker, feature_category: :groups_and_projects do
  let_it_be(:platform) { create(:project, :repository) }
  let_it_be(:project) { create(:project, :repository) }

  let!(:record) { create(:project_environment_agent, project: project, environment_slug: 'production', status: :ready) }

  before do
    allow(Gitlab::EnvironmentAgent::Cluster).to receive(:platform_project).and_return(platform)
    allow(Gitlab::Auth::CurrentUserMode).to receive(:bypass_session!).and_yield
    allow(Projects::EnvironmentAgents::RegistryTokenService).to receive(:check_references)
  end

  it 'renews the token of an environment which is due' do
    expect_next_instance_of(Projects::EnvironmentAgents::RegistryTokenService) do |service|
      expect(service).to receive(:renew)
    end

    described_class.new.perform
  end

  it 'leaves an environment alone while its token is valid' do
    allow(Projects::EnvironmentAgents::RegistryTokenService).to receive(:due?).and_return(false)
    expect(Projects::EnvironmentAgents::RegistryTokenService).not_to receive(:new)

    described_class.new.perform
  end

  it 'goes on with the other environments when one fails' do
    other = create(:project_environment_agent, project: create(:project, :repository), environment_slug: 'demo',
      status: :ready)
    calls = []
    allow(Projects::EnvironmentAgents::RegistryTokenService).to receive(:new) do |rec, **|
      calls << rec.id
      instance_double(Projects::EnvironmentAgents::RegistryTokenService).tap do |service|
        allow(service).to receive(:renew).and_raise(StandardError, 'boom')
      end
    end

    expect { described_class.new.perform }.not_to raise_error
    expect(calls).to contain_exactly(record.id, other.id)
  end

  it 'checks the references to the image pull secret, also when no token is due' do
    allow(Projects::EnvironmentAgents::RegistryTokenService).to receive(:due?).and_return(false)
    expect(Projects::EnvironmentAgents::RegistryTokenService).to receive(:check_references)
      .with(platform, user: Gitlab::EnvironmentAgent::Cluster.service_user(platform)).once

    described_class.new.perform
  end

  it 'tracks a check which cannot start' do
    allow(Projects::EnvironmentAgents::RegistryTokenService).to receive(:due?).and_return(false)
    allow(Projects::EnvironmentAgents::RegistryTokenService).to receive(:check_references)
      .and_raise(StandardError, 'boom')
    expect(Gitlab::ErrorTracking).to receive(:track_exception)
      .with(an_instance_of(StandardError), project_id: platform.id)

    described_class.new.perform
  end
end
