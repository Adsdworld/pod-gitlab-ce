# frozen_string_literal: true

module Gitlab
  module Upstreams
    module Repository
      PATTERNS = [
        %r{\Ahttps?://(?:www\.)?github\.com/(?<owner>[A-Za-z0-9_.-]+)/(?<name>[A-Za-z0-9_.-]+?)(?:\.git)?/?\z}i,
        %r{\Agit@github\.com:(?<owner>[A-Za-z0-9_.-]+)/(?<name>[A-Za-z0-9_.-]+?)(?:\.git)?\z}i,
        %r{\A(?<owner>[A-Za-z0-9_.-]+)/(?<name>[A-Za-z0-9_.-]+?)(?:\.git)?\z}
      ].freeze

      def self.parse(input)
        text = input.to_s.strip

        PATTERNS.each do |pattern|
          match = pattern.match(text)
          return "#{match[:owner]}/#{match[:name]}" if match
        end

        nil
      end
    end
  end
end
