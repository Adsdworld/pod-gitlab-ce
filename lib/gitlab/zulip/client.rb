# frozen_string_literal: true

module Gitlab
  module Zulip
    class Client
      Error = Class.new(StandardError)

      def create_organization(subdomain:, name:, owner:)
        settings = Config.settings
        response = Gitlab::HTTP.post(settings['api_url'],
          headers: { 'Authorization' => "Bearer #{settings['secret']}" },
          body: { subdomain: subdomain, name: name, owner_email: owner.email, owner_name: owner.name },
          allow_local_requests: true, timeout: 30)

        return if response.success?

        raise Error, "Zulip answered #{response.code}: #{response.parsed_response.try(:[], 'msg')}"
      rescue *Gitlab::HTTP::HTTP_ERRORS => e
        raise Error, "Zulip cannot be reached: #{e.message}"
      end
    end
  end
end
