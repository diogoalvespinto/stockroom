module Stock
  class Receive < Operation
    def initialize(item:, warehouse:, lot_number:, quantity:, user:, expiry_date: nil)
      @item = item
      @warehouse = warehouse
      @lot_number = lot_number
      @quantity = quantity
      @user = user
      @expiry_date = expiry_date
    end

    def call
      quantity = positive_quantity(@quantity)
      expiry_date = parse_expiry_date

      StockMovement.transaction do
        lot = find_or_create_lot(expiry_date)
        raise ExpiryMismatch, lot unless lot.expiry_date == expiry_date

        StockMovement.create!(lot: lot, warehouse: @warehouse, user: @user, kind: :receipt, quantity: quantity)
      end
    end

    private
      def parse_expiry_date
        return if @expiry_date.blank?
        raise Date::Error unless @expiry_date.to_s.match?(/\A\d{4}-\d{2}-\d{2}\z/)

        Date.iso8601(@expiry_date.to_s)
      rescue Date::Error
        raise InvalidRequest, "Expiry date must be a valid date in the YYYY-MM-DD format"
      end

      def find_or_create_lot(expiry_date)
        Lot.transaction(requires_new: true) do
          @item.lots.find_or_create_by!(lot_number: @lot_number) { |lot| lot.expiry_date = expiry_date }
        end
      rescue ActiveRecord::RecordNotUnique
        retry
      rescue ActiveRecord::RecordInvalid => error
        raise unless error.record.errors.of_kind?(:lot_number, :taken)

        retry
      end
  end
end
