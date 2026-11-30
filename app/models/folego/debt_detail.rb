# What the spreadsheet rarely says about a debt installment series: the
# monthly interest rate, the outstanding balance and who the lender is.
class Folego::DebtDetail < ApplicationRecord
  belongs_to :recurring_transaction

  validates :recurring_transaction_id, uniqueness: true
  validates :monthly_interest_rate, numericality: { greater_than_or_equal_to: 0, less_than: 100 }, allow_nil: true
  validates :outstanding_balance, numericality: { greater_than_or_equal_to: 0 }, allow_nil: true
end
