import { Controller } from "@hotwired/stimulus"

// Drives the WebAuthn ceremonies for admin passkey registration
// (mode=create) and login (mode=get). It fetches credential options from
// the server, calls navigator.credentials, and posts the resulting
// credential back as JSON. All binary values are base64url-encoded, as
// expected by the webauthn gem on the server.
export default class extends Controller {
  static values = { mode: String, optionsUrl: String, callbackUrl: String }
  static targets = ["error", "nickname"]

  async start() {
    this.clearError()

    if (!window.PublicKeyCredential) {
      this.showError("このブラウザはパスキーに対応していません")
      return
    }

    try {
      const options = await this.postJSON(this.optionsUrlValue, {})
      const publicKey =
        this.modeValue === "create"
          ? this.decodeCreationOptions(options)
          : this.decodeRequestOptions(options)

      const credential =
        this.modeValue === "create"
          ? await navigator.credentials.create({ publicKey })
          : await navigator.credentials.get({ publicKey })

      const body = { credential: this.encodeCredential(credential) }
      if (this.hasNicknameTarget) body.nickname = this.nicknameTarget.value

      const result = await this.postJSON(this.callbackUrlValue, body)
      if (result.redirect_to) window.location.href = result.redirect_to
    } catch (error) {
      this.showError(error.message || "処理に失敗しました")
    }
  }

  // -- option decoding -------------------------------------------------

  decodeCreationOptions(options) {
    options.challenge = base64urlToBuffer(options.challenge)
    options.user.id = base64urlToBuffer(options.user.id)
    if (options.excludeCredentials) {
      options.excludeCredentials.forEach((credential) => {
        credential.id = base64urlToBuffer(credential.id)
      })
    }
    return options
  }

  decodeRequestOptions(options) {
    options.challenge = base64urlToBuffer(options.challenge)
    if (options.allowCredentials) {
      options.allowCredentials.forEach((credential) => {
        credential.id = base64urlToBuffer(credential.id)
      })
    }
    return options
  }

  // -- credential encoding ----------------------------------------------

  encodeCredential(credential) {
    const response = credential.response
    const encoded = {
      id: credential.id,
      rawId: bufferToBase64url(credential.rawId),
      type: credential.type,
      response: {
        clientDataJSON: bufferToBase64url(response.clientDataJSON),
      },
    }
    if (response.attestationObject) {
      encoded.response.attestationObject = bufferToBase64url(response.attestationObject)
    }
    if (response.authenticatorData) {
      encoded.response.authenticatorData = bufferToBase64url(response.authenticatorData)
    }
    if (response.signature) {
      encoded.response.signature = bufferToBase64url(response.signature)
    }
    if (response.userHandle) {
      encoded.response.userHandle = bufferToBase64url(response.userHandle)
    }
    return encoded
  }

  // -- helpers -----------------------------------------------------------

  async postJSON(url, body) {
    const response = await fetch(url, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        Accept: "application/json",
        "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]').content,
      },
      body: JSON.stringify(body),
    })
    const data = await response.json().catch(() => ({}))
    if (!response.ok) {
      throw new Error(data.error || `リクエストに失敗しました (${response.status})`)
    }
    return data
  }

  showError(message) {
    if (this.hasErrorTarget) this.errorTarget.textContent = message
  }

  clearError() {
    if (this.hasErrorTarget) this.errorTarget.textContent = ""
  }
}

function bufferToBase64url(buffer) {
  const bytes = new Uint8Array(buffer)
  let binary = ""
  bytes.forEach((byte) => {
    binary += String.fromCharCode(byte)
  })
  return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "")
}

function base64urlToBuffer(value) {
  const base64 = value.replace(/-/g, "+").replace(/_/g, "/")
  const padded = base64.padEnd(base64.length + ((4 - (base64.length % 4)) % 4), "=")
  const binary = atob(padded)
  const bytes = new Uint8Array(binary.length)
  for (let i = 0; i < binary.length; i++) {
    bytes[i] = binary.charCodeAt(i)
  }
  return bytes.buffer
}
