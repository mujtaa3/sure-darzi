class Marzi::WidgetsController < ApplicationController
  include Marzi::DashboardRedirect

  before_action :require_generation, only: %i[new create retry]
  before_action :set_widget, only: %i[show approve retry undo destroy]

  def new
    @widget = Current.user.marzi_widgets.new
  end

  def create
    @widget = Current.user.marzi_widgets.new(family: Current.family, prompt: params.dig(:marzi_widget, :prompt).to_s.strip)

    if @widget.save
      @widget.generate_later
      redirect_to marzi_widget_path(@widget)
    else
      render :new, status: :unprocessable_entity
    end
  end

  def show
  end

  def approve
    return head :conflict unless @widget.awaiting_approval?

    @widget.approve!(Array(params[:capabilities]))
    redirect_to dashboard_with(@widget), status: :see_other, notice: t("marzi.widgets.approve.added", title: @widget.title)
  end

  def retry
    return head :conflict unless @widget.failed?

    @widget.generate_later
    redirect_to marzi_widget_path(@widget)
  end

  def undo
    @widget.undo!
    redirect_to dashboard_with(@widget), status: :see_other, notice: t("marzi.widgets.undo.done", title: @widget.title)
  rescue ActiveRecord::RecordNotSaved
    head :conflict
  end

  def destroy
    @widget.destroy!

    redirect_to root_path, status: :see_other, notice: t("marzi.widgets.section.deleted")
  end

  private
    def set_widget
      @widget = Current.user.marzi_widgets.find(params[:id])
    end

    def require_generation
      return if Current.user.ai_enabled? && Marzi::Generator.available?

      redirect_to root_path, alert: t("marzi.widgets.new.unavailable")
    end
end
