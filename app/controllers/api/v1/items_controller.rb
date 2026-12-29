module Api
  module V1
    class ItemsController < BaseController
      include CursorPagination

      def index
        last_seen = cursor_record(Item)
        items = Item.order(:sku)
        items = items.where("sku > ?", last_seen.sku) if last_seen

        render_records :items, items, ItemSerializer
      end
    end
  end
end
