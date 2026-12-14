# frozen_string_literal: true

require 'rails_helper'
require 'support/system'

# Runs without a browser: the Selenium element is a double.
RSpec.describe ChromeDetachedNodeFix do
  let(:native) { instance_double(Selenium::WebDriver::Element) }
  let(:node) { Capybara::Selenium::ChromeNode.new(instance_double(Capybara::Selenium::Driver), native) }
  let(:detached) do
    Selenium::WebDriver::Error::UnknownError.new(
      'unknown error: unhandled inspector error: {"code":-32000,' \
      '"message":"Node with given id does not belong to the document"}'
    )
  end

  it 'reports a read of a detached node as a stale element, which Capybara retries' do
    allow(native).to receive(:text).and_raise(detached)

    expect { node.visible_text }.to raise_error(Selenium::WebDriver::Error::StaleElementReferenceError)
    expect(Capybara::Selenium::Driver.new(nil).invalid_element_errors)
      .to include(Selenium::WebDriver::Error::StaleElementReferenceError)
  end

  it 'keeps other unknown errors' do
    allow(native).to receive(:text).and_raise(Selenium::WebDriver::Error::UnknownError, 'something else')

    expect { node.visible_text }.to raise_error(Selenium::WebDriver::Error::UnknownError, 'something else')
  end

  it 'does not touch clicks, which must not be retried' do
    allow(native).to receive(:click).and_raise(detached)

    expect { node.click }.to raise_error(Selenium::WebDriver::Error::UnknownError)
  end

  it 'passes successful reads through' do
    allow(native).to receive(:text).and_return('Chat threads')

    expect(node.visible_text).to eq('Chat threads')
  end
end
