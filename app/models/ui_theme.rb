# frozen_string_literal: true

# == Schema Information
#
# Table name: ui_themes
#
#  id                :uuid             not null, primary key
#  accent_color      :string(7)        default("#B89662"), not null
#  brand_name        :string           default("Kaiabí CRM"), not null
#  favicon_url       :string
#  glass_opacity     :decimal(3, 2)    default(0.58), not null
#  is_active         :boolean          default(FALSE), not null
#  is_system         :boolean          default(FALSE), not null
#  login_cover_url   :string
#  login_style       :string           default("editorial"), not null
#  logo_dark_url     :string
#  logo_light_url    :string
#  logo_mark         :string           default("kaiabi"), not null
#  name              :string           not null
#  primary_color     :string(7)        default("#183729"), not null
#  secondary_color   :string(7)        default("#E5ECE8"), not null
#  slug              :string           not null
#  spotlight_enabled :boolean          default(TRUE), not null
#  surface_style     :string           default("translucent"), not null
#  tagline           :string
#  created_at        :datetime         not null
#  updated_at        :datetime         not null
#
# Indexes
#
#  idx_ui_themes_single_active  (is_active) UNIQUE WHERE (is_active = true)
#  index_ui_themes_on_slug      (slug) UNIQUE
#
class UiTheme < ApplicationRecord
  HEX_COLOR_REGEX = /\A#[0-9A-F]{6}\z/
  SURFACE_STYLES = %w[translucent solid].freeze
  LOGIN_STYLES = %w[editorial split minimal].freeze
  LOGO_MARKS = %w[kaiabi monogram geometric].freeze

  DEFAULT_PRESETS = [
    {
      slug: 'kaiabi-organico',
      name: 'Kaiabí Orgânico',
      tagline: 'Botânico, sereno e autoral — assinatura padrão da marca.',
      brand_name: 'Kaiabí CRM',
      primary_color: '#183729',
      secondary_color: '#E5ECE8',
      accent_color: '#B89662',
      glass_opacity: 0.58,
      surface_style: 'translucent',
      login_style: 'editorial',
      logo_mark: 'kaiabi',
      spotlight_enabled: true,
      is_active: true,
      is_system: true
    },
    {
      slug: 'tinta-terracota',
      name: 'Tinta & Terracota',
      tagline: 'Editorial quente e tátil para clínicas, arquitetura e varejo.',
      brand_name: 'Ateliê Forma',
      primary_color: '#242220',
      secondary_color: '#EFEAE2',
      accent_color: '#C45D3E',
      glass_opacity: 0.58,
      surface_style: 'translucent',
      login_style: 'split',
      logo_mark: 'monogram',
      spotlight_enabled: true,
      is_active: false,
      is_system: true
    },
    {
      slug: 'ardosia-esmeralda',
      name: 'Ardósia & Esmeralda',
      tagline: 'Preciso e sereno para times comerciais de alto volume.',
      brand_name: 'Vértice Ops',
      primary_color: '#1E2D36',
      secondary_color: '#E9EFF2',
      accent_color: '#1F7A5A',
      glass_opacity: 0.58,
      surface_style: 'translucent',
      login_style: 'minimal',
      logo_mark: 'geometric',
      spotlight_enabled: true,
      is_active: false,
      is_system: true
    },
    {
      slug: 'cobalto-cobre',
      name: 'Cobalto Suíço & Cobre',
      tagline: 'Clássico contemporâneo com acento metálico sóbrio.',
      brand_name: 'Norte Desk',
      primary_color: '#17334F',
      secondary_color: '#EBF0F5',
      accent_color: '#C67B2E',
      glass_opacity: 0.58,
      surface_style: 'translucent',
      login_style: 'split',
      logo_mark: 'geometric',
      spotlight_enabled: true,
      is_active: false,
      is_system: true
    },
    {
      slug: 'ameixa-ouro',
      name: 'Ameixa & Ouro Velho',
      tagline: 'Boutique white-label para estética, bem-estar e consultoria.',
      brand_name: 'Maison Aura',
      primary_color: '#3D202C',
      secondary_color: '#F2ECEE',
      accent_color: '#B6894A',
      glass_opacity: 0.58,
      surface_style: 'translucent',
      login_style: 'editorial',
      logo_mark: 'monogram',
      spotlight_enabled: true,
      is_active: false,
      is_system: true
    },
    {
      slug: 'oliva-areia',
      name: 'Oliva & Areia Quente',
      tagline: 'Natural e acolhedor com tons terrosos de baixa fadiga visual.',
      brand_name: 'Vereda CRM',
      primary_color: '#3A4326',
      secondary_color: '#F1EFE8',
      accent_color: '#C28B37',
      glass_opacity: 0.58,
      surface_style: 'translucent',
      login_style: 'editorial',
      logo_mark: 'kaiabi',
      spotlight_enabled: true,
      is_active: false,
      is_system: true
    },
    {
      slug: 'petroleo-coral',
      name: 'Petróleo & Coral Suave',
      tagline: 'Equilíbrio contemporâneo entre profundidade marinha e energia humana.',
      brand_name: 'Maré Atendimento',
      primary_color: '#11414D',
      secondary_color: '#E6F0F2',
      accent_color: '#D0634D',
      glass_opacity: 0.58,
      surface_style: 'translucent',
      login_style: 'split',
      logo_mark: 'geometric',
      spotlight_enabled: true,
      is_active: false,
      is_system: true
    },
    {
      slug: 'grafite-mono',
      name: 'Grafite Monocromático',
      tagline: 'Minimalismo editorial puro — foco total no conteúdo e zero distração.',
      brand_name: 'Mono Desk',
      primary_color: '#18181B',
      secondary_color: '#F1F1F3',
      accent_color: '#6E6E77',
      glass_opacity: 0.58,
      surface_style: 'translucent',
      login_style: 'minimal',
      logo_mark: 'monogram',
      spotlight_enabled: true,
      is_active: false,
      is_system: true
    },
    {
      slug: 'cacau-caramelo',
      name: 'Cacau & Caramelo',
      tagline: 'Calor artesanal inspirado em papelaria fina e hospitalidade.',
      brand_name: 'Atelier Café',
      primary_color: '#2F2018',
      secondary_color: '#F3EDE6',
      accent_color: '#B9733C',
      glass_opacity: 0.58,
      surface_style: 'translucent',
      login_style: 'editorial',
      logo_mark: 'monogram',
      spotlight_enabled: true,
      is_active: false,
      is_system: true
    },
    {
      slug: 'indigo-salvia',
      name: 'Índigo Tinta & Sálvia',
      tagline: 'Sofisticação serena sem neon — contraste nítido para equipes técnicas.',
      brand_name: 'Nexo Studio',
      primary_color: '#262A4A',
      secondary_color: '#ECEEF4',
      accent_color: '#3E8C72',
      glass_opacity: 0.58,
      surface_style: 'translucent',
      login_style: 'split',
      logo_mark: 'geometric',
      spotlight_enabled: true,
      is_active: false,
      is_system: true
    }
  ].freeze

  has_one_attached :logo_light
  has_one_attached :logo_dark
  has_one_attached :favicon
  has_one_attached :login_cover

  before_validation :normalize_fields

  validates :name, presence: true, length: { maximum: 120 }
  validates :slug, presence: true, uniqueness: true, length: { maximum: 120 }
  validates :brand_name, presence: true, length: { maximum: 120 }
  validates :primary_color, format: { with: HEX_COLOR_REGEX, message: 'must be a valid #RRGGBB hex color' }
  validates :secondary_color, format: { with: HEX_COLOR_REGEX, message: 'must be a valid #RRGGBB hex color' }
  validates :accent_color, format: { with: HEX_COLOR_REGEX, message: 'must be a valid #RRGGBB hex color' }
  validates :glass_opacity, numericality: { greater_than_or_equal_to: 0.48, less_than_or_equal_to: 0.92 }
  validates :surface_style, inclusion: { in: SURFACE_STYLES }
  validates :login_style, inclusion: { in: LOGIN_STYLES }
  validates :logo_mark, inclusion: { in: LOGO_MARKS }

  scope :ordered, -> { order(is_active: :desc, is_system: :desc, created_at: :asc) }

  def self.ensure_defaults!
    return unless table_exists?

    has_active = where(is_active: true).exists?

    DEFAULT_PRESETS.each do |attrs|
      next if exists?(slug: attrs[:slug])

      create!(attrs.merge(is_active: attrs[:is_active] && !has_active))
      has_active = true if attrs[:is_active] && !has_active
    end

    unless where(is_active: true).exists?
      first_theme = find_by(slug: 'kaiabi-organico') || first
      first_theme&.activate!
    end
  end

  def self.active_theme
    return nil unless table_exists?

    ensure_defaults! if count.zero?
    find_by(is_active: true) || ordered.first
  rescue ActiveRecord::StatementInvalid, ActiveRecord::NoDatabaseError => e
    Rails.logger.warn("[UiTheme.active_theme] skipping: #{e.message}")
    nil
  end

  def activate!
    transaction do
      self.class.where(is_active: true).where.not(id: id).update_all(is_active: false, updated_at: Time.current)
      update!(is_active: true)
    end
    self
  end

  def resolved_asset_url(attachment_name, fallback_column)
    attachment = public_send(attachment_name)
    if attachment.attached?
      Rails.application.routes.url_helpers.rails_blob_path(attachment, only_path: true)
    else
      self[fallback_column].presence
    end
  end

  def as_public_json
    {
      id: id,
      name: name,
      slug: slug,
      tagline: tagline,
      brandName: brand_name,
      primaryColor: primary_color,
      secondaryColor: secondary_color,
      accentColor: accent_color,
      glassOpacity: glass_opacity.to_f,
      surfaceStyle: surface_style,
      loginStyle: login_style,
      logoMark: logo_mark,
      spotlightEnabled: spotlight_enabled,
      logoLightUrl: resolved_asset_url(:logo_light, :logo_light_url),
      logoDarkUrl: resolved_asset_url(:logo_dark, :logo_dark_url),
      faviconUrl: resolved_asset_url(:favicon, :favicon_url),
      loginCoverUrl: resolved_asset_url(:login_cover, :login_cover_url),
      isActive: is_active,
      isSystem: is_system,
      updatedAt: updated_at&.iso8601
    }
  end

  private

  def normalize_fields
    self.primary_color = normalize_hex(primary_color)
    self.secondary_color = normalize_hex(secondary_color)
    self.accent_color = normalize_hex(accent_color)
    self.slug = generate_unique_slug if slug.blank? && name.present?
    self.slug = slug.to_s.parameterize if slug.present?
  end

  def normalize_hex(value)
    return value if value.blank?

    cleaned = value.to_s.strip.upcase
    cleaned.start_with?('#') ? cleaned : "##{cleaned}"
  end

  def generate_unique_slug
    base = name.to_s.parameterize
    base = 'custom-theme' if base.blank?
    candidate = base
    counter = 2
    while self.class.where.not(id: id).exists?(slug: candidate)
      candidate = "#{base}-#{counter}"
      counter += 1
    end
    candidate
  end
end
