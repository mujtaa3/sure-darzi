require "test_helper"

class MarziHelperTest < ActionView::TestCase
  setup do
    @widget = marzi_widgets(:net_worth) # requested balanceSheet.get and balances.list, granted the first
  end

  test "the slot lists only granted capabilities, with their routes and allowlists" do
    data = marzi_widget_slot_data(@widget)
    capabilities = data[:marzi_widget_capabilities_value]

    assert_equal [ "balanceSheet.get" ], capabilities.keys
    spec = capabilities["balanceSheet.get"]
    assert_equal marzi_widget_capabilities_balance_sheet_path(@widget), spec[:url]
    assert_equal [], spec[:params]
    assert_equal Marzi::Capability.find("balanceSheet.get").description, spec[:description]
  end

  test "the slot is permanent and its widget HTML stays an escaped attribute" do
    @widget.html = %(<script>alert("x")</script><div data-x='1'>)

    html = render(partial: "marzi/widgets/slot", locals: { widget: @widget })
    slot = Nokogiri::HTML5.fragment(html).at_css("#marzi_slot_#{@widget.id}")

    assert_equal "true", slot["data-turbo-permanent"]
    assert_equal @widget.html, slot["data-marzi-widget-html-value"]
    assert_empty Nokogiri::HTML5.fragment(html).css("script")
    assert_includes slot["class"], "privacy-sensitive"
  end
end
