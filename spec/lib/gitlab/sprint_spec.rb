# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Gitlab::Sprint, feature_category: :planning_views do
  before do
    stub_env('SPRINT_TIME_ZONE', 'Europe/Paris')
  end

  describe '.enabled?' do
    it { expect(described_class).to be_enabled }

    it 'is disabled without a time zone' do
      stub_env('SPRINT_TIME_ZONE', '')

      expect(described_class).not_to be_enabled
    end

    it 'is disabled with an unknown time zone' do
      stub_env('SPRINT_TIME_ZONE', 'Mars/Olympus')

      expect(described_class).not_to be_enabled
    end
  end

  describe '.current' do
    it 'changes on Monday at midnight in the time zone' do
      travel_to(Time.utc(2026, 12, 13, 22, 59)) { expect(described_class.current.title).to eq('26.50') }
      travel_to(Time.utc(2026, 12, 13, 23, 0)) { expect(described_class.current.title).to eq('26.51') }
    end

    it 'keeps the ISO year of a week which spans two years' do
      travel_to(Time.utc(2027, 1, 2, 12)) do
        sprint = described_class.current

        expect([sprint.title, sprint.start_date, sprint.due_date])
          .to eq(['26.53', Date.new(2026, 12, 28), Date.new(2027, 1, 3)])
      end
    end
  end

  describe '.upcoming' do
    it 'returns every week until the horizon' do
      stub_const("#{described_class}::HORIZON", 2.weeks)

      travel_to(Time.utc(2026, 12, 23, 12)) do
        expect(described_class.upcoming.map(&:title)).to eq(%w[26.52 26.53 27.01])
      end
    end
  end
end
