# Low priority, so a generation never holds up a chat reply in the AI capsule.
class GenerateMarziWidgetJob < ApplicationJob
  queue_as :ai_low_priority
  discard_on ActiveJob::DeserializationError

  def perform(widget)
    widget.generate!
  end
end
