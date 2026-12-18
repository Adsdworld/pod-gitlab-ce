# frozen_string_literal: true

module OauthApplicationsHelper
  # Returns the displayable scope string for a row in the Authorized
  # Applications table, which can be either an OauthAccessToken (#scopes
  # is a Doorkeeper::OAuth::Scopes) or an Authn::OauthConsent (#granted_scopes
  # is an Array).
  def authorized_record_scopes(record)
    return record.granted_scopes.join(' ') if record.respond_to?(:granted_scopes)

    record.scopes.to_s
  end

  def granular_scopes_for_display(scopes)
    scopes.sort_by do |scope|
      [Authz::GranularScope.accesses.fetch(scope.access), scope.namespace&.full_path.to_s]
    end
  end

  # Any signed-in user can open an application's consent screen, so it must not reveal private paths
  def granular_scopes_visible_to(user, scopes)
    namespaces = scopes.filter_map { |scope| scope.namespace if scope.selected_memberships? }
    return scopes if namespaces.empty?

    project_namespaces, groups = namespaces.partition(&:project_namespace?)
    # Group.public_or_visible_to_user and the max access preloader both read every membership the user has,
    # which takes minutes for some users. The policy only reads the declared group's own hierarchy.
    visible_ids = groups.select { |group| Ability.allowed?(user, :read_group, group) }.map(&:id) +
      Project.by_project_namespace(project_namespaces).public_or_visible_to_user(user).map(&:project_namespace_id)

    scopes.select do |scope|
      !scope.selected_memberships? || scope.namespace.nil? || visible_ids.include?(scope.namespace_id)
    end
  end

  def granular_scope_access_text(scope)
    case scope.access.to_sym
    when Authz::GranularScope::Access::ALL_MEMBERSHIPS
      s_('AccessTokens|All groups and projects I have access to, including future ones')
    when Authz::GranularScope::Access::SELECTED_MEMBERSHIPS
      s_('AccessTokens|Only specific groups or projects I have access to')
    when Authz::GranularScope::Access::USER
      s_('AccessTokens|User permissions')
    when Authz::GranularScope::Access::INSTANCE
      s_('AccessTokens|Global permissions')
    else
      # A blank heading would hide what the scope reaches, so fail until the level has a label
      raise ArgumentError, "Unsupported granular scope access: #{scope.access}"
    end
  end

  def granular_scope_namespace_label(namespace)
    namespace.project_namespace? ? _('Project') : _('Group')
  end

  def granular_permissions_by_category(permissions)
    definitions = permissions.filter_map { |name| Authz::PermissionGroups::Assignable.get(name) }

    categories = definitions.group_by(&:category).values.map do |in_category|
      { name: in_category.first.category_name, resources: granular_permission_resources(in_category) }
    end

    categories.sort_by { |category| [category[:name].downcase, category[:name]] }
  end

  # @note A scope keeps a permission's name after its definition is removed
  def granular_permissions_without_definition(permissions)
    permissions.reject { |name| Authz::PermissionGroups::Assignable.defined?(name) }.sort
  end

  # @note A nil scope_inputs means the form was not submitted, so the application's declared set fills it
  def oauth_application_granular_scopes_picker_data(owner, scope_inputs, application = nil)
    return unless owner.is_a?(Group) && Feature.enabled?(:granular_oauth_tokens, current_user)

    {
      allowed_access_levels: allowed_access_levels_for_picker,
      group_full_path: owner.full_path,
      group_name: owner.name,
      initial_scopes: Gitlab::Json.dump(initial_granular_scopes_for_picker(owner, scope_inputs, application))
    }
  end

  # Only a consent for an application on another cell carries one.
  def authorized_record_remote_application(record)
    record.remote_application if record.respond_to?(:remote_application)
  end

  def remote_oauth_application_description(application)
    return s_('AuthorizedApplication|Application details are temporarily unavailable.') if application.placeholder?

    oauth_application_added_description(
      owner_label: application.owner_label, created_at: application.created_at, dynamic: application.dynamic?
    )
  end

  # Shared with the IAM consent screen. IAM always sends created_at, but a
  # missing one must not take the whole page down.
  def oauth_application_added_description(owner_label:, created_at:, dynamic:)
    return if created_at.nil?

    created_date = time_ago_in_words(created_at)

    if dynamic
      safe_format(_('An anonymous service added this dynamically created OAuth application %{created_date} ago.'),
        created_date: created_date)
    elsif owner_label.present?
      safe_format(_('%{owner} added this OAuth application %{created_date} ago.'),
        owner: owner_label, created_date: created_date)
    else
      safe_format(_('An administrator added this OAuth application %{created_date} ago.'), created_date: created_date)
    end
  end

  private

  def granular_permission_resources(definitions)
    resources = definitions.group_by(&:resource).values.map do |in_resource|
      { name: in_resource.first.resource_name, actions: in_resource.map(&:action).sort.map(&:humanize) }
    end

    resources.sort_by { |resource| [resource[:name].downcase, resource[:name]] }
  end

  def initial_granular_scopes_for_picker(group, scope_inputs, application)
    return granular_scopes_for_picker(group, scope_inputs) unless scope_inputs.nil?
    return [] unless application&.persisted?

    declared_granular_scopes_for_picker(group, application)
  end

  def granular_scopes_for_picker(group, inputs)
    Array(inputs).map do |input|
      group_ids, project_ids = input.values_at(:group_ids, :project_ids)
      namespaces = []
      if group_ids.present?
        namespaces += picker_namespaces(group.self_and_descendants.id_in(group_ids).with_route, 'Group')
      end

      if project_ids.present?
        namespaces += picker_namespaces(hierarchy_projects(group).id_in(project_ids).with_route, 'Project')
      end

      { access: input[:access].to_s.upcase, permissions: Array(input[:permissions]), namespaces: namespaces }
    end
  end

  # @note The picker holds one permission list for all groups and projects, so the selected_memberships
  #   scopes merge into one entry, as duplicating a fine-grained token does
  def declared_granular_scopes_for_picker(group, application)
    application.granular_scopes.group_by(&:access).filter_map do |access, scopes|
      groups, projects = declared_picker_records(group, scopes.filter_map(&:namespace_id))
      inside_ids = groups.map(&:id) + projects.map(&:project_namespace_id)
      # Saving drops a namespace that left the hierarchy, so its permissions must not move to the others
      kept = scopes.select { |scope| scope.namespace_id.nil? || inside_ids.include?(scope.namespace_id) }
      next if kept.empty?

      { access: access.upcase, permissions: kept.flat_map(&:permissions).uniq,
        namespaces: picker_namespaces(groups, 'Group') + picker_namespaces(projects, 'Project') }
    end
  end

  def declared_picker_records(group, namespace_ids)
    return [[], []] if namespace_ids.empty?

    [group.self_and_descendants.id_in(namespace_ids).with_route.to_a,
      hierarchy_projects(group).by_project_namespace(namespace_ids).with_route.to_a]
  end

  def allowed_access_levels_for_picker
    Gitlab::Json.dump(Authz::GranularScopes::GroupBoundaryRule::ALLOWED_ACCESS.map { |access| access.to_s.upcase })
  end

  def hierarchy_projects(group)
    Project.in_namespace(group.self_and_descendant_ids)
  end

  # @note Callers limit the records to the owning hierarchy: posted IDs are untrusted, and a declared group
  #   or project can leave the hierarchy, so resolving one outside it would expose its name and path
  def picker_namespaces(records, typename)
    records.map do |record|
      { id: record.to_global_id.to_s, __typename: typename, name: record.name, fullPath: record.full_path }
    end
  end
end
