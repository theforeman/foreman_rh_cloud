module InsightsCloud
  # These endpoints serve public API documentation that must be accessible
  # without authentication. The ensure_iop_mode guard limits exposure to
  # installations with an IoP Smart Proxy configured.
  class IopApidocController < ActionController::Base # rubocop:disable Rails/ApplicationController
    before_action :ensure_iop_mode

    APIDOC_ALLOWED_ASSETS = %w[swagger-ui-bundle.js swagger-ui-standalone-preset.js swagger-ui.css].to_set.freeze

    def apidoc
      send_file apidoc_root.join('index.html'), type: 'text/html', disposition: 'inline'
    end

    def apidoc_asset
      filename = params[:filename]
      return head(:not_found) unless APIDOC_ALLOWED_ASSETS.include?(filename)
      filepath = swagger_ui_dist_path(filename)
      return head(:not_found) unless filepath
      send_file filepath
    end

    def forward_public_request
      path_to_forward = request.path.delete_prefix('/insights_cloud/')

      cloud_response = ::ForemanRhCloud::InsightsApiForwarder.new.forward_public_request(
        request,
        path_to_forward
      )

      render body: cloud_response.body, status: cloud_response.code, content_type: 'application/json'
    rescue RestClient::Exceptions::Timeout => e
      render_cloud_error(e, :gateway_timeout)
    rescue RestClient::ExceptionWithResponse => e
      response_obj = e.response.presence || e
      status = response_obj.try(:code) || response_obj.try(:http_code) || 502
      render_cloud_error(e, status)
    rescue StandardError => e
      render_cloud_error(e, :bad_gateway)
    end

    private

    def ensure_iop_mode
      return if ForemanRhCloud.with_iop_smart_proxy?

      render file: Rails.root.join('public/404.html'), status: :not_found, layout: false, content_type: 'text/html'
    end

    def apidoc_root
      @apidoc_root ||= ForemanRhCloud::Engine.root.join('app', 'views', 'apidoc', 'iop')
    end

    # Resolve a Swagger UI asset file from precompiled assets (production)
    # or node_modules (development).
    def swagger_ui_dist_path(filename)
      candidates = [
        Rails.public_path.join('webpack', 'swagger-ui', filename),
        ForemanRhCloud::Engine.root.join('node_modules', 'swagger-ui-dist', filename),
        Rails.root.join('node_modules', 'swagger-ui-dist', filename),
      ]
      candidates.find(&:exist?)
    end

    def render_cloud_error(exception, status)
      response_obj = exception.try(:response).presence || exception
      Rails.logger.warn("Cloud request failed: #{response_obj}")
      render json: { error: response_obj.to_s }, status: status
    end
  end
end
