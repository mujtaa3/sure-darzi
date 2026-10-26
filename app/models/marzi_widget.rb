# A dashboard widget that Claude wrote through marzi for one user, who approved
# what it may read. Its HTML runs inside marzi's sandboxed frame in the browser.
# The widget never sees a row unless the host fetches it through a capability the
# user granted, and the server checks every such call (Marzi::CapabilityEndpoint).
#
# Widgets belong to one user and are never shared with the rest of the family.
# `previous` holds the version before the last refine, for a one-level undo.
class MarziWidget < ApplicationRecord
  PROMPT_LIMIT = 4_000
  HTML_LIMIT = 200_000
  STATE_LIMIT = 64_000 # bytes, mirrors chk_marzi_widgets_state_size

  belongs_to :family
  belongs_to :user

  enum :status, {
    generating: "generating",
    awaiting_approval: "awaiting_approval",
    ready: "ready",
    failed: "failed"
  }

  validates :prompt, presence: true, length: { maximum: PROMPT_LIMIT }
  validates :html, presence: true, if: -> { awaiting_approval? || ready? }
  validates :html, length: { maximum: HTML_LIMIT }
  validate :state_within_limit
  validate :user_in_family
  validate :capabilities_known
  validate :libraries_known
  validate :grants_were_requested

  scope :ordered, -> { order(:created_at) }

  after_destroy_commit :forget_dashboard_section, unless: :destroyed_by_association

  # The key this widget's section has in the user's dashboard preferences.
  def section_key
    "marzi_#{id}"
  end

  # True only for a live widget the user allowed to use this capability.
  def granted?(name)
    ready? && granted_capabilities.include?(name.to_s)
  end

  # The registry entries for this widget's grants, in grant order.
  def granted_capability_definitions
    granted_capabilities.filter_map { |name| Marzi::Capability.find(name) }
  end

  def generate_later
    update!(status: :generating, error: nil)
    GenerateMarziWidgetJob.perform_later(self)
  end

  # Asks Claude for the widget. The result waits for the user's approval; a
  # failure is kept as a message for the user and never retried on its own,
  # since each attempt is a paid model call.
  def generate!(generator: Marzi::Generator.new)
    return unless MarziWidget.generating.exists?(id) # discarded while it waited

    reload
    reply, result = generator.write("widget-author", self)
    update!(
      status: :awaiting_approval, title: reply.title, html: reply.html,
      requested_capabilities: reply.capabilities, libs: reply.libs, granted_capabilities: [],
      served_model: result.served_model, fallback_used: result.fallback_used, usage: result.usage
    )
  rescue Marzi::Generator::Error => e
    update!(status: :failed, error: e.message)
  rescue StandardError => e
    Rails.error.report(e, context: { marzi_widget_id: id })
    update!(status: :failed, error: I18n.t("marzi.generator.unexpected"))
  end

  # The user's answer to the approval step. Only names the widget asked for can be
  # granted; anything else is dropped, never added.
  def approve!(names)
    update!(status: :ready, granted_capabilities: requested_capabilities & Array(names).map(&:to_s))
  end

  private
    def forget_dashboard_section
      user.forget_dashboard_section(section_key)
    end

    def state_within_limit
      return if state.nil? || state.bytesize <= STATE_LIMIT

      errors.add(:state, :too_long, count: STATE_LIMIT)
    end

    def user_in_family
      return if user.nil? || family_id.nil? || user.family_id == family_id

      errors.add(:user, :invalid)
    end

    def capabilities_known
      unknown = requested_capabilities - Marzi::Capability.names
      errors.add(:requested_capabilities, :inclusion) if unknown.any?
    end

    def libraries_known
      errors.add(:libs, :inclusion) if (libs - Marzi::Library.names).any?
    end

    def grants_were_requested
      extra = granted_capabilities - requested_capabilities
      errors.add(:granted_capabilities, :invalid) if extra.any?
    end
end
