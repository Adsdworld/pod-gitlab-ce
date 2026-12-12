# frozen_string_literal: true

module API
  class GroupZulipOrganization < ::API::Base
    before { authenticate! }

    feature_category :groups_and_projects
    urgency :low

    helpers do
      def top_level_group!
        group = user_group
        not_found!('Zulip organization') unless group.root?
        group
      end
    end

    class Entity < Grape::Entity
      expose :url, :source, :status, :last_error
    end

    params { requires :id, types: [String, Integer], desc: 'The ID or URL-encoded path of the group' }
    resource :groups, requirements: ::API::NAMESPACE_OR_PROJECT_REQUIREMENTS do
      desc 'Get the Zulip organization of a top-level group' do
        success Entity
        failure [{ code: 404, message: 'Not found' }]
      end
      get ':id/zulip_organization' do
        organization = top_level_group!.zulip_organization
        not_found!('Zulip organization') unless organization

        present organization, with: Entity
      end

      desc 'Link a Zulip organization to a top-level group' do
        success Entity
        failure [{ code: 400, message: 'Bad request' }, { code: 403, message: 'Forbidden' }]
      end
      params do
        optional :url, type: String, desc: 'The HTTPS address of the organization to link'
        optional :create, type: Boolean, desc: 'Create the organization on the Zulip of the instance'
        exactly_one_of :url, :create
      end
      put ':id/zulip_organization' do
        service = params[:create] ? ::Namespaces::ZulipOrganizations::CreateService : ::Namespaces::ZulipOrganizations::LinkService
        result = service.new(group: top_level_group!, current_user: current_user, params: { url: params[:url] }).execute

        forbidden! if result.reason == :forbidden
        render_api_error!(result.message, 400) if result.error?

        present result.payload[:organization], with: Entity
      end

      desc 'Unlink the Zulip organization of a top-level group, which is not deleted' do
        failure [{ code: 403, message: 'Forbidden' }]
      end
      delete ':id/zulip_organization' do
        result = ::Namespaces::ZulipOrganizations::UnlinkService.new(group: top_level_group!,
          current_user: current_user).execute

        forbidden! if result.error?

        no_content!
      end
    end
  end
end
