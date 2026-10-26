require "test_helper"

class Marzi::WidgetsControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in @user = users(:family_admin)
    Marzi::Generator.stubs(:available?).returns(true)
    User.any_instance.stubs(:ai_enabled?).returns(true)
  end

  test "the dialog offers the four example requests" do
    get new_marzi_widget_path

    assert_response :ok
    assert_select "textarea[name='marzi_widget[prompt]']"
    I18n.t("marzi.widgets.new.examples").each_value do |example|
      assert_select "button[data-marzi-examples-request-param=?]", example[:request], text: example[:label]
    end
  end

  test "a request starts a generation in the background" do
    assert_enqueued_with(job: GenerateMarziWidgetJob) do
      post marzi_widgets_path, params: { marzi_widget: { prompt: "Top 10 merchants" } }
    end

    widget = @user.marzi_widgets.order(:created_at).last
    assert_redirected_to marzi_widget_path(widget)
    assert widget.generating?
    assert_equal @user.family, widget.family
  end

  test "an empty request is refused" do
    assert_no_enqueued_jobs do
      post marzi_widgets_path, params: { marzi_widget: { prompt: " " } }
    end

    assert_response :unprocessable_entity
  end

  test "without AI or a key there is no dialog and no generation" do
    Marzi::Generator.stubs(:available?).returns(false)

    get new_marzi_widget_path
    assert_redirected_to root_path

    assert_no_difference -> { MarziWidget.count } do
      post marzi_widgets_path, params: { marzi_widget: { prompt: "x" } }
    end
  end

  test "a generating widget polls for its status" do
    widget = @user.marzi_widgets.create!(family: @user.family, prompt: "x", status: :generating)

    get marzi_widget_path(widget)

    assert_select "turbo-frame#marzi_widget_status[data-controller='polling'][data-polling-url-value='#{marzi_widget_path(widget)}']"
  end

  test "approval lists each requested capability by the registry's description" do
    widget = marzi_widgets(:awaiting)
    widget.update!(requested_capabilities: [ "transactions.list", "accounts.list" ])

    get marzi_widget_path(widget)

    assert_select "turbo-frame#marzi_widget_status:not([data-controller])"
    %w[transactions.list accounts.list].each do |name|
      capability = Marzi::Capability.find(name)
      assert_select "input[type='checkbox'][name='capabilities[]'][value=?][checked]", name
      assert_select "label", text: /#{Regexp.escape(capability.description)}/
    end
  end

  test "approving grants only the ticked capabilities the widget asked for" do
    widget = marzi_widgets(:awaiting)
    widget.update!(requested_capabilities: [ "transactions.list", "accounts.list" ])

    patch approve_marzi_widget_path(widget), params: { capabilities: [ "transactions.list", "balanceSheet.get" ] }

    assert_redirected_to root_path(shown_section: widget.section_key)
    assert widget.reload.ready?
    assert_equal [ "transactions.list" ], widget.granted_capabilities
  end

  test "approving with nothing ticked grants nothing" do
    widget = marzi_widgets(:awaiting)

    patch approve_marzi_widget_path(widget)

    assert widget.reload.ready?
    assert_equal [], widget.granted_capabilities
  end

  test "only a widget waiting for approval can be approved" do
    patch approve_marzi_widget_path(marzi_widgets(:net_worth)), params: { capabilities: [ "balances.list" ] }

    assert_response :conflict
    assert_equal [ "balanceSheet.get" ], marzi_widgets(:net_worth).reload.granted_capabilities
  end

  test "a failed widget can be tried again" do
    widget = @user.marzi_widgets.create!(family: @user.family, prompt: "x", status: :failed, error: "no")

    get marzi_widget_path(widget)
    assert_select "div", text: /no/

    assert_enqueued_with(job: GenerateMarziWidgetJob) { post retry_marzi_widget_path(widget) }
    assert widget.reload.generating?
    assert_nil widget.error
  end

  test "another user's widget cannot be seen, approved or retried" do
    widget = marzi_widgets(:member_widget)
    widget.update!(status: :awaiting_approval)

    get marzi_widget_path(widget)
    assert_response :not_found
    patch approve_marzi_widget_path(widget), params: { capabilities: widget.requested_capabilities }
    assert_response :not_found
    post retry_marzi_widget_path(widget)
    assert_response :not_found
  end

  test "the dashboard offers the dialog and lists widgets in progress" do
    get root_path

    assert_select "a[href='#{new_marzi_widget_path}'][data-turbo-frame='modal']"
    assert_select "a[href='#{marzi_widget_path(marzi_widgets(:awaiting))}']", text: I18n.t("marzi.widgets.pending.review")
  end

  test "the dashboard hides the dialog when generation is unavailable" do
    Marzi::Generator.stubs(:available?).returns(false)

    get root_path

    assert_select "a[href='#{new_marzi_widget_path}']", count: 0
  end
end
