# frozen_string_literal: true

# Be sure to restart your server when you modify this file.

# Configure parameters to be filtered from the log file. Use this to limit dissemination of
# sensitive information. See the ActiveSupport::ParameterFilter documentation for supported
# notations and behaviors.
Rails.application.config.filter_parameters += %i[
  passw secret token _key crypt salt certificate otp ssn
]

# Conversation content from Slack events and the admin console. Sentry traces
# include request parameters after this filter, so it also keeps content out of
# Sentry.
Rails.application.config.filter_parameters += [
  /\A(text|blocks|attachments|files|message|system_message)\z/
]
