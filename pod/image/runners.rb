# frozen_string_literal: true

# Creates the "container" and "bash" instance runners once, and writes the runner configuration
path = '/pod/runner/config.toml'
return puts('runners: already configured') if File.exist?(path)

url = "http://#{ENV.fetch('GITLAB_HOST')}:#{ENV.fetch('HTTP_PORT', '80')}"
root = User.find_by_username!('root')
# the socket lets the jobs of the "container" runner build images
executors = {
  'container' => "executor = \"docker\"\n  [runners.docker]\n    image = \"alpine:3\"\n    " \
    "volumes = [\"/var/run/docker.sock:/var/run/docker.sock\", \"/cache\"]\n",
  'bash' => "executor = \"shell\"\n"
}

blocks = executors.map do |tag, executor|
  params = { runner_type: 'instance_type', description: tag, tag_list: [tag], run_untagged: false }
  result = Ci::Runners::CreateRunnerService.new(user: root, params: params).execute
  abort result.errors.join(', ') if result.error?

  "[[runners]]\n  name = \"#{tag}\"\n  url = \"#{url}\"\n  token = \"#{result.payload[:runner].token}\"\n  #{executor}"
end

File.write(path, "concurrent = 4\n\n#{blocks.join("\n")}", perm: 0o600)
puts "runners: #{executors.keys.join(', ')} created"
