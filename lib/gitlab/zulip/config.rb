# frozen_string_literal: true

module Gitlab
  module Zulip
    module Config
      PATH = 'shared/pod/zulip.json'
      SUBDOMAIN_REGEX = /\A[a-z0-9]([a-z0-9-]{0,38}[a-z0-9])?\z/

      def self.settings
        file = Rails.root.join(PATH)
        return {} unless File.exist?(file)

        Gitlab::Json.parse(File.read(file))
      end

      def self.enabled?
        settings.values_at('host_pattern', 'api_url', 'secret').all?(&:present?)
      end

      def self.subdomain(group)
        group.path.downcase
      end

      def self.creatable?(group)
        enabled? && group.root? && SUBDOMAIN_REGEX.match?(subdomain(group))
      end

      def self.url_for(group)
        "https://#{settings['host_pattern'].sub('{}', subdomain(group))}"
      end

      def self.hosted?(group, url)
        enabled? && url == url_for(group)
      end
    end
  end
end
