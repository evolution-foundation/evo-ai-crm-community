# frozen_string_literal: true

require 'rails_helper'

RSpec.describe TeamNotifications::AutomationNotificationMailer do
  let(:channel) { Channel::WebWidget.create!(website_url: 'https://automation-mailer.example.com') }
  let(:inbox) { Inbox.create!(name: 'Automation Inbox', channel: channel) }
  let(:contact) { Contact.create!(name: 'Automation Contact', email: "contact-#{SecureRandom.hex(4)}@example.com") }
  let(:contact_inbox) { ContactInbox.create!(contact: contact, inbox: inbox, source_id: SecureRandom.hex(8)) }
  let(:conversation) { Conversation.create!(inbox: inbox, contact: contact, contact_inbox: contact_inbox) }
  let(:team) { Team.create!(name: "Team #{SecureRandom.hex(3)}") }

  before do
    stub_const('ENV', ENV.to_h.merge('SMTP_ADDRESS' => 'smtp.example.test', 'FRONTEND_URL' => 'https://app.example.test'))
    team.team_members.create!(user: User.create!(name: 'Member', email: "member-#{SecureRandom.hex(4)}@example.com"))
  end

  it 'links the automation email to the conversation in the frontend' do
    mail = described_class.conversation_creation(conversation, team, 'hello team')

    expect(mail.body.encoded).to include("https://app.example.test/conversations/#{conversation.id}")
  end
end
