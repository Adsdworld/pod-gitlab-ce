# frozen_string_literal: true

FactoryBot.define do
  factory :project_environment_agent, class: 'Projects::EnvironmentAgent' do
    project
    environment_slug { 'production' }
    namespace { "p#{project.id}-production" }
  end
end
