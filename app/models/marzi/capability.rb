# The read-only capabilities a marzi widget may ask for. Each one is a GET on an
# existing Api::V1 endpoint, served to the signed-in browser by a thin subclass in
# app/controllers/marzi/capabilities/ (see Marzi::CapabilityEndpoint).
#
# `params` is the whole allowlist: a call with any other parameter is refused.
# What a call returns is limited by the endpoint's own scoping (the user's family
# and the accounts the user can see). The description is shown at generation and
# approval time; it documents, it never limits.
module Marzi
  class Capability < Data.define(:name, :key, :api_path, :params)
    PAGING = %w[page per_page].freeze

    ALL = [
      new(
        name: "transactions.list", key: "transactions", api_path: "/api/v1/transactions",
        params: PAGING + %w[
          start_date end_date account_id account_ids category_id category_ids
          merchant_id merchant_ids tag_ids min_amount max_amount type search
        ]
      ),
      new(name: "accounts.list", key: "accounts", api_path: "/api/v1/accounts", params: PAGING + %w[include_disabled]),
      new(
        name: "balances.list", key: "balances", api_path: "/api/v1/balances",
        params: PAGING + %w[account_id currency start_date end_date]
      ),
      new(name: "categories.list", key: "categories", api_path: "/api/v1/categories", params: PAGING + %w[parent_id roots_only]),
      new(name: "budgets.list", key: "budgets", api_path: "/api/v1/budgets", params: PAGING + %w[start_date end_date]),
      new(
        name: "recurringTransactions.list", key: "recurring_transactions", api_path: "/api/v1/recurring_transactions",
        params: PAGING + %w[account_id status]
      ),
      new(
        name: "cashFlow.get", key: "cash_flow", api_path: "/api/v1/cash_flow",
        params: %w[month start_date end_date group_by view include]
      ),
      new(name: "balanceSheet.get", key: "balance_sheet", api_path: "/api/v1/balance_sheet", params: [])
    ].index_by(&:name).freeze

    class << self
      def all
        ALL.values
      end

      def names
        ALL.keys
      end

      def find(name)
        ALL[name.to_s]
      end
    end

    def description
      I18n.t("marzi.capabilities.#{key}")
    end
  end
end
