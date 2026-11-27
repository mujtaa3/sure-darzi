# marzi widgets in Sure

This fork adds marzi widgets to Home > Dashboard.
You describe a widget. Claude writes it. You approve what it may read. The
widget becomes a dashboard section beside Sure's own sections.

A widget runs in darzi's sandboxed frame. It has no network, no storage and no
access to the page. It reads data only through capabilities: read-only calls
that this app serves and checks on every call.

The runtime was called marzi until 2026-11-01. It is now the npm package
`@darzi/core`. A widget's code uses the `darzi` object, and the channel methods
start with `darzi/`. The Rails names keep the old name: the `Marzi::` classes,
the `marzi_widgets` table, routes, i18n keys, partials and file names.

## Run it

1. The package is in the repo: see "The vendored package".
2. Export `ANTHROPIC_API_KEY` (or set `ANTHROPIC_ACCESS_TOKEN`, or the key in
   Settings > Self-hosting). Sure's assistant uses the same key.
3. Turn on AI for your user.
4. Back up the database, then run the migrations once: `bin/rails db:migrate`.
   See "Saved widgets".
5. Start Sure. Generation runs in the AI capsule of Sidekiq, on
   `ai_low_priority`. The capsule has one thread by default, so a chat reply
   can wait up to a minute behind a generation. To prevent that, set
   `RAILS_AI_MAX_THREADS=2` and `RAILS_MAX_THREADS=4`: the other queues get
   the difference of the two.

Without a key, the prompt templates or AI for the user, the "Add widget"
button is hidden. Approved widgets still run.

## Try it with demo data

Sure has a generator for invented data: one household, about 8,000
transactions. Use it to try the widgets without your own accounts.

1. Do Sure's local setup: see "Local Development Setup" in `README.md`.
2. Load the demo data: `bin/rails demo_data:default`. This takes about 90
   seconds.
3. Export `ANTHROPIC_API_KEY`, then start Sure with `bin/dev`.
4. Open `http://localhost:3000`. Log in as `user@example.com` with the password
   `Password1!`.
5. Turn on AI for that user.
6. On Home > Dashboard, select **Add widget**. Select an example, or type a
   request.

## Use it

- **Add widget** opens a dialog with a request field and four examples. A
  generation takes 30 to 70 seconds. You can close the dialog. "Widgets in
  progress" on the dashboard reopens it.
- **Approval** lists each capability the widget asks for, with this app's own
  description, ticked. Clear a box to refuse that data.
- **The mark** beside a widget's title shows that Claude wrote the widget. It
  turns faster while Claude writes a change. Sure's own sections have no mark.
- **Section** controls work as for Sure's sections: drag, keyboard move,
  collapse, height and width, hide and show in Customize.
- **Open over the dashboard** pins the section over the app. From there,
  **Full screen** uses the browser's full screen.
- **Widget menu**:
  - **Change…** writes a new version while the current one runs. You approve
    it like a new widget. New reads are marked "New".
  - **Undo the last change** swaps the current and the previous version. A
    second undo redoes. Saved state is kept.
  - **Security log** lists refused calls and start failures, labelled
    "checked by this app", and script errors, labelled "reported by the
    widget". The log covers the current page view only.
  - **Delete widget** removes the widget, its saved state and its place.
- **Repair…** appears on the card after a script error. It shows the error
  text before anything is sent. No repair is offered for an error that follows
  a refused call.

## Capabilities

Each capability is a GET on an existing `Api::V1` endpoint. A thin subclass in
`app/controllers/marzi/capabilities/` serves it to the browser session. The
API controllers, views and rswag specs are unchanged.

| Capability | Endpoint | Arguments |
| --- | --- | --- |
| `transactions.list` | `GET /api/v1/transactions` | `page`, `per_page`, `start_date`, `end_date`, `account_id`, `account_ids`, `category_id`, `category_ids`, `merchant_id`, `merchant_ids`, `tag_ids`, `min_amount`, `max_amount`, `type`, `search` |
| `accounts.list` | `GET /api/v1/accounts` | `page`, `per_page`, `include_disabled` |
| `balances.list` | `GET /api/v1/balances` | `page`, `per_page`, `account_id`, `currency`, `start_date`, `end_date` |
| `categories.list` | `GET /api/v1/categories` | `page`, `per_page`, `parent_id`, `roots_only` |
| `budgets.list` | `GET /api/v1/budgets` | `page`, `per_page`, `start_date`, `end_date` |
| `recurringTransactions.list` | `GET /api/v1/recurring_transactions` | `page`, `per_page`, `account_id`, `status` |
| `cashFlow.get` | `GET /api/v1/cash_flow` | `month`, `start_date`, `end_date`, `group_by`, `view`, `include` |
| `balanceSheet.get` | `GET /api/v1/balance_sheet` | none |

Every call is checked twice:

1. **In the browser.** Each widget gets its own darzi runtime. It registers
   only that widget's granted capabilities, because in darzi 0.1.0 every
   registered capability is callable by every widget of a runtime. Arguments
   outside the allowlist are refused before the request.
2. **On the server.** `Marzi::CapabilityEndpoint` runs before any other
   callback. The widget must be the signed-in user's own, approved, and
   granted this capability. A parameter outside the allowlist is refused.
   The endpoint's own scoping then applies: the user's family and the
   accounts the user can see. API keys do not open these routes.

The registry is `Marzi::Capability`. Vendored libraries are in
`Marzi::Library`: only Chart.js 4.5.1, byte for byte the npm build. Every
widget also gets a `theme` library with Sure's current colours, chart palette
and Geist font.

## What reaches Anthropic

- The request you type.
- The capability descriptions and response shapes, from
  `docs/api/openapi.yaml`.
- The library list.
- Host notes: today's date, the household currency code, display rules.
- For a change or a repair: the widget's current code.
- For a repair: the error text, which you see first. Error text can hold data
  the widget received.

Household data never goes in a prompt. Widgets fetch data in the browser,
after approval.

The model is `claude-opus-5-5`, streamed, at effort `high`. A request declined
on policy grounds is retried server-side on the model Anthropic recommends
(`fallbacks: "default"`, beta `server-side-fallback-2026-07-01`). The served
model and any fallback are shown at approval and stored with the widget.

## Residual risks

From darzi's README. The security log lists them too.

- A widget can open a WebRTC connection to a server it chooses. Browsers
  ignore the setting that should block it. Widgets that name the WebRTC API
  are refused, but code can build the name while it runs.
- DNS prefetch and preconnect hints can reach the network.
- A widget can use a lot of CPU or memory and slow the page.
- Nothing checks that a widget's numbers are correct.

## Design notes

- **No CSP on Sure's pages.** darzi's frames are `srcdoc` frames, so a page
  CSP would apply to them. A strict CSP would stop every widget.
- **The slot is Turbo-permanent**, so a morph refresh after a sync keeps the
  live frame. Its id names the widget version, so a new version renders.
  After approve, change and undo, the redirect names the widget, so the page
  renders instead of morphing. A morph never removes a permanent element, so a
  new slot removes an older slot of the same widget.
- **Full screen pins the section in place.** Moving an iframe reloads it, so
  no `<dialog>` is used. A drag still moves the frame, and darzi reconnects it.
- **Generation never retries on its own.** Each attempt is a paid model call.

## The vendored package

npm's `@darzi/core` is many ES modules and has no single-file build, and this
app has no bundler. So `bin/importmap pin @darzi/core@0.1.0` downloads jspm's
single-file build. That file is jspm's rebuild, not npm's bytes.

- **Source:** `https://ga.jspm.io/npm:@darzi/core@0.1.0/dist/index.js`,
  downloaded on 2026-11-01. jspm builds it from npm's tarball
  (`sha512-bK1YBYHhZMZv/6icAonble9UoKwTypVZzPE+29lKGRMN7j5GkFpGIzxeLmPLkTRdmc8VWpupbqNSTZLc836FxA==`).
- **As served:** 24,255 bytes, SHA-256
  `a6b9e2fee1e623e7a0cafedd80adb48c3d298d21686f3ab034a2855341cfdcdb`.
- **As vendored:** `vendor/javascript/@darzi--core.js`, 24,315 bytes, SHA-256
  `27f8d3eb58babf98611c33e411d6d87f2e0b29749c096f4c13a9c11975bb6856`.
  `bin/importmap` adds a first line that names the source, and removes the last
  line, the source-map comment.
- **Checked on 2026-11-01:** it has no import and no URL. In Chrome 156, npm's
  `dist/index.js` and this file gave the same exports, the same audit events and
  the same frame document, byte for byte. The containment test runs on this file.
- **Pin:** `preload: false` keeps the runtime off pages with no widget. The
  controller imports it on demand.

`vendor/marzi/prompts/` holds the `prompts/` of npm's tarball, byte for byte. The
copies in `test/fixtures/files/marzi_prompts/` are the same bytes.

- `widget-author.md`: `61329be9fb86bf4ed529e43569ff6bb9c310bf7a46e35ebb8ee27e6bc864169c`
- `widget-refine.md`: `da2eb922343d145977a3d211863a927de026410abd179561229bc6f4cb4fd897`
- `widget-repair.md`: `6419fc78ec3040bef40ff9648cae3801a50d2462e35235aa56216abfd4a79453`

To change the version: pin it again, copy the three templates, repeat the checks,
run the tests below, and change these records. `test/models/marzi/runtime_package_test.rb`
fails until the checksums here match the files.

## Saved widgets

A frame has no `marzi` object now, so a saved widget that calls `marzi.call`
fails with a ReferenceError. `db/migrate/20261101120000_rename_widget_runtime_to_darzi.rb`
rewrites saved code: `html`, the `html` of the undo version in `previous`, and the
`html` of an open change in `refinements`. It leaves all other columns and keys
alone, and it does not change `updated_at`.

It changes the runtime's names only, and not a CSS class, an element id, a key of
saved state or visible text that uses the same word. It prints the id of each
widget that still has the word, with a count, and it never prints code. Read those
widgets by hand. A name that the code builds while it runs (`"mar" + "zi"`) is out
of its reach. `bin/rails db:rollback` reverses it, also for widgets written after
it ran, and it must go with a return to the old runtime.

## Tests

```sh
bin/rails test test/models/marzi test/models/marzi_widget_test.rb \
  test/controllers/marzi test/helpers/marzi_helper_test.rb \
  test/migrations/rename_widget_runtime_to_darzi_migration_test.rb
DISABLE_PARALLELIZATION=true bin/rails test \
  test/system/marzi_widgets_test.rb test/system/marzi_containment_test.rb
```

No test calls the model. Generator tests replay recorded-shape SSE streams,
with thinking, a mid-stream fallback, a refusal and a cut-off reply. System
tests run on the vendored package.

`test/system/marzi_containment_test.rb` runs a hostile widget against an
outside witness server, with the host page as a positive control.

## Changes against upstream

Most of the change is new files. The upstream files it edits:

- `app/controllers/pages_controller.rb`: four hooks for widget sections.
- `app/views/pages/dashboard.html.erb`: the "Add widget" button, the list of
  widgets in progress, the section controllers and menu, and titles through
  `dashboard_section_title`.
- `app/models/user.rb`: `has_many :marzi_widgets` and
  `forget_dashboard_section`.
- `config/importmap.rb`: the pin of `@darzi/core`.
- `config/routes.rb`: the `marzi` namespace.
- `db/schema.rb`: the `marzi_widgets` table.
- `test/controllers/pages_controller_test.rb`: one test now hides widget
  sections too.

To see the full list: `git diff --stat 6f670eb..HEAD`.
