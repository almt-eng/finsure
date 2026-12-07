# Reads a short chat message as an expense or income, the way people type it: "gastei 52,90 no
# mercado", "uber 23", "ontem farmácia R$ 18,50", "recebi 3.200 salário". Returns nil for
# anything that reads as a question or a longer sentence, which goes to the assistant instead.
class Telegram::ExpenseParser
  Result = Data.define(:amount, :name, :date, :kind)

  MAX_WORDS = 8
  QUESTION = /\?|\A\s*(quanto|quanta|quantos|quantas|qual|quais|o que|oque|oq|como|quando|onde|por ?que|posso|devo|tenho|consigo|ser[aá]|me (diga|mostr|fal)|mostr|list|resum|what|how|when|which|can i|do i)/i
  INCOME = /\b(recebi|ganhei|sal[aá]rio|entrada|entrou|reembolso|caiu|income|received)\b/i
  # 1.234,56 · 1234,56 · 1234.56 · 52 — with an optional R$ before or "reais" after.
  AMOUNT = /(?<![\w,.])(?:r\$\s*)?(\d{1,3}(?:\.\d{3})+(?:,\d{1,2})?|\d+(?:[.,]\d{1,2})?)(?![\w,.]*\d)(?:\s*(?:reais|real|conto|contos|pila|r\$))?/i
  DAY_MONTH = %r{(?<!\d)(\d{1,2})/(\d{1,2})(?:/(\d{2}|\d{4}))?(?!\d)}
  RELATIVE_DAYS = { "anteontem" => 2, "ontem" => 1, "hoje" => 0 }.freeze
  # Words around the payee that aren't part of its name.
  FILLER = %w[gastei gasto gastamos paguei pago paga pagamos comprei compra compramos recebi ganhei foi foram
              de do da dos das no na nos nas em com um uma o a os as e pra para pro por pelo pela reais real
              r$ conto contos pila hoje ontem anteontem agora].freeze

  def self.parse(text, today: Date.current) = new(text, today:).parse

  def initialize(text, today:)
    @text, @today = text.to_s.strip, today
  end

  def parse
    return if @text.empty? || @text.start_with?("/") || @text.length > 200 || QUESTION.match?(@text)

    rest, date = extract_date(@text)
    match = amount_match(rest) or return
    amount = decimal(match[1])
    return unless amount&.positive?

    words = rest.sub(match[0], " ").split(/\s+/).compact_blank
    return if words.size > MAX_WORDS

    Result.new(amount:, name: name_from(words), date:, kind: INCOME.match?(@text) ? :income : :expense)
  end

  private
    # With more than one number ("99 táxi 23"), the one that looks like money wins, else the last.
    def amount_match(text)
      matches = text.to_enum(:scan, AMOUNT).map { Regexp.last_match }
      matches.find { _1[0].match?(/r\$|reais|real|,\d/i) } || matches.last
    end

    def extract_date(text)
      if (match = text.match(DAY_MONTH)) && (date = day_month(match))
        return [ text.sub(match[0], " "), date ]
      end

      word = RELATIVE_DAYS.keys.find { text.match?(/\b#{_1}\b/i) }
      [ text, word ? @today - RELATIVE_DAYS[word] : @today ]
    end

    # A dd/mm date without a year is the latest one not in the future.
    def day_month(match)
      day, month, year = match[1].to_i, match[2].to_i, match[3]&.to_i
      year += 2000 if year && year < 100
      date = Date.new(year || @today.year, month, day)
      date = date.prev_year if year.nil? && date > @today
      date unless date > @today
    rescue Date::Error
      nil
    end

    def decimal(raw)
      normalized = if raw.include?(",") then raw.delete(".").tr(",", ".")
      elsif raw.match?(/\.\d{3}\z/) then raw.delete(".")
      else raw
      end
      BigDecimal(normalized)
    rescue ArgumentError
      nil
    end

    def name_from(words)
      words = words.reject { _1.match?(/\Ar\$\z/i) }
      words = words.drop_while { filler?(_1) }.reverse.drop_while { filler?(_1) }.reverse
      words = words.reject { RELATIVE_DAYS.key?(_1.downcase) }
      words.join(" ").gsub(/[[:punct:]&&[^&'.-]]/, "").squish.upcase_first.presence
    end

    def filler?(word) = FILLER.include?(word.downcase.gsub(/[[:punct:]]/, ""))
end
