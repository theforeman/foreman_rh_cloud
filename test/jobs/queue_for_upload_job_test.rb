require 'test_plugin_helper'
require 'foreman_tasks/test_helpers'

class QueueForUploadJobTest < ActiveSupport::TestCase
  include Dynflow::Testing::Factories
  include Dynflow::Testing::Assertions

  let(:organization) { FactoryBot.create(:organization) }
  let(:base_folder) { Dir.mktmpdir }
  let(:report_file) { 'test_report.tar.xz' }
  let(:report_path) { File.join(base_folder, report_file) }
  let(:uploads_folder) { ForemanInventoryUpload.uploads_folder }

  setup do
    # Stub additional settings that are accessed
    Setting.stubs(:[]).with(:content_default_http_proxy).returns(nil)
    Setting.stubs(:[]).with(:http_proxy).returns(nil)
    Setting.stubs(:[]).with("foreman_tasks_sync_task_timeout").returns(120)
    FileUtils.touch(report_path)
  end

  teardown do
    FileUtils.rm_rf(uploads_folder) if Dir.exist?(uploads_folder)
    FileUtils.remove_entry base_folder if Dir.exist?(base_folder)
  end

  test 'plan method sets up the job correctly and calls plan_upload_report' do
    # Mock plan_upload_report to verify it's called
    ForemanInventoryUpload::Async::QueueForUploadJob.any_instance.expects(:plan_upload_report).once

    action = create_and_plan_action(ForemanInventoryUpload::Async::QueueForUploadJob, base_folder, report_file, organization.id)
    run_action(action)
  end

  test 'run method processes file and moves it to uploads folder' do
    ForemanInventoryUpload::Async::QueueForUploadJob.any_instance.stubs(:plan_upload_report)

    enqueued = File.join(uploads_folder, report_file)
    ForemanInventoryUpload.expects(:log_inventory_report_saved).with(anything, enqueued)

    action = create_and_plan_action(ForemanInventoryUpload::Async::QueueForUploadJob, base_folder, report_file, organization.id)
    run_action(action)

    # Verify the file was moved
    refute File.exist?(report_path), "Original file should be moved"
    assert File.exist?(enqueued), "File should exist in uploads folder"
  end

  test 'creates necessary folders' do
    ForemanInventoryUpload::Async::QueueForUploadJob.any_instance.stubs(:plan_upload_report)

    action = create_and_plan_action(ForemanInventoryUpload::Async::QueueForUploadJob, base_folder, report_file, organization.id)
    run_action(action)

    # Verify the uploads folder was created
    assert Dir.exist?(uploads_folder), "Uploads folder should be created"
  end

  test 'queues an Active Storage report without a shared file path' do
    report = ForemanInventoryUpload::Report.create!(
      organization: organization,
      filename: report_file,
      sha256: Digest::SHA256.hexdigest('inventory')
    )
    report.archive.attach(io: StringIO.new('inventory'), filename: report_file)
    action = create_and_plan_action(
      ForemanInventoryUpload::Async::QueueForUploadJob,
      report.id,
      organization.id
    )
    assert_action_planned_with(action, ForemanInventoryUpload::Async::UploadReportDirectJob) do |arguments|
      source, org_id = arguments
      source[:report_id].is_a?(Dynflow::ExecutionPlan::OutputReference) && org_id == organization.id
    end
    action = run_action(action)

    assert_predicate report.reload, :uploading?
    assert_equal report.id, action.output[:report_id]
  end
end
