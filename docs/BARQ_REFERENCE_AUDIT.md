# Barq 4.3.0 reference audit for HALAWIN

## Source and inspection limits

- Reference file: `barq-4.3.0.apk`, Android package built with Flutter.
- Inspection method: APK archive, Flutter asset manifest, font manifest, and strings/symbols in the compiled ARM64 Flutter AOT library.
- The APK is compiled application code, not the original Dart project. This audit records discoverable screen names and bundled assets; it does not claim to reconstruct every Barq interaction or pixel-level layout.
- HALAWIN will use comparable product patterns and interaction quality, but its own brand, copy, colors, and original components. Barq logos, artwork, and proprietary implementation are not copied.

## Reference font inventory

The APK bundles these font families:

- Almarai (Light, Regular, Bold, ExtraBold)
- Tajawal (Light, Regular, Medium, Bold)
- IBM Plex Sans Arabic (Regular, Medium, SemiBold; family name in the APK: `PlexArabic`)
- Rubik (variable)
- Changa
- Cormorant

HALAWIN already uses IBM Plex Sans Arabic across its mobile theme. This is a direct font-family overlap with the reference APK; no font replacement is required for the requested visual alignment.

## Barq user-facing screens found in the APK

- Account, Profile, Phone, OTP, Set Password, Intro, Lobby, Home, Out, Plus
- Wallet, Top-up Flow, Top-up Log, Buy Points, Points Market, Market
- Radio, Notifications, Messages, Requests, Friends, Friends Board
- Events, Event Detail, Monthly Race, Winners, Win, Active Board, Board
- Spin, Spin Prizes, Scratch
- Fun Hub, Dares, Duels, Duel Play, Auctions, Auction Detail
- Question, Puzzle, Tasks, Guide, Review, Instagram, Invited, Print

## Barq administration screens found in the APK

- Admin overview and main admin area
- Users, Staff, Content, Events, Economy, Market, Credit, Ledger, Payouts
- ShamCash, Radio, Broadcast, Show, Shows
- Notifications, Popup, Support, Support Thread, Invites, Names
- Weekly, Growth, Health, Engine, Devices, WhatsApp
- Predictions, Questions, Question Statistics, Rules, System, Versions
- Agent management

## HALAWIN implementation map

### Existing user application areas

- Authentication and onboarding
- Home and profile
- Wallet, top-up, wallet conversion, referrals, subscriptions
- Marketplace
- Activities, questions/contests, tasks
- Prize wheel
- HALAWIN Live room
- Radio/audio hub

### Existing administration areas

- Dashboard
- User administration
- Content administration
- Economy, subscriptions, referrals, wheel
- Marketplace administration
- Top-up operations and finance reports
- Radio library/channel administration
- Live room configuration and admin microphone broadcast

### Requested improvements being implemented in this work

- Live-room comments are session-scoped: they are visible while the room is live and deleted when the live session ends or a new session starts. Gift transactions remain available for financial/accounting history.
- Admin microphone broadcast screen polls and displays the current session's comments, gifts, and sticker reactions.
- Five reaction stickers: laugh, cry, happy, like, angry, launched from one attachment-style reaction icon.
- Wheel segment editor: prize type/value, active state, probability in basis points, and expected appearances per 1,000 spins. Activation still requires a valid probability distribution.
- App-scoped radio playback with a home-screen play/pause control, so navigation between HALAWIN sections does not dispose the player.
- Floating notification toasts and a notification inbox entry point.
- Subscription plan benefits for profile-picture frames and decorated live-room comment frames, with 3D-style previews.

## Remaining feature gaps versus the reference inventory

The APK exposes more modules than the current HALAWIN source tree. These remain candidates for subsequent build phases rather than being represented as already complete:

- Friends, friend boards, private messages, and requests
- Duels and duel play
- Auctions and auction details
- Dares, puzzles, and scratch cards
- Event detail pages, monthly/weekly races, leaderboards, and winners
- Dedicated points market/board and top-up history
- Predictions, polls, question statistics, and richer show programming
- Support threads, popup campaigns, device controls, WhatsApp/Instagram integrations, and agent management

## Product implementation rule

Use the reference's breadth and polished interaction patterns as a product benchmark, not as a promise that every Barq screen already exists in HALAWIN. Each remaining module needs its own user flow, permissions, backend contract, database model, and abuse/fraud controls before it is considered complete.
