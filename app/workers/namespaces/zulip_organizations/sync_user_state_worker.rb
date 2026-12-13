# frozen_string_literal: true

module Namespaces
  module ZulipOrganizations
    class SyncUserStateWorker
      include ApplicationWorker

      data_consistency :always
      feature_category :user_management
      urgency :low
      worker_has_external_dependencies!
      idempotent!

      sidekiq_options retry: 12

      def perform(user_id, email)
        return unless ::Gitlab::Zulip::Config.enabled?

        active = !!::User.find_by_id(user_id)&.active?
        ::Gitlab::Zulip::Client.new.set_user_state(email: email, active: active)
      end
    end
  end
end
