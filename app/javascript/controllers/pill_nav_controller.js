import { Controller } from "@hotwired/stimulus";
import { animate } from "motion";

// The floating mobile pill. It is kept across Turbo visits, so a tapped tab
// becomes the active capsule at once, gliding there while the page loads,
// and every later visit (back, forward, links elsewhere) re-syncs the active
// tab from the URL with the same rule as ApplicationHelper#page_active?.
export default class extends Controller {
  static targets = ["tab", "icon", "label"];
  static classes = ["active", "inactive", "labelActive", "labelInactive"];

  connect() {
    this.sync = this.sync.bind(this);
    document.addEventListener("turbo:load", this.sync);
  }

  disconnect() {
    document.removeEventListener("turbo:load", this.sync);
  }

  select(event) {
    if (event.metaKey || event.ctrlKey || event.shiftKey || event.altKey)
      return;
    this.activate(event.currentTarget, { celebrate: true });
  }

  sync() {
    const path = window.location.pathname;
    const matches = this.tabTargets.filter((tab) => {
      const tabPath = new URL(tab.href).pathname;
      return tabPath === path || (tabPath !== "/" && path.startsWith(tabPath));
    });
    const longest = (a, b) =>
      new URL(b.href).pathname.length - new URL(a.href).pathname.length;
    this.activate(matches.sort(longest)[0], { celebrate: false });
  }

  activate(target, { celebrate }) {
    const reduceMotion = window.matchMedia(
      "(prefers-reduced-motion: reduce)",
    ).matches;

    for (const tab of this.tabTargets) {
      const on = tab === target;
      if (on === (tab.getAttribute("aria-current") === "page")) continue;

      tab.classList.remove(...(on ? this.inactiveClasses : this.activeClasses));
      tab.classList.add(...(on ? this.activeClasses : this.inactiveClasses));
      if (on) tab.setAttribute("aria-current", "page");
      else tab.removeAttribute("aria-current");

      const label = tab.querySelector("[data-pill-nav-target='label']");
      label.classList.remove(
        ...(on ? this.labelInactiveClasses : this.labelActiveClasses),
      );
      label.classList.add(
        ...(on ? this.labelActiveClasses : this.labelInactiveClasses),
      );

      if (on && celebrate && !reduceMotion) {
        const icon = tab.querySelector("[data-pill-nav-target='icon']");
        animate(
          icon,
          { scale: [0.8, 1.15, 1], rotate: [0, -8, 0] },
          { duration: 0.45, ease: [0.22, 1, 0.36, 1] },
        );
        animate(
          label,
          { opacity: [0, 1], x: [-6, 0] },
          { duration: 0.3, delay: 0.08, ease: "easeOut" },
        );
      }
    }
  }
}
