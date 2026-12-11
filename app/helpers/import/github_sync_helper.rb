# frozen_string_literal: true

module Import
  module GithubSyncHelper
    def github_sync_namespace(namespace_id)
      Namespace.find_by_id(namespace_id) || current_user.namespace
    end

    def github_sync_available?(namespace_id)
      Gitlab::Upstreams::Access.use?(current_user, github_sync_namespace(namespace_id))
    end

    def github_sync_ready?(namespace_id)
      GithubSyncApp.for_namespace(github_sync_namespace(namespace_id)).present?
    end
  end
end
