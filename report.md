# Muzz (com.muzmatch.muzmatchapp) v8.93.0a — Complete App Analysis

> Static analysis of `A:\rea\muzz-apk\` via REA (jadx-headless-mcp 0.7.1) + direct binary reads of dex string pools, resources.arsc, binary XML, and native ELF strings.
> Evidence ID (package summary): `ev_dab8dee7deb7887dfa0aa7ce1060f3c9422fabe9b2bc2ffec58d90cc24179424`

---

## 1. Identity & Build

| Field | Value |
|---|---|
| Package | `com.muzmatch.muzmatchapp` |
| Version | **8.93.0a** (versionCode 500011757) |
| minSdk / targetSdk | 32 (Android 12L) / 37 |
| DEX files | 8 (`classes.dex`–`classes8.dex`) + 2 hidden Facebook Audience Network dex in assets |
| Total classes | 54,198 (jadx) — ~2,782 app-owned (`com.muzz.*`), rest bundled SDKs |
| Build | R8 full-mode obfuscated; Kotlin 2.0.x; Jetpack Compose (140 files) + XML Views (474 layouts) hybrid; Hilt DI |
| Build revision | `14890c1bbd7c673b976244160708b62cd14c4169` (META-INF/version-control-info.textproto) |
| Distribution | App Bundle splits: base 78.7 MB, arm64 native split 20.2 MB, xxhdpi split 4.1 MB |
| Own proto module | `com.muzz.android:proto` (Squareup Wire protobuf models in `api.*`, `core.*`) |

Internally the codebase is called **"marriage"** — legacy of the Muzmatch → Muzz rename. Core namespace: `com.muzz.marriage.*`, alongside `social`, `jamaa` (sister app), `matchmaker`.

## 2. Manifest — Components & Entry Points

- **Application**: `com.muzz.app.MuzzApplication` (+ `MuzzBackupAgent`), `largeHeap`, `allowBackup=true`.
- **Launcher**: `com.muzz.marriage.misc.presentation.routing.RoutingActivity` — singleTask, splash, portrait, **5 launcher aliases** (`RoutingActivityGoldIcon`, `DiscreetIcon`, `FlutterIcon`, `NonPremiumIcon`).
- **Counts**: 111 activities / 22 services / 14 receivers / 12 providers / 5 activity-aliases / 62 meta-data / 57 permissions.
- **Deep links (autoVerify)**: `https://*.muzz.com`, `muzz.com`, `social.muzz.com`, `jamaa.com`, Branch links `go.muzz.com`, `links.muzz.com`, `gomuzz.app.link`, `muzz.go.link`, `gomuzz-alternate.app.link`, custom scheme `muzz://open` (+ `muzz://social/…` routes).
- **Exported activities of note**: Share / ShareSelector (media share-in), Stripe `LinkRedirectHandler`, `StripeBrowserProxyReturn`, Financial Connections, MoEngage debugger.
- **Services**: `InCallService` + `IncomingCallService` (calling), `AudioMediaPlayerService` (voice notes), `MyFcmListenerService` (FCM), HMS screen capture, WorkManager foreground.
- **Content providers**: `com.muzz.shared.account.TokenProvider` (custom `com.muzz.TOKEN_PROVIDER` permission — shared token with the **Jamaa** sibling app), FileProvider, per-SDK init providers (Adjust, Vungle, Facebook Ads, AppLovin, MBridge, MoEngage, Firebase, MLKit, Yoti).

**Permissions**: identity, camera, mic, contacts, media, location (fine+coarse), biometrics, phone, billing, notifications, NFC, badges, bluetooth — plus `DETECT_SCREEN_CAPTURE`, `MANAGE_OWN_CALLS`, several `FOREGROUND_SERVICE_*`, Amazon PrivacyPass attest, Play license check.

## 3. Architecture — Module Map

| Module | Classes | Purpose |
|---|---|---|
| `marriage` | 1,391 | Core dating app: onboarding (213), navigation (169), upsells (159), billing (124), editprofile (95), **appactions** (93 server-driven remote actions), discover (89), login (45), matchmaker (42), compatibilityquestions, prompts, goldcenter, compliments, verificationbadge/engine, calling, chat, share, etc. |
| `social` | 108 | Muzz Social: feed, groups, posts, comments, follow, bookmarks |
| `shared` | 96 | auth, network, remoteconfig, account, Room DB, location, experiment framework |
| `chat` | 84 | Message UI, attachments/media capture, video notes, reactions, deletion, contact sharing, rate-and-unmatch |
| `offboarding` | 54 | Delete/deactivate flows |
| `events` | 49 | In-person events: tickets, check-in, attendees, scalable (virtual) events |
| `settings`/`menu`/`app`/`chatlist`/`report`/`admob`/`core` | 35/22/35/22/21/17/13 | Screens, single-activity host (`MarriageFragmentContainerActivity`), workers/syncers, FCM |
| `calling` | 6 | HMS/100ms glue |
| misc | ~15 | events proto, inapp, gifselector, croppicture, supportchat, analytics, navigator, facedetection |

**UI stack**: 114 Hilt fragments, 402 ViewModels, Compose + classic views, Material3, Lottie, Navigation Compose/Fragment.

## 4. Networking — Backends, Protocol, Realtime

**Transport**: HTTPS REST + protobuf (`application/protobuf`, Squareup Wire). No GraphQL/Apollo/Sendbird. Every `/v3/...` path is a protobuf RPC; `/v2.5/...` paths are legacy JSON.

**Embedded server config** (`ServerInfo`, verbatim from dex):
```
ServerInfo(id=prod,
  host=api.muzzapi.com,
  wsAddressMarriage=https://ws.muzzapi.com:443,
  wsAddressSocial=https://api.muzzapi.com/v3/s/websockets/,
  muzzWebsiteDomain=muzz.com,
  jamaaWebsiteDomain=jamaa.com)
```

**Service hosts** (dex string pool):
- `api.muzzapi.com` — main API
- `ws.muzzapi.com:443` — **marriage (dating) realtime websocket**
- `api.muzzapi.com/v3/s/websockets/` — **social realtime websocket**
- `chat.muzz.com`, `marriage-{events,other,profile,thumbnail}.muzz.com`, `social-{content,other,profile}.muzz.com`, `ads.muzz.com` — internal microservices/gateway domains
- `socialcdn.muzzapi.com`, `euw2-p-all-cdn-7cxbcf7s.muzzapi.com` — CDN (us-east-2 S3/CloudFront naming)
- `github.muzzapi.com/v2.5/status.json` — status/health endpoint
- `api.muzzapi.com/v3/captcha` — captcha (hCaptcha SDK present)

### API surface (210 `/v3` + 38 `/v2.5` routes)

Prefix map: `/v3/a/*`=account, `/v3/m/*`=marriage profile, `/v3/s/*`=social, `/v3/matches|swipe|call|consumable|purchase|events|explore|report|support|gif|auth|block|actions|unfurl|datasets`.

Highlights:
- **Auth**: `/v3/auth/login/{email,phone,google,shared-session}`, `/confirm/{email,phone}`, `/retry/*`, logout. No Apple Sign-In.
- **Profile**: create/edit/delete/deactivate/reactivate, `identity-verification/session`, email edit+confirm, pin-location, idfa, app-store-region, set-mode (`MARRIAGE_AND_SOCIAL` / `MARRIAGE_ONLY` / `SOCIAL_ONLY` / `MATCHMAKER_ONLY`).
- **Matching**: `/v3/matches/{new,active,unmatched}`, `/v3/matches/messages/{send,read,list,delete,emojireact-set,generate-openers,send-admin}`, `/v3/matches/messages/disappear` (**disappearing messages**), `/v3/swipe/*`, `/v3/discover`, explore sections/history/reveal-filters.
- **Compliments & consumables**: send/accept/decline/view/cancel compliments, boost consume, swipe-history-reset.
- **Calls**: request/start/end/enable/disable.
- **Payments**: Play Billing `/v3/purchase/google/subscription`, Stripe (ephemeral key, setup intent, 3DS), **Paymob initiate/finalize** (Egypt), legacy `/v2.5/payments/{easypaisa,jazzcash,simpaisa}` (Pakistan). Currencies EGP, PKR.
- **Social**: 80+ routes — feed, groups (join/leave/invite/admin/cover), posts, comments, likes, bookmarks, follow, translate, notifications, unfurl.
- **Support**: chat list/send/mark-as-read/reopen/feedback, issue create (+public), transactions.
- **Matchmaker**: invite create/accept/resolve + QR share tokens (`/v2.5/marriage-qr-share-{token,swipe}`).
- **Events**: upcoming/single/subscribe/check-in/cancel-ticket/attendees + swipe-profiles.

### Websocket topics (protobuf)

`TypingIndicator`, `MatchStatusChanged`, `PremiumStateChange`, `SubscriptionChanged`/`Cancelled`, `BoostExpired`, `TravelPassExpired`, `OtpDelivery`, `IdentityVerificationUpdate`, `ReceivedCompliment`, `SafetyUpdate`, `ConfigRefresh`, `RemoteAppActionsRefresh`, `InPersonEventSubscribed`, `SwipeResetCompleteEvent`, `MediaProcessorFailure`, `GroupTopic`, `PostTopic`, `SocialProfileTopic`, `IndicatorTopic`, `WebsocketStream`/`Topic`, `SetWebsocketTopicsResponse`, `APIWebsocketMessage`.

### Custom headers

`X-Muzz-Client-Location-{Latitude,Longitude,Accuracy,Spoofed}`, `X-Muzz-Device`, `X-Muzz-Device-Platform`, `X-Muzz-Device-Version`, `X-Yoti-Auth-Token`, `X-Yoti-Device-Meta`.

## 5. Data Layer

**Room tables (app-owned)**: `marriage_profiles`, `marriage_users`, `matches`, `messages`, `message_paging_2`, `message_drafts`, `swipes`, `explore_*` (10 tables), `compliments`, `contact_sharing_accepted`, `compatibility_question_drafts`, `icebreaker_question_answers`, `matchmaker_relationships`, `media_items`, `social_comments`, `social_conversations`, `support_chats`, `pending_purchases`, `pending_uploads`, `discover_items`, `undo_discover_items`, analytics tables.
Third-party DBs: MoEngage, Firebase measurement, WorkManager, ExoPlayer, ad-SDK tables.

**DataStore/Preferences**: incl. `gold_onboarding.prefs`; debug prefs id `com.muzmatch.muzmatchapp.prefs`.

## 6. Feature Inventory

1. **Marriage/dating core** — swipe deck, discover sections (For You, Liked You, Get Seen Again, add-matchmaker, compatibility questions, events), matches/chat with text, images, GIFs, voice notes, **video notes**, reactions, disappearing messages, AI-ish server openers generation (`generate-openers`), chat request flow, rate & unmatch, rematch.
2. **Faith-specific filters** (proto models) — Sect, PractisingLevel, prayer_frequency, OnlyEatsHalal, DrinksAlcohol, Smoker, MaritalStatus, DoesHaveChildren/FutureChildren, Education, Ethnicity, Dress, Bio, ActivityStatus, Location + ranges, Gold-only filter, Verified, PublicPhotos, JustJoined, WillingToRelocate (national/abroad), sorting.
3. **Muzz Gold** (subscription) — product catalog recovered verbatim from dex:
   - `premium-gold-sub-p1w / p1m / p3m / p6m / p1y`
   - Consumables: `compliment-{1,5,10,25}`, `boost-{1,5,10,25}`, `likes-{15,30,45}`, `travel-pass-p1d`, `swipe-history-reset`
   - Perks: invisible mode, birthday gold, gifted gold, grace period/billing retry/reactivation, chat slots; upsell experiments (`gold.trial.full/half/refreshv2`, `gold.threetier`, `gold.discount.*`, `threeTierSlider`).
4. **Muzz Social** — groups/posts/comments/likes/follow/bookmarks/translate, anonymous avatars (`anonymous_male/female.png` on socialcdn), group categories & covers, moderation (hide/show, mute, admin appointment).
5. **Jamaa** — sister-app cross-linking (`jamaa.com`, download banner/sheet, "show marriage link"), shared TokenProvider + shared-session login.
6. **Matchmaker** — third party manages your swiping: invite create/accept/resolve, QR/token share, matchmaker-only account mode.
7. **In-person events** — browse/subscribe/ticket/check-in (NFC), attendees, scalable (virtual) events with live lifecycle worker, notifications, bans/blocking.
8. **Calling** — voice/video over **100ms (HMS) SDK** (`live.hms.video`, WebRTC), full-screen incoming-call service, call log, FCM call notifications.
9. **Privacy/verification** — selfie + liveness (FaceTec), ID doc capture & NFC passport reading (Yoti, incl. **Aadhaar QR** assets for India), verification badge, passcode lock, screenshot detection (`ScreenshotProtection*` + `DETECT_SCREEN_CAPTURE`), photo visibility/blur toggles.
10. **Offboarding** — deactivate/delete with success-offboarding matches flow, banned/deactivated states, appeals page deep link.
11. **Profile** — photos w/ face-detection gating (MLKit), text prompts, **icebreakers incl. voice answers**, compatibility questions, education/bio, intro audio/video (`/v2.5/media/profile/{audio,icebreaker,video}`), share profile (link + QR + swiping share).

## 7. Third-Party SDK Inventory

| Category | SDKs |
|---|---|
| Ads (heavy) | **AppLovin** (MAX mediation, shadowed OkHttp), **ByteDance/Pangle** (1,302 classes + `libpglarmor.so`), **Facebook Audience Network** (2,929 classes + hidden dex + `libbb88.so`), **Vungle/LifeStreet**, **MBridge/TopOn**, **Google AdMob** + mediation adapters, IAB OMPID, **Confiant** (ad-quality, `libnhook.so` WebView hooks), Clarium, hCaptcha, `ads_mobile_sdk` (1,735 classes — direct ads from `ads.muzz.com`, JSON "cereal_box" creatives) |
| Attribution | **Adjust** (+ `libsigner.so` signature lib, `com.adjust.sdk.sig.NativeLibHelper`) |
| Analytics/CRM | **Mixpanel** (token `9d7cb79a41949f8fece4682a5bfc2dbe`, Session Replay), **MoEngage** (push/cards/in-app; workspace via remote config), **Firebase** Analytics/Crashlytics/RemoteConfig/Messaging/Sessions |
| Payments | **Stripe** (120 classes: Link, Financial Connections, 3DS2, Klarna/Affirm/iDEAL/Bancontact/SEPA/PayPal/Amazon Pay/crypto/etc.), **Google Play Billing**, **Paymob/Easypaisa/Jazzcash/Simpaisa** |
| Identity | **Yoti** (1,823 classes — ID capture, NFC), **FaceTec** (434 classes / 34 MB — 3D liveness), Google Identity/Credentials |
| Realtime/Video | **100ms HMS** (572 classes, WebRTC `libhmsjingle_peerconnection_so.so` 9.8 MB) |
| Media | ExoPlayer/Media3, Glide, mp4parser/ISO, YUV/RenderScript toolkit, CameraX, MLKit face/barcode/language/smart-reply |
| Misc | WorkManager, Room, DataStore, `skydoves/cloudy` (blur), **RootBeer** (+`libtoolChecker.so`), libphonenumber, jsoup |

## 8. Native Libraries (arm64-v8a split)

| Library | Size | Purpose |
|---|---|---|
| `libhmsjingle_peerconnection_so.so` | 9.8 MB | WebRTC (100ms calls) |
| `libPhoenixAndroid.so` | 3.6 MB | Player/engine |
| `libbb88.so` | 1.6 MB | Facebook Audience Network runtime |
| `libsigner.so` | 1.3 MB | **Adjust signature** |
| `libc++_shared.so` | 1.25 MB | stdlib |
| `libnms.so` | 302 KB | ByteDance NMS |
| `libnhook.so` | 109 KB | **Confiant anti-ad-fraud WebView hooks** |
| `libapminsight{a,b}.so` | 100/125 KB | ByteDance APM |
| `libpglarmor.so` | 68 KB | Pangle crypt (`PglCryptUtils_bc`) |
| `libtoolChecker.so` | 5.5 KB | **RootBeer native root check** |
| others | — | `libyuv*`, `libimage_processing_util_jni`, `librenderscript-toolkit`, `libandroidx.graphics.path`, `libapplovin-native-crash-reporter`, `libtt_ugen_layout`, `libbuffer/file_lock_pgl`, `libsurface_util_jni`, `libdatastore_shared_counter` |

## 9. Security & Privacy Posture

- **No certificate pinning** for Muzz APIs — `CertificatePinner` only in AppLovin's shadowed OkHttp; no pin list, no `network_security_config.xml`. Traffic relies on TLS + server-side validation.
- **No E2E message encryption** — no libsignal/Curve25519/double-ratchet; only Google **Tink** classes (ChaCha20/AES key types). Messages ride TLS; `ciphertext` appears only in TLS/Stripe contexts. `NetworkDataSecurityConfig`/`StorageEncryptionConfig` proto fields suggest server-driven toggles, no client-side E2E stack.
- Root/emulator hygiene: RootBeer native + `isEmulator` analytics flag; screenshot-protection classes + `DETECT_SCREEN_CAPTURE` permission.
- **Embedded keys** (client-side, public-by-design): Google API key `AIzaSyDVI7yFe7Wk1Ag1ifDmMUECwM4ERnKEd1E`; OAuth client `94997389894-4lasmndo89kcssm2ib1h1mlobv5n2l4a.apps.googleusercontent.com`; Firebase app id `1:94997389894:android:c44574f714d9d98b`; Mixpanel token above. No hard-coded session secrets.
- Auth: bearer token + refresh token, shared with **Jamaa** via `TokenProvider` content provider guarded by custom permission.
- Anti-spoof: `X-Muzz-Client-Location-Spoofed` header (server-detectable spoof flag).

## 10. Evidence & Gaps

- Package summary Evidence: `ev_dab8dee7deb7887dfa0aa7ce1060f3c9422fabe9b2bc2ffec58d90cc24179424` (jadx 0.7.1, 54,198 classes, 3,870 resources, complete manifest).
- All other facts: direct reads of `base.apk` / `split_config.arm64_v8a.apk` (dex string pools, binary AXML, resources.arsc, native ELF strings).

### Unknowns (static-analysis limits)

- APK signatures not verified.
- Native-lib internals of `libbb88`, `libnms`, `libPhoenixAndroid` not disassembled.
- Server-side behavior (E2E claims, pinning, moderation) unknowable statically.
- jadx export skipped `muzz-analysis/src/resources` (empty dir); manifest XML retained in evidence JSON, resource strings read from raw zip entries instead.

### Not run

- **apktool** — not on Windows PATH (`REA_APKTOOL_COMMAND` unset). Add `apktool.bat` to PATH or set the env var for a smali/XML cross-check.
- **JEB MCP** — server not running (default `http://127.0.0.1:8425/mcp` unreachable).
- Dynamic/runtime capture (requires device/emulator).
