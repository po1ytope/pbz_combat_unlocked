# pbz_combat_unlocked 开发进度同步（截至 2026-11-22 22:20）

> 用途：开新对话时，先让 AI 读这份文件（或直接粘贴内容），即可快速同步进度。
> 当前版本：v1.3.45（已部署，等待实测：装备菜单 4 张影之武装卡面是否内容正确、不再显示成别的武器；大小是否正常）

---

## 0. 一句话概况

《影之刃零 Phantom Blade Zero》的 UE4SS Lua mod **pbz_combat_unlocked**（基于 PhantomArsenal / TwinQuadArsenal 的改良版）：4 主武器 + 4 影之武装（Phantom Edge）八槽体系、无 CD 无缝切换、原生键循环、闪避取消切换、切换继承连招（行云流水扩展）、双环 HUD、装备界面 4+4 卡槽与鼠标操作。v1.3.44 已由用户确认**全部功能修复**；v1.3.45 把项目从 TwinQuadArsenal 更名为 pbz_combat_unlocked（功能不变）。

---

## 1. 环境与路径

| 项目 | 值 |
|---|---|
| 游戏 | Phantom Blade Zero 影之刃零，Steam 1.0.3（build 26367565） |
| 加载器 | UE4SS 1195（KintaroModding fork） |
| 工作目录 | C:\Program Files (x86)\Steam\steamapps\common\PBZ\platform |
| Mod 本体（现行） | steam\ue4ss\Mods\pbz_combat_unlocked |
| 日志 | steam\ue4ss\UE4SS.log |
| 崩溃转储 | steam\ue4ss\crash_*.dmp |
| 备份约定 | 每版一个 Mods\pbz_combat_unlocked-vX.Y.Z-backup（复制后删掉 enabled.txt；最新：pbz_combat_unlocked-v1.3.45-backup）。**历史归档**仍是旧名 Mods\TwinQuadArsenal-v*.Z-backup（v1.3.44 及更早），不要再启用；现行 mod 目录是 pbz_combat_unlocked |
| Git 仓库 | C:\Users\qiu_m\OneDrive\mods\pbz_combat_unlocked（main；本次提交 v1.3.34–v1.3.45 并打 tag v1.3.45。仓库文件夹随项目更名为 mods\pbz_combat_unlocked） |
| git 可执行文件 | C:\Users\qiu_m\.workbuddy\binaries\PortableGit\versions\1.3.0\cmd\git.exe（PATH 里没有 git） |
| 语法检查 | "C:\Users\qiu_m\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe" "C:\Users\qiu_m\AppData\Local\Temp\check_lua.py" → 期望 ALL_OK |
| Stub 回归测试 | C:\Users\qiu_m\AppData\Local\Temp\tqa_verify\run_verify.py（lua-verifier 建，主要是 compat_combo.lua 的 42 场景回归；不覆盖 hud/equipment 改动） |
| 调研资料 | C:\Users\qiu_m\AppData\Local\Temp\tqa_intel\combo_intel.md（PBZ 连招/行云流水调研）、ue4ss_log_v1327_crashrun.log、ue4ss_log_v1328_crashrun.log（历史崩溃存档） |

---

## 2. 当前状态

- 现行版本 **v1.3.45**（main.lua 输出 `v1.3.45 loaded.`；日志前缀 `[pbz_combat_unlocked]`），12 个 Lua 文件全部语法通过。
- **项目已改名**：`Mods\TwinQuadArsenal` → `Mods\pbz_combat_unlocked`；代码/README/文档内引用同步替换。历史备份归档（`Mods\TwinQuadArsenal-v*-backup`）保留旧名，不参与加载。
- **用户已确认全部修复**（v1.3.44）：HUD 半透明紫色虚影、精纯杀气数字旋转/错位、影之武装切换“图标放大一下”、行云流水连招继承（A/B/混合连招）、切武器闪避兜底、装备菜单影之武装卡面（大小正确、不再串图）、打开菜单卡顿。
- v1.3.45 仅更名 + README 重整，逻辑与 v1.3.44 完全一致；待重启确认新文件夹名能被 UE4SS 正常加载即可。
- 待办：本次已同步 OneDrive git 仓库并打 tag v1.3.45（v1.3.34–v1.3.45 一起提交）。

---

## 3. 已完成功能清单

### 武器体系
- 8 槽：4 主武器 + 4 影之武装；使用游戏「控制」菜单里的原生切换键按槽位顺时针循环（不写死键位，自动读 Saved\EnhancedInputUserSettings.sav，支持鼠标侧键/键盘/手柄）。
- 内存中移除原生两把武器互换的按键映射，再由 mod 自行派发循环（不写盘、不改游戏文件）。
- 切武器/影之武装动画期间按闪避（键盘 Shift / 手柄 R1）可取消动画并必定触发闪避动作（输入重触发 + GAS 直接激活闪避能力兜底）。
- 易武能量系统（v1.3.3 起默认关闭：WeaponSwitchCooldownEnabled=false、WeaponSwitchEnergy=false），配置可恢复。
- 影之武装切换无冷却；卸下重装后 HUD 图标正常重绘。
- 自动收刀 AutoSheatheAfterSeconds=2。

### 连招继承（行云流水扩展）
- 切武器 + 闪避取消（或切换正常完成）后，新武器下一击继承连招输入序列：
  - 游戏能力名 = 输入序列 token：A / AA / AB / AAB / ABB / B / BB / BBB（如 GA_Hun_HeiMoShang_ABB_C）。
  - 跟踪"最后使用的攻击能力 token"→ 切武器开始快照 → 切换完成/闪避取消武装 3 秒窗口 → 新武器第一击（A 或 B）开始时取消它，改为激活"上一序列 + 本次输入"对应的能力。
  - 新武器缺少该分支时回退：同长度同结尾 → 最长同结尾。
  - 激活失败自动重放第一击，保证不吞输入。
  - 日志前缀：CARRY snapshot / armed / apply / fallback / expired；配置 ComboCarry = true。

### HUD（双环）
- 主/副武器双环大菱形布局（克隆原生按钮），HUD_SHIFT 整体定位。
- 偷取并重定位：精纯杀气图标/数字（footer）、暗源漩涡 spirtiShadow + BulletNum、暗源消耗 VFX、切换特效。
- 冷却环/能量格"白条扫开"视觉；被拒时槽位闪红。
- Q 键原生提示隐藏并每帧压制游戏重显示。
- v1.3.34 修复：footer 临时材质 Image 重复渲染造成的"半透明紫色虚影"；原生 PureShachiNum 被游戏每帧旋转/漂移 → 改为自有 TextBlock 镜像数字（正立、贴图标）；失败回退原生路径。
- v1.3.40：原生影之武装菱形/切换 VFX 的隐藏改为"控件引用缓存"（周期巡检每 3 次≈4.5s 才全量扫描一次），切换时只 SetVisibility/RenderOpacity；load_icon 加 id→texture 缓存。

### 装备界面
- 克隆 4 主武器 + 4 影之武装卡片；鼠标两次点击（点一次选中、再点同一格开原生选择器/确认）。
- 影之武装卡片图标由自建 overlay Image 绘制；换装后立即重绘（v1.3.34 起只在槽位 ID 变化时重绘、同纹理跳过 SetBrush，不再周期重建 brush）。
- v1.3.40：卡面纹理在菜单打开前预加载并缓存；只有拿不到时才做限次一次性纹理盘点兜底；不再周期 FindAllOf。
- v1.3.41：卡面纹理改为调用原生取图接口（render/white/icon find table + `GetWeaponRenderIcon`/`GetWeaponIcon`）拿**原生卡面图**；路径猜测只在预加载阶段做最多 2 次 LoadAsset，菜单打开时零探测（修 v1.3.40 的菜单卡顿）。
- 选择器"已装备"标记只显示在当前编辑槽位；原生等级角标/铸标记保留。
- 打开动画角度复检 + 父级角度反向补偿（防止图案被面板动画带歪）。

---

## 4. 近期版本历史（重点）

| 版本 | 内容 |
|---|---|
| v1.3.27 | 行云流水连招探针（DIAG8 静态反射 + PROBE 动态采样） |
| v1.3.28 | 修复 v1.3.27 崩溃（深层 ForEach 触碰未加载对象）；safe_describe |
| v1.3.29 | 修复 v1.3.28 崩溃（未注册 GameplayTag 的 GetGameplayTagCount → 原生异常）；停用静态反射，只保留被动属性采样 |
| v1.3.30 | 行云流水连招继承第一版（A 链） |
| v1.3.31 | 修复继承不生效：spec.Ability 名带 Default__ 前缀；切换正常完成也武装 |
| v1.3.32 | 切武器闪避"只取消动画没有闪避"：20ms 校验 + 重触发 + GAS 直接激活闪避兜底；识别 Dash 蒙太奇 |
| v1.3.33 | 连招继承扩展到 A/B/混合连招（token 化）；修复闪避误判（常驻被动 BP_PerfectDodgePassive_C 被当成闪避已开始）→ 兜底真正生效；已提交 git 7cb6ae0 + tag v1.3.33 |
| v1.3.34 | HUD：紫色虚影/精纯杀气数字修复；装备界面：去掉周期重绘/全局纹理扫描（切换不卡）、首绘避开开启动画、角度复检 |
| v1.3.35 | 修复 v1.3.34 卡面变空白白块（HUD find-table 资源不是可用 UTexture2D） |
| v1.3.36 | 卡面恢复 v1.3.33 纹理路径；加父级角度反向补偿 + 每秒轻量复检 |
| v1.3.37 | 卡面纹理"同目录改名"主动加载；命中 HUD 图标族时每 0.5s 重试升级 |
| v1.3.38 | 记录卡面目录、兄弟目录推导、打印 ShaChi hud path；诊断确认"第一次歪 = 用了 HUD 图标族，第二次正常 = 卡面图已加载" |
| v1.3.39 | 探测 GetWeaponIconFindTable(id,false/true) 两套 find table；打印背包 Shaqi/Icon/Card/TableData 相关函数名（ShaChi helper:）；更鲁棒的目录记录。实机发现 4 槽全 FAILED，根因是 soft_asset_path 对 find-table 返回值调 :IsValid() 抛错被吞 |
| v1.3.40 | 修 v1.3.39 卡面全 FAILED；卡面纹理预加载（菜单前 LoadAsset 缓存）；删除周期重试/FindAllOf；HUD 原生残留隐藏改控件缓存；切换耗时日志。实机发现 prewarm 全 pending + 菜单每槽 0.57s（20 次失败 LoadAsset） |
| v1.3.45 | 项目更名 **pbz_combat_unlocked**（原 TwinQuadArsenal）：mod 文件夹、日志前缀、代码/文档引用、备份命名全部同步；README 新增核心功能一览 + PhantomArsenal/TwinQuadArsenal 改良版说明。功能与 v1.3.44 完全一致 |
| v1.3.44 | 修“部分影之武装显示成别的武器图标”：卡面缓存从 UObject 指针改为 asset path，每次绘制按路径重新取纹理（UObject 被 GC 后地址复用导致画错） |
| v1.3.43 | 卡面优先用 whiteF（T_Icon_ShaqiWeapon_* 完整卡面图，Temp_Render 目录）修“图标变小”；修正 GetWeaponRenderIcon/GetWeaponIcon 为 2 参数调用；探针错误只留首行 |
| v1.3.42 | 修切换“图标放大一下”（移除 HUD 目标菱形 1.44→1.12 scale 弹跳，保留白闪）；卡面改为拾取原生选择器卡片/原生影之武装按钮 Image 的实际 Brush 纹理；原生 getter 改 literal 调用并打印原始返回；settle/盘点/拾取移到 update_equipment 每帧执行 |
| v1.3.41 | 卡面改用原生取图接口（GetWeaponRenderIconFindTable/WhiteIconFindTable/GetWeaponRenderIcon/GetWeaponIcon）；菜单打开零 LoadAsset 探测（修菜单卡顿）；路径探测降级为每武器每会话 ≤2 次；新增 settle/native/slow 诊断 |

---

## 5. 关键技术笔记（连招/行云流水）

1. 攻击能力命名就是连招输入序列：GA_Hun_<武器>_<token>_C，token 是 A/B 组成的序列（最长见过 6 个 A、AB/ABB/AAB/AABB/AAAB/AAABB/AAAAAB 等）。
2. 蒙太奇名也带 token：Hun_<武器>_A/AA/AB_Dash…（注意有的带 _Montage 后缀，有的不带）。
3. AbilityInputComponent（pawn:GetAbilityInputComponent()）属性：ActionPhase（GameplayTag，值如 CharacterState.Action.Phase.Act/Combo/Start/Cancel/None）、InActionPhase、ValidBufferInputs、CurrentInputSets、InputBindings、InputSets；函数：ForceActivateExternalActionAbilityByTag/ByClass、EnableInputBuffer、TriggerBufferedInputs、RemoveBufferedInputs 等。它没有提供连招段数字段（曾以为有 CurrentComboStepIndex，实测不在该组件上）。
4. 当前实现全在 compat_combo.lua：parse_ability / montage_token / choose_carry_target / track_switch / carry_tick / sample_abilities；核心常量 CARRY_WINDOW=3.0、CARRY_RECENT=2.5。
5. 连招窗口节奏实测：攻击开始 → Phase.Act，约 +0.4s Act→Combo，在 Combo 内再按攻击 Combo→Start 进入下一段。

---

## 6. 装备菜单影之武装卡面（v1.3.40 已实测定位，v1.3.41 用原生接口修复，待实测）

### 6.1 v1.3.39 实机日志的新发现（2026-11-22 21:11–21:13 运行）
- **4 个槽位全部 `ShaChi card slot N = <武器> painted via FAILED`**，且 v1.3.39 新加的 `ShaChi find tables` / `ShaChi helper:` / `ShaChi card folder` / `ShaChi icon texture` 一条都没打印 → 诊断断点在 `paint_secondary_slot → set_shachi_icon` 内部。
- 根因（代码审查确认）：v1.3.39 新增的 `soft_asset_path()` 对 `GetWeaponIconFindTable(id,false/true)` 的返回值直接调用 `:IsValid()`。该返回值在本 build 不是普通 UObject，调用抛 Lua 错误，被 `pcall(set_shachi_icon,...)` 静默吞掉 → 每个槽位在写任何日志之前就失败。**所以 v1.3.39 用户实际看到的是卡面不显示/退回原生，而不是 v1.3.37/38 的"歪/小"。**
- 旧证据（v1.3.36/37/38 实机日志）：YouLongTou/Hook 首开能拿到卡面；Tie/Zhuo 首开回退 HUD 图标族（45° 菱形 → 歪/小）；第二次打开后 `FindAllOf("Texture2D")` 才能搜到 `T_ShaqiWeapon_TieQuanTao` / `T_ShaqiWeapon_ZhuoBiDun`。卡面目录此前从未成功打印（本 build `GetPathName` 在 pcall 里静默失败）。

### 6.2 实机确认过的纹理名（供下一版硬编码用）
| 武器 id | HUD art 后缀 | 已确认卡面纹理名 | 首开表现 |
|---|---|---|---|
| YouLongTou | YouLongTou | T_Icon_ShaqiWeapon_YouLongTou | 首开命中 |
| TieGongZhuQuanTao | TieQuanTao | T_Icon_ShaqiWeapon_TieQuanTao（v1.3.37）/ T_ShaqiWeapon_TieQuanTao（二开） | 首开回退 HUD |
| ZhuoBiDun | ZhuoBiDun | T_ShaqiWeapon_ZhuoBiDun（仅二开） | 首开恒回退 HUD |
| ShachiHook | ZhuiMingSuoLian | T_Icon_ShaqiWeapon_ZhuiMingSuoLian | 多数首开命中 |

HUD 路径统一为 `/Game/PBZContent/UI/Hud/Art/Icon_Hud_ShaqiWeapon_<art>.<同名>`；两个 `T_*` 卡面名的真实目录仍未拿到。

v1.3.40 日志给出了本机全部 24 把已拥有影之武装的 **id → HUD art 后缀** 映射（后续需要硬编码时直接用）：

```text
BrutalAxe -> JuXiongFu
UnnamedBow -> YuGong
ShachiHook -> ZhuiMingSuoLian
TieGongZhuQuanTao -> TieQuanTao
MiaoShouFeiDao -> MiaoShouFeiDao
ZhuoBiDun -> ZhuoBiDun
KuYeSiZhuChuan -> Kuyesizhuchuan
CuiXinPiPa -> CuiXinPiPa
CaoOuSiXian -> ShenYuanLingDang
HuoLiuXing -> HuoLiuXing
TanLang -> TanLang
YouLongTou -> YouLongTou
ThunderSpear -> LeiTingQiang
HuangJinHuoChong -> HuangJinHuoChong
LionHead -> LieYanShiTou
JinGua -> ChangBingJinGua
JianKeZhaoJiLing -> JianKeZhaoJiLing
NiTouche -> NiTouChe
DuYanGong -> DuYanGong
YouLongCha -> YouLongCha
MoJian -> MoXueWuHen
XueDiZi -> XueDiZi
XuKongHuaShan -> XuKongHuaShan
TigerCannon -> HuPao
```

### 6.3 v1.3.40 改了什么（等实测确认）
1. 回归修复：find-table 返回值不再调 `valid()`；只用 pcall 包裹的 `GetObjectID()/GetPathName()` 取路径；所有取纹理路径都打印诊断（不会再"静默 FAILED"）。
2. 卡面**预加载**：`update_equipment` 在菜单关闭时遍历 `adapter:owned(false)`，按 HUD path 的 art 后缀用 `LoadAsset` 尝试 `T_Icon_ShaqiWeapon_<art>`、`T_ShaqiWeapon_<art>`（HUD 同目录 + 若干兄弟目录），命中即缓存；每个 id 最多 3 次、间隔 ≥6s、每 tick 只试一个 id 以分散开销。日志 `ShaChi prewarm <id>: card=... hud=...`。
3. 删除 v1.3.37/38 的 0.5s×24 重试和重试里的 `FindAllOf("Texture2D")`（卡顿来源）。只在开启动画结束（settle）后仍有槽位是 HUD 图标时做一次性盘点：最多 3 次/会话、间隔 ≥4s、每次一次 `FindAllOf("Texture2D")`，按 art 后缀匹配已加载的 `T_*ShaqiWeapon_*` 卡面并重绘；打开原生影之武装选择器时（选择器给全部已拥有影之武装建卡并加载卡面）会强制补做一次盘点（force），把 4 张卡面一次学全。日志 `ShaChi inventory textures:` / `ShaChi card art learned:` / `ShaChi card art upgraded:`。
4. 卡面目录记录改为 `GetPathName` → `GetFullName` → `Outer+Name` 三级兜底，日志 `ShaChi card folder: <目录> (<纹理名>)`。
5. 切换卡顿（HUD 侧）：隐藏原生 HUD 残留改为"首次全量扫描后缓存控件引用"，切换时只 `SetVisibility/RenderOpacity`；周期巡检每 3 次（≈4.5s）才全量一次；`load_icon` 加 id→texture 缓存。新增 `Phantom Edge switch HUD: X ms`（>8ms 才打印）。

### 6.4 v1.3.40 验证清单（已完成，结果见 6.6）
1. **第一次**打开装备菜单（别先开第二次）：四张影之武装卡面是否都是正确卡面纹理（不歪、不是 45° HUD 图标、大小一致）。
2. 游戏内切换影之武装：图标是否还卡 1-2 秒；若日志出现 `Phantom Edge switch HUD: X ms` 把数值发回。
3. 读/发 UE4SS.log 里这些行：`v1.3.40 loaded`、`ShaChi prewarm`、`ShaChi find tables`、`ShaChi helper:`、`ShaChi card icon for`、`ShaChi card folder`、`ShaChi icon texture`、`ShaChi inventory textures`、`ShaChi card art learned/upgraded`、`Phantom Edge switch HUD`，以及任何 `FAILED` / Runtime error / 崩溃。
4. 若仍有槽位回退 HUD：记录是哪几张 + 日志 `ShaChi inventory textures:` 里有没有对应 `T_*ShaqiWeapon_*` 名字；下一版把真实名字/目录硬编码进 `card_name_candidates` / 候选目录即可收尾。

### 6.5 若 v1.3.40 仍未完全解决，下一版候选方案（按优先级）
1. 用日志 `ShaChi card folder:` 的真实目录 + `ShaChi inventory textures:` 的真实名字 → 硬编码候选路径（确定性 LoadAsset，首开必中）。
2. 从 `ShaChi helper:` 里若出现 `Get...Shaqi...` / table data 接口 → 调原生取卡面 soft ref（注意安全红线：不深挖未知 struct）。
3. 兜底（不推荐）：对 HUD 图标族做角度/缩放补偿。

### 6.6 v1.3.40 实机结果（2026-11-22 21:33–21:35 日志）与 v1.3.41 修复

**实机结果**（`v1.3.40 loaded` 21:33:35，第一次开菜单 21:34:42）：
1. 全部武器 `ShaChi prewarm <武器>: card=pending`（包括 v1.3.38 曾经命中过的 YouLongTou/Tie）→ 按 HUD 目录猜 `T_Icon_ShaqiWeapon_*` / `T_ShaqiWeapon_*` 路径的 LoadAsset 在本 build 全部失败。用户截图里 4 张卡仍是 45° HUD 图标（歪）。
2. `ShaChi find tables <武器>: hud=... alt=nil` → `GetWeaponIconFindTable(id,true)` 对影之武装返回 nil（alt find-table 思路作废）。
3. 菜单打开耗时：每槽从 find tables 到画完 icon 约 **0.57 秒**（4 槽共 ~2.3 秒），正好等于每槽 20 次失败 LoadAsset（每次 ~28ms）→ 这就是用户说的“每次打开菜单也很卡”。
4. `ShaChi helper:` 列出原生取图接口：`GetWeaponRenderIconFindTable`、`GetWeaponWhiteIconFindTable`、`GetWeaponIconFindTable`、`GetWeaponRenderIcon`、`GetWeaponIcon`、`GetItemTypeIcon` 等。

**v1.3.41 修复**：
- 新增 `shachi_native_card_texture()`：依次调用 `GetWeaponRenderIconFindTable(id,false/true)` → `GetWeaponWhiteIconFindTable` → `GetWeaponIconFindTable` → `GetWeaponRenderIcon(id[,false])` → `GetWeaponIcon(id[,false])`；soft 指针用 `GetObjectID():GetAssetPathName()` 取精确路径再 LoadAsset，UObject 直接 `IsA(Texture2D)` 校验。命中即缓存（`kind=render`/`white`），日志 `ShaChi native icons <id>: ...` + `ShaChi card icon for <id>: <名字> (render)`。
- 菜单打开路径只做缓存查表 + HUD 兜底；`shachi_card_texture()` 路径探测降级为**每 id 每会话只跑 1 次、最多 2 次 LoadAsset**，且只在游戏内 prewarm 阶段跑。v1.3.40 的 20 次/槽探测从菜单路径移除 → 菜单应恢复流畅。
- settle 一次性盘点从 per-slot 循环里挪到 `update_buttons` 外层（v1.3.40 日志里从未出现 `ShaChi inventory textures`，怀疑根本没执行）；新增 `ShaChi settle sources:`（每槽最终纹理族）、`ShaChi inventory scan: missing=N`、`ShaChi slot icon slow: <id> X ms` 诊断。
- 原生 soft/对象访问全部 pcall；不对 find-table 返回值调 `valid()`。

### 6.7 v1.3.41 重启验证清单
1. 进存档看 `v1.3.41 loaded.` 与 20+ 条 `ShaChi prewarm <武器>: ... kind=render/white/pending` 行。
2. **第一次**打开装备菜单：4 张影之武装卡面是否正常（非 45° HUD 图、大小一致）；菜单打开是否明显变快（不再每槽 ~0.5 秒）。
3. 看日志：`ShaChi native icons <武器>: ...`（接口真实返回）、`ShaChi settle sources: 1=render,2=...`（`hud` = 该槽仍是兜底图标）。
4. 游戏内切影之武装 5-6 次：看是否还卡；看 `Phantom Edge switch HUD` / `ShaChi slot icon slow`。
5. 若仍有槽位是 hud：把日志里对应武器的 `ShaChi native icons` 行发回（或我直接读 log），下一版按该接口返回值调整（例如改用 `GetWeaponIcon` / picker 卡片纹理 / 硬编码 art 名）。

### 6.8 v1.3.41 实机结果（2026-11-22 21:40–21:42 日志）
- **菜单卡顿已修**：v1.3.41 打开菜单 4 槽在 ~1ms 内画完（v1.3.40 是 0.57 秒/槽）；说明“打开菜单卡”= LoadAsset 探测，已解决。
- **卡面仍不对**：所有武器 `ShaChi native icons <武器>: no getter returned a value`——用 `adapter.backpack[name](...)` 动态调用原生 getter 全部失败（即使 `GetWeaponIconFindTable` 在别处可用），所以 v1.3.41 的原生接口方案没有生效；4 张卡仍是 45° HUD 图标（用户截图确认）。
- **新发现**：`ShaChi settle sources` / `ShaChi inventory textures` 仍然一条都没打印 → `update_buttons` 每帧并没有被调用（`update()` 流程里在到达 update_buttons 前就 return 了），所以 v1.3.40/41 的 settle 盘点、选择器盘点都没执行。
- **用户视频确认**：“切换影之武装之后图标会放大一下” = `compat_hud.lua` 里影之武装目标菱形的切换特效 `scale = 1.44 → 1.12`、选中态 1.12（其他 0.95）。

### 6.9 v1.3.42 修复内容 + 验证清单
**修复**：
1. **切换图标放大**：`update_secondary_hud` 不再改目标菱形 scale（恒 1.0），白闪/透明度过渡保留 → 切换时图标不会再“放大一下”。
2. **卡面纹理改为“拾取原生正在显示的纹理”**（不依赖资产路径/接口签名）：
   - 打开原生影之武装选择器时，按每帧 4 张的预算遍历 `W_SystemPanel_V1.ButtonGroup` 的卡片，用 `find_inner_icon` + `brush_texture` 读卡片 Image 的 `Brush.ResourceObject`；名字不含 `Icon_Hud`/`T_IsNew` 的 Texture2D 即缓存为卡面（日志 `ShaChi harvest picker <id>: <纹理名>`）。
   - 装备界面自带的两个原生影之武装按钮（`ShaChiWeapon_Other/Current`）在 settle 时同样拾取（日志 `ShaChi harvest native <id>: ...`）。
3. 原生 getter 改为 **literal 方法调用**（不再动态 `backpack[name]`）并打印每个接口的原始返回：`ShaChi native icons <id>: renderF=... ; renderT=... ; whiteF=... ; iconF=... ; renderObj=... ; iconObj=...`——下一轮日志可确认哪个接口可用、返回什么类型。
4. settle/盘点/拾取维护从 `update_buttons` 移到 `adapter:update_equipment`（每帧必执行）；settle 时清掉失败的 native-cache 重新探测；盘点条件改为“只要还是 hud 图标就算缺失”。

**验证清单（v1.3.42）**：
1. 进存档看 `v1.3.42 loaded.`；打开装备菜单，看 4 张卡是否还是 45° HUD 图标（可能前两张已正确）。
2. 随便点开一个影之武装选择器停留 ~1 秒再退出（会触发拾取）：回来看 4 张卡是否变成正常卡面。
3. 游戏内切换影之武装：图标是否还会放大/卡顿（应该完全不放大，只有白闪）。
4. 日志关键字：`ShaChi native icons`、`ShaChi harvest native/picker`、`ShaChi picker harvest: N cards scanned`、`ShaChi settle sources`、`ShaChi slot icon slow`。若卡面还不对，把 `ShaChi harvest` 那几行发回（会显示卡片 Image 上实际是 texture 还是 not-texture）。

### 6.10 v1.3.42 实测结果与 v1.3.43 修复（2026-11-22 21:46–21:49 日志）
- **切换“放大一下”已修**：用户确认；`update_secondary_hud` 不再改 scale。
- **原生接口终于打通**：v1.3.42 改 literal 调用后，日志每把武器都有完整返回：
  - `whiteF=soft:/Game/PBZContent/UI/Hud/Art/Temp_Render/T_Icon_ShaqiWeapon_<art>.<同名>`（24 把武器全有）= **完整卡面图**；
  - `renderF=soft:/Game/PBZContent/UI/Hud/Art/Temp_Render/T_ShaqiWeapon_<art>.<同名>` = 3D 渲染缩略图（透明边距大，放进方形卡面显得小）；
  - `iconF=soft:/Game/PBZContent/UI/Hud/Art/Icon_Hud_ShaqiWeapon_<art>` = 45° HUD 图标（不能用于卡面）；
  - `renderObj/iconObj` 需要 2 个参数，v1.3.42 传 1 个 → ERR + stack trace 刷日志（v1.3.43 已修正/截断）。
- **“图标变小”根因**：v1.3.42 候选顺序把 renderF 放在最前，用了渲染缩略图；v1.3.43 改为 whiteF 优先（T_Icon_* 完整卡面图）。

### 6.11 v1.3.43 验证清单
1. 重启看 `v1.3.43 loaded.`，日志 `ShaChi native icons ... whiteF=soft:.../Temp_Render/T_Icon_ShaqiWeapon_...` 应有 20+ 条。
2. 第一次打开装备菜单：4 张影之武装卡面是否变成完整/正常的卡面图（不再偏小），`ShaChi icon texture <id>: T_Icon_ShaqiWeapon_<art> (whiteF)`。
3. 游戏内切影之武装：应该没有“放大一下”（v1.3.42 已修，应保持）。
4. 若卡面大小仍不对：把日志 `ShaChi native icons` / `ShaChi icon texture` 行发回，下一版按真实纹理尺寸做缩放补偿。

### 6.12 v1.3.43 实测结果与 v1.3.44 修复（2026-11-22 21:52–21:54 日志）
- **已正确**：卡面大小（whiteF/T_Icon_* 完整卡面图）、切换影之武装不再放大。
- **新问题**：部分槽位选中后显示成别的武器图标。日志：`ShaChi icon texture YouLongTou: Icon_Hud_Weapon_ShengMuXieShan (whiteF)`、`ShaChi icon texture KuYeSiZhuChuan: Icon_Hud_ShaqiWeapon_YouLongTou (whiteF)`。
- **根因**：卡面缓存保存的是 **UObject 指针**；预加载的纹理在菜单打开前被引擎 GC 回收，之后同一内存地址被其它纹理复用，UE4SS 的 `valid()` 对此地址仍返回 true → 画出了别人的图标（名称也变成了别人的）。这是 UE4SS 长期持有 UObject 引用的经典陷阱。
- **v1.3.44 修复**：所有卡面来源（原生 whiteF/renderF、路径探测、选择器/原生控件拾取、一次性盘点）统一改为缓存 **asset path 字符串**（`/Game/.../T_Icon_ShaqiWeapon_<art>.<同名>`），绘制前用 `StaticFindObject/LoadAsset` 按路径重新取 UObject；UObject 只在同帧兜底使用。settle 时对探测失败项清空重试。

### 6.13 v1.3.44 验证清单
1. 重启看 `v1.3.44 loaded.`，日志 `ShaChi icon texture <武器>: T_Icon_ShaqiWeapon_<art> (whiteF)` 应逐一对上 id→art（不会再出现别人的图标名）。
2. 打开装备菜单，4 张卡面内容/大小是否正确；连续换装（选不同影之武装）几次，每次槽位显示的应是刚选的那把。
3. 切换影之武装：不应再“放大一下”。
4. 若仍有个别不对，抓 `ShaChi icon texture` 行 + 当时槽位分配（`Secondary slot N:`），日志里 id→纹理名能直接看出是否仍错位。

---

## 7. 开发工作流（新对话可直接照做）

1. 改代码（只改 Mods\pbz_combat_unlocked\Scripts\*.lua 或 README，不动游戏文件）。
2. 运行语法检查（见第 1 节命令），要求 ALL_OK。
3. 升版本（三处同步）：
   - main.lua 的 log("vX.Y.Z loaded.")；
   - README.md 标题、安装/日志中的版本引用；
   - README 顶部"版本历史"加一条（中文，说明根因/改动/风险）。
4. 备份新版本到 Mods\pbz_combat_unlocked-vX.Y.Z-backup（复制后删 enabled.txt）。
5. 让用户重启游戏测试；读 steam\ue4ss\UE4SS.log（按关键字精确 grep：ShaChi、CARRY、Switch dodge、vX.Y.Z loaded、崩溃/缺失日志）。
6. 用户确认后：同步到 OneDrive git 仓库并打 tag（git add -A、commit、git tag -a vX.Y.Z）。

---

## 8. 安全红线（UE4SS 本 build 踩过的坑，务必遵守）

1. 不要对未注册的 GameplayTag 调 asc:GetGameplayTagCount → 原生 TArray index out of range 崩溃（v1.3.28）；只对确定注册的 tag 调用。
2. 不要在 ForEach 里深层遍历未加载对象/结构（ActorConfig["Input Config"] 的映射表曾直接崩游戏，v1.3.27）；ForEach 回调内部必须再包 pcall。
3. 取值/格式化只对 IsValid() 通过的对象调用 GetClass/GetFName；否则只 tostring（safe_describe）。
4. SetBrushFromTexture 只能传真正的 UTexture2D；材质/图集代理会渲染成白块（v1.3.34）。
5. 不要在装备菜单/每帧高频做 FindAllOf 或重建 Slate brush（会卡顿，v1.3.34 已优化）。
6. 不 re-parent 输入路由的 widget（InputActionWidget 等）会硬崩；只改 RenderTransform/Visibility。
7. ESlateVisibility：Visible=0, Collapsed=1, Hidden=2, HitTestInvisible=3。
8. 游戏文件一律不写；状态只写 mod 自己的 Scripts 目录（loadout.ini、secondary-loadout.ini、state.json）。
9. 本 build 的 TextBlock 自建控件渲染不可靠（历史上白色方块问题）；目前仅 PureShachiNum 镜像是受控使用，若异常可回退原生数字 re-pin。
10. **不要对 `GetWeaponIconFindTable` 的返回值直接调 `valid()` / `:IsValid()`**（v1.3.39 四槽卡面全 FAILED 的根因）：该返回值不是普通 UObject，`IsValid` 调用会抛 Lua 错误、被 pcall 静默吞掉。find-table / soft 指针一律 pcall + 只用已验证的 `GetObjectID()` / `GetPathName()` 访问器。
11. **`FindAllOf("Texture2D")` 绝不能放在周期/重试路径**（v1.3.37/38 切换卡顿来源）；只允许"会话内限次的一次性兜底"，调用前先判断是否真的需要。
12. **UE4SS API 实测事实（v1.3.40 调研确认）**：`GetPathName` 根本没注册（调用必抛 `attempt to call a nil value (method 'GetPathName')`，v1.3.38 `ShaChi card folder` 从未打印就是它）；可用的是 `GetFullName`（含类名前缀，如 `Texture2D /Game/.../Name.Name`，取路径要先 match `/Game/...`）、`GetFName():ToString()`、`GetOuter()`。`LoadAsset` 返回 `(UObject, was_found, did_load)`，失败返回 truthy 的 invalid UObject 且 AssetRegistry 未就绪时可能 throw → 必须 pcall + IsValid。`TSoftObjectPtr`（find-table 返回值）只有 `GetWeakPtr/GetObjectID/...`，**没有 IsValid**。`FindAllOf` 是官方标注 very slow 的全 GObjects 扫描，不能进周期路径。`LoadAsset` 只能加载已 cook/挂载并登记进 AssetRegistry 的资产（未加载但已注册的可以直接加载）。`os.clock()` 可用；`ForEachFunction` 静态枚举 UClass 函数安全（v1.3.27 验证）但仍需 pcall。
13. **LoadAsset 探测不要放在菜单打开/换装路径**：本 build 一次失败 LoadAsset ≈28ms（v1.3.40 实测），每槽 20 次 = 0.57 秒/槽（用户感知“打开菜单卡 2 秒”）。路径探测只允许在游戏内预加载阶段做，并且每武器每会话限次（v1.3.41 起 ≤2 次）。
14. **原生取图接口（v1.3.41 使用，v1.3.42 改为 literal 调用）**：`GetWeaponRenderIconFindTable` / `GetWeaponWhiteIconFindTable` / `GetWeaponIconFindTable`（返回 soft 指针；第二参 bMainWeapon，影之武装传 false，传 true 对本 build 返回 nil）；`GetWeaponRenderIcon` / `GetWeaponIcon`（可能返回 UObject 或 soft，1 参/2 参都试）。soft 用 `GetObjectID():GetAssetPathName()`；UObject 只能 `IsA("Texture2D")` 判定（soft 上没有 IsValid）。全部 pcall。v1.3.42 起改为**字面量** `adapter.backpack:GetXxx(...)` 调用：动态 `adapter.backpack[name](...)` 在本 build 上全部返回空（v1.3.41 实测）。
15. **不要给切换中的 HUD 图标做 scale 动画**：用户把“切换后图标放大一下”当成卡顿；v1.3.42 起影之武装目标菱形 scale 恒 1.0，只用白闪/透明度表示切换。
16. **卡面纹理兜底思路（v1.3.42）**：直接读原生控件正在显示的纹理——选择器卡片 / 原生影之武装按钮的 `Image.Brush.ResourceObject`（`find_inner_icon` + `brush_texture`），比猜资产路径和猜接口签名可靠。`update_buttons` 在本 build 每帧不一定被调用，需要“每帧维护”的逻辑放 `adapter:update_equipment`。
17. **卡面纹理族（v1.3.43 实测确认）**：`/Game/PBZContent/UI/Hud/Art/Temp_Render/` 下有 `T_Icon_ShaqiWeapon_<art>`（完整卡面图，**卡面/选择器用这个**）和 `T_ShaqiWeapon_<art>`（3D 渲染缩略图，透明边距大，放进方形卡面会显小）。`whiteF` 接口返回 T_Icon_*，`renderF` 返回 T_*；`iconF` 是 45° HUD 图标。
18. **不要长期缓存 UObject 指针给卡面/图标用**（v1.3.44 实测）：纹理被 GC 回收后地址会被别的纹理复用，`valid()` 仍为 true → 显示成别的武器。缓存 **asset path 字符串**，每次使用前 `StaticFindObject/LoadAsset` 重新取。

---

## 9. 关键文件

| 文件 | 作用 |
|---|---|
| main.lua | 入口：配置校验、attach 各模块、每帧 poll 循环（版本号 log 在这里） |
| pbz.lua | 游戏对象适配：pawn/weapons/backpack/input、原生键检测、装备同步、HUD 数据发布 |
| compat_switch.lua | 主/影之武装切换驱动（原生能力触发、loader、冷却、循环键） |
| compat_combat.lua | 闪避取消切换、闪避兜底（retrigger + 直接激活 AdvancedDash）、CombatArt/SnakeDual 等移植功能 |
| compat_hud.lua | 自建双环 HUD、footer 精纯杀气、暗源漩涡/计数、特效迁移、Q 提示压制、动作相位采样；v1.3.40 起原生残留隐藏用控件缓存 + load_icon 缓存；v1.3.42 起影之武装切换不再改 scale（修“放大一下”） |
| compat_combo.lua | 行云流水连招继承（token 跟踪/快照/替换首击）+ 被动状态探针（PROBE 日志） |
| compat_equipment.lua | 装备界面 4+4 槽、鼠标交互、原生 picker、卡面 overlay 绘制/角度修复；v1.3.44 起卡面纹理解析：原生 whiteF(`T_Icon_ShaqiWeapon_*` 完整卡面) → renderF → 路径探测 → 选择器/原生控件 Brush 拾取；缓存 **asset path**（不长期持有 UObject），每次绘制按路径重新取纹理；settle/盘点/拾取在 `adapter:update_equipment` 每帧执行 |
| core.lua / config.lua / keybinds.lua / bridge.lua | 配置校验、默认配置、按键覆盖、写盘桥 |
| README.md | 功能说明 + 版本历史 + 配置表（改版必须同步） |

---

## 10. 新对话开场 Prompt 模板（可直接复制）

我在给《影之刃零 Phantom Blade Zero》（Steam 1.0.3 build 26367565，UE4SS 1195）做 Lua mod pbz_combat_unlocked，
mod 路径：C:\Program Files (x86)\Steam\steamapps\common\PBZ\platform\steam\ue4ss\Mods\pbz_combat_unlocked
游戏日志：...\steam\ue4ss\UE4SS.log（只改 mod 文件，绝不改游戏本体文件）

请先读：
1) Mod 的 README.md（功能+版本历史）
2) C:\Users\qiu_m\OneDrive\mods\pbz_combat_unlocked\DEVELOPMENT_STATUS.md（开发进度同步文档，含环境/历史/安全红线）

当前状态：v1.3.45 已部署（项目更名为 pbz_combat_unlocked，功能与 v1.3.44 完全一致）。
用户已确认全部修复：HUD 半透明紫色虚影、精纯杀气数字旋转/错位、影之武装切换“放大一下”、
行云流水连招继承（A/B/混合连招）、切武器闪避兜底、装备菜单影之武装卡面（大小正确/不串图）、打开菜单卡顿。
v1.3.45 仅更名 + README 重整；待重启确认新文件夹名能被 UE4SS 正常加载即可。
若继续开发：先读第 6 节（卡面纹理族/原生接口/已知陷阱）与第 8 节安全红线，改完按第 7 节工作流升版本/备份/实测。
OneDrive 仓库：C:\Users\qiu_m\OneDrive\mods\pbz_combat_unlocked（已提交 v1.3.45 + tag）。

---

*文档生成于 2026-11-22 21:15，更新于 2026-11-22 22:20（Asia/Shanghai），由 DeepSeek Harness 会话整理。*
