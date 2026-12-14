# frozen_string_literal: true

FactoryBot.define do
  factory :namespace_ci_runner, class: 'Namespaces::CiRunner' do
    association :namespace, factory: :group
    kube_namespace { "ci-g#{namespace.id}" }
  end
end
