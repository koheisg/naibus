# frozen_string_literal: true

# Route constraint that only exposes the mounted Mission Control job console to
# requests carrying an admin passkey session, so the console shares the
# admin console's passkey-only authentication instead of Basic auth.
class AdminAuthenticationConstraint
  def matches?(request)
    session = request.session
    passkey_id = session[:admin_passkey_id]
    authenticated_at = session[:admin_authenticated_at]
    return false if passkey_id.blank? || authenticated_at.blank?
    return false if Time.zone.parse(authenticated_at.to_s) < AdminPasskey::SESSION_LIFETIME.ago

    AdminPasskey.exists?(id: passkey_id)
  rescue ArgumentError
    false
  end
end
