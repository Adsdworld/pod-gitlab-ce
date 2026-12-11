# frozen_string_literal: true

module Gitlab
  module Upstreams
    class Conflicts
      PATTERN = /\A(?<base>.+)-conflict-\d+\z/

      def initialize(repository)
        @names = repository.branch_names
      end

      def branches_of(*bases)
        bases.uniq.flat_map do |base|
          @names.select { |name| name.start_with?("#{base}-conflict-") && name.match?(PATTERN) && name.match(PATTERN)[:base] == base }
        end.sort
      end

      def base_of(name)
        match = PATTERN.match(name)
        match && @names.include?(match[:base]) ? match[:base] : nil
      end
    end
  end
end
