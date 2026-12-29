module Stock
  class Operation
    MAX_QUANTITY = 1_000_000

    def self.call(...)
      new(...).call
    end

    private
      def whole_number(value)
        digits = value.to_s.strip
        digits.to_i if digits.match?(/\A[+-]?\d+\z/)
      end

      def positive_quantity(value)
        quantity = whole_number(value)
        raise InvalidRequest, "Quantity must be a positive whole number" unless quantity&.positive?

        within_limit(quantity)
      end

      def within_limit(quantity)
        raise InvalidRequest, "Quantity cannot exceed #{MAX_QUANTITY}" if quantity.abs > MAX_QUANTITY

        quantity
      end

      def reserve(lot, warehouse, quantity)
        lot.lock!
        available = StockMovement.balance(warehouse: warehouse, lot: lot)
        raise InsufficientStock.new(requested: quantity, available: available) if available < quantity
      end
  end
end
