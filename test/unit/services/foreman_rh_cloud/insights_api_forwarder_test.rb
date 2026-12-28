require 'test_plugin_helper'
require 'puma/null_io'

class UIRequestForwarderTest < ActiveSupport::TestCase
  include MockCerts

  setup do
    @forwarder = ::ForemanRhCloud::InsightsApiForwarder.new
    @user = FactoryBot.build(:user)
    @organization = FactoryBot.build(:organization)
    @location = FactoryBot.build(:location)

    setup_certs_expectation do
      @forwarder.stubs(:foreman_certificates)
    end

    ForemanRhCloud.stubs(:cert_base_url).returns('https://cert.cloud.example.com')
  end

  test 'should forward public specifications to IoP without organization scoping' do
    path = 'api/insights/v1/openapi.json'
    request = ActionDispatch::Request.new(
      'REQUEST_METHOD' => 'GET',
      'HTTP_USER_AGENT' => 'Swagger UI'
    )
    InsightsCloud.stubs(:ui_base_url).returns('https://iop.example.com')
    @forwarder.stubs(:http_user_agent).with(request).returns('Foreman;Swagger UI')
    ForemanRhCloud::TagsAuth.any_instance.expects(:update_tag).never
    upstream_response = stub(body: '{}', code: 200)
    @forwarder.expects(:execute_cloud_request).with({
      method: 'GET',
      url: "https://iop.example.com/#{path}",
      headers: { user_agent: 'Foreman;Swagger UI' },
      organization: nil,
    }).returns(upstream_response)

    assert_equal upstream_response, @forwarder.forward_public_request(request, path)
  end

  test 'should scope GET requests with proper tags' do
    user_agent = { :foo => :bar }
    params = {}

    req = ActionDispatch::Request.new(
      'REQUEST_URI' => '/api/vulnerability/v1/cves/abc-123/affected_systems',
      'REQUEST_METHOD' => 'GET',
      'HTTP_USER_AGENT' => user_agent,
      'rack.input' => ::Puma::NullIO.new,
      'action_dispatch.request.query_parameters' => params
    )

    @user.stubs(:can?).with(:view_vulnerability).returns(true)
    ::ForemanRhCloud::TagsAuth.any_instance.expects(:update_tag)
    @forwarder.expects(:execute_cloud_request).with do |actual_params|
      actual = actual_params[:headers][:params]
      assert_equal "U:\"#{@user.login}\"O:\"#{@organization.name}\"L:\"#{@location.name}\"", tag_value(actual.find { |param| param[0] == :tags && tag_name(param[1]) =~ /#{ForemanRhCloud::TagsAuth::TAG_NAME}/ }[1])
      true
    end

    @forwarder.forward_request(req, 'api/vulnerability/v1/cves/abc-123/affected_systems', 'test_controller', @user, @organization, @location)
  end

  test 'should reject GET requests for unknown uris' do
    user_agent = { :foo => :bar }
    params = {}

    req = ActionDispatch::Request.new(
      'REQUEST_URI' => '/api/vulnerability/foo/bar',
      'REQUEST_METHOD' => 'GET',
      'HTTP_USER_AGENT' => user_agent,
      'rack.input' => ::Puma::NullIO.new,
      'action_dispatch.request.query_parameters' => params
    )

    # Unmapped paths should raise UnsupportedOperationError (returns 404)
    assert_raises(::ForemanRhCloud::InsightsApiForwarder::UnsupportedOperationError) do
      @forwarder.forward_request(req, 'api/vulnerability/foo/bar', 'test_controller', @user, @organization, @location)
    end
  end

  test 'should merge URI params in GET requests' do
    user_agent = { :foo => :bar }
    params = { :page => 5, :per_page => 42 }

    req = ActionDispatch::Request.new(
      'REQUEST_URI' => '/api/vulnerability/v1/cves/abc-123/affected_systems',
      'REQUEST_METHOD' => 'GET',
      'HTTP_USER_AGENT' => user_agent,
      'rack.input' => ::Puma::NullIO.new,
      'action_dispatch.request.query_parameters' => params
    )

    @user.stubs(:can?).with(:view_vulnerability).returns(true)
    ::ForemanRhCloud::TagsAuth.any_instance.expects(:update_tag)
    @forwarder.expects(:execute_cloud_request).with do |actual_params|
      actual = actual_params[:headers][:params]
      assert_equal "U:\"#{@user.login}\"O:\"#{@organization.name}\"L:\"#{@location.name}\"", tag_value(actual.find { |param| param[0] == :tags && tag_name(param[1]) =~ /#{ForemanRhCloud::TagsAuth::TAG_NAME}/ }[1])
      assert_equal 5, actual.find { |param| param[0] == :page }[1]
      assert_equal 42, actual.find { |param| param[0] == :per_page }[1]
      true
    end

    @forwarder.forward_request(req, 'api/vulnerability/v1/cves/abc-123/affected_systems', 'test_controller', @user, @organization, @location)
  end

  test 'should not forward organization_id or location_id query params' do
    params = { 'organization_id' => @organization.id.to_s, 'location_id' => @location.id.to_s, :page => 5 }

    req = ActionDispatch::Request.new(
      'REQUEST_URI' => '/api/insights/v1/stats/systems',
      'REQUEST_METHOD' => 'GET',
      'rack.input' => ::Puma::NullIO.new,
      'action_dispatch.request.query_parameters' => params
    )

    @user.stubs(:can?).with(:view_advisor).returns(true)
    ::ForemanRhCloud::TagsAuth.any_instance.expects(:update_tag)
    @forwarder.expects(:execute_cloud_request).with do |actual_params|
      actual = actual_params[:headers][:params]
      assert_nil(actual.find { |param| param[0].to_s == 'organization_id' })
      assert_nil(actual.find { |param| param[0].to_s == 'location_id' })
      assert_equal 5, actual.find { |param| param[0] == :page }[1]
      true
    end

    @forwarder.forward_request(req, 'api/insights/v1/stats/systems', 'test_controller', @user, @organization, @location)
  end

  test 'should reject unmapped POST requests' do
    post_data = 'Random POST data'
    req = ActionDispatch::Request.new(
      'REQUEST_URI' => '/foo/bar',
      'REQUEST_METHOD' => 'POST',
      'rack.input' => ::Puma::NullIO.new,
      'RAW_POST_DATA' => post_data
    )

    # Unmapped POST paths should raise UnsupportedOperationError (returns 404)
    assert_raises(::ForemanRhCloud::InsightsApiForwarder::UnsupportedOperationError) do
      @forwarder.forward_request(req, 'foo/bar', 'test_controller', @user, @organization, @location)
    end
  end

  test 'should reject unmapped PUT requests' do
    put_data = 'Random PUT data'
    req = ActionDispatch::Request.new(
      'REQUEST_URI' => '/foo/bar',
      'REQUEST_METHOD' => 'PUT',
      'rack.input' => ::Puma::NullIO.new,
      'RAW_POST_DATA' => put_data
    )

    # Unmapped PUT paths should raise UnsupportedOperationError (returns 404)
    assert_raises(::ForemanRhCloud::InsightsApiForwarder::UnsupportedOperationError) do
      @forwarder.forward_request(req, 'foo/bar', 'test_controller', @user, @organization, @location)
    end
  end

  test 'should reject unmapped PATCH requests' do
    post_data = 'Random PATCH data'
    req = ActionDispatch::Request.new(
      'REQUEST_URI' => '/foo/bar',
      'REQUEST_METHOD' => 'PATCH',
      'rack.input' => ::Puma::NullIO.new,
      'RAW_POST_DATA' => post_data,
      "action_dispatch.request.path_parameters" => { :format => "json" }
    )

    # Unmapped PATCH paths should raise UnsupportedOperationError (returns 404)
    assert_raises(::ForemanRhCloud::InsightsApiForwarder::UnsupportedOperationError) do
      @forwarder.forward_request(req, 'foo/bar', 'test_controller', @user, @organization, @location)
    end
  end

  test 'scope_request? should return tag_name for scoped requests' do
    get_req = ActionDispatch::Request.new(
      'REQUEST_URI' => '/api/vulnerability/v1/cves/CVE-2024-1234/affected_systems',
      'REQUEST_METHOD' => 'GET',
      'rack.input' => ::Puma::NullIO.new
    )

    result = @forwarder.send(:scope_request?, get_req, 'api/vulnerability/v1/cves/CVE-2024-1234/affected_systems')
    assert_equal :tags, result
  end

  test 'scope_request? should return nil for non-GET requests' do
    post_req = ActionDispatch::Request.new(
      'REQUEST_URI' => '/api/vulnerability/v1/cves',
      'REQUEST_METHOD' => 'POST',
      'rack.input' => ::Puma::NullIO.new
    )

    result = @forwarder.send(:scope_request?, post_req, 'api/vulnerability/v1/cves')
    assert_nil result
  end

  test 'scope_request? should return nil for unmatched paths' do
    get_req = ActionDispatch::Request.new(
      'REQUEST_URI' => '/api/unmatched/path',
      'REQUEST_METHOD' => 'GET',
      'rack.input' => ::Puma::NullIO.new
    )

    result = @forwarder.send(:scope_request?, get_req, 'api/unmatched/path')
    assert_nil result
  end

  test 'scope_request? should return tag_name for compliance systems endpoint' do
    get_req = ActionDispatch::Request.new(
      'REQUEST_URI' => '/api/compliance/v2/systems',
      'REQUEST_METHOD' => 'GET',
      'rack.input' => ::Puma::NullIO.new
    )

    result = @forwarder.send(:scope_request?, get_req, 'api/compliance/v2/systems')
    assert_equal :tags, result
  end

  test 'scope_request? should return tag_name for compliance report systems endpoint' do
    get_req = ActionDispatch::Request.new(
      'REQUEST_URI' => '/api/compliance/v2/reports/report-123/systems',
      'REQUEST_METHOD' => 'GET',
      'rack.input' => ::Puma::NullIO.new
    )

    result = @forwarder.send(:scope_request?, get_req, 'api/compliance/v2/reports/report-123/systems')
    assert_equal :tags, result
  end

  test 'scope_request? should return tag_name for individual compliance system endpoint' do
    get_req = ActionDispatch::Request.new(
      'REQUEST_URI' => '/api/compliance/v2/systems/system-456',
      'REQUEST_METHOD' => 'GET',
      'rack.input' => ::Puma::NullIO.new
    )

    result = @forwarder.send(:scope_request?, get_req, 'api/compliance/v2/systems/system-456')
    assert_equal :tags, result
  end

  test 'scope_request? should return tag_name for system policies endpoint' do
    get_req = ActionDispatch::Request.new(
      'REQUEST_URI' => '/api/compliance/v2/systems/system-456/policies',
      'REQUEST_METHOD' => 'GET',
      'rack.input' => ::Puma::NullIO.new
    )

    result = @forwarder.send(:scope_request?, get_req, 'api/compliance/v2/systems/system-456/policies')
    assert_equal :tags, result
  end

  test 'scope_request? should return tag_name for system reports endpoint' do
    get_req = ActionDispatch::Request.new(
      'REQUEST_URI' => '/api/compliance/v2/systems/system-456/reports',
      'REQUEST_METHOD' => 'GET',
      'rack.input' => ::Puma::NullIO.new
    )

    result = @forwarder.send(:scope_request?, get_req, 'api/compliance/v2/systems/system-456/reports')
    assert_equal :tags, result
  end

  test 'scope_request? should return tag_name for report test_results list endpoint' do
    get_req = ActionDispatch::Request.new(
      'REQUEST_URI' => '/api/compliance/v2/reports/report-123/test_results',
      'REQUEST_METHOD' => 'GET',
      'rack.input' => ::Puma::NullIO.new
    )

    result = @forwarder.send(:scope_request?, get_req, 'api/compliance/v2/reports/report-123/test_results')
    assert_equal :tags, result
  end

  test 'scope_request? should return tag_name for individual test_result endpoint' do
    get_req = ActionDispatch::Request.new(
      'REQUEST_URI' => '/api/compliance/v2/reports/report-123/test_results/result-456',
      'REQUEST_METHOD' => 'GET',
      'rack.input' => ::Puma::NullIO.new
    )

    result = @forwarder.send(:scope_request?, get_req, 'api/compliance/v2/reports/report-123/test_results/result-456')
    assert_equal :tags, result
  end

  test 'scope_request? should return nil for Insights Planning endpoints' do
    get_req = ActionDispatch::Request.new(
      'REQUEST_URI' => '/api/roadmap/v1/lifecycle/rhel',
      'REQUEST_METHOD' => 'GET',
      'rack.input' => ::Puma::NullIO.new
    )

    result = @forwarder.send(:scope_request?, get_req, 'api/roadmap/v1/lifecycle/rhel')
    assert_nil result
  end

  test 'trailing slash on tagged endpoint should still resolve to tagged pattern' do
    get_req = ActionDispatch::Request.new(
      'REQUEST_URI' => '/api/compliance/v2/systems/',
      'REQUEST_METHOD' => 'GET',
      'rack.input' => ::Puma::NullIO.new
    )

    # Must resolve to the tagged systems pattern, not the untagged catch-all
    result = @forwarder.send(:scope_request?, get_req, 'api/compliance/v2/systems/')
    assert_equal :tags, result
  end

  test 'trailing slash on vulnerability endpoint should still resolve to tagged pattern' do
    get_req = ActionDispatch::Request.new(
      'REQUEST_URI' => '/api/vulnerability/v1/cves/CVE-2024-1234/affected_systems/',
      'REQUEST_METHOD' => 'GET',
      'rack.input' => ::Puma::NullIO.new
    )

    result = @forwarder.send(:scope_request?, get_req, 'api/vulnerability/v1/cves/CVE-2024-1234/affected_systems/')
    assert_equal :tags, result
  end

  test 'prepare_tags should use provided tag_name' do
    result = @forwarder.send(:prepare_tags, @user, @organization, @location, :custom_tag)

    assert_equal 1, result.length
    assert_equal :custom_tag, result[0][0]
    assert_equal "U:\"#{@user.login}\"O:\"#{@organization.name}\"L:\"#{@location.name}\"", tag_value(result[0][1])
  end

  def tag_value(param_value)
    return param_value unless param_value.is_a?(String)

    tag_string = CGI.unescape(param_value)
    tag_string.split('=')[1]
  end

  def tag_name(param_value)
    return param_value unless param_value.is_a?(String)

    tag_string = CGI.unescape(param_value)
    tag_string.split('=')[0]
  end

  # Helper to build test requests with minimal boilerplate
  def build_request(method:, uri:, params: {}, data: nil)
    env = {
      'REQUEST_URI' => uri,
      'REQUEST_METHOD' => method,
      'rack.input' => ::Puma::NullIO.new,
      'action_dispatch.request.query_parameters' => params,
    }
    env['RAW_POST_DATA'] = data if data
    env['action_dispatch.request.path_parameters'] = { format: 'json' } if method == 'PATCH'
    ActionDispatch::Request.new(env)
  end

  # Inventory hosts OR-logic: any single permission is sufficient
  test 'should allow GET request to inventory hosts when user has view_vulnerability permission' do
    req = build_request(method: 'GET', uri: '/api/inventory/v1/hosts')

    @user.stubs(:can?).with(:view_advisor).returns(false)
    @user.stubs(:can?).with(:view_compliance).returns(false)
    @user.stubs(:can?).with(:view_vulnerability).returns(true)
    ::ForemanRhCloud::TagsAuth.any_instance.expects(:update_tag)
    @forwarder.expects(:execute_cloud_request).returns(true)

    @forwarder.forward_request(req, 'api/inventory/v1/hosts', 'test_controller', @user, @organization, @location)
  end

  test 'should allow GET request to inventory hosts when user has view_compliance permission' do
    req = build_request(method: 'GET', uri: '/api/inventory/v1/hosts')

    @user.stubs(:can?).with(:view_advisor).returns(false)
    @user.stubs(:can?).with(:view_compliance).returns(true)
    @user.stubs(:can?).with(:view_vulnerability).returns(false)
    ::ForemanRhCloud::TagsAuth.any_instance.expects(:update_tag)
    @forwarder.expects(:execute_cloud_request).returns(true)

    @forwarder.forward_request(req, 'api/inventory/v1/hosts', 'test_controller', @user, @organization, @location)
  end

  test 'should deny GET request to inventory hosts when user lacks all permissions' do
    req = build_request(method: 'GET', uri: '/api/inventory/v1/hosts')

    @user.stubs(:can?).with(:view_advisor).returns(false)
    @user.stubs(:can?).with(:view_compliance).returns(false)
    @user.stubs(:can?).with(:view_vulnerability).returns(false)

    assert_raises(::Foreman::PermissionMissingException) do
      @forwarder.forward_request(req, 'api/inventory/v1/hosts', 'test_controller', @user, @organization, @location)
    end
  end

  # Insights Planning: view_roadmap gates both the GET endpoints and the
  # host_ids POST lookups, which are reads with a filter body rather than writes.
  test 'should allow GET request to Insights Planning lifecycle when user has view_roadmap permission' do
    req = build_request(method: 'GET', uri: '/api/roadmap/v1/lifecycle/rhel')

    @user.stubs(:can?).with(:view_roadmap).returns(true)
    @forwarder.expects(:execute_cloud_request).returns(true)

    @forwarder.forward_request(req, 'api/roadmap/v1/lifecycle/rhel', 'test_controller', @user, @organization, @location)
  end

  test 'should deny GET request to Insights Planning lifecycle when user lacks view_roadmap permission' do
    req = build_request(method: 'GET', uri: '/api/roadmap/v1/lifecycle/rhel')

    @user.stubs(:can?).with(:view_roadmap).returns(false)
    @forwarder.expects(:execute_cloud_request).never

    assert_raises(::Foreman::PermissionMissingException) do
      @forwarder.forward_request(req, 'api/roadmap/v1/lifecycle/rhel', 'test_controller', @user, @organization, @location)
    end
  end

  test 'should allow GET request to Insights Planning v2 systems when user has view_roadmap permission' do
    req = build_request(method: 'GET', uri: '/api/roadmap/v2/relevant/lifecycle/app-streams/systems')

    @user.stubs(:can?).with(:view_roadmap).returns(true)
    @forwarder.expects(:execute_cloud_request).returns(true)

    @forwarder.forward_request(req, 'api/roadmap/v2/relevant/lifecycle/app-streams/systems', 'test_controller', @user, @organization, @location)
  end

  test 'should allow POST request to Insights Planning relevant hosts when user has view_roadmap permission' do
    req = build_request(method: 'POST', uri: '/api/roadmap/v1/relevant/upcoming-changes/hosts', data: '{"host_ids": ["8e1b1c3a-0d2f-4f5a-9b6c-7d8e9f0a1b2c"]}')

    @user.stubs(:can?).with(:view_roadmap).returns(true)
    @forwarder.expects(:execute_cloud_request).returns(true)

    @forwarder.forward_request(req, 'api/roadmap/v1/relevant/upcoming-changes/hosts', 'test_controller', @user, @organization, @location)
  end

  test 'should deny POST request to Insights Planning relevant hosts when user lacks view_roadmap permission' do
    req = build_request(method: 'POST', uri: '/api/roadmap/v1/relevant/upcoming-changes/hosts', data: '{"host_ids": ["8e1b1c3a-0d2f-4f5a-9b6c-7d8e9f0a1b2c"]}')

    @user.stubs(:can?).with(:view_roadmap).returns(false)
    @forwarder.expects(:execute_cloud_request).never

    assert_raises(::Foreman::PermissionMissingException) do
      @forwarder.forward_request(req, 'api/roadmap/v1/relevant/upcoming-changes/hosts', 'test_controller', @user, @organization, @location)
    end
  end

  test 'should not forward internal Insights Planning admin routes even with view_roadmap permission' do
    req = build_request(method: 'GET', uri: '/api/roadmap/admin/notifications')

    @user.stubs(:can?).with(:view_roadmap).returns(true)
    @forwarder.expects(:execute_cloud_request).never

    assert_raises(::ForemanRhCloud::InsightsApiForwarder::UnsupportedOperationError) do
      @forwarder.forward_request(req, 'api/roadmap/admin/notifications', 'test_controller', @user, @organization, @location)
    end
  end

  # Path canonicalization: a gateway may resolve dot segments after this class has
  # matched a permission pattern, so such paths must never be matched or forwarded.
  TRAVERSAL_PATHS = [
    # Plain dot segments
    'api/roadmap/v1/../admin/notifications',
    'api/roadmap/v1/./lifecycle/rhel',
    'api/compliance/v2/policies/../../roadmap/admin/notifications',
    # Percent-encoded dots
    'api/roadmap/v1/%2e%2e/admin/notifications',
    'api/roadmap/v1/%2E%2E/admin/notifications',
    # Encoded slash hiding the dot segment inside one literal segment
    'api/roadmap/v1/..%2fadmin/notifications',
    'api/roadmap/v1/..%2Fadmin/notifications',
    'api/roadmap/v1/%2e%2e%2fadmin/notifications',
    'api/compliance/v2/x/..%2f..%2froadmap/admin/notifications',
    # Double encoding, which needs more than one decoding pass
    'api/roadmap/v1/%252e%252e/admin/notifications',
    'api/roadmap/v1/%252e%252e%252fadmin/notifications',
    # Encoded control character
    'api/roadmap/v1/%0aevil',
  ].freeze

  TRAVERSAL_PATHS.each do |path|
    test "should refuse to forward path with dot segments: #{path}" do
      req = build_request(method: 'GET', uri: "/#{path}")

      @user.stubs(:can?).returns(true)
      @forwarder.expects(:execute_cloud_request).never

      assert_raises(::ForemanRhCloud::InsightsApiForwarder::UnsupportedOperationError) do
        @forwarder.forward_request(req, path, 'test_controller', @user, @organization, @location)
      end
    end
  end

  test 'should refuse to forward a path containing a newline' do
    path = "evil\napi/roadmap/v1/lifecycle/rhel"
    req = build_request(method: 'GET', uri: "/#{path}")

    @user.stubs(:can?).returns(true)
    @forwarder.expects(:execute_cloud_request).never

    assert_raises(::ForemanRhCloud::InsightsApiForwarder::UnsupportedOperationError) do
      @forwarder.forward_request(req, path, 'test_controller', @user, @organization, @location)
    end
  end

  # The refusal lives in resolve_pattern, so every caller sees it, not just
  # forward_request.
  TRAVERSAL_PATHS.each do |path|
    test "resolve_pattern should not match traversable path: #{path}" do
      assert_nil @forwarder.send(:resolve_pattern, path)
    end

    test "required_permission_for should return nil for traversable path: #{path}" do
      assert_nil @forwarder.send(:required_permission_for, path, 'GET')
    end
  end

  test 'scope_request? should return nil for a traversable path' do
    get_req = ActionDispatch::Request.new(
      'REQUEST_URI' => '/api/inventory/v1/hosts/..%2f..%2froadmap/admin',
      'REQUEST_METHOD' => 'GET',
      'rack.input' => ::Puma::NullIO.new
    )

    assert_nil @forwarder.send(:scope_request?, get_req, 'api/inventory/v1/hosts/..%2f..%2froadmap/admin')
  end

  test 'should still forward a path with a dot inside a segment' do
    path = 'api/insights/v1/rule/insights.plugins.kernel_panic|KERNEL_PANIC'
    req = build_request(method: 'GET', uri: "/#{path}")

    @user.stubs(:can?).with(:view_advisor).returns(true)
    ::ForemanRhCloud::TagsAuth.any_instance.expects(:update_tag)
    @forwarder.expects(:execute_cloud_request).returns(true)

    @forwarder.forward_request(req, path, 'test_controller', @user, @organization, @location)
  end

  test 'should still forward a path whose segment percent-decodes to something harmless' do
    path = 'api/insights/v1/rule/insights%2eplugins%2ekernel_panic|KERNEL_PANIC'
    req = build_request(method: 'GET', uri: "/#{path}")

    @user.stubs(:can?).with(:view_advisor).returns(true)
    ::ForemanRhCloud::TagsAuth.any_instance.expects(:update_tag)
    @forwarder.expects(:execute_cloud_request).returns(true)

    @forwarder.forward_request(req, path, 'test_controller', @user, @organization, @location)
  end

  # Edge case: anonymous user
  test 'should deny request when user is nil' do
    req = build_request(method: 'GET', uri: '/api/insights/v1/stats/systems')

    assert_raises(::Foreman::PermissionMissingException) do
      @forwarder.forward_request(req, 'api/insights/v1/stats/systems', 'test_controller', nil, @organization, @location)
    end
  end

  # Comprehensive permission matrix tests
  #
  # For each path, every HTTP method is tested via forward_request:
  # - Mapped operations (method listed in permissions) → user lacking permission gets PermissionMissingException
  # - Unmapped operations (method not listed) → rejected with UnsupportedOperationError, execute_cloud_request never called
  #
  # Allow behavior (user WITH permission) is tested by the happy-path tests above.

  HTTP_METHODS = %w[GET HEAD POST PUT PATCH DELETE OPTIONS].freeze

  PERMISSION_MAPPINGS = [
    # Inventory hosts - shared dependency (any one of three permissions grants GET access)
    { path: 'api/inventory/v1/hosts', permissions: { 'GET' => [:view_advisor, :view_compliance, :view_vulnerability] } },
    { path: 'api/inventory/v1/hosts/abc-123', permissions: { 'GET' => [:view_advisor, :view_compliance, :view_vulnerability] } },
    # Compliance - policies (pattern policies(/[^/]*)?$ matches both list and individual with same permissions)
    { path: 'api/compliance/v2/policies', permissions: { 'GET' => :view_compliance, 'POST' => :edit_compliance, 'DELETE' => :edit_compliance, 'PATCH' => :edit_compliance } },
    { path: 'api/compliance/v2/policies/policy-123', permissions: { 'GET' => :view_compliance, 'POST' => :edit_compliance, 'DELETE' => :edit_compliance, 'PATCH' => :edit_compliance } },
    # Compliance - policy systems (pattern systems(/[^/]*)?$ matches both list and individual)
    { path: 'api/compliance/v2/policies/policy-123/systems', permissions: { 'GET' => :view_compliance, 'POST' => :edit_compliance, 'DELETE' => :edit_compliance, 'PATCH' => :edit_compliance } },
    { path: 'api/compliance/v2/policies/policy-123/systems/system-456', permissions: { 'GET' => :view_compliance, 'POST' => :edit_compliance, 'DELETE' => :edit_compliance, 'PATCH' => :edit_compliance } },
    # Compliance - tailorings (pattern tailorings(/[^/]*)?$ matches both list and individual)
    { path: 'api/compliance/v2/policies/policy-123/tailorings', permissions: { 'GET' => :view_compliance, 'POST' => :edit_compliance, 'PATCH' => :edit_compliance } },
    { path: 'api/compliance/v2/policies/policy-123/tailorings/tailoring-789', permissions: { 'GET' => :view_compliance, 'POST' => :edit_compliance, 'PATCH' => :edit_compliance } },
    # Compliance - tailoring rules (pattern rules(/[^/]*)?$ matches both list and individual)
    { path: 'api/compliance/v2/policies/policy-123/tailorings/tailoring-789/rules', permissions: { 'GET' => :view_compliance, 'POST' => :edit_compliance, 'DELETE' => :edit_compliance, 'PATCH' => :edit_compliance } },
    { path: 'api/compliance/v2/policies/policy-123/tailorings/tailoring-789/rules/rule-999', permissions: { 'GET' => :view_compliance, 'POST' => :edit_compliance, 'DELETE' => :edit_compliance, 'PATCH' => :edit_compliance } },
    # Compliance - reports (pattern reports(/[^/]*)?$ matches both list and individual)
    { path: 'api/compliance/v2/reports', permissions: { 'GET' => :view_compliance, 'DELETE' => :edit_compliance } },
    { path: 'api/compliance/v2/reports/report-123', permissions: { 'GET' => :view_compliance, 'DELETE' => :edit_compliance } },
    { path: 'api/compliance/v2/reports/report-123/systems', permissions: { 'GET' => :view_compliance } },
    { path: 'api/compliance/v2/reports/report-123/systems/system-456', permissions: { 'GET' => :view_compliance } },
    { path: 'api/compliance/v2/reports/report-123/systems/os_versions', permissions: { 'GET' => :view_compliance } },
    # Compliance - test results
    { path: 'api/compliance/v2/reports/report-123/test_results', permissions: { 'GET' => :view_compliance } },
    { path: 'api/compliance/v2/reports/report-123/test_results/result-456', permissions: { 'GET' => :view_compliance } },
    # Compliance - policy system os_versions
    { path: 'api/compliance/v2/policies/policy-123/systems/os_versions', permissions: { 'GET' => :view_compliance } },
    # Compliance - systems
    { path: 'api/compliance/v2/systems', permissions: { 'GET' => :view_compliance } },
    { path: 'api/compliance/v2/systems/system-456', permissions: { 'GET' => :view_compliance } },
    { path: 'api/compliance/v2/systems/os_versions', permissions: { 'GET' => :view_compliance } },
    { path: 'api/compliance/v2/systems/system-456/policies', permissions: { 'GET' => :view_compliance } },
    { path: 'api/compliance/v2/systems/system-456/reports', permissions: { 'GET' => :view_compliance } },
    # Compliance - catch-all
    { path: 'api/compliance/v2/profiles', permissions: { 'GET' => :view_compliance } },
    # Vulnerability - CVEs list and IDs (GET/POST)
    { path: 'api/vulnerability/v1/vulnerabilities/cves', permissions: { 'GET' => :view_vulnerability, 'POST' => :view_vulnerability } },
    { path: 'api/vulnerability/v1/vulnerabilities/cves/ids', permissions: { 'GET' => :view_vulnerability, 'POST' => :view_vulnerability } },
    # Vulnerability - status (GET/PATCH)
    { path: 'api/vulnerability/v1/status', permissions: { 'GET' => :view_vulnerability, 'PATCH' => :edit_vulnerability } },
    { path: 'api/vulnerability/v1/cves/status', permissions: { 'PATCH' => :edit_vulnerability } },
    { path: 'api/vulnerability/v1/cves/business_risk', permissions: { 'PATCH' => :edit_vulnerability } },
    { path: 'api/vulnerability/v1/systems/opt_out', permissions: { 'PATCH' => :edit_vulnerability } },
    # Vulnerability - endpoints without tags support (GET only)
    { path: 'api/vulnerability/v1/apistatus', permissions: { 'GET' => :view_vulnerability } },
    { path: 'api/vulnerability/v1/version', permissions: { 'GET' => :view_vulnerability } },
    { path: 'api/vulnerability/v1/business_risk', permissions: { 'GET' => :view_vulnerability } },
    { path: 'api/vulnerability/v1/announcement', permissions: { 'GET' => :view_vulnerability } },
    { path: 'api/vulnerability/v1/cves/CVE-2024-1234', permissions: { 'GET' => :view_vulnerability } },
    { path: 'api/vulnerability/v1/playbooks/abc-123', permissions: { 'GET' => :view_vulnerability } },
    { path: 'api/vulnerability/v1/report/abc-123', permissions: { 'GET' => :view_vulnerability } },
    # Vulnerability - cves_without_errata (GET + PATCH)
    { path: 'api/vulnerability/v1/feature/cves_without_errata', permissions: { 'GET' => :view_vulnerability, 'PATCH' => :edit_vulnerability } },
    # Vulnerability - catch-all (GET with tags)
    { path: 'api/vulnerability/v1/dashbar', permissions: { 'GET' => :view_vulnerability } },
    { path: 'api/vulnerability/v1/cves/CVE-2024-1234/affected_systems', permissions: { 'GET' => :view_vulnerability } },
    # Advisor - ack (GET/POST/PUT/DELETE, with trailing slash variants)
    { path: 'api/insights/v1/ack/', permissions: { 'GET' => :view_advisor, 'POST' => :edit_advisor, 'PUT' => :edit_advisor, 'DELETE' => :edit_advisor } },
    { path: 'api/insights/v1/ack/rule_id', permissions: { 'GET' => :view_advisor, 'POST' => :edit_advisor, 'PUT' => :edit_advisor, 'DELETE' => :edit_advisor } },
    { path: 'api/insights/v1/ack/rule_id/', permissions: { 'GET' => :view_advisor, 'POST' => :edit_advisor, 'PUT' => :edit_advisor, 'DELETE' => :edit_advisor } },
    # Advisor - hostack (GET/POST/PUT/DELETE, with trailing slash variants)
    { path: 'api/insights/v1/hostack/', permissions: { 'GET' => :view_advisor, 'POST' => :edit_advisor, 'PUT' => :edit_advisor, 'DELETE' => :edit_advisor } },
    { path: 'api/insights/v1/hostack/123', permissions: { 'GET' => :view_advisor, 'POST' => :edit_advisor, 'PUT' => :edit_advisor, 'DELETE' => :edit_advisor } },
    { path: 'api/insights/v1/hostack/123/', permissions: { 'GET' => :view_advisor, 'POST' => :edit_advisor, 'PUT' => :edit_advisor, 'DELETE' => :edit_advisor } },
    # Advisor - ack_hosts (POST)
    { path: 'api/insights/v1/rule/test_rule/ack_hosts', permissions: { 'POST' => :edit_advisor } },
    # Advisor - unack_hosts (POST)
    { path: 'api/insights/v1/rule/test_rule/unack_hosts', permissions: { 'POST' => :edit_advisor } },
    # Advisor - catch-all (GET)
    { path: 'api/insights/v1/stats/systems', permissions: { 'GET' => :view_advisor } },
    # Inventory system_profile - shared dependency (same permissions as hosts)
    { path: 'api/inventory/v1/system_profile/operating_system', permissions: { 'GET' => [:view_advisor, :view_compliance, :view_vulnerability] } },
    { path: 'api/inventory/v1/system_profile', permissions: { 'GET' => [:view_advisor, :view_compliance, :view_vulnerability] } },
    # Unmapped paths (no pattern matches at all)
    { path: 'api/unknown/endpoint', permissions: {} },
    { path: 'api/tasks/v1/some_task', permissions: {} },
    # Insights Planning - relevant host lookups take a host_ids body via POST (read-only)
    { path: 'api/roadmap/v1/relevant/lifecycle/app-streams/hosts', permissions: { 'POST' => :view_roadmap } },
    { path: 'api/roadmap/v1/relevant/lifecycle/rhel/hosts', permissions: { 'POST' => :view_roadmap } },
    { path: 'api/roadmap/v1/relevant/upcoming-changes/hosts', permissions: { 'POST' => :view_roadmap } },
    # Insights Planning - v1 read-only endpoints
    { path: 'api/roadmap/v1/lifecycle/rhel', permissions: { 'GET' => :view_roadmap } },
    { path: 'api/roadmap/v1/lifecycle/rhel/9/4', permissions: { 'GET' => :view_roadmap } },
    { path: 'api/roadmap/v1/lifecycle/app-streams', permissions: { 'GET' => :view_roadmap } },
    { path: 'api/roadmap/v1/lifecycle/app-streams/9/packages', permissions: { 'GET' => :view_roadmap } },
    { path: 'api/roadmap/v1/lifecycle/host-uuids', permissions: { 'GET' => :view_roadmap } },
    { path: 'api/roadmap/v1/relevant/lifecycle/rhel', permissions: { 'GET' => :view_roadmap } },
    { path: 'api/roadmap/v1/relevant/upcoming-changes', permissions: { 'GET' => :view_roadmap } },
    { path: 'api/roadmap/v1/upcoming-changes', permissions: { 'GET' => :view_roadmap } },
    # Insights Planning - v2 read-only endpoints
    { path: 'api/roadmap/v2/lifecycle/rhel', permissions: { 'GET' => :view_roadmap } },
    { path: 'api/roadmap/v2/relevant/lifecycle/app-streams/systems', permissions: { 'GET' => :view_roadmap } },
    { path: 'api/roadmap/v2/relevant/lifecycle/rhel/9/4/systems', permissions: { 'GET' => :view_roadmap } },
    { path: 'api/roadmap/v2/upcoming-changes', permissions: { 'GET' => :view_roadmap } },
    # Insights Planning - internal admin routes are never forwarded
    { path: 'api/roadmap/admin/notifications', permissions: {} },
    # Insights Planning - unknown API versions are not forwarded
    { path: 'api/roadmap/v3/lifecycle/rhel', permissions: {} },
    # Boundary: suffixed paths must not match anchored patterns (but still match the catch-all)
    { path: 'api/vulnerability/v1/status_extra', permissions: { 'GET' => :view_vulnerability } },
    { path: 'api/vulnerability/v1/cves/business_risk_foo', permissions: { 'GET' => :view_vulnerability } },
    # Boundary: prefixed paths must not match any pattern due to \A anchoring
    { path: 'evil/api/vulnerability/v1/cves', permissions: {} },
    { path: 'evil/api/insights/v1/stats/systems', permissions: {} },
    { path: '/api/vulnerability/v1/cves', permissions: {} },
  ].freeze

  PERMISSION_MAPPINGS.each do |mapping|
    HTTP_METHODS.each do |http_method|
      expected_permission = mapping[:permissions][http_method]

      if expected_permission
        test "#{http_method} #{mapping[:path]} enforces #{Array(expected_permission).join(', ')}" do
          req = build_request(method: http_method, uri: "/#{mapping[:path]}")
          Array(expected_permission).each { |perm| @user.stubs(:can?).with(perm).returns(false) }

          assert_raises(::Foreman::PermissionMissingException) do
            @forwarder.forward_request(req, mapping[:path], 'test_controller', @user, @organization, @location)
          end
        end
      else
        test "#{http_method} #{mapping[:path]} is rejected as unmapped operation" do
          req = build_request(method: http_method, uri: "/#{mapping[:path]}")
          @forwarder.expects(:execute_cloud_request).never

          assert_raises(::ForemanRhCloud::InsightsApiForwarder::UnsupportedOperationError) do
            @forwarder.forward_request(req, mapping[:path], 'test_controller', @user, @organization, @location)
          end
        end
      end
    end
  end
end
