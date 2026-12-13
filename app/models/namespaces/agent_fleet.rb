# frozen_string_literal: true

module Namespaces
  class AgentFleet < ApplicationRecord
    MAX_TOKEN_LENGTH = 1000
    PROJECTS = { agents_project: 'agents', data_project: 'agents-data', fleet_project: 'agents-fleet' }.freeze

    self.table_name = 'namespace_agent_fleets'

    belongs_to :namespace, class_name: 'Group', inverse_of: :agent_fleet
    belongs_to :created_by, class_name: 'User', optional: true
    belongs_to :agents_project, class_name: 'Project', optional: true
    belongs_to :data_project, class_name: 'Project', optional: true
    belongs_to :fleet_project, class_name: 'Project', optional: true

    enum :status, { ready: 0, pending: 1, failed: 2 }, prefix: true
    enum :provider, { anthropic: 0 }, prefix: true

    encrypts :token

    validates :namespace_id, uniqueness: true
    validates :token, length: { maximum: MAX_TOKEN_LENGTH }, format: { with: /\A\S+\z/ }, allow_nil: true
  end
end
