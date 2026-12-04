module ReportingEventHelper
  def business_hours(inbox, from, to)
    return 0 unless inbox.working_hours_enabled?

    inbox_working_hours = configure_working_hours(inbox.working_hours)
    return 0 if inbox_working_hours.blank?

    # Configure working hours
    WorkingHours::Config.working_hours = inbox_working_hours

    # Configure timezone
    WorkingHours::Config.time_zone = inbox.timezone

    # Use inbox timezone to change from & to values.
    from_in_inbox_timezone = from.in_time_zone(inbox.timezone).to_time
    to_in_inbox_timezone = to.in_time_zone(inbox.timezone).to_time
    from_in_inbox_timezone.working_time_until(to_in_inbox_timezone)
  end

  def last_non_human_activity(conversation, reply_message = nil)
    # check if a handoff event already exists
    handoff_event = ReportingEvent.where(conversation_id: conversation.id, name: 'conversation_bot_handoff').last
    base_time = handoff_event&.event_end_time || conversation.created_at

    # For reopened or migrated conversations that lacked a prior first_reply_created_at,
    # anchor the SLA timer to when the customer actually started waiting rather than a months-old created_at.
    return conversation.waiting_since if conversation.waiting_since.present? && conversation.waiting_since > base_time

    if reply_message.present? && (reply_message.created_at - base_time) > 1.day
      last_incoming_at = conversation.messages.reorder(created_at: :desc)
                                     .where(message_type: :incoming, private: false)
                                     .where('created_at <= ?', reply_message.created_at)
                                     .limit(1)
                                     .pick(:created_at)
      return last_incoming_at if last_incoming_at.present? && last_incoming_at > base_time
    end

    base_time
  end

  private

  def configure_working_hours(working_hours)
    working_hours.each_with_object({}) do |working_hour, object|
      object[day(working_hour.day_of_week)] = working_hour_range(working_hour) unless working_hour.closed_all_day?
    end
  end

  def day(day_of_week)
    week_days = {
      0 => :sun,
      1 => :mon,
      2 => :tue,
      3 => :wed,
      4 => :thu,
      5 => :fri,
      6 => :sat
    }
    week_days[day_of_week]
  end

  def working_hour_range(working_hour)
    { format_time(working_hour.open_hour, working_hour.open_minutes) => format_time(working_hour.close_hour, working_hour.close_minutes) }
  end

  def format_time(hour, minute)
    hour = "0#{hour}" if hour < 10
    minute = "0#{minute}" if minute < 10
    "#{hour}:#{minute}"
  end
end
