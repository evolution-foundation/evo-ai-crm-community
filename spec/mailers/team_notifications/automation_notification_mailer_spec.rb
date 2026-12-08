require 'rails_helper'

RSpec.describe TeamNotifications::AutomationNotificationMailer, type: :mailer do
  describe '#conversation_creation' do
    let(:conversation) { double(display_id: 123, uuid: 'conversation-uuid', inbox: double) }
    let(:team_member_class) { Struct.new(:user) }
    let(:user_class) { Struct.new(:email) }
    let(:team) { double(team_members: [team_member_class.new(user_class.new('agent@example.com'))]) }
    before do
      allow_any_instance_of(described_class).to receive(:smtp_config_set_or_development?).and_return(true)
      allow(ENV).to receive(:fetch).and_call_original
      allow(ENV).to receive(:fetch).with('FRONTEND_URL', 'http://localhost:5173').and_return('https://crm.example.com/')
    end

    it 'builds the conversation link on the separate frontend host and delivers the email' do
      expect do
        described_class.conversation_creation(conversation, team, 'Conversa atualizada').deliver_now
      end.to change { ActionMailer::Base.deliveries.size }.by(1)

      expect(ActionMailer::Base.deliveries.last.to).to include('agent@example.com')
      expect(ActionMailer::Base.deliveries.last.subject).to eq('This email has been sent via automation rule actions.')
      expect(ActionMailer::Base.deliveries.last.body.encoded).to include(
        'https://crm.example.com/conversations/conversation-uuid'
      )
    end

    it 'does not compose an email when the team has no members' do
      allow(team).to receive(:team_members).and_return([])
      expect_any_instance_of(described_class).not_to receive(:send_mail_with_liquid)

      described_class.conversation_creation(conversation, team, 'Conversa atualizada').deliver_now
    end

    it 'filters blank team member email addresses before delivery' do
      members = [nil, '', '  ', 'agent@example.com'].map do |email|
        team_member_class.new(user_class.new(email))
      end
      allow(team).to receive(:team_members).and_return(members)

      described_class.conversation_creation(conversation, team, 'Conversa atualizada').deliver_now

      expect(ActionMailer::Base.deliveries.last.to).to eq(['agent@example.com'])
    end

    it 'skips delivery when all team member email addresses are blank' do
      members = [nil, '', '  '].map { |email| team_member_class.new(user_class.new(email)) }
      allow(team).to receive(:team_members).and_return(members)
      expect_any_instance_of(described_class).not_to receive(:send_mail_with_liquid)

      expect do
        described_class.conversation_creation(conversation, team, 'Conversa atualizada').deliver_now
      end.not_to change { ActionMailer::Base.deliveries.size }
    end

    it 'skips mail composition when SMTP is not configured' do
      allow_any_instance_of(described_class).to receive(:smtp_config_set_or_development?).and_return(false)
      expect_any_instance_of(described_class).not_to receive(:send_mail_with_liquid)

      described_class.conversation_creation(conversation, team, 'Conversa atualizada').deliver_now
    end
  end
end
