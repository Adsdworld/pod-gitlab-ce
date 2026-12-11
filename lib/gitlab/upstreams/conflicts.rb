# frozen_string_literal: true

module Gitlab
  module Upstreams
    class Conflicts
      PATTERN = /\A(?<base>.+)-conflict-\d+\z/

      def self.for(repository)
        Gitlab::SafeRequestStore.fetch("upstream_conflicts:#{repository.full_path}") { new(repository) }
      end

      def initialize(repository)
        @names = repository.branch_names
        @bases = @names.filter_map { |name| PATTERN.match(name)&.[](:base) }.tally
        @name_set = @names.to_set
      end

      def branches_of(*bases)
        wanted = bases.uniq.select { |base| @bases.key?(base) }
        return [] if wanted.empty?

        @names.select { |name| wanted.include?(PATTERN.match(name)&.[](:base)) }.sort
      end

      def base_of(name)
        base = PATTERN.match(name)&.[](:base)
        base if base && @name_set.include?(base)
      end
    end
  end
end
