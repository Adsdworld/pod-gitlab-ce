# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Gitlab::ScopedLabels, feature_category: :team_planning do
  before do
    stub_env('SCOPED_LABELS', '1')
  end

  describe '.key' do
    using RSpec::Parameterized::TableSyntax

    where(:title, :key) do
      'statut::en cours' | 'statut'
      'a::b::c'          | 'a::b'
      'bug'              | nil
      '::value'          | nil
    end

    with_them do
      it { expect(described_class.key(title)).to eq(key) }
    end
  end

  describe 'on an issue' do
    let_it_be(:project) { create(:project) }
    let_it_be(:user) { create(:user, maintainer_of: project) }
    let_it_be(:available) { create(:label, project: project, title: 'statut::disponible') }
    let_it_be(:ongoing) { create(:label, project: project, title: 'statut::en cours') }
    let_it_be(:bug) { create(:label, project: project, title: 'bug') }

    let(:issue) { create(:issue, project: project, labels: [available, bug]) }

    def update(params)
      Issues::UpdateService.new(container: project, current_user: user, params: params).execute(issue)
      issue.reload.labels
    end

    it 'replaces the label of the same key' do
      expect(update(add_label_ids: [ongoing.id])).to contain_exactly(ongoing, bug)
    end

    it 'keeps the last requested label of a key' do
      expect(update(label_ids: [ongoing.id, available.id, bug.id])).to contain_exactly(ongoing, bug)
    end

    it 'keeps both labels when scoped labels are disabled' do
      stub_env('SCOPED_LABELS', '')

      expect(update(add_label_ids: [ongoing.id])).to contain_exactly(available, ongoing, bug)
    end
  end
end
