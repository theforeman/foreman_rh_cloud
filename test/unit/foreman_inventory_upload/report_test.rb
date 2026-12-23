require 'test_plugin_helper'

class InventoryArchiveReportTest < ActiveSupport::TestCase
  let(:organization) { FactoryBot.create(:organization) }

  test 'stores an inventory archive with Active Storage' do
    report = ForemanInventoryUpload::Report.create!(
      organization: organization,
      filename: 'inventory.tar.xz',
      sha256: Digest::SHA256.hexdigest('inventory')
    )

    report.archive.attach(
      io: StringIO.new('inventory'),
      filename: report.filename,
      content_type: 'application/x-xz'
    )

    assert report.archive.attached?
    assert_equal 'inventory', report.archive.download
    assert_predicate report, :generated?
  end

  test 'orders the newest report first' do
    older = ForemanInventoryUpload::Report.create!(
      organization: organization,
      filename: 'older.tar.xz',
      sha256: Digest::SHA256.hexdigest('older'),
      created_at: 1.hour.ago
    )
    newer = ForemanInventoryUpload::Report.create!(
      organization: organization,
      filename: 'newer.tar.xz',
      sha256: Digest::SHA256.hexdigest('newer')
    )

    assert_equal [newer, older], ForemanInventoryUpload::Report.latest_first.to_a
  end

  test 'retention protects resumable tasks and keeps the latest report' do
    key = ForemanInventoryUpload::Report.filter_key_for(nil)
    older = ForemanInventoryUpload::Report.create!(organization: organization, filename: 'old.tar.xz', sha256: 'old', filter_key: key, created_at: 1.hour.ago, execution_plan_uuid: 'old-plan')
    newer = ForemanInventoryUpload::Report.create!(organization: organization, filename: 'new.tar.xz', sha256: 'new', filter_key: key, execution_plan_uuid: 'new-plan')
    tasks = stub
    tasks.stubs(:exists?).returns(false).then.returns(true)
    ForemanTasks::Task.stubs(:where).with(external_id: 'old-plan', state: 'stopped').returns(tasks)

    ForemanInventoryUpload::Report.prune_completed!(organization.id, key)
    assert ForemanInventoryUpload::Report.exists?(older.id)
    ForemanInventoryUpload::Report.prune_completed!(organization.id, key)
    refute ForemanInventoryUpload::Report.exists?(older.id)
    assert ForemanInventoryUpload::Report.exists?(newer.id)
  end

  test 'same filename does not group different filters or an unknown legacy filter' do
    first_filter = 'name = a'
    other_filter = 'name ~ a'
    filename = ForemanInventoryUpload.facts_archive_name(organization.id, first_filter)
    assert_equal filename, ForemanInventoryUpload.facts_archive_name(organization.id, other_filter)
    first_key = ForemanInventoryUpload::Report.filter_key_for(first_filter)
    other_key = ForemanInventoryUpload::Report.filter_key_for(other_filter)
    assert_not_equal first_key, other_key

    attributes = { organization: organization, filename: filename, sha256: 'test', created_at: 1.hour.ago }
    older_same = ForemanInventoryUpload::Report.create!(**attributes, filter_key: first_key, execution_plan_uuid: 'same-stopped')
    older_other = ForemanInventoryUpload::Report.create!(**attributes, filter_key: other_key, execution_plan_uuid: 'other-stopped')
    legacy = ForemanInventoryUpload::Report.create!(**attributes, legacy_path: '/legacy/report.tar.xz', legacy_cleaned_at: 1.minute.ago)
    latest_same = ForemanInventoryUpload::Report.create!(**attributes.merge(created_at: Time.current), filter_key: first_key)
    ForemanTasks::Task.expects(:where).with(external_id: 'same-stopped', state: 'stopped').returns(stub(exists?: true))

    ForemanInventoryUpload::Report.prune_completed!(organization.id, first_key)
    ForemanInventoryUpload::Report.prune_completed!(organization.id, nil)
    refute ForemanInventoryUpload::Report.exists?(older_same.id)
    assert ForemanInventoryUpload::Report.exists?(older_other.id)
    assert ForemanInventoryUpload::Report.exists?(legacy.id)
    assert ForemanInventoryUpload::Report.exists?(latest_same.id)
  end

  test 'cleaned legacy imports with a known filter key can be pruned' do
    key = ForemanInventoryUpload::Report.filter_key_for(nil)
    older = ForemanInventoryUpload::Report.create!(organization: organization, filename: 'same.tar.xz', sha256: 'old', filter_key: key, created_at: 1.hour.ago, legacy_path: '/legacy/report.tar.xz', legacy_cleaned_at: 1.minute.ago)
    newer = ForemanInventoryUpload::Report.create!(organization: organization, filename: 'same.tar.xz', sha256: 'new', filter_key: key)
    ForemanInventoryUpload::Report.prune_completed!(organization.id, key)
    refute ForemanInventoryUpload::Report.exists?(older.id)
    assert ForemanInventoryUpload::Report.exists?(newer.id)
  end
end
