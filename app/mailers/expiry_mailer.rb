class ExpiryMailer < ApplicationMailer
  MOST_LOTS = 50

  def expiring_soon
    @lots = Lot.where(id: params[:lot_ids]).includes(:item).fefo
    @total = params[:total]

    mail to: params[:user].email_address,
      subject: "#{@total} #{"lot".pluralize(@total)} #{@total == 1 ? "expires" : "expire"} within #{FlagExpiringLotsJob::WINDOW_IN_DAYS} days"
  end
end
