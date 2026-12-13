# frozen_string_literal: true

module Boards
  class AddLabelColumnsService
    COLORS = %w[#428bca #f0ad4e #8e44ad #009966 #d9534f].freeze

    def self.titles
      ENV['BOARD_LABELS'].to_s.split(',').map(&:strip).reject(&:empty?)
    end

    def initialize(board)
      @board = board
    end

    def execute
      return if board.lists.label.exists?

      self.class.titles.filter_map { |title| label(title) }.each_with_index do |label, position|
        board.lists.create(list_type: :label, label_id: label.id, position: position)
      end
    end

    private

    attr_reader :board

    def label_parent
      return board.group.root_ancestor if board.group

      board.project.personal? ? board.project : board.project.root_namespace
    end

    def label(title)
      color = COLORS[self.class.titles.index(title) % COLORS.size]

      ::Labels::FindOrCreateService.new(nil, label_parent, title: title, color: color)
        .execute(skip_authorization: true)
    end
  end
end
