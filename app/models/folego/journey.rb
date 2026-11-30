# The journey for someone who calls themselves disorganized: four stages
# (Organizar → Controlar → Respirar → Guardar), goals with progress and a
# streak of weeks in which most activities got done.
class Folego::Journey
  STAGES = [
    { key: "organizar", title: "Organizar", goal: "Plano montado e um método escolhido." },
    { key: "controlar", title: "Controlar", goal: "Gastos reais entrando e o mês sob acompanhamento." },
    { key: "respirar", title: "Respirar", goal: "O mês fecha no azul." },
    { key: "guardar", title: "Guardar", goal: "Três meses seguidos no azul e uma reserva começando." }
  ].freeze

  Stage = Data.define(:key, :title, :goal, :state)
  Goal = Data.define(:title, :detail, :progress)

  def initialize(family, forecast: Folego::Forecast.new(family), activities: [])
    @family = family
    @forecast = forecast
    @activities = activities
    @plan = Folego::Plan.for(family)
  end

  def current_stage_index
    @current_stage_index ||= if forecast.empty? || plan.method_key.blank? then 0
    elsif !forecast.current.positive? then 1
    elsif !forecast.months.first(3).all?(&:positive?) then 2
    else 3
    end
  end

  def stages
    STAGES.each_with_index.map do |stage, index|
      state = if index < current_stage_index then :done elsif index == current_stage_index then :current else :next end
      Stage.new(key: stage[:key], title: stage[:title], goal: stage[:goal], state: state)
    end
  end

  def goals
    [ blue_month_goal, debt_goal, reserve_goal ].compact
  end

  # Consecutive weeks, counting back from last week, in which at least half
  # of the activities were done. This week counts once it qualifies.
  def streak
    weeks = family.folego_activities.where("week_start < ?", Folego::Activity.week_start_for + 7)
                  .group(:week_start).pluck(:week_start, Arel.sql("COUNT(*)"), Arel.sql("COUNT(done_at)"))
                  .to_h { |week, total, done| [ week, done * 2 >= total ] }
    week = Folego::Activity.week_start_for
    count = weeks[week] ? 1 : 0
    week -= 7
    while weeks[week]
      count += 1
      week -= 7
    end
    count
  end

  def week_progress
    return 0 if activities.empty?

    activities.count(&:done?).fdiv(activities.size)
  end

  private
    attr_reader :family, :forecast, :activities, :plan

    def blue_month_goal
      return nil if forecast.empty?

      initial = plan.initial_gap
      progress = if forecast.gap.zero? then 1.0
      elsif initial.to_d.positive? then (1 - forecast.gap / initial).to_f.clamp(0, 1)
      else 0.0
      end
      detail = forecast.gap.zero? ? "#{label(forecast.current.month)} fecha no azul." : "Faltam #{money(forecast.gap)} em #{label(forecast.current.month)}."
      Goal.new(title: "Fechar o mês no azul", detail: detail, progress: progress)
    end

    def debt_goal
      rt = family.recurring_transactions.where(status: "active", bill_type: "installment", end_mode: "after_count").includes(:recurrence_rules).to_a.min_by do |series|
        RecurringTransaction::Schedule.for(series).occurrences_between(Date.current.beginning_of_month, Date.current >> 120).size
      end
      return nil unless rt

      total = rt.end_after_count.to_i
      left = RecurringTransaction::Schedule.for(rt).occurrences_between(Date.current.beginning_of_month, Date.current >> 120).size
      paid = (total - left).clamp(0, total)
      Goal.new(title: "Quitar #{rt.name}", detail: "#{paid} de #{total} parcelas pagas · faltam #{left}.", progress: total.positive? ? paid.fdiv(total) : 0)
    end

    def reserve_goal
      goal = family.goals.where(state: "active").order(:created_at).first
      return Goal.new(title: "Começar uma reserva", detail: "Crie uma meta quando o mês fechar no azul.", progress: 0.0) unless goal

      Goal.new(title: goal.name, detail: "#{money(goal.progress_amount)} de #{money(goal.target_amount)}.", progress: (goal.progress_percent.to_f / 100).clamp(0, 1))
    end

    def money(amount)
      Folego::Money.format(amount, forecast.currency)
    end

    def label(date)
      I18n.l(date, format: "%B").capitalize
    end
end
