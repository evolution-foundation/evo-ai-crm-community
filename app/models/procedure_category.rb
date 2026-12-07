# == Schema Information
#
# Table name: procedure_categories
#
#  id          :uuid             not null, primary key
#  color       :string
#  description :text
#  name        :string           not null
#  position    :integer          default(0), not null
#  created_at  :datetime         not null
#  updated_at  :datetime         not null
#
# Indexes
#
#  idx_procedure_categories_unique_name     (lower((name)::text)) UNIQUE
#  index_procedure_categories_on_position  (position)
#
class ProcedureCategory < ApplicationRecord
  COLOR_FORMAT = /\A#[0-9a-fA-F]{6}\z/

  # Sem `dependent`: before_destroy limpa o vinculo (e o texto) dos procedimentos.
  has_many :procedures, foreign_key: :category_id, inverse_of: :procedure_category

  before_validation :normalize_name
  validates :name, presence: true, length: { maximum: 120 }, uniqueness: { case_sensitive: false }
  validates :description, length: { maximum: 500 }
  validates :color, format: { with: COLOR_FORMAT }, allow_blank: true

  # procedures.category (texto) espelha o nome: busca e clientes antigos seguem funcionando.
  after_update :sync_procedure_names, if: :saved_change_to_name?
  before_destroy :detach_procedures

  scope :ordered, -> { order(:position, :name) }

  # Categoria pelo nome (sem diferenciar caixa); cria no fim da lista se nao existir.
  # Usada quando um cliente antigo ainda envia `category` como texto.
  def self.resolve_by_name!(name)
    normalized = name.to_s.squish
    return nil if normalized.blank?

    where('lower(name) = ?', normalized.downcase).first ||
      create!(name: normalized, position: next_position)
  rescue ActiveRecord::RecordNotUnique
    where('lower(name) = ?', normalized.downcase).first!
  end

  def self.next_position
    (maximum(:position) || -1) + 1
  end

  private

  def normalize_name
    self.name = name.to_s.squish
  end

  def sync_procedure_names
    procedures.update_all(category: name, updated_at: Time.current)
  end

  def detach_procedures
    procedures.update_all(category_id: nil, category: nil, updated_at: Time.current)
  end
end
