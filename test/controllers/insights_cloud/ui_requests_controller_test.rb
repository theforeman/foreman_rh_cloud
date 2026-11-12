require 'test_plugin_helper'
require 'rest-client'

module InsightsCloud
  class UIRequestsControllerTest < ActionController::TestCase
    setup do
      FactoryBot.create(:common_parameter, name: InsightsCloud.enable_client_param, key_type: 'boolean', value: true)
    end

    context '#translate_insights_host' do
      setup do
        @org = FactoryBot.create(:organization)
        @loc = FactoryBot.create(:location)
        @host = FactoryBot.create(:host, :with_subscription, :organization => @org, :location => @loc)
        @facet = InsightsFacet.create(host: @host, uuid: @host.subscription_facet.uuid)
      end

      test "should redirect to host details page by id" do
        get :translate_insights_host, params: { "uuid" => @host.subscription_facet.uuid }, session: set_session_user
        assert_equal 302, @response.status
        assert @response.redirect?
        assert_equal "http://test.host/new/hosts/#{@host.id}", @response.redirect_url
      end

      test "should redirect to not-found page" do
        get :translate_insights_host, params: { "uuid" => "foo" }, session: set_session_user
        assert_equal 302, @response.status
        assert @response.redirect?
        assert_equal "http://test.host/page-not-found", @response.redirect_url
      end
    end

    context '#forward_request' do
      include MockCerts

      setup do
        @body = 'Cloud response body'
        @http_req = RestClient::Request.new(:method => 'GET', :url => 'http://test.theforeman.org')

        @org = FactoryBot.create(:organization)
        @loc = FactoryBot.create(:location)
        host = FactoryBot.create(:host, :with_subscription, :organization => @org)
        User.current = ::Katello::CpConsumerUser.new(:uuid => host.subscription_facet.uuid, :login => host.subscription_facet.uuid)
        InsightsCloud::UIRequestsController.any_instance.stubs(:upstream_owner).returns({ 'uuid' => 'abcdefg' })
        ForemanRhCloud::TagsAuth.any_instance.stubs(:execute_cloud_request)

        setup_certs_expectation do
          ForemanRhCloud::InsightsApiForwarder.any_instance.stubs(:foreman_certificates)
        end
      end

      test "should respond with response from cloud" do
        net_http_resp = Net::HTTPResponse.new(1.0, 200, "OK")
        net_http_resp.add_field 'Set-Cookie', 'Monster'
        res = RestClient::Response.create(@body, net_http_resp, @http_req)
        ::ForemanRhCloud::InsightsApiForwarder.any_instance.stubs(:forward_request).returns(res)

        get :forward_request, params: { "controller" => "vulnerabilities", "path" => "api/vulnerability/v1/cves" }, session: set_session
        assert_equal @body, @response.body
      end

      test "should handle timeout from cloud" do
        ::ForemanRhCloud::InsightsApiForwarder.any_instance.
          stubs(:forward_request).
          raises(RestClient::Exceptions::OpenTimeout.new("Timed out connecting to server"))

        get :forward_request, params: { "controller" => "vulnerabilities", "path" => "api/vulnerability/v1/cves" }, session: set_session
        request_response = JSON.parse(@response.body)
        # I can't get @response.status to take a nil value so I'm not asserting for that

        assert_equal 'Timed out connecting to server', request_response['error']
      end

      test "should add headers to response from cloud" do
        x_resource_count = '101'
        x_rh_insights_request_id = '202'
        net_http_resp = Net::HTTPResponse.new(1.0, 200, "OK")
        net_http_resp['x_resource_count'] = x_resource_count
        net_http_resp['x_rh_insights_request_id'] = x_rh_insights_request_id
        res = RestClient::Response.create(@body, net_http_resp, @http_req)
        ::ForemanRhCloud::InsightsApiForwarder.any_instance.stubs(:forward_request).returns(res)

        get :forward_request, params: { "controller" => "vulnerabilities", "path" => "api/vulnerability/v1/cves" }, session: set_session
        assert_equal x_resource_count, @response.headers['x-resource-count']
        assert_equal x_rh_insights_request_id, @response.headers['x_rh_insights_request_id']
      end

      test "should extract path from original_fullpath when URL starts with insights_cloud" do
        net_http_resp = Net::HTTPResponse.new(1.0, 200, "OK")
        # Simulate a request with insights_cloud in the path
        @request.stubs(:original_fullpath).returns('/insights_cloud/api/vulnerability/v1/cves?search=test')

        res = RestClient::Response.create(@body, net_http_resp, @http_req)
        ::ForemanRhCloud::InsightsApiForwarder
          .any_instance
          .expects(:forward_request)
          .returns(res)
          .with { |_, path_to_forward| _(path_to_forward).must_equal('api/vulnerability/v1/cves') }

        get :forward_request, params: { "controller" => "vulnerabilities", "path" => "api/vulnerability/v1/cves" }, session: set_session

        assert_equal @body, @response.body
      end

      test "should set etag header to response from cloud" do
        etag = '12345'
        req = RestClient::Request.new(:method => 'GET', :url => 'http://test.theforeman.org', :headers => { "If-None-Match": etag })
        net_http_resp = Net::HTTPResponse.new(1.0, 200, "OK")
        net_http_resp[Rack::ETAG] = etag
        res = RestClient::Response.create(@body, net_http_resp, req)
        ::ForemanRhCloud::InsightsApiForwarder.any_instance.stubs(:forward_request).returns(res)

        get :forward_request, params: { "controller" => "vulnerabilities", "path" => "api/vulnerability/v1/cves" }, session: set_session
        assert_equal etag, @response.headers[Rack::ETAG]
      end

      test "should set content type header to response from cloud" do
        req = RestClient::Request.new(:method => 'GET', :url => 'http://test.theforeman.org')
        net_http_resp = Net::HTTPResponse.new(1.0, 200, "OK")
        net_http_resp[:content_type] = 'application/zip'
        res = RestClient::Response.create(@body, net_http_resp, req)
        ::ForemanRhCloud::InsightsApiForwarder.any_instance.stubs(:forward_request).returns(res)

        get :forward_request, params: { "controller" => "vulnerabilities", "path" => "api/vulnerability/v1/cves" }, session: set_session
        assert_equal net_http_resp[:content_type], @response.headers['Content-Type']
      end

      test "should handle StandardError" do
        error_message = "Connection refused"
        ::ForemanRhCloud::InsightsApiForwarder.any_instance.stubs(:execute_cloud_request).raises(Errno::ECONNREFUSED.new)

        get :forward_request, params: { "controller" => "vulnerabilities", "path" => "api/vulnerability/v1/cves" }, session: set_session
        assert_equal 502, @response.status
        body = JSON.parse(@response.body)
        assert_equal error_message, body['error']
      end

      test "should handle 304 cloud" do
        net_http_resp = Net::HTTPResponse.new(1.0, 304, "Not Modified")
        res = RestClient::Response.create(@body, net_http_resp, @http_req)

        ::ForemanRhCloud::InsightsApiForwarder.any_instance.stubs(:execute_cloud_request).raises(RestClient::NotModified.new(res))

        get :forward_request, params: { "controller" => "vulnerabilities", "path" => "api/vulnerability/v1/cves" }, session: set_session
        assert_equal 304, @response.status
        assert_equal 'Cloud request not modified', JSON.parse(@response.body)['message']
      end

      test "should handle RestClient::Exceptions::Timeout" do
        timeout_message = "execution expired"
        ::ForemanRhCloud::InsightsApiForwarder.any_instance.stubs(:execute_cloud_request).raises(RestClient::Exceptions::Timeout.new(timeout_message))

        get :forward_request, params: { "controller" => "vulnerabilities", "path" => "api/vulnerability/v1/cves" }, session: set_session
        assert_equal 504, @response.status
        body = JSON.parse(@response.body)
        assert_equal timeout_message, body['message']
        assert_equal timeout_message, body['error']
      end

      test "should handle failed authentication to cloud" do
        net_http_resp = Net::HTTPResponse.new(1.0, 401, "Unauthorized")
        res = RestClient::Response.create(@body, net_http_resp, @http_req)

        ::ForemanRhCloud::InsightsApiForwarder.any_instance.stubs(:execute_cloud_request).raises(RestClient::Unauthorized.new(res))

        get :forward_request, params: { "controller" => "vulnerabilities", "path" => "api/vulnerability/v1/cves" }, session: set_session
        assert_equal 401, @response.status
        assert_equal 'Authentication to the Insights Service failed.', JSON.parse(@response.body)['message']
      end

      test "should forward errors to the client" do
        net_http_resp = Net::HTTPResponse.new(1.0, 500, "TEST_RESPONSE")
        res = RestClient::Response.create(@body, net_http_resp, @http_req)
        ::ForemanRhCloud::InsightsApiForwarder.any_instance.stubs(:execute_cloud_request).raises(RestClient::InternalServerError.new(res))

        get :forward_request, params: { "controller" => "vulnerabilities", "path" => "api/vulnerability/v1/cves" }, session: set_session
        assert_equal 500, @response.status
        assert_equal @body, @response.body
      end

      test "should forward JSON error responses without double-escaping" do
        json_error = { errors: [{ detail: 'inventory_id must exist', status: '404' }] }.to_json
        net_http_resp = Net::HTTPResponse.new(1.0, 404, "Not Found")
        net_http_resp['content-type'] = 'application/json'
        res = RestClient::Response.create(json_error, net_http_resp, @http_req)
        ::ForemanRhCloud::InsightsApiForwarder.any_instance.stubs(:execute_cloud_request).raises(RestClient::NotFound.new(res))

        get :forward_request, params: { "controller" => "vulnerabilities", "path" => "api/vulnerability/v1/systems/00000000-0000-0000-0000-000000000000" }, session: set_session
        assert_equal 404, @response.status
        assert_includes @response.content_type, 'application/json'
        assert_equal json_error, @response.body
        parsed = JSON.parse(@response.body)
        assert_equal 'inventory_id must exist', parsed['errors'][0]['detail']
      end

      test "should allow forward_request with nil location (Any location)" do
        net_http_resp = Net::HTTPResponse.new(1.0, 200, "OK")
        res = RestClient::Response.create(@body, net_http_resp, @http_req)
        ::ForemanRhCloud::InsightsApiForwarder.any_instance.stubs(:forward_request).returns(res)

        # Set session with nil location_id to simulate "Any location"
        session_with_nil_location = set_session_user.merge(
          organization_id: @org.id,
          location_id: nil
        )

        get :forward_request, params: { "controller" => "vulnerabilities", "path" => "api/vulnerability/v1/cves" }, session: session_with_nil_location
        assert_equal 200, @response.status
        assert_equal @body, @response.body
      end

      test "should allow forward_request with location set" do
        net_http_resp = Net::HTTPResponse.new(1.0, 200, "OK")
        res = RestClient::Response.create(@body, net_http_resp, @http_req)
        ::ForemanRhCloud::InsightsApiForwarder.any_instance.stubs(:forward_request).returns(res)

        get :forward_request, params: { "controller" => "vulnerabilities", "path" => "api/vulnerability/v1/cves" }, session: set_session
        assert_equal 200, @response.status
        assert_equal @body, @response.body
      end
    end

    context '#forward_request organization/location scoping' do
      setup do
        as_admin do
          @org = FactoryBot.create(:organization)
          @loc = FactoryBot.create(:location)
          @other_org = FactoryBot.create(:organization)
          @other_loc = FactoryBot.create(:location)
          @restricted_user = FactoryBot.create(:user, :organizations => [@org], :locations => [@loc])
        end
        setup_user('view', 'insights_hits', nil, @restricted_user)
        setup_user('view', 'vulnerability', nil, @restricted_user)
      end

      test 'resolves organization_id/location_id params into the scoped org/location and forwards the request' do
        net_http_resp = Net::HTTPResponse.new(1.0, 200, 'OK')
        http_req = RestClient::Request.new(:method => 'GET', :url => 'http://test.theforeman.org')
        res = RestClient::Response.create('Cloud response body', net_http_resp, http_req)

        ::ForemanRhCloud::InsightsApiForwarder.any_instance.expects(:forward_request).with do |_req, _path, _controller_name, user, organization, location|
          user == @restricted_user && organization == @org && location == @loc
        end.returns(res)

        get :forward_request,
          params: {
            :format => :json,
            :controller => 'vulnerabilities',
            :path => 'api/vulnerability/v1/cves',
            :organization_id => @org.id,
            :location_id => @loc.id,
          },
          session: set_session_user(@restricted_user)

        assert_response :success
      end

      test "rejects forward_request when organization_id belongs to an org the user can't access" do
        ::ForemanRhCloud::InsightsApiForwarder.any_instance.expects(:forward_request).never

        get :forward_request,
          params: {
            :format => :json,
            :controller => 'vulnerabilities',
            :path => 'api/vulnerability/v1/cves',
            :organization_id => @other_org.id,
          },
          session: set_session_user(@restricted_user)

        assert_equal 404, @response.status
      end

      test "rejects forward_request when location_id belongs to a location the user can't access" do
        ::ForemanRhCloud::InsightsApiForwarder.any_instance.expects(:forward_request).never

        get :forward_request,
          params: {
            :format => :json,
            :controller => 'vulnerabilities',
            :path => 'api/vulnerability/v1/cves',
            :organization_id => @org.id,
            :location_id => @other_loc.id,
          },
          session: set_session_user(@restricted_user)

        assert_equal 404, @response.status
      end
    end

    context "#forward_request CSRF protection" do
      setup do
        ActionController::Base.allow_forgery_protection = true
        as_admin do
          @org = FactoryBot.create(:organization)
          @loc = FactoryBot.create(:location)
        end
        User.current = nil
        @forwarder = ForemanRhCloud::InsightsApiForwarder.any_instance
        @forwarder.stubs(:forward_request).returns(successful_cloud_response)
        @controller.stubs(:authorized).returns(true)
      end

      teardown do
        ActionController::Base.allow_forgery_protection = false
      end

      test 'rejects a browser session without a CSRF token' do
        @forwarder.expects(:forward_request).never

        assert_raises(ActionController::InvalidAuthenticityToken) do
          request_with(:post, session: set_session)
        end
      end

      test 'rejects a browser session with an invalid CSRF token' do
        @forwarder.expects(:forward_request).never

        assert_raises(ActionController::InvalidAuthenticityToken) do
          request_with(:post, session: set_session, headers: { 'X-CSRF-Token' => 'invalid' })
        end
      end

      test 'forwards a browser session with a valid CSRF token' do
        session = set_session
        @request.session.update(session)
        token = @controller.send(:form_authenticity_token)
        session.update(@request.session.to_hash)

        request_with(:post, params: { authenticity_token: token }, session: session,
          headers: { 'X-CSRF-Token' => token })

        assert_response :success
      end

      test 'forwards valid basic credentials without a session or CSRF token' do
        set_basic_auth(users(:admin), 'secret')

        request_with(:post)

        assert_response :success
      end

      test 'forwards valid personal access token without a session or CSRF token' do
        user = users(:admin)
        token_value = as_admin do
          token = FactoryBot.create(:personal_access_token, user: user)
          value = token.generate_token
          token.save!
          value
        end
        set_basic_auth(user, token_value)

        request_with(:post)

        assert_response :success
        assert_equal user.id, session[:user]
        assert session[:api_authenticated_session]
      end

      test 'rejects invalid credentials without a session or CSRF token' do
        @forwarder.expects(:forward_request).never
        set_basic_auth('admin', 'invalid')

        request_with(:post)

        assert_response :unauthorized
      end

      test 'rejects a browser session with authorization and without a CSRF token' do
        @forwarder.expects(:forward_request).never
        set_basic_auth(users(:admin), 'secret')

        assert_raises(ActionController::InvalidAuthenticityToken) do
          request_with(:post, session: set_session)
        end
      end

      test 'rejects a browser session with authorization and an invalid CSRF token' do
        @forwarder.expects(:forward_request).never
        set_basic_auth(users(:admin), 'secret')

        assert_raises(ActionController::InvalidAuthenticityToken) do
          request_with(:post, session: set_session, headers: { 'X-CSRF-Token' => 'invalid' })
        end
      end

      test 'rejects DELETE from a browser session without a CSRF token' do
        @forwarder.expects(:forward_request).never

        assert_raises(ActionController::InvalidAuthenticityToken) do
          request_with(:delete, session: set_session)
        end
      end

      test 'forwards DELETE with valid basic credentials without a session or CSRF token' do
        set_basic_auth(users(:admin), 'secret')

        request_with(:delete)

        assert_response :success
      end

      test 'forwards DELETE with a valid personal access token without a session or CSRF token' do
        user = users(:admin)
        token_value = as_admin do
          token = FactoryBot.create(:personal_access_token, user: user)
          value = token.generate_token
          token.save!
          value
        end
        set_basic_auth(user, token_value)

        request_with(:delete)

        assert_response :success
        assert_equal user.id, session[:user]
        assert session[:api_authenticated_session]
      end

      private

      def request_with(method, params: {}, session: nil, headers: {})
        headers.each { |name, value| @request.headers[name] = value }
        public_send(method, :forward_request,
          params: forward_request_params.merge(params), session: session)
      end

      def forward_request_params
        { controller: 'vulnerabilities', path: 'api/vulnerability/v1/cves', organization_id: @org.id }
      end

      def successful_cloud_response
        request = RestClient::Request.new(method: 'POST', url: 'http://test.theforeman.org')
        response = Net::HTTPResponse.new(1.0, 200, 'OK')
        response['content-type'] = 'application/json'
        RestClient::Response.create('{}', response, request)
      end
    end

    def set_session
      set_session_user.merge(
        organization_id: @org.id,
        location_id: @loc.id
      )
    end
  end
end
