# frozen_string_literal: true

require 'spec_helper'

RSpec.describe 'Performance Bar for API requests', :request_store, :clean_gitlab_redis_cache,
  feature_category: :scalability do
  context 'with user that has access to the performance bar' do
    let_it_be(:admin) { create(:admin) }

    context 'when cookie is set to true' do
      before do
        cookies[:perf_bar_enabled] = 'true'
      end

      it 'stores performance data' do
        get api("/users/#{admin.id}", admin)

        expect(Peek.adapter.get(headers['X-Request-Id'])).not_to be_empty
      end
    end

    context 'when cookie is missing' do
      it 'does not store performance data' do
        get api("/users/#{admin.id}", admin)

        expect(Peek.adapter.get(headers['X-Request-Id'])).to be_nil
      end
    end
  end

  context 'with user that does not have access to the performance bar' do
    let(:user) { create(:user) }

    it 'does not store performance data' do
      cookies[:perf_bar_enabled] = 'true'

      get api("/users/#{user.id}", user)

      expect(Peek.adapter.get(headers['X-Request-Id'])).to be_nil
    end
  end

  context 'with a personal access token GitLab cannot find' do
    before do
      cookies[:perf_bar_enabled] = 'true'
    end

    context 'when the api_invalid_token_for_unknown_token feature flag is enabled' do
      before do
        stub_feature_flags(api_invalid_token_for_unknown_token: true)
      end

      it 'answers with invalid_token and does not store performance data', :aggregate_failures do
        get api('/user'), headers: { 'Private-Token' => 'glpat-notarealtokenatall0000' }

        expect(response).to have_gitlab_http_status(:unauthorized)
        expect(json_response).to eq('error' => 'invalid_token', 'error_description' => 'Bad Access Token.')
        expect(response.headers['WWW-Authenticate'])
          .to include('error="invalid_token"', 'error_description="Bad Access Token."')
        expect(Peek.adapter.get(headers['X-Request-Id'])).to be_nil
      end
    end

    context 'when the api_invalid_token_for_unknown_token feature flag is disabled' do
      before do
        stub_feature_flags(api_invalid_token_for_unknown_token: false)
      end

      it 'answers with the 401 of a request without a token and does not store performance data',
        :aggregate_failures do
        get api('/user'), headers: { 'Private-Token' => 'glpat-notarealtokenatall0000' }

        expect(response).to have_gitlab_http_status(:unauthorized)
        expect(json_response).to eq('message' => '401 Unauthorized')
        expect(response.headers).not_to have_key('WWW-Authenticate')
        expect(Peek.adapter.get(headers['X-Request-Id'])).to be_nil
      end
    end
  end
end
