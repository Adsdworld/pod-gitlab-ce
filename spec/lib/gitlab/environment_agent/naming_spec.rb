# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Gitlab::EnvironmentAgent::Naming, feature_category: :groups_and_projects do
  describe '.namespace' do
    it 'combines the project id and the environment slug' do
      expect(described_class.namespace(42, 'production')).to eq('p42-production')
    end

    it 'accepts a string project id' do
      expect(described_class.namespace('7', 'preproduction')).to eq('p7-preproduction')
    end

    it 'rejects a project id that is not an integer' do
      expect { described_class.namespace('abc', 'production') }.to raise_error(ArgumentError)
    end

    it 'is always a valid RFC 1123 label' do
      ['production', 'review/Feature_X', 'A' * 200, '---', '', nil, 'é à ü'].each do |slug|
        name = described_class.namespace(123_456, slug)

        expect(name).to match(/\A[a-z0-9]([-a-z0-9]*[a-z0-9])?\z/)
        expect(name.length).to be <= 60
      end
    end

    it 'sanitizes slugs that are not already clean and adds a hash' do
      name = described_class.namespace(1, 'Review/Feature_X')

      expect(name).to match(/\Ap1-review-feature-x-[0-9a-f]{8}\z/)
    end

    it 'falls back to a generic slug when nothing usable remains' do
      expect(described_class.namespace(1, '---')).to match(/\Ap1-env-[0-9a-f]{8}\z/)
      expect(described_class.namespace(1, nil)).to match(/\Ap1-env-[0-9a-f]{8}\z/)
    end

    it 'truncates long slugs to 60 characters and keeps them distinct' do
      first = described_class.namespace(1, "#{'a' * 100}1")
      second = described_class.namespace(1, "#{'a' * 100}2")

      expect(first.length).to eq(60)
      expect(first).not_to eq(second)
    end

    it 'does not leave a dash before the hash' do
      expect(described_class.namespace(1, "#{'a' * 46}-#{'b' * 20}")).not_to include('--')
    end

    it 'keeps two slugs that sanitize identically apart' do
      expect(described_class.namespace(1, 'a_b')).not_to eq(described_class.namespace(1, 'a-b'))
    end

    it 'separates projects sharing an environment name' do
      expect(described_class.namespace(1, 'production')).not_to eq(described_class.namespace(2, 'production'))
    end
  end

  describe '.agent_name' do
    it 'matches the namespace' do
      expect(described_class.agent_name(42, 'production')).to eq(described_class.namespace(42, 'production'))
    end
  end

  describe '.kube_context' do
    it 'is the project path followed by the agent name' do
      expect(described_class.kube_context('cleanmyinbox/landing', 42, 'production'))
        .to eq('cleanmyinbox/landing:p42-production')
    end
  end

  describe '.connectors_namespace' do
    it 'stays a valid namespace name for the longest environment' do
      name = described_class.connectors_namespace(123_456, 'a' * 200)

      expect(name).to start_with('gl-p123456-')
      expect(name.length).to be <= 63
    end
  end

  describe '.project_prefix' do
    it 'does not match the agents of another project' do
      prefix = described_class.project_prefix(1)

      expect(described_class.namespace(1, 'production')).to start_with(prefix)
      expect(described_class.namespace(12, 'production')).not_to start_with(prefix)
    end
  end

  describe '.sanitize' do
    it 'lowercases and collapses separators' do
      expect(described_class.sanitize('Feature__Foo//Bar')).to eq('feature-foo-bar')
    end
  end
end
