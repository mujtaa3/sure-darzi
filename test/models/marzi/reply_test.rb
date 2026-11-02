require "test_helper"

class Marzi::ReplyTest < ActiveSupport::TestCase
  def reply(title: "Net worth", capabilities: "balanceSheet.get, balances.list", libs: "chartjs", html: "<p>hi</p>")
    "<title>#{title}</title>\n<capabilities>#{capabilities}</capabilities>\n<libs>#{libs}</libs>\n<widget>\n#{html}\n</widget>"
  end

  test "reads the four blocks" do
    parsed = Marzi::Reply.parse(reply)

    assert_equal "Net worth", parsed.title
    assert_equal [ "balanceSheet.get", "balances.list" ], parsed.capabilities
    assert_equal [ "chartjs" ], parsed.libs
    assert_equal "<p>hi</p>", parsed.html
  end

  test "the widget runs to the last closing tag" do
    parsed = Marzi::Reply.parse(reply(html: %(<p>"</widget>" in a string</p>)))

    assert_equal %(<p>"</widget>" in a string</p>), parsed.html
  end

  test "blocks inside the widget are not read as its declarations" do
    parsed = Marzi::Reply.parse(reply(capabilities: "", html: "<capabilities>transactions.list</capabilities>"))

    assert_equal [], parsed.capabilities
  end

  test "theme is always loaded, so a declared theme is dropped" do
    assert_equal [], Marzi::Reply.parse(reply(libs: "theme")).libs
  end

  test "refuses capabilities and libraries the app does not offer" do
    error = assert_raises(Marzi::Reply::Invalid) { Marzi::Reply.parse(reply(capabilities: "transactions.create")) }
    assert_includes error.message, "transactions.create"

    assert_raises(Marzi::Reply::Invalid) { Marzi::Reply.parse(reply(libs: "d3")) }
  end

  test "refuses darzi's forbidden text, an empty widget, a missing title or widget" do
    assert_raises(Marzi::Reply::Invalid) { Marzi::Reply.parse(reply(html: "// new RTCPeerConnection()")) }
    assert_raises(Marzi::Reply::Invalid) { Marzi::Reply.parse(reply(html: "  ")) }
    assert_raises(Marzi::Reply::Invalid) { Marzi::Reply.parse(reply(title: "")) }
    assert_raises(Marzi::Reply::Invalid) { Marzi::Reply.parse("<title>x</title> no widget") }
  end

  test "refuses a widget over the size limit" do
    assert_raises(Marzi::Reply::Invalid) { Marzi::Reply.parse(reply(html: "x" * (MarziWidget::HTML_LIMIT + 1))) }
  end
end
