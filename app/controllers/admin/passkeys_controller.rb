# frozen_string_literal: true

module Admin
  class PasskeysController < ApplicationController
    skip_before_action :require_admin_authentication
    before_action :authenticate_passkey_management_access

    def index
      @passkeys = AdminPasskey.order(:created_at)
    end

    def new; end

    # POST /admin/passkeys/options (JSON)
    def options
      options = AdminPasskey.relying_party.options_for_registration(
        user: AdminPasskey.user_entity,
        exclude: AdminPasskey.pluck(:credential_id),
        authenticator_selection: { resident_key: 'preferred', user_verification: 'preferred' }
      )
      store_webauthn_challenge(options.challenge)
      render json: options.as_json
    end

    # POST /admin/passkeys (JSON)
    def create
      challenge = consume_webauthn_challenge
      if challenge.nil?
        return render json: { error: 'チャレンジの有効期限が切れています。もう一度お試しください' },
                      status: :unprocessable_entity
      end

      webauthn_credential = AdminPasskey.relying_party.verify_registration(credential_params, challenge)
      return render json: { error: '登録に失敗しました' }, status: :unprocessable_entity unless webauthn_credential

      passkey = AdminPasskey.create!(
        credential_id: webauthn_credential.id,
        public_key: webauthn_credential.public_key,
        sign_count: webauthn_credential.sign_count,
        nickname: params[:nickname].presence
      )
      sign_in_admin!(passkey)
      render json: { redirect_to: admin_passkeys_path }
    rescue WebAuthn::Error, ActiveRecord::RecordInvalid => e
      render json: { error: e.message }, status: :unprocessable_entity
    end

    def destroy
      passkey = AdminPasskey.find(params[:id])

      if AdminPasskey.count <= 1
        return redirect_to admin_passkeys_path,
                           alert: '最後の1件のパスキーは削除できません（ロックアウト防止）'
      end

      deleting_current = passkey == current_admin_passkey
      passkey.destroy!
      sign_out_admin! if deleting_current
      redirect_to admin_passkeys_path, notice: 'パスキーを削除しました'
    end

    private

    # While no passkey is registered yet, the existing Basic credentials
    # guard the registration flow (bootstrap). As soon as the first
    # passkey exists, only a passkey-authenticated session can manage
    # passkeys, and Basic authentication stops working.
    def authenticate_passkey_management_access
      if AdminPasskey.none?
        basic_auth
      else
        require_admin_authentication
      end
    end
  end
end
