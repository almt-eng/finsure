class Folego::SpreadsheetImportsController < Folego::BaseController
  before_action :set_import, only: %i[show apply]

  def new
    @import = Current.family.folego_spreadsheet_imports.new
    @breadcrumbs = folego_breadcrumbs("Importar planilha")
  end

  def create
    file = params.dig(:folego_spreadsheet_import, :file)
    @import = Current.family.folego_spreadsheet_imports.new(user: Current.user, filename: file.try(:original_filename))
    @import.file.attach(file) if file.present?

    if @import.save
      Folego::InterpretSpreadsheetJob.perform_later(@import)
      redirect_to folego_spreadsheet_import_path(@import)
    else
      @breadcrumbs = folego_breadcrumbs("Importar planilha")
      flash.now[:alert] = "Envie um arquivo .xlsx ou .csv de até 2 MB."
      render :new, status: :unprocessable_entity
    end
  end

  def show
    @accounts = Account.writable_by(Current.user).visible.alphabetically if @import.review?
    @breadcrumbs = folego_breadcrumbs("Revisar planilha")
  end

  def apply
    unless @import.review?
      redirect_to folego_spreadsheet_import_path(@import), alert: "Esta importação não está mais em revisão."
      return
    end

    result = Folego::ProposalApplier.new(
      import: @import,
      user: Current.user,
      items: reviewed_items,
      account_id: params[:account_id]
    ).call

    redirect_to folego_forecast_path, notice: "Plano montado: #{result.created} itens criados, #{result.updated} atualizados."
  rescue Folego::ProposalApplier::Error, ActiveRecord::RecordInvalid => e
    redirect_to folego_spreadsheet_import_path(@import), alert: "Não consegui aplicar: #{e.message}"
  end

  private
    def set_import
      @import = Current.family.folego_spreadsheet_imports.find(params[:id])
    end

    def folego_breadcrumbs(last)
      [ [ t("breadcrumbs.home"), root_path ], [ t("breadcrumbs.plan"), plan_path ], [ last, nil ] ]
    end

    # The proposal holds what the AI read; the form only carries the fields a
    # person can change. Months for one-offs come from the stored proposal.
    def reviewed_items
      edits = params.fetch(:items, {}).permit!.to_h
      @import.items.map do |item|
        edit = edits[item["id"]] || {}
        item.merge(edit.slice("include", "kind", "name", "amount", "first_month", "last_month", "installments_total", "group", "monthly_interest_rate"))
      end
    end
end
