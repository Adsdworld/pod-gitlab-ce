# frozen_string_literal: true

FactoryBot.define do
  factory :namespace_zulip_organization, class: 'Namespaces::ZulipOrganization' do
    namespace factory: :group
    sequence(:url) { |n| "https://zulip-#{n}.example.com" }
    source { :linked }
    status { :ready }
  end
end
