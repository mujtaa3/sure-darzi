import { Controller } from "@hotwired/stimulus";

// Connects to data-controller="marzi-widget"
//
// Runs one approved marzi widget in its dashboard section. A model wrote the
// widget's HTML, so it runs only inside darzi's sandboxed frame. It reaches data
// only through `darzi.call`, which this controller answers by fetching the
// widget's own capability routes; the server checks each grant again.
//
// Each widget gets its own runtime that registers only its granted
// capabilities, because in darzi 0.1.0 every registered capability is callable
// by every widget of that runtime.

// Sure's tokens, read from the page and given to every widget as CSS variables.
const THEME_TOKENS = {
  "--sure-bg": "--color-container",
  "--sure-bg-inset": "--color-container-inset",
  "--sure-text": "--utility-text-primary",
  "--sure-text-secondary": "--utility-text-secondary",
  "--sure-text-subdued": "--utility-text-subdued",
  "--sure-border": "--utility-border-secondary",
  "--sure-success": "--color-success",
  "--sure-destructive": "--color-destructive",
  "--sure-warning": "--color-warning",
  "--sure-font": "--font-sans",
  "--sure-font-mono": "--font-mono",
};
const CHART_TOKENS = [
  "--color-blue-500",
  "--color-green-500",
  "--color-orange-500",
  "--color-violet-500",
  "--color-cyan-500",
  "--color-pink-500",
  "--color-yellow-500",
  "--color-indigo-500",
];
const SCALAR_TYPES = ["string", "number", "boolean"];
const LOG_LIMIT = 100;
// A script error this soon after a refused call is likely the refusal's
// result, not a bug in the widget's code, so no repair is offered for it.
const REFUSAL_GRACE_MS = 5000;

// Library and font downloads, shared by all widgets on the page.
const downloads = new Map();

function download(url, read) {
  const key = `${read}:${url}`;
  if (!downloads.has(key)) {
    const pending = fetch(url, { redirect: "error" })
      .then((response) => {
        if (!response.ok) throw new Error(`${url}: HTTP ${response.status}`);
        return read === "text" ? response.text() : response.blob();
      })
      .then((body) => (read === "text" ? body : dataUrl(body)))
      .catch((error) => {
        downloads.delete(key);
        throw error;
      });
    downloads.set(key, pending);
  }
  return downloads.get(key);
}

function dataUrl(blob) {
  return new Promise((resolve, reject) => {
    const reader = new FileReader();
    reader.onload = () => resolve(reader.result);
    reader.onerror = () => reject(reader.error);
    reader.readAsDataURL(blob);
  });
}

// The `theme` library: Sure's current colours and font as CSS variables, base
// styles that match a dashboard card, and the same values as `window.sureTheme`.
function themeSource(fontUrl) {
  const root = getComputedStyle(document.documentElement);
  const read = (name) =>
    root
      .getPropertyValue(name)
      .trim()
      .replace(/[;{}<>]/g, "");
  const dark = document.documentElement.getAttribute("data-theme") === "dark";
  const colors = {};
  for (const [name, token] of Object.entries(THEME_TOKENS)) {
    colors[name] = read(token);
  }
  const palette = CHART_TOKENS.map(read).filter(Boolean);
  const variables = [
    ...Object.entries(colors).map(([name, value]) => `${name}:${value}`),
    ...palette.map((value, index) => `--sure-chart-${index + 1}:${value}`),
  ];
  const font = fontUrl
    ? `@font-face{font-family:"Geist";src:url(${fontUrl}) format("woff2-variations");font-weight:100 900}`
    : "";
  const css = [
    font,
    `:root{color-scheme:${dark ? "dark" : "light"};${variables.join(";")}}`,
    "html{background:var(--sure-bg)}",
    "body{margin:0;color:var(--sure-text);font-family:var(--sure-font);font-size:14px;line-height:1.4}",
  ].join("");
  const theme = { mode: dark ? "dark" : "light", colors, palette };
  // Inlined into a <script> in the frame, so no "<" may appear in the text.
  return `(function(){var s=document.createElement("style");s.textContent=${JSON.stringify(css)};document.head.appendChild(s);window.sureTheme=Object.freeze(${JSON.stringify(theme)});})();`.replace(
    /</g,
    "\\u003c",
  );
}

// A widget's arguments become a query string, and only the capability's own
// parameters are accepted. The values come from hostile code: scalars, or
// arrays of scalars, and nothing else.
function queryString(params, allowed) {
  if (params === undefined || params === null) return "";
  if (typeof params !== "object" || Array.isArray(params)) {
    throw new TypeError("arguments must be an object");
  }
  const query = new URLSearchParams();
  for (const [key, value] of Object.entries(params)) {
    if (!allowed.includes(key)) throw new TypeError(`unknown argument ${key}`);
    const list = Array.isArray(value);
    for (const item of list ? value : [value]) {
      if (!SCALAR_TYPES.includes(typeof item)) {
        throw new TypeError(
          `argument ${key} must be text, a number or true/false`,
        );
      }
      query.append(list ? `${key}[]` : key, String(item));
    }
  }
  return query.toString();
}

function csrfToken() {
  return document.querySelector('meta[name="csrf-token"]')?.content || "";
}

export default class extends Controller {
  static targets = ["frame", "fault", "log", "logList", "logEmpty"];
  static values = {
    id: String,
    title: String,
    html: String,
    libs: { type: Array, default: [] },
    libraries: { type: Object, default: {} },
    capabilities: { type: Object, default: {} },
    stateUrl: String,
    fontUrl: String,
    repairUrl: String,
    messages: { type: Object, default: {} },
  };

  initialize() {
    this.generation = 0;
    this.widget = null;
    this.log = [];
    this.lastRefusalAt = 0;
  }

  connect() {
    this.removeStaleSlots();
    this.observeTheme();
    // A drag moves the section, so Stimulus disconnects and reconnects it at
    // once. The widget is still live then; darzi reconnects the moved frame.
    if (!this.widget) this.start();
  }

  // After a change or an undo, a morph refresh adds the new version's slot but
  // never removes the old one, because it is permanent. The new slot does.
  removeStaleSlots() {
    const prefix = `marzi_slot_${this.idValue}_`;
    for (const slot of document.querySelectorAll(`[id^="${prefix}"]`)) {
      if (slot !== this.element) slot.remove();
    }
  }

  disconnect() {
    queueMicrotask(() => {
      if (!this.element.isConnected) this.stop();
    });
  }

  async start() {
    const generation = ++this.generation;
    this.clearFault();
    try {
      const [darzi, libraries] = await Promise.all([
        import("@darzi/core"),
        this.loadLibraries(),
      ]);
      if (generation !== this.generation || !this.element.isConnected) return;

      this.frameTarget.replaceChildren();
      const runtime = darzi.createRuntime({
        capabilities: this.buildCapabilities(),
        libraries,
        store: this.buildStore(),
        onAudit: (event) => this.record(event),
        onWidgetFault: (fault) => this.showFault(fault),
      });
      this.widget = runtime.render(this.htmlValue, this.frameTarget, {
        id: this.idValue,
        libs: ["theme", ...this.libsValue],
      });
      this.styleFrame(this.widget.frame);
    } catch (error) {
      if (generation !== this.generation) return;
      console.error("marzi widget", this.idValue, error);
      this.showMessage(this.messagesValue.host_error);
    }
  }

  stop() {
    this.generation++;
    this.widget?.destroy();
    this.widget = null;
    this.themeObserver?.disconnect();
    this.themeObserver = null;
  }

  restart() {
    this.widget?.destroy();
    this.widget = null;
    this.start();
  }

  // Theme colours are baked into the frame when it renders, so a theme change
  // renders the widget again. Its saved state comes back from the store.
  observeTheme() {
    if (this.themeObserver) return;
    const current = () => document.documentElement.getAttribute("data-theme");
    this.theme = current();
    this.themeObserver = new MutationObserver(() => {
      if (current() === this.theme) return;
      this.theme = current();
      this.restart();
    });
    this.themeObserver.observe(document.documentElement, {
      attributes: true,
      attributeFilter: ["data-theme"],
    });
  }

  async loadLibraries() {
    const unknown = this.libsValue.filter((name) => !this.librariesValue[name]);
    if (unknown.length > 0) {
      throw new Error(`no library named ${unknown.join(", ")}`);
    }
    const [font, ...sources] = await Promise.all([
      this.hasFontUrlValue
        ? download(this.fontUrlValue, "dataUrl").catch(() => null)
        : null,
      ...this.libsValue.map((name) =>
        download(this.librariesValue[name], "text"),
      ),
    ]);
    return [
      { name: "theme", source: themeSource(font) },
      ...this.libsValue.map((name, index) => ({
        name,
        source: sources[index],
      })),
    ];
  }

  buildCapabilities() {
    return Object.entries(this.capabilitiesValue).map(([name, spec]) => ({
      name,
      description: spec.description,
      handler: (params, { signal }) =>
        this.callCapability(name, spec, params, signal),
    }));
  }

  async callCapability(name, spec, params, signal) {
    const query = queryString(params, spec.params);
    const response = await fetch(query ? `${spec.url}?${query}` : spec.url, {
      signal,
      redirect: "error",
      credentials: "same-origin",
      headers: { Accept: "application/json" },
    });
    if (!response.ok) {
      this.addLog(
        "host",
        `${this.messagesValue.log_server_refused} ${name} (HTTP ${response.status})`,
      );
      throw new Error(`${name}: HTTP ${response.status}`);
    }
    return response.json();
  }

  buildStore() {
    const url = this.stateUrlValue;
    const own = (widgetId) => {
      if (widgetId !== this.idValue) throw new Error("state of another widget");
    };
    return {
      getState: async (widgetId, signal) => {
        own(widgetId);
        const response = await fetch(url, {
          signal,
          redirect: "error",
          headers: { Accept: "application/json" },
        });
        if (!response.ok) throw new Error(`state: HTTP ${response.status}`);
        const body = await response.json();
        return typeof body.state === "string" ? body.state : null;
      },
      putState: async (widgetId, json, signal) => {
        own(widgetId);
        const response = await fetch(url, {
          method: "PUT",
          signal,
          redirect: "error",
          headers: {
            Accept: "application/json",
            "Content-Type": "application/json",
            "X-CSRF-Token": csrfToken(),
          },
          body: JSON.stringify({ state: json }),
        });
        if (!response.ok) throw new Error(`state: HTTP ${response.status}`);
      },
    };
  }

  styleFrame(frame) {
    Object.assign(frame.style, {
      display: "block",
      width: "100%",
      height: "100%",
      border: "0",
    });
    frame.title = this.titleValue;
    // Keep the frame out of Turbo's page cache; connect renders a new one.
    frame.setAttribute("data-turbo-temporary", "");
  }

  // The runtime's switchboard decides in this page, so its refusals are
  // checked by the host. Dispatched calls are not listed.
  record(event) {
    this.dispatch("audit", { detail: { ...event, at: Date.now() } });
    if (event.decision !== "refused") return;
    this.lastRefusalAt = Date.now();
    this.addLog(
      "host",
      `${this.messagesValue.log_refused} ${event.method}: ${event.reason}`,
    );
  }

  // A script error's text comes from the widget: it is shown as text, never
  // as HTML, and labelled as the widget's own report.
  showFault(fault) {
    this.dispatch("fault", { detail: { ...fault, at: Date.now() } });
    if (fault.kind === "never-started") {
      this.addLog("host", this.messagesValue.never_started);
      this.showMessage(this.messagesValue.never_started);
      return;
    }
    const where = fault.line ? ` (line ${fault.line})` : "";
    const text = `${this.messagesValue.script_error} ${fault.message}${where}`;
    this.addLog("widget", text);
    const afterRefusal = Date.now() - this.lastRefusalAt < REFUSAL_GRACE_MS;
    this.showMessage(text, afterRefusal ? null : this.repairLink(fault));
  }

  repairLink(fault) {
    if (!this.hasRepairUrlValue || !this.repairUrlValue) return null;
    const query = new URLSearchParams();
    for (const key of ["name", "message", "line", "column"]) {
      if (fault[key] !== undefined) query.append(`fault[${key}]`, fault[key]);
    }
    const link = document.createElement("a");
    link.href = `${this.repairUrlValue}?${query}`;
    link.dataset.turboFrame = "modal";
    link.className = "ml-2 underline text-primary";
    link.textContent = this.messagesValue.repair;
    return link;
  }

  showMessage(text, action = null) {
    this.faultTarget.replaceChildren();
    if (text) this.faultTarget.append(document.createTextNode(text));
    if (action) this.faultTarget.append(action);
    this.faultTarget.classList.toggle("hidden", !text);
  }

  addLog(source, text) {
    this.log.push({ source, text, at: new Date() });
    if (this.log.length > LOG_LIMIT) this.log.shift();
    if (this.hasLogTarget && !this.logTarget.hidden) this.renderLog();
  }

  toggleLog() {
    if (!this.hasLogTarget) return;
    this.logTarget.hidden = !this.logTarget.hidden;
    if (!this.logTarget.hidden) this.renderLog();
  }

  renderLog() {
    this.logEmptyTarget.hidden = this.log.length > 0;
    const items = this.log
      .slice()
      .reverse()
      .map((entry) => {
        const item = document.createElement("li");
        const label = document.createElement("span");
        label.className =
          entry.source === "host" ? "text-secondary" : "text-warning";
        label.textContent = `${entry.at.toLocaleTimeString()} · ${
          entry.source === "host"
            ? this.messagesValue.log_host
            : this.messagesValue.log_widget
        } · `;
        item.append(label, document.createTextNode(entry.text));
        return item;
      });
    this.logListTarget.replaceChildren(...items);
  }

  clearFault() {
    this.showMessage("");
  }
}
