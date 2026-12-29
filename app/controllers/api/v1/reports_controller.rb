module Api
  module V1
    class ReportsController < BaseController
      include CursorPagination

      def expiring_lots
        days = Integer(params.fetch(:days, ExpiringLotsReport::DEFAULT_WINDOW).to_s, 10, exception: false)
        unless days&.between?(1, 365)
          return render_error :bad_request, "invalid_parameter", "days must be a whole number between 1 and 365"
        end

        report = ExpiringLotsReport.new(within_days: days)
        page = report.after(expiring_position)
        render json: {
          within_days: days,
          lots: page.rows.map { |row| StockRowSerializer.new(row, days_left: report.days_left(row.lot)) },
          next_cursor: next_cursor(page.next_after)
        }
      end

      def below_reorder_level
        rows = BelowReorderLevelReport.new.rows

        render json: {
          items: rows.map do |row|
            { item: ItemSerializer.new(row.item).as_json, usable_quantity: row.usable_quantity, shortfall: row.shortfall }
          end
        }
      end

      private
        def expiring_position
          warehouse_id, lot_id = cursor_ids(2)
          return unless lot_id

          expiry_date = Lot.where(id: lot_id).pick(:expiry_date) || raise(InvalidCursor)
          [ expiry_date, lot_id, warehouse_id ]
        end
    end
  end
end
