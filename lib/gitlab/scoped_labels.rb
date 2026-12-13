# frozen_string_literal: true

module Gitlab
  module ScopedLabels
    DELIMITER = '::'

    class << self
      def enabled?
        ENV['SCOPED_LABELS'].present?
      end

      def key(title)
        key, delimiter, _value = title.rpartition(DELIMITER)

        key if delimiter.present? && key.present?
      end

      def exclude(label_ids, added_ids)
        return label_ids unless enabled? && added_ids.any?

        keys = ::Label.id_in(label_ids).pluck(:id, :title).to_h.transform_values { |title| key(title) }
        winners = added_ids.filter_map { |id| [keys[id], id] if keys[id] }.to_h

        label_ids.reject { |id| winners.key?(keys[id]) && winners[keys[id]] != id }
      end
    end
  end
end
