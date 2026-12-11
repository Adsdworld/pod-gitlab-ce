# frozen_string_literal: true

class GithubSyncApp < ApplicationRecord
  encrypts :private_key
  encrypts :webhook_secret

  belongs_to :namespace, optional: true
  belongs_to :created_by, class_name: 'User', optional: true

  validates :app_id, :private_key, :webhook_secret, presence: true
  validates :app_id, uniqueness: true
  validates :namespace_id, uniqueness: true, allow_nil: true

  def self.for_namespace(namespace)
    return unless namespace

    ids = namespace.self_and_ancestors(hierarchy_order: :asc).pluck(:id)
    apps = where(namespace_id: ids).index_by(&:namespace_id)

    ids.each { |id| return apps[id] if apps[id] }
    nil
  end

  def self.for_project(project)
    for_namespace(project.namespace)
  end
end
