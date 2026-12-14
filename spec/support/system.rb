# frozen_string_literal: true

require 'capybara/rspec'
require 'capybara/selenium/driver'

# WebAuthn only works on a secure origin, and localhost counts as one.
Capybara.server = :puma, { Silent: true }
Capybara.server_host = 'localhost'
Capybara.server_port = 31_337
Capybara.app_host = "http://localhost:#{Capybara.server_port}"

# Capybara 3.40.0 clears storage with origin '*', which Chrome 158 rejects.
# Fixed upstream in teamcapybara/capybara#2868; remove after the next release.
module ChromeStorageClearFix
  private

  def execute_cdp(cmd, params = {})
    super
  rescue Selenium::WebDriver::Error::InvalidArgumentError
    raise unless cmd == 'Storage.clearDataForOrigin' && params[:origin] == '*'

    super('Network.clearBrowserCookies')
    super(cmd, { origin: Capybara.app_host, storageTypes: 'local_storage' })
  end
end
Capybara::Selenium::Driver::ChromeDriver.prepend(ChromeStorageClearFix)

# When the page changes while Capybara reads an element of the old page,
# Chrome reports an UnknownError instead of a stale element, and Capybara does
# not retry it. Report it as stale so that Capybara waits and retries. Only
# reads are covered: retrying a click could click twice.
# Tracked upstream in teamcapybara/capybara#2850; remove after it is released.
module ChromeDetachedNodeFix
  DETACHED = 'Node with given id does not belong to the document'

  %i[visible_text all_text [] value style tag_name visible? disabled? selected? readonly? multiple?
     obscured? rect find_xpath find_css].each do |name|
    define_method(name) do |*args, **options, &block|
      super(*args, **options, &block)
    rescue Selenium::WebDriver::Error::UnknownError => e
      raise unless e.message.include?(DETACHED)

      raise Selenium::WebDriver::Error::StaleElementReferenceError, e.message
    end
  end
end
Capybara::Selenium::ChromeNode.prepend(ChromeDetachedNodeFix)

module SystemHelper
  # Chrome's virtual authenticator answers navigator.credentials like a
  # real passkey, so the Stimulus controller and the server both run as
  # they do in production.
  def add_virtual_authenticator
    options = Selenium::WebDriver::VirtualAuthenticatorOptions.new(
      protocol: :ctap2, transport: :internal, resident_key: true,
      user_verification: true, user_verified: true, user_consenting: true
    )
    @virtual_authenticator = page.driver.browser.add_virtual_authenticator(options)
  end

  # Stores a passkey whose private key lives in the virtual authenticator,
  # as if it had been registered earlier.
  def add_registered_passkey(authenticator, nickname: 'Test passkey')
    key = OpenSSL::PKey::EC.generate('prime256v1')
    id = SecureRandom.random_bytes(16)
    authenticator.add_credential(
      Selenium::WebDriver::Credential.non_resident(id: id.bytes, private_key: key.private_to_der.bytes,
                                                   rp_id: 'localhost', sign_count: 0)
    )
    AdminPasskey.create!(credential_id: Base64.urlsafe_encode64(id, padding: false),
                         public_key: Base64.urlsafe_encode64(COSE::Key::EC2.from_pkey(key).tap { _1.alg = -7 }
                                                                                         .serialize, padding: false),
                         sign_count: 0, nickname:)
  end

  def sign_in_as_admin
    authenticator = add_virtual_authenticator
    add_registered_passkey(authenticator)
    visit admin_login_path
    click_on 'パスキーでログイン'
    expect(page).to have_css('h1', text: 'Chat threads')
    authenticator
  end

  def browser_errors
    page.driver.browser.logs.get(:browser).select { |entry| entry.level == 'SEVERE' }.map(&:message)
  end
end

RSpec.configure do |config|
  config.include SystemHelper, type: :system

  config.before(:each, type: :system) do
    driven_by :selenium, using: :headless_chrome, screen_size: [1280, 900] do |options|
      options.add_argument('--no-sandbox')
      options.add_argument('--disable-dev-shm-usage')
      options.binary = ENV['CHROME_BIN'] if ENV['CHROME_BIN']
      options.add_option('goog:loggingPrefs', { browser: 'ALL' })
    end
  end

  # Production checks CSRF tokens, and the Stimulus controller reads one
  # from the page, so the browser tests do too.
  config.around(:each, type: :system) do |example|
    origins = ENV.fetch('WEBAUTHN_ALLOWED_ORIGINS', nil)
    rp_id = ENV.fetch('WEBAUTHN_RP_ID', nil)
    forgery_protection = ActionController::Base.allow_forgery_protection
    ENV['WEBAUTHN_ALLOWED_ORIGINS'] = Capybara.app_host
    ENV['WEBAUTHN_RP_ID'] = 'localhost'
    ActionController::Base.allow_forgery_protection = true
    example.run
  ensure
    ENV['WEBAUTHN_ALLOWED_ORIGINS'] = origins
    ENV['WEBAUTHN_RP_ID'] = rp_id
    ActionController::Base.allow_forgery_protection = forgery_protection
  end

  # A broken import map or a failing Stimulus controller shows up here even
  # when the page still renders.
  config.after(:each, type: :system) do |example|
    expect(browser_errors).to eq([]) unless example.exception
  ensure
    # The browser is reused, and Chrome allows one internal authenticator.
    @virtual_authenticator&.remove!
  end
end
