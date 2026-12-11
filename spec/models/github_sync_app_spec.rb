# frozen_string_literal: true

require 'spec_helper'

RSpec.describe GithubSyncApp, feature_category: :source_code_management do
  let_it_be(:group) { create(:group) }
  let_it_be(:subgroup) { create(:group, parent: group) }
  let_it_be(:other_group) { create(:group) }

  def register(namespace, app_id)
    described_class.create!(namespace: namespace, app_id: app_id, private_key: 'key', webhook_secret: 'secret')
  end

  describe '.for_namespace' do
    it 'returns nil when nothing is registered' do
      expect(described_class.for_namespace(group)).to be_nil
    end

    it 'returns the App of the namespace itself' do
      app = register(group, 1)

      expect(described_class.for_namespace(group)).to eq(app)
    end

    it 'goes up to the parents' do
      app = register(group, 1)

      expect(described_class.for_namespace(subgroup)).to eq(app)
    end

    it 'prefers the nearest App' do
      register(group, 1)
      nearest = register(subgroup, 2)

      expect(described_class.for_namespace(subgroup)).to eq(nearest)
    end

    it 'never uses the App of another namespace' do
      register(other_group, 1)

      expect(described_class.for_namespace(group)).to be_nil
    end

    it 'returns nil without a namespace' do
      expect(described_class.for_namespace(nil)).to be_nil
    end
  end

  describe 'validations' do
    it 'accepts one App per namespace' do
      register(group, 1)

      expect(described_class.new(namespace: group, app_id: 2, private_key: 'k', webhook_secret: 's')).not_to be_valid
    end

    it 'accepts a GitHub App only once' do
      register(group, 1)

      expect(described_class.new(namespace: other_group, app_id: 1, private_key: 'k', webhook_secret: 's'))
        .not_to be_valid
    end
  end
end
