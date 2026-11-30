import { Controller } from "@hotwired/stimulus";

// Fôlego forecast on a phone: one month card at a time, stepped with the
// arrows. Every card is rendered server-side; this only toggles which shows.
export default class extends Controller {
  static targets = ["month", "label"];

  connect() {
    this.index = 0;
  }

  next() {
    this.show(Math.min(this.index + 1, this.monthTargets.length - 1));
  }

  prev() {
    this.show(Math.max(this.index - 1, 0));
  }

  show(index) {
    this.index = index;
    this.monthTargets.forEach((element, i) => {
      element.classList.toggle("hidden", i !== index);
    });
    this.labelTarget.textContent = this.monthTargets[index].dataset.label;
  }
}
