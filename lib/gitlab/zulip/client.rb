# frozen_string_literal: true

module Gitlab
  module Zulip
    class Client
      Error = Class.new(StandardError)
      Rejected = Class.new(Error)

      def create_organization(subdomain:, name:, owner:)
        post(Config.settings['api_url'],
          { subdomain: subdomain, name: name, owner_email: owner.email, owner_name: owner.name })
      end

      def set_user_state(email:, active:)
        post(Config.settings['api_url'].sub(%r{organizations\z}, 'users'), { email: email, active: active.to_s })
      end

      private

      def post(url, body)
        response = Gitlab::HTTP.post(url,
          headers: { 'Authorization' => "Bearer #{Config.settings['secret']}" },
          body: body, allow_local_requests: true, timeout: 30)

        return if response.success?

        error = response.code.between?(400, 499) && response.code != 429 ? Rejected : Error
        raise error, "Zulip answered #{response.code}: #{response.parsed_response.try(:[], 'msg')}"
      rescue *Gitlab::HTTP::HTTP_ERRORS => e
        raise Error, "Zulip cannot be reached: #{e.message}"
      end
    end
  end
end
