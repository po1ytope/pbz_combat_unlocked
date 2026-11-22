-- Device-independent input state machine. No Unreal or OS dependency.
local M = {}

function M.validate(config)
    if type(config) ~= "table" then return nil, "config must return a table" end
    if type(config.Enabled) ~= "boolean" then return nil, "Enabled must be boolean" end
    if config.CycleAllSecondaryWeapons == nil then config.CycleAllSecondaryWeapons = false end
    if type(config.CycleAllSecondaryWeapons) ~= "boolean" then return nil, "CycleAllSecondaryWeapons must be boolean" end
    if config.WeaponSwitchCooldownEnabled == nil then config.WeaponSwitchCooldownEnabled = true end
    if type(config.WeaponSwitchCooldownEnabled) ~= "boolean" then return nil, "WeaponSwitchCooldownEnabled must be boolean" end
    if config.WeaponSwitchCooldownAll == nil then config.WeaponSwitchCooldownAll = false end
    if type(config.WeaponSwitchCooldownAll) ~= "boolean" then return nil, "WeaponSwitchCooldownAll must be boolean" end
    if config.WeaponSwitchEnergy == nil then config.WeaponSwitchEnergy = true end
    if type(config.WeaponSwitchEnergy) ~= "boolean" then return nil, "WeaponSwitchEnergy must be boolean" end
    if config.WeaponSwitchEnergyMax == nil then config.WeaponSwitchEnergyMax = 2 end
    if type(config.WeaponSwitchEnergyMax) ~= "number" or config.WeaponSwitchEnergyMax ~= config.WeaponSwitchEnergyMax
        or config.WeaponSwitchEnergyMax % 1 ~= 0 or config.WeaponSwitchEnergyMax < 1 or config.WeaponSwitchEnergyMax > 4 then
        return nil, "WeaponSwitchEnergyMax must be an integer from 1 to 4"
    end
    for _, key in ipairs({"WeaponSwitchEnergyRecharge1", "WeaponSwitchEnergyRecharge2"}) do
        if config[key] == nil then config[key] = key:match("Recharge1$") and 8 or 4 end
        if type(config[key]) ~= "number" or config[key] ~= config[key]
            or config[key] < 0.5 or config[key] > 120 then
            return nil, key.." must be between 0.5 and 120"
        end
    end
    if type(config.Modifier) ~= "string" or not config.Modifier:match("^Gamepad_[%w_]+$") then
        return nil, "Modifier must be an Unreal Gamepad key"
    end
    if type(config.Directions) ~= "table" or type(config.Weapons) ~= "table" then
        return nil, "Directions and Weapons must be tables"
    end
    local used = { [config.Modifier] = true }
    for i = 1, 4 do
        local key = config.Directions[i]
        if type(key) ~= "string" or not key:match("^Gamepad_[%w_]+$") or used[key] then
            return nil, "four distinct Gamepad direction keys are required"
        end
        used[key] = true
        if type(config.Weapons[i]) ~= "string" then return nil, "four weapon ID strings are required" end
    end
    if #config.Directions ~= 4 or #config.Weapons ~= 4 then return nil, "exactly four slots are required" end
    if type(config.PollIntervalMs) ~= "number" or config.PollIntervalMs % 1 ~= 0
        or config.PollIntervalMs < 8 or config.PollIntervalMs > 50 then
        return nil, "PollIntervalMs must be an integer from 8 to 50"
    end
    if type(config.ShowMessages) ~= "boolean" then return nil, "ShowMessages must be boolean" end
    if config.HoldToSheatheSeconds == nil then config.HoldToSheatheSeconds = 0.6 end
    if config.HoldToSheatheEnabled == nil then config.HoldToSheatheEnabled = true end
    if type(config.HoldToSheatheEnabled) ~= "boolean" then return nil, "HoldToSheatheEnabled must be boolean" end
    if config.AutoSheatheAfterSeconds == nil then config.AutoSheatheAfterSeconds = 2 end
    if type(config.AutoSheatheAfterSeconds) ~= "number" or config.AutoSheatheAfterSeconds ~= config.AutoSheatheAfterSeconds
        or config.AutoSheatheAfterSeconds < 0 or config.AutoSheatheAfterSeconds > 60 then
        return nil, "AutoSheatheAfterSeconds must be between 0 (disabled) and 60"
    end
    if type(config.HoldToSheatheSeconds) ~= "number" or config.HoldToSheatheSeconds ~= config.HoldToSheatheSeconds
        or config.HoldToSheatheSeconds < 0.2 or config.HoldToSheatheSeconds > 2 then
        return nil, "HoldToSheatheSeconds must be between 0.2 and 2"
    end
    if config.Keyboard == nil then config.Keyboard = {Enabled=true, Weapons={"F1","F2","F3","F4"}} end
    local keyboard = config.Keyboard
    if type(keyboard) ~= "table" or type(keyboard.Enabled) ~= "boolean"
        or type(keyboard.Weapons) ~= "table" or #keyboard.Weapons ~= 4 then
        return nil, "Keyboard requires Enabled and four Weapons keys"
    end
    local keyboard_used = {}
    for _, key in ipairs(keyboard.Weapons) do
        if type(key) ~= "string" or not key:match("^[%a][%w_]*$") or key:match("^Gamepad_")
            or keyboard_used[key] then return nil, "Invalid/duplicate keyboard key" end
        keyboard_used[key] = true
    end
    if config.DodgeCancelsSwitch == nil then config.DodgeCancelsSwitch = true end
    if type(config.DodgeCancelsSwitch) ~= "boolean" then return nil, "DodgeCancelsSwitch must be boolean" end
    if config.ComboCarry == nil then config.ComboCarry = true end
    if type(config.ComboCarry) ~= "boolean" then return nil, "ComboCarry must be boolean" end
    if config.AutoSwitchKeys == nil then config.AutoSwitchKeys = true end
    if type(config.AutoSwitchKeys) ~= "boolean" then return nil, "AutoSwitchKeys must be boolean" end
    if config.NativeSwitchKeys == nil then config.NativeSwitchKeys = { Main = {}, Secondary = {} } end
    if type(config.NativeSwitchKeys) ~= "table" then return nil, "NativeSwitchKeys must be a table" end
    for _, field in ipairs({"Main", "Secondary"}) do
        if config.NativeSwitchKeys[field] == nil then config.NativeSwitchKeys[field] = {} end
        if type(config.NativeSwitchKeys[field]) ~= "table" then
            return nil, "NativeSwitchKeys." .. field .. " must be a list"
        end
    end
    if config.SecondarySlots == nil then config.SecondarySlots = { "", "", "", "" } end
    if type(config.SecondarySlots) ~= "table" or #config.SecondarySlots ~= 4 then
        return nil, "SecondarySlots requires four weapon ID strings"
    end
    for i = 1, 4 do
        if type(config.SecondarySlots[i]) ~= "string" then return nil, "four secondary weapon ID strings are required" end
    end
    if config.Medicine == nil then config.Medicine = { Enabled = true, Keys = { "Three", "Four" } } end
    if type(config.Medicine) ~= "table" or type(config.Medicine.Enabled) ~= "boolean"
        or type(config.Medicine.Keys) ~= "table" or #config.Medicine.Keys ~= 2 then
        return nil, "Medicine requires Enabled and two keyboard keys"
    end
    for _, key in ipairs(config.Medicine.Keys) do
        if type(key) ~= "string" or not key:match("^[%a][%w_]*$") or key:match("^Gamepad_") then
            return nil, "Invalid medicine key"
        end
    end
    if config.Language ~= "fr" and config.Language ~= "en" then return nil, "Language must be fr or en" end
    if config.EditorChord == nil then config.EditorChord = {"Gamepad_LeftThumbstick", "Gamepad_RightThumbstick"} end
    if type(config.EditorChord) ~= "table" or #config.EditorChord ~= 2
        or config.EditorChord[1] == config.EditorChord[2] then return nil, "EditorChord requires two distinct buttons" end
    for _, key in ipairs(config.EditorChord) do
        if type(key) ~= "string" or not key:match("^Gamepad_[%w_]+$") then return nil, "Invalid EditorChord button" end
    end
    return config
end

-- Digital Unreal controller keys. Analog axes are deliberately not buttons.
local pad_keys = {}
for _, suffix in ipairs({"DPad_Up", "DPad_Right", "DPad_Down", "DPad_Left",
    "FaceButton_Bottom", "FaceButton_Right", "FaceButton_Left", "FaceButton_Top",
    "LeftShoulder", "RightShoulder", "LeftTrigger", "RightTrigger",
    "LeftThumbstick", "RightThumbstick", "Special_Left", "Special_Right"}) do
    pad_keys["Gamepad_" .. suffix] = true
end
local actions = {"weapon_1", "weapon_2", "weapon_3", "weapon_4", "secondary_1",
    "secondary_2", "secondary_3", "secondary_4", "medicine_top",
    "medicine_bottom", "secondary_previous", "secondary_next", "sheathe",
    "switch_mode", "diagnostic"}

-- Each action has alternative chords. Prefix buttons go before the trigger.
-- Missing/"default" entries inherit the player's existing config.lua settings.
function M.bindings(config, overrides)
    if type(overrides) ~= "table" then return nil, "keybinds.lua must return a table" end
    local defaults = {sheathe={}, diagnostic={{"F7"}}, switch_mode={{"F6"}}}
    for i=1,4 do
        defaults["weapon_" .. i] = {{config.Directions[i]}}
        if config.Keyboard.Enabled then
            table.insert(defaults["weapon_" .. i], {config.Keyboard.Weapons[i]})
        end
        -- LB/L1 + D-pad direction selects Phantom Edge slot i directly.
        defaults["secondary_" .. i] = {{config.Modifier, config.Directions[i]}}
    end
    if config.Medicine.Enabled then
        defaults["medicine_top"] = {{config.Medicine.Keys[1]}}
        defaults["medicine_bottom"] = {{config.Medicine.Keys[2]}}
    else
        defaults["medicine_top"], defaults["medicine_bottom"] = false, false
    end
    -- LB/L1 + the full D-pad cross now selects secondary slots 1-4 directly.
    -- Cycle navigation stays available through keybinds.lua overrides.
    defaults["secondary_next"], defaults["secondary_previous"] = false, false
    for action in pairs(overrides) do
        -- Ignore the retired inventory option in existing personal keybind files.
        if defaults[action] == nil and action ~= "inventory_toggle" then return nil, "Unknown binding action: " .. tostring(action) end
    end
    local result, signatures, seen_keys = {entries={}, keys={}, reserved={}, hints={}}, {}, {}
    for _, action in ipairs(actions) do
        local chords = overrides[action]
        if chords == nil or chords == "default" then chords = defaults[action] end
        if chords == false then chords = {} end
        if type(chords) ~= "table" then return nil, action .. ": use {{\"Key\"}}, false or \"default\"" end
        local n = #chords
        for index in pairs(chords) do
            if type(index) ~= "number" or index % 1 ~= 0 or index < 1 or index > n then
                return nil, action .. ": alternatives must be a list"
            end
        end
        for _, chord in ipairs(chords) do
            if type(chord) ~= "table" or #chord < 1 or #chord > 4 then
                return nil, action .. ": each chord requires 1 to 4 buttons"
            end
            local keys, used, ordered = {}, {}, {}
            for index in pairs(chord) do
                if type(index) ~= "number" or index % 1 ~= 0 or index < 1 or index > #chord then
                    return nil, action .. ": chord buttons must be a list"
                end
            end
            for _, key in ipairs(chord) do
                if type(key) ~= "string" or not key:match("^[%a][%w_]*$")
                    or (key:match("^Gamepad_") and not pad_keys[key]) or used[key] then
                    return nil, action .. ": invalid/duplicate button " .. tostring(key)
                end
                keys[#keys+1], used[key], ordered[#ordered+1] = key, true, key
            end
            table.sort(ordered)
            local signature = table.concat(ordered, "+")
            if signatures[signature] then
                return nil, action .. ": chord already used by " .. signatures[signature]
            end
            signatures[signature]=action
            result.entries[#result.entries+1] = {action=action, keys=keys, set=used,
                trigger=keys[#keys], weapon=action:match("^weapon_[1-4]$") ~= nil}
            for _, key in ipairs(keys) do
                if not seen_keys[key] then result.keys[#result.keys+1], seen_keys[key] = key, true end
            end
            -- Only reserve controller triggers for the known native switch/heal
            -- actions. Arbitrary attacks/navigation remain the player's settings.
            if action ~= "diagnostic" and pad_keys[keys[#keys]] then result.reserved[keys[#keys]] = true end
        end
    end
    -- Precompute subset precedence once; no sorting/allocation of chords per poll.
    for i, entry in ipairs(result.entries) do
        entry.supersets = {}
        for j, other in ipairs(result.entries) do
            if i ~= j and #other.keys > #entry.keys then
                local subset = true
                for key in pairs(entry.set) do if not other.set[key] then subset = false; break end end
                if subset then entry.supersets[#entry.supersets+1] = j end
            end
        end
    end
    for _, action in ipairs({"medicine_top", "medicine_bottom", "secondary_next"}) do
        local labels = {}
        for _, entry in ipairs(result.entries) do
            if entry.action == action then labels[#labels+1] = table.concat(entry.keys, "+") end
        end
        result.hints[action] = table.concat(labels, "|")
    end
    return result
end

-- One command at a time. Release shortcuts after menus/ambiguous input.
-- A longer chord wins over its plain button, and adding a modifier late cannot
-- turn a held weapon shortcut into a heal. Diagnostic input also works in menus.
function M.bound_input(state, bindings, down, allowed, now, threshold, hold_enabled)
    local active, trigger_down = {}, false
    for i, entry in ipairs(bindings.entries) do
        local held = true
        for _, key in ipairs(entry.keys) do if not down[key] then held = false; break end end
        active[i] = held and (allowed or entry.action=="diagnostic")
        if entry.action ~= "diagnostic" and down[entry.trigger] then trigger_down = true end
    end
    local selected, count, diagnostic = nil, 0, false
    for i, entry in ipairs(bindings.entries) do
        if not down[entry.trigger] then
            state.ready = state.ready or {}; state.ready[i] = true
        end
        if active[i] then
            local suppressed = false
            for _, j in ipairs(entry.supersets) do if active[j] then suppressed = true; break end end
            if not suppressed then
                if entry.action == "diagnostic" then
                    if state.ready and state.ready[i] and not state.previous[entry.trigger] then diagnostic = true end
                else count, selected = count+1, i end
            end
        end
    end
    if not allowed then state.armed, state.press = false, nil
    elseif not trigger_down then state.armed = true end
    local command
    if allowed and count > 1 then
        state.armed, state.press = false, nil
    elseif allowed and state.press then
        local press, entry = state.press, bindings.entries[state.press.index]
        if now < press.started or (count == 1 and selected ~= press.index)
            or (count == 0 and trigger_down) then
            state.press, state.armed = nil, false
        elseif not down[entry.trigger] then
            state.press = nil
            if not press.held then command = (hold_enabled and now-press.started >= threshold) and "sheathe" or entry.action end
        elseif hold_enabled and not press.held and now-press.started >= threshold then
            press.held, command = true, "sheathe"
        end
    elseif allowed and state.armed and count == 1 then
        local entry = bindings.entries[selected]
        if not state.previous[entry.trigger] then
            if entry.weapon then state.press = {index=selected, started=now, held=false}
            else command = entry.action end
        end
    end
    state.previous = down
    return command, diagnostic
end

-- Assignment editor: up/down selects a slot, left/right cycles owned weapons.
-- Choosing an already assigned weapon swaps the two slots.
function M.edit(slots, selected, owned, direction)
    if direction == 1 then return (selected + 2) % 4 + 1 end
    if direction == 3 then return selected % 4 + 1 end
    if (direction ~= 2 and direction ~= 4) or #owned == 0 then return selected end
    local current = 0
    for i, id in ipairs(owned) do if id == slots[selected] then current = i; break end end
    local next_index
    if current == 0 then next_index = direction == 2 and 1 or #owned
    else next_index = (current - 1 + (direction == 2 and 1 or -1)) % #owned + 1 end
    local target, previous = owned[next_index], slots[selected]
    for i = 1, 4 do if i ~= selected and slots[i] == target then slots[i] = previous; break end end
    slots[selected] = target
    return selected
end

function M.new()
    return { previous = {}, armed = false }
end

-- First frame after menu/loading/disconnect: require all directions released.
-- Pressing L1 after a direction never turns a weapon switch into a heal.
function M.step(state, down, modifier, allowed)
    local count, selected = 0, nil
    for i = 1, 4 do
        if down[i] then count, selected = count + 1, i end
    end
    if not allowed then state.armed = false end
    if allowed and count == 0 then state.armed = true end
    local command
    if allowed and state.armed and count == 1 and not state.previous[selected] then
        if modifier then
            command = ({ "medicine_top", "secondary_next", "medicine_bottom", "secondary_previous" })[selected]
        else
            command = "weapon_" .. selected
        end
    end
    -- Ignore ambiguous diagonals until the whole cross is released.
    if count > 1 then state.armed = false end
    state.previous = { down[1] == true, down[2] == true, down[3] == true, down[4] == true }
    return command
end

-- Weapon taps commit on release; a hold sheathes once and consumes the release.
-- Shifted medicine/secondary commands remain immediate and never become holds.
function M.weapon_input(state, down, modifier, allowed, now, threshold)
    local command = M.step(state, down, modifier, allowed)
    if not allowed then state.press = nil; return nil end
    local count, selected = 0, nil
    for i=1,4 do if down[i] then count, selected = count+1, i end end
    local press = state.press
    if press then
        if now < press.started or modifier or count > 1 or (count == 1 and selected ~= press.slot) then
            state.press, state.armed = nil, false
            return nil
        end
        if count == 0 then
            state.press = nil
            if press.held then return nil end
            return now - press.started >= threshold and "sheathe" or ("weapon_" .. press.slot)
        end
        if not press.held and now - press.started >= threshold then
            press.held = true
            return "sheathe"
        end
        return nil
    end
    if command and command:match("^weapon_[1-4]$") then
        state.press = {slot=selected, started=now, held=false}
        return nil
    end
    return command
end

-- Stable automatic order: equipped weapons first, then remaining owned IDs.
-- Explicit but missing/unowned IDs leave an empty slot instead of silently
-- replacing the requested weapon. No weapon is granted or unlocked.
function M.slots(configured, owned, equipped)
    local owned_set, candidates, seen, result, reserved = {}, {}, {}, {}, {}
    for _, id in ipairs(owned) do owned_set[id] = true end
    for i = 1, 4 do
        local id = configured[i]
        if id ~= "" then reserved[id] = true end
    end
    local function add(id)
        if id and owned_set[id] and not seen[id] and not reserved[id] then
            candidates[#candidates + 1], seen[id] = id, true
        end
    end
    for _, id in ipairs(equipped) do add(id) end
    local sorted = {}
    for id in pairs(owned_set) do sorted[#sorted + 1] = id end
    table.sort(sorted)
    for _, id in ipairs(sorted) do add(id) end
    local next_id = 1
    for i = 1, 4 do
        local id = configured[i]
        if id ~= "" then
            result[i] = owned_set[id] and id or false
        else
            result[i] = candidates[next_id] or false
            next_id = next_id + 1
        end
    end
    return result
end

-- Native equipment has two slots. Keep a currently equipped target; otherwise
-- replace the inactive slot and switch to it through the game's own functions.
function M.plan(target, equipped, current)
    if not target or target == "" then return nil end
    for i, id in ipairs(equipped) do
        if id == target then return { index = i - 1, replace = false } end
    end
    if #equipped ~= 2 or (current ~= 0 and current ~= 1) then return nil end
    return { index = 1 - current, replace = true }
end

return M
