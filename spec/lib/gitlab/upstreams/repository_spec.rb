# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Gitlab::Upstreams::Repository, feature_category: :importers do
  describe '.parse' do
    where(:input, :expected) do
      'Adsdworld/agents'                            | 'Adsdworld/agents'
      '  Adsdworld/agents  '                        | 'Adsdworld/agents'
      'https://github.com/Adsdworld/agents'         | 'Adsdworld/agents'
      'https://github.com/Adsdworld/agents.git'     | 'Adsdworld/agents'
      'https://github.com/Adsdworld/agents/'        | 'Adsdworld/agents'
      'http://www.github.com/Adsdworld/agents'      | 'Adsdworld/agents'
      'git@github.com:Adsdworld/agents.git'         | 'Adsdworld/agents'
      'Adsdworld/my.repo-name_2'                    | 'Adsdworld/my.repo-name_2'
      ''                                            | nil
      'agents'                                      | nil
      'https://gitlab.com/Adsdworld/agents'         | nil
      'https://github.com/Adsdworld'                | nil
      'a/b/c'                                       | nil
      'a/b c'                                       | nil
    end

    with_them do
      it { expect(described_class.parse(input)).to eq(expected) }
    end

    it 'returns nil for nil' do
      expect(described_class.parse(nil)).to be_nil
    end
  end
end
