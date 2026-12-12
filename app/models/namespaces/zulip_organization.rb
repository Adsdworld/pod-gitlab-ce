# frozen_string_literal: true

module Namespaces
  class ZulipOrganization < ApplicationRecord
    MAX_URL_LENGTH = 255

    self.table_name = 'namespace_zulip_organizations'

    belongs_to :namespace, class_name: 'Group', inverse_of: :zulip_organization
    belongs_to :created_by, class_name: 'User', optional: true

    enum :source, { linked: 0, created: 1 }, prefix: true
    enum :status, { ready: 0, pending: 1, failed: 2 }, prefix: true

    validates :namespace_id, uniqueness: true
    validates :url, presence: true, length: { maximum: MAX_URL_LENGTH }, uniqueness: true,
      addressable_url: { schemes: %w[https], ascii_only: true }
    validate :url_without_credentials_or_query
    validate :namespace_is_top_level

    def url=(value)
      super(value.to_s.strip.sub(%r{/+\z}, '').presence)
    end

    private

    def url_without_credentials_or_query
      return unless url
      return unless url.match?(%r{\A[a-z]+://[^/]*@|[?#]}i)

      errors.add(:url, s_('GroupZulip|must not contain credentials, a query or a fragment'))
    end

    def namespace_is_top_level
      return if namespace.nil? || namespace.root?

      errors.add(:namespace, s_('GroupZulip|must be a top-level group'))
    end
  end
end
