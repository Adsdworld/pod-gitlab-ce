# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Mcp::Tools::WorkItems::SaveWorkItemSavedViewService, feature_category: :mcp_server do
  let_it_be(:user) { create(:user) }
  let_it_be(:group) { create(:group, :private, developers: user) }
  let_it_be(:project) { create(:project, :private, group: group) }

  let(:service) { described_class.new(name: 'save_work_item_saved_view') }

  subject(:result) { service.execute(params: { arguments: arguments }) }

  before do
    service.set_cred(current_user: user)
  end

  describe 'class configuration', :aggregate_failures do
    it 'registers version 0.1.0 as a destructive work_items write tool' do
      expect(described_class.available_versions).to include('0.1.0')
      expect(service.toolset).to eq(:work_items)
      expect(service.annotations).to eq(
        title: 'Create work item saved view',
        readOnlyHint: false,
        destructiveHint: true,
        idempotentHint: false,
        openWorldHint: false
      )
    end

    it 'locks the input schema' do
      expect(described_class.version_metadata('0.1.0')[:input_schema]).to eq(
        type: 'object',
        properties: {
          url: { type: 'string', description: 'GitLab URL for the project or group.' },
          group_id: { type: 'string', description: 'ID or path of the group.' },
          project_id: { type: 'string', description: 'ID or path of the project.' },
          name: { type: 'string', description: 'Name of the saved view.' },
          description: { type: 'string', description: 'Description of the saved view.' },
          display_settings: {
            type: 'object',
            description: 'Display settings for the saved view, for example {"viewMode": "board"}.',
            properties: {
              viewMode: {
                type: 'string',
                enum: %w[list board table],
                description: 'Layout the saved view opens in. board and table open only in namespaces where ' \
                  'those views are available, so the view can fail to open elsewhere.'
              },
              hiddenMetadataKeys: {
                type: 'array',
                items: {
                  type: 'string',
                  enum: %w[
                    aiSession assignee blocked blocking dates health labels milestone parent popularity
                    weight comments iteration status
                  ]
                },
                uniqueItems: true,
                description: 'Work item fields to hide in the view.'
              },
              showEmptyGroups: {
                type: 'boolean',
                description: 'Whether to show groups, such as board columns, that have no work items.'
              },
              groupSort: {
                type: 'string',
                enum: %w[asc desc],
                description: 'Order of groups, such as board columns: ascending or descending.'
              }
            },
            additionalProperties: false
          },
          sort: {
            type: 'string',
            enum: %w[
              CLOSED_AT_ASC CLOSED_AT_DESC ESCALATION_STATUS_ASC ESCALATION_STATUS_DESC POPULARITY_ASC
              POPULARITY_DESC PRIORITY_ASC PRIORITY_DESC RELATIVE_POSITION_ASC SEVERITY_ASC SEVERITY_DESC
              UPDATED_DESC UPDATED_ASC CREATED_DESC CREATED_ASC TITLE_ASC TITLE_DESC
            ],
            description: 'Sort order for the work items in the saved view. Newest first (CREATED_DESC) unless set.'
          },
          is_private: {
            type: 'boolean',
            description: 'Whether only you can see the saved view. The saved view is private unless this is false.'
          }
        },
        required: ['name']
      )
    end

    it 'only offers display settings that the model JSON schema accepts' do
      model_properties = Gitlab::Json::SafeParser.parse(
        File.read(Rails.root.join('app/validators/json_schemas/work_item_user_preference_display_settings.json'))
      )['properties']
      declared = service.input_schema.dig(:properties, :display_settings, :properties).deep_stringify_keys

      expect(model_properties.keys).to include(*declared.keys)

      declared.each do |key, property|
        model_enum = model_properties.dig(key, 'enum') || model_properties.dig(key, 'items', 'enum')
        enum = property['enum'] || property.dig('items', 'enum')

        expect(model_enum).to include(*enum) if enum
      end
    end
  end

  describe '#perform_default' do
    let(:arguments) { { group_id: group.full_path, name: 'Open bugs' } }

    it 'delegates to perform_v0_1_0' do
      expect(service).to receive(:perform_v0_1_0).with(arguments)

      service.send(:perform_default, arguments)
    end
  end

  describe '#execute', :aggregate_failures do
    context 'with group_id' do
      let(:arguments) { { group_id: group.full_path, name: 'Open bugs' } }

      it 'creates the saved view in the group' do
        expect(result[:isError]).to be(false)

        saved_view = WorkItems::SavedViews::SavedView.find(result[:structuredContent]['id'])
        expect(saved_view).to have_attributes(namespace: group, name: 'Open bugs', private: true)
      end
    end

    context 'with project_id' do
      let(:arguments) { { project_id: project.full_path, name: 'Project view', is_private: false } }

      it 'creates a shared saved view in the project' do
        expect(result[:isError]).to be(false)

        saved_view = WorkItems::SavedViews::SavedView.find(result[:structuredContent]['id'])
        expect(saved_view).to have_attributes(namespace: project.project_namespace, private: false)
      end
    end

    context 'with display_settings' do
      let(:display_settings) do
        { viewMode: 'board', hiddenMetadataKeys: %w[labels weight], showEmptyGroups: false, groupSort: 'desc' }
      end

      let(:arguments) { { group_id: group.full_path, name: 'Board', display_settings: display_settings } }

      it 'saves the display settings' do
        expect(result[:isError]).to be(false)
        expect(result[:structuredContent]['displaySettings']).to eq(display_settings.deep_stringify_keys)
      end
    end

    context 'with a display_settings key that the model accepts but the tool does not offer' do
      let(:arguments) do
        { group_id: group.full_path, name: 'Board', display_settings: { collapsedGroups: ['1'] } }
      end

      it 'returns a validation error without creating the saved view' do
        expect { result }.not_to change { WorkItems::SavedViews::SavedView.count }

        expect(result[:isError]).to be(true)
        expect(result[:content].first[:text]).to eq('Validation error: display_settings/collapsedGroups is invalid')
      end
    end

    context 'with an unknown display_settings key' do
      let(:arguments) { { group_id: group.full_path, name: 'Board', display_settings: { layout: 'board' } } }

      it 'returns a validation error without creating the saved view' do
        expect { result }.not_to change { WorkItems::SavedViews::SavedView.count }

        expect(result[:isError]).to be(true)
        expect(result[:content].first[:text]).to eq('Validation error: display_settings/layout is invalid')
      end
    end

    context 'without a name' do
      let(:arguments) { { group_id: group.full_path } }

      it 'returns a validation error' do
        expect(result[:isError]).to be(true)
        expect(result[:reason]).to eq(:bad_request)
        expect(result[:content].first[:text]).to eq('Validation error: name is missing')
      end
    end

    context 'when the user cannot read the group' do
      let(:arguments) { { group_id: group.full_path, name: 'Open bugs' } }

      before do
        service.set_cred(current_user: create(:user))
      end

      it 'does not create the saved view' do
        expect { result }.not_to change { WorkItems::SavedViews::SavedView.count }

        expect(result[:isError]).to be(true)
        expect(result[:reason]).to eq(:unauthorized)
      end
    end
  end
end
