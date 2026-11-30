import { Controller } from "@hotwired/stimulus";

// Reloads the page while the AI works in the background (spreadsheet import, adjustments).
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
