# frozen_string_literal: true

# After GitLab or Kubernetes moved to another server: the agents of the environments and the runners of the groups still
# call the previous address. They are marked as to be made: the next job of a group, and the next deployment of each
# environment, installs them again with the new one. The applications which run are not touched.
agents = Projects::EnvironmentAgent.where(status: %i[ready provisioning failed])
runners = Namespaces::CiRunner.where(status: %i[ready provisioning failed])
puts "agents of environments: #{agents.update_all(status: :pending, updated_at: Time.current)} to be made again"
puts "runners of groups: #{runners.update_all(status: :pending, updated_at: Time.current)} to be made again"
