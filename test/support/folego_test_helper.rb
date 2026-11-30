module FolegoTestHelper
  # Builds and saves a manual monthly series through the same path the app uses.
  def folego_series(family:, user:, name:, amount:, first_due_on:, kind: :bill, installments: nil, category: nil)
    attrs = {
      name: name,
      amount: amount.to_s,
      first_due_on: first_due_on.to_s,
      frequency_preset: "monthly",
      is_income: kind == :income,
      category_id: category&.id
    }
    series = RecurringTransaction::DeclaredBill.new(family: family, user: user, attrs: attrs).build
    if kind == :installment
      series.bill_type = "installment"
      series.end_mode = "after_count"
      series.end_after_count = installments
    end
    assert RecurringTransaction::DeclaredBill.save(series), series.errors.full_messages.to_sentence
    series
  end
end
