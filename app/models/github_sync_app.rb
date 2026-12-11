# frozen_string_literal: true

class GithubSyncApp < ApplicationRecord
  encrypts :private_key
  encrypts :webhook_secret

  validates :app_id, :private_key, :webhook_secret, presence: true
end
