# frozen_string_literal: true

require 'rails_helper'

RSpec.describe AutoAssignment::AgentAssignmentService do
  let(:inbox) { instance_double(Inbox, id: 'inbox-1') }
  let(:conversation) { instance_double(Conversation, id: 'conv-1', inbox: inbox, inbox_id: 'inbox-1') }
  let(:round_robin_service) { instance_double(AutoAssignment::InboxRoundRobinService) }
  let(:agent_a) { instance_double(User, id: 'agent-a', name: 'Rebeca') }
  let(:agent_b) { instance_double(User, id: 'agent-b', name: 'Janaina') }

  before do
    allow(AutoAssignment::InboxRoundRobinService).to receive(:new).with(inbox: inbox).and_return(round_robin_service)
  end

  describe '#find_assignee' do
    let(:where_relation) { double('WhereRelation') }
    let(:non_archived_relation) { double('NonArchivedRelation') }
    let(:grouped_relation) { double('GroupedRelation') }

    def stub_active_counts(counts_hash)
      allow(Conversation).to receive(:where)
        .with(assignee_id: %w[agent-a agent-b], status: %i[open pending])
        .and_return(where_relation)
      allow(where_relation).to receive(:where)
        .with("COALESCE(custom_attributes->>'archived', 'false') != 'true'")
        .and_return(non_archived_relation)
      allow(non_archived_relation).to receive(:group).with(:assignee_id).and_return(grouped_relation)
      allow(grouped_relation).to receive(:count).and_return(counts_hash)
    end

    it 'returns nil when allowed_agent_ids is empty' do
      service = described_class.new(conversation: conversation, allowed_agent_ids: [])
      expect(round_robin_service).not_to receive(:available_agent)
      expect(service.find_assignee).to be_nil
    end

    it 'prioritizes the collaborator with fewer active conversations' do
      stub_active_counts({ 'agent-a' => 51, 'agent-b' => 12 })
      expect(round_robin_service).to receive(:available_agent).with(allowed_agent_ids: ['agent-b']).and_return(agent_b)

      service = described_class.new(conversation: conversation, allowed_agent_ids: %w[agent-a agent-b])
      expect(service.find_assignee).to eq(agent_b)
    end

    it 'treats collaborators absent from active counts as having load zero' do
      stub_active_counts({ 'agent-a' => 5 })
      expect(round_robin_service).to receive(:available_agent).with(allowed_agent_ids: ['agent-b']).and_return(agent_b)

      service = described_class.new(conversation: conversation, allowed_agent_ids: %w[agent-a agent-b])
      expect(service.find_assignee).to eq(agent_b)
    end

    it 'delegates all tied least-loaded collaborators to round-robin as tie-breaker' do
      stub_active_counts({ 'agent-a' => 20, 'agent-b' => 20 })
      expect(round_robin_service).to receive(:available_agent)
        .with(allowed_agent_ids: %w[agent-a agent-b])
        .and_return(agent_a)

      service = described_class.new(conversation: conversation, allowed_agent_ids: %w[agent-a agent-b])
      expect(service.find_assignee).to eq(agent_a)
    end

    it 'uses explicit inbox when provided for cross-inbox assignment' do
      other_inbox = instance_double(Inbox, id: 'inbox-2')
      other_rr = instance_double(AutoAssignment::InboxRoundRobinService)
      allow(AutoAssignment::InboxRoundRobinService).to receive(:new).with(inbox: other_inbox).and_return(other_rr)
      expect(other_rr).to receive(:available_agent).with(allowed_agent_ids: ['agent-b']).and_return(agent_b)

      service = described_class.new(conversation: conversation, allowed_agent_ids: ['agent-b'], inbox: other_inbox)
      expect(service.find_assignee).to eq(agent_b)
    end
  end
end
