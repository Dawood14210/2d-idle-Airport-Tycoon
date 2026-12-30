# Layover Tycoon

An idle 2D airport tycoon built in **Godot 4 (GDScript, statically typed)**.
Portrait 720×1280, Android first, playable on PC with a mouse.

Passengers go check-in → security → boarding → flight and pay fares.
Income is limited by the slowest stage (`min(check-in, security, boarding,
fleet) × fare × bonuses`), so the game is about finding the jam and fixing
it. Passengers on screen are decoration — income never depends on them.

## Run it

1. Open `project.godot` in Godot 4.8 (first open imports everything — wait for the import bar to finish before running).
2. Press **F5** (run) or **F6** (run this scene).

> Upgrading Godot versions? If the game ever reports missing data files on first run, close the editor, delete the `.godot/` folder, reopen, and let it re-import.

No plugins, no paid assets. Art comes from `res://art/` as PNGs so they can
be swapped without code changes (Stage 2).

## Folder structure

```
res://
├── project.godot            portrait 720x1280, canvas_items stretch
├── icon.svg
├── scenes/
│   └── main.tscn            Main (Node2D) -> UI (CanvasLayer) -> HUD (Control)
├── scripts/
│   ├── autoload/
│   │   ├── game_state.gd    WHAT YOU OWN: stage levels, plane counts
│   │   └── economy.gd       ALL MONEY MATH (no UI, no visuals)
│   ├── resources/           StageData, PlaneData, CityData classes
│   └── ui/
│       └── main_ui.gd       HUD widgets, refreshed by Economy signals
├── data/                    TUNE HERE — every number is a .tres Resource
│   ├── stages/              checkin / security / boarding
│   ├── planes/              propeller / regional / narrowbody / widebody
│   └── cities/              skardu (Islamabad arrives in Stage 5)
└── art/                     placeholder PNGs — swap files freely
```

## How the pieces talk

- **GameState** owns levels + plane counts and emits `levels_changed` /
  `fleet_changed`.
- **Economy** reads GameState + the `.tres` files, owns `money`, and emits
  `money_changed` (every frame) and `upgrades_changed`.
- **main_ui.gd** only listens to those signals and repaints labels/buttons.
  It never calculates income itself.

```
GameState --levels/fleet--> Economy --signals--> main_ui.gd (labels/buttons)
     ^                         |
     +------- try_upgrade -----+
```

## Economy rules (from data/*.tres)

| Stage    | pax/s at Lv1 | First upgrade |
|----------|--------------|---------------|
| Check-in | 0.5          | $15           |
| Security | 0.4          | $40           |
| Boarding | 0.6          | $60           |
| Fleet    | 0.5 (1 propeller) | buy planes (Stage 3) |

- `capacity = base_rate × level`, ×2 again at levels 25, 50, 100.
- `upgrade_cost = base_cost × 1.15 ^ (level − 1)`.
- `fare = $5 × average fare multiplier of owned planes`.
- Opening income: `min(0.5, 0.4, 0.6, 0.5) × $5 = $2/sec`.

## Build stages

- [x] **Stage 1 — Economy only:** four stages, upgrade buttons, money/income
  labels. *(current)*
- [x] **Stage 2 — Visible airport:** queues, walking passengers, one plane,
  bottleneck marker.
- [x] **Stage 3 — Idle:** planes & stands, managers, saving, offline earnings.
  Tabs.Upgrades/Fleet/Staff; tap passengers for a fare (max 5/s);
  JSON save every 15s; offline earnings 50% rate, max 2h.
- [ ] **Stage 4 — Content:** cafe, baggage belt, control tower, second
  runway, rush-hour event.
- [ ] **Stage 5 — Prestige & polish:** stars, Islamabad, sounds, Android
  export steps.
