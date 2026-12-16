module InsightsCloud
  # Public OpenAPI specifications for the IoP documentation frontend, which
  # is deployed separately and served by Apache. Only these explicit routes
  # bypass Foreman's authentication, and only while IoP is configured.
  class IopApidocController < ActionController::Base # rubocop:disable Rails/ApplicationController
    before_action :ensure_iop_mode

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

    def render_cloud_error(exception, status)
      response_obj = exception.try(:response).presence || exception
      Rails.logger.warn("Cloud request failed: #{response_obj}")
      render json: { error: response_obj.to_s }, status: status
    end
  end
end
