import { Controller } from "@hotwired/stimulus";

// Connects to data-controller="marzi-examples"
// Puts an example request into the widget request field.
export default class extends Controller {
  static targets = ["input"];

  fill(event) {
    this.inputTarget.value = event.params.request;
    this.inputTarget.focus();
  }
}
