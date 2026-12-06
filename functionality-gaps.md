# Rishta (Flutter rebuild) — Functionality Gap Analysis

> Companion to `flutter-rebuild.md`. Compares the Flutter app at `A:\rea\muzz\` ("Rishta") against the native Muzz APK (see `report.md` §6). Jamaa cross-app features excluded per request.
> Evidence: direct read of `muzz\app\lib\` (37 dart files, ~7.4k lines) + `pubspec.yaml`.

---

## 1. What's already built

| Feature | Where | Notes |
|---|---|---|
| Auth (email / phone / Google→Firebase) | `core/auth_providers.dart`, `features/auth/*` | token rotation, single-flight refresh, session expiry hook |
| Onboarding — 21 screens | `features/onboarding/*` | name, DOB, gender, photos+guidelines, selfie, bio, profession, ethnicity, nationality, sect, religious practice, alcohol, marital status, marriage intentions, move abroad, personality, interests, location, dual-group |
| Discover feed | `features/feed/feed_screen.dart` | server-ranked list, like/pass/block/report, pagination, entrance animation |
| Feed filters | same | age range + distance radius (bottom sheet) |
| Matches list + unmatch | `features/matches/matches_screen.dart` | unmatch via long-press popup |
| Chat | `features/matches/chat_screen.dart` | Stream Chat SDK (`stream_chat_flutter`) — text, attachments, voice notes via Stream |
| Subscriptions + like quota | `core/purchases.dart`, `features/subscription/*` | RevenueCat; daily like allowance, quota banner, lapse messaging |
| Selfie verification | `features/onboarding/selfie_screen.dart` | single endpoint `/verification/selfie` |
| Push (FCM) | `core/push.dart` | token registration + rotation to `/notifications/device` |
| Settings | `features/settings/settings_screen.dart` | notification prefs, logout |
| Infra | `core/api.dart`, `auth_storage.dart`, `storage.dart` | typed error codes → user messages, secure token storage |

Backend surface in use: `/auth/*`, `/feed*`, `/matches`, `/profile*`, `/subscription`, `/verification/selfie`, `/notifications/*`, `/reports` (23 routes).

## 2. What's left (vs report.md §6, minus Jamaa)

| # | Gap | What Muzz has | Size |
|---|---|---|---|
| 1 | **Faith search filters** | sect, prayer level, halal, drinks, smoker, marital status, children, education, ethnicity, dress, willing-to-relocate, verified, public photos, just-joined, sort — as *feed filters* | Small — most data is already collected at onboarding; needs filter sheet UI + backend params |
| 2 | **Swipe deck UI** | Tinder-style card stack with gestures | Small — feed is currently a `ListView`; swap in `flutter_card_swiper` or hand-rolled stack |
| 3 | **Explore sections** | Liked You, Get Seen Again, compatibility-question cards, events cards on the deck | Medium |
| 4 | **Compliments** | send/accept/decline pre-match notes; Gold consumable (`compliment-1..25`) | Medium |
| 5 | **Gold consumables + perks** | boosts, likes packs, travel pass, invisible mode, swipe-history reset, gifted gold, chat slots | Medium; mostly backend + a paywall entry per item |
| 6 | **Disappearing messages** | server-enforced vanish timers | Small — Stream has timers built in |
| 7 | **Profile editing** | post-onboarding edit screens (bio, photos reorder/primary, interests, prompts) | Medium — `core/providers.dart` already has `POST /profile` + `POST /profile/photo`; only UI missing |
| 8 | **Prompts / icebreakers / compatibility questions** | text prompts + voice icebreaker answers (`/v2.5/media/profile/icebreaker` in Muzz) | Medium |
| 9 | **Offboarding** | deactivate / delete account, appeals link | Small |
| 10 | **Rate & unmatch / rematch / rematchable states** | post-chat report flow, rematch rules (`previously_unmatched` error code already modeled) | Small |
| 11 | **Full verification** | FaceTec liveness, Yoti ID docs + NFC passport, badge issuance — currently selfie upload only | Large — third-party SDK work |
| 12 | **Voice/video calling** | 100ms HMS SDK, incoming-call service, call log, FCM call notifications | Large |
| 13 | **Matchmaker** | QR/token invites, third party swipes on your behalf, matchmaker-only account mode | Medium |
| 14 | **In-person events** | browse/subscribe/ticket/check-in/attendees | Medium |
| 15 | **Muzz Social** | groups, posts, comments, likes, follow, bookmarks, moderation | Large |

## 3. Cheap next wins

1 → faith filters, 7 → profile-edit screens, 9 → offboarding, 6 → disappearing messages, 2 → swipe deck.
(5 items, all small/medium, no new SDKs — data layer and endpoints largely exist.)

Heavy tail (defer): calling (12), full ID verification (11), Social (15) — each is SDK-heavy, weeks-scale on its own.

---

*Source: `report.md` §6 + `A:\rea\muzz\app\lib\` read on 2026-12-05.*
