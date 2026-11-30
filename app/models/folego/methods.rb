# The three ways to close the gap, computed with the family's own numbers so
# each one shows what it would do this month. The family picks one; the
# choice shapes the weekly activities and, for the targeted cut, becomes
# concrete proposed adjustments.
class Folego::Methods
  TITLES = {
    "weekly_envelopes" => "Envelopes semanais",
    "targeted_cut" => "Corte direcionado",
    "debt_attack" => "Atacar a dívida mais cara"
  }.freeze

  WEEKS_PER_MONTH = 4.33
  MAX_CUT = 0.25

  Option = Data.define(:key, :title, :tagline, :available, :closes, :result, :steps, :adjustments)

  def initialize(family, forecast: Folego::Forecast.new(family))
    @family = family
    @forecast = forecast
    @month = forecast.current.month
    @gap = forecast.gap
  end

  def options
    @options ||= [ weekly_envelopes, targeted_cut, debt_attack ]
  end

  def find(key)
    options.find { |option| option.key == key }
  end

  # The option that closes the month with the least effort.
  def recommended_key
    closing = options.select { |o| o.available && o.closes }
    (closing.find { |o| o.key == "targeted_cut" } || closing.first || options.find(&:available))&.key
  end

  private
    attr_reader :family, :forecast, :month, :gap

    def weekly_envelopes
      variable = envelopes.sum(&:monthly_amount)
      return unavailable("weekly_envelopes", "Envelopes semanais", "Precisa de gastos variáveis no plano (alimentação, combustível...).") if variable.zero?

      target = variable - gap
      weekly_now = variable / WEEKS_PER_MONTH
      weekly = [ target, 0 ].max / WEEKS_PER_MONTH
      closes = target.positive? && gap <= variable * MAX_CUT
      result = if gap.zero?
        "O mês já fecha no azul. Com #{money(weekly_now)} por semana para o dia a dia, ele continua assim."
      elsif closes
        "Com #{money(weekly)} por semana para o dia a dia (hoje #{money(weekly_now)}), o mês fecha no azul."
      else
        "Faltam #{money(gap)}: mais do que um quarto do dia a dia. Só os envelopes não fecham o mês; combine com outro método."
      end

      Option.new(
        key: "weekly_envelopes", title: TITLES["weekly_envelopes"],
        tagline: "Um valor por semana para tudo do dia a dia. Acabou, acabou.",
        available: true, closes: closes || gap.zero?, result: result,
        steps: [
          "Toda segunda o app mostra o limite da semana.",
          "Passou do limite numa semana? A diferença sai da semana seguinte.",
          "Importe o extrato uma vez por semana para o app saber quanto já foi."
        ],
        adjustments: []
      )
    end

    def targeted_cut
      candidates = Folego::AdjustmentCandidates.new(family, forecast: forecast).call
      cuts = []
      left = gap
      envelopes.sort_by { |e| -e.monthly_amount }.first(2).each do |envelope|
        break unless left.positive?

        cut = [ left, envelope.monthly_amount * MAX_CUT ].min
        new_amount = ((envelope.monthly_amount - cut) / 10).floor * 10
        cuts << Folego::Adjustment.build_for(family: family, kind: "reduce_envelope", target: envelope, source: "method",
                                             title: "Reduzir #{envelope.name} para #{money(new_amount)}",
                                             rationale: "Parte do corte direcionado: o gasto variável maior concentra o ajuste.",
                                             new_amount: new_amount)
        left -= cuts.last.monthly_impact
      end
      candidates.select { |c| c.kind == "pause_bill" }.sort_by { |c| -c.impact }.each do |candidate|
        break unless left.positive?

        cuts << Folego::Adjustment.build_for(family: family, kind: "pause_bill", target: candidate.target, source: "method",
                                             title: "Pausar #{candidate.name}", rationale: "Assinatura pausada até o mês fechar no azul.")
        left -= cuts.last.monthly_impact
      end

      return unavailable("targeted_cut", TITLES["targeted_cut"], "O mês já fecha no azul: não há o que cortar.") if gap.zero?
      return unavailable("targeted_cut", TITLES["targeted_cut"], "Precisa de gastos variáveis ou assinaturas no plano.") if cuts.empty?

      total = cuts.sum(&:monthly_impact)
      closes = total >= gap
      Option.new(
        key: "targeted_cut", title: TITLES["targeted_cut"],
        tagline: "Poucos cortes, nos lugares que mais pesam. O resto fica como está.",
        available: true, closes: closes,
        result: closes ? "#{cuts.size} #{cuts.size == 1 ? 'ajuste fecha' : 'ajustes fecham'} os #{money(gap)} que faltam." : "Os cortes cobrem #{money(total)} de #{money(gap)}. Falta #{money(gap - total)}.",
        steps: cuts.map(&:title) + [ "Acompanhe os envelopes cortados na tela Acompanhar." ],
        adjustments: cuts
      )
    end

    def debt_attack
      debt = target_debt
      return unavailable("debt_attack", TITLES["debt_attack"], "Nenhuma parcela com fim no plano.") unless debt

      rt, detail, remaining_count = debt
      rate = detail&.monthly_interest_rate
      remaining_total = detail&.outstanding_balance || (rt.amount.abs * remaining_count)
      bonus = family.folego_planned_entries.where(kind: "income").where("month >= ?", month).order(:month).find { |e| e.amount >= remaining_total * 0.3 }
      name = rt.name

      result = if bonus && bonus.amount >= remaining_total
        "Quitando #{name} com #{bonus.name} de #{label(bonus.month)} (#{money(bonus.amount)}), sobram #{money(rt.amount.abs)} por mês a partir de #{label(bonus.month.next_month)}."
      elsif bonus
        "Usar #{money(bonus.amount)} de #{bonus.name} (#{label(bonus.month)}) para abater #{name} encurta a dívida em cerca de #{(bonus.amount / rt.amount.abs).floor} parcelas."
      else
        "Faltam #{remaining_count} parcelas de #{money(rt.amount.abs)} em #{name}. Peça o saldo para quitação: antecipar costuma tirar juros."
      end

      Option.new(
        key: "debt_attack", title: TITLES["debt_attack"],
        tagline: rate ? "#{name} cobra #{rate.to_f.round(2).to_s.delete_suffix(".0")}% ao mês: cada real que sai dela antes rende mais que qualquer corte." : "Foco em encerrar #{name} antes, para liberar a parcela.",
        available: true, closes: gap.zero?,
        result: result + (gap.positive? ? " Não fecha este mês sozinho." : ""),
        steps: [
          "Peça ao credor o saldo para quitação de #{name}.",
          (bonus ? "Reserve #{bonus.name} para abater a dívida." : "Guarde qualquer dinheiro extra para antecipar parcelas."),
          "Pergunte se há desconto para quitar à vista."
        ],
        adjustments: []
      )
    end

    # The debt with the highest known monthly rate, else the one with the
    # biggest installment. Returns [series, detail, remaining installments].
    def target_debt
      debts = family.recurring_transactions.where(status: "active", bill_type: "installment").where.not(end_mode: "never").includes(:recurrence_rules).to_a
      details = Folego::DebtDetail.where(recurring_transaction_id: debts.map(&:id)).index_by(&:recurring_transaction_id)
      ranked = debts.filter_map do |rt|
        remaining = RecurringTransaction::Schedule.for(rt).occurrences_between(month, month >> 120).size
        [ rt, details[rt.id], remaining ] if remaining.positive?
      end
      ranked.max_by { |rt, detail, _| [ detail&.monthly_interest_rate.to_d, rt.amount.abs ] }
    end

    def unavailable(key, title, reason)
      Option.new(key: key, title: title, tagline: reason, available: false, closes: false, result: reason, steps: [], adjustments: [])
    end

    def envelopes
      @envelopes ||= family.folego_spending_envelopes.active_in(month).to_a
    end

    def money(amount)
      Folego::Money.format(amount, forecast.currency)
    end

    def label(date)
      I18n.l(date, format: "%b/%y")
    end
end
