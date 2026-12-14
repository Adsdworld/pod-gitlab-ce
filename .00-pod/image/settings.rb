# frozen_string_literal: true

# Applied after the migrations at each start: nothing is sent out of the instance
off = %i[
  usage_ping_enabled usage_ping_features_enabled include_optional_metrics_in_service_ping
  version_check_enabled gitlab_product_usage_data_enabled snowplow_enabled sentry_enabled
  gravatar_enabled prometheus_metrics_enabled
]

settings = ApplicationSetting.current_without_cache || ApplicationSetting.create_from_defaults
off.select { |name| settings.has_attribute?(name) }.each { |name| settings[name] = false }
# On by default since 19.6, and refused without object storage
settings.ci_job_live_trace_enabled = false if settings.respond_to?(:ci_job_live_trace_enabled=)
# No self-registration: the sign-up form on the home page is off, accounts are created by an admin
settings.signup_enabled = false if settings.respond_to?(:signup_enabled=)
settings.save!
ApplicationSetting.expire
puts "settings: #{off.select { |name| settings.has_attribute?(name) }.join(', ')} are off"
