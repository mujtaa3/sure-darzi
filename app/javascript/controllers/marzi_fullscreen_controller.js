import { Controller } from "@hotwired/stimulus";

// Connects to data-controller="marzi-fullscreen" on a marzi widget's section.
//
// Opens the section over the app, and from there in the browser's own full
// screen. The section never moves in the page, because moving an iframe
// reloads it; that is also why this is not a <dialog>. While open, the section
// is fixed in place, cannot be dragged, and Turbo's morph refresh skips it.
const OPEN_STYLE = {
  position: "fixed",
  inset: "1.5rem",
  "z-index": "50",
  margin: "0",
  display: "flex",
  "flex-direction": "column",
  transition: "none",
};
const CONTENT_STYLE = { flex: "1 1 auto", "min-height": "0" };
const INLINE_ONLY_CONTROLS = [
  "[data-dashboard-section-target='button']",
  "[data-controller~='dashboard-widget-size']",
  "button.cursor-grab",
].join(",");

export default class extends Controller {
  static targets = [
    "openButton",
    "openControls",
    "closeButton",
    "fullscreenButton",
  ];

  initialize() {
    this.onKeydown = this.onKeydown.bind(this);
    this.onBeforeMorph = this.onBeforeMorph.bind(this);
    this.onFullscreenChange = this.onFullscreenChange.bind(this);
  }

  disconnect() {
    this.close();
  }

  open() {
    if (this.backdrop) return;
    const section = this.element;
    this.content = section.querySelector(
      "[data-dashboard-section-target='content']",
    );
    this.saved = {
      draggable: section.getAttribute("draggable"),
      height: section.style.getPropertyValue("--dash-widget-h"),
      contentHidden: this.content?.classList.contains("hidden"),
    };

    this.backdrop = document.createElement("div");
    this.backdrop.className = "fixed inset-0 z-40 bg-overlay backdrop-blur-sm";
    this.backdrop.addEventListener("click", () => this.close());
    document.body.append(this.backdrop);

    section.setAttribute("draggable", "false");
    for (const [name, value] of Object.entries(OPEN_STYLE)) {
      section.style.setProperty(name, value);
    }
    section.style.setProperty("--dash-widget-h", "100%");
    if (this.content) {
      this.content.classList.remove("hidden");
      for (const [name, value] of Object.entries(CONTENT_STYLE)) {
        this.content.style.setProperty(name, value);
      }
    }

    this.showControls(true);
    document.addEventListener("keydown", this.onKeydown);
    document.addEventListener("turbo:before-morph-element", this.onBeforeMorph);
    document.addEventListener("fullscreenchange", this.onFullscreenChange);
    this.closeButtonTarget.focus();
  }

  close() {
    if (!this.backdrop) return;
    if (document.fullscreenElement === this.element) {
      document.exitFullscreen().catch(() => {});
    }
    this.backdrop.remove();
    this.backdrop = null;

    const section = this.element;
    for (const name of Object.keys(OPEN_STYLE)) {
      section.style.removeProperty(name);
    }
    if (this.saved.height) {
      section.style.setProperty("--dash-widget-h", this.saved.height);
    } else {
      section.style.removeProperty("--dash-widget-h");
    }
    if (this.saved.draggable === null) {
      section.removeAttribute("draggable");
    } else {
      section.setAttribute("draggable", this.saved.draggable);
    }
    if (this.content) {
      for (const name of Object.keys(CONTENT_STYLE)) {
        this.content.style.removeProperty(name);
      }
      if (this.saved.contentHidden) this.content.classList.add("hidden");
    }

    this.showControls(false);
    document.removeEventListener("keydown", this.onKeydown);
    document.removeEventListener(
      "turbo:before-morph-element",
      this.onBeforeMorph,
    );
    document.removeEventListener("fullscreenchange", this.onFullscreenChange);
    if (this.element.isConnected) this.openButtonTarget.focus();
  }

  toggleFullscreen() {
    if (document.fullscreenElement === this.element) {
      document.exitFullscreen().catch(() => {});
    } else {
      this.element.requestFullscreen?.().catch(() => {});
    }
  }

  // Inside the browser's full screen, Escape belongs to the browser. Focus in
  // the widget's frame keeps keys from reaching this page at all; the close
  // button and the backdrop always work.
  onKeydown(event) {
    if (event.key !== "Escape" || document.fullscreenElement) return;
    event.preventDefault();
    this.close();
  }

  // A morph refresh would reset the section's styles and attributes.
  onBeforeMorph(event) {
    if (event.target === this.element) event.preventDefault();
  }

  onFullscreenChange() {
    this.fullscreenButtonTarget.setAttribute(
      "aria-pressed",
      String(document.fullscreenElement === this.element),
    );
  }

  // The `hidden` attribute, not the class: these buttons carry their own
  // display classes. Collapse, size and drag do nothing useful while open.
  showControls(open) {
    const inline = this.element.querySelectorAll(INLINE_ONLY_CONTROLS);
    for (const control of [this.openButtonTarget, ...inline]) {
      control.toggleAttribute("hidden", open);
    }
    this.openButtonTarget.setAttribute("aria-expanded", String(open));
    this.openControlsTarget.toggleAttribute("hidden", !open);
  }
}
