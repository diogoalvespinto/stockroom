module Api
  module V1
    class LotsController < BaseController
      include CursorPagination

      def index
        item_lots = Item.find(params[:item_id]).lots
        last_seen = cursor_record(item_lots)
        lots = item_lots.fefo
        lots = lots.fefo_after(last_seen) if last_seen

        render_records :lots, lots, LotSerializer
      end
    end
  end
end
