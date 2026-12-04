# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ReportingEventHelper do
  let(:helper_instance) { Class.new { include ReportingEventHelper }.new }

  describe '#last_non_human_activity' do
    let(:created_at) { Time.zone.parse('2025-07-15 11:53:18 UTC') }
    let(:reply_time) { Time.zone.parse('2026-11-30 11:28:26 UTC') }
    let(:waiting_since) { Time.zone.parse('2026-11-30 11:15:00 UTC') }
    let(:conversation) do
      instance_double(Conversation, id: 'conv-1', created_at: created_at, waiting_since: waiting_since)
    end
    let(:handoff_relation) { double('HandoffRelation', last: nil) }

    before do
      allow(ReportingEvent).to receive(:where)
        .with(conversation_id: 'conv-1', name: 'conversation_bot_handoff')
        .and_return(handoff_relation)
    end

    it 'uses conversation.waiting_since when it is more recent than conversation.created_at' do
      expect(helper_instance.last_non_human_activity(conversation)).to eq(waiting_since)
    end

    it 'falls back to the last incoming message before reply when waiting_since is nil on an old conversation' do
      old_conv = instance_double(Conversation, id: 'conv-1', created_at: created_at, waiting_since: nil)
      incoming_at = Time.zone.parse('2026-11-30 11:20:00 UTC')
      messages_rel = double('MessagesRel')
      allow(old_conv).to receive(:messages).and_return(messages_rel)
      allow(messages_rel).to receive(:reorder).with(created_at: :desc).and_return(messages_rel)
      allow(messages_rel).to receive(:where).with(message_type: :incoming, private: false).and_return(messages_rel)
      allow(messages_rel).to receive(:where).with('created_at <= ?', reply_time).and_return(messages_rel)
      allow(messages_rel).to receive(:limit).with(1).and_return(messages_rel)
      allow(messages_rel).to receive(:pick).with(:created_at).and_return(incoming_at)

      reply_message = instance_double(Message, created_at: reply_time)
      expect(helper_instance.last_non_human_activity(old_conv, reply_message)).to eq(incoming_at)
    end

    it 'keeps conversation.created_at for fresh conversations without waiting_since' do
      fresh_created = reply_time - 20.minutes
      fresh_conv = instance_double(Conversation, id: 'conv-1', created_at: fresh_created, waiting_since: nil)
      reply_message = instance_double(Message, created_at: reply_time)

      expect(helper_instance.last_non_human_activity(fresh_conv, reply_message)).to eq(fresh_created)
    end
  end
end
