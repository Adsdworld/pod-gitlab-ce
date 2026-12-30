# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Projects::AppTemplates::CreateService, feature_category: :groups_and_projects do
  let_it_be(:group) { create(:group, path: 'acme_corp') }
  let_it_be(:user) { create(:user, maintainer_of: group) }

  let(:name) { 'My Shop!' }

  subject(:result) { described_class.new(group: group, current_user: user, params: { name: name }).execute }

  describe '.slug' do
    it 'keeps lowercase letters, digits and dashes' do
      expect(described_class.slug(' My  Shop! ')).to eq('my-shop')
      expect(described_class.slug('!!!')).to eq('')
      expect(described_class.slug('a' * 50).length).to eq(described_class::MAX_SLUG_LENGTH)
    end
  end

  it 'creates the project with the files of the template, the markers replaced' do
    expect(result).to be_success

    project = result.payload[:project]
    branch = project.default_branch
    expect(branch).to eq('production')
    expect(project.full_path).to eq('acme_corp/my-shop')
    expect(project.repository.ls_files(branch)).to include('.gitlab-ci.yml', 'Dockerfile', 'index.html',
      'k8s/overlays/production/hpa.yaml', 'k8s/overlays/preview/kustomization.yaml')

    ci = project.repository.blob_at(branch, '.gitlab-ci.yml').data
    expect(ci).to include('DOMAIN_SUFFIX: acme-corp.apps.k3s.')
    expect(ci).to include('url: https://my-shop.$DOMAIN_SUFFIX')
    expect(ci).not_to include('__APP__', '__GROUP__', '__DOMAIN__')
  end

  it 'uses the domain of the applications when they have one of their own' do
    stub_env('K8S_DOMAIN', 'apps.example.org')

    ci = result.payload[:project].repository.blob_at('production', '.gitlab-ci.yml').data
    expect(ci).to include('DOMAIN_SUFFIX: acme-corp.apps.k3s.apps.example.org')
  end

  it 'creates one branch per environment, closed to direct pushes' do
    project = result.payload[:project]
    levels = project.protected_branches.to_h do |branch|
      [branch.name, [branch.push_access_levels.map(&:access_level), branch.merge_access_levels.map(&:access_level)]]
    end

    expect(project.repository.branch_names).to match_array(%w[production preview])
    expect(levels).to eq(
      'production' => [[Gitlab::Access::NO_ACCESS], [Gitlab::Access::MAINTAINER]],
      'preview' => [[Gitlab::Access::NO_ACCESS], [Gitlab::Access::DEVELOPER]])
    expect(project.protected_branches).to all(have_attributes(allow_force_push: false))
  end

  it 'adds the configuration of the agents, which the platform cannot push to a protected branch' do
    project = result.payload[:project]

    %w[production preview].each do |slug|
      config = project.repository.blob_at('production', ".gitlab/agents/p#{project.id}-#{slug}/config.yaml")
      expect(config.data).to eq(Gitlab::EnvironmentAgent::Cluster.config_yaml(
        project_path: project.full_path, environment_slug: slug))
    end
  end

  it 'refuses a user who cannot create projects in the group' do
    result = described_class.new(group: group, current_user: create(:user, developer_of: group),
      params: { name: name }).execute

    expect(result).to be_error
    expect(result.reason).to eq(:forbidden)
  end

  it 'refuses a name which is taken, or empty' do
    create(:project, namespace: group, path: 'my-shop')

    expect(result).to be_error
    expect(described_class.new(group: group, current_user: user, params: { name: '!!!' }).execute).to be_error
  end
end
