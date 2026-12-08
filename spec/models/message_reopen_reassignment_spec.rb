# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Message, '#reopen_resolved_conversation' do
  let(:inbox) do
    instance_double(
      Inbox,
      active_bot?: false,
      api?: false,
      enable_auto_assignment?: true,
      member_ids_with_assignment_capacity: %w[agent-a agent-b],
      default_conversation_status_value: :pending
    )
  end
  let(:conversation) { instance_double(Conversation, id: 'conv-1', inbox: inbox) }
  let(:message) { described_class.new(message_type: :incoming) }

  before do
    allow(message).to receive(:inbox).and_return(inbox)
    allow(message).to receive(:conversation).and_return(conversation)
  end

  it 'clears assignee_id when reopening a resolved conversation on an auto-assignment inbox' do
    expect(conversation).to receive(:update!).with({ status: :pending, assignee_id: nil })

    message.send(:reopen_resolved_conversation)
  end

  it 'reopens as open with assignee_id cleared when inbox default is open' do
    allow(inbox).to receive(:default_conversation_status_value).and_return(:open)
    expect(conversation).to receive(:update!).with({ status: :open, assignee_id: nil })

    message.send(:reopen_resolved_conversation)
  end

  it 'keeps existing assignee when auto-assignment is disabled on the inbox' do
    allow(inbox).to receive(:enable_auto_assignment?).and_return(false)
    expect(conversation).to receive(:update!).with({ status: :pending })

    message.send(:reopen_resolved_conversation)
  end

  it 'keeps existing assignee when the inbox has no collaborators' do
    allow(inbox).to receive(:member_ids_with_assignment_capacity).and_return([])
    expect(conversation).to receive(:update!).with({ status: :pending })

    message.send(:reopen_resolved_conversation)
  end

  it 'clears assignee_id when reopening a resolved bot conversation with auto-assignment enabled' do
    allow(inbox).to receive(:active_bot?).and_return(true)
    expect(conversation).to receive(:update!).with({ status: :pending, assignee_id: nil })

    message.send(:reopen_resolved_conversation)
  end
end
