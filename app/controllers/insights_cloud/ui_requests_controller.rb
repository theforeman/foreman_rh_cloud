module InsightsCloud
  class UIRequestsController < ::ApplicationController
    # This controller proxies both browser (session + CSRF token) and
    # token-authenticated API requests (e.g. Robottelo). ApplicationController's
    # unconditional protect_from_forgery rejects the latter with a 422, so swap
    # in the same session-only CSRF check Foreman's API base controller uses.
    skip_forgery_protection
    include Foreman::Controller::ApiCsrfProtection

    protect_from_forgery with: :exception,
      if: :protect_api_from_forgery?,
      prepend: true

    layout false

    # These endpoints serve public API documentation and OpenAPI specs.
    # The :public permission (view_iop_openapi_specs) handles Foreman's
    # authorization framework, but skip_before_action is still needed
    # because require_login rejects unauthenticated requests before
    # permission checks run.
    skip_before_action :session_expiry, :only => [:forward_public_request, :apidoc, :apidoc_asset]
    skip_before_action :require_login, :only => [:forward_public_request, :apidoc, :apidoc_asset]
    skip_before_action :authorize, :only => [:forward_public_request, :apidoc, :apidoc_asset]
    skip_before_action :check_user_enabled, :only => [:forward_public_request, :apidoc, :apidoc_asset]
    before_action :ensure_iop_mode, :only => [:forward_public_request, :apidoc, :apidoc_asset]
    before_action :ensure_org, :find_location, :only => [:forward_request]

    APIDOC_ALLOWED_ASSETS = %w[swagger-ui-bundle.js swagger-ui-standalone-preset.js swagger-ui.css].to_set.freeze

    def apidoc
      send_file apidoc_root.join('index.html'), type: 'text/html', disposition: 'inline'
    end

    def apidoc_asset
      filename = params[:filename]
      return head(:not_found) unless APIDOC_ALLOWED_ASSETS.include?(filename)
      filepath = apidoc_root.join(filename)
      return head(:not_found) unless filepath.exist?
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

    # The method that "proxies" requests over to Cloud
    def forward_request
      begin
        path_match = request.original_fullpath.match(%r{^/insights_cloud/(?<path>[^?]*)})&.[](:path)
        path_to_forward = path_match || params.require(:path)

        @cloud_response = ::ForemanRhCloud::InsightsApiForwarder.new.forward_request(
          request,
          path_to_forward,
          controller_name,
          User.current,
          @organization,
          @location
        )
      rescue ::ForemanRhCloud::InsightsApiForwarder::UnsupportedOperationError => e
        message = e.message
        return render json: { message: message, error: message }, status: :not_found
      rescue ::Foreman::PermissionMissingException => e
        logger.warn("Permission denied for forwarding request: #{e}")
        message = e.message
        return render json: { message: message, error: message }, status: :forbidden
      rescue RestClient::Exceptions::Timeout => e
        response_obj = e.response.presence || e.exception
        return render json: { message: response_obj.to_s, error: response_obj.to_s }, status: :gateway_timeout
      rescue RestClient::Unauthorized => e
        logger.warn("Forwarding request auth error: #{e}")
        message = 'Authentication to the Insights Service failed.'
        return render json: { message: message, error: message }, status: :unauthorized
      rescue RestClient::NotModified => e
        logger.info("Forwarding request not modified: #{e}")
        message = 'Cloud request not modified'
        return render json: { message: message, error: message }, status: :not_modified
      rescue RestClient::ExceptionWithResponse => e
        response_obj = e.response.presence || e.exception
        code = response_obj.try(:code) || response_obj.try(:http_code) || 500
        upstream_content_type = response_obj.try(:headers)&.[](:content_type)
        content_type = upstream_content_type&.match?(/json/) ? upstream_content_type : 'application/json'

        return render body: response_obj.to_s, status: code, content_type: content_type
      rescue StandardError => e
        return render_cloud_error(e, :bad_gateway)
      end

      # Append redhat-specific headers
      @cloud_response.headers.each do |key, _value|
        assign_header(response, @cloud_response, key, false) if key.to_s.start_with?('x_rh_')
      end

      # Append general headers
      assign_header(response, @cloud_response, :x_resource_count, true)
      headers[Rack::ETAG] = @cloud_response.headers[:etag]

      if @cloud_response.headers[:content_disposition]
        # If there is a Content-Disposition header, it means we are forwarding binary data, send the raw data with proper
        # content type
        send_data @cloud_response, disposition: @cloud_response.headers[:content_disposition], type: @cloud_response.headers[:content_type]
      elsif @cloud_response.headers[:content_type] =~ /zip/
        # If there is no Content-Disposition, but the content type is binary according to Content-Type, send the raw data
        # with proper content type
        send_data @cloud_response, type: @cloud_response.headers[:content_type]
      else
        render json: @cloud_response, status: @cloud_response.code
      end
    end

    def assign_header(res, cloud_res, header, transform)
      header_content = cloud_res.headers[header]
      return unless header_content
      new_header = transform ? header.to_s.tr('_', '-') : header.to_s
      res.headers[new_header] = header_content
    end

    def translate_insights_host
      # Scope facet lookup to hosts the user can access
      facet = InsightsFacet.joins(:host).merge(Host.authorized(:view_hosts)).find_by(uuid: params[:uuid])

      if facet.present?
        Rails.logger.debug "Found InsightsFacet #{params[:uuid]}"
        redirect_to host_details_page_path(facet.host_id)
      else
        # Don't leak whether the UUID exists - treat unauthorized and non-existent the same
        Rails.logger.error "Could not find accessible InsightsFacet for #{params[:uuid]}"
        redirect_to '/page-not-found'
      end
    end

    private

    def ensure_org
      @organization = Organization.current
      return render_message 'Organization not found or invalid', :status => 400 unless @organization
    end

    def find_location
      @location = Location.current
    end

    def base_url
      InsightsCloud.ui_base_url
    end

    def ensure_iop_mode
      head(:not_found) unless ForemanRhCloud.with_iop_smart_proxy?
    end

    def apidoc_root
      @apidoc_root ||= ForemanRhCloud::Engine.root.join('app', 'views', 'apidoc', 'iop')
    end

    def render_cloud_error(exception, status)
      response_obj = exception.try(:response).presence || exception
      logger.warn("Cloud request failed: #{response_obj}")
      render json: { error: response_obj.to_s }, status: status
    end

    def render_message(msg, render_options = {})
      render_options[:json] = { :message => msg }
      render render_options
    end
  end
end
