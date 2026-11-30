# Fôlego (fork-only): the plan's method options, the chosen method, this
# week's activities, the goals and the journey stage, for chat and MCP.
class Assistant::Function::GetPlanJourney < Assistant::Function
  class << self
    def name
      "get_plan_journey"
    end

    def description
      <<~INSTRUCTIONS
        Get the family's plan journey (Fôlego planner): the three methods to close the monthly gap (weekly envelopes,
        targeted cut, attack the most expensive debt) with what each would do this month and which is recommended,
        the chosen method, this week's activities (done or not), the goals with progress, the stage
        (Organizar, Controlar, Respirar, Guardar), the streak of weeks and the plan's version history.
        Use it for "what should I do this week?", "which method fits me?", "how am I progressing?".
      INSTRUCTIONS
    end
  end

  def strict_mode?
    false
  end

  def call(_params = {})
    family = user.family
    forecast = Folego::Forecast.new(family)
    return { error: "No plan yet", hint: "Suggest importing the planning spreadsheet under Plan → Importar planilha." } if forecast.empty?

    plan = Folego::Plan.for(family)
    methods = Folego::Methods.new(family, forecast: forecast)
    activities = Folego::WeeklyActivities.new(family, user: user, forecast: forecast).ensure!
    journey = Folego::Journey.new(family, forecast: forecast, activities: activities)

    {
      plan_version: plan.version,
      chosen_method: plan.method_key,
      recommended_method: methods.recommended_key,
      methods: methods.options.map { |o| { key: o.key, title: o.title, available: o.available, closes_month: o.closes, result: o.result, steps: o.steps } },
      stage: journey.stages.find { |s| s.state == :current }&.title,
      streak_weeks: journey.streak,
      activities: activities.map { |a| { id: a.id, title: a.title, detail: a.body, done: a.done? } },
      goals: journey.goals.map { |g| { title: g.title, detail: g.detail, progress_percent: (g.progress * 100).round } },
      history: family.folego_plan_versions.recent.limit(5).map { |v| { version: v.number, reason: v.reason, date: v.created_at.to_date.iso8601 } }
    }
  end
end
