# pbz_combat_unlocked v1.0.0

A weapon / Phantom Edge expansion mod for **Phantom Blade Zero** (PC Steam, version 1.0.3): **4 main weapons + 4 Phantom Edges (secondary weapons) in an 8-slot system, no-cooldown seamless switching, dodge-cancelled weapon switching, and combo carry across weapon switches.**

## Features

- **8-slot loadout** — 4 main weapons + 4 Phantom Edges, freely assignable.
- **No-cooldown seamless switching** — both main weapons and Phantom Edges switch instantly by default without breaking your combo. The legacy switch-energy / cooldown pacing can be re-enabled in the config.
- **Native key cycling** — no hard-coded keys. The mod reads the switch-weapon / switch-Phantom-Edge bindings from the game's Controls menu and cycles slots in order 1→2→3→4→1 (mouse side buttons, keyboard and gamepad are supported).
- **Dodge-cancelled switching** — pressing dodge (gamepad R1 / keyboard Shift) during a weapon or Phantom Edge switch animation cancels the animation and performs a real dodge, consistently for every weapon.
- **Combo carry (Flow-style extension)** — after a switch is dodge-cancelled or completes normally, the next attack with the new weapon inherits the previous combo input sequence (A / AA / AB / AAB / ABB / B / BB / BBB…, including mixed strings). If the new weapon lacks that branch, the mod falls back to the same-length/same-ending or the longest same-ending branch.
- **Dual-ring HUD** — large diamond layouts for both rings, white-sweep cooldown rings, red flash when a switch is rejected, repositioned dark-source vortex / pure-kill-intent counter, and hidden native Q hints.
- **Enhanced equipment screen** — 4+4 card slots, two-click mouse interaction, native pickers, corrected "equipped" markers, and Phantom Edge card art using the game's native card textures (native `whiteF` `T_Icon_ShaqiWeapon_*` family) with instant refresh.
- **Safe** — pure UE4SS Lua; no game files are modified; persistent state is written only to the mod's own `Scripts` folder.

## Relationship with PhantomArsenal / TwinQuadArsenal

This mod is an **improved, consolidated version of PhantomArsenal and TwinQuadArsenal**:

- The 8-slot concept, switch-energy pacing, dual-ring HUD, native-key cycling and equipment-screen mouse handling come from the continuous PhantomArsenal / TwinQuadArsenal lineage.
- On top of that, this release reworked/fixed: the translucent purple HUD ghost, the rotating/misaligned pure-kill-intent number, Phantom Edge card-art texture-family issues (skewed / small / wrong weapon), the "icon briefly enlarges" switch stutter, menu-open lag, Flow-style combo carry (A/B/mixed strings), and the dodge fallback for weapon switching.
- The project has been renamed to `pbz_combat_unlocked` and continues as the maintenance line of that series.

**GitHub repository:** https://github.com/po1ytope/pbz_combat_unlocked

## Core systems

### Switch-energy system (disabled by default since v1.3.3)
- By default the switch cooldown and the switch-energy gate are **off** (`WeaponSwitchCooldownEnabled = false`, `WeaponSwitchEnergy = false`), so weapons can be switched at any time. Set both to `true` to restore the original v1.0 pacing.
- Two energy pips. Each main-weapon switch consumes one pip; a switch is silently ignored while no pip is available.
- Asymmetric recharge: pip 1 (0→1) recharges in 8 s (slow penalty tier), pip 2 (1→2) in 4 s (fast sustain tier).
- Steady-state rhythm is about one switch per 4 s (close to the native 4.5 s); after a burst the third switch waits about 8 s (slightly more forgiving than the native 9.5 s fast switch-back penalty).
- Continuous-pool accounting: partial recharge progress is preserved when switching again; dropping below one pip puts recharge back into the slow tier.
- Keeps the native 0.98 s built-in switch cooldown (prevents rapid double-press glitches) and clamps switch-back penalty leakage.
- F6 toggles between energy pacing and native pacing in-game, with an on-screen notification; native mode keeps the native pairing cooldowns.

### Weapon system (native-key cycling)
- Direct-bind hotkeys 1/2/3/4 (main) and 5/6/7/8 (Phantom Edge) are removed; the mod uses the native switch keys from the game's Controls menu.
- The native switch-weapon key cycles slots clockwise (1 → 2 → 3 → 4 → 1), one step per press.
- The native switch-Phantom-Edge key does the same across the four Phantom Edge slots.
- Keys are not hard-coded: the mod reads the player's bound keys from `Saved/EnhancedInputUserSettings.sav` (falling back to scanning the Enhanced Input mappings and finally to keyboard 1/2 / D-pad left-right). Mouse side buttons, keyboard and gamepad are supported; the log prints the detected keys.
- To avoid fighting the native "swap two weapons" logic, the mod removes only those two actions' key mappings from the mapping contexts in memory (no files are written, no game files are modified) and then dispatches the cycling itself.
- Main weapons can be switched freely; no cooldown/energy limits by default, configurable back to the legacy synchronized cooldown + energy pips.
- Switch animations can be dodge-cancelled (gamepad R1 / keyboard Shift); disable with `DodgeCancelsSwitch = false`.
- Phantom Edge (secondary) switching has no cooldown at all.
- Re-equipping a Phantom Edge correctly repaints its HUD slot icon.

### HUD and equipment screen
- Main and Phantom Edge dual ring diamond layouts with rigid slot padding that does not drift; the whole HUD canvas was moved up (HUD_SHIFT_Y 171→40) so the rings, dark-source vortex/count and pure-kill-intent are not clipped by the bottom edge.
- Cooldown rings and energy pips share the "white bar sweep" visual: the ring disappearing means the slot is ready.
- A rejected switch flashes the target slot red for 0.4 s.
- Dark-source vortex and count, pure-kill-intent icon and number are repositioned/aligned; native Q hints are hidden.
- Fixed equipment screen / HUD icons showing stale weapons: state is written to the mod's own `Scripts` folder (nothing is written into the game directory), and even a failed disk write takes effect in memory immediately, so equipment slots, both rings and the current-slot highlight refresh at once.
- Phantom Edge four-slot diamond layout with card rendering and native-style level badges.
- **Phantom Edge card art** uses the game's native card textures — the native `whiteF` getters return `T_Icon_ShaqiWeapon_<art>` in `/Game/PBZContent/UI/Hud/Art/Temp_Render/`. Textures/paths are resolved before the menu opens; the resolved asset path is cached (never a long-lived UObject pointer), so the first menu open already shows the correct card art and slots never display another weapon's icon.
- Phantom Edge menu supports the mouse: click a Phantom Edge slot once to select it, click the same slot again to open the native picker; inside the picker click a card to select it and click the selected card again to confirm (Space still works).
- Phantom Edge icons refresh immediately after an assignment change.
- The native picker's "equipped/selected" marker is shown only on the weapon assigned to the slot being edited (no longer on both physically paired natives).

### Combo carry (Flow-style)
- Switching a weapon and dodge-cancelling the animation (or completing the switch normally) opens a short carry window. The next attack with the new weapon is replaced by the ability matching "previous input sequence + this input" when available.
- The game's attack ability names encode the combo input sequence, so the mod can track it without touching hard-coded combo counters.
- Fallback order when the new weapon lacks the exact branch: same length + same ending → longest same ending; then the first attack is replayed so no input is lost.
- Log prefix `CARRY snapshot / armed / apply / fallback / expired`; disable with `ComboCarry = false`.

## Requirements

- Phantom Blade Zero (PC Steam) **1.0.3** (build 26367565). Major game updates may change the native UI and require a mod update.
- The repository already bundles UE4SS 1195 (KintaroModding build); see Download & Installation below.

## Download & Installation

### Option A: Download ZIP (recommended)
1. Open the GitHub repository page and click **Code → Download ZIP** (or grab a release archive).
2. **Close the game completely.**
3. Copy the **`dwmapi.dll`** and **`ue4ss`** folder from the archive into:
   `...\Steam\steamapps\common\PBZ\platform\steam\` (next to `PBZ.exe`).
   - If you already have UE4SS installed: keep your existing `ue4ss\Mods` contents and just add `ue4ss\Mods\pbz_combat_unlocked` (you can skip `dwmapi.dll` / `UE4SS.dll` if the versions match).
4. Make sure `...\platform\steam\ue4ss\Mods\pbz_combat_unlocked\enabled.txt` exists (content doesn't matter; UE4SS only checks that the file exists).
5. Launch the game through Steam and load a save. The mod is loaded when `...\platform\steam\ue4ss\UE4SS.log` contains `[pbz_combat_unlocked] v1.0.0 loaded.`

### Option B: git clone
```bash
git clone https://github.com/po1ytope/pbz_combat_unlocked.git
```
Then copy `dwmapi.dll` + `ue4ss\` into `PBZ\platform\steam\` the same way.

## Repository contents

| Path | Description |
|---|---|
| `dwmapi.dll` + `ue4ss\` | **UE4SS 1195 runtime** (KintaroModding build; MIT, see `ue4ss/LICENSE`) used to load the Lua mod |
| `ue4ss\Mods\pbz_combat_unlocked\` | The mod itself (12 Lua scripts + `enabled.txt` + this README) |
| `ue4ss\Mods\mods.txt`, `mods.json` | UE4SS load configuration with this mod added |

The mod is pure UE4SS Lua: it does not modify any game files, and persistent slot configuration is written only to the mod's own `Scripts` folder.

## Uninstalling

- Remove the mod only: delete `...\platform\steam\ue4ss\Mods\pbz_combat_unlocked`.
- Remove UE4SS too: delete `...\platform\steam\ue4ss` and `dwmapi.dll` (if you installed UE4SS for this mod).

## Controls

| Input | Action |
|---|---|
| Switch-weapon key bound in the game's Controls menu | Cycle main weapons 1→2→3→4→1 (one energy pip per switch if energy mode is enabled) |
| Switch-Phantom-Edge key bound in the game's Controls menu | Cycle Phantom Edge slots 1→2→3→4→1 (no cooldown) |
| F6 | Toggle switch-energy pacing / native pacing (in-game, with on-screen notice) |
| F7 | Print a diagnostic report to `UE4SS.log` (slots, detected cycle keys) |

- The old direct-bind keys 1/2/3/4 and 5/6/7/8 are removed. Keyboard 1/2 + D-pad left/right are only used as a fallback cycle key when no custom binding can be detected.
- Key source: the current key profile's switch-action bindings in `ProjectPBZ/Saved/EnhancedInputUserSettings.sav` are read first, then the Enhanced Input mapping contexts are scanned. The log prints `Player profile switch mapping: <action> -> <key>` and `Cycle keys (main-weapon/Phantom Edge): ...`.
- After rebinding in-game, returning to combat re-reads the profile and updates the cycle keys. If the game is writing the save at that moment, the old keys may be used temporarily; re-open the menu or restart the game. F7 prints the current cycle keys.
- To force extra keys, edit `NativeSwitchKeys = { Main = {...}, Secondary = {...} }` in `Scripts/config.lua` (Unreal key names, e.g. `ThumbMouseButton`).
- The Phantom Edge skill key (default F, action `IA_ShadowArm`) is never touched: only actions whose names contain switch/change are handled.
- Analog-axis switch bindings (e.g. mouse wheel) are removed from the mapping context and logged (`Native switch mapping dropped`); axis/combo bindings in the key profile cannot be polled and are ignored with a log line. Rebind them to a keyboard/gamepad key or add a key via `NativeSwitchKeys`.
- Do not hot-reload or disable the mod while playing: the native switch mappings are removed in memory, so a hot reload stops polling them until the game is restarted.

## Logs & troubleshooting

After launch / entering combat, `platform\steam\ue4ss\UE4SS.log` should contain:

- `[pbz_combat_unlocked] v1.0.0 loaded.`
- `State directory: <mod Scripts path>`
- `Player profile switch mapping: IA_SwitchWeapon -> <your key>` (same for Phantom Edge)
- `Cycle keys (main-weapon): ...` / `Cycle keys (Phantom Edge): ...`
- `Native switch mapping reserved: IA_ChangeWeapon/IA_ChangeShachiWeapon -> ...` (should not list IA_ShadowArm / IA_Guard / IA_HeavyAttack)

Diagnostics worth reporting:

- `WARNING: unexpected main-weapon switch ...` — native switch input still fires alongside the mod (one press cycles two slots). Please report the log line.
- `Player key profile: save not readable at ...` / `no switch mappings in save` — your in-game binding could not be read (keyboard 1/2 fallback is used).
- `Dark-source effect widgets moved with vortex: ...` / `Dark-source overlay candidate: ...` — dark-source consumption VFX recognition status.
- `ShaChi prewarm <weapon>: card=<texture|pending> kind=<...> hud=<HUD path>` — Phantom Edge card-art preload result (`kind=render/whiteF` means a native card texture was found).
- `ShaChi native icons <weapon>: renderF=... ; whiteF=... ; iconF=...` — raw returns of the native icon getters (card-art source diagnostics).
- `ShaChi harvest native/picker <weapon>: <texture>` — card texture harvested directly from native widgets.
- `ShaChi settle sources: 1=whiteF,2=renderF,...` — which texture family each slot ended up using after the menu-open animation (`hud` means the 45-degree HUD icon is still in use).
- `ShaChi card icon for <weapon>: <texture>` / `ShaChi card folder: <folder>` — resolved card texture and its asset folder.
- `ShaChi card slot N = <weapon> painted via overlay/inner/FAILED` — Phantom Edge card paint path (should be `overlay`; `FAILED` means no usable texture).
- `Phantom Edge switch HUD: X.X ms` — time spent hiding leftover native HUD widgets during a Phantom Edge switch (printed only above 8 ms).
- `ShaChi slot icon slow: <weapon> X ms` — a single slot took over 25 ms to resolve.
- `ShaChi find tables <weapon>: hud=...` / `ShaChi helper: <function>` — native find-table/backpack helper diagnostics.
- `picker equipped marker not found` / `picker equipped marker widget: ...` — equipped-marker recognition in the native picker.
- `ShaChi mouse confirmed slot N: <weapon>` — a Phantom Edge assignment was confirmed with the mouse.
- F7 prints a slot/cycle-key diagnostic report.

## Configuration (`Scripts/config.lua`)

| Option | Default | Description |
|---|---|---|
| WeaponSwitchCooldownEnabled | false | Switch cooldown disabled by default; set `true` to restore cooldowns |
| WeaponSwitchEnergy | false | Switch-energy gate disabled by default; set `true` to restore the energy system |
| WeaponSwitchEnergyMax | 2 | Maximum energy pips |
| WeaponSwitchEnergyRecharge1 | 8 | Recharge seconds for pip 1 (penalty tier) |
| WeaponSwitchEnergyRecharge2 | 4 | Recharge seconds for pip 2 (sustain tier) |
| WeaponSwitchCooldownAll | true | When cooldowns are enabled: all main slots share one cooldown |
| Keyboard.Enabled | false | Legacy direct-bind keys; `keybinds.lua` already disables weapon_1..4 / secondary_1..4, so changing this alone has no effect |
| Medicine.Enabled | false | Medicine hotkeys; requires re-enabling medicine_top/bottom in `keybinds.lua`; native medicine keys are used by default |
| NativeSwitchKeys | {Main={},Secondary={}} | Extra cycle keys (Unreal key names); leave empty unless auto-detection fails or you want extra keys |
| AutoSwitchKeys | true | Auto-read in-game switch bindings; `false` uses only NativeSwitchKeys (keyboard 1/2 + D-pad fallback still applies when empty) |
| DodgeCancelsSwitch | true | Dodge (R1/Shift) cancels switch animations; `false` disables |
| ComboCarry | true | Next attack with the new weapon inherits the combo stage after a dodge-cancelled switch (Flow-style carry); `false` starts from the first stage |

Configuration supports hot reload: save the file and reopen the related screen to apply. HUD layout constants live at the top of `compat_hud.lua`.

## Credits

- **UE4SS** (MIT License) — the `ue4ss/` directory is the KintaroModding UE4SS 1195 build, redistributed only as the runtime environment for this mod; copyright and license in `ue4ss/LICENSE`.
- **PhantomArsenal / TwinQuadArsenal** — the 8-slot system, switch-energy pacing, dual-ring HUD, equipment screen and combo-carry features originate from the continuous iteration of that series; this release is its improved consolidation and maintenance line.
