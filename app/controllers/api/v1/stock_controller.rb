module Api
  module V1
    class StockController < BaseController
      include CursorPagination

      def index
        warehouse = Warehouse.find(params[:warehouse_id]) if params[:warehouse_id].present?
        page = StockOnHandReport.new(warehouse: warehouse).after(cursor_ids(2))

        render json: {
          stock: page.rows.map { |row| StockRowSerializer.new(row) },
          next_cursor: next_cursor(page.next_after)
        }
      end
    end
  end
end
