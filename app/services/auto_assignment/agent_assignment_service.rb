class AutoAssignment::AgentAssignmentService
  # Allowed agent ids: array
  # This is the list of agents from which an agent can be assigned to this conversation.
  # Distributes among ALL selected collaborators (inbox members), regardless of their
  # online/offline status, prioritizing the collaborator(s) with the fewest currently
  # active (open/pending, non-archived) conversations and using round-robin to break ties.
  pattr_initialize [:conversation!, :allowed_agent_ids!, { inbox: nil }]

  def find_assignee
    agent_ids = Array(allowed_agent_ids).compact.map(&:to_s).uniq
    return nil if agent_ids.empty?

    candidate_ids = least_loaded_agent_ids(agent_ids)
    round_robin_manage_service.available_agent(allowed_agent_ids: candidate_ids)
  end

  def perform
    new_assignee = find_assignee
    conversation.update!(assignee: new_assignee) if new_assignee
  end

  private

  def target_inbox
    @inbox || conversation.inbox
  end

  def least_loaded_agent_ids(agent_ids)
    return agent_ids if agent_ids.size <= 1

    counts = active_conversation_counts(agent_ids)
    min_load = agent_ids.map { |id| counts[id] || 0 }.min
    agent_ids.select { |id| (counts[id] || 0) == min_load }
  end

  def active_conversation_counts(agent_ids)
    ::Conversation.where(assignee_id: agent_ids, status: %i[open pending])
                  .where("COALESCE(custom_attributes->>'archived', 'false') != 'true'")
                  .group(:assignee_id)
                  .count
                  .transform_keys(&:to_s)
  end

  def round_robin_manage_service
    @round_robin_manage_service ||= AutoAssignment::InboxRoundRobinService.new(inbox: target_inbox)
  end

  def round_robin_key
    format(::Redis::Alfred::ROUND_ROBIN_AGENTS, inbox_id: target_inbox.id)
  end
end
