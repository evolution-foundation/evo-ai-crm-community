# Categorias de procedimento passam a ser cadastradas (antes: texto livre em
# procedures.category). A coluna de texto continua existindo e e mantida em
# sincronia com o nome da categoria, para busca e compatibilidade.
#
# Versao PAR: o CRM e dono das versoes pares (EVO-2090, schema_migrations
# compartilhada com o auth). Tudo idempotente: o schema.rb ja traz a tabela.
class CreateProcedureCategories < ActiveRecord::Migration[7.1]
  PALETTE = %w[#1F7A5A #B89662 #3B6EA8 #8E5BA8 #C2614A #2F8F8F #A8823B #5B6B63].freeze

  def up
    create_table :procedure_categories, id: :uuid, if_not_exists: true do |t|
      t.string :name, null: false
      t.string :color
      t.text :description
      t.integer :position, null: false, default: 0
      t.timestamps
    end

    add_index :procedure_categories, 'lower(name)', unique: true,
                                                    name: 'idx_procedure_categories_unique_name', if_not_exists: true
    add_index :procedure_categories, :position, if_not_exists: true

    add_column :procedures, :category_id, :uuid, if_not_exists: true
    add_index :procedures, :category_id, if_not_exists: true
    unless foreign_key_exists?(:procedures, :procedure_categories, column: :category_id)
      add_foreign_key :procedures, :procedure_categories, column: :category_id, on_delete: :nullify
    end

    backfill_from_text_categories
  end

  def down
    remove_foreign_key :procedures, column: :category_id if foreign_key_exists?(:procedures, :procedure_categories, column: :category_id)
    remove_index :procedures, :category_id, if_exists: true
    remove_column :procedures, :category_id, if_exists: true
    drop_table :procedure_categories, if_exists: true
  end

  private

  # Uma categoria por texto distinto (ignorando caixa e espacos nas pontas), com
  # cor da paleta em sequencia; depois liga cada procedimento a sua categoria.
  def backfill_from_text_categories
    palette = PALETTE.map { |color| connection.quote(color) }.join(', ')

    execute <<~SQL.squish
      INSERT INTO procedure_categories (id, name, color, position, created_at, updated_at)
      SELECT gen_random_uuid(), grouped.name,
             (ARRAY[#{palette}])[((grouped.rn - 1) % #{PALETTE.size}) + 1],
             grouped.rn - 1, NOW(), NOW()
      FROM (
        SELECT MIN(btrim(category)) AS name,
               ROW_NUMBER() OVER (ORDER BY lower(btrim(category))) AS rn
        FROM procedures
        WHERE category IS NOT NULL AND btrim(category) <> ''
        GROUP BY lower(btrim(category))
      ) grouped
      ON CONFLICT DO NOTHING
    SQL

    execute <<~SQL.squish
      UPDATE procedures
      SET category_id = procedure_categories.id, category = procedure_categories.name
      FROM procedure_categories
      WHERE procedures.category_id IS NULL
        AND procedures.category IS NOT NULL
        AND lower(btrim(procedures.category)) = lower(procedure_categories.name)
    SQL
  end
end
