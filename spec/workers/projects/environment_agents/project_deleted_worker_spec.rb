# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Projects::EnvironmentAgents::ProjectDeletedWorker, feature_category: :groups_and_projects do
  let(:event) { Projects::ProjectDeletedEvent.new(data: { project_id: 12, namespace_id: 3 }) }

  it_behaves_like 'subscribe to event' do
    before do
      allow(Projects::EnvironmentAgents::TeardownService).to receive(:delete_all_for_project)
    end
  end

  it 'removes the agents of the deleted project' do
    expect(Projects::EnvironmentAgents::TeardownService).to receive(:delete_all_for_project).with(12)

    consume_event(subscriber: described_class, event: event)
  end
end
