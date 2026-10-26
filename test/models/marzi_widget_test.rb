require "test_helper"

class MarziWidgetTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @user = users(:family_admin)
    @widget = marzi_widgets(:net_worth)
  end

  test "a new widget starts generating with no grants" do
    widget = @user.marzi_widgets.create!(family: @user.family, prompt: "Spending by category")

    assert widget.generating?
    assert_equal [], widget.granted_capabilities
    assert_equal "marzi_#{widget.id}", widget.section_key
  end

  test "granted only for a ready widget and a granted name" do
    assert @widget.granted?("balanceSheet.get")
    assert @widget.granted?(:"balanceSheet.get")
    assert_not @widget.granted?("balances.list"), "requested but not granted"
    assert_not @widget.granted?("transactions.list"), "never requested"

    @widget.status = :awaiting_approval
    assert_not @widget.granted?("balanceSheet.get")
  end

  test "approve grants only what the widget requested" do
    widget = marzi_widgets(:awaiting)

    widget.approve!([ "transactions.list", "accounts.list" ])

    assert widget.reload.ready?
    assert_equal [ "transactions.list" ], widget.granted_capabilities
  end

  test "grants outside the request are invalid" do
    @widget.granted_capabilities = [ "balanceSheet.get", "transactions.list" ]

    assert_not @widget.valid?
    assert @widget.errors.of_kind?(:granted_capabilities, :invalid)
  end

  test "only registered capabilities can be requested" do
    @widget.requested_capabilities += [ "transactions.create" ]

    assert_not @widget.valid?
    assert @widget.errors.of_kind?(:requested_capabilities, :inclusion)
  end

  test "only vendored libraries can be declared" do
    assert @widget.valid?, "chartjs is vendored"

    @widget.libs = [ "chartjs", "d3" ]

    assert_not @widget.valid?
    assert @widget.errors.of_kind?(:libs, :inclusion)
  end

  test "a ready widget needs html" do
    @widget.html = nil

    assert_not @widget.valid?
    assert @widget.errors.of_kind?(:html, :blank)
  end

  test "state is capped in bytes" do
    @widget.state = "é" * (MarziWidget::STATE_LIMIT / 2)
    assert @widget.valid?

    @widget.state += "x"
    assert_not @widget.valid?
    assert @widget.errors.of_kind?(:state, :too_long)
  end

  test "the database refuses oversized state and unknown status" do
    assert_raises(ActiveRecord::StatementInvalid) do
      @widget.update_column(:state, "x" * (MarziWidget::STATE_LIMIT + 1))
    end
    assert_raises(ActiveRecord::StatementInvalid) do
      MarziWidget.where(id: @widget.id).update_all(status: "deleted")
    end
  end

  test "the user must belong to the widget's family" do
    widget = MarziWidget.new(family: families(:empty), user: @user, prompt: "x")

    assert_not widget.valid?
    assert widget.errors.of_kind?(:user, :invalid)
  end

  test "generate_later starts generating and queues the job" do
    widget = marzi_widgets(:awaiting)

    assert_enqueued_with(job: GenerateMarziWidgetJob, args: [ widget ], queue: "ai_low_priority") do
      widget.generate_later
    end
    assert widget.reload.generating?
  end

  test "a written widget waits for approval with what it asked for and nothing granted" do
    widget = generating_widget
    reply = Marzi::Reply.parse("<title>Top merchants</title><capabilities>transactions.list</capabilities><libs>chartjs</libs><widget><p></p></widget>")
    result = Marzi::Generator::Result.new(text: "", stop_reason: "end_turn", served_model: "claude-opus-5", fallback_used: true, usage: { output_tokens: 5 })
    generator = mock
    generator.expects(:write).with("widget-author", widget).returns([ reply, result ])

    widget.generate!(generator: generator)

    widget.reload
    assert widget.awaiting_approval?
    assert_equal "Top merchants", widget.title
    assert_equal [ "transactions.list" ], widget.requested_capabilities
    assert_equal [], widget.granted_capabilities
    assert_equal [ "chartjs" ], widget.libs
    assert widget.fallback_used?
    assert_equal "claude-opus-5", widget.served_model
  end

  test "a failed generation keeps the message and does not retry" do
    widget = generating_widget
    generator = mock
    generator.expects(:write).raises(Marzi::Generator::Error, "Claude declined")

    widget.generate!(generator: generator)

    assert widget.reload.failed?
    assert_equal "Claude declined", widget.error
  end

  test "a widget discarded while it waited is not generated" do
    widget = generating_widget
    widget.destroy!
    generator = mock
    generator.expects(:write).never

    widget.generate!(generator: generator)
  end

  test "a change is written in the background while the widget keeps running" do
    assert_enqueued_with(job: GenerateMarziWidgetJob, args: [ @widget ]) do
      @widget.request_change!(kind: "refine", request: "Show 6 months")
    end

    assert @widget.reload.ready?
    assert_equal({ "kind" => "refine", "request" => "Show 6 months", "status" => "generating" }, @widget.pending_change.slice("kind", "request", "status"))
    assert_raises(ActiveRecord::RecordNotSaved) { @widget.request_change!(kind: "refine", request: "again") }
    assert_raises(ActiveRecord::RecordNotSaved) { marzi_widgets(:awaiting).request_change!(kind: "refine", request: "x") }
  end

  test "a refine sends the request and the current code, and waits for approval" do
    @widget.request_change!(kind: "refine", request: "Show 6 months")
    generator = mock
    generator.expects(:write).with("widget-refine", @widget, request: "Show 6 months", previous: @widget.html, fault: nil).returns(change_reply)

    @widget.generate!(generator: generator)

    change = @widget.reload.pending_change
    assert_equal "awaiting_approval", change["status"]
    assert_equal "<p>new</p>", change["html"]
    assert_equal [ "balanceSheet.get", "accounts.list" ], change["capabilities"]
    assert_equal "<div id=\"chart\">Net worth</div>", @widget.html, "the live version is unchanged"
  end

  test "a repair sends the code and the fault" do
    @widget.request_change!(kind: "repair", fault: "Message: boom\nWhere: not reported")
    generator = mock
    generator.expects(:write).with("widget-repair", @widget, request: nil, previous: @widget.html, fault: "Message: boom\nWhere: not reported").returns(change_reply)

    @widget.generate!(generator: generator)

    assert_equal "awaiting_approval", @widget.reload.pending_change["status"]
  end

  test "an approved change replaces the widget and keeps the old version for undo" do
    @widget.update!(state: '{"months":12}')
    old_html = @widget.html
    write_change(@widget)

    @widget.approve_change!([ "accounts.list", "transactions.list" ])

    @widget.reload
    assert_equal "<p>new</p>", @widget.html
    assert_equal [ "accounts.list" ], @widget.granted_capabilities
    assert_equal old_html, @widget.previous["html"]
    assert_equal [ "balanceSheet.get" ], @widget.previous["granted_capabilities"]
    assert_equal '{"months":12}', @widget.state
    assert_nil @widget.pending_change
    assert_equal "applied", @widget.refinements.last["status"]
    assert_not @widget.refinements.last.key?("html"), "history keeps no code"
  end

  test "undo swaps the two versions, so a second undo redoes" do
    write_change(@widget)
    @widget.approve_change!([ "balanceSheet.get" ])

    @widget.undo!
    assert_equal "<div id=\"chart\">Net worth</div>", @widget.reload.html

    @widget.undo!
    assert_equal "<p>new</p>", @widget.reload.html
  end

  test "nothing to undo, or no change to approve, is refused" do
    assert_raises(ActiveRecord::RecordNotSaved) { @widget.undo! }
    assert_raises(ActiveRecord::RecordNotSaved) { @widget.approve_change!([]) }
  end

  test "a discarded change closes without touching the widget" do
    write_change(@widget)

    @widget.discard_change!

    assert_nil @widget.reload.pending_change
    assert_equal "discarded", @widget.refinements.last["status"]
    assert_nil @widget.previous
  end

  test "the slot id names the version" do
    id = @widget.slot_dom_id
    assert_equal id, MarziWidget.find(@widget.id).slot_dom_id

    @widget.html = "<p>other</p>"
    assert_not_equal id, @widget.slot_dom_id
    assert_match(/\Amarzi_slot_#{@widget.id}_\h{12}\z/, @widget.slot_dom_id)
  end

  test "widgets go with their user" do
    member = users(:family_member)

    assert_difference -> { MarziWidget.count }, -member.marzi_widgets.count do
      member.destroy
    end
  end

  private
    def change_reply
      reply = Marzi::Reply.parse("<title>Net worth</title><capabilities>balanceSheet.get, accounts.list</capabilities><libs></libs><widget><p>new</p></widget>")
      [ reply, Marzi::Generator::Result.new(text: "", stop_reason: "end_turn", served_model: "claude-opus-5-5", fallback_used: false, usage: {}) ]
    end

    def write_change(widget)
      widget.request_change!(kind: "refine", request: "Show 6 months")
      generator = stub(write: change_reply)
      widget.generate!(generator: generator)
      widget.reload
    end

    def generating_widget
      @user.marzi_widgets.create!(family: @user.family, prompt: "Top merchants", status: :generating)
    end
end
