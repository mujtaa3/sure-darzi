# A dashboard widget that Claude wrote through darzi for one user, who approved
# what it may read. Its HTML runs inside darzi's sandboxed frame in the browser.
# The widget never sees a row unless the host fetches it through a capability the
# user granted, and the server checks every such call (Marzi::CapabilityEndpoint).
#
# Widgets belong to one user and are never shared with the rest of the family.
# `previous` holds the version before the last refine, for a one-level undo.
class MarziWidget < ApplicationRecord
  PROMPT_LIMIT = 4_000
  CHANGE_KINDS = %w[refine repair].freeze
  OPEN_CHANGE_STATUSES = %w[generating awaiting_approval failed].freeze
  # What one version of a widget is: undo swaps these with `previous`.
  VERSION_FIELDS = %w[title html requested_capabilities granted_capabilities libs served_model fallback_used].freeze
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

  # The slot's DOM id names this version: Turbo keeps a permanent element whose
  # id is unchanged, so a refined or undone widget needs a new id to render.
  def slot_dom_id
    version = Digest::SHA256.hexdigest([ html, granted_capabilities, libs ].to_json).first(12)
    "marzi_slot_#{id}_#{version}"
  end

  # The registry entries for this widget's grants, in grant order.
  def granted_capability_definitions
    granted_capabilities.filter_map { |name| Marzi::Capability.find(name) }
  end

  def generate_later
    update!(status: :generating, error: nil)
    GenerateMarziWidgetJob.perform_later(self)
  end

  # Asks Claude for the widget, or for the pending change to a live one. The
  # result waits for the user's approval; a failure is kept as a message and
  # never retried on its own, since each attempt is a paid model call.
  def generate!(generator: Marzi::Generator.new)
    return unless MarziWidget.exists?(id) # discarded while it waited

    reload
    if generating?
      write_widget(generator)
    elsif ready? && pending_change&.dig("status") == "generating"
      write_change(generator)
    end
  end

  # The open refine or repair, or nil. Closed changes stay in `refinements`.
  def pending_change
    change = refinements.last
    change if change.is_a?(Hash) && OPEN_CHANGE_STATUSES.include?(change["status"])
  end

  # A new version is written in the background while the current one keeps
  # running. Any earlier open change is discarded.
  def request_change!(kind:, request: nil, fault: nil)
    raise ArgumentError, "unknown change #{kind}" unless CHANGE_KINDS.include?(kind)
    raise ActiveRecord::RecordNotSaved.new("widget is busy", self) unless ready? && pending_change&.dig("status") != "generating"

    close_pending_change("discarded")
    entry = { "kind" => kind, "request" => request, "fault" => fault, "status" => "generating", "requested_at" => Time.current.iso8601 }
    self.refinements = refinements + [ entry.compact ]
    save!
    GenerateMarziWidgetJob.perform_later(self)
  end

  # The approved change becomes the widget; the version it replaces is kept
  # for one undo. Saved state is kept either way.
  def approve_change!(names)
    change = pending_change
    raise ActiveRecord::RecordNotSaved.new("no change to approve", self) unless change&.dig("status") == "awaiting_approval"

    self.previous = version_snapshot
    assign_attributes(
      title: change["title"], html: change["html"], libs: change["libs"],
      requested_capabilities: change["capabilities"],
      granted_capabilities: change["capabilities"] & Array(names).map(&:to_s),
      served_model: change["served_model"], fallback_used: change["fallback_used"], usage: change["usage"] || {}
    )
    close_pending_change("applied")
    save!
  end

  def discard_change!
    close_pending_change("discarded")
    save!
  end

  # Swaps the current version with the one before it, so a second undo redoes.
  def undo!
    raise ActiveRecord::RecordNotSaved.new("nothing to undo", self) if previous.blank?

    current = version_snapshot
    assign_attributes(previous.slice(*VERSION_FIELDS))
    self.previous = current
    save!
  end

  # The user's answer to the approval step. Only names the widget asked for can be
  # granted; anything else is dropped, never added.
  def approve!(names)
    update!(status: :ready, granted_capabilities: requested_capabilities & Array(names).map(&:to_s))
  end

  private
    def write_widget(generator)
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

    def write_change(generator)
      change = pending_change
      template = change["kind"] == "repair" ? "widget-repair" : "widget-refine"
      reply, result = generator.write(template, self, request: change["request"], previous: html, fault: change["fault"])
      update_pending_change(
        "status" => "awaiting_approval", "title" => reply.title, "html" => reply.html,
        "capabilities" => reply.capabilities, "libs" => reply.libs,
        "served_model" => result.served_model, "fallback_used" => result.fallback_used, "usage" => result.usage
      )
    rescue Marzi::Generator::Error => e
      update_pending_change("status" => "failed", "error" => e.message)
    rescue StandardError => e
      Rails.error.report(e, context: { marzi_widget_id: id })
      update_pending_change("status" => "failed", "error" => I18n.t("marzi.generator.unexpected"))
    end

    def update_pending_change(attributes)
      self.refinements = refinements[0...-1] + [ refinements.last.merge(attributes) ]
      save!
    end

    # History keeps what was asked and what happened, not the code.
    def close_pending_change(status)
      return unless pending_change

      closed = pending_change.except("html", "usage").merge("status" => status, "closed_at" => Time.current.iso8601)
      self.refinements = refinements[0...-1] + [ closed ]
    end

    def version_snapshot
      VERSION_FIELDS.index_with { |field| public_send(field) }
    end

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
