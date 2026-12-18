# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Oauth::ApplicationsController, feature_category: :system_access do
  let_it_be(:user) { create(:user, :with_namespace) }
  let_it_be(:application) { create(:oauth_application, owner: user) }
  let(:show_path) { oauth_application_path(application) }
  let(:create_path) { oauth_applications_path }

  before do
    sign_in(user)
  end

  include_examples 'applications controller - GET #show'

  include_examples 'applications controller - POST #create'

  context 'when the uid claim fails on both attempts' do
    include_context 'with claiming tools'

    before do
      allow(claim_service).to receive(:begin_update).and_raise(GRPC::DeadlineExceeded)
    end

    it 'shows the claim error on the form', :aggregate_failures do
      expect do
        post create_path, params: {
          authn_oauth_application: { name: 'Retry test', redirect_uri: 'https://example.com/cb', scopes: ['api'] }
        }
      end.not_to change { Authn::OauthApplication.count }

      expect(response).to have_gitlab_http_status(:ok)
      expect(response.body).to include('Request timed out. Please try again.')
    end
  end

  describe 'GET #show' do
    let_it_be(:granular_application) do
      create(:oauth_application, :granular, owner: user, boundary: Authz::Boundary.for(:all_memberships),
        permissions: ['read_job']).tap do |app|
        create(:oauth_application_granular_scope, application: app,
          granular_scope: create(:granular_scope, boundary: Authz::Boundary.for(:user),
            permissions: ['execute_mcp_tool']))
      end
    end

    it 'lists the declared fine-grained permissions', :aggregate_failures do
      get oauth_application_path(granular_application)

      scopes = Nokogiri::HTML(response.body).css('[data-testid="granular-scope-heading"]').map { |n| n.text.squish }

      expect(response.body).to include('Fine-grained permissions')
      expect(scopes).to contain_exactly('All groups and projects I have access to, including future ones',
        'User permissions')
      expect(response.body).to include('Job: Read', 'MCP tool: Execute')
    end

    it 'has no fine-grained permissions row for a legacy application' do
      get show_path

      expect(response.body).not_to include('Fine-grained permissions')
    end

    context 'when the feature flag is disabled' do
      before do
        stub_feature_flags(granular_oauth_tokens: false)
      end

      it 'has no fine-grained permissions row and does not load the declared scopes', :aggregate_failures do
        recorder = ActiveRecord::QueryRecorder.new { get oauth_application_path(granular_application) }

        expect(response).to have_gitlab_http_status(:ok)
        expect(response.body).not_to include('Fine-grained permissions')
        expect(recorder.log).not_to include(a_string_matching(/granular_scopes/))
      end
    end
  end

  context 'on GET #index' do
    def perform_scopes_action
      get oauth_applications_path
    end

    include_examples 'applications controller - scopes include mcp'
  end

  describe 'organization maintenance mode enforcement' do
    let_it_be_with_reload(:organization) { create(:organization) }
    let_it_be(:user) { create(:user, organization: organization) }

    subject(:request) { get oauth_applications_path }

    it_behaves_like 'a controller request enforcing organization maintenance mode'
  end
end
