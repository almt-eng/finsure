import { Controller } from "@hotwired/stimulus";

// Reloads the page while a Fôlego spreadsheet import is being read by the AI.
export default class extends Controller {
  static values = { interval: { type: Number, default: 3000 } };

  connect() {
    this.timer = setTimeout(() => {
      window.Turbo ? window.Turbo.visit(window.location.href, { action: "replace" }) : window.location.reload();
    }, this.intervalValue);
  }

  disconnect() {
    clearTimeout(this.timer);
  }
}
