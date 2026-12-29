class AddIndexOnLotsExpiryDate < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  def change
    add_index :lots, %i[expiry_date id], algorithm: :concurrently
  end
end
