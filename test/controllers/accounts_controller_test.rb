require 'test_plugin_helper'
require 'foreman_tasks/test_helpers'
require "#{ForemanTasks::Engine.root}/test/support/dummy_dynflow_action"

class AccountsControllerTest < ActionController::TestCase
  tests ForemanInventoryUpload::AccountsController

  include FolderIsolation
  include ForemanTasks::TestHelpers::WithInThreadExecutor

  def report_action(org, uploaded:, generation_state: :success, upload_state: :success)
    generation = stub(run_step: stub(state: generation_state))
    upload = stub(run_step: stub(state: upload_state))
    action = stub(input: { organization_id: org.id, upload: true }, uploaded?: uploaded, report_file_path: "/reports/#{org.id}")
    action.stubs(:all_planned_actions).with(ForemanInventoryUpload::Async::GenerateHostReport).returns([generation])
    action.stubs(:all_planned_actions).with(ForemanInventoryUpload::Async::UploadReportDirectJob).returns([upload])
    action
  end

  def linked_task(label, organizations, started_at: Time.current, state: 'stopped', result: 'success')
    task = FactoryBot.create(:dynflow_task, label: label, started_at: started_at, state: state, result: result)
    organizations.each { |org| ForemanTasks::Link.link!(org, task) }
    task
  end

  def account_for(org)
    get :index, session: set_session_user
    assert_response :success
    JSON.parse(response.body).fetch('accounts').fetch(org.name)
  end

  test 'scheduled task reports the matching organization and links to its parent' do
    org = FactoryBot.create(:organization)
    other = FactoryBot.create(:organization)
    task = linked_task(ForemanInventoryUpload::Async::GenerateAllReportsJob.name, [org, other])
    first = report_action(org, uploaded: true)
    second = report_action(other, uploaded: false, upload_state: :error)
    parent = stub
    parent.stubs(:all_planned_actions).with(ForemanInventoryUpload::Async::HostInventoryReportJob).returns([first, second])
    ForemanTasks::Task::DynflowTask.any_instance.stubs(:main_action).returns(parent)

    get :index, session: set_session_user
    assert_response :success
    accounts = JSON.parse(response.body).fetch('accounts')
    assert_equal task.id, accounts[org.name]['generate_task']['id']
    assert accounts[org.name]['generate_task']['uploaded']
    assert_equal "/reports/#{org.id}", accounts[org.name]['generate_task']['report_file_path']
    assert_equal 'success', accounts[org.name]['uploaded_status']
    assert_equal task.id, accounts[other.name]['generate_task']['id']
    refute accounts[other.name]['generate_task']['uploaded']
    assert_equal 'error', accounts[other.name]['uploaded_status']
  end

  test 'scheduled task without an organization report does not hide an older manual task' do
    org = FactoryBot.create(:organization)
    manual = linked_task(ForemanInventoryUpload::Async::HostInventoryReportJob.name, [org], started_at: 2.hours.ago)
    linked_task(ForemanInventoryUpload::Async::GenerateAllReportsJob.name, [org], started_at: 1.hour.ago)
    action = report_action(org, uploaded: true)
    action.stubs(:all_planned_actions).with(ForemanInventoryUpload::Async::HostInventoryReportJob).returns([])
    ForemanTasks::Task::DynflowTask.any_instance.stubs(:main_action).returns(action)

    assert_equal manual.id, account_for(org)['generate_task']['id']
  end

  test 'future scheduled task does not hide a completed report' do
    org = FactoryBot.create(:organization)
    manual = linked_task(ForemanInventoryUpload::Async::HostInventoryReportJob.name, [org], started_at: 1.hour.ago)
    linked_task(ForemanInventoryUpload::Async::GenerateAllReportsJob.name, [org], started_at: nil, state: 'scheduled', result: 'pending')
    ForemanTasks::Task::DynflowTask.any_instance.stubs(:main_action).returns(report_action(org, uploaded: true))

    assert_equal manual.id, account_for(org)['generate_task']['id']
  end

  test 'newer scheduled report wins over an older manual report' do
    org = FactoryBot.create(:organization)
    linked_task(ForemanInventoryUpload::Async::HostInventoryReportJob.name, [org], started_at: 2.hours.ago)
    scheduled = linked_task(ForemanInventoryUpload::Async::GenerateAllReportsJob.name, [org], started_at: 1.hour.ago)
    report = report_action(org, uploaded: true)
    parent = stub
    parent.stubs(:all_planned_actions).with(ForemanInventoryUpload::Async::HostInventoryReportJob).returns([report])
    ForemanTasks::Task::DynflowTask.any_instance.stubs(:main_action).returns(parent)

    assert_equal scheduled.id, account_for(org)['generate_task']['id']
  end

  test 'newer manual report wins over an older scheduled report' do
    org = FactoryBot.create(:organization)
    linked_task(ForemanInventoryUpload::Async::GenerateAllReportsJob.name, [org], started_at: 2.hours.ago)
    manual = linked_task(ForemanInventoryUpload::Async::HostInventoryReportJob.name, [org], started_at: 1.hour.ago)
    ForemanTasks::Task::DynflowTask.any_instance.stubs(:main_action).returns(report_action(org, uploaded: true))

    account = account_for(org)
    assert_equal manual.id, account['generate_task']['id']
    assert account['generate_task']['uploaded']
  end

  test 'successful upload remains successful when the parent fails later' do
    org = FactoryBot.create(:organization)
    linked_task(ForemanInventoryUpload::Async::GenerateAllReportsJob.name, [org], result: 'error')
    report = report_action(org, uploaded: true)
    parent = stub
    parent.stubs(:all_planned_actions).with(ForemanInventoryUpload::Async::HostInventoryReportJob).returns([report])
    ForemanTasks::Task::DynflowTask.any_instance.stubs(:main_action).returns(parent)

    account = account_for(org)
    assert_equal 'success', account['generated_status']
    assert_equal 'success', account['uploaded_status']
    assert account['generate_task']['uploaded']
  end

  test 'skipped upload is not reported as successful' do
    org = FactoryBot.create(:organization)
    linked_task(ForemanInventoryUpload::Async::GenerateAllReportsJob.name, [org])
    report = report_action(org, uploaded: false)
    parent = stub
    parent.stubs(:all_planned_actions).with(ForemanInventoryUpload::Async::HostInventoryReportJob).returns([report])
    ForemanTasks::Task::DynflowTask.any_instance.stubs(:main_action).returns(parent)

    account = account_for(org)
    assert_equal 'unknown', account['uploaded_status']
    refute account['generate_task']['uploaded']
  end

  test 'scheduled parent without a report for the organization remains empty' do
    org = FactoryBot.create(:organization)
    linked_task(ForemanInventoryUpload::Async::GenerateAllReportsJob.name, [org])
    parent = stub
    parent.stubs(:all_planned_actions).with(ForemanInventoryUpload::Async::HostInventoryReportJob).returns([])
    ForemanTasks::Task::DynflowTask.any_instance.stubs(:main_action).returns(parent)

    assert_nil account_for(org)['generate_task']
  end

  test 'generation failure is scoped to the organization report action' do
    org = FactoryBot.create(:organization)
    linked_task(ForemanInventoryUpload::Async::GenerateAllReportsJob.name, [org], result: 'error')
    report = report_action(org, uploaded: false, generation_state: :error, upload_state: :skipped)
    parent = stub
    parent.stubs(:all_planned_actions).with(ForemanInventoryUpload::Async::HostInventoryReportJob).returns([report])
    ForemanTasks::Task::DynflowTask.any_instance.stubs(:main_action).returns(parent)

    account = account_for(org)
    assert_equal 'error', account['generated_status']
    assert_equal 'unknown', account['uploaded_status']
  end

  test 'missing scheduled execution plan does not hide older manual report' do
    org = FactoryBot.create(:organization)
    manual = linked_task(ForemanInventoryUpload::Async::HostInventoryReportJob.name, [org], started_at: 2.hours.ago)
    linked_task(ForemanInventoryUpload::Async::GenerateAllReportsJob.name, [org], started_at: 1.hour.ago)
    ForemanTasks::Task::DynflowTask.any_instance.stubs(:main_action).returns(nil)

    assert_equal manual.id, account_for(org)['generate_task']['id']
  end

  test 'Returns statuses for each organization' do
    test_org = FactoryBot.create(:organization)

    get :index, session: set_session_user

    assert_response :success
    actual = JSON.parse(response.body)
    assert actual['accounts'].key?(test_org.name)
    actual_account = actual['accounts'][test_org.name]

    # Verify the response structure
    assert_includes actual_account.keys, 'generated_status'
    assert_includes actual_account.keys, 'uploaded_status'
    assert_includes actual_account.keys, 'generate_task'
    assert_includes actual_account.keys, 'report_file_paths'
    assert_equal test_org.id, actual_account['id']
  end
end
