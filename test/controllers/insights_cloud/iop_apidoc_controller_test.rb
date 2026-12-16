require 'test_plugin_helper'
require 'rest-client'

module InsightsCloud
  class IopApidocControllerTest < ActionDispatch::IntegrationTest
    setup do
      ForemanRhCloud.stubs(:with_iop_smart_proxy?).returns(true)
      @forwarder = mock('OpenAPI forwarder')
      ForemanRhCloud::InsightsApiForwarder.stubs(:new).returns(@forwarder)
      @body = { openapi: '3.0.0', info: { title: 'IoP API', version: '1' } }.to_json
    end

    %w[insights vulnerability].each do |service|
      test "forwards the #{service} specification without a login" do
        path = "api/#{service}/v1/openapi.json"
        User.current = nil
        @forwarder.expects(:forward_public_request).with do |request, forwarded_path|
          request.get? && forwarded_path == path
        end.returns(stub(body: @body, code: 200))

        get "/insights_cloud/#{path}"

        assert_response :success
        assert_equal @body, response.body
        assert_equal 'application/json', response.media_type
      end

      test "does not forward the #{service} specification when IoP is disabled" do
        ForemanRhCloud.stubs(:with_iop_smart_proxy?).returns(false)
        @forwarder.expects(:forward_public_request).never

        get "/insights_cloud/api/#{service}/v1/openapi.json"

        assert_response :not_found
      end
    end

    test 'returns gateway timeout for an upstream timeout' do
      @forwarder.expects(:forward_public_request).
        raises(RestClient::Exceptions::OpenTimeout.new('Connection timed out'))

      get '/insights_cloud/api/insights/v1/openapi.json'

      assert_response :gateway_timeout
      assert_equal 'Connection timed out', JSON.parse(response.body)['error']
    end

    test 'preserves an upstream HTTP error status' do
      upstream_response = stub(code: 503, to_s: 'Service unavailable')
      @forwarder.expects(:forward_public_request).
        raises(RestClient::ExceptionWithResponse.new(upstream_response))

      get '/insights_cloud/api/insights/v1/openapi.json'

      assert_response :service_unavailable
      assert_equal 'Service unavailable', JSON.parse(response.body)['error']
    end

    test 'returns bad gateway for connection failures' do
      @forwarder.expects(:forward_public_request).raises(Errno::ECONNREFUSED)

      get '/insights_cloud/api/insights/v1/openapi.json'

      assert_response :bad_gateway
      assert_includes JSON.parse(response.body)['error'], 'Connection refused'
    end
  end
end
