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

  it 'does not overwrite a passkey with the same credential_id' do
    passkey = create(:admin_passkey)

    expect { create(:admin_passkey, credential_id: passkey.credential_id) }
      .to raise_error(Dynamoid::Errors::RecordNotUnique)
  end
end
