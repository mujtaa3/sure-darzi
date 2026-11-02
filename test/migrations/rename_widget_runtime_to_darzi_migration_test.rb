require "test_helper"
require Rails.root.join("db/migrate/20261101120000_rename_widget_runtime_to_darzi")

class RenameWidgetRuntimeToDarziMigrationTest < ActiveSupport::TestCase
  setup do
    @widget = marzi_widgets(:net_worth)
  end

  test "rewrites each form of the runtime's API in a script" do
    assert_migrates <<~'OLD', <<~'NEW'
      <script>
        marzi.call("a", {});
        marzi.saveState({ n: 1 });
        marzi.loadState();
        await marzi.call("a");
        window.marzi.call("a");
        globalThis.marzi.loadState();
        self.marzi.saveState({});
        marzi?.call("a");
        window?.marzi?.call("a");
        marzi
          .call("a");
        marzi["call"]("a");
        window["marzi"].call("a");
        window['marzi'].call("a");
        marzi.call("marzi/saveState", { value: 1 });
        marzi.call('marzi/loadState');
      </script>
    OLD
      <script>
        darzi.call("a", {});
        darzi.saveState({ n: 1 });
        darzi.loadState();
        await darzi.call("a");
        window.darzi.call("a");
        globalThis.darzi.loadState();
        self.darzi.saveState({});
        darzi?.call("a");
        window?.darzi?.call("a");
        darzi
          .call("a");
        darzi["call"]("a");
        window["darzi"].call("a");
        window['darzi'].call("a");
        darzi.call("darzi/saveState", { value: 1 });
        darzi.call('darzi/loadState');
      </script>
    NEW
  end

  test "rewrites the word where it is an identifier in code" do
    assert_migrates <<~'OLD', <<~'NEW'
      <script>
        if (typeof marzi === "undefined") stop();
        if (!marzi) stop();
        if ("marzi" in window) start();
        const { call } = marzi;
        const api = marzi;
        const bound = marzi.call.bind(marzi);
        const pick = ok ? marzi : null;
        function own(marzi) { return marzi + 1; }
        var half = total / marzi / 2;
      </script>
    OLD
      <script>
        if (typeof darzi === "undefined") stop();
        if (!darzi) stop();
        if ("darzi" in window) start();
        const { call } = darzi;
        const api = darzi;
        const bound = darzi.call.bind(darzi);
        const pick = ok ? darzi : null;
        function own(darzi) { return darzi + 1; }
        var half = total / darzi / 2;
      </script>
    NEW
  end

  test "rewrites code inside a template literal, a string, a comment and an event handler" do
    assert_migrates <<~'OLD', <<~'NEW'
      <button onclick="marzi.call('a')">Go</button>
      <button onclick='window.marzi.saveState({})' title="marzi">Save</button>
      <script>
        out.innerHTML = `<b onclick="marzi.loadState()">${await marzi.loadState()} ${typeof marzi}</b>`;
        out.innerHTML = "<b onclick='marzi.call(1)'>x</b>";
        // marzi.call returns rows
        /* window.marzi is frozen */
      </script>
    OLD
      <button onclick="darzi.call('a')">Go</button>
      <button onclick='window.darzi.saveState({})' title="marzi">Save</button>
      <script>
        out.innerHTML = `<b onclick="darzi.loadState()">${await darzi.loadState()} ${typeof darzi}</b>`;
        out.innerHTML = "<b onclick='darzi.call(1)'>x</b>";
        // darzi.call returns rows
        /* window.darzi is frozen */
      </script>
    NEW
  end

  test "keeps reading the code after a regular expression, and an upper-case or unclosed script" do
    assert_migrates <<~'OLD', <<~'NEW'
      <SCRIPT type="text/javascript">
        var quotes = /["'`]/g;
        var slashes = /\/\//;
        typeof marzi;
      </SCRIPT>
      <script>
        marzi.loadState();
    OLD
      <SCRIPT type="text/javascript">
        var quotes = /["'`]/g;
        var slashes = /\/\//;
        typeof darzi;
      </SCRIPT>
      <script>
        darzi.loadState();
    NEW
  end

  test "leaves everything that only looks like the runtime's name" do
    html = <<~'HTML'
      <style>
        .marzi { color: red; }
        .marzi-card { color: red; }
        #marzi_total { color: red; }
      </style>
      <div class="marzi marzi-card" id="marzi_total" data-marzi="1">marzi says marzi.call</div>
      <script>
        var marzi_total = 1, marzicall = 2, mymarzi = 3, $marzi = 4, myMarzi = 5, marzi$ = 6;
        var saved = { marzi: 1, other: 2 };
        var more = { other: 2, marzi: 1 };
        saved.marzi = 2;
        saved.marzi.call(this);
        document.getElementById("marzi_total");
        document.querySelector(".marzi-card");
        var label = "marzi";
        var sentence = 'made with marzi';
        var other = "marzi.callback and marzi-call and x.marzi.call";
        var words = `marzi and ${label}`;
        var pattern = /marzi/g;
        // marzi is the word in this comment
        /* marzi */
      </script>
    HTML

    assert_migrates html, html
  end

  test "rewrites the undo version and an open change, and nothing else in the row" do
    updated_at = @widget.updated_at
    @widget.update_columns(
      html: script("marzi.call('a')"),
      prompt: "use marzi.call", title: "marzi.call", error: "marzi is not defined", state: '{"note":"marzi.call"}',
      previous: { "title" => "marzi.call", "html" => script("marzi.loadState()"), "libs" => [] },
      refinements: [
        { "kind" => "repair", "status" => "discarded", "request" => "marzi.call fails", "fault" => { "message" => "marzi is not defined" } },
        { "kind" => "refine", "status" => "awaiting_approval", "request" => "marzi.call", "title" => "marzi.call", "html" => script("marzi.saveState({})") }
      ]
    )

    run_migration(:up)
    @widget.reload

    assert_equal script("darzi.call('a')"), @widget.html
    assert_equal script("darzi.loadState()"), @widget.previous["html"]
    assert_equal script("darzi.saveState({})"), @widget.refinements.last["html"]

    assert_equal "use marzi.call", @widget.prompt
    assert_equal "marzi.call", @widget.title
    assert_equal "marzi is not defined", @widget.error
    assert_equal '{"note":"marzi.call"}', @widget.state
    assert_equal "marzi.call", @widget.previous["title"]
    assert_equal "marzi.call fails", @widget.refinements.first["request"]
    assert_equal({ "message" => "marzi is not defined" }, @widget.refinements.first["fault"])
    assert_not @widget.refinements.first.key?("html")
    assert_equal "marzi.call", @widget.refinements.last["request"]
    assert_equal "marzi.call", @widget.refinements.last["title"]
    assert_equal updated_at, @widget.updated_at
  end

  test "rollback restores the old code byte for byte" do
    old = {
      html: "<p class=\"marzi-card\">marzi</p>\n#{script("marzi.call('a'); window.marzi; typeof marzi; marzi.call('marzi/saveState')")}\n",
      previous: { "html" => script("marzi?.loadState()"), "title" => "t" },
      refinements: [ { "status" => "awaiting_approval", "html" => script("marzi.saveState({})") }, { "status" => "applied" } ]
    }
    @widget.update_columns(**old)

    run_migration(:up)
    assert_not_equal old[:html], @widget.reload.html

    run_migration(:down)
    @widget.reload
    assert_equal old[:html], @widget.html
    assert_equal old[:previous], @widget.previous
    assert_equal old[:refinements], @widget.refinements
  end

  test "rollback also returns a widget written after the rename" do
    @widget.update_columns(html: script("darzi.call('a'); window.darzi;"))

    run_migration(:down)

    assert_equal script("marzi.call('a'); window.marzi;"), @widget.reload.html
  end

  test "a second run changes nothing" do
    @widget.update_columns(html: script("marzi.call('a')"), previous: { "html" => script("marzi.loadState()") })
    run_migration(:up)
    once = @widget.reload.attributes

    output = capture_migration(:up)

    assert_equal once, @widget.reload.attributes
    assert_includes output, "0 changed"
  end

  test "a widget with no code yet stays as it is" do
    widget = marzi_widgets(:awaiting)
    widget.update_columns(status: "generating", html: nil, previous: nil, refinements: [])
    other = marzi_widgets(:member_widget)
    before = other.attributes

    run_migration(:up)

    assert_nil widget.reload.html
    assert_nil widget.previous
    assert_equal [], widget.refinements
    assert_equal before, other.reload.attributes
  end

  test "reports each widget with the word left in its code, by id and count and without its code" do
    @widget.update_columns(html: "<p>marzi secret-text</p>#{script("marzi.call('a'); var o = { marzi: 1 };")}")

    output = capture_migration(:up)

    assert_includes output, "widget #{@widget.id}: the word marzi is still in its code 2 time(s)"
    assert_includes output, "#{MarziWidget.count} widget(s) read, 1 changed"
    assert_not_includes output, "secret-text"
    assert_not_includes output, "var o"
  end

  private
    def assert_migrates(old, new)
      @widget.update_columns(html: old)
      run_migration(:up)
      assert_equal new, @widget.reload.html
    end

    def script(code)
      "<script>#{code}</script>"
    end

    def run_migration(direction)
      ActiveRecord::Migration.suppress_messages { RenameWidgetRuntimeToDarzi.new.public_send(direction) }
    end

    def capture_migration(direction)
      capture_io { RenameWidgetRuntimeToDarzi.new.public_send(direction) }.first
    end
end
