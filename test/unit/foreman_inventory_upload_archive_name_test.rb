require 'test_plugin_helper'

class ForemanInventoryUploadArchiveNameTest < ActiveSupport::TestCase
  test 'facts_archive_name is stable for the same organization and filter' do
    assert_equal 'report_for_1[id-53609].tar.xz', ForemanInventoryUpload.facts_archive_name(1, 'id=53609')
    assert_equal 'report_for_1.tar.xz', ForemanInventoryUpload.facts_archive_name(1, '')
  end

  test 'unique_facts_archive_name differs between calls for the same filter' do
    first = ForemanInventoryUpload.unique_facts_archive_name(1, 'id=53609')
    second = ForemanInventoryUpload.unique_facts_archive_name(1, 'id=53609')

    refute_equal first, second
    [first, second].each { |name| assert name.end_with?('.tar.xz') }
  end

  test 'canonical_archive_name strips the per-run token' do
    unique = ForemanInventoryUpload.unique_facts_archive_name(1, 'id=53609')

    assert_equal 'report_for_1[id-53609].tar.xz', ForemanInventoryUpload.canonical_archive_name(unique)
  end

  test 'canonical_archive_name leaves names without a token untouched' do
    assert_equal 'report_for_1.tar.xz', ForemanInventoryUpload.canonical_archive_name('report_for_1.tar.xz')
    assert_equal 'report_for_1[id-53609].tar.xz',
      ForemanInventoryUpload.canonical_archive_name('report_for_1[id-53609].tar.xz')
  end

  test 'canonical_archive_name keeps filters that parameterize to double dashes' do
    name = ForemanInventoryUpload.facts_archive_name(1, 'name~prod--web')

    assert_equal name, ForemanInventoryUpload.canonical_archive_name(name)
  end
end
