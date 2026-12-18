# frozen_string_literal: true

module Resolvers
  module Ci
    module Catalog
      module Resources
        class VersionsResolver < BaseResolver
          type Types::Ci::Catalog::Resources::VersionType.connection_type, null: true

          # Any VersionType field that reads `release` (directly or through `sha` or `author_id`) must be listed here.
          RELEASE_FIELDS = %i[author commit readme readme_html].freeze

          argument :name, GraphQL::Types::String,
            required: false,
            description: 'Name of the version.'

          argument :search, GraphQL::Types::String,
            required: false,
            description: 'Search term to filter versions by name.'

          extras [:lookahead]

          alias_method :catalog_resource, :object

          def resolve(lookahead:, name: nil, search: nil)
            if name
              ::Ci::Catalog::Resources::Version.for_catalog_resources(catalog_resource).by_name(name)
            elsif search
              ::Ci::Catalog::Resources::Version.for_catalog_resources(catalog_resource).search_by_version(search)
            else
              limit = per_resource_limit(lookahead)

              if limit || !windowed_loading?
                fetch_catalog_resources_versions(limit)
              else
                fetch_windowed_versions(selects_release_fields?(lookahead))
              end
            end
          end

          private

          def fetch_catalog_resources_versions(limit)
            BatchLoader::GraphQL.for(catalog_resource).batch(key: limit, default_value: []) do |resources, loader|
              versions = ::Ci::Catalog::Resources::Version.versions_for_catalog_resources(
                resources, limit: limit, preload_components: !windowed_loading?
              )
              resources_by_id = resources.index_by(&:id)

              versions.group_by(&:catalog_resource_id).each do |catalog_resource_id, resource_versions|
                loader.call(resources_by_id[catalog_resource_id], resource_versions)
              end
            end
          end

          # @note One COUNT for every resource on the page, then one query per resource for its page only.
          def fetch_windowed_versions(preload_release)
            BatchLoader::GraphQL.for(catalog_resource).batch(key: preload_release) do |resources, loader|
              totals = ::Ci::Catalog::Resources::Version.version_counts_by_catalog_resource(resources)
              ActiveRecord::Associations::Preloader.new(
                records: resources, associations: { project: [:route, { namespace: :route }] }
              ).call

              resources.each do |resource|
                window = ->(offset, limit) do
                  ::Ci::Catalog::Resources::Version.versions_window_for_catalog_resource(
                    resource, offset: offset, limit: limit, preload_release: preload_release
                  )
                end

                loader.call(resource, ::Gitlab::Graphql::WindowedArray.new(totals.fetch(resource.id, 0), window))
              end
            end
          end

          def windowed_loading?
            Feature.enabled?(:ci_catalog_windowed_versions_loading, Feature.current_request)
          end

          def selects_release_fields?(lookahead)
            [lookahead.selection(:nodes), lookahead.selection(:edges).selection(:node)].any? do |node|
              RELEASE_FIELDS.any? { |field| node.selects?(field) }
            end
          end

          def per_resource_limit(lookahead)
            arguments = lookahead.arguments
            return unless arguments[:first]
            return if arguments.values_at(:after, :before, :last).any?
            return if lookahead.selects?(:count)

            arguments[:first].clamp(0, context.schema.default_max_page_size) + 1
          end
        end
      end
    end
  end
end
