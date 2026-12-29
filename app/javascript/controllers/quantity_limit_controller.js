import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["warehouse", "quantity"]
  static values = { most: Number }

  connect() {
    this.update()
  }

  update() {
    const stock = Number(this.warehouseTarget.selectedOptions[0]?.dataset.stock ?? this.mostValue)
    this.quantityTarget.max = Math.min(stock, this.mostValue)
  }
}
