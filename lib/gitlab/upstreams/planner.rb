# frozen_string_literal: true

module Gitlab
  module Upstreams
    class Planner
      Result = Struct.new(:targets, :conflicts, :hub_empty)

      def initialize(hub:, upstreams:, state:, ancestor:)
        @hub = hub
        @upstreams = upstreams
        @state = hub.empty? || upstreams.values.any?(&:empty?) ? {} : state
        @ancestor = ancestor
      end

      def plan
        @result = Result.new({}, [], @hub.empty?)
        names = (@hub.keys + @upstreams.values.flat_map(&:keys) + @state.values.flat_map(&:keys)).uniq
        @taken = names.to_h { |name| [name, true] }
        names.sort.each { |name| resolve(name) }
        @result
      end

      private

      def resolve(name)
        base = @state.values.filter_map { |refs| refs[name] }.first&.last
        changed = changes(name, base)
        values = changed.map(&:last).uniq

        @result.targets[name] =
          case values.size
          when 0 then @hub[name]
          when 1 then values.first
          else settle(name, base, changed)
          end
      end

      def changes(name, base)
        changed = []
        changed << [:hub, @hub[name]] if @hub[name] != base
        @upstreams.each do |id, refs|
          changed << [id, refs[name]] if refs[name] != @state.dig(id, name)&.first
        end
        changed.unshift([:hub, @hub[name]]) if unseen_upstream_value?(name, base, changed)
        changed
      end

      def unseen_upstream_value?(name, base, changed)
        return false if base.nil? || @hub[name].nil? || changed.any? { |id, _| id == :hub }

        changed.any? { |id, value| id != :hub && value && @state.dig(id, name).nil? }
      end

      def settle(name, base, changed)
        present = changed.filter_map(&:last).uniq
        return present.first if present.size == 1

        newest = fast_forward(base, present)
        return newest if newest

        winner = changed.find(&:last).last
        present.each { |value| set_aside(name, value) unless value == winner || ancestor?(value, winner) }
        winner
      end

      def fast_forward(base, present)
        return unless base.nil? || present.all? { |value| ancestor?(base, value) }

        present.find { |candidate| present.all? { |value| value == candidate || ancestor?(value, candidate) } }
      end

      def ancestor?(from, to)
        @ancestor.call(from, to)
      end

      def set_aside(name, value)
        return if @taken.keys.any? { |other| other.start_with?("#{name}-conflict-") && @hub[other] == value }

        number = 1
        number += 1 while @taken["#{name}-conflict-#{number}"]
        copy = "#{name}-conflict-#{number}"
        @taken[copy] = true
        @result.targets[copy] = value
        @result.conflicts << [name, copy, value]
      end
    end
  end
end
