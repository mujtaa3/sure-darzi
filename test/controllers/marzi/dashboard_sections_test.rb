require "test_helper"

class Marzi::DashboardSectionsTest < ActionDispatch::IntegrationTest
  setup do
    sign_in @user = users(:family_admin)
    @widget = marzi_widgets(:net_worth)
    @key = @widget.section_key
  end

  test "an approved widget is a dashboard section with its slot" do
    get root_path

    assert_response :ok
    assert_select "section[data-section-key='#{@key}']" do
      assert_select "h2", text: @widget.title
      assert_select "##{@widget.slot_dom_id}[data-controller='marzi-widget'][data-turbo-permanent]"
      assert_select "[data-testid='marzi-widget-menu']"
    end
  end

  test "a widget section carries the AI mark and Sure's own sections do not" do
    get root_path

    assert_select "section[data-section-key='#{@key}'] .marzi-ai-mark[role='img'][aria-label='Written by Claude']", count: 1
    assert_select "section[data-section-key='#{@key}'] .marzi-ai-mark--busy", count: 0
    assert_select "section[data-section-key='net_worth_chart'] .marzi-ai-mark", count: 0
  end

  test "the AI mark turns fast while Claude writes a change" do
    @widget.request_change!(kind: "refine", request: "Make it blue")

    get root_path

    assert_select "section[data-section-key='#{@key}'] .marzi-ai-mark.marzi-ai-mark--busy", count: 1
  end

  test "widgets that are not approved, and other users' widgets, are not sections" do
    get root_path

    assert_select "section[data-section-key='#{marzi_widgets(:awaiting).section_key}']", count: 0
    assert_select "section[data-section-key='#{marzi_widgets(:member_widget).section_key}']", count: 0
  end

  test "a widget title is shown as text, never looked up or rendered as HTML" do
    @widget.update!(title: "pages.dashboard.net_worth_chart.title <b>x</b>")

    get root_path

    assert_select "section[data-section-key='#{@key}'] h2", text: "pages.dashboard.net_worth_chart.title <b>x</b>"
    assert_select "section[data-section-key='#{@key}'] h2 b", count: 0
  end

  test "widgets take their place in the shared section order" do
    @user.update_dashboard_preferences({ "section_order" => [ @key, "net_worth_chart", "balance_sheet" ] })

    get root_path

    keys = css_select("section[data-section-key]").map { |s| s["data-section-key"] }
    assert_equal @key, keys.first
    assert_operator keys.index("net_worth_chart"), :<, keys.index("balance_sheet")
  end

  test "a widget is hidden and offered back like any section" do
    patch dashboard_section_hidden_path(@key), params: { hidden: true }
    assert_redirected_to root_path(customize: true, hidden_section: @key)

    get root_path(customize: true)
    assert_select "section[data-section-key='#{@key}']", count: 0
    assert_select "form[action='#{dashboard_section_hidden_path(@key)}'] input[name='hidden'][value='false']"
    assert_select "button", text: @widget.title

    patch dashboard_section_hidden_path(@key), params: { hidden: false }
    assert_equal [], @user.reload.dashboard_hidden_sections
  end

  test "only the user's own approved widgets can be hidden" do
    [ marzi_widgets(:member_widget), marzi_widgets(:awaiting) ].each do |widget|
      patch dashboard_section_hidden_path(widget.section_key), params: { hidden: true }
      assert_response :not_found
    end
    patch dashboard_section_hidden_path("marzi_#{SecureRandom.uuid}"), params: { hidden: true }
    assert_response :not_found

    assert_equal [], @user.reload.dashboard_hidden_sections
  end

  test "collapse and height preferences apply to a widget" do
    patch "/dashboard/preferences", params: {
      preferences: { collapsed_sections: { @key => true }, dashboard_section_layout: { @key => { height: "tall" } } }
    }, as: :json
    assert_response :ok

    get root_path

    assert_select "section[data-section-key='#{@key}'][data-dashboard-section-collapsed-value='true']"
    assert_select "section[data-section-key='#{@key}'][style*='--dash-widget-h: 416px']"
  end

  test "deleting a widget removes it and every preference that names it" do
    @user.update_dashboard_preferences({
      "section_order" => [ @key, "balance_sheet" ],
      "collapsed_sections" => { @key => true, "balance_sheet" => true },
      "dashboard_section_layout" => { @key => { "height" => "tall" } }
    })
    @user.update_dashboard_section_hidden(@key, true)

    assert_difference -> { MarziWidget.count }, -1 do
      delete marzi_widget_path(@widget)
    end

    assert_redirected_to root_path
    prefs = @user.reload.preferences
    assert_equal [ "balance_sheet" ], prefs["section_order"]
    assert_equal({ "balance_sheet" => true }, prefs["collapsed_sections"])
    assert_not prefs["dashboard_section_layout"].key?(@key)
    assert_equal [], prefs["hidden_sections"]
  end

  test "another user's widget cannot be deleted" do
    assert_no_difference -> { MarziWidget.count } do
      delete marzi_widget_path(marzi_widgets(:member_widget))
    end

    assert_response :not_found
  end
end
