module AutoAssignmentHandler
  extend ActiveSupport::Concern
  include Events::Types

  included do
    after_save :run_auto_assignment
  end

  private

  def run_auto_assignment
    # Auto assignment kicks in on conversation create & update
    # run it only when conversation status changes to open or pending
    return unless conversation_status_changed_to_open? || conversation_status_changed_to_pending?
    return unless should_run_auto_assignment?

    target_inbox = effective_auto_assignment_inbox
    # Distributes among all selected collaborators (inbox members) regardless of online status,
    # balancing by fewest active conversations (round-robin tie-breaker).
    ::AutoAssignment::AgentAssignmentService.new(
      conversation: self,
      allowed_agent_ids: target_inbox.member_ids_with_assignment_capacity,
      inbox: target_inbox
    ).perform
  end

  def effective_auto_assignment_inbox
    last_inbox_id = additional_attributes&.dig('last_inbox_id')
    return inbox if last_inbox_id.blank? || last_inbox_id.to_s == inbox_id.to_s

    Inbox.find_by(id: last_inbox_id) || inbox
  end

  def should_run_auto_assignment?
    target_inbox = effective_auto_assignment_inbox
    # Requires auto assignment to be enabled on the inbox (default: true)
    return false unless target_inbox&.enable_auto_assignment?

    # Only auto-assign if conversation has no agent yet — avoids overwriting manual assignments
    assignee.blank?
  end
end
