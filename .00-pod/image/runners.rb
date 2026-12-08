# frozen_string_literal: true

# Creates the "container" and "bash" instance runners once, and writes the runner configuration
path = '/pod/runner/config.toml'
domain = ENV.fetch('DOMAIN', '')
url = domain.empty? ? "http://#{ENV.fetch('GITLAB_HOST')}:#{ENV.fetch('HTTP_PORT', '8081')}" : "https://gitlab.#{domain}"
# certificates signed by Caddy itself: the runner has to be told which authority to trust
local_certs = !domain.empty? && !ENV.fetch('LOCAL_CERTS', '').empty?
ca = local_certs ? "  tls-ca-file = \"/caddy/caddy/pki/authorities/local/root.crt\"\n" : ''
network = domain.empty? ? '' : "    network_mode = \"#{ENV.fetch('RUNNER_NETWORK')}\"\n"

# The runners are created once, their address follows the environment
if File.exist?(path)
  config = File.read(path).gsub(/^  url = .*$/, "  url = \"#{url}\"")
  File.write(path, config)
  return puts("runners: already configured, address #{url}")
end

root = User.find_by_username!('root')
# the socket lets the jobs of the "container" runner build images
executors = {
  'container' => "executor = \"docker\"\n  [runners.docker]\n    image = \"alpine:3\"\n    " \
    "volumes = [\"/var/run/docker.sock:/var/run/docker.sock\", \"/cache\"]\n#{network}",
  'bash' => "executor = \"shell\"\n"
}

blocks = executors.map do |tag, executor|
  params = { runner_type: 'instance_type', description: tag, tag_list: [tag], run_untagged: false }
  result = Ci::Runners::CreateRunnerService.new(user: root, params: params).execute
  abort result.errors.join(', ') if result.error?

  "[[runners]]\n  name = \"#{tag}\"\n  url = \"#{url}\"\n  token = \"#{result.payload[:runner].token}\"\n#{ca}  #{executor}"
end

File.write(path, "concurrent = 4\n\n#{blocks.join("\n")}", perm: 0o600)
puts "runners: #{executors.keys.join(', ')} created"
