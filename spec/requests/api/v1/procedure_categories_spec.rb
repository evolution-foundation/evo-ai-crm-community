# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Api::V1::ProcedureCategories', type: :request do
  let(:user) { User.create!(email: "procedure-category-#{SecureRandom.hex(4)}@example.com", name: 'Procedure Category') }
  let(:service_token) { 'spec-service-token' }
  let(:headers) { { 'X-Service-Token' => service_token } }

  before { ENV['EVOAI_CRM_API_TOKEN'] = service_token }

  after do
    ENV.delete('EVOAI_CRM_API_TOKEN')
    Current.reset
  end

  def json_response
    JSON.parse(response.body)
  end

  def act_as_user_with(*permissions)
    allow_any_instance_of(Api::BaseController).to receive(:authenticate_request!) do
      Current.user = user
      Current.evo_permission_cache ||= {}
    end
    allow_any_instance_of(Api::V1::ProcedureCategoriesController).to receive(:has_user_permission?) do |_controller, _user_id, permission|
      permissions.include?(permission)
    end
  end

  describe 'GET /api/v1/procedure_categories' do
    it 'lists categories in order with procedure counts for managers' do
      second = ProcedureCategory.create!(name: 'Suporte', position: 1)
      first = ProcedureCategory.create!(name: 'Financeiro', position: 0)
      Procedure.create!(title: 'Boleto', category_id: first.id, content_blocks: [])

      get '/api/v1/procedure_categories', headers: headers

      expect(response).to have_http_status(:ok)
      data = json_response['data']
      expect(data.map { |item| item['id'] }).to eq([first.id, second.id])
      expect(data.first['procedures_count']).to eq(1)
    end

    it 'hides counts from users who can only read procedures' do
      ProcedureCategory.create!(name: 'Financeiro')
      act_as_user_with('procedures.read')

      get '/api/v1/procedure_categories'

      expect(response).to have_http_status(:ok)
      expect(json_response['data'].first).not_to have_key('procedures_count')
    end
  end

  describe 'POST /api/v1/procedure_categories' do
    it 'creates a category at the end of the list' do
      ProcedureCategory.create!(name: 'Financeiro', position: 0)

      post '/api/v1/procedure_categories',
           params: { procedure_category: { name: '  Suporte  tecnico ', color: '#3B6EA8' } },
           headers: headers, as: :json

      expect(response).to have_http_status(:created)
      expect(json_response.dig('data', 'name')).to eq('Suporte tecnico')
      expect(json_response.dig('data', 'position')).to eq(1)
    end

    it 'rejects duplicated names regardless of case' do
      ProcedureCategory.create!(name: 'Financeiro')

      post '/api/v1/procedure_categories', params: { procedure_category: { name: 'FINANCEIRO' } },
                                           headers: headers, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
    end

    it 'rejects invalid colors' do
      post '/api/v1/procedure_categories', params: { procedure_category: { name: 'Vendas', color: 'red' } },
                                           headers: headers, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
    end

    it 'denies users who can only read procedures' do
      act_as_user_with('procedures.read')

      post '/api/v1/procedure_categories', params: { procedure_category: { name: 'Vendas' } }, as: :json

      expect(response).to have_http_status(:forbidden)
    end
  end

  describe 'PATCH /api/v1/procedure_categories/:id' do
    it 'renames the category and keeps the procedures text in sync' do
      category = ProcedureCategory.create!(name: 'Financeiro')
      procedure = Procedure.create!(title: 'Boleto', category_id: category.id, content_blocks: [])

      patch "/api/v1/procedure_categories/#{category.id}", params: { procedure_category: { name: 'Cobranca' } },
                                                           headers: headers, as: :json

      expect(response).to have_http_status(:ok)
      expect(procedure.reload.category).to eq('Cobranca')
    end
  end

  describe 'DELETE /api/v1/procedure_categories/:id' do
    it 'deletes the category and leaves its procedures without category' do
      category = ProcedureCategory.create!(name: 'Financeiro')
      procedure = Procedure.create!(title: 'Boleto', category_id: category.id, content_blocks: [])

      delete "/api/v1/procedure_categories/#{category.id}", headers: headers

      expect(response).to have_http_status(:ok)
      expect(json_response.dig('data', 'affected_procedures')).to eq(1)
      expect(ProcedureCategory.exists?(category.id)).to be(false)
      expect(procedure.reload).to have_attributes(category_id: nil, category: nil)
    end
  end

  describe 'POST /api/v1/procedure_categories/reorder' do
    it 'saves the new order' do
      first = ProcedureCategory.create!(name: 'A', position: 0)
      second = ProcedureCategory.create!(name: 'B', position: 1)

      post '/api/v1/procedure_categories/reorder', params: { ids: [second.id, first.id] }, headers: headers, as: :json

      expect(response).to have_http_status(:ok)
      expect(json_response['data'].map { |item| item['id'] }).to eq([second.id, first.id])
    end
  end
end
