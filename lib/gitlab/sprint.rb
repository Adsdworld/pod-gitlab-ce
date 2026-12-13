# frozen_string_literal: true

module Gitlab
  class Sprint
    BOARD_NAME = 'Sprint planning'
    DEFAULT_BOARD_NAME = 'Development'
    TITLE_FORMAT = '%g.%V'
    HORIZON = 5.years

    attr_reader :start_date

    class << self
      def time_zone
        name = ENV['SPRINT_TIME_ZONE'].presence
        ActiveSupport::TimeZone[name] if name
      end

      def enabled?
        time_zone.present?
      end

      def current
        new(Time.current.in_time_zone(time_zone).to_date)
      end

      def upcoming
        first = current.start_date
        first.step(first + HORIZON, 7).map { |date| new(date) }
      end
    end

    def initialize(date)
      @start_date = date.beginning_of_week(:monday)
    end

    def due_date
      start_date + 6
    end

    def title
      start_date.strftime(TITLE_FORMAT)
    end
  end
end
