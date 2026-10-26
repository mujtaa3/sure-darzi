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

  test "widgets go with their user" do
    member = users(:family_member)

    assert_difference -> { MarziWidget.count }, -member.marzi_widgets.count do
      member.destroy
    end
  end

  private
    def generating_widget
      @user.marzi_widgets.create!(family: @user.family, prompt: "Top merchants", status: :generating)
    end
end
