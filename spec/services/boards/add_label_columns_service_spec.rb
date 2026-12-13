# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Boards::AddLabelColumnsService, feature_category: :planning_views do
  let_it_be(:group) { create(:group) }
  let_it_be(:project) { create(:project, group: group) }
  let_it_be(:board) { create(:board, project: project) }

  before do
    stub_env('BOARD_LABELS', 'statut::disponible, statut::en cours')
  end

  it 'adds one column per label of the top-level group' do
    described_class.new(board).execute

    expect(board.lists.label.map { |list| list.label.title }).to eq(['statut::disponible', 'statut::en cours'])
    expect(group.labels.count).to eq(2)
  end

  it 'leaves a board which already has label columns alone' do
    create(:list, board: board, label: create(:group_label, group: group))

    expect { described_class.new(board).execute }.not_to change { board.lists.count }
  end
end
