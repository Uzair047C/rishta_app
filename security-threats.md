# Security Threats — Muzz v8.93.0a

> Companion to `report.md`. Threat assessment from static analysis of the APK (dex, manifest, native libs).
> Observations are evidence-backed; inferences and unknowns are marked. Static-only limits noted.

---

## High severity

### 1. No certificate pinning on any Muzz API — *observed*
- `CertificatePinner` exists only inside AppLovin's shadowed OkHttp copy; no pins, no `network_security_config.xml` in the manifest.
- **Failure mode**: any user with a rogue CA installed (corporate MDM, spyware app, Android user-cert) MITMs `api.muzzapi.com` and reads **every swipe, match, chat message, compliment, photo URL, and precise GPS header** in plaintext. For a dating app used in communities where disclosure is dangerous (LGBT users, conservative regions, honor-violence risk), an intercepted session is a physical-safety threat, not just privacy.

### 2. No end-to-end encryption for chat — *observed*
- No libsignal/Curve25519/double-ratchet anywhere; messages are protobuf over TLS to `api.muzzapi.com` / `ws.muzzapi.com`.
- **Failure mode**: Muzz server-side (or a server breach) exposes all message content. Combined with disappearing-messages being a *server-enforced* deletion (`/v3/matches/messages/disappear`), there's no cryptographic guarantee deleted messages are gone.

### 3. Precise location leaked on every request — *observed*
- Custom headers `X-Muzz-Client-Location-{Latitude,Longitude,Accuracy,Spoofed}` ride on all API traffic.
- **Failure mode**: one MITM (see #1) yields a precise home-address fix; the `Spoofed` flag also tells an attacker whether the user runs a fake-GPS app — which is itself sensitive (people spoof location to escape stalking).

### 4. `allowBackup="true"` with a custom backup agent — *observed* (manifest line 158)
- **Failure mode**: `adb backup`-style extraction / cloud backup restores the Room DB (`messages`, `matches`, `swipes`, `compliments` tables) and DataStore to another device. `EncryptedSharedPreferences` classes are present (`hzv`/`xbq` — `clearEncryptedSharedPreferences` logs), so some secrets are encrypted at rest — *unknown*: whether the auth token, message DB, and profile DB are inside that encrypted scope or plain Room. Plain Room + backup = full chat history copy off-device.

---

## Medium severity

### 5. Auth token shared with a second app via exported provider — *observed*
- `TokenProvider` is `exported="true"` (manifest 437–442) guarded by signature-level permission `com.muzz.TOKEN_PROVIDER`. `query()` hands back `token` + `accountUid` (pjx.java:45).
- Signature permission means only same-signature apps can read it — sound *if* the sibling app is genuinely Muzz-signed. **Threat**: the provider doubles the blast radius — compromise or malicious update of **either** Muzz or Jamaa app exposes both apps' sessions. Also a target for clone/repack attacks mimicking the permission name.

### 6. Client-side-only root/emulator detection — *observed*
- RootBeer + `libtoolChecker.so`, `isEmulator` analytics flag. Trivially bypassed (hide-root modules exist off the shelf).
- **Failure mode**: rooted device → Frida hooks → token extraction from memory, swipe-automation bots, scraping other users' profiles. Server-side anomaly detection is the only remaining control — *unknown*, out of static scope.

### 7. Embedded API keys / tokens — *observed*
- Google API key `AIzaSyDVI7yFe7…`, OAuth client, Firebase app id, Mixpanel token `9d7cb79a…` all in the dex.
- Standard practice and by design client-usable, but: Mixpanel token permits anyone to craft events that pollute Muzz's analytics (and Session Replay uploads UI content to a third party); the Google key can be abused outside the app until quota/referer limits bite. Low direct impact, real hygiene cost.

### 8. Massive ad-tech attack surface — *observed*
- 8+ ad SDKs including ByteDance/Pangle (with `libpglarmor.so` crypto wrapper), Facebook Audience Network (2 hidden dexes in assets — code loaded outside normal verification), Confiant `libnhook.so` which **hooks WebView internals**.
- **Threats**:
  - (a) any ad SDK is a supply-chain compromise vector — a malicious SDK update ships native code that runs with the app's full permission set (camera, mic, contacts, location);
  - (b) hidden dexes are a classic anti-analysis pattern, also used by malware — here it's FAN, but it means those code paths escape Play's and analysts' static review;
  - (c) WebView-hooking native libs expand exploit surface.

### 9. Sensitive-profile data to ad networks — *inferred from SDK routing*
- The app streams religion (sect, prayer frequency, halal), ethnicity, marital status, children — to a client that also runs AppLovin/Meta/Pangle/Vungle mediation. Whether any of that reaches ad SDKs is *unknown* (depends on server events), but the combination of `ads.muzz.com` first-party ads (1,735-class `ads_mobile_sdk` with "cereal_box" JSON creatives) plus third-party mediation means ad contexts can serve arbitrary remote content into a high-trust UI.

---

## Low severity / hygiene

### 10. WhatsApp zero-tap OTP receiver exported — *observed* (manifest 446–453)
- `WhatsAppZeroTapBroadcastReceiver`, exported, listening for `com.whatsapp.otp.OTP_RETRIEVED`. Standard OTP-retrieval pattern; risk limited but any exported receiver is intent-fuzzing surface.

### 11. Deep-link spoofing — *observed*
- 5 autoVerify link domains + `muzz://open`. Auto-verify means https links open in-app; `muzz://` custom scheme does **not** — any installed app can fire `muzz://open?...` and steer routing. `RoutingActivity` is a large routing table (169 navigation classes) — unvalidated scheme params are a classic screen-injection/phishing vector. *Unknown*: whether route params are validated; would need method review.

### 12. Discreet icon / passcode = privacy theater — *observed*
- 5 launcher aliases (`DiscreetIcon`, `FlutterIcon`, etc.) hide the icon, but `RoutingActivity` stays exported and launchable by name — a stalker who knows the package can launch it blind via `adb`/any launcher utility. Passcode lock helps; the alias trick alone doesn't.

### 13. `largeHeap` — minor
- Bigger heap aids memory-scraping tools; nothing actionable by itself.

---

## Not threats / mitigations present

- Release build not `debuggable`; `extractNativeLibs="false"`.
- TokenProvider is permission-guarded (signature level) — good design for its purpose.
- No `usesCleartextTraffic` flag set → cleartext defaults blocked on API 28+.
- AppLovin's internal pinner protects ad traffic only — irrelevant to user data.

---

## What static analysis cannot rule out

- Server-side rate limiting, moderation, fraud detection.
- Whether Room DBs are in the encrypted-preferences scope.
- Runtime integrity checks beyond RootBeer.
- Actual data shared to ad SDKs.

Verifying any of these needs a device run (Frida + traffic capture), not more APK reading.

---

## Bottom line

The real exposure is architectural: **unpinned TLS + no E2E + precise-location headers on a dating app**. Everything else is hardening detail around that core.
