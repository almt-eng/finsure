class Settings::TelegramsController < ApplicationController
  layout "settings"

  before_action :require_preview_features!
  before_action :set_link
  before_action :require_admin!, only: :register_webhook

  def show
    @breadcrumbs = [ [ t("breadcrumbs.home"), root_path ], [ t("breadcrumbs.telegram"), nil ] ]
    @configured = Telegram.configured?
    @token = flash[:telegram_link_token]
    @bot_username = Telegram.bot_username if @configured
    @accounts = Current.family.accounts.writable_by(Current.user).visible.alphabetically
  end

  # A fresh one-time code. It's shown once, through the flash, and only its digest is stored.
  def link
    flash[:telegram_link_token] = @link.issue_link_token!
    redirect_to settings_telegram_path
  end

  def update
    if @link.update(link_params)
      redirect_to settings_telegram_path, notice: t(".saved")
    else
      redirect_to settings_telegram_path, alert: @link.errors.full_messages.to_sentence
    end
  end

  def destroy
    @link.unlink!
    redirect_to settings_telegram_path, notice: t(".unlinked")
  end

  def register_webhook
    Telegram.register_webhook!
    redirect_to settings_telegram_path, notice: t(".registered", url: Telegram.webhook_url)
  rescue Telegram::Client::Error => error
    redirect_to settings_telegram_path, alert: t(".register_failed", error: error.message)
  end

  private
    def set_link
      @link = Current.user.telegram_link || Current.user.build_telegram_link
    end

    def link_params
      params.require(:telegram_link).permit(:reminder_time, :default_account_id)
    end

    def require_admin!
      redirect_to settings_telegram_path, alert: t(".admin_only") unless Current.user.admin?
    end
end
