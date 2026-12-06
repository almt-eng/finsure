import { Controller } from "@hotwired/stimulus";
import { animate, stagger } from "motion";

// Pila auth screens: the logo capsule gently pulses and the content rises in.
// Everything is visible in the HTML by default, so a slow or failed script
// never hides the form, and nothing moves for users who prefer reduced motion.
export default class extends Controller {
  static targets = ["logo", "reveal"];

  connect() {
    if (window.matchMedia("(prefers-reduced-motion: reduce)").matches) return;

    this.animations = [];

    if (this.revealTargets.length > 0) {
      this.animations.push(
        animate(
          this.revealTargets,
          { opacity: [0, 1], y: [12, 0] },
          { duration: 0.6, delay: stagger(0.12), ease: [0.22, 1, 0.36, 1] },
        ),
      );
    }

    if (this.hasLogoTarget) {
      this.animations.push(
        animate(
          this.logoTarget,
          { scale: [0.94, 1.05, 0.94] },
          { duration: 5, ease: "easeInOut", repeat: Number.POSITIVE_INFINITY },
        ),
      );
    }
  }

  disconnect() {
    for (const animation of this.animations || []) animation.stop();
    this.animations = [];
  }
}
