# frozen_string_literal: true

module Admin
  class ApplicationController < ActionController::Base
    CHALLENGE_LIFETIME = 5.minutes

    before_action :require_admin_authentication

    helper_method :admin_signed_in?, :current_admin_passkey

    private

    def require_admin_authentication
      return if admin_signed_in?

      if request.format.html?
        redirect_to admin_login_path, alert: 'パスキーでログインしてください'
      else
        head :unauthorized
      end
    end

    def admin_signed_in?
      current_admin_passkey.present? && admin_session_fresh?
    end

    def current_admin_passkey
      return @current_admin_passkey if defined?(@current_admin_passkey)

      @current_admin_passkey =
        if session[:admin_passkey_id]
          AdminPasskey.find_by(id: session[:admin_passkey_id])
        end
    end

    def admin_session_fresh?
      authenticated_at = session[:admin_authenticated_at]
      return false if authenticated_at.blank?

      Time.zone.parse(authenticated_at.to_s) > AdminPasskey::SESSION_LIFETIME.ago
    rescue ArgumentError
      false
    end

    def sign_in_admin!(passkey)
      reset_session
      session[:admin_passkey_id] = passkey.id
      session[:admin_authenticated_at] = Time.current.iso8601
    end

    def sign_out_admin!
      reset_session
    end

    # HTTP Basic authentication. This is only used as a bootstrap while no
    # passkey is registered yet (see Admin::PasskeysController); once the
    # first passkey exists, Basic credentials no longer grant access
    # anywhere in the admin console.
    def basic_auth
      authenticate_or_request_with_http_basic do |username, password|
        if ENV['BASIC_AUTH_USER'].present? && ENV['BASIC_AUTH_PASSWORD'].present?
          ActiveSupport::SecurityUtils.secure_compare(username, ENV['BASIC_AUTH_USER']) &
            ActiveSupport::SecurityUtils.secure_compare(password, ENV['BASIC_AUTH_PASSWORD'])
        end
      end
    end

    def store_webauthn_challenge(challenge)
      session[:webauthn_challenge] = challenge
      session[:webauthn_challenge_expires_at] = CHALLENGE_LIFETIME.from_now.iso8601
    end

    # Returns the stored challenge if it exists and has not expired, and
    # removes it from the session so it cannot be replayed.
    def consume_webauthn_challenge
      challenge = session.delete(:webauthn_challenge)
      expires_at = session.delete(:webauthn_challenge_expires_at)
      return nil if challenge.blank? || expires_at.blank?
      return nil if Time.zone.parse(expires_at.to_s) < Time.current

      challenge
    rescue ArgumentError
      nil
    end

    def credential_params
      params.require(:credential).permit(
        :id, :rawId, :type,
        response: %i[clientDataJSON attestationObject authenticatorData signature userHandle]
      ).to_h
    end
  end
end
