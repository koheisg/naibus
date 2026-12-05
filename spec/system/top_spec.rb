# frozen_string_literal: true

require 'rails_helper'
require 'support/system'

RSpec.describe 'Top page' do
  it 'renders with the stylesheet and the scripts loaded' do
    visit root_path

    expect(page).to have_css('h1', text: 'naibus')
    expect(page).to have_link('Add to Slack')
    # Tailwind applies font-weight 700 to .font-bold only when its CSS loaded.
    expect(page.evaluate_script("getComputedStyle(document.querySelector('h1')).fontWeight")).to eq('700')
    # Turbo and Stimulus are loaded through the import map.
    expect(page.evaluate_async_script(<<~JS)).to be(true)
      const done = arguments[0];
      import('@hotwired/stimulus').then(() => done(!!window.Turbo), () => done(false));
    JS
  end
end
