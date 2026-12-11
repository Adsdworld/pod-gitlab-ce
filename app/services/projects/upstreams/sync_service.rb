# frozen_string_literal: true

module Projects
  module Upstreams
    class SyncService
      include Gitlab::ExclusiveLeaseHelpers

      LEASE_TIMEOUT = 10.minutes
      PREFIXES = %w[refs/heads/ refs/tags/].freeze

      def initialize(project, user)
        @project = project
        @user = user
        @raw = project.repository.raw
      end

      def execute
        in_lock("project_upstreams:#{@project.id}", ttl: LEASE_TIMEOUT, retries: 30, sleep_sec: 1) { synchronize }
      end

      private

      def synchronize
        upstreams = ProjectUpstream.where(project_id: @project.id).enabled.order(:id).to_a
        remotes, tokens = fetch_all(upstreams)
        return ServiceResponse.error(message: 'no reachable upstream') if remotes.empty?

        reachable = upstreams.select { |upstream| remotes.key?(upstream.id) }
        hub = refs_under(PREFIXES)
        state = state_of(reachable)
        result = Gitlab::Upstreams::Planner.new(hub: hub, upstreams: remotes, state: state,
          ancestor: method(:ancestor?)).plan

        apply(hub, result.targets)
        reachable.each do |upstream|
          push(upstream, tokens[upstream.id], remotes[upstream.id], result.targets, state[upstream.id] || {})
        end

        ServiceResponse.success(payload: { conflicts: result.conflicts })
      end

      def fetch_all(upstreams)
        remotes = {}
        tokens = {}
        return [remotes, tokens] if upstreams.empty?

        begin
          app
        rescue Gitlab::Upstreams::GithubApp::Error => e
          upstreams.each { |upstream| record_error(upstream, e, nil) }
          return [remotes, tokens]
        end

        upstreams.each do |upstream|
          token = app.token_for(upstream.repository)
          remotes[upstream.id] = fetch(upstream, token)
          tokens[upstream.id] = token
        rescue StandardError => e
          record_error(upstream, e, token)
        end
        [remotes, tokens]
      end

      def app
        @app ||= Gitlab::Upstreams::GithubApp.for_project(@project)
      end

      def fetch(upstream, token)
        namespace = "refs/upstreams/#{upstream.id}/"
        header = "Basic #{Base64.strict_encode64("x-access-token:#{token}")}"
        @raw.fetch_remote("https://github.com/#{upstream.repository}.git",
          refmap: ["+refs/heads/*:#{namespace}heads/*", "+refs/tags/*:#{namespace}tags/*"],
          forced: true, no_tags: true, http_authorization_header: header)

        refs_under([namespace]).transform_keys { |name| name.sub(namespace, 'refs/') }
      end

      def refs_under(prefixes)
        @raw.list_refs(prefixes).to_h { |ref| [ref.name.dup.force_encoding(Encoding::UTF_8), ref.target] }
      end

      def ancestor?(from, to)
        @raw.ancestor?(from, to)
      end

      def state_of(upstreams)
        upstreams.sort_by { |upstream| upstream.last_synced_at || Time.zone.at(0) }.reverse.to_h do |upstream|
          [upstream.id, upstream.refs.to_h { |row| [row.ref, [row.sha, row.hub_sha]] }]
        end
      end

      def apply(hub, targets)
        updates = targets.filter_map do |name, target|
          next if hub[name] == target

          { reference: name, old_sha: hub[name] || Gitlab::Git::SHA1_BLANK_SHA,
            new_sha: target || Gitlab::Git::SHA1_BLANK_SHA }
        end
        return if updates.empty?

        @raw.update_refs(updates)
        @project.repository.expire_branches_cache
        @project.repository.expire_tags_cache
        PostReceive.perform_async(
          Gitlab::GlRepository::PROJECT.identifier_for_container(@project),
          "user-#{@user.id}",
          updates.map { |update| "#{update[:old_sha]} #{update[:new_sha]} #{update[:reference]}\n" }.join
        )
      end

      def push(upstream, token, remote, targets, known)
        differing = targets.reject { |name, target| remote[name] == target }
        remote = mirror(upstream, token, targets, differing) if differing.any?
        record(upstream, remote, targets, known)
      rescue StandardError => e
        record_error(upstream, e, token)
      end

      def mirror(upstream, token, targets, differing)
        deleted, differing = differing.partition { |_, target| target.nil? }.map(&:to_h)
        deleted.each_key { |name| app.delete_ref(upstream.repository, name, token) }

        branches = differing.keys.filter_map { |name| name.delete_prefix('refs/heads/') if heads?(name) }
        branches = targets.filter_map { |name, sha| name.delete_prefix('refs/heads/') if sha && heads?(name) }.first(1) if
          branches.empty?

        if differing.any? && branches.any?
          Gitlab::GitalyClient::RemoteService.new(@raw).update_remote_mirror(
            "https://x-access-token:#{token}@github.com/#{upstream.repository}.git", branches,
            keep_divergent_refs: false)
        end

        fetch(upstream, token)
      end

      def heads?(name)
        name.start_with?('refs/heads/')
      end

      def record(upstream, remote, targets, known)
        ProjectUpstream.transaction do
          targets.each do |name, target|
            row = upstream.refs.find_or_initialize_by(ref: name)
            sha = remote[name] == target ? target : known.dig(name, 0)

            if sha.nil? && target.nil?
              row.destroy if row.persisted?
            else
              row.update!(project_id: @project.id, sha: sha, hub_sha: target)
            end
          end
          refused = targets.reject { |name, target| remote[name] == target }.keys
          upstream.update!(last_synced_at: Time.current,
            last_error: refused.any? ? "refused: #{refused.join(', ')}".truncate(1024) : nil)
        end
      end

      def record_error(upstream, error, token)
        message = error.message
        message = message.gsub(token, '<token>') if token
        upstream.update!(last_error: message.truncate(1024))
      end
    end
  end
end
