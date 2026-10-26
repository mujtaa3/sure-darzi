require "test_helper"

class Marzi::WidgetStatesControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:family_admin)
    @widget = marzi_widgets(:net_worth)
    sign_in @user
  end

  test "state starts empty and comes back as saved" do
    get marzi_widget_state_path(@widget)
    assert_response :ok
    assert_nil JSON.parse(response.body)["state"]

    put marzi_widget_state_path(@widget), params: { state: '{"months":12}' }, as: :json
    assert_response :no_content

    get marzi_widget_state_path(@widget)
    assert_equal '{"months":12}', JSON.parse(response.body)["state"]
  end

  test "state that is not JSON text is refused" do
    put marzi_widget_state_path(@widget), params: { state: "{not json" }, as: :json
    assert_response :bad_request

    put marzi_widget_state_path(@widget), params: { state: { months: 12 } }, as: :json
    assert_response :bad_request
  end

  test "state over the size limit is refused" do
    big = { pad: "x" * MarziWidget::STATE_LIMIT }.to_json

    put marzi_widget_state_path(@widget), params: { state: big }, as: :json

    assert_response :unprocessable_entity
    assert_nil @widget.reload.state
  end

  test "another user's widget is not found" do
    get marzi_widget_state_path(marzi_widgets(:member_widget))
    assert_response :not_found

    put marzi_widget_state_path(marzi_widgets(:member_widget)), params: { state: "{}" }, as: :json
    assert_response :not_found
  end

  test "a widget that is not approved has no state" do
    get marzi_widget_state_path(marzi_widgets(:awaiting))

    assert_response :not_found
  end
end
