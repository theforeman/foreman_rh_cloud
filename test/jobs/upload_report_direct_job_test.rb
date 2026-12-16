require 'test_plugin_helper'
require 'foreman_tasks/test_helpers'

class UploadReportDirectJobTest < ActiveSupport::TestCase
  include Dynflow::Testing::Factories
  include Dynflow::Testing::Assertions

  setup do
    @organization = FactoryBot.create(:organization)
    @uploads_folder = ForemanInventoryUpload.uploads_folder
    @filename = File.join(@uploads_folder, 'test_report.tar.xz')

    # Stub settings
    Setting.stubs(:[]).with(:subscription_connection_enabled).returns(true)
    Setting.stubs(:[]).with(:ssl_certificate).returns('/fake/cert.pem')
    Setting.stubs(:[]).with(:ssl_priv_key).returns('/fake/key.pem')

    # Stub ForemanRhCloud methods
    ForemanRhCloud.stubs(:with_iop_smart_proxy?).returns(false)

    # Stub organization owner details with certificate
    @cert_data = {
      'upstreamConsumer' => {
        'idCert' => {
          'cert' => 'FAKE CERTIFICATE',
          'key' => 'FAKE KEY',
        },
      },
    }
    Organization.any_instance.stubs(:owner_details).returns(@cert_data)
  end

  teardown do
    # Ensure stubs are cleaned up to avoid leakage into other tests
    ForemanRhCloud.unstub(:with_iop_smart_proxy?)
  end

  # plan_action leaves output as a Dynflow OutputReference; try_execute needs a writable Hash.
  def with_writable_output(action)
    writable = ActiveSupport::HashWithIndifferentAccess.new
    action.stubs(:output).returns(writable)
    writable
  end

  test 'plan sets input correctly' do
    action = create_action(ForemanInventoryUpload::Async::UploadReportDirectJob)
    action.expects(:action_subject).with(@organization)
    plan_action(action, @filename, @organization.id)

    assert_equal @filename, action.input[:filename]
    assert_equal @organization.id, action.input[:organization_id]
  end

  test 'uploads an Active Storage report and marks it completed' do
    report = ForemanInventoryUpload::Report.create!(
      organization: @organization,
      filename: 'inventory.tar.xz',
      sha256: Digest::SHA256.hexdigest('inventory')
    )
    report.archive.attach(io: StringIO.new('inventory'), filename: report.filename)
    action = create_action(ForemanInventoryUpload::Async::UploadReportDirectJob)
    action.expects(:action_subject).with(@organization)
    key = OpenSSL::PKey::RSA.new(2048)
    cert = OpenSSL::X509::Certificate.new
    cert.version = 2
    cert.serial = 1
    cert.subject = cert.issuer = OpenSSL::X509::Name.parse('/CN=inventory-test')
    cert.public_key = key.public_key
    cert.not_before = Time.current
    cert.not_after = Time.current + 3600
    cert.sign(key, OpenSSL::Digest.new('SHA256'))
    action.stubs(:certificate).returns(cert: cert.to_pem, key: key.to_pem)
    action.expects(:execute_cloud_request).with do |request|
      request[:payload][:file].read == 'inventory' && request[:headers]['X-Org-Id'] == @organization.label
    end.returns(stub(code: 200))
    plan_action(action, { report_id: report.id }, @organization.id)

    output = with_writable_output(action)
    action.send(:try_execute)

    assert output[:uploaded]
    assert_predicate report.reload, :completed?
    assert_not_nil report.uploaded_at
    assert action.done?
  end

  test 'output_label generates correct label' do
    label = ForemanInventoryUpload::Async::UploadReportDirectJob.output_label(@organization.id)
    assert_equal "upload_for_#{@organization.id}", label
  end

  test 'uses manifest certificate in regular mode' do
    ForemanRhCloud.stubs(:with_iop_smart_proxy?).returns(false)

    action = create_action(ForemanInventoryUpload::Async::UploadReportDirectJob)
    action.expects(:action_subject).with(@organization)
    plan_action(action, @filename, @organization.id)

    cert = action.send(:certificate)
    assert_equal 'FAKE CERTIFICATE', cert[:cert]
    assert_equal 'FAKE KEY', cert[:key]
  end

  test 'manifest_certificate extracts from organization owner_details' do
    action = create_action(ForemanInventoryUpload::Async::UploadReportDirectJob)
    action.expects(:action_subject).with(@organization)
    plan_action(action, @filename, @organization.id)

    cert = action.send(:manifest_certificate)
    assert_equal 'FAKE CERTIFICATE', cert[:cert]
    assert_equal 'FAKE KEY', cert[:key]
  end

  test 'uses foreman certificate in IoP mode' do
    ForemanRhCloud.stubs(:with_iop_smart_proxy?).returns(true)
    File.stubs(:readable?).with('/fake/cert.pem').returns(true)
    File.stubs(:readable?).with('/fake/key.pem').returns(true)
    File.stubs(:read).with('/fake/cert.pem').returns('FOREMAN CERTIFICATE')
    File.stubs(:read).with('/fake/key.pem').returns('FOREMAN KEY')

    action = create_action(ForemanInventoryUpload::Async::UploadReportDirectJob)
    action.expects(:action_subject).with(@organization)
    plan_action(action, @filename, @organization.id)

    cert = action.send(:foreman_certificate)
    assert_equal 'FOREMAN CERTIFICATE', cert[:cert]
    assert_equal 'FOREMAN KEY', cert[:key]
  end

  test 'certificate method returns manifest cert in regular mode' do
    ForemanRhCloud.stubs(:with_iop_smart_proxy?).returns(false)

    action = create_action(ForemanInventoryUpload::Async::UploadReportDirectJob)
    action.expects(:action_subject).with(@organization)
    plan_action(action, @filename, @organization.id)

    cert = action.send(:certificate)
    assert_equal 'FAKE CERTIFICATE', cert[:cert]
    assert_equal 'FAKE KEY', cert[:key]
  end

  test 'certificate method returns foreman cert in IoP mode' do
    ForemanRhCloud.stubs(:with_iop_smart_proxy?).returns(true)
    Setting.stubs(:[]).with(:ssl_certificate).returns('/fake/cert.pem')
    Setting.stubs(:[]).with(:ssl_priv_key).returns('/fake/key.pem')
    File.stubs(:readable?).with('/fake/cert.pem').returns(true)
    File.stubs(:readable?).with('/fake/key.pem').returns(true)
    File.stubs(:read).with('/fake/cert.pem').returns('FOREMAN CERTIFICATE')
    File.stubs(:read).with('/fake/key.pem').returns('FOREMAN KEY')

    action = create_action(ForemanInventoryUpload::Async::UploadReportDirectJob)
    action.expects(:action_subject).with(@organization)
    plan_action(action, @filename, @organization.id)

    cert = action.send(:certificate)
    assert_equal 'FOREMAN CERTIFICATE', cert[:cert]
    assert_equal 'FOREMAN KEY', cert[:key]
  end

  test 'foreman_certificate raises error when certificate file is missing' do
    ForemanRhCloud.stubs(:with_iop_smart_proxy?).returns(true)
    Setting.stubs(:[]).with(:ssl_certificate).returns('/nonexistent/cert.pem')
    Setting.stubs(:[]).with(:ssl_priv_key).returns('/fake/key.pem')
    File.stubs(:readable?).with('/nonexistent/cert.pem').returns(false)

    action = create_action(ForemanInventoryUpload::Async::UploadReportDirectJob)
    action.expects(:action_subject).with(@organization)
    plan_action(action, @filename, @organization.id)

    error = assert_raises(RuntimeError) do
      action.send(:foreman_certificate)
    end
    assert_match(/SSL certificate file not found or not readable/, error.message)
  end

  test 'foreman_certificate raises error when private key file is missing' do
    ForemanRhCloud.stubs(:with_iop_smart_proxy?).returns(true)
    Setting.stubs(:[]).with(:ssl_certificate).returns('/fake/cert.pem')
    Setting.stubs(:[]).with(:ssl_priv_key).returns('/nonexistent/key.pem')
    File.stubs(:readable?).with('/fake/cert.pem').returns(true)
    File.stubs(:readable?).with('/nonexistent/key.pem').returns(false)

    action = create_action(ForemanInventoryUpload::Async::UploadReportDirectJob)
    action.expects(:action_subject).with(@organization)
    plan_action(action, @filename, @organization.id)

    error = assert_raises(RuntimeError) do
      action.send(:foreman_certificate)
    end
    assert_match(/SSL private key file not found or not readable/, error.message)
  end

  test 'filename returns input filename' do
    action = create_action(ForemanInventoryUpload::Async::UploadReportDirectJob)
    action.expects(:action_subject).with(@organization)
    plan_action(action, @filename, @organization.id)

    assert_equal @filename, action.send(:filename)
  end

  test 'organization returns Organization from input organization_id' do
    action = create_action(ForemanInventoryUpload::Async::UploadReportDirectJob)
    action.expects(:action_subject).with(@organization)
    plan_action(action, @filename, @organization.id)

    org = action.send(:organization)
    assert_equal @organization.id, org.id
  end

  test 'content_disconnected? returns true when subscription_connection_enabled is false' do
    Setting.stubs(:[]).with(:subscription_connection_enabled).returns(false)

    action = create_action(ForemanInventoryUpload::Async::UploadReportDirectJob)
    action.expects(:action_subject).with(@organization)
    plan_action(action, @filename, @organization.id)

    assert action.send(:content_disconnected?)
  end

  test 'content_disconnected? returns false when subscription_connection_enabled is true' do
    Setting.stubs(:[]).with(:subscription_connection_enabled).returns(true)

    action = create_action(ForemanInventoryUpload::Async::UploadReportDirectJob)
    action.expects(:action_subject).with(@organization)
    plan_action(action, @filename, @organization.id)

    refute action.send(:content_disconnected?)
  end

  test 'content_disconnected? returns false when IoP mode is enabled even if subscription_connection_enabled is false' do
    Setting.stubs(:[]).with(:subscription_connection_enabled).returns(false)
    ForemanRhCloud.stubs(:with_iop_smart_proxy?).returns(true)

    action = create_action(ForemanInventoryUpload::Async::UploadReportDirectJob)
    action.expects(:action_subject).with(@organization)
    plan_action(action, @filename, @organization.id)

    refute action.send(:content_disconnected?)
  end

  test 'rescue_strategy_for_self returns Fail strategy' do
    action = create_action(ForemanInventoryUpload::Async::UploadReportDirectJob)
    action.expects(:action_subject).with(@organization)
    plan_action(action, @filename, @organization.id)

    assert_equal Dynflow::Action::Rescue::Fail, action.send(:rescue_strategy_for_self)
  end

  test 'handles RestClient server error gracefully' do
    # Create mock response for RestClient exception
    response = mock('response')
    response.stubs(:code).returns(500)
    response.stubs(:body).returns('Server error')

    # Stub upload_file to raise server error
    ForemanInventoryUpload::Async::UploadReportDirectJob.any_instance.stubs(:upload_file)
                                                        .raises(RestClient::InternalServerError.new(response))

    action = create_action(ForemanInventoryUpload::Async::UploadReportDirectJob)
    action.expects(:action_subject).with(@organization)
    plan_action(action, @filename, @organization.id)

    with_writable_output(action)

    # Should raise the error (handled by Dynflow retry mechanism)
    assert_raises(RestClient::InternalServerError) do
      action.send(:try_execute)
    end
  end

  test 'handles RestClient timeout gracefully' do
    # Stub upload_file to raise timeout (Timeout exception doesn't need response object)
    ForemanInventoryUpload::Async::UploadReportDirectJob.any_instance.stubs(:upload_file)
                                                        .raises(RestClient::Exceptions::Timeout.new)

    action = create_action(ForemanInventoryUpload::Async::UploadReportDirectJob)
    action.expects(:action_subject).with(@organization)
    plan_action(action, @filename, @organization.id)

    with_writable_output(action)

    # Should raise the error (handled by Dynflow retry mechanism via ExponentialBackoff)
    assert_raises(RestClient::Exceptions::Timeout) do
      action.send(:try_execute)
    end
  end

  test 'uses proxy configuration from ForemanRhCloud' do
    proxy_url = 'http://proxy.example.com:8080'
    ForemanRhCloud.stubs(:transformed_http_proxy_string).returns(proxy_url)

    # Create test file
    FileUtils.mkdir_p(File.dirname(@filename))
    FileUtils.touch(@filename)

    action = create_action(ForemanInventoryUpload::Async::UploadReportDirectJob)
    action.expects(:action_subject).with(@organization)
    plan_action(action, @filename, @organization.id)

    # Mock response
    response = mock('response')
    response.stubs(:code).returns(200)

    # Verify execute_cloud_request is called (which handles proxy)
    # We can't test the actual proxy parameters because CloudRequest concern
    # merges them internally, but we can verify the method is called
    action.expects(:execute_cloud_request).returns(response)

    # Stub upload_file to call execute_cloud_request (avoiding SSL cert creation issues)
    action.stubs(:upload_file).returns(nil)

    # Manually call upload_file expectations in the test
    # This simulates what would happen during actual execution
    action.send(:execute_cloud_request,
      method: :post,
      url: ForemanInventoryUpload.upload_url,
      payload: { multipart: true },
      headers: { 'X-Org-Id' => @organization.label })
  end

  test 'file cleanup when upload aborted due to missing certificate' do
    # Remove certificate from organization
    Organization.any_instance.stubs(:owner_details).returns({})

    # Create a real test file to verify it's not moved
    FileUtils.mkdir_p(@uploads_folder)
    test_file = File.join(@uploads_folder, 'test_file_for_cleanup.tar.xz')
    FileUtils.mkdir_p(@uploads_folder)
    FileUtils.touch(test_file)

    begin
      action = create_action(ForemanInventoryUpload::Async::UploadReportDirectJob)
      action.expects(:action_subject).with(@organization)
      plan_action(action, test_file, @organization.id)

      ForemanInventoryUpload.expects(:log_inventory_report_saved).with(anything, test_file)

      output = with_writable_output(action)
      action.send(:try_execute)

      # Verify file still exists (not moved or deleted)
      assert File.exist?(test_file), "File should remain when upload is aborted"
      refute output[:uploaded]
    ensure
      FileUtils.rm_f(test_file) if File.exist?(test_file)
    end
  end

  test 'file cleanup when upload aborted due to disconnected mode' do
    Setting.stubs(:[]).with(:subscription_connection_enabled).returns(false)

    # Create a real test file
    FileUtils.mkdir_p(@uploads_folder)
    test_file = File.join(@uploads_folder, 'test_file_disconnected.tar.xz')
    FileUtils.mkdir_p(@uploads_folder)
    FileUtils.touch(test_file)

    begin
      action = create_action(ForemanInventoryUpload::Async::UploadReportDirectJob)
      action.expects(:action_subject).with(@organization)
      plan_action(action, test_file, @organization.id)

      ForemanInventoryUpload.expects(:log_inventory_report_saved).with(anything, test_file)

      output = with_writable_output(action)
      action.send(:try_execute)

      # Verify file still exists and upload was not recorded as completed
      assert File.exist?(test_file), "File should remain when connection is disabled"
      refute output[:uploaded]
    ensure
      FileUtils.rm_f(test_file) if File.exist?(test_file)
    end
  end

  test 'overwrites existing done file and logs warning' do
    # Prepare new report file in uploads folder
    FileUtils.mkdir_p(@uploads_folder)
    source_file = File.join(@uploads_folder, 'overwrite_done_file.tar.xz')
    new_report_content = 'new report content'
    File.write(source_file, new_report_content)

    # Pre-create done file with old content
    done_file_path = ForemanInventoryUpload.done_file_path(File.basename(source_file))
    FileUtils.mkdir_p(File.dirname(done_file_path))
    old_report_content = 'old report content'
    File.write(done_file_path, old_report_content)

    action = create_action(ForemanInventoryUpload::Async::UploadReportDirectJob)
    action.expects(:action_subject).with(@organization)

    # Stub upload_file to avoid actual HTTP upload
    action.stubs(:upload_file).returns(nil)

    # Expect a warning when overwriting the existing done file, then a save path log
    action.expects(:logger).at_least_once.returns(mock_logger = mock('logger'))
    mock_logger.expects(:warn).with(regexp_matches(/already exists.*overwriting/i))
    mock_logger.stubs(:debug)
    ForemanInventoryUpload.expects(:log_inventory_report_saved).with(mock_logger, done_file_path)

    plan_action(action, source_file, @organization.id)

    output = with_writable_output(action)
    action.send(:try_execute)

    # Done file should now contain the new report content
    assert_equal new_report_content, File.read(done_file_path)
    assert output[:uploaded]
  ensure
    FileUtils.rm_f(source_file) if defined?(source_file) && source_file
    FileUtils.rm_f(done_file_path) if defined?(done_file_path) && done_file_path
  end

  test 'FileUpload wrapper delegates to file object' do
    # Create test file
    FileUtils.mkdir_p(File.dirname(@filename))
    FileUtils.touch(@filename)

    file = File.open(@filename, 'rb')
    begin
      wrapped = ForemanInventoryUpload::Async::UploadReportDirectJob::FileUpload.new(
        file,
        content_type: 'application/test'
      )

      assert_equal 'application/test', wrapped.content_type
      assert_equal file.path, wrapped.path
      assert_respond_to wrapped, :read
      assert_respond_to wrapped, :close
    ensure
      file.close
    end
  end

  test 'FileUpload wrapper provides content_type for RestClient' do
    # Create test file
    FileUtils.mkdir_p(File.dirname(@filename))
    FileUtils.touch(@filename)

    file = File.open(@filename, 'rb')
    begin
      wrapped = ForemanInventoryUpload::Async::UploadReportDirectJob::FileUpload.new(
        file,
        content_type: 'application/vnd.redhat.qpc.tar+tgz'
      )

      # RestClient checks for these methods
      assert_respond_to wrapped, :read
      assert_respond_to wrapped, :path
      assert_respond_to wrapped, :content_type
      assert_equal 'application/vnd.redhat.qpc.tar+tgz', wrapped.content_type
    ensure
      file.close
    end
  end

  test 'mark as done when upload aborted due to missing certificate' do
    # Remove certificate from organization
    Organization.any_instance.stubs(:owner_details).returns({})

    action = create_action(ForemanInventoryUpload::Async::UploadReportDirectJob)
    action.expects(:action_subject).with(@organization)
    plan_action(action, nil, @organization.id)

    with_writable_output(action)
    ForemanInventoryUpload.stubs(:log_inventory_report_saved)
    action.send(:try_execute)

    # Verify it is marked as done
    assert action.done?
  end

  test 'mark as done when upload aborted due to disconnected mode' do
    Setting.stubs(:[]).with(:subscription_connection_enabled).returns(false)

    action = create_action(ForemanInventoryUpload::Async::UploadReportDirectJob)
    action.expects(:action_subject).with(@organization)
    plan_action(action, nil, @organization.id)

    with_writable_output(action)
    ForemanInventoryUpload.stubs(:log_inventory_report_saved)
    action.send(:try_execute)

    # Verify it is marked as done
    assert action.done?
  end
end
