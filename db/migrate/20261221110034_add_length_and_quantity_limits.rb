class AddLengthAndQuantityLimits < ActiveRecord::Migration[8.1]
  def change
    add_check_constraint :stock_movements, "abs(quantity) <= 1000000",
      name: "stock_movements_quantity_within_limit", validate: false
    add_check_constraint :stock_movements, "char_length(reason) <= 500",
      name: "stock_movements_reason_length", validate: false
    add_check_constraint :lots, "char_length(lot_number) <= 50", name: "lots_lot_number_length", validate: false
    add_check_constraint :api_tokens, "char_length(name) <= 100", name: "api_tokens_name_length"
  end
end
