# frozen_string_literal: true

require 'rails_helper'

RSpec.describe TeamNotifications::AutomationNotificationMailer do
  let(:team) { create(:team) }
  let(:conversation) { create(:conversation) }

  before do
    stub_const('ENV', ENV.to_h.merge('SMTP_ADDRESS' => 'smtp.example.test', 'FRONTEND_URL' => 'https://app.example.test'))
    create(:team_member, team: team, user: create(:user))
  end

  it 'links the automation email to the conversation in the frontend' do
    mail = described_class.conversation_creation(conversation, team, 'hello team')

    expect(mail.body.encoded).to include("https://app.example.test/conversations/#{conversation.id}")
  end
end
