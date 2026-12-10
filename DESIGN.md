# Design — Zena Gostar

Direction chosen by the user: **clean standard app, calibrated to Apple's Settings / Wallet**. Familiar and quiet; quality shows in precision, not decoration. One design on every device (Windows, Android, iOS); only the layout reflows.

Source of truth in code: `app/lib/ui/theme.dart` (tokens) and `app/lib/ui/widgets.dart` (components).

## Scene
Shop counter or small office, daytime, fluorescent or window light; also a phone in hand. → **Light mode.** (Dark mode later, as a setting.)

## Color (Restrained)
| Token | Value | Use |
|---|---|---|
| `C.ground` | `#F2F2F7` | page background |
| `C.surface` | `#FFFFFF` | grouped sections |
| `C.separator` | `#D8D8DC` | 0.5px row dividers, inset to text start |
| `C.label` | `#111114` | primary text |
| `C.secondary` | `#6C6C72` | subtitles, footers (≥4.5:1) |
| `C.tertiary` | `#9A9AA0` | chevrons, placeholders only, never body text |
| `C.tint` | `#0D6E57` | the one brand color: primary button, selection, links, focus |
| `C.danger` | `#D70015` | errors |

Icon badges use Apple's high-contrast system colors, **one color per concept, the same everywhere**:
sale green `#248A3D` · purchase orange `#C93400` · receive blue `#0040DD` · pay indigo `#3634A3` · expense pink `#D30F45` · service teal `#0071A4` · produce brown `#7F6545` · neutral gray `#636366`.

## Type
Vazirmatn (Farsi-digit build, bundled; never system fonts). Four sizes only:
`largeTitle` 30/700 · `title` 20/700 · `body` 16.5/400 (`bodyStrong` 500) · `footnote` 13.5.
Line height 1.35–1.6 for Persian. Money: `T.amount` (proportional figures: the Persian zero is narrow, so tabular spacing pulls numbers apart). Latin codes: `T.code` (monospace, LTR, so FD digits do not Persianize them).

## Layout
- Content column max 640px, centered; `PageBar` (app bar) shares the column width, so on desktop the header never detaches from the content.
- Page padding 20. Groups radius 14, 28 below each group. Header text sits above a group, footer text below it.
- Rows ≥56px tall: badge (32) + title + optional subtitle + trailing (chevron/check/switch).
- Primary action lives in `BottomAction`, full width, 54px, under the thumb.

## Components
`Group`, `ListRow`, `ChoiceRow` (check = selected), `SwitchRow`, `IconBadge` (white Lucide glyph on a colored rounded square), `PrimaryButton`, `LargeTitle`, `PageBar`, `PageColumn`, `showNote` (snackbar).

## Rules
- Icons: Lucide only, one stroke; icon always paired with a word.
- RTL: "forward" chevron points left (`chevronLeft`), back points right (`chevronRight`).
- Depth = ground/surface contrast. No shadows, no gradients, no card grids, no eyebrow labels above titles.
- No ripple splash; pressed state is a flat `C.pressed` fill.
- Motion: one 220ms ease-out fade between steps and pages; nothing decorative.
- Copy: everyday Persian, second person, no accounting jargon; controls name their action.

## Verifying
`flutter test test_screens --update-goldens` renders every screen at phone (390×844) and desktop (1280×800) with real fonts → `app/test_screens/out/`.
