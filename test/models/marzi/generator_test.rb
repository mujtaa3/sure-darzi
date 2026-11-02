require "test_helper"

# The Messages API is stubbed with recorded-shape SSE streams. No model is called.
class Marzi::GeneratorTest < ActiveSupport::TestCase
  URL = "https://api.anthropic.com/v1/messages?beta=true".freeze
  REPLY = <<~TEXT.freeze
    <title>Net worth</title>
    <capabilities>balanceSheet.get</capabilities>
    <libs></libs>
    <widget>
    <p id="v">...</p>
    </widget>
  TEXT

  setup do
    Marzi::Prompt.stubs(:dir).returns(Pathname(file_fixture_path).join("marzi_prompts"))
    @widget = marzi_widgets(:awaiting)
    @generator = Marzi::Generator.new(client: Anthropic::Client.new(api_key: "test-key", max_retries: 0))
  end

  test "streams one request with the model, effort, beta header and default fallbacks" do
    stub = stub_request(:post, URL).with { |request|
      body = JSON.parse(request.body)
      body["model"] == "claude-opus-5-5" && body["stream"] == true && body["max_tokens"] == 128_000 &&
        body["output_config"] == { "effort" => "high" } && body["fallbacks"] == "default" &&
        !body.key?("thinking") && !body.key?("betas") &&
        request.headers["Anthropic-Beta"] == "server-side-fallback-2026-07-01" &&
        body.dig("messages", 0, "content").include?("## The request\n\n#{@widget.prompt}")
    }.to_return(sse(text_blocks(REPLY)))

    reply, result = @generator.write("widget-author", @widget)

    assert_requested stub
    assert_equal "Net worth", reply.title
    assert_equal [ "balanceSheet.get" ], reply.capabilities
    assert_equal "claude-opus-5-5", result.served_model
    assert_not result.fallback_used
  end

  test "thinking is ignored and only text makes the reply" do
    events = [ *thinking_block(0), *text_block(1, REPLY) ]
    stub_request(:post, URL).to_return(sse(events, output_tokens: 900))

    reply, result = @generator.write("widget-author", @widget)

    assert_equal "<p id=\"v\">...</p>", reply.html
    assert_equal 900, result.usage[:output_tokens]
  end

  test "after a fallback mid-stream, the fallback model's text continues the reply" do
    head, tail = REPLY.split("Net ", 2)
    events = [
      *text_block(0, "#{head}Net "),
      { type: "content_block_start", index: 1, content_block: { type: "fallback", from: { model: "claude-opus-5-5" }, to: { model: "claude-opus-5" } } },
      { type: "content_block_stop", index: 1 },
      *text_block(2, tail)
    ]
    iterations = [
      { type: "message", input_tokens: 10, output_tokens: 3 },
      { type: "fallback_message", model: "claude-opus-5", input_tokens: 12, output_tokens: 40 }
    ]
    stub_request(:post, URL).to_return(sse(events, iterations: iterations))

    reply, result = @generator.write("widget-author", @widget)

    assert_equal "Net worth", reply.title
    assert result.fallback_used
    assert_equal "claude-opus-5", result.served_model
  end

  test "a sticky fallback is known from the usage iterations alone" do
    iterations = [ { type: "fallback_message", model: "claude-opus-5", input_tokens: 1, output_tokens: 2 } ]
    stub_request(:post, URL).to_return(sse(text_blocks(REPLY), model: "claude-opus-5", iterations: iterations))

    _, result = @generator.write("widget-author", @widget)

    assert result.fallback_used
    assert_equal "claude-opus-5", result.served_model
  end

  test "a refusal, a cut-off reply and a bad reply are errors for the user" do
    stub_request(:post, URL).to_return(
      sse([], stop_reason: "refusal"),
      sse(text_blocks("<title>x"), stop_reason: "max_tokens"),
      sse(text_blocks("no blocks at all"))
    )

    assert_equal I18n.t("marzi.generator.refused"), assert_raises(Marzi::Generator::Error) { @generator.write("widget-author", @widget) }.message
    assert_equal I18n.t("marzi.generator.too_long"), assert_raises(Marzi::Generator::Error) { @generator.write("widget-author", @widget) }.message
    assert_equal I18n.t("marzi.reply.no_widget"), assert_raises(Marzi::Generator::Error) { @generator.write("widget-author", @widget) }.message
  end

  test "an API failure is an error for the user without details of the request" do
    stub_request(:post, URL).to_return(status: 500, body: { type: "error", error: { type: "api_error", message: "boom" } }.to_json)

    error = assert_raises(Marzi::Generator::Error) { @generator.write("widget-author", @widget) }

    assert_includes error.message, "500"
    assert_not_includes error.message, "test-key"
  end

  test "is available only with a key and the prompt templates" do
    Marzi::Generator.stubs(:access_token).returns("key")
    assert Marzi::Generator.available?

    Marzi::Generator.stubs(:access_token).returns(nil)
    assert_not Marzi::Generator.available?
  end

  private
    def text_blocks(text)
      text_block(0, text)
    end

    def text_block(index, text)
      [
        { type: "content_block_start", index: index, content_block: { type: "text", text: "" } },
        *text.scan(/.{1,40}/m).map { |piece| { type: "content_block_delta", index: index, delta: { type: "text_delta", text: piece } } },
        { type: "content_block_stop", index: index }
      ]
    end

    def thinking_block(index)
      [
        { type: "content_block_start", index: index, content_block: { type: "thinking", thinking: "", signature: "" } },
        { type: "content_block_delta", index: index, delta: { type: "thinking_delta", thinking: "Plan the widget." } },
        { type: "content_block_delta", index: index, delta: { type: "signature_delta", signature: "sig" } },
        { type: "content_block_stop", index: index }
      ]
    end

    def sse(content_events, model: "claude-opus-5-5", stop_reason: "end_turn", output_tokens: 50, iterations: nil)
      usage = { output_tokens: output_tokens }
      usage[:iterations] = iterations if iterations
      events = [
        { type: "message_start", message: {
          id: "msg_test", type: "message", role: "assistant", model: model, content: [],
          stop_reason: nil, stop_sequence: nil, usage: { input_tokens: 10, output_tokens: 1 }
        } },
        *content_events,
        { type: "message_delta", delta: { stop_reason: stop_reason, stop_sequence: nil }, usage: usage },
        { type: "message_stop" }
      ]
      body = events.map { |event| "event: #{event[:type]}\ndata: #{event.to_json}\n\n" }.join
      { status: 200, headers: { "Content-Type" => "text/event-stream" }, body: body }
    end
end
