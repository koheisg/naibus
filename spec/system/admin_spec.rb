# frozen_string_literal: true

require 'rails_helper'
require 'support/system'

RSpec.describe 'Admin screens' do
  it 'signs in with a passkey through the Stimulus controller' do
    sign_in_as_admin

    expect(AdminPasskey.last.last_used_at).to be_present
  end

  it 'shows an error instead of signing in when no passkey matches' do
    add_virtual_authenticator
    AdminPasskey.create!(credential_id: 'unknown', public_key: 'unknown', sign_count: 0)

    visit admin_login_path
    click_on 'パスキーでログイン'

    expect(page).to have_css('[data-webauthn-target="error"]', text: /\S/)
    expect(page).to have_current_path(admin_login_path)
  ensure
    # Chrome reports the rejected ceremony on the console; that is expected.
    page.driver.browser.logs.get(:browser)
  end

  it 'loads more chat threads with a Turbo Stream' do
    create_list(:chat_thread, 20)
    sign_in_as_admin

    expect(page).to have_css('[id^="chat_thread_"]', count: 15)
    click_on 'Load more'

    expect(page).to have_css('[id^="chat_thread_"]', count: 20)
    expect(page).to have_text('No more pages!')
    expect(page).to have_no_link('Load more')
  end

  it 'registers a second passkey and deletes it after confirming' do
    sign_in_as_admin

    click_on 'Passkeys'
    click_on 'パスキーを追加'
    fill_in '名前（任意）', with: 'Second key'
    click_on 'パスキーを登録'

    # The authenticator used to sign in already holds a registered passkey.
    expect(page).to have_text('already registered')
    expect(AdminPasskey.count).to eq(1)
    browser_errors

    # Another device.
    @virtual_authenticator.remove!
    add_virtual_authenticator
    click_on 'パスキーを登録'

    expect(page).to have_css('td', text: 'Second key')
    expect(AdminPasskey.count).to eq(2)

    # Registering signs in with the new passkey, so the first one can go.
    within('tr', text: 'Test passkey') do
      dismiss_confirm('このパスキーを削除しますか？') { click_on '削除' }
    end
    expect(AdminPasskey.count).to eq(2)

    within('tr', text: 'Test passkey') do
      accept_confirm('このパスキーを削除しますか？') { click_on '削除' }
    end
    expect(page).to have_text('パスキーを削除しました')
    expect(AdminPasskey.pluck(:nickname)).to eq(['Second key'])
  end

  it 'updates a workspace' do
    workspace = create(:workspace, name: 'Acme')
    sign_in_as_admin

    click_on 'Workspaces'
    click_on 'Edit'
    fill_in 'OpenAI API key', with: 'sk-test-1234'
    click_on 'Save'

    expect(page).to have_text('Workspace was successfully updated.')
    expect(workspace.reload.open_ai_access_token).to eq('sk-test-1234')
  end

  it 'logs out' do
    sign_in_as_admin

    click_on 'Logout'

    expect(page).to have_current_path(admin_login_path)
    visit admin_chat_threads_path
    expect(page).to have_current_path(admin_login_path)
  end
end
