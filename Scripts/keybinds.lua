-- pbz_combat_unlocked / REASSIGN BUTTONS
-- Edit with the game CLOSED, save, then restart.
-- "default" = inherit the existing controls from config.lua.
-- {{"Key"}} = one button. false = disable this action's added shortcut.
-- {{"Modifier", "Key"}} = chord: hold the first button before pressing the last.
-- {{"Gamepad_FaceButton_Top"}, {"F3"}} = Y / Triangle OR F3.
-- Every action can use controller buttons AND/OR keyboard shortcuts.
-- Each full chord must be unique. Longer chords take priority over plain buttons.
-- Native attacks, dodge, jump, etc. are still set in the GAME'S controls menu.
-- Rebind any conflicting native action there (e.g. if you bind a mod action to Y).
-- Medicine captions follow these bindings; the four diamond positions stay fixed.
--
-- v1.3 KEY SCHEME
--   * The 1/2/3/4/5/6/7/8 direct slot shortcuts are REMOVED (see false below).
--   * The game's own switch keys cycle the slots in order 1 -> 2 -> 3 -> 4 -> 1.
--     The mod reads the player's remapped switch keys from the game's own
--     Controls menu (Saved/EnhancedInputUserSettings.sav) plus the Enhanced
--     Input mapping contexts, so the keys actually shown in game are used.
--   * If no key can be detected at all, keyboard One/Two and gamepad D-pad
--     Left/Right are used as a safety fallback. config.lua NativeSwitchKeys
--     can force extra keys.
--   * Rebinding in game is picked up after returning to combat; the new key
--     replaces the old profile key in the cycle set.
--   * Rows below are for EXTRA shortcuts only: do not bind them to the native
--     switch keys, or one press will do two things.
--   * F6 still switches pacing mode and F7 writes a diagnostic report.
--
-- CONTROLLER BUTTON LEXICON (exact Unreal names; keep capitals):
-- Xbox             PlayStation         Unreal
-- A                Cross               Gamepad_FaceButton_Bottom
-- B                Circle              Gamepad_FaceButton_Right
-- X                Square              Gamepad_FaceButton_Left
-- Y                Triangle            Gamepad_FaceButton_Top
-- LB               L1                  Gamepad_LeftShoulder
-- RB               R1                  Gamepad_RightShoulder
-- LT               L2                  Gamepad_LeftTrigger
-- RT               R2                  Gamepad_RightTrigger
-- Left stick click L3                  Gamepad_LeftThumbstick
-- Right stick click R3                 Gamepad_RightThumbstick
-- View / Back      Share / Create      Gamepad_Special_Left
-- Menu / Start     Options             Gamepad_Special_Right
-- D-pad up         D-pad up            Gamepad_DPad_Up
-- D-pad right      D-pad right         Gamepad_DPad_Right
-- D-pad down       D-pad down          Gamepad_DPad_Down
-- D-pad left       D-pad left          Gamepad_DPad_Left
-- Steam Input can change which virtual button reaches the game.
-- Keyboard examples: F1..F12, A..Z, One..Nine, Zero, NumPadOne, SpaceBar,
-- Tab, LeftShift, RightShift, LeftControl, RightControl, LeftAlt, RightAlt.
-- Do not use analog axis names.
return {
    -- Main weapons: direct slot shortcuts removed. The native switch key cycles.
    weapon_1 = false,
    weapon_2 = false,
    weapon_3 = false,
    weapon_4 = false,

    -- Healing items. v1.2 keeps the native game medicine bindings; to use the
    -- mod's own keys instead, set config.lua Medicine.Enabled = true AND change
    -- these two entries to chords (false overrides the config.lua defaults).
    medicine_top = false,
    medicine_bottom = false,

    -- Phantom Edges: direct slot shortcuts removed. The native shadow-arm
    -- switch key cycles the four configured slots.
    -- Slot contents are configured in config.lua SecondarySlots.
    secondary_1 = false,
    secondary_2 = false,
    secondary_3 = false,
    secondary_4 = false,

    -- Optional non-native cycle keys (no default; the native keys above already
    -- cycle). Example:
    -- secondary_next = {{"Gamepad_LeftShoulder", "Gamepad_RightShoulder"}},

    -- Optional immediate sheathe (no default button). The game's own
    -- hold-to-sheathe action (IA_ChangeArmed) is left untouched; the mod's old
    -- hold-a-slot-key sheathe is gone with the direct slot keys.
    sheathe = "default",

    -- Toggle weapon-switch pacing between MOD energy mode and NATIVE pair
    -- cooldowns (default F6; false disables it). Session-only: restarting the
    -- game returns to the config.lua settings.
    switch_mode = "default",

    -- Write a diagnostic report to the log (default F7; false disables it)
    diagnostic = "default",
}
