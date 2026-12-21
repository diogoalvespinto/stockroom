class AddRevokedAtToApiTokens < ActiveRecord::Migration[8.1]
  def change
    add_column :api_tokens, :revoked_at, :datetime
  end
end
