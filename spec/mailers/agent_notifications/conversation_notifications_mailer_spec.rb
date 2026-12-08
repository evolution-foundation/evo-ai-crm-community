# frozen_string_literal: true

require 'rails_helper'

# The conversation link used to call `app_conversation_url`, a route the CRM never
# had, so every one of these emails raised NoMethodError in Sidekiq. The link points
# at the SPA, which only opens /conversations/:id with the conversation UUID.
RSpec.describe AgentNotifications::ConversationNotificationsMailer do
  let(:agent) { create(:user) }
  let(:conversation) { create(:conversation) }
  let(:expected_url) { "https://app.example.test/conversations/#{conversation.id}" }

  before do
    stub_const('ENV', ENV.to_h.merge('SMTP_ADDRESS' => 'smtp.example.test', 'FRONTEND_URL' => 'https://app.example.test'))
  end

  it 'links the assignment email to the conversation in the frontend' do
    mail = described_class.conversation_assignment(conversation, agent, nil)

    expect(mail.body.encoded).to include(expected_url)
  end

  it 'links the new-message email to the conversation in the frontend' do
    message = create(:message, conversation: conversation)
    mail = described_class.assigned_conversation_new_message(conversation, agent, message)

    expect(mail.body.encoded).to include(expected_url)
  end
end
