# frozen_string_literal: true

# After a new, empty Kubernetes: runs the last successful deployment of each environment again, production first, on the commit it had. The
# job itself makes the agent and the namespace again. DRY_RUN=1 only lists. ONLY=group/project[,group/other] narrows it.
dry_run = ENV['DRY_RUN'].present?
only = ENV['ONLY'].to_s.split(',').map(&:strip)
failures = 0

Environment.active.where(id: Projects::EnvironmentAgent.where.not(status: :deleting).select(:environment_id))
  .preload(project: :route).sort_by { |env| [env.name == 'production' ? 0 : 1, env.project.full_path, env.name] }.each do |env|
  next if only.any? && only.exclude?(env.project.full_path)

  deployment = env.last_deployment
  job = deployment&.deployable
  label = "#{env.project.full_path} #{env.name}"
  reason = 'never deployed' unless deployment
  reason ||= 'its job does not exist any more' unless job
  # a second run of this script must not deploy twice
  reason ||= "job #{job.id} was already run again" if job&.retried? && env.deployments.active.exists?
  job = env.project.builds.latest.find_by(pipeline: job.pipeline, name: job.name) || job if job&.retried?
  reason ||= "job #{job.id} cannot be run again (#{job.status}, archived or not allowed)" unless job&.retryable?

  if reason
    failures += 1
    puts "NOT DEPLOYED #{label}: #{reason}"
    next
  end

  what = "#{label}: #{deployment.short_sha} (#{deployment.ref}), job #{job.id}"
  next puts("would deploy #{what}") if dry_run

  result = Ci::RetryJobService.new(env.project, job.user, rate_limit: false).execute(job)
  result.success? ? puts("deploying #{what} -> #{result.payload[:job].id}") : puts("NOT DEPLOYED #{label}: #{result.message}")
  failures += 1 if result.error?
rescue Gitlab::Access::AccessDeniedError
  failures += 1
  puts "NOT DEPLOYED #{label}: #{job.user&.username || 'no user'} may not run job #{job.id} again"
end
puts "#{failures} to deploy by hand" if failures.positive?
