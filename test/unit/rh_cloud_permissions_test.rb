require 'test_plugin_helper'
require 'unit/shared/access_permissions_test_base'

class RhCloudPermissionsTest < ActiveSupport::TestCase
  include AccessPermissionsTestBase

  check_routes(
    Rails.application.routes,
    [
      'insights_cloud/api/machine_telemetries/forward_request',
      'insights_cloud/api/machine_telemetries/branch_info',
      'insights_cloud/ui_requests/forward_public_request',
      'insights_cloud/ui_requests/apidoc',
      'insights_cloud/ui_requests/apidoc_asset',
    ],
    skip_patterns: [/^(?!foreman_inventory_upload|insights_cloud|.*rh_cloud).*/]
  ) # include only plugin paths
end
