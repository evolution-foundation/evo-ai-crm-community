# Cadastro das categorias de procedimento. Leitura segue procedures.read (os
# filtros da biblioteca e da conversa usam a lista); gerenciar exige as mesmas
# permissoes de quem edita procedimentos, sem chaves novas no auth.
class Api::V1::ProcedureCategoriesController < Api::V1::BaseController
  require_permissions({ index: 'procedures.read' })

  before_action :ensure_manage_permission!, except: [:index]
  before_action :fetch_category, only: [:update, :destroy]

  def index
    categories = ProcedureCategory.ordered.to_a
    # Contagem so para quem gerencia: inclui rascunhos que o atendente nao ve.
    counts = manage_permission? ? Procedure.active.where.not(category_id: nil).group(:category_id).count : nil

    success_response(
      data: categories.map { |category| serialize(category, counts) },
      message: 'Procedure categories retrieved successfully'
    )
  end

  def create
    category = ProcedureCategory.new(category_params)
    category.position = ProcedureCategory.next_position
    category.save!

    success_response(data: serialize(category), message: 'Procedure category created successfully', status: :created)
  rescue ActiveRecord::RecordInvalid => e
    validation_error(e.record)
  end

  def update
    @category.update!(category_params)

    success_response(data: serialize(@category), message: 'Procedure category updated successfully')
  rescue ActiveRecord::RecordInvalid => e
    validation_error(e.record)
  end

  def destroy
    affected = @category.procedures.count
    @category.destroy!

    success_response(
      data: { id: @category.id, affected_procedures: affected },
      message: 'Procedure category deleted successfully'
    )
  end

  # Recebe ids na nova ordem; ids desconhecidos sao ignorados.
  def reorder
    ids = Array(params[:ids]).map(&:to_s).reject(&:blank?)
    if ids.empty?
      return error_response(ApiErrorCodes::VALIDATION_ERROR, 'ids is required', status: :unprocessable_entity)
    end

    ActiveRecord::Base.transaction do
      ids.each_with_index do |id, index|
        ProcedureCategory.where(id: id).update_all(position: index, updated_at: Time.current)
      end
    end

    success_response(
      data: ProcedureCategory.ordered.map { |category| serialize(category) },
      message: 'Procedure categories reordered successfully'
    )
  end

  private

  # Aceita { procedure_category: {...} } ou os campos na raiz; so leva as chaves
  # enviadas, para permitir limpar a descricao/cor com ''.
  def category_params
    source = params[:procedure_category].presence || params
    %w[name color description].each_with_object({}) do |key, attributes|
      attributes[key] = source[key].to_s if source.key?(key)
    end
  end

  def fetch_category
    @category = ProcedureCategory.find_by(id: params[:id])
    return if @category

    error_response(ApiErrorCodes::RESOURCE_NOT_FOUND, 'Procedure category not found', status: :not_found)
  end

  def manage_permission?
    Current.service_authenticated == true ||
      current_user&.administrator? ||
      can_perform_action?('procedures', 'create') ||
      can_perform_action?('procedures', 'update') ||
      can_perform_action?('procedures', 'manage_visibility')
  end

  def ensure_manage_permission!
    render_permission_denied unless manage_permission?
  end

  def serialize(category, counts = nil)
    payload = {
      id: category.id,
      name: category.name,
      color: category.color,
      description: category.description,
      position: category.position
    }
    payload[:procedures_count] = counts[category.id] || 0 if counts
    payload
  end

  def validation_error(record)
    error_response(
      ApiErrorCodes::VALIDATION_ERROR,
      'Validation failed',
      details: record.errors.full_messages,
      status: :unprocessable_entity
    )
  end
end
