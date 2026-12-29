# frozen_string_literal: true

# The Lambda runtime (aws_lambda_ric 3.2.1, part of the base image) logs a
# handler error with JSON.pretty_unparse, which json 3 removed. Without it the
# runtime crashes while logging: Lambda is never told about the error, and the
# log leads with a NoMethodError instead of the reason for the failure.
# Remove this once the base image has a runtime that works with json 3.

require 'json'

unless JSON.respond_to?(:pretty_unparse)
  def JSON.pretty_unparse(...)
    pretty_generate(...)
  end
end
