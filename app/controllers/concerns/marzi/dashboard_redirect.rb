# After a widget is added, changed or undone, the dashboard URL names it, as
# PagesController#update_section_hidden does: a visit to the same URL would be
# a morph refresh, which keeps the old permanent slot in place. The parameter
# also focuses the widget.
module Marzi::DashboardRedirect
  private
    def dashboard_with(widget)
      root_path(shown_section: widget.section_key)
    end
end
