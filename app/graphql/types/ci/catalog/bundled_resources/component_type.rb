# frozen_string_literal: true

module Types
  module Ci
    module Catalog
      module BundledResources
        # rubocop: disable Graphql/AuthorizeTypes -- Authorization is handled by BundledResourceType
        class ComponentType < BaseObject
          graphql_name 'CiCatalogBundledComponent'
          description 'Component in a version of a bundled CI/CD catalog resource.'

          include ::Types::Ci::Catalog::ComponentInputs

          authorize_granular_token parent_authorizes: :read_catalog_bundled_resource

          field :id, ::Types::GlobalIDType[::Ci::Catalog::BundledResources::Component], null: false,
            experiment: { milestone: '19.7' },
            description: 'ID of the component.'

          field :name, GraphQL::Types::String, null: true,
            experiment: { milestone: '19.7' },
            description: 'Name of the component.'

          field :include_path, GraphQL::Types::String, null: true,
            experiment: { milestone: '19.7' },
            description: 'Path used to include the component (for example, `gitlab.com/components/sast/sast@1.2.0`).'

          field :inputs, [Types::Ci::Inputs::SpecType], null: true,
            experiment: { milestone: '19.7' },
            description: 'Inputs for the component.'
        end
        # rubocop: enable Graphql/AuthorizeTypes
      end
    end
  end
end
