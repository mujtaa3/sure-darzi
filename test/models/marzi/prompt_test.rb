require "test_helper"

class Marzi::PromptTest < ActiveSupport::TestCase
  setup do
    Marzi::Prompt.stubs(:dir).returns(Pathname(file_fixture_path).join("marzi_prompts"))
  end

  test "drops the developer header and fills every slot" do
    text = Marzi::Prompt.render("widget-author", capabilities: "CAPS", libraries: "LIBS", request: "net worth")

    assert text.start_with?("You are writing a **widget**")
    assert_not_includes text, "The template darzi ships"
    assert_includes text, "## Capabilities available to you\n\nCAPS"
    assert_includes text, "LIBS"
    assert_includes text, "## The request\n\nnet worth"
    assert_no_match(/\{\{[A-Z]+\}\}/, text)
  end

  test "fills all slots in one pass, so inserted text is never read as a slot" do
    text = Marzi::Prompt.render(
      "widget-repair", capabilities: "C", libraries: "L",
      previous: "code with {{FAULT}} and \\0 and $& inside", fault: "TypeError"
    )

    assert_includes text, "code with {{FAULT}} and \\0 and $& inside"
    assert_equal 1, text.scan("TypeError").size
  end

  test "a slot without a value is an error" do
    error = assert_raises(Marzi::Prompt::Missing) do
      Marzi::Prompt.render("widget-refine", capabilities: "C", libraries: "L", request: "r")
    end
    assert_includes error.message, "PREVIOUS"
  end

  test "only darzi's three templates can be loaded" do
    assert_raises(ArgumentError) { Marzi::Prompt.new("../../config/master") }
  end

  test "templates are available only when all three exist" do
    assert Marzi::Prompt.available?

    Marzi::Prompt.stubs(:dir).returns(Rails.root.join("tmp/no-marzi-prompts"))
    assert_not Marzi::Prompt.available?
  end
end
