# frozen_string_literal: true

project = Project.find_by_full_path('com-mouv/website-a')
user = User.find_by_username!('root')
repository = project.repository
name = 'Adsdworld/website-A'

app = GithubSyncApp.first || GithubSyncApp.create!(app_id: Integer(ENV.fetch('APP_ID')),
  private_key: File.read('/tmp/sync-app.pem'), webhook_secret: File.read('/tmp/sync-secret').strip)
existing = ProjectUpstream.exists?(project: project, repository: name)
upstream = ProjectUpstream.find_or_create_by!(project: project, repository: name)
token = Gitlab::Upstreams::GithubApp.new(app).token_for(name)

github = lambda do |verb, path, body = nil|
  Gitlab::HTTP.public_send(verb, "https://api.github.com/repos/#{name}#{path}",
    headers: { 'Authorization' => "Bearer #{token}", 'User-Agent' => 'gitlab-upstreams' }, body: body&.to_json)
end
hub = ->(ref) { repository.raw.list_refs([ref]).find { |r| r.name == ref }&.target&.slice(0, 8) }
hubfull = ->(ref) { repository.raw.list_refs([ref]).find { |r| r.name == ref }&.target }
remote = ->(ref) { response = github.call(:get, "/git/ref/#{ref.delete_prefix('refs/')}"); response.code == 200 ? Gitlab::Json.parse(response.body).dig('object', 'sha')[0, 8] : nil }
commit_remote = lambda do |branch, file|
  response = github.call(:put, "/contents/#{file}", { message: file, content: Base64.strict_encode64("x\n"), branch: branch })
  Gitlab::Json.parse(response.body).dig('commit', 'sha')[0, 8]
end

sync = lambda do |label|
  started = Time.current
  result = Projects::Upstreams::SyncService.new(project, user).execute
  repository.expire_all_method_caches
  upstream.reload
  puts "#{label}: #{result.success? ? 'ok' : result.message} conflicts=#{result.payload&.dig(:conflicts)&.map { |_, copy, sha| [copy, sha[0, 8]] }} error=#{upstream.last_error.inspect} (#{(Time.current - started).round(1)}s)"
end
check = lambda do |label, ref, expected|
  got = [hub.call(ref), remote.call(ref)]
  puts "#{got == [expected, expected] ? 'PASS' : 'FAIL'} #{label} gitlab=#{got[0].inspect} github=#{got[1].inspect}"
end

%w[heads/spike-a heads/spike-a-conflict-1 tags/spike-tag].each do |leftover|
  github.call(:delete, "/git/refs/#{leftover}")
  ref = "refs/#{leftover}"
  sha = hubfull.call(ref)
  repository.raw.update_refs([{ reference: ref, old_sha: sha, new_sha: Gitlab::Git::SHA1_BLANK_SHA }]) if sha
end
upstream.refs.delete_all
repository.expire_all_method_caches

main = hub.call('refs/heads/main')
branch = 'refs/heads/spike-a'
sync.call('S1 first sync')
check.call('main unchanged', 'refs/heads/main', main)

repository.raw.add_branch('spike-a', user: user, target: hubfull.call('refs/heads/main'))
sync.call('S2 branch from GitLab')
check.call('branch on GitHub', branch, main)

pushed = commit_remote.call('spike-a', 'from-github.txt')
sync.call('S3 commit from GitHub')
check.call('commit in GitLab', branch, pushed)

repository.create_file(user, 'from-gitlab.txt', "x\n", message: 'from gitlab', branch_name: 'spike-a')
ours = hub.call(branch)
theirs = commit_remote.call('spike-a', 'other-from-github.txt')
sync.call('S4 both sides commit')
check.call('GitLab keeps the name', branch, ours)
check.call('GitHub commit set aside', 'refs/heads/spike-a-conflict-1', theirs)

repository.raw.rm_branch('spike-a', user: user)
repository.raw.rm_branch('spike-a-conflict-1', user: user)
sync.call('S5 deletion from GitLab')
check.call('branch gone', branch, nil)
check.call('conflict branch gone', 'refs/heads/spike-a-conflict-1', nil)

repository.raw.add_tag('spike-tag', user: user, target: hubfull.call('refs/heads/main'))
sync.call('S6 tag from GitLab')
check.call('tag on GitHub', 'refs/tags/spike-tag', main)
github.call(:delete, '/git/refs/tags/spike-tag')
sync.call('S7 tag deleted on GitHub')
check.call('tag gone', 'refs/tags/spike-tag', nil)
check.call('main still unchanged', 'refs/heads/main', main)

sleep 5
events = PushEventPayload.joins(:event).where(events: { project_id: project.id })
  .where('events.created_at > ?', 3.minutes.ago).map { |p| [p.action, p.ref] }
puts "events=#{events.uniq}"

namespace = repository.raw.list_refs(["refs/upstreams/"]).map(&:name)
repository.raw.delete_refs(*namespace) if namespace.any?
upstream.destroy! unless existing
puts "left: upstreams=#{ProjectUpstream.count} refs=#{ProjectUpstreamRef.count} apps=#{GithubSyncApp.count}"
