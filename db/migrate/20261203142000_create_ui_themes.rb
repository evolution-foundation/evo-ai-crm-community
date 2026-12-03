# frozen_string_literal: true

class CreateUiThemes < ActiveRecord::Migration[7.1]
  def change
    create_table :ui_themes, id: :uuid, if_not_exists: true do |t|
      t.string :name, null: false
      t.string :slug, null: false
      t.string :tagline
      t.string :brand_name, null: false, default: 'Kaiabí CRM'
      t.string :primary_color, limit: 7, null: false, default: '#183729'
      t.string :secondary_color, limit: 7, null: false, default: '#E5ECE8'
      t.string :accent_color, limit: 7, null: false, default: '#B89662'
      t.decimal :glass_opacity, precision: 3, scale: 2, null: false, default: 0.58
      t.string :surface_style, null: false, default: 'translucent'
      t.string :login_style, null: false, default: 'editorial'
      t.string :logo_mark, null: false, default: 'kaiabi'
      t.boolean :spotlight_enabled, null: false, default: true
      t.string :logo_light_url
      t.string :logo_dark_url
      t.string :favicon_url
      t.string :login_cover_url
      t.boolean :is_active, null: false, default: false
      t.boolean :is_system, null: false, default: false
      t.timestamps
    end

    add_index :ui_themes, :slug, unique: true, if_not_exists: true
    add_index :ui_themes, :is_active,
              unique: true,
              where: 'is_active = true',
              name: 'idx_ui_themes_single_active',
              if_not_exists: true
  end
end
