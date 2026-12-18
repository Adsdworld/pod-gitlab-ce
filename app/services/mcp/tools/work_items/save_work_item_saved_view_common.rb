# frozen_string_literal: true

module Mcp
  module Tools
    module WorkItems
      # Doesn't include SaveWorkItemCommon: its process_result expects a workItem
      # payload, so `super` would reject every saved view response.
      module SaveWorkItemSavedViewCommon
        private

        def process_result(result)
          if resource_access_denied?(result)
            return ::Mcp::Tools::Base::Response.error(
              'Saved view or namespace not found: it does not exist or you do not have access to it.',
              reason: ::Mcp::Tools::Base::Response::Reason::UNAUTHORIZED
            )
          end

          processed = super
          return processed if processed[:isError]

          saved_view = processed[:structuredContent]['savedView']
          # A token that can create but not read saved views gets a nil savedView after the
          # write has run. Report the success so the agent doesn't retry and create a duplicate.
          return mutation_response_without_details('Operation returned no data', retry_warning: true) unless saved_view

          saved_view['id'] = ::GlobalID.parse(saved_view['id']).model_id.to_i

          formatted_content = [{ type: 'text', text: Gitlab::Json.dump(saved_view) }]
          ::Mcp::Tools::Base::Response.success(formatted_content, saved_view)
        end
      end
    end
  end
end
