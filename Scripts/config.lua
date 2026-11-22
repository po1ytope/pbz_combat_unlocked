-- pbz_combat_unlocked. Edit with the game closed.
-- Customize every mod action in keybinds.lua (controller lexicon included).
-- Same Unreal button names for PS4/PS5, Xbox and Steam Input controllers.
-- v1.3: the game's own switch keys cycle the eight slots in order. Which keys
-- those are is read from the game itself: the player's remapped switch keys
-- (game Controls menu) come from Saved/EnhancedInputUserSettings.sav, and the
-- Enhanced Input mapping contexts are scanned as well. Gamepad D-pad Left /
-- Right stay available as extra cycle keys when detected. Use NativeSwitchKeys
-- below to force extra keys.
return {
    Enabled = true,
    Modifier = "Gamepad_LeftShoulder", -- L1 / LB
    -- Direction order used by the four slots (1=up 2=right 3=down 4=left, i.e.
    -- clockwise). v1.2 cycles through this order; the native switch keys are
    -- used, so these buttons are no longer bound directly to slots.
    Directions = {
        "Gamepad_DPad_Up", "Gamepad_DPad_Right",
        "Gamepad_DPad_Down", "Gamepad_DPad_Left",
    },
    -- Legacy direct-select keys. v1.2 removed them: keybinds.lua sets
    -- weapon_1..4 / secondary_1..4 to false, which overrides this table, so
    -- Enabled = true alone binds nothing. To add extra direct-select keys edit
    -- keybinds.lua (do not use the native switch keys - they cycle the slots).
    -- Unreal key names, e.g. F1, One, NumPadOne.
    Keyboard = { Enabled = false, Weapons = { "One", "Two", "Three", "Four" } },
    -- Extra keys that also trigger the slot cycle, on top of the auto-detected
    -- game bindings. The player's remapped switch keys from the game's own
    -- controls menu are read automatically from
    -- Saved/EnhancedInputUserSettings.sav; use this list only as an override
    -- (e.g. Main = { "ThumbMouseButton" }). Unreal key names.
    NativeSwitchKeys = { Main = {}, Secondary = {} },
    -- true: automatically read the player's switch keys from the game (save
    -- file + mapping contexts). Set false to use ONLY NativeSwitchKeys above
    -- (when that list is empty the keyboard One/Two + D-pad fallback is used).
    AutoSwitchKeys = true,
    -- Legacy: only used when direct slot shortcuts are explicitly re-enabled in
    -- keybinds.lua. The native sheath action (IA_ChangeArmed) is NOT touched by
    -- the mod; long-press sheathe behaviour depends on the game's own bindings.
    HoldToSheatheSeconds = 0.6,
    HoldToSheatheEnabled = true, -- false if you prefer a dedicated sheathe binding
    -- Automatically sheath after this many seconds out of combat; 0 disables.
    AutoSheatheAfterSeconds = 2,
    -- true: cycle all owned secondaries; false: switch only the equipped pair.
    CycleAllSecondaryWeapons = false,
    -- true: the dodge/backstep input cancels the weapon-switch animation for
    -- every weapon (some native switch attacks otherwise lock out dodge).
    DodgeCancelsSwitch = true,
    -- true: after a switch animation is cancelled by dodge, the next attack of
    -- the new weapon inherits the combo stage (行云流水-style combo carry).
    -- false: keep the native behaviour (the new weapon starts from stage 1).
    ComboCarry = true,
    -- true: keep weapon-switch cooldowns; false: remove them (main and secondary).
    -- v1.3.3 default: false -> main weapon can be switched at any time.
    WeaponSwitchCooldownEnabled = false,
    -- true: switching to any main weapon puts ALL other main weapons on cooldown,
    -- mirroring the native cooldown clock; false: native behavior (pairs only).
    -- While a weapon is cooling down, pressing another slot is ignored.
    WeaponSwitchCooldownAll = true,
    -- true: main-weapon switching consumes switch-energy pips (silent ignore
    -- when empty); pips recharge continuously. v1.3.3 default: false -> no
    -- energy gate either, so switching is truly instant/free.
    WeaponSwitchEnergy = false,
    -- Switch-energy pip capacity.
    WeaponSwitchEnergyMax = 2,
    -- Asymmetric recharge, seconds per pip. Pip 1 (0->1) refills slowly as
    -- the double-burst penalty; pip 2 (1->2) refills fast so sustained
    -- single-pip switching stays smooth.
    WeaponSwitchEnergyRecharge1 = 8,
    WeaponSwitchEnergyRecharge2 = 4,
    -- Slot order: 1=up, 2=right, 3=down, 4=left (clockwise on the HUD ring).
    -- Empty = automatic owned-weapon selection. The original equipment screen is
    -- used to assign the four weapons; the native switch key then cycles
    -- 1 -> 2 -> 3 -> 4 -> 1 (same for both rings).
    Weapons = { "", "", "", "" },
    -- Phantom Edges (ShaChi) slot order matches Directions.
    -- Empty = automatic owned-secondary selection.
    SecondarySlots = { "", "", "", "" },
    -- Weapons listed here show a purple (cast) level badge in the equipment
    -- screen; the game exposes no cast API for ShaChi weapons, so this list
    -- is manual.
    -- Cast list keyed by WEAPON ID: TieGongZhuQuanTao=拳套, ZhuoBiDun=臂盾,
    -- CaoOuSiXian=狮头, BrutalAxe=斧, JinGua=金瓜锤, DuYanGong=独眼弓.
    CastSecondaryWeapons = {
        TieGongZhuQuanTao = true, ZhuoBiDun = true, CaoOuSiXian = true, BrutalAxe = true,
        ShachiHook = true,
        JinGua = false, DuYanGong = false, TanLang = false,
    },
    -- Optional keyboard keys for the two medicine slots. v1.2 disables them in
    -- keybinds.lua (medicine_top/bottom = false); set those entries there AND
    -- Enabled = true here to use them. Default: native game medicine bindings.
    Medicine = { Enabled = false, Keys = { "Three", "Four" } },
    PollIntervalMs = 16,
    ShowMessages = true,
    Language = "en", -- en / fr (Unreal button names stay the same)
}
