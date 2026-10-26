module DashboardHelper
  # Sure's sections name an i18n key. A marzi widget's section carries its own
  # title, written by the model: it is shown escaped and never looked up.
  def dashboard_section_title(section)
    section[:title_text] || t(section[:title])
  end
end
