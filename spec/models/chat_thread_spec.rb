# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ChatThread do
  it 'saves a Slack message once per role' do
    thread = create(:chat_thread, :user)

    expect { create(:chat_thread, :user, message_code: thread.message_code) }
      .to raise_error(Dynamoid::Errors::RecordNotUnique)
    expect { create(:chat_thread, :assistant, message_code: thread.message_code) }
      .to change { described_class.assistant.count }.by(1)
  end

  it 'is found by its id, which URLs and jobs carry' do
    thread = create(:chat_thread, :assistant, message_code: 'smoke-test-1.2')

    expect(thread.id).to eq('assistant:smoke-test-1.2')
    expect(described_class.find(thread.id)).to have_attributes(message_code: 'smoke-test-1.2', role: 'assistant')
    expect(GlobalID::Locator.locate(thread.to_global_id)).to have_attributes(id: thread.id)
  end

  it 'lists the messages of a thread oldest first' do
    first = create(:chat_thread, :user, ts_code: '1.1', created_at: 2.minutes.ago)
    second = create(:chat_thread, :assistant, ts_code: '1.1', created_at: 1.minute.ago)
    create(:chat_thread, ts_code: '9.9')

    expect(described_class.in_thread('1.1').map(&:id)).to eq([first.id, second.id])
  end
end
