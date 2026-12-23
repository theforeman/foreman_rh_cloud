class RemoveCloudConnectorRbac < ActiveRecord::Migration[7.0]
  def up
    Role.where(name: 'Cloud Connector').destroy_all
    Permission.where(name: 'dispatch_cloud_requests').destroy_all
    Setting.where(name: 'rhc_instance_id').destroy_all
  end

  def down
    # The removed role, permission, and setting have no replacement.
  end
end
