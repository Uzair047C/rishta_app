# Muzz → Flutter Rebuild Guide

> Companion to `report.md`. Maps the native app (from static analysis) to a Flutter equivalent.
> Short answer: **yes, the client is rebuildable in Flutter — but the backend (api.muzzapi.com, protobuf RPCs, websockets) is Muzz's; a clone needs its own server.**

---

## 1. Stack Mapping

| Muzz (native, from APK) | Flutter equivalent |
|---|---|
| Kotlin 2.0 + Jetpack Compose | Flutter + Material 3 |
| Wire protobuf + HTTPS REST | `dio` + `protobuf` pkg (or plain JSON to your own backend) |
| Room (~25 app tables) | `drift` (SQLite) |
| Realtime websockets (24 topics, 2 sockets) | `web_socket_channel` |
| Hilt DI + 402 ViewModels | Riverpod or Bloc |
| Navigation Compose/Fragment, 114 fragments | go_router |
| 100ms (HMS) voice/video calls | 100ms Flutter SDK (WebRTC, 9.8MB native lib on Android) |
| Google Play Billing + Stripe + Paymob | `in_app_purchase` (+ Stripe/Paymob SDKs if needed) |
| FaceTec liveness + Yoti ID/NFC | third-party SDKs — hardest part of the rebuild |
| 8+ ad SDKs (AppLovin, Pangle, FAN, Vungle, MBridge, AdMob, Confiant, ads.muzz.com) | skip — 1,735-class first-party ad sdk + bundled SDKs are most of the 54k-class bloat |
| Mixpanel + MoEngage + Firebase | Firebase flutter pkg + analytics of choice |
| WorkManager | `workmanager` |
| DataStore / EncryptedSharedPreferences | `shared_preferences` + `flutter_secure_storage` |

## 2. Feature Scope (from report.md §6)

11 features in the shipped app:
1. Dating core (swipe deck, matches, chat w/ images/GIFs/voice/video notes, disappearing messages)
2. Faith filters (sect, prayer, halal, marital status, children, education, ethnicity…)
3. Muzz Gold (subs + consumables: compliments, boosts, likes packs, travel pass)
4. Muzz Social (groups/posts/comments/follow)
5. Jamaa cross-app (shared token provider — Flutter uses deep links instead)
6. Matchmaker (QR/token invites, third-party swiping)
7. In-person events (tickets, check-in, attendees)
8. Voice/video calling
9. Verification (selfie liveness, ID docs, badge)
10. Offboarding (deactivate/delete)
11. Profile (photos, prompts, icebreakers incl. voice, compatibility questions)

**MVP** = onboarding → faith filters → swipe deck → match/chat → profile.
Realistic core scope: ~2,782 app-owned classes across those 11 features. Weeks-scale project, not day-scale.

## 3. Suggested Architecture (lazy version)

```
lib/
  main.dart            — app + router
  api/                 — dio client, endpoints (mirror /v3 route list from report.md §4)
  models/              — user, match, message, swipes (drift tables)
  features/
    onboarding/        — auth, profile create, faith filters
    discover/          — swipe deck, explore sections
    chat/              — matches list, chat screen, websocket topics
    profile/           — edit profile, prompts, photos
    gold/              — paywall, in_app_purchase products
  ws/                  — websocket client (typing, match status, premium state…)
```

Backend you must stand up yourself: REST + websocket server, image CDN, push (FCM), moderation, payments webhooks. The recovered API surface (210 `/v3` + 38 `/v2.5` routes, 24 websocket topics — report.md §4) is a usable spec.

## 4. Security lessons to not repeat (from security-threats.md)

- Add **certificate pinning** from day one (Muzz has none).
- Location: coarse or on-demand, not precise headers on every request.
- `allowBackup=false`; keep auth tokens in secure storage, chat DB encrypted if you store messages locally.
- Skip the ad-SDK pile: fewer SDKs = smaller attack surface and a 5MB app instead of 78.7MB.

---

*Source: `report.md` + `security-threats.md` in this folder.*
