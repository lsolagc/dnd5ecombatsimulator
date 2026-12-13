import { Controller } from "@hotwired/stimulus"

// A native popover opened just below the button that opens it, left-aligned with it and kept on screen,
// instead of the browser's default (the center of the viewport, which reads as a modal).
export default class extends Controller {
  place(event) {
    if (event.newState !== "open") return

    const button = document.querySelector(`[popovertarget="${this.element.id}"]`)
    const box = button.getBoundingClientRect()
    const width = this.element.offsetWidth || 320
    this.element.style.top = `${box.bottom + window.scrollY + 6}px`
    this.element.style.left = `${Math.max(8, Math.min(box.left, document.documentElement.clientWidth - width - 8)) + window.scrollX}px`
  }
}
