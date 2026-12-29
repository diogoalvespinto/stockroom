class FlagExpiringLotsJob < ApplicationJob
  WINDOW_IN_DAYS = 30

  limits_concurrency to: 1, key: "flag_expiring_lots"

  def perform(on: Date.current)
    lots = ExpiringLotsReport.new(within_days: WINDOW_IN_DAYS, on: on).lots.where(expiry_alerted_at: nil).in_stock

    Lot.transaction do
      lot_ids = lots.fefo.ids
      next if lot_ids.empty?

      Lot.where(id: lot_ids).update_all(expiry_alerted_at: Time.current)
      User.find_each do |user|
        ExpiryMailer.with(user: user, lot_ids: lot_ids.first(ExpiryMailer::MOST_LOTS), total: lot_ids.size).expiring_soon.deliver_later
      end
    end
  end
end
