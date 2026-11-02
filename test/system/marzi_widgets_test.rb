require "application_system_test_case"

# Runs a hand-written widget through darzi in the browser. It needs the darzi
# package in the import map.
class MarziWidgetsTest < ApplicationSystemTestCase
  include ActiveJob::TestHelper

  WIDGET_HTML = <<~HTML.freeze
    <p id="value">...</p>
    <p id="runs"></p>
    <script>
      darzi.call("balanceSheet.get", {}).then(function (b) {
        document.getElementById("value").textContent = b.net_worth.formatted;
      });
      darzi.loadState().then(function (saved) {
        var runs = ((saved && saved.runs) || 0) + 1;
        document.getElementById("runs").textContent = "runs " + runs;
        darzi.saveState({ runs: runs });
      });
    </script>
  HTML

  setup do
    @user = users(:family_admin)
    @user.marzi_widgets.destroy_all
    @widget = @user.marzi_widgets.create!(
      family: @user.family, prompt: "net worth", title: "Net worth now", html: WIDGET_HTML,
      status: :awaiting_approval, requested_capabilities: [ "balanceSheet.get" ]
    )
    @widget.approve!([ "balanceSheet.get" ])
    @net_worth = @user.family.balance_sheet.net_worth_money.format
  end

  test "a widget reads its granted capability and keeps its state" do
    sign_in @user

    within_widget do
      assert_text @net_worth
      assert_text "runs 1"
    end
    wait_until { @widget.reload.state == '{"runs":1}' }
  end

  test "a widget saved under the old runtime name runs after the migration, and so does its undo version" do
    require Rails.root.join("db/migrate/20261101120000_rename_widget_runtime_to_darzi")
    undo_version = '<p id="v">undo version</p><script>marzi.loadState().then(function (s) { document.getElementById("v").textContent += " state " + (s && s.runs); });</script>'
    @widget.update_columns(
      html: WIDGET_HTML.gsub("darzi.", "marzi."),
      previous: { "title" => @widget.title, "html" => undo_version, "requested_capabilities" => [], "granted_capabilities" => [], "libs" => [], "served_model" => nil, "fallback_used" => false }
    )

    ActiveRecord::Migration.suppress_messages { RenameWidgetRuntimeToDarzi.new.up }
    assert_equal WIDGET_HTML, @widget.reload.html

    sign_in @user
    within_widget do
      assert_text @net_worth
      assert_text "runs 1"
    end
    wait_until { @widget.reload.state == '{"runs":1}' }

    open_widget_menu(@widget)
    click_on I18n.t("marzi.widgets.section.undo")
    assert_text I18n.t("marzi.widgets.undo.done", title: @widget.title)

    within_widget(@widget.reload) { assert_text "undo version state 1" }
  end

  test "a widget moved with the keyboard reconnects and keeps its state" do
    sign_in @user
    within_widget { assert_text "runs 1" }
    record_saved_section_order

    find("section[data-section-key='#{@widget.section_key}']").send_keys(:enter)
    page.send_keys(:arrow_up)
    page.send_keys(:enter)

    assert_selector "html[data-order-saved='200']"
    within_widget do
      assert_text @net_worth
      assert_text "runs 2"
    end
  end

  test "a morph refresh keeps the live frame" do
    sign_in @user
    within_widget { assert_text "runs 1" }
    page.execute_script("document.querySelector('##{@widget.slot_dom_id} iframe').dataset.marker = 'kept'")

    page.execute_script("Turbo.visit(location.href, { action: 'replace' })")

    assert_selector "##{@widget.slot_dom_id} iframe[data-marker='kept']"
    within_widget { assert_text "runs 1" }
  end

  # Turbo's morph never removes a permanent element, so after a change it can
  # keep the old slot beside the new one. The new slot removes it.
  test "a morph refresh after a change made elsewhere keeps only the new version" do
    @widget.destroy!
    widget = @user.marzi_widgets.create!(family: @user.family, prompt: "x", title: "Plain", html: '<p id="v">one</p>', status: :awaiting_approval)
    widget.approve!([])
    sign_in @user
    within_widget(widget) { assert_text "one" }
    approve_change_elsewhere(widget, '<p id="v">two</p>')

    page.execute_script("Turbo.visit(location.href, { action: 'replace' })")

    assert_selector "[id^='marzi_slot_#{widget.id}_']", count: 1
    within_widget(widget.reload) { assert_text "two" }
  end

  test "a theme change renders the widget in the new theme" do
    sign_in @user
    within_widget { assert_text "runs 1" }

    other = page.evaluate_script("document.documentElement.dataset.theme") == "dark" ? "light" : "dark"

    page.execute_script("document.documentElement.setAttribute('data-theme', '#{other}')")

    within_widget do
      assert_text "runs 2"
      assert_equal other, page.evaluate_script("window.sureTheme.mode")
    end
  end

  test "setting the same theme again does not render the widget again" do
    sign_in @user
    within_widget { assert_text "runs 1" }
    frame = "##{@widget.slot_dom_id} iframe"
    page.execute_script("document.querySelector('#{frame}').dataset.marker = 'kept'")

    # A re-render destroys the old frame at once, before the new one loads.
    page.execute_script("document.documentElement.setAttribute('data-theme', document.documentElement.dataset.theme)")

    assert_selector "#{frame}[data-marker='kept']"
    within_widget { assert_text "runs 1" }
  end

  test "a widget opens over the dashboard and in full screen without reloading" do
    sign_in @user
    within_widget { assert_text "runs 1" }
    section = "section[data-section-key='#{@widget.section_key}']"
    page.execute_script("document.querySelector('##{@widget.slot_dom_id} iframe').dataset.marker = 'kept'")

    find(section).hover
    find("#{section} button[aria-label='#{I18n.t("marzi.widgets.section.open")}']").click

    assert_equal "fixed", page.evaluate_script("getComputedStyle(document.querySelector(\"#{section}\")).position")
    assert_equal "false", find(section)["draggable"]
    assert_equal "kept", find("##{@widget.slot_dom_id} iframe")["data-marker"]
    assert_no_selector "#{section} button[aria-label='#{I18n.t("marzi.widgets.section.open")}']"
    assert_no_selector "#{section} button.cursor-grab"

    find("#{section} button[aria-label='#{I18n.t("marzi.widgets.section.browser_fullscreen")}']").click
    wait_until { page.evaluate_script("document.fullscreenElement?.dataset.sectionKey") == @widget.section_key }
    find("#{section} button[aria-label='#{I18n.t("marzi.widgets.section.browser_fullscreen")}']").click
    wait_until { page.evaluate_script("document.fullscreenElement").nil? }

    find("#{section} button[aria-label='#{I18n.t("marzi.widgets.section.close")}']").click

    assert_equal "static", page.evaluate_script("getComputedStyle(document.querySelector(\"#{section}\")).position")
    assert_equal "true", find(section)["draggable"]
    assert_selector "#{section} button[aria-label='#{I18n.t("marzi.widgets.section.open")}']"
    assert_selector "##{@widget.slot_dom_id} iframe[data-marker='kept']"
    within_widget { assert_text "runs 1" }
  end

  test "Escape closes the overlay" do
    sign_in @user
    within_widget { assert_text "runs 1" }
    section = "section[data-section-key='#{@widget.section_key}']"
    find(section).hover
    find("#{section} button[aria-label='#{I18n.t("marzi.widgets.section.open")}']").click
    assert_selector "#{section} button[aria-label='#{I18n.t("marzi.widgets.section.close")}']"

    page.send_keys(:escape)

    assert_no_selector "#{section} button[aria-label='#{I18n.t("marzi.widgets.section.close")}']"
    assert_equal "static", page.evaluate_script("getComputedStyle(document.querySelector(\"#{section}\")).position")
  end

  test "a widget that declares chartjs draws a chart with Sure's palette" do
    chart = @user.marzi_widgets.create!(
      family: @user.family, prompt: "chart", title: "A chart", libs: [ "chartjs" ],
      status: :awaiting_approval, requested_capabilities: [ "balanceSheet.get" ],
      html: <<~HTML
        <canvas id="c"></canvas>
        <p id="done"></p>
        <script>
          darzi.call("balanceSheet.get", {}).then(function (b) {
            var c = new Chart(document.getElementById("c"), {
              type: "bar",
              data: { labels: ["Assets", "Liabilities"], datasets: [{
                data: [Number(b.assets.amount), Number(b.liabilities.amount)],
                backgroundColor: [sureTheme.palette[0], sureTheme.palette[1]] }] },
              options: { animation: false }
            });
            document.getElementById("done").textContent = "bars " + c.data.datasets[0].data.length;
          });
        </script>
      HTML
    )
    chart.approve!([ "balanceSheet.get" ])
    sign_in @user

    within_widget(chart) do
      assert_text "bars 2"
      assert_equal "function", page.evaluate_script("typeof Chart")
      assert_operator page.evaluate_script("document.getElementById('c').width"), :>, 0
    end
  end

  test "a widget is requested, written, approved and run" do
    Marzi::Generator.stubs(:available?).returns(true)
    Marzi::Prompt.stubs(:dir).returns(Rails.root.join("test/fixtures/files/marzi_prompts"))
    User.any_instance.stubs(:ai_enabled?).returns(true)
    reply = <<~TEXT
      <title>Top merchants</title>
      <capabilities>transactions.list</capabilities>
      <libs></libs>
      <widget>
      <p id="count">...</p>
      <script>
        darzi.call("transactions.list", { per_page: 100 }).then(function (r) {
          document.getElementById("count").textContent = "rows " + r.transactions.length;
        });
      </script>
      </widget>
    TEXT
    Marzi::Generator.any_instance.stubs(:complete).returns(
      Marzi::Generator::Result.new(text: reply, stop_reason: "end_turn", served_model: "claude-opus-5-5", fallback_used: false, usage: {})
    )
    sign_in @user

    click_on I18n.t("marzi.widgets.add"), match: :first
    click_on I18n.t("marzi.widgets.new.examples.merchants.label")
    assert_field "marzi_widget[prompt]", with: I18n.t("marzi.widgets.new.examples.merchants.request")
    click_on I18n.t("marzi.widgets.new.submit")
    assert_text I18n.t("marzi.widgets.status.generating")

    perform_enqueued_jobs

    assert_text "Top merchants"
    assert_checked_field "capability_transactions"
    click_on I18n.t("marzi.widgets.approval.approve")
    assert_current_path(/shown_section=/)

    assert_selector "section h2", text: "Top merchants"
    widget = @user.marzi_widgets.find_by!(title: "Top merchants")
    expected = @user.family.transactions.count.clamp(0, 100)
    within_widget(widget) { assert_text "rows #{expected}" }
  end

  test "the security log lists refused calls as checked and errors as reported by the widget" do
    @widget.update!(html: <<~HTML)
      <p id="s">...</p>
      <script>
        darzi.call("transactions.list", {}).catch(function () {
          document.getElementById("s").textContent = "refused";
          setTimeout(function () { throw new Error("boom after refusal"); }, 0);
        });
      </script>
    HTML
    sign_in @user
    within_widget { assert_text "refused" }
    slot = "##{@widget.slot_dom_id}"
    assert_selector "#{slot} [data-marzi-widget-target='fault']", text: "boom after refusal"
    assert_no_selector "#{slot} [data-marzi-widget-target='fault'] a", text: I18n.t("marzi.widgets.slot.repair")

    open_widget_menu(@widget)
    click_on I18n.t("marzi.widgets.section.security_log")

    within "#{slot} [data-marzi-widget-target='log']" do
      assert_text "#{I18n.t("marzi.widgets.log.host")} · #{I18n.t("marzi.widgets.log.refused")} transactions.list"
      assert_text "#{I18n.t("marzi.widgets.log.widget")} · #{I18n.t("marzi.widgets.slot.script_error")}"
      assert_text "boom after refusal"
      assert_text I18n.t("marzi.widgets.log.risks.numbers")
    end
  end

  test "a script error offers a repair, which is sent only after the user reads it" do
    stub_generation(reply_html: '<p id="v">fixed</p>')
    @widget.update!(html: '<p id="v">broken</p><script>null.boom;</script>')
    sign_in @user
    slot = "##{@widget.slot_dom_id}"

    within("#{slot} [data-marzi-widget-target='fault']") { click_on I18n.t("marzi.widgets.slot.repair") }
    assert_selector "pre", text: "Message:"
    assert_no_enqueued_jobs
    click_on I18n.t("marzi.widget_changes.repair.submit")
    assert_text I18n.t("marzi.changes.status.generating")

    perform_enqueued_jobs
    click_on I18n.t("marzi.changes.approve.submit")
    assert_current_path root_path(shown_section: @widget.section_key)

    within_widget(@widget.reload) { assert_text "fixed" }
    assert_no_selector "##{@widget.slot_dom_id} [data-marzi-widget-target='fault']", visible: true
  end

  test "a widget is changed through approval, and undo brings the old version back" do
    stub_generation(reply_html: '<p id="v">version two</p><script>darzi.loadState().then(function (s) { document.getElementById("v").textContent += " state " + (s && s.runs); });</script>')
    sign_in @user
    within_widget { assert_text "runs 1" }

    open_widget_menu(@widget)
    click_on I18n.t("marzi.widgets.section.refine")
    fill_in "request", with: "Say version two"
    click_on I18n.t("marzi.widget_changes.new.submit")
    within_widget { assert_text @net_worth } # the old version keeps running
    perform_enqueued_jobs
    click_on I18n.t("marzi.changes.approve.submit")
    assert_current_path root_path(shown_section: @widget.section_key)

    within_widget(@widget.reload) { assert_text "version two state 1" }

    open_widget_menu(@widget)
    click_on I18n.t("marzi.widgets.section.undo")
    assert_text I18n.t("marzi.widgets.undo.done", title: @widget.title)

    within_widget(@widget.reload) { assert_text @net_worth }
  end

  private
    def stub_generation(reply_html:)
      Marzi::Generator.stubs(:available?).returns(true)
      Marzi::Prompt.stubs(:dir).returns(Rails.root.join("test/fixtures/files/marzi_prompts"))
      User.any_instance.stubs(:ai_enabled?).returns(true)
      reply = "<title>Net worth now</title><capabilities>balanceSheet.get</capabilities><libs></libs><widget>#{reply_html}</widget>"
      Marzi::Generator.any_instance.stubs(:complete).returns(
        Marzi::Generator::Result.new(text: reply, stop_reason: "end_turn", served_model: "claude-opus-5-5", fallback_used: false, usage: {})
      )
    end

    # As if the user approved a new version in another tab.
    def approve_change_elsewhere(widget, html)
      widget.request_change!(kind: "refine", request: "elsewhere")
      reply = Marzi::Reply.parse("<title>#{widget.title}</title><capabilities>#{widget.requested_capabilities.join(",")}</capabilities><libs></libs><widget>#{html}</widget>")
      result = Marzi::Generator::Result.new(text: "", stop_reason: "end_turn", served_model: "claude-opus-5-5", fallback_used: false, usage: {})
      widget.reload.generate!(generator: stub(write: [ reply, result ]))
      widget.approve_change!(widget.requested_capabilities)
    end

    def open_widget_menu(widget)
      section = find("section[data-section-key='#{widget.section_key}']")
      section.hover
      section.find("[data-testid='marzi-widget-menu'] button[aria-haspopup='menu']").click
    end

    # darzi renders a warden frame that holds the widget's own frame.
    def within_widget(widget = @widget, &block)
      warden = find("##{widget.slot_dom_id} iframe")
      within_frame(warden) do
        within_frame(find("iframe"), &block)
      end
    end

    def wait_until
      page.document.synchronize do
        raise Capybara::ExpectationNotMet, "condition not met" unless yield
      end
    end
end
