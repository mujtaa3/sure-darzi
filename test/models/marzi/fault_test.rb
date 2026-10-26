require "test_helper"

class Marzi::FaultTest < ActiveSupport::TestCase
  test "builds the repair prompt's fault lines" do
    fault = Marzi::Fault.from_params({ "name" => "TypeError", "message" => "Cannot read 'map'", "line" => "14", "column" => "22" })

    assert_equal "Error: TypeError\nMessage: Cannot read 'map'\nWhere: line 14, column 22 of the code above", fault.to_prompt
  end

  test "leaves out what the browser did not report" do
    assert_equal "Message: boom\nWhere: not reported", Marzi::Fault.from_params({ "message" => "boom" }).to_prompt
    assert_equal "Message: boom\nWhere: line 3 of the code above", Marzi::Fault.from_params({ "message" => "boom", "line" => "3", "column" => "0" }).to_prompt
  end

  test "cleans widget-written text: one line, no control characters or backticks, clamped" do
    fault = Marzi::Fault.from_params({ "name" => "E" * 100, "message" => "a\nb\tc `x`\u0000 #{"y" * 600} \xFF".dup.force_encoding("UTF-8") })

    assert_equal 40, fault.name.length
    assert_equal Marzi::Fault::MESSAGE_LIMIT, fault.message.length
    assert fault.message.start_with?("a b c 'x' ")
    assert fault.message.valid_encoding?
  end

  test "ignores a line or column that is not a positive number" do
    fault = Marzi::Fault.from_params({ "message" => "m", "line" => "-1", "column" => "x" })

    assert_nil fault.line
    assert_nil fault.column
  end
end
