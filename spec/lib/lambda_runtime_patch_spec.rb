# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join('lib/lambda_runtime_patch')

RSpec.describe 'lib/lambda_runtime_patch' do
  it 'lets the Lambda runtime log an error with json 3' do
    error = { errorMessage: 'boom', errorType: 'Function<StandardError>', stackTrace: [] }

    expect(JSON.pretty_unparse(error)).to eq(JSON.pretty_generate(error))
  end
end
