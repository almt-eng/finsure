# Picks a category for an expense typed into the bot, without a model call: the category this
# family last gave a transaction of the same name, else one a keyword points to, matched against
# the family's own category names (default names in any language, or common Portuguese names).
# Returns nil when unsure; the family's rules still run on the new transaction.
class Telegram::CategoryGuesser
  # Default-category key => words in a payee name that suggest it.
  KEYWORDS = {
    groceries: %w[mercado supermercado feira hortifruti sacolao acougue atacadao assai carrefour quitanda emporio],
    food_and_drink: %w[restaurante lanche lanchonete almoco jantar ifood rappi padaria cafe cafeteria pizza pizzaria
                       hamburguer burger bar cerveja sorvete delivery marmita acai sushi],
    transportation: %w[uber taxi gasolina combustivel posto estacionamento pedagio onibus metro trem bilhete cabify
                       etanol diesel],
    healthcare: %w[farmacia remedio medico consulta exame dentista hospital drogasil drogaria raia psicologo],
    shopping: %w[shopping roupa roupas loja amazon shopee magalu sapato tenis presente],
    entertainment: %w[cinema show ingresso teatro jogo game balada],
    utilities: %w[luz energia agua gas internet telefone celular],
    personal_care: %w[cabelo cabeleireiro salao barbeiro manicure estetica],
    home_improvement: %w[reforma leroy material construcao ferragem],
    mortgage_rent: %w[aluguel condominio financiamento],
    subscriptions: %w[netflix spotify assinatura prime disney hbo youtube icloud],
    insurance: %w[seguro],
    sports_and_fitness: %w[academia esporte smartfit pilates yoga],
    travel: %w[hotel airbnb viagem passagem pousada aereo],
    gifts_and_donations: %w[doacao dizimo oferta],
    taxes: %w[imposto iptu ipva darf],
    fees: %w[tarifa taxa juros anuidade multa],
    income: %w[salario recebi reembolso freela]
  }.freeze

  # Portuguese names a family might have given these categories.
  NAMES = {
    groceries: %w[mercado supermercado compras\ de\ mercado alimentacao],
    food_and_drink: %w[restaurantes restaurante alimentacao comida bares\ e\ restaurantes delivery],
    transportation: %w[transporte transportes carro mobilidade],
    healthcare: %w[saude farmacia],
    shopping: %w[compras],
    entertainment: %w[lazer entretenimento],
    utilities: %w[contas contas\ da\ casa servicos\ basicos],
    personal_care: %w[cuidados\ pessoais beleza],
    home_improvement: %w[casa manutencao],
    mortgage_rent: %w[moradia aluguel],
    subscriptions: %w[assinaturas],
    insurance: %w[seguros seguro],
    sports_and_fitness: %w[esportes academia],
    travel: %w[viagem viagens],
    gifts_and_donations: %w[presentes doacoes],
    taxes: %w[impostos],
    fees: %w[tarifas taxas],
    income: %w[renda receita salario]
  }.freeze

  def initialize(family)
    @family = family
  end

  def guess(name)
    return if name.blank?

    from_history(name) || from_keywords(name)
  end

  # A category named like `name` (what a receipt reader suggests), or nil.
  def find_by_name(name)
    target = normalize(name)
    target.present? ? categories.find { normalize(_1.name) == target } : nil
  end

  private
    attr_reader :family

    def from_history(name)
      family.transactions.joins(:entry).where.not(category_id: nil)
            .where("LOWER(entries.name) = ?", name.downcase.strip)
            .order("entries.date DESC, entries.created_at DESC").first&.category
    end

    def from_keywords(name)
      words = normalize(name).split
      KEYWORDS.each do |key, keywords|
        next unless words.intersect?(keywords)

        category = category_for(key)
        return category if category
      end
      nil
    end

    def category_for(key)
      names = Array(NAMES[key]) + LanguagesHelper::SUPPORTED_LOCALES.filter_map { I18n.t("models.category.defaults.#{key}", locale: _1, default: nil) }
      wanted = names.map { normalize(_1) }.to_set
      categories.find { wanted.include?(normalize(_1.name)) }
    end

    def categories = @categories ||= family.categories.to_a

    def normalize(text) = I18n.transliterate(text.to_s).downcase.gsub(/[^a-z0-9 ]/, " ").squish
end
