# frozen_string_literal: true

module Gitlab
  module Upstreams
    class GithubApp
      API = 'https://api.github.com'
      Error = Class.new(StandardError)

      def self.for_namespace(namespace)
        new(GithubSyncApp.for_namespace(namespace))
      end

      def self.for_project(project)
        new(GithubSyncApp.for_project(project))
      end

      def initialize(app)
        @app = app || raise(Error, 'no GitHub App is registered for this namespace')
      end

      def token_for(repository)
        installation = request(:get, "/repos/#{repository}/installation")['id']

        installation_token(installation, [repository.split('/').last])
      end

      def info
        request(:get, '/app')
      end

      def installation_url
        "#{info['html_url']}/installations/new"
      end

      def repositories
        request(:get, '/app/installations').flat_map do |installation|
          token = installation_token(installation['id'])
          request(:get, '/installation/repositories?per_page=100', bearer: token)['repositories']
        end.map { |repository| repository['full_name'] }.sort_by(&:downcase)
      end

      def delete_ref(repository, ref, token)
        path = ref.split('/').map { |part| ERB::Util.url_encode(part) }.join('/')

        response = Gitlab::HTTP.delete("#{API}/repos/#{repository}/git/#{path}",
          headers: { 'Authorization' => "Bearer #{token}", 'User-Agent' => 'gitlab-upstreams' })
        return if response.success? || [404, 422].include?(response.code)

        raise Error, "GitHub answered #{response.code} to the deletion of #{ref}"
      end

      private

      def installation_token(installation, repositories = nil)
        body = repositories ? { body: { repositories: repositories }.to_json } : {}

        request(:post, "/app/installations/#{installation}/access_tokens", **body)['token']
      end

      def request(verb, path, bearer: jwt, **options)
        headers = { 'Authorization' => "Bearer #{bearer}", 'Accept' => 'application/vnd.github+json',
                    'User-Agent' => 'gitlab-upstreams' }
        response = Gitlab::HTTP.public_send(verb, "#{API}#{path}", headers: headers, **options)
        raise Error, "GitHub answered #{response.code} to #{path}" unless response.success?

        Gitlab::Json.parse(response.body)
      end

      def jwt
        now = Time.current.to_i

        JWT.encode({ iat: now - 60, exp: now + 540, iss: @app.app_id.to_s },
          OpenSSL::PKey::RSA.new(@app.private_key), 'RS256')
      end
    end
  end
end
