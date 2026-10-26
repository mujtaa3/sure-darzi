# What a widget saved with marzi.saveState, for its own user only. The runtime
# hands the host an opaque JSON string; it is stored as text and given back as is.
class Marzi::WidgetStatesController < ApplicationController
  before_action :set_widget

  def show
    render json: { state: @widget.state }
  end

  def update
    state = params[:state]
    return head :bad_request unless state.is_a?(String) && valid_json?(state)

    if @widget.update(state: state)
      head :no_content
    else
      render json: { error: @widget.errors.full_messages.to_sentence }, status: :unprocessable_entity
    end
  end

  private
    def set_widget
      @widget = Current.user.marzi_widgets.ready.find(params[:widget_id])
    end

    def valid_json?(text)
      JSON.parse(text)
      true
    rescue JSON::ParserError
      false
    end
end
