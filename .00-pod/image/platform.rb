# frozen_string_literal: true

# The project of the Kubernetes administrators whose pipelines prepare the namespaces of the environments, its
# GitLab agent with rights on the whole cluster, and the token of this agent, handed to k3s by the service flux
require 'json'

path = '/pod/oidc/platform.agent'
return unless File.directory?(File.dirname(path))

begin
  root = User.find_by!(username: 'root')
  cluster = Gitlab::EnvironmentAgent::Cluster
  group = Group.find_by_full_path(cluster.platform_group_path) ||
    Groups::CreateService.new(root, name: cluster.platform_group_path, path: cluster.platform_group_path,
      visibility_level: Gitlab::VisibilityLevel::PRIVATE,
      organization_id: Organizations::Organization.first.id).execute[:group]
  raise "group #{cluster.platform_group_path}: #{group.errors.full_messages.to_sentence}" if group.errors.any?

  group.add_member(root, Gitlab::Access::OWNER) unless group.owners.include?(root)

  # It was in the group of the administrators of Kubernetes: moved once, its agent, its token and its history stay
  legacy = Project.find_by_full_path("#{ENV.fetch('K8S_ADMIN_GROUP', 'k8s-admins')}/#{cluster::PLATFORM_PROJECT}")
  if legacy && !cluster.platform_project
    transfer = Projects::TransferService.new(legacy, root)
    raise "transfer to #{group.full_path}: #{legacy.errors.full_messages.to_sentence}" unless transfer.execute(group)
  end

  project = Gitlab::EnvironmentAgent::Cluster.platform_project || Projects::CreateService.new(root,
    name: Gitlab::EnvironmentAgent::Cluster::PLATFORM_PROJECT, path: Gitlab::EnvironmentAgent::Cluster::PLATFORM_PROJECT,
    namespace_id: group.id, organization_id: group.organization_id,
    visibility_level: Gitlab::VisibilityLevel::PRIVATE, auto_devops_attributes: { enabled: false }).execute
  raise project.errors.full_messages.to_sentence unless project.persisted?

  branch = project.default_branch_or_main
  actions = Dir.glob('/pod/bin/platform/**/*', File::FNM_DOTMATCH).select { |file| File.file?(file) }.filter_map do |file|
    name = file.delete_prefix('/pod/bin/platform/')
    content = File.read(file).gsub('__AGENT__', "#{project.full_path}:platform")
    blob = project.empty_repo? ? nil : project.repository.blob_at(branch, name)
    next if blob && blob.data == content

    { action: blob ? :update : :create, file_path: name, content: content }
  end
  # What this script wrote once and the stack does not have any more: files are only ever added or updated above, so
  # they are removed here. The agents of the environments are registered in their own project: this project holds the
  # configuration of its own agent only.
  unless project.empty_repo?
    obsolete = project.repository.ls_files(branch).select do |name|
      name == 'fleet-agent.yaml' ||
        (name.match?(%r{\A\.gitlab/agents/[^/]+/config\.yaml\z}) && name != '.gitlab/agents/platform/config.yaml')
    end
    actions += obsolete.map { |name| { action: :delete, file_path: name } }
  end
  if actions.any?
    result = Files::MultiService.new(project, root, branch_name: branch, start_branch: branch,
      commit_message: 'Update the pipeline of the stack', actions: actions).execute
    raise result[:message] unless result[:status] == :success
  end

  project.ci_cd_settings.update!(pipeline_variables_minimum_override_role: :maintainer)

  agent = project.cluster_agents.find_by_name('platform') ||
    Clusters::Agents::CreateService.new(project, root, { name: 'platform' }).execute[:cluster_agent]

  unless File.size?(path)
    result = Clusters::AgentTokens::CreateService.new(agent: agent, current_user: root,
      params: { name: 'stack' }).execute
    raise result.message if result.error?

    File.write(path, result.payload[:secret], perm: 0o600)
  end

  # The runner of this project only: its jobs run as pods of k3s, installed by the service flux with this token. It takes
  # the jobs without a tag, and the tag container while the pipelines of the users are moved off it.
  runner_path = '/pod/oidc/platform.runner'
  unless File.size?(runner_path)
    result = Ci::Runners::CreateRunnerService.new(user: root, params: { runner_type: 'project_type', scope: project,
      description: 'platform', run_untagged: true, tag_list: ['container'] }).execute
    raise result.errors.join(', ') if result.error?

    File.write(runner_path, result.payload[:runner].token, perm: 0o600)
  end
  puts "fleets: the project #{project.full_path} is ready"
rescue StandardError => e
  warn "fleets: the project of the pipelines is not ready: #{e.message}"
end
