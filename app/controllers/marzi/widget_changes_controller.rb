# A refine or a repair of a live widget. The new version is written in the
# background while the current one keeps running, and replaces it only after
# the user approves what it may read.
class Marzi::WidgetChangesController < ApplicationController
  include Marzi::DashboardRedirect

  before_action :set_widget
  before_action :require_generation, only: %i[new repair create]

  def new
  end

  # Shows the error text exactly as it would be sent, before anything is sent.
  def repair
    @fault = Marzi::Fault.from_params(params.fetch(:fault, {}))
    head :bad_request if @fault.message.blank?
  end

  def create
    case params[:kind]
    when "refine"
      request = params[:request].to_s.strip
      return render(:new, status: :unprocessable_entity) if request.blank? || request.length > MarziWidget::PROMPT_LIMIT

      @widget.request_change!(kind: "refine", request: request)
    when "repair"
      fault = Marzi::Fault.from_params(params.fetch(:fault, {}))
      return head :bad_request if fault.message.blank?

      @widget.request_change!(kind: "repair", fault: fault.to_prompt)
    else
      return head :bad_request
    end

    redirect_to marzi_widget_change_path(@widget)
  rescue ActiveRecord::RecordNotSaved
    head :conflict
  end

  def show
    @change = @widget.pending_change
    redirect_to root_path unless @change
  end

  def approve
    @widget.approve_change!(Array(params[:capabilities]))
    redirect_to dashboard_with(@widget), status: :see_other, notice: t("marzi.changes.approve.applied", title: @widget.title)
  rescue ActiveRecord::RecordNotSaved
    head :conflict
  end

  def destroy
    @widget.discard_change!
    redirect_to root_path, status: :see_other
  end

  private
    def set_widget
      @widget = Current.user.marzi_widgets.ready.find(params[:widget_id])
    end

    def require_generation
      return if Current.user.ai_enabled? && Marzi::Generator.available?

      redirect_to root_path, alert: t("marzi.widgets.new.unavailable")
    end
end
