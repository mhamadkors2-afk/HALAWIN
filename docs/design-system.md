# HALAWIN Design System

Status: approved initial design baseline — 2026-12-14.

## Brand
- Name: HALAWIN (Arabic display: هلا وين)
- Tagline: PLAY • CONNECT • WIN
- Positioning: premium digital entertainment, social connection and rewards.
- Logo lockup: independent emblem + HALAWIN wordmark. The first vector emblem is implemented as an SVG for Admin and a matching CustomPainter widget for Flutter: geometric H, gold sparkle and teal accent. This is the initial approved digital mark; it can be refined after visual review.

## Core palette
- Midnight Violet: #17152F
- Electric Purple: #7548E8
- Reward Gold: #FFB547
- Neon Teal: #21D4C2
- Dark app background: #11101B
- Dark surface: #1B1930
- Light app background: #F6F5FB
- Light surface: #FFFFFF

Purple is for primary actions and brand emphasis. Gold is reserved for rewards and premium highlights. Teal indicates positive/active states. Red is reserved for errors and destructive actions. Never communicate state by color alone.

## Theme behavior
- Default follows OS preference (system/light/dark).
- Flutter uses ThemeMode.system, theme and darkTheme.
- Admin web uses prefers-color-scheme CSS tokens.
- Both apps must support Arabic RTL and English LTR. Use logical start/end spacing in web CSS and Directionality/localization in Flutter.

## Typography
- Arabic: IBM Plex Sans Arabic preferred, Cairo/system fallback.
- Latin/numerals: Inter/system fallback.
- Headings 700–800; body 400–500; metadata 400–600.
- Use tabular numerals for balances, counters and analytics.

## Shape, spacing, elevation
- 4px base spacing scale: 4, 8, 12, 16, 20, 24, 32.
- Cards: 16–20px radius; hero panels: 22–24px.
- Inputs/buttons: 12–14px radius.
- Restrained shadows and subtle borders; avoid excessive glass, neon glow and heavy 3D.
- Motion: 180–240ms standard transitions; respect reduced-motion preferences.

## Shared component rules
- Buttons: primary purple, secondary outlined/surface, destructive semantic red.
- Cards: theme surface, subtle border, consistent radius and padding.
- Status: text + icon + color, never color alone.
- Navigation: clear active state and consistent icon family.
- Every data-driven section needs loading, empty, error and disabled states.

## Product distinction
- HALAWIN user app: discovery, entertainment, games, room and rewards; more expressive visual hierarchy.
- HALAWIN Admin: dense, calm, operational; same tokens and brand lockup, with stronger data readability and restrained decoration.
- Both use the same brand, semantic colors, typography scale, spacing and shape language.

## Implementation boundaries
- Flutter: theme tokens currently centralized in main.dart; use ThemeMode.system.
- React admin: CSS custom properties in style.css and prefers-color-scheme media query.
- Visual-system work must not change backend, database schema, auth endpoints or business logic.
