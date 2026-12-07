# frozen_string_literal: true

module BotRuntime
  class DelegationService
    # A constant so the spec can walk it against the real reflections: a renamed
    # association makes build_attachments rescue to [], indistinguishable from "no
    # media sent".
    ATTACHMENT_PRELOAD = { attachments: { file_attachment: :blob } }.freeze

    # Maximum characters of a quoted (in_reply_to) message forwarded as context.
    MAX_QUOTED_CONTENT_LENGTH = 500

    # has_attachments defaults to true so a caller that omits it still looks for
    # media instead of silently skipping it.
    def initialize(agent_bot, message, conversation, has_attachments: true, in_reply_to: nil, in_reply_to_external_id: nil)
      @agent_bot = agent_bot
      @message = message
      @conversation = conversation
      @has_attachments = has_attachments
      @in_reply_to = in_reply_to
      @in_reply_to_external_id = in_reply_to_external_id
    end

    def delegate
      event = build_message_event
      BotRuntime::SendEventJob.perform_later(event)

      Rails.logger.info "[BotRuntime::DelegationService] Event enqueued: " \
                        "conversation=#{@conversation.display_id} bot=#{@agent_bot.name}"
    end

    private

    def build_message_event
      {
        agent_bot_id: @agent_bot.id,
        conversation_id: @conversation.display_id,
        contact_id: stable_contact_id,
        message_id: @message.id.to_s,
        message_content: build_message_content,
        attachments: build_attachments,
        api_key: AgentBots::CredentialResolution.api_key_for(@agent_bot).to_s,
        outgoing_url: @agent_bot.outgoing_url.to_s,
        bot_config: build_bot_config,
        postback_url: build_postback_url,
        metadata: build_metadata
      }
    end

    # When the customer replies to (quotes) an earlier WhatsApp message, include
    # the quoted message text so the AI agent has full context (e.g. a tracking
    # code or order number shared days earlier). Private notes are never exposed.
    def build_message_content
      base_content = @message.content.to_s
      quoted_text = resolve_quoted_message_content
      return base_content if quoted_text.blank?

      prefix = "[Respondendo à mensagem anterior: \"#{quoted_text}\"]"
      base_content.present? ? "#{prefix}\n#{base_content}" : prefix
    end

    def resolve_quoted_message_content
      return nil if @in_reply_to.blank? && @in_reply_to_external_id.blank?

      quoted = find_quoted_message
      return nil if quoted.nil? || quoted.private?

      text = quoted.content.to_s.strip
      return nil if text.blank?

      text.truncate(MAX_QUOTED_CONTENT_LENGTH)
    rescue StandardError => e
      log_attachment_failure('resolve_quoted_message_content', e)
      nil
    end

    def find_quoted_message
      if @in_reply_to.present?
        msg = @conversation.messages.find_by(id: @in_reply_to)
        return msg if msg
      end

      return @conversation.messages.find_by(source_id: @in_reply_to_external_id) if @in_reply_to_external_id.present?

      nil
    end

    # EVO-2179: forward incoming media (image/audio/…) so the bot_runtime can pass
    # it to the AI processor as A2A file parts. Without this a media-only message
    # reaches the AI empty ("No content to process") — the agent never sees it.
    #
    # @message is an unpersisted Message.new with only the id set (see
    # AgentBotListener#create_message_from_payload), so its attachments are empty —
    # hence the reload. Gated on the payload, or every text message pays two queries
    # for a result that is always [].
    #
    # created_at orders media across a debounce window; the id is only a tie-break,
    # not send order (random UUID), which is fine as the inbound handlers create one
    # attachment per message.
    def build_attachments
      return [] unless @has_attachments

      persisted = @conversation.messages
                               .includes(ATTACHMENT_PRELOAD)
                               .find_by(id: @message.id)
      return [] if persisted.nil?

      persisted.attachments
               .sort_by { |att| [att.created_at, att.id.to_s] }
               .filter_map { |att| attachment_payload(att) }
    rescue StandardError => e
      log_attachment_failure('build_attachments', e)
      []
    end

    # The bot_runtime fetches this URL server-side, so it is an outbound media URL
    # like the ones handed to Evolution API / Evolution Go — not a browser URL.
    # BlobUrlOptions.outbound_media_url honors ACTIVE_STORAGE_URL (the host a
    # sibling container can reach; BACKEND_URL is browser-facing and is not
    # required to resolve inside the network) and signs the link with a 15-minute
    # TTL instead of the permanent signed id of Attachment#download_url. The TTL
    # covers the debounce window (seconds) plus the SendEventJob retries.
    #
    # Rescued per attachment: one broken record (a NULL file_type makes
    # with_attached_file? raise) must not drop the media of the whole message.
    def attachment_payload(att)
      return if att.file_type.blank?
      return unless att.file.attached? && att.with_attached_file?

      blob = att.file.blob
      {
        url: BlobUrlOptions.outbound_media_url(blob),
        content_type: blob.content_type,
        file_type: att.file_type
      }
    rescue StandardError => e
      log_attachment_failure("attachment #{att.id}", e)
      nil
    end

    def log_attachment_failure(context, error)
      Rails.logger.error(
        "[BotRuntime::DelegationService] #{context} failed " \
        "(message=#{@message.id} conversation=#{@conversation.display_id}): " \
        "#{error.class}: #{error.message}"
      )
    end

    def build_bot_config
      {
        debounce_time: @agent_bot.debounce_time || 0,
        message_signature: @agent_bot.message_signature.to_s,
        text_segmentation_enabled: @agent_bot.text_segmentation_enabled || false,
        text_segmentation_limit: @agent_bot.text_segmentation_limit || 300,
        text_segmentation_min_size: @agent_bot.text_segmentation_min_size || 50,
        delay_per_character: (@agent_bot.delay_per_character || 50).to_f
      }
    end

    def build_postback_url
      "#{BotRuntime::Config.postback_base_url}/webhooks/bot_runtime/postback/#{@conversation.display_id}"
    end

    def build_metadata
      contact = @conversation.contact
      {
        evoai_crm_event: 'message_created',
        evoai_crm_data: {
          event: 'message_created',
          conversation_id: @conversation.id,
          conversation: { id: @conversation.id, display_id: @conversation.display_id },
          inbox: { id: @conversation.inbox.id, name: @conversation.inbox.name },
          contact: { id: contact.id, name: contact.name }
        },
        agent_bot_id: @agent_bot.id,
        agent_bot_name: @agent_bot.name,
        contactId: contact.id,
        contactName: contact.name,
        inboxId: @conversation.inbox.id,
        contact: build_contact_data(contact)
      }
    end

    def build_contact_data(contact)
      {
        id: contact.id.to_s,
        name: contact.name,
        email: contact.email,
        phone_number: contact.phone_number,
        identifier: contact.identifier,
        type: contact.type,
        contact_type: contact.contact_type,
        blocked: contact.blocked,
        location: contact.location,
        country_code: contact.country_code,
        additional_attributes: contact.additional_attributes || {},
        custom_attributes: contact.custom_attributes || {},
        labels: contact.labels.pluck(:name)
      }
    end

    # Generate a deterministic int64 from the UUID contact_id.
    # Uses SHA256 truncated to 8 bytes, masked to positive int64.
    # Deterministic across processes and restarts (unlike String#hash).
    def stable_contact_id
      digest = Digest::SHA256.digest(@conversation.contact_id.to_s)
      digest.unpack1('Q>') & 0x7FFFFFFFFFFFFFFF
    end
  end
end
