class Marzi::WidgetsController < ApplicationController
  def destroy
    widget = Current.user.marzi_widgets.find(params[:id])
    widget.destroy!

    redirect_to root_path, status: :see_other, notice: t("marzi.widgets.section.deleted")
  end
end
