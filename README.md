# WSTracker

WSTracker is a lightweight **Ashita v4** addon for **HorizonXI** that tracks Weapon Skill points for **WSNM Trial weapons (300 pts)**, **KSNM Latent weapons (500 pts)**, and **melee killing blows for Chaosbringer (100 / 200 kills)**.

Because the server does not expose WS point totals in client item extdata (`0x20`), WSTracker inspects your incoming `0x28` (Action) and `0x29` (Battle Message) packets directly using bounds-checked bit unpacking aligned with the FFXI `0x28` packet layout.

## Key Features

- **Per-Weapon Progress & Character Persistence**: Tracks points separately for each weapon ID per character via Ashita's `settings` library. Swapping weapons preserves progress without mixing counters or polluting non-trial weapons.
- **Live Main & Ranged Slot Detection**: Monitors both your **Main** slot (`0`) and **Ranged** slot (`2`) immediately upon equipping, and credits melee WSs to Main and Archery/Marksmanship WSs (IDs `192–221`) to Ranged.
- **Accurate Chaosbringer Tracking (DRK)**: Weapon Skill kills do **not** count for Chaosbringer. WSTracker correlates regular/critical melee attacks (`0x28` category `1`) with defeat messages (`0x29` message `6`), warns on non-melee kills, and supports both **Blade of Darkness (100 kills)** and **Blade of Death (200 kills)**.
- **Full WS & Skillchain Accuracy**:
  - Filters out Category 3 Job Abilities (such as THF Steal/Mug), misses, and parries.
  - Credits Guarded and Blocked WSs, HP/MP drain WSs (`187`, `225`), MP recovery WSs like Starlight/Moonlight (`224`), HP recovery/absorbed WSs (`103`, `238`), and status/no-effect WS hits (`186`, `189`, `194`, `242`, `243`).
  - Fast-path filters packets to your own character server ID before parsing.
- **HorizonXI Safeguards**:
  - **Pause in Dynamis** (enabled by default): skips WS point accumulation inside Dynamis zones (where WS points do not count). Chaosbringer melee kills continue to count normally.
  - **Skip Too Weak** (enabled by default): skips WS points on mobs you `/check`ed as *Too Weak to be worthwhile*. Chaosbringer melee kills still count on *Too Weak* mobs.
- **Movable ImGui Overlay**: Displays weapon name, mode badge, progress bar with percentage and remaining count, quick `-1` / `+1` / `Reset` buttons, and a `100` / `200` goal toggle for Chaosbringer. Automatically hides when logged out or in cutscenes/events, and supports optional auto-hide when no tracked weapon is equipped.
- **Legacy v1.0 Migration**: Automatically migrates saved progress from v1.0 settings files without breaking `display.visible`.

## Skillchain Point Math

| Action | Bonus | Total Points |
| :--- | :---: | :---: |
| Solo WS or Skillchain Opener | +0 | **1** |
| Closing Level 1 Skillchain | +1 | **2** |
| Closing Level 2 Skillchain | +2 | **3** |
| Closing Level 3 Skillchain (Light / Darkness / Radiance / Umbra) | +4 | **5** |

## Supported Weapons

### Dark Knight Quest (Melee Killing Blows)
- **Chaosbringer** (Main) — `100` kills (*Blade of Darkness*) or `200` kills (*Blade of Death*)

### WSNM Trial Weapons (300 pts)
- **Main**: Axe of Trials, Club of Trials, Dagger of Trials, Knuckles of Trials, Kodachi of Trials, Pick of Trials, Pole of Trials, Sapara of Trials, Scythe of Trials, Spear of Trials, Sword of Trials, Tachi of Trials
- **Ranged**: Bow of Trials, Gun of Trials

### KSNM Latent Weapons (500 pts)
- **Main**: Destroyers, Dissector, Gondo-Shizunori, Gravedigger, Heart Snatcher, Michishiba, Morgenstern, Rampager, Retributor, Senjuinrikio, Subduer, Thyrsusstab
- **Ranged**: Coffinmaker, Expunger

> If you want to track a weapon that isn't listed above, enable custom tracking mode with `/wspt custom on` (or `/wspt custom <target>`).

## Installation

### Option 1: GitHub Release Zip (Recommended)
1. Download `wstracker.zip` from the [latest release](https://github.com/XTayuun/wspt-tracker-horizon/releases/latest).
2. Extract the `wstracker` folder into your Ashita addons directory so the path is:
   `Ashita/addons/wstracker/wstracker.lua`
3. Load the addon in game:
   ```text
   /addon load wstracker
   ```

### Option 2: Manual File Download
1. Download [`wstracker/wstracker.lua`](wstracker/wstracker.lua).
2. Place it at `Ashita/addons/wstracker/wstracker.lua`.
3. Run `/addon load wstracker` in game.

## Commands

All commands accept either `/wspt` or `/wstracker`.

| Command | Description |
| :--- | :--- |
| `/wspt help` | Print command list in chat. |
| `/wspt show` / `hide` / `toggle` | Show, hide, or toggle the overlay window. |
| `/wspt autohide` | Toggle auto-hiding the overlay when no tracked weapon is equipped. |
| `/wspt reset` | Reset the active weapon (or custom) counter to `0`. |
| `/wspt set <n>` | Set the active progress counter to `<n>` (`>= 0`). |
| `/wspt add <n>` | Add or subtract a signed integer `<n>` from active progress. |
| `/wspt target <n>` | Set the active target goal to `<n>` (`>= 1`). |
| `/wspt custom [on\|off\|<target>]` | Enable, disable, or configure custom tracking mode. |
| `/wspt drk [100\|200]` | Set or toggle the Chaosbringer goal (`100` = *Blade of Darkness*, `200` = *Blade of Death*). |
| `/wspt dynamis` | Toggle pausing WS points in Dynamis zones (default: ON). |
| `/wspt tooweak` | Toggle skipping WS points on mobs `/check`ed as *Too Weak* (default: ON). |
| `/wspt verbose` | Toggle per-hit chat messages (default: ON). |
| `/wspt list` | List saved progress for all tracked weapons. |

## License

MIT License — see [LICENSE](LICENSE).
