# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'POST /api/v1/contacts', type: :request do
  let(:service_token) { 'spec-service-token' }
  let(:headers) do
    {
      'X-Service-Token' => service_token
    }
  end

  before do
    ENV['EVOAI_CRM_API_TOKEN'] = service_token
  end

  after do
    ENV.delete('EVOAI_CRM_API_TOKEN')
    Current.reset
  end

  def json_response
    JSON.parse(response.body)
  end

  it 'creates contact with one label and persists it' do
    post '/api/v1/contacts',
         params: { name: 'John One', email: 'john-one@example.com', labels: ['vip'] },
         headers: headers,
         as: :json

    expect(response).to have_http_status(:created)
    created_contact = Contact.find_by(email: 'john-one@example.com')
    expect(created_contact).to be_present
    expect(created_contact.label_list).to eq(['vip'])
  end

  it 'creates contact with multiple labels and persists them normalized' do
    post '/api/v1/contacts',
         params: { name: 'John Multi', email: 'john-multi@example.com', labels: [' vip ', 'sales'] },
         headers: headers,
         as: :json

    expect(response).to have_http_status(:created)
    created_contact = Contact.find_by(email: 'john-multi@example.com')
    expect(created_contact).to be_present
    expect(created_contact.label_list).to match_array(%w[vip sales])
  end

  it 'creates contact without labels preserving existing behavior' do
    post '/api/v1/contacts',
         params: { name: 'John Plain', email: 'john-plain@example.com' },
         headers: headers,
         as: :json

    expect(response).to have_http_status(:created)
    created_contact = Contact.find_by(email: 'john-plain@example.com')
    expect(created_contact).to be_present
    expect(created_contact.label_list).to eq([])
  end

  it 'returns controlled 4xx for malformed labels payload' do
    post '/api/v1/contacts',
         params: { name: 'Invalid Labels', email: 'invalid-labels@example.com', labels: 'vip' },
         headers: headers,
         as: :json

    expect(response).to have_http_status(:unprocessable_content)
    expect(json_response.dig('error', 'code')).to eq('INVALID_PARAMETER')
  end
end

RSpec.describe Api::V1::ContactsController, type: :controller do
  describe '#listable_contacts' do
    subject(:listable_contact_ids) { controller.send(:listable_contacts).pluck(:id) }

    let!(:resolved_contact) { Contact.create!(name: 'Has Email', email: 'has-email@example.com') }
    let!(:name_only_contact) { Contact.create!(name: 'Name Only Contact') }
    let!(:blank_name_contact) { Contact.create!(name: '   ') }

    before do
      allow(controller).to receive(:params).and_return(ActionController::Parameters.new)
    end

    after do
      Current.reset
    end

    it 'includes contacts with resolved identity and contacts with only name' do
      expect(listable_contact_ids).to include(resolved_contact.id, name_only_contact.id)
      expect(listable_contact_ids).not_to include(blank_name_contact.id)
    end

    it 'lists a contact once even when it has more than one contact_inbox' do
      channel = Channel::Api.create!
      inbox_a = Inbox.create!(name: 'Inbox A', channel: channel)
      inbox_b = Inbox.create!(name: 'Inbox B', channel: Channel::Api.create!)
      ContactInbox.create!(contact: resolved_contact, inbox: inbox_a, source_id: SecureRandom.hex(8))
      ContactInbox.create!(contact: resolved_contact, inbox: inbox_b, source_id: SecureRandom.hex(8))

      expect(listable_contact_ids.count { |id| id == resolved_contact.id }).to eq(1)
    end
  end

  describe '#invalid_contact_labels_payload?' do
    subject(:invalid_payload) { controller.send(:invalid_contact_labels_payload?) }

    before do
      allow(controller).to receive(:params).and_return(ActionController::Parameters.new(raw_params))
      allow(controller).to receive(:permitted_params).and_return(ActionController::Parameters.new(permitted_params))
    end

    context 'when labels is a string in raw payload' do
      let(:raw_params) { { labels: 'vip' } }
      let(:permitted_params) { {} }

      it 'returns true' do
        expect(invalid_payload).to be(true)
      end
    end

    context 'when labels contains blank values' do
      let(:raw_params) { { labels: ['vip', ' '] } }
      let(:permitted_params) { { labels: ['vip', ' '] } }

      it 'returns true' do
        expect(invalid_payload).to be(true)
      end
    end

    context 'when labels is a valid string array' do
      let(:raw_params) { { labels: [' vip ', 'sales'] } }
      let(:permitted_params) { { labels: [' vip ', 'sales'] } }

      it 'returns false' do
        expect(invalid_payload).to be(false)
      end
    end
  end

  describe '#contact_create_params' do
    subject(:create_params) { controller.send(:contact_create_params) }

    before do
      allow(controller).to receive(:permitted_params).and_return(
        ActionController::Parameters.new(
          name: 'John',
          email: 'john@example.com',
          labels: [' vip ', 'sales'],
          avatar_url: 'https://example.com/avatar.png',
          company_ids: ['1']
        )
      )
    end

    it 'maps labels to label_list and removes unsupported keys' do
      expect(create_params.to_unsafe_h).to include('name' => 'John', 'email' => 'john@example.com')
      expect(create_params[:label_list]).to eq(['vip', 'sales'])
      expect(create_params).not_to have_key(:labels)
      expect(create_params).not_to have_key(:avatar_url)
      expect(create_params).not_to have_key(:company_ids)
    end
  end
end

RSpec.describe 'Api::V1::ContactsController', type: :request do
  describe 'DELETE /api/v1/contacts/:id' do
    let(:user) { User.create!(email: "contacts-delete-#{SecureRandom.hex(4)}@example.com", name: 'Test User') }
    let(:contact) { Contact.create!(name: 'Test Contact', email: 'contact@example.com') }
    let(:headers) do
      {
        'X-Service-Token' => 'spec-service-token'
      }
    end

    before do
      ENV['EVOAI_CRM_API_TOKEN'] = 'spec-service-token'
      Current.user = user
    end

    after do
      ENV.delete('EVOAI_CRM_API_TOKEN')
      Current.reset
    end

    context 'when contact has pipeline items directly linked (leads)' do
      let!(:pipeline) { Pipeline.create!(name: 'Test Pipeline', pipeline_type: 'sales', created_by: user) }
      let!(:pipeline_stage) { PipelineStage.create!(pipeline: pipeline, name: 'Stage 1', position: 1) }
      let!(:pipeline_item) do
        PipelineItem.create!(
          pipeline: pipeline,
          pipeline_stage: pipeline_stage,
          contact: contact,
          entered_at: Time.current
        )
      end

      it 'deletes the contact and removes all directly linked pipeline items' do
        expect(PipelineItem.exists?(pipeline_item.id)).to be true

        delete "/api/v1/contacts/#{contact.id}", headers: headers

        expect(response).to have_http_status(:ok)
        expect(Contact.exists?(contact.id)).to be false
        expect(PipelineItem.exists?(pipeline_item.id)).to be false
      end
    end

    context 'when contact has pipeline items linked via conversations (deals)' do
      let!(:channel_deals) { Channel::Api.create! }
      let!(:inbox) { Inbox.create!(name: 'Test Inbox', channel: channel_deals) }
      let!(:contact_inbox) { ContactInbox.create!(contact: contact, inbox: inbox, source_id: SecureRandom.hex(8)) }
      let!(:conversation) { Conversation.create!(inbox: inbox, contact: contact, contact_inbox: contact_inbox) }
      let!(:pipeline) { Pipeline.create!(name: 'Test Pipeline', pipeline_type: 'custom', created_by: user) }
      let!(:pipeline_stage) { PipelineStage.create!(pipeline: pipeline, name: 'Stage 1', position: 1) }
      let!(:pipeline_item) do
        PipelineItem.create!(
          pipeline: pipeline,
          pipeline_stage: pipeline_stage,
          conversation: conversation,
          entered_at: Time.current
        )
      end

      it 'deletes the contact and removes all pipeline items linked via conversations' do
        expect(PipelineItem.exists?(pipeline_item.id)).to be true
        expect(pipeline_item.conversation_id).to eq(conversation.id)

        delete "/api/v1/contacts/#{contact.id}", headers: headers

        expect(response).to have_http_status(:ok)
        expect(Contact.exists?(contact.id)).to be false
        expect(PipelineItem.exists?(pipeline_item.id)).to be false
      end
    end

    # EVO-2186: macro_executions has a FK to conversations with no dependent: :destroy,
    # so destroying the conversation used to raise PG::ForeignKeyViolation -> 422.
    context 'when contact has a conversation with macro_executions' do
      let!(:channel_macro) { Channel::Api.create! }
      let!(:inbox) { Inbox.create!(name: 'Test Inbox', channel: channel_macro) }
      let!(:contact_inbox) { ContactInbox.create!(contact: contact, inbox: inbox, source_id: SecureRandom.hex(8)) }
      let!(:conversation) { Conversation.create!(inbox: inbox, contact: contact, contact_inbox: contact_inbox) }
      let!(:macro) { Macro.create!(name: 'Test Macro', actions: {}, created_by: user, updated_by: user) }
      let!(:macro_execution) { MacroExecution.create!(macro: macro, conversation: conversation, user: user) }

      it 'deletes the contact without a FK violation, removing macro_executions' do
        expect(MacroExecution.exists?(macro_execution.id)).to be true

        delete "/api/v1/contacts/#{contact.id}", headers: headers

        expect(response).to have_http_status(:ok)
        expect(Contact.exists?(contact.id)).to be false
        expect(MacroExecution.exists?(macro_execution.id)).to be false
      end
    end

    context 'when contact has both direct and conversation-linked pipeline items' do
      let!(:channel_both) { Channel::Api.create! }
      let!(:inbox) { Inbox.create!(name: 'Test Inbox', channel: channel_both) }
      let!(:contact_inbox) { ContactInbox.create!(contact: contact, inbox: inbox, source_id: SecureRandom.hex(8)) }
      let!(:conversation) { Conversation.create!(inbox: inbox, contact: contact, contact_inbox: contact_inbox) }
      let!(:lead_pipeline) { Pipeline.create!(name: 'Lead Pipeline', pipeline_type: 'sales', created_by: user) }
      let!(:deal_pipeline) { Pipeline.create!(name: 'Deal Pipeline', pipeline_type: 'custom', created_by: user) }
      let!(:lead_stage) { PipelineStage.create!(pipeline: lead_pipeline, name: 'Stage 1', position: 1) }
      let!(:deal_stage) { PipelineStage.create!(pipeline: deal_pipeline, name: 'Stage 1', position: 1) }
      let!(:lead_item) do
        PipelineItem.create!(
          pipeline: lead_pipeline,
          pipeline_stage: lead_stage,
          contact: contact,
          entered_at: Time.current
        )
      end
      let!(:deal_item) do
        PipelineItem.create!(
          pipeline: deal_pipeline,
          pipeline_stage: deal_stage,
          conversation: conversation,
          entered_at: Time.current
        )
      end

      it 'deletes the contact and removes all related pipeline items (both types)' do
        expect(PipelineItem.exists?(lead_item.id)).to be true
        expect(PipelineItem.exists?(deal_item.id)).to be true

        delete "/api/v1/contacts/#{contact.id}", headers: headers

        expect(response).to have_http_status(:ok)
        expect(Contact.exists?(contact.id)).to be false
        expect(PipelineItem.exists?(lead_item.id)).to be false
        expect(PipelineItem.exists?(deal_item.id)).to be false
      end
    end

    context 'when contact has no pipeline items' do
      it 'deletes the contact successfully' do
        delete "/api/v1/contacts/#{contact.id}", headers: headers

        expect(response).to have_http_status(:ok)
        expect(Contact.exists?(contact.id)).to be false
      end
    end

    context 'when contact has messages with attachments (EVO-973 regression)' do
      let!(:channel_att) { Channel::Api.create! }
      let!(:inbox_att) { Inbox.create!(name: 'Attachment Inbox', channel: channel_att) }
      let!(:contact_inbox_att) { ContactInbox.create!(contact: contact, inbox: inbox_att, source_id: SecureRandom.hex(8)) }
      let!(:conversation_att) { Conversation.create!(inbox: inbox_att, contact: contact, contact_inbox: contact_inbox_att) }
      let!(:message_att) do
        Message.create!(
          conversation: conversation_att,
          inbox: inbox_att,
          content: 'media',
          message_type: :incoming,
          sender: contact
        )
      end
      let!(:attachment) do
        Attachment.create!(
          attachable: message_att,
          file_type: :image,
          external_url: 'https://example.com/test.jpg'
        )
      end

      it 'deletes contact and cascades through message attachments without PG::UndefinedColumn' do
        delete "/api/v1/contacts/#{contact.id}", headers: headers

        expect(response).to have_http_status(:ok)
        expect(Contact.exists?(contact.id)).to be false
        expect(Attachment.exists?(attachment.id)).to be false
      end
    end

    context 'when contact deletion fails due to foreign key constraint' do
      let!(:channel_fk) { Channel::Api.create! }
      let!(:inbox) { Inbox.create!(name: 'Test Inbox', channel: channel_fk) }
      let!(:contact_inbox) { ContactInbox.create!(contact: contact, inbox: inbox, source_id: SecureRandom.hex(8)) }
      let!(:conversation) { Conversation.create!(inbox: inbox, contact: contact, contact_inbox: contact_inbox) }

      before do
        allow_any_instance_of(Contact).to receive(:destroy!).and_raise(
          ActiveRecord::StatementInvalid.new('PG::ForeignKeyViolation: foreign key constraint violation')
        )
      end

      it 'returns error response with OPERATION_NOT_ALLOWED code' do
        delete "/api/v1/contacts/#{contact.id}", headers: headers

        expect(response).to have_http_status(:unprocessable_entity)
        json_data = JSON.parse(response.body)
        expect(json_data['success']).to be false
        expect(json_data['error']['code']).to eq('OPERATION_NOT_ALLOWED')
        expect(json_data['error']['message']).to include('associated records that prevent deletion')
      end
    end

    context 'when contact cannot be destroyed due to validation errors' do
      before do
        contact.errors.add(:base, 'Cannot delete contact with active subscriptions')
        allow_any_instance_of(Contact).to receive(:destroy!).and_raise(
          ActiveRecord::RecordNotDestroyed.new('Contact could not be destroyed', contact)
        )
      end

      it 'returns error response with validation errors' do
        delete "/api/v1/contacts/#{contact.id}", headers: headers

        expect(response).to have_http_status(:unprocessable_entity)
        json_data = JSON.parse(response.body)
        expect(json_data['success']).to be false
        expect(json_data['error']['code']).to eq('OPERATION_NOT_ALLOWED')
        expect(json_data['error']['message']).to include('Cannot delete contact')
        expect(json_data['error']['details']['errors']).to be_present
      end
    end
  end

  describe 'AC2: Pipeline list endpoints after contact deletion' do
    let(:user) { User.create!(email: "contacts-ac2-#{SecureRandom.hex(4)}@example.com", name: 'Test User') }
    let(:contact) { Contact.create!(name: 'Test Contact', email: 'contact@example.com') }
    let(:pipeline) { Pipeline.create!(name: 'Test Pipeline', pipeline_type: 'sales', created_by: user) }
    let(:pipeline_stage) { PipelineStage.create!(pipeline: pipeline, name: 'Stage 1', position: 1) }
    let(:headers) do
      {
        'X-Service-Token' => 'spec-service-token'
      }
    end

    before do
      ENV['EVOAI_CRM_API_TOKEN'] = 'spec-service-token'
      Current.user = user
    end

    after do
      ENV.delete('EVOAI_CRM_API_TOKEN')
      Current.reset
    end

    it 'removes pipeline items linked to contact after contact deletion' do
      pipeline_item = PipelineItem.create!(
        pipeline: pipeline,
        pipeline_stage: pipeline_stage,
        contact: contact,
        entered_at: Time.current
      )

      delete "/api/v1/contacts/#{contact.id}", headers: headers
      expect(response).to have_http_status(:ok)

      expect(PipelineItem.exists?(pipeline_item.id)).to be false
    end

    it 'contact deletion cleans up associated pipeline items' do
      pipeline_item = PipelineItem.create!(
        pipeline: pipeline,
        pipeline_stage: pipeline_stage,
        contact: contact,
        entered_at: Time.current
      )

      delete "/api/v1/contacts/#{contact.id}", headers: headers
      expect(response).to have_http_status(:ok)

      expect(PipelineItem.exists?(pipeline_item.id)).to be false
      expect(Contact.exists?(contact.id)).to be false
    end
  end
end

RSpec.describe 'GET /api/v1/contacts listing', type: :request do
  let(:user) { User.create!(email: "contacts-list-#{SecureRandom.hex(4)}@example.com", name: 'Test User') }
  let(:headers) { { 'X-Service-Token' => 'spec-service-token' } }
  let(:inbox_a) { Inbox.create!(name: 'Inbox A', channel: Channel::Api.create!) }
  let(:inbox_b) { Inbox.create!(name: 'Inbox B', channel: Channel::Api.create!) }

  before do
    ENV['EVOAI_CRM_API_TOKEN'] = 'spec-service-token'
    Current.user = user
    Rails.cache.clear
  end

  after do
    ENV.delete('EVOAI_CRM_API_TOKEN')
    Current.reset
  end

  def json_response
    JSON.parse(response.body)
  end

  def add_to_inboxes(contact, *inboxes)
    inboxes.each { |inbox| ContactInbox.create!(contact: contact, inbox: inbox, source_id: SecureRandom.hex(8)) }
  end

  context 'when a contact belongs to two inboxes' do
    let!(:multi_inbox) { Contact.create!(name: 'Multi Inbox', email: "multi-#{SecureRandom.hex(4)}@example.com") }
    let!(:unnamed_multi_inbox) { Contact.create!(name: '') }
    let!(:single) { Contact.create!(name: 'Single', email: "single-#{SecureRandom.hex(4)}@example.com") }

    before do
      add_to_inboxes(multi_inbox, inbox_a, inbox_b)
      add_to_inboxes(unnamed_multi_inbox, inbox_a, inbox_b)
    end

    it 'lists each contact once and counts contacts in meta total' do
      get '/api/v1/contacts', headers: headers

      expect(response).to have_http_status(:ok)
      ids = json_response['data'].map { |c| c['id'] }
      expect(ids).to contain_exactly(multi_inbox.id, unnamed_multi_inbox.id, single.id)
      expect(json_response.dig('meta', 'pagination', 'total')).to eq(3)
    end

    it 'returns each match once when searching' do
      get '/api/v1/contacts/search', params: { q: 'Multi Inbox' }, headers: headers

      expect(response).to have_http_status(:ok)
      expect(json_response['data'].map { |c| c['id'] }).to eq([multi_inbox.id])
      expect(json_response.dig('meta', 'pagination', 'total')).to eq(1)
    end
  end

  it 'paginates without repeating or skipping contacts when sort values tie' do
    contacts = Array.new(7) { |i| Contact.create!(name: 'Same Name', email: "tie-#{i}-#{SecureRandom.hex(4)}@example.com") }
    contacts.first(3).each { |contact| add_to_inboxes(contact, inbox_a, inbox_b) }

    seen = (1..4).flat_map do |page|
      get '/api/v1/contacts', params: { sort: 'name', page: page, per_page: 2 }, headers: headers
      json_response['data'].map { |c| c['id'] }
    end

    expect(seen).to eq(contacts.map(&:id).sort)
  end

  describe 'loading only the requested page' do
    let!(:contacts) do
      Array.new(5) do |i|
        Contact.create!(name: "Paged #{i}", email: "paged-#{i}-#{SecureRandom.hex(4)}@example.com").tap do |contact|
          contact.update!(label_list: ['vip'])
          add_to_inboxes(contact, inbox_a)
        end
      end
    end
    let(:page_ids) { contacts.map(&:id).sort.first(2) }
    let(:off_page_ids) { contacts.map(&:id) - page_ids }

    before do
      allow(OnlineStatusTracker).to receive(:get_available_contact_ids).and_return(contacts.map(&:id))
    end

    def capture_queries(&)
      queries = []
      callback = lambda do |*, payload|
        next if payload[:name] == 'SCHEMA' || payload[:cached]

        binds = payload[:type_casted_binds]
        binds = binds.call if binds.respond_to?(:call)
        queries << { sql: payload[:sql], binds: Array(binds).map(&:to_s) }
      end
      ActiveSupport::Notifications.subscribed(callback, 'sql.active_record', &)
      queries
    end

    def request_page(action)
      page = { page: 1, per_page: 2 }
      case action
      when :index then get '/api/v1/contacts', params: page, headers: headers
      when :search then get '/api/v1/contacts/search', params: page.merge(q: 'Paged'), headers: headers
      when :active then get '/api/v1/contacts/active', params: page, headers: headers
      when :filter
        payload = [{ attribute_key: 'name', filter_operator: 'contains', values: ['Paged'], query_operator: nil }]
        post '/api/v1/contacts/filter', params: page.merge(payload: payload), headers: headers, as: :json
      end
    end

    %i[index search active filter].each do |action|
      it "limits every contacts row query and preloads only the page on #{action}" do
        queries = capture_queries { request_page(action) }

        expect(response).to have_http_status(:ok)
        expect(json_response['data'].map { |c| c['id'] }).to eq(page_ids)
        expect(json_response.dig('meta', 'pagination', 'total')).to eq(5)

        # Any read of contacts rows, pluck/ids included; the paren-free select list leaves COUNT(*) out.
        contact_rows = queries.select { |q| q[:sql].match?(/\ASELECT [^()]*? FROM "contacts"/) }
        expect(contact_rows).not_to be_empty
        expect(contact_rows).to all(satisfy { |q| q[:sql].include?('LIMIT') })

        preloads = queries.reject { |q| q[:sql].match?(/\ASELECT (COUNT\(\*\)|"contacts"\.\*) FROM "contacts"/) }
        expect(preloads).to all(satisfy { |q| off_page_ids.none? { |id| q[:sql].include?(id) || q[:binds].include?(id) } })
        expect(queries.map { |q| q[:sql] }).to all(satisfy { |sql| !sql.match?(/FROM "(conversations|pipeline_items)"/) })
      end
    end

    it 'serializes the page without a query per contact' do
      queries = capture_queries { get '/api/v1/contacts', params: { page: 1, per_page: 5 }, headers: headers }

      expect(response).to have_http_status(:ok)
      expect(json_response['data'].size).to eq(5)
      per_table = queries.filter_map { |q| q[:sql][/\ASELECT .*? FROM "(taggings|contact_inboxes|inboxes|active_storage_attachments)"/, 1] }.tally
      expect(per_table.keys).to include('taggings', 'contact_inboxes', 'inboxes')
      expect(per_table.values).to all(eq(1))
    end
  end
end

RSpec.describe 'GET /api/v1/contacts/companies_list', type: :request do
  let(:user) { User.create!(email: "companies-list-#{SecureRandom.hex(4)}@example.com", name: 'Test User') }
  let(:headers) { { 'X-Service-Token' => 'spec-service-token' } }

  before do
    ENV['EVOAI_CRM_API_TOKEN'] = 'spec-service-token'
    Current.user = user
  end

  after do
    ENV.delete('EVOAI_CRM_API_TOKEN')
    Current.reset
  end

  # EVO-1887: a company is a structural entity, so it must be selectable even
  # without email/phone/identifier (previously hidden by resolved_contacts).
  it 'returns companies without contact info' do
    bare = Contact.create!(name: 'Bare Co', type: 'company')
    Contact.create!(name: 'Just a person', email: "p-#{SecureRandom.hex(4)}@example.com", type: 'person')

    get '/api/v1/contacts/companies_list', headers: headers

    expect(response).to have_http_status(:ok)
    payload = JSON.parse(response.body)['data']
    names = payload.map { |c| c['name'] }
    ids = payload.map { |c| c['id'] }
    expect(names).to include('Bare Co')
    expect(names).not_to include('Just a person')
    expect(ids).to include(bare.id)
  end
end
