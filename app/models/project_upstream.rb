# frozen_string_literal: true

class ProjectUpstream < ApplicationRecord
  REPOSITORY_FORMAT = %r{\A[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+\z}

  belongs_to :project
  has_many :refs, class_name: 'ProjectUpstreamRef', inverse_of: :upstream, dependent: :delete_all

  validates :repository, presence: true, length: { maximum: 255 }, format: { with: REPOSITORY_FORMAT },
    uniqueness: { scope: :project_id, case_sensitive: false }

  scope :enabled, -> { where(enabled: true) }
end
