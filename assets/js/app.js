import "phoenix_html"
import {Socket} from "phoenix"
import {LiveSocket} from "phoenix_live_view"
import {hooks as colocatedHooks} from "phoenix-colocated/ruta_radar"
import topbar from "../vendor/topbar"


const BrowserNotify = {
  mounted() {
    if (!("Notification" in window)) {
      this.el.remove()
      return
    }
    this.render()
    this.el.addEventListener("click", async () => {
      await Notification.requestPermission()
      this.render()
    })
  },
  render() {
    const label = this.el.querySelector("[data-label]")
    const states = {granted: "Avisos activados", denied: "Avisos bloqueados", default: "Activar avisos"}
    label.textContent = states[Notification.permission] || states.default
    this.el.disabled = Notification.permission !== "default"
  },
}

const Countdown = {
  mounted() { this.tick(); this.timer = setInterval(() => this.tick(), 1000) },
  updated() { this.tick() },
  destroyed() { clearInterval(this.timer) },
  tick() {
    const at = Date.parse(this.el.dataset.at || "")
    if (Number.isNaN(at)) { this.el.textContent = "—"; return }
    const s = Math.max(0, Math.round((at - Date.now()) / 1000))
    this.el.textContent = s >= 60 ? `${Math.floor(s / 60)} min ${String(s % 60).padStart(2, "0")} s` : `${s} s`
  },
}

const CopyText = {
  mounted() {
    this.el.addEventListener("click", async () => {
      const value = this.el.dataset.copy
      try {
        await navigator.clipboard.writeText(value)
        const label = this.el.querySelector("[data-label]")
        if (label) {
          const previous = label.textContent
          label.textContent = "Copiado"
          setTimeout(() => (label.textContent = previous), 1600)
        }
      } catch (_) {
        const field = document.getElementById(this.el.dataset.fallback)
        if (field) { field.focus(); field.select() }
      }
    })
  },
}

const syncAppearance = (scope = document) => {
  const root = document.documentElement
  scope.querySelectorAll("[data-theme-option]").forEach(el => {
    el.setAttribute("aria-pressed", el.dataset.themeOption === root.dataset.themeChoice)
  })
  scope.querySelectorAll("[data-fx-option]").forEach(el => {
    el.setAttribute("aria-pressed", el.dataset.fxOption === root.dataset.fx)
  })
}

const ThemeOptions = {
  mounted() { syncAppearance(this.el) },
  updated() { syncAppearance(this.el) },
}

window.addEventListener("rutaradar:appearance", () => syncAppearance())

window.addEventListener("phx:notify", ({detail}) => {
  if (!("Notification" in window) || Notification.permission !== "granted") return
  const notification = new Notification(detail.title, {body: detail.body, tag: detail.tag})
  notification.onclick = () => {
    window.focus()
    if (detail.url) window.location.href = detail.url
  }
})

window.addEventListener("rutaradar:dialog-open", e => e.target.showModal && e.target.showModal())
window.addEventListener("rutaradar:dialog-close", e => e.target.close && e.target.close())

const toB64 = buffer =>
  btoa(String.fromCharCode(...new Uint8Array(buffer))).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "")

const fromB64 = value => {
  const base64 = value.replace(/-/g, "+").replace(/_/g, "/")
  const padded = base64 + "=".repeat((4 - (base64.length % 4)) % 4)
  return Uint8Array.from(atob(padded), c => c.charCodeAt(0))
}

const passkeysAvailable = () => window.isSecureContext && "PublicKeyCredential" in window

const passkeyMessage = error => {
  switch (error && error.name) {
    case "NotAllowedError": return "Se canceló o se agotó el tiempo. Vuelve a intentarlo."
    case "InvalidStateError": return "Este dispositivo ya tiene una passkey de RutaRadar."
    case "SecurityError": return "El navegador no permite passkeys en esta dirección."
    case "NotSupportedError": return "Este dispositivo no admite passkeys."
    default: return "No se pudo completar la operación con la passkey."
  }
}

const PasskeyRegister = {
  mounted() {
    this.handleEvent("passkey:create", async options => {
      if (!passkeysAvailable()) {
        this.pushEvent("passkey_error", {message: "Este navegador no admite passkeys o la página no usa https."})
        return
      }
      if (window.location.origin !== options.origin) {
        this.pushEvent("passkey_error", {message: `Abre RutaRadar desde ${options.origin} para añadir la passkey.`})
        return
      }
      try {
        const credential = await navigator.credentials.create({
          publicKey: {
            challenge: fromB64(options.challenge),
            rp: options.rp,
            user: {...options.user, id: fromB64(options.user.id)},
            pubKeyCredParams: [{type: "public-key", alg: -7}, {type: "public-key", alg: -257}],
            authenticatorSelection: {residentKey: "required", userVerification: "preferred"},
            excludeCredentials: options.exclude.map(id => ({type: "public-key", id: fromB64(id)})),
            attestation: "none",
            timeout: 120000,
          },
        })
        this.pushEvent("passkey_finish", {
          attestationObject: toB64(credential.response.attestationObject),
          clientDataJSON: toB64(credential.response.clientDataJSON),
        })
      } catch (error) {
        this.pushEvent("passkey_error", {message: passkeyMessage(error)})
      }
    })
  },
}

const setupPasskeyLogin = () => {
  const box = document.getElementById("passkey-login")
  if (!box) return
  const elsewhere = document.getElementById("passkey-elsewhere")
  if (!passkeysAvailable() || window.location.origin !== box.dataset.origin) {
    if (elsewhere && window.location.origin !== box.dataset.origin) elsewhere.classList.remove("hidden")
    return
  }
  box.classList.remove("hidden")
  const button = document.getElementById("passkey-button")
  const status = document.getElementById("passkey-status")
  const token = document.querySelector("meta[name='csrf-token']").getAttribute("content")
  const post = (url, body) =>
    fetch(url, {
      method: "POST",
      credentials: "same-origin",
      headers: {"content-type": "application/json", "accept": "application/json", "x-csrf-token": token},
      body: JSON.stringify(body || {}),
    })
  const fail = message => {
    status.textContent = message
    status.classList.remove("hidden")
    button.disabled = false
  }
  button.addEventListener("click", async () => {
    button.disabled = true
    status.classList.add("hidden")
    try {
      const optionsResponse = await post(box.dataset.optionsUrl)
      const options = await optionsResponse.json()
      if (!optionsResponse.ok) return fail(options.error || "No se pudo iniciar el acceso con passkey.")
      const assertion = await navigator.credentials.get({
        publicKey: {
          challenge: fromB64(options.challenge),
          rpId: options.rpId,
          allowCredentials: options.allowCredentials.map(c => ({...c, id: fromB64(c.id)})),
          userVerification: options.userVerification,
          timeout: options.timeout,
        },
      })
      const verify = await post(box.dataset.verifyUrl, {
        rawId: toB64(assertion.rawId),
        authenticatorData: toB64(assertion.response.authenticatorData),
        signature: toB64(assertion.response.signature),
        clientDataJSON: toB64(assertion.response.clientDataJSON),
        return_to: box.dataset.returnTo,
      })
      const result = await verify.json()
      if (!verify.ok) return fail(result.error || "No se pudo verificar la passkey.")
      window.location.assign(result.redirect || "/")
    } catch (error) {
      fail(passkeyMessage(error))
    }
  })
}

if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", setupPasskeyLogin)
else setupPasskeyLogin()

const csrfToken = document.querySelector("meta[name='csrf-token']").getAttribute("content")
const liveSocket = new LiveSocket("/live", Socket, {
  longPollFallbackMs: 2500,
  params: {_csrf_token: csrfToken},
  hooks: {...colocatedHooks, BrowserNotify, Countdown, CopyText, ThemeOptions, PasskeyRegister},
})

const topbarColor = () =>
  getComputedStyle(document.documentElement).getPropertyValue("--color-primary").trim() || "#f5c400"

topbar.config({barColors: {0: topbarColor()}, shadowColor: "rgba(0, 0, 0, .25)"})
window.addEventListener("rutaradar:appearance", () => topbar.config({barColors: {0: topbarColor()}}))
window.addEventListener("phx:page-loading-start", _info => topbar.show(300))
window.addEventListener("phx:page-loading-stop", _info => topbar.hide())

liveSocket.connect()

window.liveSocket = liveSocket

if (process.env.NODE_ENV === "development") {
  window.addEventListener("phx:live_reload:attached", ({detail: reloader}) => {
    reloader.enableServerLogs()
    window.liveReloader = reloader
  })
}
