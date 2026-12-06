class Folego::SpreadsheetImportsController < Folego::BaseController
  EDITABLE_FIELDS = %w[include kind name amount first_month last_month installments_total group monthly_interest_rate].freeze

  before_action :set_import, only: %i[show apply]

  def new
    @import = Current.family.folego_spreadsheet_imports.new
    @breadcrumbs = folego_breadcrumbs("Importar planilha")
  end

  def create
    file = params.dig(:folego_spreadsheet_import, :file)
    @import = Current.family.folego_spreadsheet_imports.new(user: Current.user, filename: file.try(:original_filename))
    @import.file.attach(file) if file.present?

    unless @import.valid?
      render_new_with_alert("Envie um arquivo .xlsx ou .csv de até 2 MB.")
      return
    end

    # Read here, from the request's tempfile: the worker runs in another
    # container and cannot open files kept on this process's local disk.
    io = file.tempfile.tap(&:rewind)
    @import.grid = Folego::SpreadsheetReader.call(io, filename: file.original_filename)
    @import.save!
    Folego::InterpretSpreadsheetJob.perform_later(@import)
    redirect_to folego_spreadsheet_import_path(@import)
  rescue Folego::SpreadsheetReader::Error => e
    render_new_with_alert(e.message)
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
    def render_new_with_alert(message)
      @breadcrumbs = folego_breadcrumbs("Importar planilha")
      flash.now[:alert] = message
      render :new, status: :unprocessable_entity
    end

    def set_import
      @import = Current.family.folego_spreadsheet_imports.find(params[:id])
    end

    def folego_breadcrumbs(last)
      [ [ t("breadcrumbs.home"), root_path ], [ t("breadcrumbs.plan"), plan_path ], [ last, nil ] ]
    end

    # The proposal holds what the AI read; the form only carries the fields a
    # person can change. Months for one-offs come from the stored proposal.
    def reviewed_items
      edits = params.fetch(:items, {}).permit(@import.items.to_h { |item| [ item["id"], EDITABLE_FIELDS ] }).to_h
      @import.items.map { |item| item.merge(edits[item["id"]] || {}) }
    end
end
