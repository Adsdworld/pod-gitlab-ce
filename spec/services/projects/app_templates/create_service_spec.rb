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
    branch = project.default_branch_or_main
    expect(project.full_path).to eq('acme_corp/my-shop')
    expect(project.repository.ls_files(branch)).to include('.gitlab-ci.yml', 'Dockerfile', 'index.html',
      'k8s/overlays/production/hpa.yaml', 'k8s/overlays/develop/kustomization.yaml')

    ci = project.repository.blob_at(branch, '.gitlab-ci.yml').data
    expect(ci).to include('DOMAIN_SUFFIX: acme-corp.apps.k3s.')
    expect(ci).to include('url: https://my-shop.$DOMAIN_SUFFIX')
    expect(ci).not_to include('__APP__', '__GROUP__', '__DOMAIN__')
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
