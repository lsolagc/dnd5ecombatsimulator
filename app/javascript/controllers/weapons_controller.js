import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["list", "template", "row"]

  add() {
    this.listTarget.insertAdjacentHTML("beforeend", this.templateTarget.innerHTML.replace(/NEW_WEAPON/g, Date.now()))
  }

  // Rails skips a new row marked for destruction and deletes a saved one.
  remove(event) {
    const row = event.target.closest("[data-weapons-target='row']")
    row.querySelector("[data-weapons-destroy]").value = "1"
    row.hidden = true
  }
}
