# frozen_string_literal: true

class ProjectUpstreamRef < ApplicationRecord
  belongs_to :upstream, class_name: 'ProjectUpstream', foreign_key: :project_upstream_id, inverse_of: :refs
  belongs_to :project

  validates :ref, presence: true, length: { maximum: 1024 }
end
