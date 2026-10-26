require "test_helper"

class Marzi::WidgetChangesControllerTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    sign_in @user = users(:family_admin)
    @widget = marzi_widgets(:net_worth)
    Marzi::Generator.stubs(:available?).returns(true)
    User.any_instance.stubs(:ai_enabled?).returns(true)
  end

  test "a refine request writes a new version in the background" do
    get new_marzi_widget_change_path(@widget)
    assert_select "textarea[name='request']"

    assert_enqueued_with(job: GenerateMarziWidgetJob) do
      post marzi_widget_change_path(@widget), params: { kind: "refine", request: "Show 6 months" }
    end

    assert_redirected_to marzi_widget_change_path(@widget)
    assert_equal "Show 6 months", @widget.reload.pending_change["request"]
  end

  test "an empty refine request is refused" do
    post marzi_widget_change_path(@widget), params: { kind: "refine", request: "" }

    assert_response :unprocessable_entity
    assert_nil @widget.reload.pending_change
  end

  test "the repair dialog shows the cleaned error exactly as it would be sent" do
    get repair_marzi_widget_change_path(@widget), params: { fault: { name: "TypeError", message: "bad\nvalue `x`", line: "3" } }

    assert_response :ok
    assert_select "pre", text: "Error: TypeError\nMessage: bad value 'x'\nWhere: line 3 of the code above"
  end

  test "a repair sends the cleaned fault" do
    post marzi_widget_change_path(@widget), params: { kind: "repair", fault: { message: "boom", line: "2", column: "5" } }

    assert_equal "Message: boom\nWhere: line 2, column 5 of the code above", @widget.reload.pending_change["fault"]
  end

  test "a repair without an error message is refused" do
    get repair_marzi_widget_change_path(@widget), params: { fault: { message: "" } }
    assert_response :bad_request

    post marzi_widget_change_path(@widget), params: { kind: "repair", fault: { message: " " } }
    assert_response :bad_request
  end

  test "a second change while one is being written is refused" do
    @widget.request_change!(kind: "refine", request: "one")

    post marzi_widget_change_path(@widget), params: { kind: "refine", request: "two" }

    assert_response :conflict
  end

  test "a change being written polls; a written one asks for approval and marks new reads" do
    @widget.request_change!(kind: "refine", request: "one")
    get marzi_widget_change_path(@widget)
    assert_select "turbo-frame#marzi_widget_change_status[data-controller='polling']"

    finish_change(capabilities: [ "balanceSheet.get", "accounts.list" ])
    get marzi_widget_change_path(@widget)

    assert_select "turbo-frame#marzi_widget_change_status:not([data-controller])"
    assert_select "input[name='capabilities[]'][value='accounts.list'][checked]"
    assert_select "label", text: /#{I18n.t("marzi.capability_names.accounts")}\s+#{I18n.t("marzi.widgets.approval.new_read")}/
    granted_label = css_select("label:has(input[value='balanceSheet.get'])").first
    assert_not_includes granted_label.text, I18n.t("marzi.widgets.approval.new_read"), "already granted, so not new"
  end

  test "approving a change replaces the widget; discarding keeps it" do
    @widget.request_change!(kind: "refine", request: "one")
    finish_change(capabilities: [ "accounts.list" ])

    patch approve_marzi_widget_change_path(@widget), params: { capabilities: [ "accounts.list" ] }

    assert_redirected_to root_path(shown_section: @widget.section_key)
    assert_equal "<p>new</p>", @widget.reload.html
    assert_equal [ "accounts.list" ], @widget.granted_capabilities

    @widget.request_change!(kind: "refine", request: "two")
    delete marzi_widget_change_path(@widget)
    assert_nil @widget.reload.pending_change
    assert_equal "<p>new</p>", @widget.html
  end

  test "undo restores the previous version" do
    @widget.request_change!(kind: "refine", request: "one")
    finish_change(capabilities: [ "balanceSheet.get" ])
    @widget.approve_change!([ "balanceSheet.get" ])

    patch undo_marzi_widget_path(@widget)

    assert_redirected_to root_path(shown_section: @widget.section_key)
    assert_equal "<div id=\"chart\">Net worth</div>", @widget.reload.html
  end

  test "undo with no earlier version is refused" do
    patch undo_marzi_widget_path(@widget)

    assert_response :conflict
  end

  test "review and approval work without generation, but a new change does not" do
    @widget.request_change!(kind: "refine", request: "one")
    finish_change(capabilities: [])
    Marzi::Generator.stubs(:available?).returns(false)

    get marzi_widget_change_path(@widget)
    assert_response :ok
    get new_marzi_widget_change_path(@widget)
    assert_redirected_to root_path
  end

  test "only the user's own approved widgets can change" do
    [ marzi_widgets(:member_widget), marzi_widgets(:awaiting) ].each do |widget|
      get new_marzi_widget_change_path(widget)
      assert_response :not_found
      post marzi_widget_change_path(widget), params: { kind: "refine", request: "x" }
      assert_response :not_found
    end
  end

  test "the widget menu offers change, undo, review and the security log" do
    get root_path
    assert_select "section[data-section-key='#{@widget.section_key}']" do
      assert_select "a[href='#{new_marzi_widget_change_path(@widget)}']", text: I18n.t("marzi.widgets.section.refine")
      assert_select "a[data-action='marzi-log#toggle:prevent']", text: I18n.t("marzi.widgets.section.security_log")
      assert_select "form[action='#{undo_marzi_widget_path(@widget)}']", count: 0
    end

    @widget.request_change!(kind: "refine", request: "one")
    finish_change(capabilities: [])
    @widget.approve_change!([])
    @widget.request_change!(kind: "refine", request: "two")
    get root_path

    assert_select "section[data-section-key='#{@widget.section_key}']" do
      assert_select "form[action='#{undo_marzi_widget_path(@widget)}']"
      assert_select "a[href='#{marzi_widget_change_path(@widget)}']", text: I18n.t("marzi.widgets.section.review_change")
    end
  end

  private
    def finish_change(capabilities:)
      reply = Marzi::Reply.parse("<title>Net worth</title><capabilities>#{capabilities.join(",")}</capabilities><libs></libs><widget><p>new</p></widget>")
      result = Marzi::Generator::Result.new(text: "", stop_reason: "end_turn", served_model: "claude-opus-5-5", fallback_used: false, usage: {})
      @widget.reload.generate!(generator: stub(write: [ reply, result ]))
    end
end
