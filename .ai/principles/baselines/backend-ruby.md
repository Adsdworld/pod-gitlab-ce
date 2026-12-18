### Log Field Standards

- When adding or changing a log field, define it in the [LabKit Ruby Fields module](https://gitlab.com/gitlab-org/ruby/gems/labkit-ruby/-/blob/master/lib/labkit/fields.rb) and follow the [Field Standardization Guidelines](https://handbook.gitlab.com/handbook/engineering/architecture/design-documents/observability_field_standardisation/), so all GitLab services emit the same field names.
- Import common logging fields from the LabKit Ruby Fields module instead of redefining them.
- DO NOT generate log field names dynamically.
