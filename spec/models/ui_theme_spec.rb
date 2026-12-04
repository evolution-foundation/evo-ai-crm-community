# frozen_string_literal: true

require 'rails_helper'

RSpec.describe UiTheme, type: :model do
  describe 'validations' do
    it 'normalizes and accepts valid #RRGGBB hex colors' do
      theme = described_class.new(
        name: 'Custom Brand',
        brand_name: 'Custom CRM',
        primary_color: '183729',
        secondary_color: '#e5ece8',
        accent_color: '#b89662',
        glass_opacity: 0.58
      )
      expect(theme).to be_valid
      expect(theme.primary_color).to eq('#183729')
      expect(theme.secondary_color).to eq('#E5ECE8')
      expect(theme.accent_color).to eq('#B89662')
      expect(theme.slug).to eq('custom-brand')
    end

    it 'rejects invalid hex colors and out-of-range glass opacity' do
      theme = described_class.new(
        name: 'Broken',
        primary_color: '#ZZZZZZ',
        glass_opacity: 0.20
      )
      expect(theme).not_to be_valid
      expect(theme.errors[:primary_color]).to be_present
      expect(theme.errors[:glass_opacity]).to be_present
    end
  end

  describe '.ensure_defaults! and #activate!' do
    it 'seeds all 10 curated presets with kaiabi-organico active and allows atomic switching' do
      described_class.delete_all
      described_class.ensure_defaults!

      expect(described_class.count).to eq(10)
      active = described_class.active_theme
      expect(active.slug).to eq('kaiabi-organico')
      expect(active.glass_opacity.to_f).to eq(0.58)

      other = described_class.find_by!(slug: 'tinta-terracota')
      other.activate!

      expect(described_class.where(is_active: true).pluck(:slug)).to eq(['tinta-terracota'])
      expect(other.as_public_json[:primaryColor]).to eq('#242220')
      expect(other.as_public_json[:glassOpacity]).to eq(0.58)
    end
  end
end
