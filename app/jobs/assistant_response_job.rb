class AssistantResponseJob < ApplicationJob
  queue_as { Ai::Routes.queue_for(:chat) }

  # A question asked from Telegram is answered back in Telegram.
  after_perform { |job| Telegram::RelayReplyJob.relay_later(job.arguments.first) }

  def perform(message, assistant_message = nil)
    Ai::CallContext.job(message.chat.correlation_id) { message.request_response(assistant_message: assistant_message) }
  end
end
