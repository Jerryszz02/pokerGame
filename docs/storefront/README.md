# Player-facing storefront

The [public itch.io page](https://jerryszz02.itch.io/poker-game) and [GitHub About section](https://github.com/Jerryszz02/pokerGame) were updated and checked on 2026-12-24. This directory mirrors the store copy for v1.4.0. Editing a file here does not publish a page or change a game build. See the [release record](../releases/1.4.0.md) for the packages and their checks.

## Design direction

Keep “Your seat at the table is always open.” Lead into “Learn poker. Make mistakes. Replay every decision.” Show what a new player can do for free, then show the actual three-hand tutorial, live coaching, replay and style chart. Distinguish browser loading from offline desktop play. Only advertise features available in the current build.

The lamp-lit banner and room artwork frame one column of readable text. The preview uses Georgia for headings and Arial for body text. The palette combines room `#07120F`, felt `#10251F`, brass `#D3AC59`, ivory `#F2E7CD` and muted text `#C4CDBF`. Keep the cover, banner, background and AI artwork disclosure when updating copy.

## Reference research — 2026-09-08

These are high-engagement references, selected from itch.io’s [top-rated card-game list](https://itch.io/games/top-rated/tag-card-game). Public view/download totals were not available; ratings are an engagement proxy, not download counts or proof that page design caused success.

| Reference | Public evidence at lookup | What to borrow |
| --- | --- | --- |
| [Dungeons & Degenerate Gamblers](https://purplemosscollectors.itch.io/dndg) | 1,201 ratings on the product page | Lead with the distinctive card-play hook and immediately explain what version the visitor can play. |
| [Die in the Dungeon CLASSIC](https://alarts.itch.io/die-in-the-dungeon) | 2,706 ratings on the category listing | Describe the central interaction in one sentence and put playable/gameplay content before development detail. |
| [High Stakes](https://krystman.itch.io/high-stakes) | 507 ratings on the category listing | Give a familiar card mechanic a clear thematic identity. |

Reference descriptions and public engagement were inspected through web retrieval. Native browser attempts to inspect their visual layouts were interrupted by loading/connection problems; do not treat this as a completed screenshot audit of those pages. No competitor artwork or text was copied.

The implementation also follows itch.io’s [page design guidance](https://itch.io/docs/creators/design): match the game’s theme, use a banner/background, keep gameplay images visible, and explain controls and requirements.

## Assets

The current description shows four game captures in this order.

| Screenshot | Feature and source |
| --- | --- |
| [Best five](../media/v1.4.0/best-five.png) | [Three-hand tutorial](../media/v1.4.0/README.md) hosted on the itch.io image CDN. |
| [Live coach](../media/v1.3.0/live-coach.png) | Practice hints from the [v1.3.0 captures](../media/v1.3.0/README.md). |
| [Replay](../media/v1.3.0/replay-analysis.png) | Review of a completed hand. |
| [Player radar](../media/v1.3.0/player-radar.png) | Six-axis player profile. |

The three v1.3.0 URLs reuse the immutable GitHub commit used in that release’s devlog. Keep the absolute URLs in the store editor and local paths in the preview.

### Original artwork and earlier screenshots

Shared artwork is in `../media/`; the v1.0.0 gameplay screenshots are in `../media/v1.0.0/`. See the [media index](../media/README.md) for version-specific devlog covers. Screenshots were captured on 2026-09-08 from commit `c452b68e2ee0b90ff7062de099d082f5aeea43dd`, the refreshed `origin/main` checkout used for this change. They show actual game rendering at 1280 × 720, without retouching or translated UI.

| File | Source / use |
| --- | --- |
| `pokergame-banner.png` | AI-generated English title artwork, using the existing menu background and title logo as visual references; use for the itch.io banner and README header. |
| `pokergame-cover.png` | AI-generated compact catalog composition based on the banner; use for the itch.io cover. |
| `poker-room-background.png` | Unmodified copy of `assets/art/generated/misc/menu-background.png`; use as the page background. |
| `v1.0.0/river-decision.png` | UI probe: `1280x720_05_human4_river.png`; primary gameplay image. |
| `v1.0.0/action-log.png` | UI probe: `1280x720_03b_log_drawer.png`; current-hand action history. Replaces the near-duplicate river capture formerly named `raise-the-stakes.png`. |
| `v1.0.0/showdown.png` | UI probe: `1280x720_09_result.png`; cards revealed and pot awarded. |
| `v1.0.0/choose-your-table.png` | UI probe: `1280x720_01_menu.png`; opponents and difficulty. |

Reproduce fresh captures with the pinned engine:

```sh
GODOT_BIN="$(python3 tools/bootstrap_godot.py)"
"$GODOT_BIN" --headless --path . --import
"$GODOT_BIN" --path . -s tests/ui_playthrough_probe.gd
```

The probe writes to `/tmp/poker_audit/`; inspect timestamps before choosing captures because old files may remain. Do not use forced win/bust fixture images as ordinary gameplay marketing screenshots. The media directory has `.gdignore`, and release presets already exclude `docs/*`.

## Published fields and checks

| Field | Value |
| --- | --- |
| [itch.io editor](https://itch.io/game/edit/4983610) | PokerGame |
| Short description | Free Texas Hold’em. Learn in three hands, face 1–5 AI opponents and review your play. Browser or offline. |
| Description and download instructions | [Description](description.html) and [instructions](install.html) |
| Gameplay video | [60-second trailer](https://www.youtube.com/watch?v=enfJ4t1vgJE) in both the video field and opening copy |
| GitHub website | [Play or download on itch.io](https://jerryszz02.itch.io/poker-game) |
| GitHub description | Free single-player Texas Hold’em in a pixel-art poker room. Learn in three hands, play against 1–5 AI opponents and review every decision. Play in your browser or offline on Windows and macOS. English / 简体中文. |
| GitHub topics | `card-game`, `gdscript`, `godot`, `godot4`, `hand-history`, `offline-game`, `pixel-art`, `poker`, `singleplayer`, `texas-holdem` |

Use Card Game as the genre and list English and Simplified Chinese. Suggested relevant tags include `poker`, `singleplayer`, `pixel-art`, `strategy` and `2d`.

The public page showed the three-hand tutorial, all four inline images and the trailer link. The single-column theme can hide the video sidebar, so keep the visible link. The local preview supports the `#download` jump. The store filters that fragment, so use itch.io’s own download controls on the live page. The existing price, game files, visibility and devlog were left in place. The [publication log](../promo-review/README.md) lists all four videos.

## Local preview

[preview.html](preview.html) reproduces the description with local media and a sample download section. The real game frame, download controls and metadata come from itch.io. Keep the description and the preview body in sync when changing the copy.

Open `preview.html` directly, or serve the repository:

```sh
python3 -m http.server 8765 --bind 127.0.0.1
```

Then visit http://127.0.0.1:8765/docs/storefront/preview.html.
