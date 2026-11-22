# pbz_combat_unlocked v1.3.45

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

- 《影之刃零》PC Steam 版 **1.0.3**（build 26367565）。游戏大版本更新后原生界面可能变化，mod 或需跟随更新
- [UE4SS 1195 for Phantom Blade Zero](https://github.com/KintaroModding/ue4ss/releases/tag/v3.0.1-1195-g1ceefac8)（KintaroModding 构建版）

## 安装

1. 关闭游戏
2. 安装 UE4SS：解压 UE4SS 包，将 `dwmapi.dll` 和 `ue4ss\` 文件夹放入游戏目录 `PBZ\platform\steam\` 下（与 PBZ.exe 同级）
3. 将 `pbz_combat_unlocked` 文件夹放入 `PBZ\platform\steam\ue4ss\Mods\` 目录
4. 确认 `pbz_combat_unlocked\enabled.txt` 文件存在（内容随意，UE4SS 只检查文件是否存在）
5. 通过 Steam 启动游戏并读取存档，`platform\steam\ue4ss\UE4SS.log` 中出现 `[pbz_combat_unlocked] v1.3.45 loaded.` 即成功

本 mod 为纯 UE4SS Lua 脚本，不修改任何游戏本体文件。卸载时删除 `Mods\pbz_combat_unlocked` 文件夹即可。
会持久化的槽位分配写在 mod 自己的 `Scripts` 目录内：`loadout.ini`（主武器）、`secondary-loadout.ini`（影之武装）；`state.json` 只是运行时调试快照，可随时删除。游戏安装目录不会被写入。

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

- `[pbz_combat_unlocked] v1.3.45 loaded.`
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

## 版本历史

- **v1.3.45（2026-11-22）**：项目更名为 **pbz_combat_unlocked**（原 TwinQuadArsenal）。mod 文件夹、日志前缀（`[pbz_combat_unlocked]`）、README、安装/排障文档与备份命名全部同步；功能与 v1.3.44 完全一致（更名不影响行为）。README 新增核心功能一览与“基于 PhantomArsenal / TwinQuadArsenal 改良版”说明。
- **v1.3.44（2026-11-22）**：修“部分影之武装选中后显示成别的武器图标”。v1.3.43 日志抓到实锤：`ShaChi icon texture YouLongTou: Icon_Hud_Weapon_ShengMuXieShan (whiteF)`、`ShaChi icon texture KuYeSiZhuChuan: Icon_Hud_ShaqiWeapon_YouLongTou (whiteF)`——缓存里保存的 **UObject 指针被 GC 回收后地址被另一张纹理复用**，`valid()` 依然为真，于是画出了别人的图标。本版：① 卡面缓存从“存 UObject”改为**存 asset path**，每次绘制前用 `StaticFindObject/LoadAsset` 按路径重新取纹理（路径是稳定标识）；② 原生 getter 解析到的路径、路径探测、选择器/原生控件拾取、一次性盘点全部统一写入 path 缓存（`shachi_icon_paths`），UObject 仅作同帧/兜底；③ settle 时对探测失败项清空重试，不再缓存 false 的 UObject。
- **v1.3.43（2026-11-22）**：修影之武装卡面“变小”。v1.3.42 日志（literal 调用后原生 getter 全部可用）拿到两套纹理的真实路径：**`whiteF` = `/Game/PBZContent/UI/Hud/Art/Temp_Render/T_Icon_ShaqiWeapon_<art>`（完整卡面图，24 把武器全有）**；`renderF` = 同目录 `T_ShaqiWeapon_<art>`（3D 渲染缩略图，四周大量透明边距 → 放进卡面就显得小）。v1.3.42 优先用了 renderF 所以图标变小。本版：① 卡面优先级改为 `whiteF(T_Icon_*) → renderF(T_*) → whiteT → renderT`，即首选完整卡面图；② 修 `GetWeaponRenderIcon`/`GetWeaponIcon` 探针参数个数（该 UFunction 需要 2 个参数，之前传 1 个导致日志里大量 stack trace）；③ 探针错误信息只保留首行（不再刷屏）。切影之武装“放大一下”的问题 v1.3.42 已修，本版保持。
- **v1.3.42（2026-11-22）**：修“切换影之武装后图标放大一下”（用户视频确认的卡顿感）+ 卡面改为直接拾取原生卡面纹理。① v1.3.41 日志确认：所有武器的原生取图接口在预加载时返回空（`ShaChi native icons <武器>: no getter returned a value`），且 `update_buttons` 每帧其实没有被调用（`ShaChi settle sources`/`ShaChi inventory textures` 从未打印），所以 v1.3.40/41 的 settle 盘点和选择器盘点都没跑。② **切换图标放大**：定位到 HUD 影之武装目标菱形的切换特效把 scale 从 1.44 弹回 1.12、选中态又是 1.12（其余 0.95）——现在完全不再改 scale（白闪/透明度保留），切换时图标不再变大。③ **卡面**：新增“拾取原生正在显示的纹理”方案——打开原生影之武装选择器时，按每帧 4 张的预算遍历选择器卡片，读卡片 Image 的 Brush.ResourceObject（`find_inner_icon` + `brush_texture`），得到游戏自己加载的卡面纹理并缓存；装备界面自带的两个原生影之武装按钮同样拾取。④ 原生 getter 改为 literal 调用并打印原始返回（`renderF/whiteF/iconF/renderObj/iconObj`），下一轮日志可确认哪个接口可用。⑤ settle/盘点/拾取维护移到 `adapter:update_equipment` 每帧执行（不再依赖 update_buttons），新增 `ShaChi harvest ...`/`ShaChi picker harvest: N cards scanned` 日志。
- **v1.3.41（2026-11-22）**：卡面纹理改为调用原生取图接口 + 修开菜单卡顿。实机日志（v1.3.40）确认：① 所有武器 `ShaChi prewarm card=pending`，说明按路径 LoadAsset 猜 `T_Icon_ShaqiWeapon_*`/`T_ShaqiWeapon_*` 在本 build 全部失败；② 菜单开一次要 ~2.3 秒（每槽 ~0.57 秒），就是每槽 20 次失败 LoadAsset 探测（每次 ~28ms）造成的；③ v1.3.40 的 `ShaChi helper:` 列出了原生取图接口：`GetWeaponRenderIconFindTable`、`GetWeaponWhiteIconFindTable`、`GetWeaponIconFindTable`、`GetWeaponRenderIcon`。本版：① 新增**原生卡面纹理解析**：优先调用上述接口（`(FName(id), false)` 再 `true`，最后 `GetWeaponRenderIcon` 直接对象），拿到 soft 路径后 LoadAsset，成功即缓存（`kind=render/white`），不再依赖猜路径；② 路径探测降级为**每个武器每会话最多 2 次 LoadAsset**（只在预加载阶段，不在菜单打开时执行）；③ 菜单打开时只做缓存查表 + HUD 兜底，不再有 20 次失败 LoadAsset，开菜单应恢复瞬时；④ 新增 `ShaChi native icons`、`ShaChi settle sources`、`ShaChi slot icon slow` 诊断；⑤ 一次性纹理盘点修到 update_buttons 外层（v1.3.40 时怀疑没跑），并记录 missing 数。
- **v1.3.40（2026-11-22）**：修复 v1.3.39 卡面回归 + 卡面纹理首开正确 + 切换图标卡顿优化。① **v1.3.39 四槽卡面全部不显示（painted via FAILED）的根因**：v1.3.39 新增的 `soft_asset_path` 对 `GetWeaponIconFindTable` 的返回值直接调用 `:IsValid()`，该返回值在本 build 不是普通 UObject，调用直接抛错被外层 pcall 静默吞掉 → 每个槽位在写任何诊断日志之前就失败。本版所有 find-table 取值都不再对它调 `valid()`，只用 pcall 包裹已验证的 `GetObjectID()` / `GetPathName()` 访问器。② 卡面纹理改为**确定性预加载**：游戏内（菜单还没打开时）按 HUD 图标路径里的 art 后缀，用 `LoadAsset` 依次尝试 `T_Icon_ShaqiWeapon_<art>` / `T_ShaqiWeapon_<art>`（HUD 同目录 + 少量兄弟目录），成功即缓存；第一次打开菜单直接画卡面，不再首开回退 HUD 图标族（歪/小）。③ 删除 v1.3.37/38 的 0.5 秒 ×24 次重试与每次重试的 `FindAllOf("Texture2D")` 全局扫描（切换/换装卡顿来源）；仅当开启动画结束后仍有槽位是 HUD 图标时，做最多 3 次、间隔 ≥4 秒的一次性纹理盘点，按 art 后缀匹配已加载的 `T_*ShaqiWeapon_*` 卡面并缓存重绘（日志 `ShaChi card art learned` / `ShaChi card art upgraded`）；打开原生影之武装选择器时（选择器会给全部已拥有影之武装建卡、加载卡面纹理）也会补做一次盘点，把 4 张卡面一次学全。④ 卡面目录记录改为 `GetPathName` → `GetFullName` → `Outer+Name` 三级兜底（v1.3.38 的 `ShaChi card folder` 从未打印，就是因为 GetPathName 抛错被 pcall 吞掉）。⑤ 影之武装切换卡顿：隐藏原生 HUD 残留改为首次全量扫描后**缓存控件引用**，切换时只对缓存控件 `SetVisibility` / `SetRenderOpacity`，不再每次遍历两棵 HUD 树 + `FindAllOf("W_WeaponUI_C")`；周期巡检每 3 次（约 4.5s）才做一次全量扫描；HUD 图标 find-table 结果加缓存。新增切换耗时日志 `Phantom Edge switch HUD: X ms`（>8ms 才打印）。安全：没有新增深层反射/周期全局扫描，v1.3.34 之后确认过的防崩处理全部保留。
- **v1.3.39（2026-11-22）**：卡面纹理来源继续深挖。实机日志（v1.3.38）确认：HUD 图标都在 `/Game/PBZContent/UI/Hud/Art/Icon_Hud_ShaqiWeapon_*`，部分武器的卡面纹理同目录可 `LoadAsset` 找到（YouLongTou/Hook），另一部分要等原生菜单加载后才被 `FindAllOf` 搜到 → 造成"第一次打开用 HUD 图标（歪）、第二次打开用卡面（变小/大小不一）"。本版：① 同时探测 `GetWeaponIconFindTable(id, false/true)` 两套 find table（日志 `ShaChi find tables ...`），若第二套直接指向卡面纹理则优先使用；② 一次性打印背包里与 Shaqi/Icon/Card/TableData 相关的函数名（日志 `ShaChi helper: ...`），用于找到原生卡图接口；③ 卡面目录记录更鲁棒（`GetPathName` 失败时用 Outer+Name 兜底，日志 `ShaChi card folder: ...`）；④ 由 HUD 目录推导更多兄弟目录（`/Hud/Art/`→`/Equipment/Art/`、`/Weapon/Art/`、`/WeaponCard/` 等）。切影之武装的顺滑更新不变。
- **v1.3.38（2026-11-22）**：继续修影之武装卡面（ZhuoBiDun / ShachiHook 仍回退到 HUD 图标族 = 歪/小）。本版：① 记录每次成功加载的卡面纹理目录（日志 `ShaChi card icon for ...: <纹理名>` + `ShaChi card folder: <目录>`），后续槽位优先用同一目录 `LoadAsset` 直接加载；② 由 HUD 图标路径推导兄弟目录猜测（`/Card/`、`/HUD/`→`/`、父目录下 Card/Cards/Icon/Texture 等）；③ 每个 id 首次打印 `ShaChi hud path <武器>: <路径>` 便于定位真实目录结构；④ 命中 HUD 图标族后仍每 0.5 秒重试，直到换成真正的卡面纹理（`ShaChi card art upgraded`）。切影之武装的顺滑更新不变。
- **v1.3.37（2026-11-22）**：修复影之武装卡面"第一张歪、第二张变小/朝向不一致"。实机日志确认：部分槽位（TieGongZhuQuanTao / ZhuoBiDun）在首次绘制时**卡面纹理尚未随原生菜单加载**，于是回退到 HUD 图标族（`Icon_Hud_ShaqiWeapon_*`，为 45° 菱形 HUD 设计，放到方形卡面会歪/小）；角度链全部为 0，说明旋转不是父级动画。本版：① 解析卡面纹理时新增"同目录改名"直接路径（把 `Icon_Hud_ShaqiWeapon_X` 改成 `T_Icon_ShaqiWeapon_X`/`T_ShaqiWeapon_X` 后用 LoadAsset 主动加载），不再完全依赖原生菜单加载时序；② 命中 HUD 图标族时，菜单打开期间每 0.5 秒重试一次（最多 24 次）直到换成真正的卡面纹理，成功时打印 `ShaChi card art upgraded: slot N = <武器>`；③ 保留 1.3.36 的角度补偿与轻量复检。切影之武装的顺滑更新不变。
- **v1.3.36（2026-11-22）**：① 修复 v1.3.35 卡面仍空白：恢复 v1.3.33 的卡面纹理路径（HUD find-table 资源不是可用的 UTexture2D brush 源），取消"取不到纹理就隐藏覆盖层"的处理；② 新增**父级角度反向补偿**：装备面板开启动画会旋转原生父容器，覆盖层每 0.1 秒（开菜单/切换后 1.2 秒窗口）以及之后每 1 秒按父链角度和取反校正，保证卡面保持正立；③ 首次绘制恢复即时（不再延迟 0.25 秒）；④ 菜单动画结束 1.6 秒后一次性打印四槽的 `ShaChi card transform slot` 角度链，并打印 `ShaChi icon texture` 纹理来源，便于确认旋转是否来自原生父级。切影之武装图标的顺滑更新（按需重绘、无周期 brush 重建）保持不变。
- **v1.3.35（2026-11-22）**：修复 v1.3.34 影之武装卡面消失。v1.3.34 把卡面纹理源改为 HUD find-table 资源，但该资源不是可被 `SetBrushFromTexture` 使用的 UTexture2D（材质/图集代理），卡面因此在部分槽位渲染成空白白块。本版恢复卡面纹理（`T_Icon_ShaqiWeapon_*` / `T_ShaqiWeapon_*`）为主来源；HUD 纹理仅在卡面纹理缺失时兜底，且必须通过 `IsA(Texture2D)` 校验；无可用纹理时隐藏覆盖层而不是留下白块。保留 v1.3.34 其余改进（首绘避开开启动画、1.2 秒角度复检、只在槽位 ID 变化时重绘、取消周期性重建 brush 与全局扫描）。新增日志 `ShaChi icon texture <武器>: <纹理名> (card/hud)`，以及菜单动画结束后一次性输出 `ShaChi card transform slot N: image=… stack=… box=… frame=…`，用于区分「入场动画」与「残留旋转」。
- **v1.3.34（2026-11-22）**：HUD 资源区 + 影之武装菜单修复。① 修复 HUD 上「半透明紫色虚影/图标错位」：footer 里的临时材质 Image（factory）一直参与渲染、把精纯杀气材质重复画了一遍；同时总复位循环把被偷来的显示控件 RenderOpacity 强制归零，与原生 HUD 动画互相打架 → factory 折叠、显示类控件保留原生透明度。② 修复精纯杀气数字：原生 `PureShachiNum` 被游戏每帧写 RenderTransform（漂移 + 状态旋转），旧代码只校正一次 → 现在用自有 TextBlock 镜像显示其文本（固定正立在图标右侧 NUM_DX 处、每帧同步），失败自动回退原生路径（每帧角度归零 + 重钉）。③ 修复影之武装菜单卡片打开时旋转：各槽位卡图纹理来源不一致（HUD 图标族/卡片族混用、朝向不同）且首绘落在开启动画中途 → 统一优先用 HUD find-table 纹理（与日常 HUD 朝向一致，并去掉 FindAllOf 全局扫描），首绘延迟 0.25 秒避开动画，安装/切换后 1 秒内做角度复检。④ 修复影之武装切换图标卡顿：旧逻辑每 2 秒、换装后 2 秒内每 0.1 秒强制重绘，每次重建 Slate brush 并全量扫描纹理 → 改为仅槽位 ID 变化时重绘、纹理相同则跳过、取消周期性重绘，切换后 1 秒落定窗口内做轻量校验。新增日志 `ShaChi card transform slot N: ...` 与 `Kill-intent count: ...` 便于定位。
- **v1.3.33（2026-11-22）**：① 连招继承扩展到**重攻击与混合连招**：不再只数 A 段，而是跟踪能力名里的输入序列 token（A/AA/AB/AAB/ABB/B/BB…，游戏能力名本身就是连招输入序列），切武器闪避取消或切换正常完成后，新武器第一击（A 或 B）会被替换成"上一序列 + 本次输入"对应的能力；新武器没有该分支时按"同长度同结尾 → 最长同结尾"回退。日志形如 `CARRY apply: ..._A_C -> ..._ABB_C (AB+B => ABB, match=exact, ...)`。② 修复切武器闪避"假成功"：闪避检测把常驻被动 `BP_PerfectDodgePassive_C` 误判成"闪避已开始"，导致不再重试/兜底——现在忽略 Passive 能力，只认 Dash/Dodge 蒙太奇或 AdvancedDash/SpecialDash 激活；兜底增强为最多 2 次输入重触发 + 2 次 GAS 直接激活闪避能力，日志 `Switch dodge: direct ability fallback 1/2 ...`、`FAILED to start a dodge`。
- **v1.3.32（2026-11-22）**：修复"切武器动画被闪避取消后只有动画消失、没有闪避动作"。根因：取消切换能力后合成的 Enhanced Input 闪避输入经常在取消那一帧被输入组件吞掉，角色就停在原地。本版：① 取消切换后 20ms 校验闪避是否真的开始（蒙太奇含 Dash/Dodge/Evade，或 AdvancedDash/PerfectDodge 能力已激活）；② 未开始则重触发闪避输入（最多 2 次，间隔 70ms）；③ 仍未开始则通过 GAS 直接激活当前武器的闪避能力兜底（按武器 ID/AdvancedDash/Common 排序尝试）；④ 修正闪避检测——之前只认 dodge/evade/perfectstep/sidestep，不认识实际动画名里的 "Dash"，会在闪避已开始时误取消。日志新增 `Switch dodge: action=`、`retrigger N`、`dodge started (...)`、`direct ability fallback ...`、`FAILED to start a dodge`。
- **v1.3.31（2026-11-22）**：修复 v1.3.30 连招继承的两个导致"不生效"的问题：① 实机确认 grant 容器里 `spec.Ability` 的名称带 CDO 前缀（`Default__GA_Hun_..._C`），v1.3.30 的段数解析因此全部失败、继承从未武装——现在解析前先去掉 `Default__`，`FindAllOf` 取消能力时同样用去前缀的类名；② 继承武装时机放宽：切武器**开始**时记录段数快照，切换动画**正常结束**（不只是被闪避取消）也会武装 3 秒继承窗口，闪避取消路径仍立即武装——所以"闪避按晚了一点、切换动画已经播完"也能继承。实测日志会输出 `CARRY snapshot / armed / apply / fallback`。
- **v1.3.30（2026-11-22）**：**行云流水连招继承（第一版实测版）**。前几轮实测确认：连招段数不在任何可直接读写的字段里，但"当前正在播放的攻击能力类名"（`GA_Hun_<武器>_A/AA/AAA/AAAA_C`）与蒙太奇名（`Hun_<武器>_A…`）能精确反映段数。本版实现：① 每次采样记录当前轻攻击段数（A=1、AA=2、AAA=3、AAAA=4）；② 开始切武器时快照段数；③ 若切换动画被闪避取消，则武装"继承连招"（3 秒窗口）；④ 新武器第一击开始时（检测到 `_A`/`_A_Dash` 能力+蒙太奇）自动取消这一击，并直接激活新武器的继承段能力（上一段+1，找不到就取武器实际拥有的最高段），失败则回退重放第一击，保证攻击不丢。日志前缀 `CARRY ...` 会打印快照/武装/应用/回退结果，便于实机校准。配置项 `ComboCarry` 可关闭。另外本版修复探针日志刷屏（不再采样 TMap/TArray 包装地址）并移除休眠的危险 tag 查询（v1.3.29 崩溃根因）。
- **v1.3.29（2026-11-22）**：修复 v1.3.28 的第二次崩溃。根因：动态探针对 23 个连招/阶段 GameplayTag 逐个调用 `asc:GetGameplayTagCount`，其中部分 Tag 在本 build 的 Tag 注册表里不存在，UE4SS 原生抛 `TArray index out of range`（原生异常，pcall 拦不住）导致崩溃（crash_2026_11_22_15_23_50 转储已确认；崩溃前静态 dump 已完整输出）。本版：① 彻底移除所有 GameplayTag 计数查询；② 不再触发一次性静态反射 dump（v1.3.27/28 已采齐静态数据，且深层反射是唯一出过问题的路径）；③ 探针改为**纯被动属性快照**：只读 AbilityInputComponent 的 ActionPhase/InActionPhase/缓冲与输入集数量、动画实例状态、当前蒙太奇、当前激活攻击能力、武器序号/切换状态、FlowTags——全部是已验证安全的直接属性读取，不做 FName/Tag 解析、不做深层遍历。武器/HUD/切换功能与 v1.3.28 完全一致。
- **v1.3.28（2026-11-22）**：修复 v1.3.27 探针导致的崩溃。根因：静态反射对 ActorConfig 的 Input Config 内部映射表做深层 ForEach 遍历时命中一个未加载对象，UE4SS 原生抛 `TArray index out of range` 异常并崩溃（crash_2026_11_22_15_18_07 转储已确认）。本版：① 删除所有对未知对象/结构体的深层 ForEach 遍历（Input Config 只记录类名，Combat Config 只记录属性名+标量值）；② 所有值格式化改用安全函数——只对 `IsValid()` 通过的对象取类名/名字，其余只 tostring，避免再触碰非法 FName；③ 新增动态追踪 `ActionPhase`（连招阶段 GameplayTag）以及输入缓冲/输入集数量变化；④ 武器/HUD/切换等原有功能与 v1.3.27 完全一致。v1.3.27 已采到的静态数据仍然有效：AbilityInputComponent 属性与函数、155 个已授予能力（含 ActiveCount）、天赋 Tag、4 把武器的 Weapon Combos、RuntimeWeaponData 结构类型等。
- **v1.3.27（2026-11-22）**：行云流水连招继承——前两轮静态反射没有找到连招计数器，本轮改为**行为探针**：新增 `compat_combo.lua`，进图约 5 秒后一次性输出 DIAG8 静态反射（能力输入组件 AbilityInputComponent 的全部属性/函数/当前值、玩家已授予能力含 ActiveCount、ASC 全部 GameplayTag、RuntimeWeaponData 内容、GlobalConfig 的 Combat Config 全部属性值、ActorConfig 的 InitialTags/被动能力/被动 GameplayEffect/能力列表、所有名字含 Combo/Flow/Keep/Talent/Chain 的蓝图类、玩家类函数）；之后每 0.2 秒只记录**发生变化的值**（PROBE ...：输入组件属性、动画实例变量、当前蒙太奇、当前激活的攻击能力、武器序号/切换状态、FlowTags、候选 GameplayTag 计数）。这些变化行会直接暴露连招段数存放在哪个字段/标签，以及切武器和闪避时被哪段代码重置。本版不改变武器/HUD 行为，功能与 v1.3.26 相同。
- **v1.3.26（2026-11-22）**：DIAG6 发现角色配置 `PDA_ActorConfig_C` 有 `InitialTags/Abilities/Passive Abilities/Passive GameplayEffects`、全局配置 `PDA_GlobalConfig_Combined_C` 有 `Combat Config`（连招窗口/保留连招的规则很可能在此）。新增 DIAG7：`Combat Config` 全部属性及其值、ActorConfig 的初始标签/被动能力/被动效果/能力列表内容，用于确定行云流水的运行时表示并给所有武器启用。
- **v1.3.25（2026-11-22）**：DIAG5 拿到动画实例 `PBZ_ABP_Hun_Base_C` 的变量列表（有 `CombatMontageActive/WeaponType/IsFlowAnim/IsFlowIdle`，无连招计数）；继续新增 DIAG6：角色配置对象（`ActorConfig/GlobalConfig`）全部属性、ASC 持有的 GameplayTag（换 `GetOwnedGameplayTags` 接口）、攻击能力类（如 `GA_Hun_YanYueDao_A_C`）里 Combo/Index/Next/State 相关属性。
- **v1.3.24（2026-11-22）**：继续定位连招状态——DIAG4 显示角色属性里有 `FlowLocation/FlowRotation/FlowTags`、`RuntimeWeaponData` 是 TMap；新增 DIAG5：通过角色 Mesh 或 `FindAllOf("AnimInstance")` 找到玩家动画实例并列出其**全部变量**，同时枚举 `RuntimeWeaponData` TMap 的键值（每把武器的运行时数据）。
- **v1.3.23（2026-11-22）**：DIAG3 显示 `BP_ChainComponent_C` 是铁链物理模拟、`CharacterWeaponsComponent` 也无连招字段；连招状态大概率在**动画实例变量**或 `RuntimeWeaponData` 里。新增 DIAG4：角色 AnimInstance 全部变量/相关函数、角色自身 Combo/Attack/Weapon 属性、`RuntimeWeaponData` 结构字段。
- **v1.3.22（2026-11-22）**：开始实现"行云流水"扩展（所有武器切换+闪避取消后继承连招）。新增 DIAG3 反射诊断：完整列出角色身上 Chain/Weapon 组件的**全部属性与函数名**，以及 Talent/Combo/Flow/Keep/Chain 相关能力类名，用于定位连招计数器与重置入口（行云流水在原作中的效果是"格挡与闪避不会中断当前连招"，要把它扩展到武器切换需要找到同一处连招状态）。
- **v1.3.21（2026-11-22）**：按截图重做影之武装切换特效——去掉独立的大白菱形图片，改为让**目标影之武装菱形本身闪白**：整个菱形卡（原生克隆的边框+内部图案）在 0.32 秒内从 1.44 倍缩放、全白高亮回落到选中态（缩放 1.12、透明度恢复），就是"菱形边框 + 里面一闪而过"的观感。主武器切换特效路径未改。
- **v1.3.20（2026-11-22）**：修正影之武装闪光外观——v1.3.19 误用了武器冷却环材质，游戏里显示成"大号红色圆圈+白色圆弧"，现在改用**武器菱形卡框同款贴图**（和主武器 HUD 菱形同源），缩放幅度改为 1.05→1.7 倍、0.4 秒淡出，观感更接近主武器切换特效；主武器特效路径依旧未改。
- **v1.3.19（2026-11-22）**：按用户要求回退到 v1.3.17 的切武器特效逻辑（主武器切换路径完全不动），只给**影之武装切换**新增一个独立白色菱形闪光：切到目标影之武装菱形时，用与 HUD 菱形相同材质的白色菱形在目标位置从 1.1 倍放大到 2.3 倍并淡出（0.4 秒），位置按目标菱形中心对齐（修复之前偏右下半个格子的错位）。
- **v1.3.17（2026-11-22）**：原生切换完成特效（`NS_UI_WeaponSwitch_Finish*`）只要不在我们的特效框内就强制隐藏（透明度归零 + 折叠），避免游戏再次显示时在原位置闪一下；切换影之武装的当帧立即重扫一次 HUD 两棵树。第二阶段 DIAG2 已确认武器组件/链组件结构（`Weapon Combos` 等），连招继承功能下一步实现。
- **v1.3.16（2026-11-22）**：残留特效继续修——原生 HUD 还有第二个 `W_WeaponUI` 实例，它的影之武装菱形/切换特效不在我们遍历的主 HUD 树里，之前没被折叠；现在会遍历所有 `W_WeaponUI_C` 实例的控件树一起折叠。另加第二阶段反射诊断（`DIAG2 ...`：角色已授予能力、GameplayTag、角色组件及 Combo/Attack/Index 属性、当前武器 `Weapon Combos` 数据），用于实现"行云流水"式全武器连招继承。
- **v1.3.15（2026-11-22）**：修复残留特效错位——原生影之武装菱形控件名是 `ShaqiWeapon`（拼写 Shaqi），之前的折叠条件只匹配 `ShaChi/Shachi` 漏掉了它，导致它的切换特效一直在原生位置播放；现已加入折叠条件。切换时人物身上的"1"按键：每帧强制隐藏原生切换提示控件 `SwitchMainWeaponAction/SwitchShaChiWeaponAction`（它们显示默认键位 1）。另外加入一次性反射诊断（`DIAG ...` 日志：能力类、武器组件属性/函数、当前武器配置对象全部属性、角色 GameplayTag），用于定位"行云流水"连招继承的运行时入口。
- **v1.3.14（2026-11-22）**：修复影之武装切换退化：之前每 0.05s 把 `GA_ChangeShachiWeapon_C` 设为可取消，导致切换能力刚激活就被自己取消、真实切换动画没播（日志每切一次都是 `Native secondary switch recovered`，白色菱形特效因此丢失，HUD 也卡顿）；现在只对主武器的 `*_SWT_*` 攻击设可取消，影之武装切换完全不干预。同时移除 v1.3.12/13 新增的重型 HUD 全局扫描（每 1.5s 的 `FindAllOf(UserWidget/Widget)`、每 4s 的可见控件位置探测），它们是 HUD 卡顿的主要来源。
- **v1.3.13（2026-11-22）**：影之武装切换特效：原生特效控件缺失时改用主武器特效框定位到目标菱形，并新增目标菱形高亮脉冲（`sec_flash`）；暗源消耗 VFX 归零原生漂移位移并放大到 240px，使其重新居中在暗源图标上；新增诊断 `Visible native widget: <名字> at <x,y>` 用于定位"切换时人物身上出现 1 按键"的残留原生控件。
- **v1.3.12（2026-11-22）**：修复 `FindAllOf` 返回值迭代方式错误（它返回普通 Lua 表，不是 TArray；之前用 `:GetArrayNum()` 会报错，导致能力实例查找永远为空、HUD 收编扫描也永远中断）——这是"闪避取消无效"和"残留特效收不掉"的共同根因。修正后：按武器类名（如 `GA_Hun_ZiMingJian_New_SWT_Power_C`）能真正找到并取消正在生效的切换攻击实例；HUD 侧全局 `Widget` 收编扫描和第二个 `W_WeaponUI` 实例的残留特效收编也会真正执行。
- **v1.3.11（2026-11-22）**：修复"按闪避人物卡住"——不再直接 StopAnimMontage（那会把角色冻住），改为从武器配置的 `Change Weapon Abilities` 里拿到该武器切换攻击的能力类名（如 `*_SWT_*`），用 `FindAllOf` 找到正在生效的实例后 `SetCanBeCanceled(true)` + `K2_CancelAbility()` 取消（等价于游戏原生对可取消武器做的事），取消成功后才触发闪避；切换动画期间每 0.05s 把这些实例设为可取消，让游戏原生闪避也能取消。影之武装残留特效：改用 `FindAllOf("Widget")`（原来只扫 UserWidget，漏掉了 Niagara/普通 Widget 类型的切换特效），并把范围限定在 HUD 控件树内，动态收编到对应特效框。
- **v1.3.10（2026-11-22）**：闪避取消改为用 `FindAllOf("GameplayAbility")` 遍历所有已加载的能力实例，取消正在生效的切换攻击能力（与游戏对刺骨混沌等武器"原生允许闪避取消"的逻辑一致），失败则直接停止切换 Montage，并在 0.06s 后补触发闪避；若检测到当前已在播闪避 Montage（如刺骨混沌）则不重复取消。另外把仍留在原位置的原生切换完成特效（`NS_UI_WeaponSwitch_Finish*`）动态收编进对应特效框（主武器/影之武装），随目标图标定位。
- **v1.3.9（2026-11-22）**：闪避取消改用 `CancelAllAbilities`（本机 UE4SS 的能力枚举接口不可用，日志显示 ability enumeration failed），取消切换后触发闪避并在 0.06s 后补一次；若当前已在播闪避 Montage 则不重复取消。修复"切换影之武装时 HUD 环位置错位"：原生影之武装切换完成闪光（NS_UI_WeaponSwitch_Finish_*）不再被挪到暗源漩涡，改为随目标影之武装图标定位（主武器环用原有效果，影之武装环用独立效果框）。
- **v1.3.8（2026-11-22）**：彻底移除所有装备界面探针/树遍历诊断（v1.3.6/v1.3.7 的崩溃均来自诊断代码，已恢复到实机验证过的完整脚本）；闪避取消改为直接枚举当前激活能力→取消切换能力→必要时停止切换 Montage，并延迟 0.06s 重试闪避触发；日志会打印切换窗口内识别到的能力名。
- **v1.3.7（2026-11-22）**：修复 v1.3.6 打开装备界面时的 Fatal Error（v1.3.6 的卡图诊断对 Material 资源调用了 UTexture2D 的尺寸接口，直接崩溃；已撤掉该诊断并恢复完整脚本，改为不树遍历/不调纹理接口的安全探针 `ArtProbe ...`）；闪避取消仍使用 v1.3.6 的原始按键检测，待实机确认。
- **v1.3.6（2026-11-22）**：闪避取消改为不依赖"角色可操作"判定的原始按键检测（切换动画期间角色被冻结时也能取消），并记录切换窗口内识别到的能力实例，便于定位仍无法取消的武器；装备界面新增 `CardArt ...` 诊断日志（原生影之武装卡图/角度 vs 自有覆盖层），用于校准影之武装卡图角度。
- **v1.3.5（2026-11-22）**：切换武器/影之武装动画期间按闪避（手柄 R1 或键盘 Shift）会取消切换动画并立即闪避，所有武器一致（部分原生切换攻击原本锁闪避）；新增 `DodgeCancelsSwitch` 开关。
- **v1.3.4（2026-11-21）**：HUD 画布整体上移（`compat_hud.lua` 的 `HUD_SHIFT_Y` 由 171 改为 40），修正此前只改锚点偏移在本机无效、右下角四环/暗源/精纯杀气仍被底部裁切的问题。
- **v1.3.3（2026-11-21）**：主武器切换默认去掉冷却与易武能量限制（`WeaponSwitchCooldownEnabled=false`、`WeaponSwitchEnergy=false`，随时切换；配置可恢复）；右下角 HUD 双环再上移（累计 120px）。
- **v1.3.2（2026-11-21）**：双环再上移（累计 70px）；把暗源漩涡同层的 Niagara/NS_UI 消耗特效与漩涡一起移动，让消耗动画回到暗源图标上（日志会列出移动/候选特效名）；影之武装卡片绘制增加逐槽诊断日志，便于定位个别槽位的显示异常。
- **v1.3.1（2026-11-21）**：修复 v1.3 未读到玩家改键的问题（用 mod 自身相对路径解析 Saved 目录并校验存档可读，失败也会打印原因）；影之武装卡片图标改用自有覆盖层绘制（不再反射克隆控件，解决不显示/旋转 90°）；双环整体上移 28px，露出右下角精纯杀气与暗源图标。
- **v1.3（2026-11-21）**：原生切换键改为读取玩家在游戏「控制」菜单里的真实改键（含鼠标侧键，来源 Saved/EnhancedInputUserSettings.sav）并据此循环，键盘 1/2 这类映射默认键不再作为主循环键（仅兜底）；影之武装菜单支持鼠标两击操作、换装后图标即时刷新、选择器已装备标记只显示在当前槽位武器上；NativeSwitchKeys 配置可追加循环键。
- **v1.2（2026-11-21）**：修复装备界面/HUD 图标不刷新（状态目录改到 mod 自身 Scripts 目录，写盘失败也会先在内存生效，装备槽与双环图标即时更新）；废除 1-8 直选键；原生切武器/切影之武装键改为四槽顺序循环，运行时自动识别游戏内改键（循环键 = 实际检测到的键 + 键盘 1/2、十字键左右默认后备键；`IA_ShadowArm` 等技能键不受影响）；F7 报告新增检测到的循环键。
- **v1.1（2026-11-11）**：移除控制设置页的注入面板；主武器键改为 1/2/3/4，新增 5/6/7/8 切换影之武装；药品快捷键默认关闭；清理 HUD 遗留诊断代码。
- **v1.0（2026-11-09）**：里程碑版本。八槽体系、不对称能量闸门、双模式对比开关、统一冷却视觉语言、全套 HUD 布局落地；清理全部高危诊断代码。
