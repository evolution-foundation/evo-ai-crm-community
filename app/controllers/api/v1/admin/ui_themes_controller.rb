# frozen_string_literal: true

module Api
  module V1
    module Admin
      class UiThemesController < BaseController
        before_action :set_theme, only: %i[show update destroy activate]

        def index
          UiTheme.ensure_defaults!
          themes = UiTheme.ordered.with_attached_logo_light.with_attached_logo_dark
                          .with_attached_favicon.with_attached_login_cover

          success_response(
            data: {
              themes: themes.map(&:as_public_json),
              activeTheme: themes.find(&:is_active)&.as_public_json
            }
          )
        end

        def show
          success_response(data: { theme: @theme.as_public_json })
        end

        def create
          theme = UiTheme.new(theme_attributes)
          theme.is_system = false
          attach_or_purge_assets(theme)

          if theme.save
            theme.activate! if truthy?(params[:activate]) || truthy?(params.dig(:ui_theme, :is_active))
            success_response(data: { theme: theme.reload.as_public_json }, status: :created)
          else
            error_response(
              ApiErrorCodes::VALIDATION_ERROR,
              theme.errors.full_messages.to_sentence,
              details: { errors: theme.errors.to_hash(true) },
              status: :unprocessable_entity
            )
          end
        end

        def update
          @theme.assign_attributes(theme_attributes)
          attach_or_purge_assets(@theme)

          if @theme.save
            @theme.activate! if truthy?(params[:activate]) || truthy?(params.dig(:ui_theme, :is_active))
            success_response(data: { theme: @theme.reload.as_public_json })
          else
            error_response(
              ApiErrorCodes::VALIDATION_ERROR,
              @theme.errors.full_messages.to_sentence,
              details: { errors: @theme.errors.to_hash(true) },
              status: :unprocessable_entity
            )
          end
        end

        def activate
          @theme.activate!
          success_response(data: { theme: @theme.reload.as_public_json })
        end

        def destroy
          if @theme.is_system?
            return error_response(
              ApiErrorCodes::VALIDATION_ERROR,
              'System theme presets cannot be deleted',
              status: :unprocessable_entity
            )
          end

          if @theme.is_active?
            return error_response(
              ApiErrorCodes::VALIDATION_ERROR,
              'Activate another theme before deleting the active theme',
              status: :unprocessable_entity
            )
          end

          @theme.destroy!
          success_response(data: { deletedId: @theme.id })
        end

        private

        def set_theme
          @theme = UiTheme.find(params[:id])
        rescue ActiveRecord::RecordNotFound
          error_response(ApiErrorCodes::NOT_FOUND, 'UI theme not found', status: :not_found)
        end

        def source_params
          params[:ui_theme].is_a?(ActionController::Parameters) ? params[:ui_theme] : params
        end

        def theme_attributes
          p = source_params
          attrs = {}
          map = {
            name: %i[name],
            slug: %i[slug],
            tagline: %i[tagline],
            brand_name: %i[brand_name brandName],
            primary_color: %i[primary_color primaryColor],
            secondary_color: %i[secondary_color secondaryColor],
            accent_color: %i[accent_color accentColor],
            glass_opacity: %i[glass_opacity glassOpacity],
            surface_style: %i[surface_style surfaceStyle],
            login_style: %i[login_style loginStyle],
            logo_mark: %i[logo_mark logoMark],
            spotlight_enabled: %i[spotlight_enabled spotlightEnabled],
            logo_light_url: %i[logo_light_url logoLightUrl],
            logo_dark_url: %i[logo_dark_url logoDarkUrl],
            favicon_url: %i[favicon_url faviconUrl],
            login_cover_url: %i[login_cover_url loginCoverUrl]
          }

          map.each do |col, keys|
            key = keys.find { |k| p.key?(k) }
            next unless key

            attrs[col] = p[key]
          end
          attrs
        end

        def attach_or_purge_assets(theme)
          p = source_params
          %i[logo_light logo_dark favicon login_cover].each do |asset_key|
            remove_key = :"remove_#{asset_key}"
            if truthy?(p[remove_key]) || truthy?(params[remove_key])
              theme.public_send(asset_key).purge if theme.public_send(asset_key).attached?
              theme[:"#{asset_key}_url"] = nil
            elsif p[asset_key].present?
              theme.public_send(asset_key).attach(p[asset_key])
            elsif params[asset_key].present?
              theme.public_send(asset_key).attach(params[asset_key])
            end
          end
        end

        def truthy?(val)
          ActiveModel::Type::Boolean.new.cast(val) == true
        end
      end
    end
  end
end
