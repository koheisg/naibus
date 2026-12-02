# frozen_string_literal: true

FactoryBot.define do
  factory :workspace do
    sequence(:workspace_code) { |n| "workspace_code_#{n}" }
    sequence(:access_token) { |n| "access token #{n}" }
    sequence(:name) { |n| "workspace #{n}" }
  end
end
