import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["detail", "chevron"]

  toggle() {
    const isHidden = this.detailTarget.classList.toggle("d-none")
    this.chevronTarget.textContent = isHidden ? "▸" : "▾"
    this.chevronTarget.classList.toggle("text-primary", !isHidden)
  }
}
