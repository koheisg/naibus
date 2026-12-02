# frozen_string_literal: true

module Admin
  class SessionsController < ApplicationController
    skip_before_action :require_admin_authentication

    def new
      return unless AdminPasskey.none?

      redirect_to new_admin_passkey_path,
                  notice: '最初にパスキーを登録してください（登録画面では Basic 認証が必要です）'
    end

    # POST /admin/session/options (JSON)
    def options
      if AdminPasskey.none?
        return render json: { error: 'パスキーが登録されていません' }, status: :not_found
      end

      options = AdminPasskey.relying_party.options_for_authentication(
        allow: AdminPasskey.pluck(:credential_id),
        user_verification: 'preferred'
      )
      store_webauthn_challenge(options.challenge)
      render json: options.as_json
    end

    # POST /admin/session (JSON)
    def create
      challenge = consume_webauthn_challenge
      return render_challenge_error if challenge.nil?

      passkey = AdminPasskey.find_by(credential_id: credential_params['id'])
      return render json: { error: '不明なパスキーです' }, status: :unprocessable_entity unless passkey

      webauthn_credential = AdminPasskey.relying_party.verify_authentication(
        credential_params,
        challenge,
        public_key: passkey.public_key,
        sign_count: passkey.sign_count
      )
      return render json: { error: '認証に失敗しました' }, status: :unprocessable_entity unless webauthn_credential

      passkey.update!(sign_count: webauthn_credential.sign_count, last_used_at: Time.current)
      sign_in_admin!(passkey)
      render json: { redirect_to: admin_chat_threads_path }
    rescue WebAuthn::Error => e
      render json: { error: e.message }, status: :unprocessable_entity
    end

    def destroy
      sign_out_admin!
      redirect_to admin_login_path, notice: 'ログアウトしました'
    end

    private

    def render_challenge_error
      render json: { error: 'チャレンジの有効期限が切れています。もう一度お試しください' },
             status: :unprocessable_entity
    end
  end
end
