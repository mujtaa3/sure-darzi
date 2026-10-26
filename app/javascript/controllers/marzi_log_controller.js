import { Controller } from "@hotwired/stimulus";

// Connects to data-controller="marzi-log" on a marzi widget's section.
// The menu item lives in the section header and the log in the widget's slot,
// which is reached as an outlet.
export default class extends Controller {
  static outlets = ["marzi-widget"];

  toggle() {
    if (this.hasMarziWidgetOutlet) this.marziWidgetOutlet.toggleLog();
  }
}
