# frozen_string_literal: true

module Admin
  module ChatThreadsHelper
    def chat_thread_timestamp(time)
      return '—' if time.blank?

      time.strftime('%Y-%m-%d %H:%M')
    end
  end
end
