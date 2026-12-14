# frozen_string_literal: true

module Projects
  module AppTemplates
    # Creates a project in a group from the template of an app with its environments (lib/gitlab/environment_agent/template):
    # an nginx page, and production, develop, preview and custom. The first commit on the default branch starts the
    # pipeline, which deploys production, so the environments exist as soon as it has run.
    class CreateService
      TEMPLATE_DIR = Rails.root.join('lib/gitlab/environment_agent/template').freeze
      MAX_SLUG_LENGTH = 30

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

        commit_template(project, slug)
        ServiceResponse.success(payload: { project: project })
      rescue StandardError => e
        Gitlab::ErrorTracking.track_exception(e, group_id: group.id)
        error(format(s_('AppTemplate|The files of the template could not be added: %{error}'), error: e.message), :error)
      end

      private

      attr_reader :group, :current_user, :params

      def create_project(slug)
        ::Projects::CreateService.new(current_user, name: params[:name].to_s.strip, path: slug, namespace_id: group.id,
          visibility_level: ::Gitlab::VisibilityLevel::PRIVATE, initialize_with_readme: false).execute
      end

      def commit_template(project, slug)
        actions = files(slug).map { |path, content| { action: :create, file_path: path, content: content } }

        project.repository.commit_files(current_user,
          message: 'Create the app from the template of environments',
          branch_name: project.default_branch_or_main, actions: actions)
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

      # gitlab.example.org -> example.org
      def domain
        ::Gitlab.config.gitlab.host.sub(/\A[^.]+\./, '')
      end

      def error(message, reason)
        ServiceResponse.error(message: message, reason: reason)
      end
    end
  end
end
