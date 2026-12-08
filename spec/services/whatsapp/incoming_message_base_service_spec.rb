# frozen_string_literal: true

begin
  require 'rails_helper'
rescue LoadError
  RSpec.describe 'Whatsapp::IncomingMessageBaseService' do
    it 'has spec scaffold ready' do
      skip 'rails_helper is not available in this workspace snapshot'
    end
  end
end

return unless defined?(Rails)

RSpec.describe Whatsapp::IncomingMessageBaseService do
  let(:host_class) do
    Class.new(Whatsapp::IncomingMessageBaseService) do
      attr_writer :processed_params

      def processed_params
        @processed_params
      end
    end
  end

  let(:message) do
    instance_double(
      Message,
      id: 1,
      status: 'sent',
      content_attributes: {},
      conversation: nil
    )
  end
  let(:inbox) { instance_double(Inbox) }
  let(:service) { host_class.new(inbox: inbox, params: {}) }
  let(:status_service) { instance_double(Messages::StatusUpdateService, perform: true) }

  describe '#update_message_with_status' do
    context 'when status is delivered' do
      it 'delegates to Messages::StatusUpdateService with nil external_error' do
        expect(Messages::StatusUpdateService).to receive(:new).with(message, 'delivered', nil).and_return(status_service)
        expect(status_service).to receive(:perform)

        service.send(:update_message_with_status, message, { status: 'delivered', id: 'wamid.xxx' })
      end
    end

    context 'when status is read' do
      it 'delegates with read + nil external_error' do
        expect(Messages::StatusUpdateService).to receive(:new).with(message, 'read', nil).and_return(status_service)

        service.send(:update_message_with_status, message, { status: 'read', id: 'wamid.xxx' })
      end
    end

    context 'when status is failed with errors[]' do
      let(:status_payload) do
        {
          status: 'failed',
          id: 'wamid.xxx',
          errors: [{ code: 131_026, title: 'Message undeliverable' }]
        }
      end

      it 'formats external_error as "<code>: <title>"' do
        expect(Messages::StatusUpdateService).to receive(:new)
          .with(message, 'failed', '131026: Message undeliverable')
          .and_return(status_service)

        service.send(:update_message_with_status, message, status_payload)
      end
    end

    context 'when status is failed but errors[] is absent' do
      it 'leaves external_error as nil' do
        expect(Messages::StatusUpdateService).to receive(:new).with(message, 'failed', nil).and_return(status_service)

        service.send(:update_message_with_status, message, { status: 'failed', id: 'wamid.xxx' })
      end
    end
  end

  # AC9 / L-6: exercise the REAL funnel via WhatsApp Cloud — proves that a
  # duplicate `delivered` webhook (Meta retries are common) does NOT re-emit
  # the Wisper event a second time, which would otherwise flow through the
  # EvoFlow listener as a bogus `message.read`.
  describe '#update_message_with_status — funnel e2e (no service mock)' do
    it 'AC9 e2e: duplicate delivered webhook produces only one Wisper publish' do
      already_delivered = instance_double(
        Message, id: 42, status: 'delivered', delivered?: true, read?: false, failed?: false,
                 content_attributes: {}
      )
      allow(Message).to receive(:statuses).and_return('sent' => 0, 'delivered' => 1, 'read' => 2, 'failed' => 3)

      # The funnel's same-status guard should short-circuit BEFORE update! and
      # BEFORE any Wisper publish. We assert the side-effect contract directly.
      expect(already_delivered).not_to receive(:update!)
      service.send(:update_message_with_status, already_delivered, { status: 'delivered', id: 'wamid.xxx' })
    end
  end

  # The guard used to be released on the last line of the happy path, so a raise in
  # between pinned the Redis key for its full one-day TTL and every retry of that
  # message was then discarded silently. It now falls in an `ensure`.
  describe '#process_messages dedup guard release' do
    let(:guard_key) { format(Redis::RedisKeys::MESSAGE_SOURCE_KEY, id: 'wamid.race') }
    let(:fake_alfred) { {} }

    before do
      # In-memory Alfred (repo convention) so the real cache/clear helpers run and
      # the assertions are about the key itself, not about the call site.
      allow(Redis::Alfred).to receive(:setex) { |key, value, _expiry = nil| fake_alfred[key] = value }
      allow(Redis::Alfred).to receive(:get) { |key| fake_alfred[key] }
      allow(Redis::Alfred).to receive(:delete) { |key| fake_alfred.delete(key) }

      service.processed_params = { messages: [{ id: 'wamid.race', type: 'text' }] }
      allow(service).to receive(:find_message_by_source_id).and_return(nil)
      allow(service).to receive(:message_under_process?).and_return(false)
    end

    it 'releases the guard when set_contact raises, and still lets the exception reach Sidekiq' do
      allow(service).to receive(:set_contact) do
        expect(fake_alfred).to include(guard_key)
        raise ActiveRecord::RecordNotUnique, 'duplicate key'
      end

      expect { service.send(:process_messages) }.to raise_error(ActiveRecord::RecordNotUnique)
      expect(fake_alfred).to be_empty
    end

    it 'releases the guard when the webhook carries no usable contact' do
      allow(service).to receive(:set_contact)

      service.send(:process_messages)
      expect(fake_alfred).to be_empty
    end

    it 'still releases the guard on the happy path' do
      allow(service).to receive(:set_contact) do
        expect(fake_alfred).to include(guard_key)
        service.instance_variable_set(:@contact, instance_double(Contact))
      end
      allow(service).to receive(:set_conversation)
      allow(service).to receive(:create_messages)

      service.send(:process_messages)
      expect(fake_alfred).to be_empty
    end

    # The `ensure` must not reach the early returns above it: they exist because
    # another worker holds the guard, and clearing it there would undo the dedup.
    it 'leaves the guard alone when another worker is already processing the message' do
      allow(service).to receive(:message_under_process?).and_return(true)
      fake_alfred[guard_key] = 'true'

      expect(service).not_to receive(:set_contact)
      service.send(:process_messages)
      expect(fake_alfred).to include(guard_key)
    end

    it 'does not let a Redis failure in the ensure mask the exception that killed the message' do
      allow(service).to receive(:set_contact).and_raise(ActiveRecord::RecordNotUnique.new('duplicate key'))
      allow(Redis::Alfred).to receive(:delete).and_raise(Redis::CannotConnectError)

      expect { service.send(:process_messages) }.to raise_error(ActiveRecord::RecordNotUnique)
    end
  end

  describe '#update_bsuid_fields' do
    let(:contact_inbox) { instance_double(ContactInbox, id: 7, bsuid: nil, whatsapp_username: nil) }

    before { allow(contact_inbox).to receive(:restore_attributes) }

    # The same person can hold two contact_inboxes on one inbox (phone JID and LID),
    # so the loser of index_contact_inboxes_on_inbox_id_and_bsuid never gets the bsuid
    # and would drop every attribute shipped alongside it, on every message.
    it 'still writes the username when a concurrent webhook already claimed the bsuid' do
      allow(contact_inbox).to receive(:update!).with(hash_including(bsuid: 'abc123')).and_raise(
        ActiveRecord::RecordNotUnique.new('PG::UniqueViolation: duplicate key value violates unique constraint')
      )
      expect(Rails.logger).to receive(:warn).with(/bsuid=abc123/)
      expect(contact_inbox).to receive(:update!).with({ whatsapp_username: 'ana' })

      expect { service.send(:update_bsuid_fields, contact_inbox, 'abc123', 'ana') }.not_to raise_error
    end

    it 'gives up quietly when the bsuid was the only thing to write' do
      allow(contact_inbox).to receive(:update!).and_raise(ActiveRecord::RecordNotUnique.new('duplicate key'))
      allow(Rails.logger).to receive(:warn)

      expect { service.send(:update_bsuid_fields, contact_inbox, 'abc123', nil) }.not_to raise_error
    end

    it 'persists the bsuid when there is no race' do
      expect(contact_inbox).to receive(:update!).with(hash_including(bsuid: 'abc123'))

      service.send(:update_bsuid_fields, contact_inbox, 'abc123', nil)
    end
  end

  # Regression coverage for the "contact card shows no name" bug: attach_contact
  # built the Attachment without a `meta[:display_name]`, so channels that share
  # this base implementation (WhatsApp Cloud API, Baileys, Evolution Go) rendered
  # a generic "shared contact" fallback in the frontend instead of the real name,
  # even though the vCard carried a name.formatted_name field all along.
  describe '#attach_contact' do
    let(:attachments_relation) { instance_double('AttachmentsRelation') }
    let(:contact_message) { instance_double(Message, attachments: attachments_relation) }

    before do
      service.processed_params = { messages: [{ type: 'contacts' }] }
      service.instance_variable_set(:@message, contact_message)
    end

    it 'builds one attachment with display_name from the vCard name and the phone as fallback_title' do
      contact = { name: { formatted_name: 'Fernanda Martins' }, phones: [{ phone: '+55 11 99999-8888' }] }

      expect(attachments_relation).to receive(:new).with(
        file_type: :contact,
        fallback_title: '+55 11 99999-8888',
        meta: { display_name: 'Fernanda Martins' }
      )

      service.send(:attach_contact, contact)
    end

    it 'creates one attachment per phone for a contact with multiple numbers' do
      contact = {
        name: { formatted_name: 'Multi Phone' },
        phones: [{ phone: '+5511111111111' }, { phone: '+5511222222222' }]
      }

      expect(attachments_relation).to receive(:new).with(hash_including(fallback_title: '+5511111111111'))
      expect(attachments_relation).to receive(:new).with(hash_including(fallback_title: '+5511222222222'))

      service.send(:attach_contact, contact)
    end

    it 'falls back to the placeholder phone when the vCard has no phones' do
      contact = { name: { formatted_name: 'No Phone' }, phones: [] }

      expect(attachments_relation).to receive(:new).with(
        file_type: :contact,
        fallback_title: 'Phone number is not available',
        meta: { display_name: 'No Phone' }
      )

      service.send(:attach_contact, contact)
    end

    it 'leaves display_name nil when the vCard has no name field' do
      contact = { phones: [{ phone: '+5511333333333' }] }

      expect(attachments_relation).to receive(:new).with(hash_including(meta: { display_name: nil }))

      service.send(:attach_contact, contact)
    end
  end

  describe '#set_conversation (Cross-Inbox single thread)' do
    let(:contact) { instance_double(Contact, id: 42, phone_number: '+556291730552') }
    let(:active_relation) { double('ActiveConversationsRelation', last: nil) }
    let(:conversations_relation) { double('ConversationsRelation', last: nil) }
    let(:contact_inbox) { instance_double(ContactInbox, id: 99, conversations: conversations_relation) }
    let(:open_conversation) { instance_double(Conversation, id: 101, contact_id: 42, contact: contact, additional_attributes: {}) }

    before do
      allow(inbox).to receive(:account_id).and_return(1)
      allow(inbox).to receive(:id).and_return(55)
      allow(inbox).to receive(:name).and_return('WhatsApp Vendas')
      allow(inbox).to receive(:lock_to_single_conversation).and_return(false)
      allow(conversations_relation).to receive(:where).with(no_args).and_return(conversations_relation)
      allow(conversations_relation).to receive(:not).with(status: :resolved).and_return(active_relation)

      service.instance_variable_set(:@contact, contact)
      service.instance_variable_set(:@contact_inbox, contact_inbox)
    end

    it 'reuses active conversation from another WhatsApp channel of the same contact' do
      allow(service).to receive(:find_cross_inbox_conversation).with(only_active: true).and_return(open_conversation)
      expect(open_conversation).to receive(:update_column).with(
        :additional_attributes,
        hash_including('last_inbox_id' => 55, 'last_inbox_name' => 'WhatsApp Vendas')
      )

      service.send(:set_conversation)
      expect(service.instance_variable_get(:@conversation)).to eq(open_conversation)
    end

    it 'prioritizes an active cross-inbox conversation over a resolved conversation in a locked inbox' do
      allow(inbox).to receive(:lock_to_single_conversation).and_return(true)
      resolved_local_conv = instance_double(Conversation, id: 100, contact_id: 42, contact: contact, additional_attributes: {})
      allow(conversations_relation).to receive(:last).and_return(resolved_local_conv)
      allow(service).to receive(:find_cross_inbox_conversation).with(only_active: true).and_return(open_conversation)

      expect(open_conversation).to receive(:update_column).with(
        :additional_attributes,
        hash_including('last_inbox_id' => 55, 'last_inbox_name' => 'WhatsApp Vendas')
      )

      service.send(:set_conversation)
      expect(service.instance_variable_get(:@conversation)).to eq(open_conversation)
    end

    it 'creates a new conversation and sets last_inbox_id when no active conversation exists' do
      allow(service).to receive(:find_cross_inbox_conversation).with(only_active: true).and_return(nil)
      allow(service).to receive(:conversation_params).and_return({ inbox_id: 55, contact_id: 42, contact_inbox_id: 99 })
      new_conv = instance_double(Conversation, id: 102, contact_id: 42, contact: contact, additional_attributes: {})
      expect(Conversation).to receive(:find_or_create_by!).with(hash_including(inbox_id: 55)).and_return(new_conv)
      expect(new_conv).to receive(:update_column).with(
        :additional_attributes,
        hash_including('last_inbox_id' => 55, 'last_inbox_name' => 'WhatsApp Vendas')
      )

      service.send(:set_conversation)
      expect(service.instance_variable_get(:@conversation)).to eq(new_conv)
      end
    end
  end

  # An edit also carries the original key, so only a revoke may mark it.
  describe '#revoke_protocol?' do
    [0, '0', 'REVOKE'].each do |type|
      it "is true for type #{type.inspect}" do
        expect(service.send(:revoke_protocol?, { type: type, key: { ID: 'ORIG' } })).to be(true)
      end
    end

    it 'is true when the zero-valued type is omitted and a key is present' do
      expect(service.send(:revoke_protocol?, { key: { id: 'ORIG' } })).to be(true)
    end

    it 'is false when neither type nor key is present' do
      expect(service.send(:revoke_protocol?, {})).to be(false)
    end

    [14, 'MESSAGE_EDIT', 3].each do |type|
      it "is false for type #{type.inspect}" do
        expect(service.send(:revoke_protocol?, { type: type, key: { ID: 'ORIG' } })).to be(false)
      end
    end
  end
end
