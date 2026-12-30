# frozen_string_literal: true

module Projects
  module AppTemplates
    # Creates a project in a group from the template of an app with its environments (lib/gitlab/environment_agent/template):
    # an nginx page, and one protected branch per environment, production (the default one) and preview. The first commit
    # of each branch starts its pipeline, which deploys the environment.
    class CreateService
      TEMPLATE_DIR = Rails.root.join('lib/gitlab/environment_agent/template').freeze
      MAX_SLUG_LENGTH = 30
      PRODUCTION = 'production'
      PREVIEW = 'preview'
      ENVIRONMENTS = [PRODUCTION, PREVIEW].freeze

      def self.allowed?(group, user)
        return false unless user

        group.max_member_access_for_user(user) >= ::Gitlab::Access::MAINTAINER &&
          Ability.allowed?(user, :create_projects, group)
      end

      # The name of the app in the addresses and in Kubernetes: lowercase letters, digits and dashes
      def self.slug(name)
        name.to_s.downcase.gsub(/[^a-z0-9]+/, '-').gsub(/\A-+|-+\z/, '').first(MAX_SLUG_LENGTH).to_s.gsub(/-+\z/, '')
      end

      def initialize(group:, current_user:, params: {})
        @group = group
        @current_user = current_user
        @params = params
      end

      def execute
        return error(s_('AppTemplate|You cannot create a project in this group'), :forbidden) unless self.class.allowed?(group, current_user)

        slug = self.class.slug(params[:name])
        return error(s_('AppTemplate|Give the app a name made of letters and digits'), :invalid) if slug.empty?

        if ::Project.find_by_full_path("#{group.full_path}/#{slug}")
          return error(format(s_('AppTemplate|A project named %{name} exists already in this group'), name: slug), :invalid)
        end

        project = create_project(slug)
        return error(project.errors.full_messages.to_sentence, :invalid) unless project.persisted?

        create_branches(project, slug)
        ServiceResponse.success(payload: { project: project })
      rescue StandardError => e
        Gitlab::ErrorTracking.track_exception(e, group_id: group.id)
        error(format(s_('AppTemplate|The files of the template could not be added: %{error}'), error: e.message), :error)
      end

      private

      attr_reader :group, :current_user, :params

      def create_project(slug)
        ::Projects::CreateService.new(current_user, name: params[:name].to_s.strip, path: slug, namespace_id: group.id,
          visibility_level: ::Gitlab::VisibilityLevel::PRIVATE, initialize_with_readme: false,
          default_branch: PRODUCTION).execute
      end

      # The branches are protected before their first commit: its pipeline only gets the protected variables, and the agent
      # of production, on a protected branch. Production takes that commit from a Maintainer, then nobody pushes to it.
      def create_branches(project, slug)
        production = protect(project, PRODUCTION, push: ::Gitlab::Access::MAINTAINER, merge: ::Gitlab::Access::MAINTAINER)
        commit_template(project, slug)
        close_to_pushes(project, production)

        protect(project, PREVIEW, push: ::Gitlab::Access::NO_ACCESS, merge: ::Gitlab::Access::DEVELOPER)
        result = ::Branches::CreateService.new(project, current_user).execute(PREVIEW, PRODUCTION)
        raise result[:message] unless result[:status] == :success
      end

      def protect(project, name, push:, merge:)
        branch = ::ProtectedBranches::CreateService.new(project, current_user, name: name, allow_force_push: false,
          push_access_levels_attributes: [{ access_level: push }],
          merge_access_levels_attributes: [{ access_level: merge }]).execute(skip_authorization: true, skip_rate_limit: true)
        raise branch.errors.full_messages.to_sentence unless branch.persisted?

        branch
      end

      def close_to_pushes(project, branch)
        level = { id: branch.push_access_levels.first.id, access_level: ::Gitlab::Access::NO_ACCESS }
        ::ProtectedBranches::UpdateService.new(project, current_user, push_access_levels_attributes: [level])
          .execute(branch, skip_authorization: true)
        raise branch.errors.full_messages.to_sentence if branch.errors.any?
      end

      def commit_template(project, slug)
        actions = (files(slug) + agent_configs(project)).map do |path, content|
          { action: :create, file_path: path, content: content }
        end

        project.repository.commit_files(current_user,
          message: 'Create the app from the template of environments',
          branch_name: PRODUCTION, actions: actions)
      end

      # The platform writes these files when an environment is first deployed, unless they are there already: it cannot
      # push to the protected branch.
      def agent_configs(project)
        ENVIRONMENTS.map do |slug|
          agent = ::Gitlab::EnvironmentAgent::Naming.agent_name(project.id, slug)
          [::Gitlab::EnvironmentAgent::Cluster.config_path(agent),
            ::Gitlab::EnvironmentAgent::Cluster.config_yaml(project_path: project.full_path, environment_slug: slug)]
        end
      end

      # { path in the repository => content with the markers replaced }
      def files(slug)
        markers = { '__APP__' => slug, '__GROUP__' => group_slug, '__DOMAIN__' => domain }

        Dir.glob('**/*', File::FNM_DOTMATCH, base: TEMPLATE_DIR.to_s).filter_map do |path|
          full = TEMPLATE_DIR.join(path)
          next unless full.file?

          [path, markers.reduce(File.read(full, encoding: 'UTF-8')) { |text, (marker, value)| text.gsub(marker, value) }]
        end
      end

      # <app>.<group>.apps.k3s.<domain>: the group is the top-level one
      def group_slug
        group.root_ancestor.path.downcase.tr('_.', '-')
      end

      # K8S_DOMAIN when the applications have a domain of their own, otherwise gitlab.example.org -> example.org
      def domain
        ENV['K8S_DOMAIN'].presence || ::Gitlab.config.gitlab.host.sub(/\A[^.]+\./, '')
      end

      def error(message, reason)
        ServiceResponse.error(message: message, reason: reason)
      end
    end
  end
end
