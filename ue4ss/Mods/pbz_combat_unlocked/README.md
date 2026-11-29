# pbz_combat_unlocked v1.0.1

[English](#english) | [中文](#中文)

---

<a id="english"></a>
## English

A weapon / Phantom Edge expansion mod for **Phantom Blade Zero** (PC Steam, currently adapted to build 26936481): **4 main weapons + 4 Phantom Edges (secondary weapons) in an 8-slot system, no-cooldown seamless switching, dodge-cancelled weapon switching, and combo carry across weapon switches.**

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

- Phantom Blade Zero (PC Steam), currently adapted to **Steam build 26936481** (November 2026 update). Older builds 26266538 / 26367565 remain in the UE4SS signature map. Further game updates may change the native UI or binary and require a fresh audit; unmapped builds are refused.
- The repository already bundles UE4SS 1195 (KintaroModding build); see Download & Installation below.

## Download & Installation

### Option A: Download ZIP (recommended)
1. Open the GitHub repository page and click **Code → Download ZIP** (or grab a release archive).
2. **Close the game completely.**
3. Copy the **`dwmapi.dll`** and **`ue4ss`** folder from the archive into:
   `...\Steam\steamapps\common\PBZ\platform\steam\` (next to `PBZ.exe`).
   - If you already have UE4SS installed: keep your existing `ue4ss\Mods` contents and just add `ue4ss\Mods\pbz_combat_unlocked` (you can skip `dwmapi.dll` / `UE4SS.dll` if the versions match).
4. Make sure `...\platform\steam\ue4ss\Mods\pbz_combat_unlocked\enabled.txt` exists (content doesn't matter; UE4SS only checks that the file exists).
5. Launch the game through Steam and load a save. The mod is loaded when `...\platform\steam\ue4ss\UE4SS.log` contains `[pbz_combat_unlocked] v1.0.1 loaded.`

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

- `[pbz_combat_unlocked] v1.0.1 loaded.`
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

---

<a id="中文"></a>
## 中文

《影之刃零 Phantom Blade Zero》武器/影之武装扩展 mod：**4 把主武器 + 4 把影之武装（Phantom Edge）八槽体系，无冷却无缝切换，闪避取消切换，切换继承连招**。

## 核心功能一览

- **八槽体系**：4 把主武器 + 4 把影之武装（Phantom Edge）自由编排
- **无 CD 无缝切换**：主武器与影之武装默认都**没有切换冷却**，随时切换、连段不中断（可在配置里恢复旧版能量闸门节奏）
- **原生键循环**：不写死键位，读取游戏「控制」菜单里绑定的切换武器/切换影之武装键，按槽位 1→2→3→4→1 顺时针循环（支持鼠标侧键/键盘/手柄）
- **闪避取消切换**：切换武器/影之武装的动画期间按闪避（手柄 R1 / 键盘 Shift）立即取消动画并触发闪避，所有武器一致
- **切换继承连招（行云流水扩展）**：切武器动画被闪避取消或切换正常完成后，新武器下一击继承上一把武器的连招输入序列（A / AA / AB / AAB / ABB / B / BB / BBB…，混合连招同样支持）；新武器缺少该分支时自动按“同长度同结尾 → 最长同结尾”回退
- **双环 HUD**：主/副武器双环大菱形布局、冷却环「白条扫开」、被拒闪红、暗源漩涡/精纯杀气重定位、Q 键提示隐藏
- **装备界面增强**：4+4 卡槽、鼠标两击操作、原生选择器、已装备标记修正、影之武装卡面使用游戏原生卡面纹理（whiteF `T_Icon_ShaqiWeapon_*`）即时刷新
- **安全**：纯 UE4SS Lua 脚本，不修改任何游戏本体文件；状态只写 mod 自己的 `Scripts` 目录

## 与 PhantomArsenal / TwinQuadArsenal 的关系

本 mod 是 **PhantomArsenal 与 TwinQuadArsenal 的改良整合版**：

- 八槽体系、易武能量节奏、双环 HUD、原生键循环与装备界面鼠标操作等基础来自 PhantomArsenal / TwinQuadArsenal 系列的持续迭代；
- 本版在两者基础上重构/修复了：HUD 半透明紫色虚影、精纯杀气数字旋转错位、影之武装切换卡面纹理族错误（歪/小/串图）、切换图标放大卡顿、菜单打开卡顿、行云流水连招继承（A/B/混合连招）、切武器闪避兜底等；
- 项目更名为 `pbz_combat_unlocked`，作为该系列后续维护线（功能与上一版 TwinQuadArsenal v1.3.44 完全一致，仅更名）。

**GitHub 仓库**：https://github.com/po1ytope/pbz_combat_unlocked （下载安装包 / 反馈问题）

## 核心特性

### 易武能量系统（v1.3.3 起默认关闭：随时切换）
- v1.3.3 默认 **关闭切换冷却与易武能量闸门**（config 里 `WeaponSwitchCooldownEnabled = false`、`WeaponSwitchEnergy = false`），主武器随时可切；想恢复 v1.0 的能量节奏，把这两项改回 `true` 即可
- 双格能量上限，每次主武器切换消耗 1 格，能量不足时切换被静默忽略
- **不对称回复**：第 1 格（0→1）8 秒慢速惩罚段，第 2 格（1→2）4 秒快速续航段
- 续航节奏约 4 秒一刀（贴住原生稳态 4.5s），双刀爆发后第三刀需等约 8 秒（原生极速回切惩罚 9.5s 略松）
- 连续池扣减：回复中的零头进度在再次切换时保留，跌破 1 格后续充走慢速段
- 原生 0.98s 内置切换 CD 保留（防快速连按出 bug），回切惩罚泄漏自动钳制
- 能量模式由 F6 与原生节奏实时切换对比，原生模式完整保留原生配对冷却

### 武器体系（v1.3 原生键循环）
- **废除 1/2/3/4（主武器）与 5/6/7/8（影之武装）直选快捷键**，改回使用游戏「控制」菜单里的原生切换键
- 原生切武器键：按武器槽位顺序**顺时针循环**（1 → 2 → 3 → 4 → 1）；例如当前 1 号武器，按一下切 2 号；4 号按一下回到 1 号
- 原生切影之武装键：同样按槽位顺序循环四个影之武装
- 键位不是写死的：mod 读取玩家在游戏「控制」菜单里绑定的切换键（存档 `Saved/EnhancedInputUserSettings.sav`，读不到时再扫描 Enhanced Input 映射并保底用键盘 1/2、十字键左右），鼠标侧键/键盘/手柄都可以；日志会打印实际使用的键名
- 为避免原生「两把武器互换」逻辑和 mod 的循环互相打架，mod 只在内存中移除映射上下文里这两个动作的按键映射（不写盘、不改游戏文件），再按物理按键自行派发循环切换
- 主武器四槽自由切换；v1.3.3 默认无冷却/无能量限制，随时切换（配置可恢复旧的全槽同步冷却 + 能量格）
- **切换动画可闪避取消**：切换武器/影之武装的动画期间按闪避（手柄 R1 / 键盘 Shift）会取消切换动画并立即闪避，所有武器一致（配置 `DodgeCancelsSwitch = false` 可关闭）
- 影之武装（副武器）四槽切换全程无冷却
- 影之武装卸下重装后 HUD 槽位图标正常重绘

### HUD 与装备界面（v1.3 图标与鼠标修复）
- 主副武器双环大菱形布局，槽位 Padding 刚性绑定不漂移；v1.3.4 整个 HUD 画布上移（HUD_SHIFT_Y 171→40），四环、暗源漩涡/计数与精纯杀气不再被屏幕底边裁切
- 冷却环与能量格统一「白条扫开」视觉：环消失即可切
- 能量不足或冷却中被拒时，目标槽位闪红 0.4 秒
- 暗源漩涡与数字、精纯杀气图标与数字重定位对齐，Q 键提示隐藏
- **修复装备界面与 HUD 图标一直显示旧武器**：v1.1 把状态写到不存在的 `ProjectPBZ/Saved/PhantomArsenal`，写入静默失败，导致重新装配武器后槽位图标不刷新。v1.2 将状态文件写到 mod 自己的 `Scripts` 目录（不写游戏目录），并且写盘失败时也会先在内存生效，装备界面、双环图标与当前槽位高亮都会立刻刷新
- 影之武装四槽菱形布局，卡片图渲染，等级角标原生样式
- **卡面纹理预加载（v1.3.40）**：进入游戏后（菜单还没打开时）就按 HUD 图标路径推导并 `LoadAsset` 预加载真正的卡面纹理 `T_Icon_ShaqiWeapon_*` / `T_ShaqiWeapon_*`，第一次打开装备菜单四张卡面就是正确纹理，不再先回退 HUD 图标族（歪/小）；确实拿不到时才会在开启动画结束后做一次性纹理盘点兜底
- **影之武装菜单支持鼠标**：装备界面点一次选中影之武装格，再点同一格打开原生选择器；选择器内点一次选中、再点已选中的卡片确认（空格确认仍然可用）
- **影之武装图标即时刷新**：换装确认后装备栏卡片图标立即重绘（随后 2 秒内每 0.1 秒再确认一次），不需要退出再进菜单
- **选择器已装备标记修正**：原生武器/影之武装选择器里的「已装备/已选择」标记只显示在当前编辑槽位所分配的武器上（不再显示在原生物理配对的两把武器上）

## 环境要求

- 《影之刃零》PC Steam 版，当前已适配 **Steam build 26936481**（2026-11 更新后的版本）；旧 build 26266538 / 26367565 仍保留在 UE4SS 签名映射中可继续识别。游戏再次更新后原生界面与二进制可能变化，mod 或需跟随重新审计，未列入映射的 build 会被直接拒绝
- [UE4SS 1195 for Phantom Blade Zero](https://github.com/KintaroModding/ue4ss/releases/tag/v3.0.1-1195-g1ceefac8)（KintaroModding 构建版）

## 下载与安装

### 方式 A：下载 ZIP（推荐）
1. 打开 GitHub 仓库页，点 **Code → Download ZIP**（或 Release 里的压缩包）
2. **完全关闭游戏**
3. 把压缩包里的 **`dwmapi.dll`** 和 **`ue4ss`** 文件夹放到游戏目录：
   `...\Steam\steamapps\common\PBZ\platform\steam\`（与 `PBZ.exe` 同级）
   - 之前装过 UE4SS 的话：保留你原有的 `ue4ss\Mods` 内容，只需把本仓库的 `ue4ss\Mods\pbz_combat_unlocked` 放进去即可（`dwmapi.dll` / `UE4SS.dll` 版本一致可跳过）
4. 确认 `...\platform\steam\ue4ss\Mods\pbz_combat_unlocked\enabled.txt` 存在（内容随意，UE4SS 只检查文件是否存在）
5. 通过 Steam 启动游戏并读取存档，`...\platform\steam\ue4ss\UE4SS.log` 中出现 `[pbz_combat_unlocked] v1.0.1 loaded.` 即安装成功

### 方式 B：git clone
```bash
git clone https://github.com/po1ytope/pbz_combat_unlocked.git
```
然后同样把仓库里的 `dwmapi.dll` + `ue4ss\` 复制到 `PBZ\platform\steam\`。

## 仓库内容

| 路径 | 说明 |
|---|---|
| `dwmapi.dll` + `ue4ss\` | **UE4SS 1195 运行时**（KintaroModding 构建；MIT 协议，见 `ue4ss/LICENSE`），用于加载 Lua mod |
| `ue4ss\Mods\pbz_combat_unlocked\` | 本 mod 本体（12 个 Lua 脚本 + `enabled.txt` + README） |
| `ue4ss\Mods\mods.txt` / `mods.json` | 已加入本 mod 的 UE4SS 加载配置 |

本 mod 为纯 UE4SS Lua 脚本，不修改任何游戏本体文件；槽位配置只写 mod 自己的 `Scripts` 目录。

## 卸载

- 只卸载 mod：删除 `...\platform\steam\ue4ss\Mods\pbz_combat_unlocked` 文件夹
- 连 UE4SS 一起卸载：删除 `...\platform\steam\ue4ss` 文件夹和 `dwmapi.dll`（如果 UE4SS 是你为这个 mod 装的）
## 按键

| 按键 | 功能 |
|------|------|
| 游戏「控制」菜单绑定的切换武器键 | 主武器顺序循环 1→2→3→4→1（消耗 1 格能量）；自动读取玩家改键（键鼠改键 + 手柄映射检测） |
| 游戏「控制」菜单绑定的切换影之武装键 | 影之武装顺序循环 1→2→3→4→1（无冷却）；自动读取玩家改键 |
| F6 | 能量节奏 / 原生节奏切换（对局内生效，带屏幕提示） |
| F7 | 向 UE4SS.log 输出诊断报告（含槽位、当前循环键） |

- 旧的 1/2/3/4（主武器直选）与 5/6/7/8（影之武装直选）已废除；键盘 1/2 + 手柄十字键左右只在「完全检测不到你的改键」时作为兜底循环键（例如键位方案为默认档）。
- 修改来源：优先读 `ProjectPBZ/Saved/EnhancedInputUserSettings.sav` 里当前键位方案的切换动作绑定（即游戏「控制」菜单里显示的键），再扫描 Enhanced Input 映射上下文。日志会打印 `Player profile switch mapping: <动作> -> <按键>` 和 `Cycle keys (main-weapon/Phantom Edge): ...`。
- 在游戏内改键后回到战斗会重新读取键位方案并更新循环键；若正好赶上游戏写存档/读取失败，可能暂时沿用旧键，重进一次菜单或重启游戏即可，F7 可输出当前循环键。
- 想强制追加按键：改 `Scripts/config.lua` 的 `NativeSwitchKeys = { Main = {...}, Secondary = {...} }`（Unreal 键名，如 `ThumbMouseButton`）。
- 影之武装技能键（默认 F，动作名 `IA_ShadowArm`）不会被改动：mod 只识别名字里带 switch/change 的切换动作，技能照常释放。
- 若某个切换绑定是滚轮等模拟轴：映射上下文里的该绑定会被移除并记录（`Native switch mapping dropped`）；键位方案里如果是轴/组合键则无法轮询，会被忽略并记录。请改绑成键盘键/手柄键或在 NativeSwitchKeys 里补一个键。
- 不要在使用 mod 时热重载/禁用 mod：原生切换键的映射是在内存里移除的，热重载后 mod 不再轮询它们，需重启游戏才能恢复原生切换。

## 日志与排障

启动/进战斗后 `platform\steam\ue4ss\UE4SS.log` 里应该能看到：

- `[pbz_combat_unlocked] v1.0.1 loaded.`
- `State directory: <mod Scripts 路径>`
- `Player profile switch mapping: IA_SwitchWeapon -> <你的键>`（影之武装同理）
- `Cycle keys (main-weapon): ...` / `Cycle keys (Phantom Edge): ...`（最终参与循环的键）
- `Native switch mapping reserved: IA_ChangeWeapon/IA_ChangeShachiWeapon -> ...`（不应出现 IA_ShadowArm/IA_Guard/IA_HeavyAttack）

异常提示：

- `WARNING: unexpected main-weapon switch ...`：说明游戏原生切换输入仍在同时触发（一次按键切换两格）。出现时请把日志发回，需要再加一层拦原生输入的补丁。
- `Player key profile: save not readable at ...` / `no switch mappings in save`：说明没有读到你的游戏内改键（此时会用映射上下文里的键盘 1/2 兜底）。请把该行发回。
- `Dark-source effect widgets moved with vortex: ...`：暗源消耗特效已跟随漩涡移动；若出现 `Dark-source overlay candidate: ...` 行说明该特效未被自动识别，请把这些行发回。
- `ShaChi prewarm <武器>: card=<纹理名|pending> kind=<render|card|nil> hud=<HUD 图标路径>`：卡面预加载结果；`kind=render` 表示命中原生卡面纹理（正常）。
- `ShaChi native icons <武器>: render(false)=<路径> ...`：原生取图接口（GetWeaponRenderIconFindTable / GetWeaponWhiteIconFindTable / GetWeaponIconFindTable / GetWeaponRenderIcon）的真实返回，用于确认卡面纹理来源。
- `ShaChi native icons <武器>: renderF=soft:<路径> ; whiteF=nil ; iconF=soft:...`：原生取图接口的**原始返回**（v1.3.42 起 literal 调用并逐个打印，用于确认卡面到底从哪个接口来）。
- `ShaChi harvest native/picker <武器>: <纹理名>`：从原生装备界面自带的影之武装按钮 / 原生选择器卡片上**直接拾取**到的卡面纹理名（`(texture)` 表示可用；非 texture 会标 `(not-texture)`）。
- `ShaChi settle sources: 1=render,2=card,...`：菜单开启动画结束后每槽最终使用的纹理族（`hud` = 仍是 45° HUD 图标 = 需要继续修）。
- `ShaChi inventory scan: missing=N` / `ShaChi inventory textures: ...` / `ShaChi card art learned: ...`：兜底纹理盘点（v1.3.41 起还用于确认未被 native 接口覆盖的槽位）。
- `ShaChi slot icon slow: <武器> X ms (<kind>)`：单槽解析超过 25ms 才打印，用于定位菜单卡顿。
- `ShaChi find tables <武器>: hud=... alt=...`：两套原生图标 find table 实际返回的路径。
- `ShaChi helper: <函数名>`：背包里与卡面/图标相关的原生命名（一次性，用于找原生取卡接口）。
- `ShaChi card icon for <武器>: <纹理名>` / `ShaChi card folder: <目录> (<纹理名>)`：卡面纹理解析成功及其真实目录（目录用 GetPathName→GetFullName→Outer 三级兜底记录）。
- `ShaChi inventory textures: ...` / `ShaChi card art learned: ...` / `ShaChi card art upgraded: N slot(s)`：兜底纹理盘点结果（整个会话最多 3 次、间隔 ≥4 秒）。
- `ShaChi card slot N = <武器> painted via overlay/inner/FAILED`：影之武装卡片绘制路径诊断（v1.3.40 起正常应为 overlay，FAILED 代表纹理完全拿不到）。
- `Phantom Edge switch HUD: X.X ms`：切换影之武装时隐藏原生 HUD 残留的耗时（仅 >8ms 才打印，用于定位切换卡顿）。
- `picker equipped marker not found` / `picker equipped marker widget: ...`：选择器已装备标记的识别情况，便于反馈。
- `ShaChi mouse confirmed slot N: <武器>`：鼠标确认影之武装分配成功。
- 按 F7 会输出槽位与当前循环键诊断报告。

## 配置（Scripts/config.lua）

| 配置项 | 默认值 | 说明 |
|--------|--------|------|
| WeaponSwitchCooldownEnabled | false | v1.3.3 默认关闭切换冷却；改为 true 恢复冷却 |
| WeaponSwitchEnergy | false | v1.3.3 默认关闭易武能量闸门；改为 true 恢复能量系统 |
| WeaponSwitchEnergyMax | 2 | 能量格上限 |
| WeaponSwitchEnergyRecharge1 | 8 | 第 1 格回复秒数（惩罚段） |
| WeaponSwitchEnergyRecharge2 | 4 | 第 2 格回复秒数（续航段） |
| WeaponSwitchCooldownAll | true | 冷却开启时：主武器全槽同步冷却 |
| Keyboard.Enabled | false | 旧直选键开关；v1.2 起 keybinds.lua 已把 weapon_1..4 / secondary_1..4 设为 false，单独改此项无效（需同时改 keybinds.lua，且别占用原生切换键） |
| Medicine.Enabled | false | 药品快捷键开关；同样需要在 keybinds.lua 里把 medicine_top/bottom 配回来才生效，默认走游戏原生喝药键 |
| NativeSwitchKeys | {Main={},Secondary={}} | 额外循环键（Unreal 键名）；一般留空，自动检测失败或想追加键时填写 |
| AutoSwitchKeys | true | 自动读取游戏里的切换键；设为 false 时只用 NativeSwitchKeys 里写的键（该列表为空时仍会用键盘 1/2 + 十字键兜底） |
| DodgeCancelsSwitch | true | 闪避键（R1/Shift）取消切换武器动画；false 关闭 |
| ComboCarry | true | 切武器动画被闪避取消后，新武器下一击继承连招段数（行云流水式延续）；false 保持原版从第一段开始 |

配置支持热重载，改完保存后重新打开对应界面即生效。HUD 布局常量在 compat_hud.lua 顶部。

## 致谢

- **UE4SS**（MIT License）—— 本仓库 `ue4ss/` 目录为 KintaroModding 的 UE4SS 1195 构建，仅作为运行环境随 mod 分发；版权与许可见 `ue4ss/LICENSE`。
- **PhantomArsenal / TwinQuadArsenal** —— 本 mod 的八槽体系、易武能量、双环 HUD、装备界面与连招继承等特性来自该系列的持续迭代，本作为其改良整合与后续维护线。
