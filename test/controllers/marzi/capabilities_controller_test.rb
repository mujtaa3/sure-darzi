require "test_helper"

class Marzi::CapabilitiesControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:family_admin)
    @widget = marzi_widgets(:net_worth) # granted balanceSheet.get only
    sign_in @user
  end

  test "a granted capability returns the endpoint's own JSON" do
    get marzi_widget_capabilities_balance_sheet_path(@widget)

    assert_response :ok
    body = JSON.parse(response.body)
    assert_equal @user.family.currency, body["currency"]
    assert body.key?("net_worth")
  end

  test "every capability serves its endpoint when granted" do
    widget = @user.marzi_widgets.create!(
      family: @user.family, prompt: "everything", html: "<p></p>", status: :awaiting_approval,
      requested_capabilities: Marzi::Capability.names
    )
    widget.approve!(Marzi::Capability.names)

    Marzi::Capability.all.each do |capability|
      get capability_path(capability, widget)
      assert_response :ok, "#{capability.name}: #{response.body.first(200)}"
    end
  end

  test "a listed capability returns only accounts the user can see" do
    widget = @user.marzi_widgets.create!(
      family: @user.family, prompt: "accounts", html: "<p></p>", status: :awaiting_approval,
      requested_capabilities: [ "accounts.list" ]
    )
    widget.approve!([ "accounts.list" ])

    get marzi_widget_capabilities_accounts_path(widget), params: { per_page: 100 }

    assert_response :ok
    ids = JSON.parse(response.body)["accounts"].map { |a| a["id"] }
    assert_equal @user.family.accounts.accessible_by(@user).visible.pluck(:id).sort, ids.sort
  end

  test "a requested but ungranted capability is refused" do
    get marzi_widget_capabilities_balances_path(@widget)

    assert_response :forbidden
    assert_equal "capability_not_granted", JSON.parse(response.body)["error"]
  end

  test "a capability the widget never requested is refused" do
    get marzi_widget_capabilities_transactions_path(@widget)

    assert_response :forbidden
  end

  test "a widget that is not approved is refused" do
    get marzi_widget_capabilities_transactions_path(marzi_widgets(:awaiting))

    assert_response :forbidden
    assert_equal "widget_not_approved", JSON.parse(response.body)["error"]
  end

  test "another user's widget in the same family is not found" do
    get marzi_widget_capabilities_recurring_transactions_path(marzi_widgets(:member_widget))

    assert_response :not_found
  end

  test "another household's user gets not found" do
    sign_in users(:empty)

    get marzi_widget_capabilities_balance_sheet_path(@widget)

    assert_response :not_found
  end

  test "a malformed widget id is not found" do
    get "/marzi/widgets/not-a-uuid/capabilities/balance_sheet"

    assert_response :not_found
  end

  test "a parameter outside the allowlist is refused" do
    get marzi_widget_capabilities_balance_sheet_path(@widget), params: { per_page: 5 }

    assert_response :bad_request
    body = JSON.parse(response.body)
    assert_equal "unknown_parameter", body["error"]
    assert_equal "per_page", body["detail"]
  end

  test "an allowed parameter with a nested value is refused" do
    widget = @user.marzi_widgets.create!(
      family: @user.family, prompt: "t", html: "<p></p>", status: :awaiting_approval,
      requested_capabilities: [ "transactions.list" ]
    )
    widget.approve!([ "transactions.list" ])

    get marzi_widget_capabilities_transactions_path(widget), params: { search: { name: "x" } }

    assert_response :bad_request
  end

  test "a signed-out request is sent to sign in" do
    delete session_path(@user.sessions.order(:created_at).last)

    get marzi_widget_capabilities_balance_sheet_path(@widget)

    assert_redirected_to new_session_url
  end

  test "an API key does not open a capability route" do
    reset! # a fresh client with no session cookie
    key = ApiKey.create!(user: @user, name: "k", scopes: [ "read" ], display_key: "test_#{SecureRandom.hex(8)}", source: "mobile")

    headers = api_headers(key)
    get "/api/v1/balance_sheet", headers: headers
    assert_response :ok, "the key itself works on the API"

    get marzi_widget_capabilities_balance_sheet_path(@widget), headers: headers

    assert_redirected_to new_session_url
  end

  test "capability routes are GET only" do
    Marzi::Capability.all.each do |capability|
      path = capability_path(capability, @widget)
      %i[post put patch delete].each do |verb|
        assert_raises(ActionController::RoutingError, "#{verb} #{path}") do
          Rails.application.routes.recognize_path(path, method: verb)
        end
      end
    end
  end

  test "the registry and the routes agree" do
    Marzi::Capability.all.each do |capability|
      route = Rails.application.routes.recognize_path(capability_path(capability, @widget), method: :get)
      controller = "#{route[:controller]}_controller".classify.constantize

      assert_equal capability.name, controller.marzi_capability_name
      assert_operator controller, :<, Api::V1::BaseController
    end
  end

  private
    def capability_path(capability, widget)
      public_send("marzi_widget_capabilities_#{capability.key}_path", widget)
    end
end
