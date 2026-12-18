# frozen_string_literal: true

module WorkItems
  module Callbacks
    class EscalationStatus < Base
      def before_create
        assign_escalation_status
      end

      def before_update
        assign_escalation_status
      end

      private

      def assign_escalation_status
        return unless params.key?(:escalation_status)

        # Checks permissions and drops the status when it is unchanged.
        result = ::IncidentManagement::IssuableEscalationStatuses::PrepareUpdateService.new(
          work_item,
          current_user,
          { status: params[:escalation_status] }
        ).execute

        return unless result.success? && result[:escalation_status].present?

        work_item.assign_attributes(
          incident_management_issuable_escalation_status_attributes: result[:escalation_status]
        )
      end
    end
  end
end
