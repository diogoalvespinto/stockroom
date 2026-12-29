class PurgeExpiredSessionsJob < ApplicationJob
  def perform
    Session.expired.in_batches.delete_all
  end
end
