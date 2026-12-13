# frozen_string_literal: true

module Labels
  class AddDefaultLabelsService
    COLORS = { 'priorité' => '#d9534f', 'type' => '#428bca' }.freeze
    DEFAULT_COLOR = '#6699cc'

    def self.titles
      ENV['DEFAULT_LABELS'].to_s.dup.force_encoding(Encoding::UTF_8).split(',').map(&:strip).reject(&:empty?)
    end

    def initialize(parent)
      @parent = parent
    end

    def execute
      titles = self.class.titles
      return if titles.empty? || parent.labels.with_title(titles).exists?

      titles.each { |title| create(title) }
    end

    private

    attr_reader :parent

    def create(title)
      color = COLORS.fetch(::Gitlab::ScopedLabels.key(title), DEFAULT_COLOR)

      ::Labels::FindOrCreateService.new(nil, parent, title: title, color: color).execute(skip_authorization: true)
    end
  end
end
