class AddFilterKeyToInventoryUploadReports < ActiveRecord::Migration[7.0]
  def change
    add_column :foreman_inventory_upload_reports, :filter_key, :string, limit: 64
    add_index :foreman_inventory_upload_reports,
      [:organization_id, :filter_key, :created_at],
      name: :index_inventory_reports_on_organization_filter_and_created_at
  end
end
