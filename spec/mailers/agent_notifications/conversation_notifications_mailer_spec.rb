# frozen_string_literal: true

require 'rails_helper'

# The conversation link used to call `app_conversation_url`, a route the CRM never
# had, so every one of these emails raised NoMethodError in Sidekiq. The link points
# at the SPA, which only opens /conversations/:id with the conversation UUID.
RSpec.describe AgentNotifications::ConversationNotificationsMailer do
  let(:channel) { Channel::WebWidget.create!(website_url: 'https://mailer.example.com') }
  let(:inbox) { Inbox.create!(name: 'Mailer Inbox', channel: channel) }
  let(:contact) { Contact.create!(name: 'Mailer Contact', email: "contact-#{SecureRandom.hex(4)}@example.com") }
  let(:contact_inbox) { ContactInbox.create!(contact: contact, inbox: inbox, source_id: SecureRandom.hex(8)) }
  let(:conversation) { Conversation.create!(inbox: inbox, contact: contact, contact_inbox: contact_inbox) }
  let(:agent) { User.create!(name: 'Agent', email: "agent-#{SecureRandom.hex(4)}@example.com") }
  let(:expected_url) { "https://app.example.test/conversations/#{conversation.id}" }

  before do
    stub_const('ENV', ENV.to_h.merge('SMTP_ADDRESS' => 'smtp.example.test', 'FRONTEND_URL' => 'https://app.example.test'))
  end

  it 'links the assignment email to the conversation in the frontend' do
    mail = described_class.conversation_assignment(conversation, agent, nil)

    expect(mail.body.encoded).to include(expected_url)
  end

  it 'links the new-message email to the conversation in the frontend' do
    message = Message.create!(inbox: inbox, conversation: conversation, message_type: :incoming, content: 'hello')
    mail = described_class.assigned_conversation_new_message(conversation, agent, message)

    expect(mail.body.encoded).to include(expected_url)
  end
end
