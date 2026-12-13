import { Controller } from "@hotwired/stimulus"

const DEFENSE_CYCLE = ["", "R", "I", "V"]
const DEFENSE_NAMES = { R: "resistente", I: "imune", V: "vulnerável" }

// Experiment builder: adds/removes combatant cards per side from server-rendered
// <template>s (one per character or monster, each on one side only), marks the
// fields edited away from the sheet, and locks the count at 1 with a seed.
export default class extends Controller {
  static targets = ["seed", "count", "countHint", "template", "list", "picker", "card", "summary"]

  connect() {
    this.cardTargets.forEach((card) => this.refresh(card))
    this.toggleSeed()
    this.sync()
  }

  add(event) {
    const picker = event.currentTarget
    const template = this.templateTargets.find((t) => t.dataset.combatantId === picker.value)
    picker.value = ""
    if (!template) return

    const card = template.content.firstElementChild.cloneNode(true)
    card.querySelector("[data-side-input]").value = picker.dataset.side
    this.listTargets.find((list) => list.dataset.side === picker.dataset.side).append(card)
    this.refresh(card)
    this.sync()
    card.querySelector("input:not([type=hidden])").focus()
  }

  remove(event) {
    event.currentTarget.closest(".sim-card").remove()
    this.sync()
  }

  reset(event) {
    const card = event.currentTarget.closest(".sim-card")
    card.querySelectorAll("[data-blueprint]").forEach((input) => { input.value = input.dataset.blueprint })
    const max = card.querySelector("[name$='[max_hit_points]']")
    if (max) {
      card.querySelector("[name$='[current_hit_points]']").max = max.value
      card.querySelector("[data-max-suffix]").textContent = `/${max.value}`
    }
    this.refresh(card)
  }

  edited(event) {
    this.refresh(event.target.closest(".sim-card"))
  }

  // A resource's − / + : one less or one more, within 0 and the sheet's maximum.
  step(event) {
    const button = event.currentTarget
    const input = button.parentElement.querySelector("input")
    const value = (parseInt(input.value, 10) || 0) + Number(button.dataset.step)
    input.value = Math.max(0, Math.min(Number(input.max), value))
    this.refresh(button.closest(".sim-card"))
  }

  // A monster's starting HP follows its maximum while it is full; the maximum caps it.
  followMax(event) {
    const card = event.currentTarget.closest(".sim-card")
    const current = card.querySelector("[name$='[current_hit_points]']")
    const suffix = card.querySelector("[data-max-suffix]")
    if (current.value === suffix.textContent.slice(1)) current.value = event.currentTarget.value
    current.max = event.currentTarget.value
    suffix.textContent = `/${event.currentTarget.value}`
  }

  // "Rolar": every copy rolls its maximum HP in every simulation, so neither HP field is read.
  toggleRoll(event) {
    const card = event.currentTarget.closest(".sim-card")
    card.querySelector("[data-roll-input]").value = String(event.currentTarget.checked)
    this.refresh(card)
  }

  cycleDefense(event) {
    const chip = event.currentTarget.closest(".sim-chip")
    const input = chip.querySelector("[data-defense-input]")
    input.value = DEFENSE_CYCLE[(DEFENSE_CYCLE.indexOf(input.value) + 1) % DEFENSE_CYCLE.length]
    this.refresh(chip.closest(".sim-card"))
  }

  toggleSeed() {
    const seeded = this.seedTarget.value.trim() !== ""
    if (seeded && !this.countTarget.disabled) {
      this.previousCount = this.countTarget.value
      this.countTarget.value = 1
    } else if (!seeded && this.countTarget.disabled) {
      this.countTarget.value = this.previousCount || 1
    }
    this.countTarget.disabled = seeded
    this.countHintTarget.textContent = seeded ? "Travado em 1 com seed." : this.countHintTarget.dataset.default
    this.summarize()
  }

  // Edited markers, the per-card edit count and the defenses summary line.
  refresh(card) {
    let edits = 0
    card.querySelectorAll("[data-blueprint]").forEach((input) => {
      const edited = input.value !== input.dataset.blueprint
      input.closest("[data-field]").classList.toggle("is-edited", edited)
      if (edited) edits++
    })

    const badge = card.querySelector("[data-edit-count]")
    badge.textContent = edits === 1 ? "1 ajuste" : `${edits} ajustes`
    badge.hidden = edits === 0
    card.querySelector("[data-reset-button]").hidden = edits === 0

    const roll = card.querySelector("[data-roll-input]")
    if (roll) {
      const rolled = roll.value === "true"
      card.querySelector(".btn-check").checked = rolled
      card.querySelectorAll("[data-hit-points-input]").forEach((input) => { input.disabled = rolled })
    }

    const active = []
    card.querySelectorAll(".sim-chip").forEach((chip) => {
      const flag = chip.querySelector("[data-defense-input]").value
      const button = chip.querySelector("button")
      chip.querySelector("[data-flag]").textContent = flag
      chip.classList.toggle("is-active", flag !== "")
      button.setAttribute("aria-label", `${button.dataset.label}: ${flag ? DEFENSE_NAMES[flag] : "normal"}`)
      if (flag) active.push(`${flag} ${button.dataset.label}`)
    })
    card.querySelector("[data-defense-summary]").textContent = active.length ? active.join(" · ") : "nenhuma"
  }

  // Keeps the pickers, side counters and run summary in step with the cards on the page.
  sync() {
    const chosen = new Set(this.cardTargets.map((card) => card.dataset.combatantId))
    this.pickerTargets.forEach((picker) => {
      picker.querySelectorAll("option[value]:not([value=''])").forEach((option) => { option.disabled = chosen.has(option.value) })
    })
    this.listTargets.forEach((list) => {
      const count = this.combatantsIn(list)
      const label = this.element.querySelector(`[data-side-count="${list.dataset.side}"]`)
      label.textContent = count === 1 ? "1 combatente" : `${count} combatentes`
    })
    this.summarize()
  }

  summarize() {
    const [a, b] = this.listTargets.map((list) => this.combatantsIn(list))
    const runs = parseInt(this.countTarget.value, 10) || 0
    const simulations = runs === 1 ? "1 simulação" : `${runs} simulações`
    this.summaryTarget.textContent = a && b ? `${a} contra ${b} · ${simulations}` : "Os dois lados precisam de pelo menos um combatente"
  }

  // A monster counts its copies; while its quantity is blank or invalid, one.
  combatantsIn(list) {
    return Array.from(list.querySelectorAll(".sim-card")).reduce((total, card) => {
      const quantity = card.querySelector("[data-quantity-input]")
      return total + (quantity?.validity.valid ? quantity.valueAsNumber : 1)
    }, 0)
  }
}
