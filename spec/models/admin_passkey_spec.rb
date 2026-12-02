# frozen_string_literal: true

require 'rails_helper'

RSpec.describe AdminPasskey, type: :model do
  it 'is valid with valid attributes' do
    expect(build(:admin_passkey)).to be_valid
  end

  it 'requires a credential_id' do
    expect(build(:admin_passkey, credential_id: nil)).to be_invalid
  end

  it 'requires a public_key' do
    expect(build(:admin_passkey, public_key: nil)).to be_invalid
  end

  it 'does not allow duplicate credential_ids' do
    passkey = create(:admin_passkey)
    expect(build(:admin_passkey, credential_id: passkey.credential_id)).to be_invalid
  end

  it 'enforces credential_id uniqueness at the database level' do
    passkey = create(:admin_passkey)
    duplicate = build(:admin_passkey, credential_id: passkey.credential_id)
    expect { duplicate.save(validate: false) }.to raise_error(ActiveRecord::RecordNotUnique)
  end
end
