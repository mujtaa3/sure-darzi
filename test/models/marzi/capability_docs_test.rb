require "test_helper"

class Marzi::CapabilityDocsTest < ActiveSupport::TestCase
  setup do
    @family = families(:dylan_family)
    @docs = Marzi::CapabilityDocs.new(family: @family)
  end

  test "documents every registered capability with its allowed arguments and response shape" do
    text = @docs.capabilities_text

    Marzi::Capability.all.each do |capability|
      assert_includes text, "### #{capability.name}"
      capability.params.each { |name| assert_includes text, "- `#{name}`" }
    end
    assert_includes text, "amount_decimal"
    assert_includes text, "Positive is an outflow, negative an inflow."
    assert_includes text, "Arguments: none. Call it with `{}`."
  end

  test "lists no argument the endpoint accepts but the registry does not" do
    text = @docs.capabilities_text
    transactions = text[/### transactions\.list.*?(?=### )/m]

    assert_not_includes transactions, "`external_id`"
    assert_includes transactions, "`start_date`"
  end

  test "host notes give the date and currency, never household data" do
    text = @docs.capabilities_text

    assert_includes text, "The household's currency is #{@family.currency}."
    assert_match(/Today is \d{4}-\d{2}-\d{2}\./, text)
    @family.accounts.each { |account| assert_not_includes text, account.name }
  end

  test "libraries cover the theme and every vendored library" do
    text = @docs.libraries_text

    assert_includes text, "`theme`: always loaded"
    assert_includes text, "--sure-chart-1"
    Marzi::Library.all.each { |library| assert_includes text, "`#{library.name}`" }
  end
end
