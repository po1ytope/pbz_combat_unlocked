-- Adapter for reflected functions observed in Steam build 26266538.
-- Does not use memory offsets, cheats, inventory grants, or OS-specific input.
local M = {}
local UEHelpers = require("UEHelpers")
local Bridge = require("bridge")
local function valid(o) return o ~= nil and o:IsValid() end
local function same(a, b)
    return valid(a) and valid(b) and a:GetAddress() == b:GetAddress()
end
local function get(o)
    if o == nil then return nil end
    local ok, value = pcall(function() return o:get() end)
    return ok and value or o
end
local function name(o)
    o = get(o)
    if type(o) == "string" then return o end
    return o:ToString()
end
local function array(a)
    local result = {}
    a:ForEach(function(_, value) result[#result + 1] = get(value) end)
    return result
end
local function names(a)
    local result = {}
    for _, value in ipairs(array(a)) do result[#result + 1] = name(value) end
    return result
end
local function find_in_world(class_name, world)
    for _, object in ipairs(FindAllOf(class_name) or {}) do
        if valid(object) and same(object:GetWorld(), world) then return object end
    end
end
local function find_router(pc)
    -- A local-player subsystem belongs to LocalPlayer, not to UWorld. UE4SS's
    -- generic GetWorld walks the Outer chain and cannot locate this subsystem.
    for _, router in ipairs(FindAllOf("PBZUIActionRouterBase") or {}) do
        if valid(router) and same(router:GetOuter(), pc.Player) then return router end
    end
end
local function find(path)
    local object = StaticFindObject(path)
    if not valid(object) then error("Missing game object: " .. path) end
    return object
end

-- v1.2 native cycle support ---------------------------------------------------
-- The game's own weapon-switch / shadow-arm-switch actions are repurposed as
-- "next slot" buttons. Their live Enhanced Input mappings are discovered during
-- prepare() and unmapped in memory so the native pair-toggle cannot fire; the
-- physical keys are then polled by poll_cycles(). Nothing is written to disk.
local function switch_kind(action_name)
    if type(action_name) ~= "string" then return nil end
    local lower = action_name:lower()
    -- A switch/change verb is MANDATORY. IA_ShadowArm is the "use shadow arm"
    -- skill (usually F), NOT the switch action: matching it would unmap the
    -- skill and repurpose its key as a Phantom-Edge cycle. Same for IA_Guard,
    -- IA_HeavyAttack, IA_UseTopItem, IA_ChangeArmed, etc.
    if not (lower:find("switch", 1, true) or lower:find("change", 1, true)) then return nil end
    if lower:find("shadow", 1, true) or lower:find("shachi", 1, true)
        or lower:find("shaqi", 1, true) or lower:find("secondary", 1, true) then
        return "secondary"
    end
    if lower:find("weapon", 1, true) then
        return "main"
    end
end

-- Analog axes are not buttons; everything else (keyboard/mouse/gamepad) can be
-- polled with IsInputKeyDown.
local function pollable_key(key)
    if type(key) ~= "string" or key == "" or key == "None" then return false end
    if key:find("Axis", 1, true) then return false end
    if key:find("MouseX", 1, true) or key:find("MouseY", 1, true) or key:find("Mouse2D", 1, true) then return false end
    -- Gamepad sticks/touch axes are analog: never digital-poll them.
    if key:match("^Gamepad_%w*[XY]$") or key:match("^Gamepad_%w*%d+[XY]$") then return false end
    if key:find("Stick", 1, true) or key:find("Tilt", 1, true) or key:find("Touch", 1, true) then return false end
    return true
end

function M.new(config, log)
    return setmetatable({config = config, log = log, removed = {}, keys = {}, slots = {},
        secondary_slots = {}, request_serial = 0, secondary_serial = 0, secondary_revision = 0, prepared = false,
        cycle_keys = {main = {}, secondary = {}}, detected_keys = {main = {}, secondary = {}},
        profile_keys = {main = {}, secondary = {}}, profile_checked_at = 0, cycle_signature = nil,
        cycle_logged = {}, cycle_prev = {}, profile_logged = {},
        removed_seen = {}, last_main_slot = nil, last_secondary_slot = nil,
        switch_window_until = nil, last_physical_main = nil, last_physical_secondary = nil,
        native_leak_count = 0}, {__index = M})
end

function M:refresh()
    local pc = UEHelpers.GetPlayerController()
    if not valid(pc) then return false end
    local pawn = pc.Pawn
    if not valid(pawn) then return false end
    local world = pc:GetWorld()
    if not same(self.pc, pc) or not same(self.pawn, pawn) or not valid(self.backpack) then
        self.pc, self.pawn = pc, pawn
        self.input_generation = (self.input_generation or 0) + 1
        pcall(Bridge.resolve)
        self.backpack = find_in_world("PBZBackPackSubsystem", world)
        self.router = find_router(pc)
        local input_utils = find("/Script/SGameInputSystem.Default__SGameInputUtils")
        self.input = input_utils:GetSGameInputComponent(pawn)
        if not valid(self.input) then
            self.input = input_utils:GetSGameInputComponent(pc)
        end
        self.weapons = pawn:GetComponentByClass(find("/Script/SGameCombatSystem.CharacterWeaponsComponent"))
        self.request_slot, self.request_kind, self.deferred_slot, self.prepared = nil, nil, nil, false
        self.seen_contexts, self.context_audit_cursor = nil, 0
        self.session_slots, self.session_secondary = nil, nil
        self.secondary_slots = {}
        self.last_publish, self.assignment_revision = nil, nil
        self.secondary_token, self.secondary_pending, self.secondary_issued = nil, nil, nil
        self.secondary_flight = nil
        self.secondary_animation = nil
        for id in pairs(self.cycle_prev or {}) do self.cycle_prev[id] = true end
        self.last_main_slot, self.last_secondary_slot = nil, nil
        self.last_physical_main, self.last_physical_secondary = nil, nil
        self.switch_window_until, self.native_leak_count = nil, 0
    end
    if not valid(self.backpack) or not valid(self.router) or not valid(self.input) or not valid(self.weapons) then
        -- Find a router that was created after the pawn (fail closed until then).
        self.router = find_router(pc)
        return false
    end
    return true
end

function M:allowed()
    if not valid(self.pc) or not valid(self.pawn) or not valid(self.router) or not valid(self.backpack) then
        return false
    end
    return not self.pc:IsPaused() and not self.router:IsMenuInputModeUI()
        and not self.router:IsTutorialInputProcessorActive()
        and self.pawn:IsPlayingInGameWorld() and not self.pawn:IsCharacterFrozen()
        and not self.pc:IsMoveInputIgnored() and not self.pc:IsLookInputIgnored()
        and not self.backpack:HasForcedWeaponLoadout()
        and not self.backpack:HasEquippedWeaponsSnapshot()
end

function M:alive()
    return valid(self.pc) and valid(self.pawn) and valid(self.backpack)
        and valid(self.router) and valid(self.input) and valid(self.weapons)
end

function M:read()
    local down = {}
    for i, key in ipairs(self.config.Directions) do
        down[i] = self.pc:IsInputKeyDown({KeyName = FName(key)})
    end
    return down, self.pc:IsInputKeyDown({KeyName = FName(self.config.Modifier)})
end

function M:read_keyboard()
    local down = {}
    if self.config.Keyboard.Enabled then
        for i, key in ipairs(self.config.Keyboard.Weapons) do
            down[i] = self.pc:IsInputKeyDown({KeyName = FName(key)})
        end
    end
    return down
end

function M:read_bindings(bindings)
    local down = {}
    for _, key in ipairs(bindings.keys) do
        if not self.keys[key] then self.keys[key] = {KeyName=FName(key)} end
        down[key] = self.pc:IsInputKeyDown(self.keys[key]) == true
    end
    return down
end

-- Native switch keys -> one "next slot" command per fresh press. Key states are
-- tracked even when input is not allowed (menus/transitions), so a key held
-- through a menu never fires a stray switch the moment gameplay resumes.
function M:poll_cycles(enabled)
    local pc = self.pc
    if not valid(pc) then
        -- Cannot read any key: treat every known key as already held so the
        -- first frame after a transition/respawn cannot fire a stray switch.
        for id in pairs(self.cycle_prev or {}) do self.cycle_prev[id] = true end
        return nil
    end
    self.cycle_prev = self.cycle_prev or {}
    local pressed
    for kind, set in pairs(self.cycle_keys or {}) do
        for key in pairs(set) do
            local cached = self.keys[key]
            if not cached then cached = {KeyName=FName(key)}; self.keys[key] = cached end
            local down = pc:IsInputKeyDown(cached) == true
            local id = kind .. ":" .. key
            if down and not self.cycle_prev[id] and enabled and pressed ~= "main" then
                pressed = kind
            end
            self.cycle_prev[id] = down
        end
    end
    if not enabled then return nil end
    if pressed == "main" then return "weapon_next" end
    if pressed == "secondary" then return "secondary_next" end
end

-- v1.3: the game lets the player rebind the switch actions in its own controls
-- menu. Those remaps are stored in Saved/EnhancedInputUserSettings.sav and are
-- NOT necessarily reflected in the InputMappingContext objects seen above (the
-- game's custom input layer reads them directly), so read them from the save.
-- Read-only file access; nothing is written outside the mod folder.
local function valid_key_name(key)
    return type(key) == "string" and #key >= 1 and #key <= 48
        and key:match("^[A-Za-z][A-Za-z0-9_]*$") ~= nil
        and key ~= "None" and not key:find("Profile", 1, true)
        and not key:find("Property", 1, true)
end

function M:read_profile_switch_keys()
    self.profile_checked_at = os.time()
    local result = {main = {}, secondary = {}}
    local directory
    pcall(function()
        if Bridge.project_saved_directory then directory = Bridge.project_saved_directory() end
    end)
    if not directory then
        if not self.profile_warned_dir then
            self.profile_warned_dir = true
            self.log("Player key profile: game Saved directory unavailable; using mapping-context keys")
        end
        return nil
    end
    local path = directory .. "EnhancedInputUserSettings.sav"
    local file = io.open(path, "rb")
    if not file then
        if not self.profile_warned_file then
            self.profile_warned_file = true
            self.log("Player key profile: save not readable at " .. tostring(path))
        end
        return nil
    end
    local ok_size, size = pcall(function() return file:seek("end") end)
    pcall(function() file:seek("set", 0) end)
    local limit = (ok_size and type(size) == "number" and size > 0 and size <= 262144) and size or 262144
    local ok_read, data = pcall(file.read, file, limit)
    file:close()
    -- A partial read (the game may be writing the save at this moment) must
    -- never clear known keys: bail out and keep the previous profile.
    if not ok_read or type(data) ~= "string" or #data < 64 or data:sub(1, 4) ~= "GVAS" then
        if not self.profile_warned_read then
            self.profile_warned_read = true
            self.log("Player key profile: save read incomplete; keeping previous keys")
        end
        return nil
    end
    if ok_size and type(size) == "number" and #data ~= size then
        if not self.profile_warned_read then
            self.profile_warned_read = true
            self.log("Player key profile: save changed while reading; keeping previous keys")
        end
        return nil
    end
    -- Extract printable ASCII runs (FString/FName payloads). 1-character keys
    -- such as "F"/"Q" are valid rebinds, so single-char runs are kept too (a
    -- stray length-prefix byte can appear as a token, but only 1-letter
    -- alphanumeric tokens directly after a switch action can become keys).
    local tokens, current = {}, {}
    local function flush()
        if #current > 0 then tokens[#tokens + 1] = table.concat(current) end
        current = {}
    end
    for i = 1, #data do
        local byte = data:byte(i)
        if byte >= 33 and byte <= 126 then
            current[#current + 1] = string.char(byte)
        else
            flush()
        end
    end
    flush()
    local function is_profile_id(token)
        return type(token) == "string"
            and (token:match("^PBZ%.KeyProfile%.") ~= nil
                or token:match("^InputUserSettings%.Profiles%.") ~= nil)
    end
    local class_token = "/Script/EnhancedInput.EnhancedPlayerMappableKeyProfile"
    -- Profile blocks serialize as: <class token> <object name> <mapping rows>
    -- <profile identifier>. Associate rows with their own identifier so rows of
    -- inactive profiles can never leak into the cycle keys.
    local blocks, block, saw_class = {}, nil, false
    for i = 1, #tokens do
        local token = tokens[i]
        if token == class_token then
            saw_class = true
            block = {}
        elseif block and is_profile_id(token) then
            blocks[token] = block
            block = nil
        elseif block then
            block[#block + 1] = token
        end
    end
    local active
    for i = 1, #tokens - 2 do
        if tokens[i] == "CurrentProfileIdentifierString" and tokens[i + 1] == "StrProperty" then
            active = tokens[i + 2]
            break
        end
    end
    local rows
    if saw_class then
        rows = (active and blocks[active]) or {}
    else
        -- Unknown layout: scan everything rather than losing detection entirely.
        rows = tokens
        if not self.profile_layout_warned then
            self.profile_layout_warned = true
            self.log("Player key profile layout not recognised; scanning whole save")
        end
    end
    for i = 1, #rows - 1 do
        local kind = switch_kind(rows[i])
        local key = rows[i + 1]
        if kind and valid_key_name(key) then
            if pollable_key(key) then
                if not result[kind][key] then
                    result[kind][key] = true
                    local label = kind .. ":" .. rows[i] .. ":" .. key
                    if not self.profile_logged[label] then
                        self.profile_logged[label] = true
                        self.log("Player profile switch mapping: " .. rows[i] .. " -> " .. key)
                    end
                end
            else
                local label = "axis:" .. key
                if not self.profile_logged[label] then
                    self.profile_logged[label] = true
                    self.log("Player profile switch key not pollable (axis/chord): "
                        .. tostring(rows[i]) .. " -> " .. tostring(key))
                end
            end
        end
    end
    -- The file was read completely: replace the cached keys even when the active
    -- profile currently has none (reset to defaults), so a stale rebind cannot
    -- keep cycling forever.
    self.profile_keys = result
    if next(result.main) == nil and next(result.secondary) == nil then
        if not self.profile_warned_empty then
            self.profile_warned_empty = true
            self.log("Player key profile: no switch mappings in save; using mapping-context keys")
        end
    end
    return result
end

-- Rebuild the polled key set: manual config keys + player-profile keys (the
-- keys shown in the game's own controls menu) + mapping-context keys. When the
-- player profile provides keys, keyboard defaults found in the mapping
-- contexts are dropped (they are usually stale build defaults, e.g. 1/2, which
-- the player does not actually use); gamepad/mouse detected keys are kept.
function M:rebuild_cycle_keys(force)
    local auto = self.config.AutoSwitchKeys ~= false
    -- Re-read the game's key-profile save on every forced pass (menu return,
    -- session start) so a rebind in the controls menu takes effect immediately.
    -- The file is a few KB; normal gameplay passes never touch it.
    if auto and force then
        local ok, problem = pcall(function() self:read_profile_switch_keys() end)
        if not ok and not self.profile_warned_error then
            self.profile_warned_error = true
            self.log("Player key profile: read error; using mapping-context keys: " .. tostring(problem))
        end
    end
    local function keyboard_like(key)
        return not (key:match("^Gamepad_") or key:find("Mouse", 1, true) or key:find("Thumb", 1, true))
    end
    local manual = type(self.config.NativeSwitchKeys) == "table" and self.config.NativeSwitchKeys or {}
    local function label_of(kind)
        return kind == "main" and "main-weapon" or "Phantom Edge"
    end
    local built = {}
    for _, kind in ipairs({"main", "secondary"}) do
        local final = {}
        local function add(key)
            if valid_key_name(key) then final[key] = true end
        end
        local list = manual[kind == "main" and "Main" or "Secondary"]
        if type(list) == "table" then
            for _, key in ipairs(list) do add(key) end
        end
        local profile = auto and self.profile_keys[kind] or {}
        local has_profile = next(profile) ~= nil
        if has_profile then
            for key in pairs(profile) do add(key) end
            for key in pairs(self.detected_keys[kind]) do
                if not keyboard_like(key) then add(key) end
            end
        elseif auto then
            for key in pairs(self.detected_keys[kind]) do add(key) end
        end
        if next(final) == nil then
            local fallback = kind == "main" and {"One", "Gamepad_DPad_Left"} or {"Two", "Gamepad_DPad_Right"}
            for _, key in ipairs(fallback) do add(key) end
            local label = "fallback:" .. kind
            if not self.cycle_logged[label] then
                self.cycle_logged[label] = true
                self.log("No switch key detected; fallback " .. label_of(kind)
                    .. " cycle keys: " .. table.concat(fallback, ", "))
            end
        end
        built[kind] = final
    end
    local parts = {}
    for _, kind in ipairs({"main", "secondary"}) do
        local keys = {}
        for key in pairs(built[kind]) do keys[#keys + 1] = key end
        table.sort(keys)
        parts[#parts + 1] = kind .. "=" .. (#keys > 0 and table.concat(keys, "|") or "NONE")
    end
    local signature = table.concat(parts, ";")
    if signature ~= self.cycle_signature then
        self.cycle_signature = signature
        self.cycle_keys = built
        -- A key discovered while held must not fire a switch immediately.
        for kind, set in pairs(built) do
            for key in pairs(set) do
                local id = kind .. ":" .. key
                if self.cycle_prev[id] == nil then self.cycle_prev[id] = true end
            end
        end
        for _, kind in ipairs({"main", "secondary"}) do
            local keys = {}
            for key in pairs(built[kind]) do keys[#keys + 1] = key end
            table.sort(keys)
            self.log("Cycle keys (" .. label_of(kind) .. "): " .. (#keys > 0 and table.concat(keys, ", ") or "NONE"))
        end
    end
end

function M:input_time()
    if not valid(self.clock) then self.clock = find("/Script/Engine.Default__GameplayStatics") end
    return self.clock:GetTimeSeconds(self.pawn)
end

function M:status()
    local parts = {}
    for _, key in ipairs({"pc", "pawn", "backpack", "router", "input", "weapons"}) do
        parts[#parts + 1] = key .. "=" .. tostring(valid(self[key]))
    end
    return table.concat(parts, " ")
end

function M:owned(main)
    main = main ~= false
    local result = {}
    local infos = self.backpack[main and "MainWeaponInfos" or "ShaqiWeaponInfos"]
    infos:ForEach(function(key)
        local id = name(key)
        if id ~= "" and id ~= "None" and self.backpack:HasWeapon(FName(id), main) then result[#result + 1] = id end
    end)
    return result
end

function M:equipment() return names(self.backpack.MainWeapons) end

local action_paths = {
    medicine_top = "/Game/PBZContent/Input/InputActions/IA_UseTopItem.IA_UseTopItem",
    medicine_bottom = "/Game/PBZContent/Input/InputActions/IA_UseBottomItem.IA_UseBottomItem",
}
local gameplay_actions = {
    IA_ChangeWeapon = true, IA_ChangingWeapon = true, IA_ChangeShachiWeapon = true,
    IA_ChangeArmed = true, IA_UseTopItem = true, IA_UseBottomItem = true, IA_YaoHuLu = true,
}

-- Remove only the configured direction keys from the game's gameplay actions.
-- UI navigation actions, keyboard bindings, triggers and other buttons remain.
-- All changes are in memory; the on-disk input save is never written by the mod.
function M:prepare(force)
    if force then self:sync_options() end
    if not self.actions then
        self.actions = {}
        for command, path in pairs(action_paths) do self.actions[command] = find(path) end
    end
    self.detected_keys = self.detected_keys or {main = {}, secondary = {}}
    self.profile_keys = self.profile_keys or {main = {}, secondary = {}}
    self.cycle_keys = self.cycle_keys or {main = {}, secondary = {}}
    self.cycle_logged = self.cycle_logged or {}
    self.cycle_prev = self.cycle_prev or {}
    local reserved, affected, removals, unmapped = {}, {}, {}, {}
    for key in pairs(self.binding_reservations or {}) do reserved[key] = true end
    if not self.binding_reservations then
        for _, key in ipairs(self.config.Directions) do reserved[key] = true end
    end
    local contexts = FindAllOf("InputMappingContext") or {}
    local live, candidates = {}, {}
    self.seen_contexts = self.seen_contexts or {}
    for _, context in ipairs(contexts) do
        if valid(context) then
            local full_name = context:GetFullName()
            if not full_name:find("Default__", 1, true) then
                local address = context:GetAddress()
                live[address] = full_name
                candidates[#candidates + 1] = {context=context, address=address, name=full_name}
            end
        end
    end
    local audit = #candidates > 0 and ((self.context_audit_cursor or 0) % #candidates + 1) or 0
    self.context_audit_cursor = audit
    for index, candidate in ipairs(candidates) do
        -- Discover new contexts immediately, but spread existing mapping
        -- audits over successive checks instead of rescanning all at once.
        local context = candidate.context
        if force or self.seen_contexts[candidate.address] ~= candidate.name or index == audit then
            local function collect(mappings)
                mappings:ForEach(function(_, raw)
                    local mapping = get(raw)
                    local action = mapping.Action
                    if not valid(action) then return end
                    local action_name = action:GetFName():ToString()
                    local kind = switch_kind(action_name)
                    local watched = kind ~= nil or gameplay_actions[action_name] == true
                    if not watched then return end
                    local key = mapping.Key and name(mapping.Key.KeyName) or nil
                    if not key then return end
                    if kind then
                        -- Game's own switch / shadow-arm switch: the native
                        -- mapping is ALWAYS removed so the pair toggle can never
                        -- run behind the mod's back. Digital keys are polled as
                        -- "next slot" buttons; axes/chords cannot be polled, so
                        -- they are dropped (rebind them in the game's controls
                        -- menu if needed - the new key is detected next time).
                        local modifiers = array(mapping.Modifiers)
                        local cycle = pollable_key(key) and #modifiers == 0
                        if not cycle then
                            local label = "dropped:" .. kind .. ":" .. key
                            if not self.cycle_logged[label] then
                                self.cycle_logged[label] = true
                                self.log("Native switch mapping dropped (not pollable): "
                                    .. action_name .. " " .. tostring(key))
                            end
                        end
                        local signature = context:GetAddress() .. "|" .. action:GetAddress() .. "|" .. key
                        if not unmapped[signature] then
                            unmapped[signature] = true
                            removals[#removals + 1] = {context = context, action = action, key = key,
                                triggers = array(mapping.Triggers), modifiers = modifiers,
                                kind = kind, cycle = cycle}
                            local map_label = "map:" .. kind .. ":" .. action_name .. ":" .. key
                            if not self.cycle_logged[map_label] then
                                self.cycle_logged[map_label] = true
                                self.log("Native switch mapping reserved: " .. action_name .. " -> " .. key)
                            end
                        end
                    elseif gameplay_actions[action_name] and reserved[key] then
                        removals[#removals + 1] = {context = context, action = action, key = key,
                            triggers = array(mapping.Triggers), modifiers = array(mapping.Modifiers)}
                    end
                end)
            end
            local ok = pcall(function() collect(context.Mappings) end)
            -- UE5.7 also exposes DefaultKeyMappings, used by newer contexts.
            local ok_default = pcall(function() collect(context.DefaultKeyMappings.Mappings) end)
            if not ok and not ok_default then error("Cannot inspect input context " .. context:GetFullName()) end
            self.seen_contexts[candidate.address] = candidate.name
        end
    end
    for address in pairs(self.seen_contexts) do
        if not live[address] then self.seen_contexts[address] = nil end
    end
    self.removed_seen = self.removed_seen or {}
    local function label_of(kind)
        return kind == "main" and "main-weapon" or "Phantom Edge"
    end
    for _, item in ipairs(removals) do
        -- A single failed unmap must never abort the whole prepare().
        local ok = pcall(function() item.context:UnmapKey(item.action, {KeyName = FName(item.key)}) end)
        if ok then
            affected[item.context] = true
            -- Register the key only AFTER the native mapping is really gone,
            -- otherwise a failed unmap would make the key cycle AND toggle the
            -- native pair (double switch).
            if item.cycle then
                local keys = self.detected_keys[item.kind]
                if not keys[item.key] then
                    keys[item.key] = true
                    -- A key discovered while already held must not fire at once.
                    self.cycle_prev[item.kind .. ":" .. item.key] = true
                end
                local label = "detected:" .. item.kind .. ":" .. item.key
                if not self.cycle_logged[label] then
                    self.cycle_logged[label] = true
                    self.log("Native " .. label_of(item.kind) .. " switch key detected: " .. item.key)
                end
            end
            local signature = item.context:GetAddress() .. "|" .. item.action:GetAddress() .. "|" .. item.key
            if not self.removed_seen[signature] then
                self.removed_seen[signature] = true
                self.removed[#self.removed + 1] = item
            end
        elseif not self.unmap_failed then
            self.unmap_failed = true
            self.log("Could not unmap native switch key: " .. tostring(item.key))
        end
    end
    -- Combine manual config keys, the player's rebinds from the game's controls
    -- menu, and the keys discovered in the mapping contexts. Must run after the
    -- unmaps above so detected_keys only holds keys whose native mapping is gone.
    self:rebuild_cycle_keys(force)
    local library = find("/Script/EnhancedInput.Default__EnhancedInputLibrary")
    for context in pairs(affected) do
        pcall(function() library:RequestRebuildControlMappingsUsingContext(context, true) end)
    end
    self.prepared = true
    if not self.diag_done then
        self.diag_done = true
        pcall(function()
            local library = find("/Script/GameplayAbilities.Default__AbilitySystemBlueprintLibrary")
            local asc = valid(library) and library:GetAbilitySystemComponent(self.pawn)
            -- 1) ability classes currently loaded (reveals combos/retention abilities)
            local seen = {}
            local count = 0
            for _, ability in ipairs(FindAllOf("GameplayAbility") or {}) do
                if count >= 160 then break end
                if valid(ability) then
                    local okn, name = pcall(function() return ability:GetClass():GetFName():ToString() end)
                    if okn and name and not seen[name] then
                        seen[name] = true
                        count = count + 1
                        self.log("DIAG ability: " .. name)
                    end
                end
            end
            -- 2) weapon component properties + functions
            if valid(self.weapons) then
                pcall(function()
                    self.weapons:GetClass():ForEachProperty(function(prop)
                        local name = prop:GetFName():ToString()
                        if name:find("Combo") or name:find("Chain") or name:find("Flow")
                            or name:find("Attack") or name:find("Switch") or name:find("Keep") then
                            self.log("DIAG weapons property: " .. name)
                        end
                    end)
                end)
                pcall(function()
                    self.weapons:GetClass():ForEachFunction(function(fn)
                        local name = fn:GetFName():ToString()
                        if name:find("Combo") or name:find("Chain") or name:find("Flow")
                            or name:find("Attack") or name:find("Switch") or name:find("Keep") then
                            self.log("DIAG weapons function: " .. name)
                        end
                    end)
                end)
            end
            -- 3) current weapon config object properties (runtime-patchable flags)
            pcall(function()
                local id = self:active_id()
                local data = self.backpack:GetMainWeaponTableData(FName(id))
                local path = data.WeaponConfig:GetObjectID():GetAssetPathName():ToString()
                local config = find(path)
                if valid(config) then
                    self.log("DIAG weapon config: " .. tostring(path))
                    config:GetClass():ForEachProperty(function(prop)
                        local name = prop:GetFName():ToString()
                        self.log("DIAG config property: " .. name)
                    end)
                end
            end)
            -- 4) gameplay tags owned by the player (talent tags)
            if valid(asc) then
                pcall(function()
                    asc.GameplayTagCountMap:ForEach(function(key, value)
                        local tag = key
                        pcall(function() if key.get then tag = key:get() end end)
                        local name
                        pcall(function() name = tag.TagName:ToString() end)
                        if not name then pcall(function() name = tag:ToString() end) end
                        if name then self.log("DIAG tag: " .. name) end
                    end)
                end)
            end
        end)
    end
    if #removals > 0 then self.log("Native switch mappings reserved this scan: " .. #removals) end
    self:refresh_slots()
    return true
end

-- v1.3.16 one-shot: locate the combo-retention ("行云流水") runtime state.
function M:dump_diag2()
    local library = StaticFindObject("/Script/GameplayAbilities.Default__AbilitySystemBlueprintLibrary")
    local asc = valid(library) and library:GetAbilitySystemComponent(self.pawn)
    if valid(asc) then
        pcall(function()
            local ok, specs = pcall(function() return asc:GetActivatableAbilities() end)
            if ok and specs then
                specs:ForEach(function(_, ref)
                    local spec = ref
                    pcall(function() if ref.get then spec = ref:get() end end)
                    local class, name
                    pcall(function() class = spec.Ability:get() end)
                    pcall(function() name = class:GetFName():ToString() end)
                    if name then self.log("DIAG2 granted: " .. name) end
                end)
            end
        end)
        pcall(function()
            local container = asc.ActivatableAbilities
            if container and container.Items then
                container.Items:ForEach(function(_, ref)
                    local spec = ref
                    pcall(function() if ref.get then spec = ref:get() end end)
                    local class, name
                    pcall(function() class = spec.Ability:get() end)
                    pcall(function() name = class:GetFName():ToString() end)
                    if name then self.log("DIAG2 granted: " .. name) end
                end)
            end
        end)
        pcall(function()
            local count = 0
            asc.GameplayTagCountMap:ForEach(function(key)
                local tag = key
                pcall(function() if key.get then tag = key:get() end end)
                local name
                pcall(function() name = tag.TagName:ToString() end)
                if not name then pcall(function() name = tostring(tag) end) end
                if name and count < 100 then
                    count = count + 1
                    self.log("DIAG2 tag: " .. name)
                end
            end)
        end)
    end
    pcall(function()
        for _, comp in ipairs(FindAllOf("ActorComponent") or {}) do
            if valid(comp) then
                local okc, cls = pcall(function() return comp:GetClass():GetFName():ToString() end)
                if okc and cls and (cls:find("Combat") or cls:find("Hun") or cls:find("Weapon")
                    or cls:find("Action") or cls:find("Chain")) then
                    local oko, owner = pcall(function() return comp:GetOwner() end)
                    if oko and valid(owner) and same(owner, self.pawn) then
                        self.log("DIAG2 component: " .. cls)
                        pcall(function()
                            comp:GetClass():ForEachProperty(function(prop)
                                local n = prop:GetFName():ToString()
                                if n:find("Combo") or n:find("Attack") or n:find("Index")
                                    or n:find("Chain") or n:find("Flow") or n:find("Switch") then
                                    self.log("DIAG2 component property " .. cls .. ": " .. n)
                                end
                            end)
                        end)
                    end
                end
            end
        end
    end)
    pcall(function()
        local id = self:active_id()
        local data = self.backpack:GetMainWeaponTableData(FName(id))
        local path = data.WeaponConfig:GetObjectID():GetAssetPathName():ToString()
        local config = StaticFindObject(path)
        if valid(config) then
            local combos = config["Weapon Combos"]
            if combos then
                pcall(function() self.log("DIAG2 WeaponCombos count: " .. tostring(#combos)) end)
                local count = 0
                pcall(function()
                    combos:ForEach(function(_, ref)
                        if count >= 6 then return end
                        count = count + 1
                        local entry
                        pcall(function() entry = ref:get() end)
                        local text
                        pcall(function() text = tostring(entry) end)
                        self.log("DIAG2 combo entry " .. count .. ": " .. tostring(text))
                    end)
                end)
            end
        end
    end)
    -- v1.3.22: full reflection dump of chain/weapon components (no keyword
    -- filter) and talent/combo ability classes, to locate the combo state.
    pcall(function()
        local seen = {}
        for _, comp in ipairs(FindAllOf("ActorComponent") or {}) do
            if valid(comp) then
                local okc, cls = pcall(function() return comp:GetClass():GetFName():ToString() end)
                if okc and cls and (cls:find("Chain") or cls:find("Weapon")) and not seen[cls] then
                    local oko, owner = pcall(function() return comp:GetOwner() end)
                    if oko and valid(owner) and same(owner, self.pawn) then
                        seen[cls] = true
                        self.log("DIAG3 component: " .. cls)
                        pcall(function()
                            comp:GetClass():ForEachProperty(function(prop)
                                self.log("DIAG3 property " .. cls .. ": "
                                    .. prop:GetFName():ToString())
                            end)
                        end)
                        pcall(function()
                            comp:GetClass():ForEachFunction(function(fn)
                                self.log("DIAG3 function " .. cls .. ": "
                                    .. fn:GetFName():ToString())
                            end)
                        end)
                    end
                end
            end
        end
    end)
    pcall(function()
        local seen, count = {}, 0
        for _, ability in ipairs(FindAllOf("GameplayAbility") or {}) do
            if count >= 400 then break end
            if valid(ability) then
                local okn, name = pcall(function() return ability:GetClass():GetFName():ToString() end)
                if okn and name and not seen[name] then
                    seen[name] = true
                    if name:find("Talent") or name:find("Combo") or name:find("Flow")
                        or name:find("Keep") or name:find("Chain") then
                        count = count + 1
                        self.log("DIAG3 ability: " .. name)
                    end
                end
            end
        end
    end)
    -- v1.3.23: anim instance variables are the usual home of the combo index;
    -- RuntimeWeaponData may also hold the per-weapon attack state.
    pcall(function()
        local mesh = self.pawn.GetMesh and self.pawn:GetMesh() or nil
        local anim = valid(mesh) and mesh:GetAnimInstance() or nil
        if valid(anim) then
            local cls
            pcall(function() cls = anim:GetClass():GetFName():ToString() end)
            self.log("DIAG4 anim: " .. tostring(cls))
            pcall(function()
                anim:GetClass():ForEachProperty(function(prop)
                    self.log("DIAG4 anim property: " .. prop:GetFName():ToString())
                end)
            end)
            pcall(function()
                anim:GetClass():ForEachFunction(function(fn)
                    local n = fn:GetFName():ToString()
                    if n:find("Combo") or n:find("Attack") or n:find("Index")
                        or n:find("Chain") or n:find("Flow") then
                        self.log("DIAG4 anim function: " .. n)
                    end
                end)
            end)
        end
    end)
    pcall(function()
        local pawn_class
        pcall(function() pawn_class = self.pawn:GetClass() end)
        if valid(pawn_class) then
            pawn_class:ForEachProperty(function(prop)
                local n = prop:GetFName():ToString()
                if n:find("Combo") or n:find("Attack") or n:find("Index")
                    or n:find("Chain") or n:find("Flow") or n:find("Weapon") then
                    self.log("DIAG4 pawn property: " .. n)
                end
            end)
        end
    end)
    pcall(function()
        local data = self.weapons and self.weapons.RuntimeWeaponData
        if data then
            local text
            pcall(function() text = tostring(data) end)
            self.log("DIAG4 RuntimeWeaponData: " .. tostring(text))
            local okc, cls = pcall(function() return data:GetClass() end)
            if okc and valid(cls) then
                pcall(function()
                    cls:ForEachProperty(function(prop)
                        self.log("DIAG4 runtime property: " .. prop:GetFName():ToString())
                    end)
                end)
            else
                self.log("DIAG4 RuntimeWeaponData class read failed")
            end
        end
    end)
    -- v1.3.24: the combo index usually lives on the animation instance; find the
    -- player's anim instance via the mesh property or FindAllOf("AnimInstance").
    pcall(function()
        local anim
        local mesh
        pcall(function() mesh = self.pawn.Mesh end)
        if valid(mesh) then
            pcall(function() anim = mesh:GetAnimInstance() end)
        end
        if not valid(anim) then
            for _, candidate in ipairs(FindAllOf("AnimInstance") or {}) do
                if valid(candidate) then
                    local oko, owner = pcall(function() return candidate:GetOwningActor() end)
                    if oko and valid(owner) and same(owner, self.pawn) then
                        anim = candidate
                        break
                    end
                end
            end
        end
        if valid(anim) then
            local cls
            pcall(function() cls = anim:GetClass():GetFName():ToString() end)
            self.log("DIAG5 anim: " .. tostring(cls))
            pcall(function()
                anim:GetClass():ForEachProperty(function(prop)
                    self.log("DIAG5 anim property: " .. prop:GetFName():ToString())
                end)
            end)
        else
            self.log("DIAG5 anim instance not found")
        end
    end)
    pcall(function()
        local data = self.weapons and self.weapons.RuntimeWeaponData
        if data and data.ForEach then
            local count = 0
            data:ForEach(function(key, value)
                if count >= 40 then return end
                count = count + 1
                local k, v
                pcall(function() k = tostring(key) end)
                pcall(function() v = tostring(value) end)
                self.log("DIAG5 runtime key: " .. tostring(k) .. " value: " .. tostring(v))
            end)
        end
    end)
    -- v1.3.25: player config object + one attack-ability class often expose the
    -- combo progression / talent flags.
    pcall(function()
        for _, prop_name in ipairs({"ActorConfig", "GlobalConfig"}) do
            local cfg = self.weapons and self.weapons[prop_name]
            if cfg then
                local okc, cls = pcall(function() return cfg:GetClass():GetFName():ToString() end)
                self.log("DIAG6 config " .. prop_name .. ": " .. tostring(cls))
                pcall(function()
                    cfg:GetClass():ForEachProperty(function(prop)
                        self.log("DIAG6 " .. prop_name .. " property: "
                            .. prop:GetFName():ToString())
                    end)
                end)
            end
        end
    end)
    pcall(function()
        local library = StaticFindObject(
            "/Script/GameplayAbilities.Default__AbilitySystemBlueprintLibrary")
        local asc = valid(library) and library:GetAbilitySystemComponent(self.pawn)
        if not valid(asc) then return end
        local container = {}
        local ok, result = pcall(function() return asc:GetOwnedGameplayTags(container) end)
        self.log("DIAG6 tags call ok=" .. tostring(ok) .. " result=" .. tostring(result)
            .. " container=" .. tostring(container))
        if type(container) == "table" then
            for key, value in pairs(container) do
                self.log("DIAG6 tag key=" .. tostring(key) .. " value=" .. tostring(value))
            end
        end
    end)
    pcall(function()
        local classes = {"GA_Hun_YanYueDao_A_C", "GA_Hun_ZiMingJian_New_SWT_C"}
        for _, class_name in ipairs(classes) do
            for _, ability in ipairs(FindAllOf(class_name) or {}) do
                if valid(ability) then
                    pcall(function()
                        ability:GetClass():ForEachProperty(function(prop)
                            local n = prop:GetFName():ToString()
                            if n:find("Combo") or n:find("Index") or n:find("Step")
                                or n:find("Chain") or n:find("Next") or n:find("State") then
                                self.log("DIAG6 ability property " .. class_name .. ": " .. n)
                            end
                        end)
                    end)
                    break
                end
            end
        end
    end)
    -- v1.3.26: global combat config (combo windows / keep-combo flags) and the
    -- actor config ability/tag lists (how the 行云流水 talent is represented).
    pcall(function()
        local global = self.weapons and self.weapons.GlobalConfig
        local combat = global and global["Combat Config"]
        if combat then
            local cls
            pcall(function() cls = combat:GetClass():GetFName():ToString() end)
            self.log("DIAG7 combat config: " .. tostring(cls))
            pcall(function()
                combat:GetClass():ForEachProperty(function(prop)
                    local n = prop:GetFName():ToString()
                    self.log("DIAG7 combat property: " .. n)
                    local ok, value = pcall(function() return combat[n] end)
                    if ok and value ~= nil then
                        local text
                        pcall(function() text = tostring(value) end)
                        if text and #text < 120 then
                            self.log("DIAG7 combat value " .. n .. " = " .. text)
                        end
                    end
                end)
            end)
        end
    end)
    pcall(function()
        local actor = self.weapons and self.weapons.ActorConfig
        if not actor then return end
        local function dump_array(label, array)
            if not array then return end
            local count = 0
            pcall(function()
                array:ForEach(function(_, ref)
                    if count >= 80 then return end
                    count = count + 1
                    local one, two
                    pcall(function() one = tostring(ref) end)
                    pcall(function() two = tostring(ref:get()) end)
                    self.log("DIAG7 " .. label .. ": " .. tostring(one) .. " / " .. tostring(two))
                end)
            end)
        end
        dump_array("initial tag", actor["InitialTags"])
        dump_array("passive ability", actor["Passive Abilities"])
        dump_array("passive effect", actor["Passive GameplayEffects"])
        dump_array("ability", actor["Abilities"])
    end)
end

function M:sync_options()
    local options=Bridge.read_settings()
    if not options then return false end
    local changed=false
    for key,value in pairs(options) do
        if self.config[key]~=value then self.config[key]=value;changed=true end
    end
    if changed then self.log("In-game mod settings applied") end
    return changed
end

function M:refresh_slots()
    -- Keep auto-assigned slots stable until a new pawn/save is loaded.
    if self.session_slots == nil then
        local owned = self:owned()
        -- Wait for the inventory to finish loading before fixing auto slots.
        if #owned == 0 then return end
        local configured = {table.unpack(self.config.Weapons)}
        local ok, saved = pcall(require, "loadout")
        if ok and type(saved) == "table" and type(saved.Weapons) == "table" then
            for i = 1, 4 do
                if configured[i] == "" and type(saved.Weapons[i]) == "string" then configured[i] = saved.Weapons[i] end
            end
        end
        self.session_slots = require("core").slots(configured, owned, self:equipment())
        self.slots = self.session_slots
        -- Restoring the saved layout is not a new inventory equip action.
        self:sync_assignments(true)
        self:report()
    end
    -- Phantom Edge slots: locked once per pawn, like the main weapon slots.
    if self.session_secondary == nil then
        local owned_secondary = self:owned(false)
        if #owned_secondary > 0 then
            local configured_secondary = {table.unpack(self.config.SecondarySlots)}
            local saved_ok, saved_secondary = pcall(Bridge.read_secondary_loadout)
            if saved_ok and type(saved_secondary) == "table" then
                for i = 1, 4 do
                    if configured_secondary[i] == "" and type(saved_secondary[i]) == "string" then
                        configured_secondary[i] = saved_secondary[i]
                    end
                end
            end
            self.session_secondary = require("core").slots(
                configured_secondary, owned_secondary, names(self.backpack.ShaqiWeapons))
            self.secondary_slots = self.session_secondary
            for i = 1, 4 do
                self.log("Secondary slot " .. i .. ": " .. tostring(self.secondary_slots[i] or "EMPTY"))
            end
        end
    end
end

-- Equipment-menu assignment for a Phantom Edge slot. Purely bookkeeping: the
-- native ShaChi pair is only touched when the player selects the slot in
-- gameplay, unlike main weapons where the menu equips immediately.
function M:assign_secondary(slot, id)
    if not self.session_secondary then return false end
    if id and (type(id) ~= "string" or not id:match("^[A-Za-z0-9_]+$")
        or not self.backpack:HasWeapon(FName(id), false)) then return false end
    local next_slots = {}
    for index = 1, 4 do
        next_slots[index] = self.secondary_slots[index]
        if id and next_slots[index] == id and index ~= slot then
            next_slots[index] = self.secondary_slots[slot] or false
        end
    end
    next_slots[slot] = id or false
    local revision = math.max(os.time()*1000, (self.secondary_revision or 0) + 1)
    local lines = {}
    for index = 1, 4 do lines[index] = index .. "=" .. (next_slots[index] or "") end
    lines[5] = "revision=" .. string.format("%.0f", revision)
    -- v1.2: apply in memory first -- the HUD repaint must never depend on the
    -- loadout file being writable. Persistence is best-effort.
    local persisted = false
    if Bridge.directory then
        local file = io.open(Bridge.directory .. "secondary-loadout.ini", "w")
        if file then
            local written = file:write(table.concat(lines, "\n") .. "\n")
            local closed = file:close()
            persisted = (written and closed) and true or false
        end
    end
    self.secondary_slots, self.session_secondary, self.secondary_revision = next_slots, next_slots, revision
    -- A menu-time ShaChi replacement changes the physical pair natively; mark
    -- the window so pbz.publish() does not report it as a double switch.
    pcall(function() self.switch_window_until = self:input_time() + 5 end)
    self.log((persisted and "Secondary slot assignment saved: " or "Secondary slot assignment applied (loadout file unavailable): ")
        .. slot .. " = " .. (id or "EMPTY"))
    return true
end

function M:sync_assignments(initial_load)
    if not self.session_slots then return end
    -- If the last in-memory assignment could not be persisted, the file on disk
    -- is stale: syncing from it would revert the fresh assignment (and undo the
    -- icon refresh). Keep the in-memory slots until a save succeeds again.
    if self.assignment_persisted == false then return end
    local slots, revision = Bridge.read()
    if not slots or revision == self.assignment_revision then return end
    local seen = {}
    for i = 1, 4 do
        local id = slots[i]
        if id and (seen[id] or not self.backpack:HasWeapon(FName(id), true)) then
            self.log("Native UI assignment rejected: duplicate/unowned weapon")
            return
        end
        if id then seen[id] = true end
    end
    -- A later removal must cancel an earlier menu replacement, otherwise its
    -- empty slot is retried every frame when gameplay resumes.
    self.deferred_slot = nil
    if self.request_kind == "weapon" and self.request_slot
        and self.slots[self.request_slot] ~= slots[self.request_slot] then
        self.request_slot, self.request_kind = nil, nil
    end
    if not initial_load then
        local active = self:active_id()
        for i = 1, 4 do
            if self.slots[i] == active and self.slots[i] ~= slots[i] and slots[i] then self.deferred_slot = i end
        end
    end
    self.slots, self.session_slots, self.assignment_revision = slots, slots, revision
    self.log("Assignments synchronized from the original equipment menu")
end

function M:active_id()
    -- The backpack selection can precede the physical animation. The HUD must
    -- follow the weapon component, which owns the actual held weapon index.
    local index = self.weapons:GetCurrentWeaponIndex({TagName = FName("Weapon.Slot.Main")}, false)
    return self:equipment()[index + 1] or ""
end

local function secondary_tag()
    return {TagName=FName("Weapon.Slot.ShaChi")}
end

function M:current_secondary_index()
    if self.weapons.GetCurrentWeaponIndex then
        local current = self.weapons:GetCurrentWeaponIndex(secondary_tag(),false)
        if current == 0 or current == 1 then return current end
    end
    return self.backpack:GetCurrentShaqiWeaponIndex()
end

function M:sync_secondary_index()
    local index = self:current_secondary_index()
    if self.weapons.GetCurrentWeaponIndex and (index == 0 or index == 1) and self.backpack:GetCurrentShaqiWeaponIndex() ~= index
        and not self.weapons:IsInWeaponTransition() then
        local pending = self.weapons:GetCurrentWeaponIndex(secondary_tag(),true)
        if pending ~= 1-index then self.backpack:SetCurrentWeaponByIndex(index,false) end
    end
    return index
end

function M:secondary_can_wait()
    if not self:alive() then return false end
    return not self.pc:IsPaused() and not self.router:IsMenuInputModeUI()
        and not self.router:IsTutorialInputProcessorActive()
        and self.pawn:IsPlayingInGameWorld()
        and not self.backpack:HasForcedWeaponLoadout() and not self.backpack:HasEquippedWeaponsSnapshot()
end

function M:publish()
    if not self.session_slots then return end
    local active = self:active_id()
    local secondary_index = self:current_secondary_index()
    local secondary_id = names(self.backpack.ShaqiWeapons)[secondary_index + 1] or "None"
    -- Double-switch diagnostic: if the physical weapon changes while the mod is
    -- not performing a switch, the game's own (player-profile) switch input is
    -- still live next to the mod's cycle. Log it (capped) so it can be reported.
    local now = self:input_time()
    local in_window = self.switch_window_until and now < self.switch_window_until
    if not in_window and self.last_physical_main ~= nil and active ~= self.last_physical_main then
        self.native_leak_count = (self.native_leak_count or 0) + 1
        if self.native_leak_count <= 5 then
            self.log("WARNING: unexpected main-weapon switch " .. tostring(self.last_physical_main)
                .. " -> " .. tostring(active) .. " (native switch input may still be active)")
        end
    end
    if not in_window and self.last_physical_secondary ~= nil and secondary_id ~= self.last_physical_secondary then
        self.native_leak_count = (self.native_leak_count or 0) + 1
        if self.native_leak_count <= 5 then
            self.log("WARNING: unexpected Phantom Edge switch " .. tostring(self.last_physical_secondary)
                .. " -> " .. tostring(secondary_id) .. " (native switch input may still be active)")
        end
    end
    self.last_physical_main, self.last_physical_secondary = active, secondary_id
    if secondary_id ~= self.last_secondary then
        self.last_secondary = secondary_id
        self.log("Actual secondary selected: " .. secondary_id)
    end
    local content = Bridge.encode(self.slots, active, self.assignment_revision,
        self:allowed(), self.request_serial, self.request_slot, self.request_kind, self.config.AutoSheatheAfterSeconds,
        self.secondary_token, self.secondary_direction, self.secondary_issued, self.binding_hints,
        self.config.CycleAllSecondaryWeapons, self.config.WeaponSwitchCooldownEnabled, self.secondary_animation)
    if content ~= self.last_publish and Bridge.write(content) then self.last_publish = content end
end

function M:report()
    local owned = self:owned()
    table.sort(owned)
    self.log("Owned weapon IDs: " .. table.concat(owned, ", "))
    for i = 1, 4 do self.log("Slot " .. i .. ": " .. tostring(self.slots[i] or "EMPTY")) end
    for i = 1, 4 do
        self.log("Phantom Edge slot " .. i .. ": " .. tostring(self.secondary_slots[i] or "EMPTY"))
    end
    for _, kind in ipairs({"main", "secondary"}) do
        local keys = {}
        for key in pairs((self.cycle_keys or {})[kind] or {}) do keys[#keys + 1] = key end
        table.sort(keys)
        self.log("Cycle keys (" .. kind .. "): " .. (#keys > 0 and table.concat(keys, ", ") or "NONE"))
    end
end

function M:notify(message)
    self.log(message)
    if not self.config.ShowMessages then return end
    pcall(function()
        find("/Script/Engine.Default__KismetSystemLibrary"):PrintString(self.pawn, "pbz_combat_unlocked: " .. message,
            true, false, {R = 0.85, G = 0.8, B = 0.6, A = 1}, 2, FName("pbz_combat_unlocked"))
    end)
end

function M:dispatch(command)
    if not self:allowed() then return false end
    if command == "sheathe" then
        self.request_serial = self.request_serial + 1
        self.request_slot, self.request_kind = 0, "sheathe"
        self:publish()
        self.log("Native sheathe request " .. self.request_serial)
        return true
    end
    if command == "secondary_next" or command == "secondary_previous" then
        if self.config.CycleAllSecondaryWeapons == false then
            self.secondary_pending, self.secondary_token, self.secondary_issued = nil, nil, nil
            local direction = command == "secondary_previous" and -1 or 1
            local current = self:current_secondary_index()
            if current ~= 0 and current ~= 1 then return false end
            local index = 1-current
            local triggered = self:trigger_native_secondary(direction,index)
            if triggered then
                local now = self:input_time()
                self.secondary_flight = {index=index,direction=direction,retry_at=now+0.35,expires=now+4.5}
            end
            self:publish()
            return triggered
        end
        self.secondary_serial = self.secondary_serial + 1
        self.secondary_token = tostring(os.time()) .. "-" .. tostring(self):gsub("[^A-Za-z0-9]", "")
            .. "-" .. tostring(self.input_generation or 0) .. "-" .. self.secondary_serial
        self.secondary_direction = command == "secondary_previous" and -1 or 1
        self.secondary_pending = {token=self.secondary_token, started=self:input_time()}
        self:publish()
        return true
    end
    if action_paths[command] then
        self.input:ForceTrigger(self.actions[command])
        self.log(command .. " (native action)")
        return true
    end
    local slot = tonumber(command:match("^weapon_([1-4])$"))
    if not slot or not self.slots[slot] then
        self:notify(self.config.Language == "fr" and "Emplacement vide" or "Empty slot")
        return false
    end
    local target = self.slots[slot]
    if not self.backpack:HasWeapon(FName(target), true) then return false end
    -- Native JavaScript waits for ConfigReady then starts the game's switch
    -- ability. Retain presses during transitions instead of dropping them.
    self.request_serial = self.request_serial + 1
    self.request_slot, self.request_kind = slot, "weapon"
    self:publish()
    self.log("Weapon request " .. self.request_serial .. ": " .. target)
    return true
end

function M:update_secondary()
    local current = self:sync_secondary_index()
    local flight = self.secondary_flight
    if flight then
        local now = self:input_time()
        if current == flight.index or now > flight.expires or not self:secondary_can_wait() then
            self.secondary_flight = nil
        elseif not flight.recovered and self:allowed() and now >= flight.retry_at then
            flight.retry_at = now+0.15
            flight.recovered = self:trigger_native_secondary(flight.direction,flight.index,true)
        end
    end
    if self.secondary_animation and (not self:allowed() or self:input_time()-self.secondary_animation.at>4.5) then
        self.secondary_animation = nil
    end
    if self.config.CycleAllSecondaryWeapons == false then
        self.secondary_pending, self.secondary_token, self.secondary_issued = nil, nil, nil
        return
    end
    local pending = self.secondary_pending
    if not pending then return end
    if not self:allowed() or self:input_time() - pending.started > 4.5 then
        self.secondary_pending, self.secondary_token = nil, nil
        return
    end
    local token, index, id = Bridge.read_secondary()
    if token ~= pending.token then return end
    if self.weapons:IsInWeaponTransition() then return end
    local equipped = names(self.backpack.ShaqiWeapons)
    if (current ~= 0 and current ~= 1) or equipped[index + 1] ~= id or
        not self.backpack:HasWeapon(FName(id), false) or current == index then
        self.secondary_pending, self.secondary_token = nil, nil
        return
    end
    -- ConfigReady has prepared exactly the inactive native slot. Invoke the
    -- original passive input once, retaining its animation and native buffer.
    -- Weapon-switch cooldowns are retained unless explicitly disabled.
    if self:trigger_native_secondary(self.secondary_direction,index) then
        local now = self:input_time()
        self.secondary_flight = {index=index,direction=self.secondary_direction,retry_at=now+0.35,expires=now+4.5}
        self.secondary_issued = token
        self.secondary_pending = nil
        self.log("Native secondary switch requested: " .. id)
    end
end

local function mark_secondary_animation(self, direction, index, id)
    self.secondary_animation_serial = (self.secondary_animation_serial or 0)+1
    self.secondary_animation = {serial=self.secondary_animation_serial, index=index, id=id,
        direction=direction==-1 and -1 or 1, at=self:input_time()}
    -- v1.3.9: let the HUD place the switch-finish flash on the target Phantom
    -- Edge diamond (same as the main-weapon ring does).
    self.compat_effect_target, self.compat_effect_until = id, self:input_time()+1
    -- v1.3.14: the Phantom-Edge switch ability must stay untouched; making it
    -- cancelable broke its own animation (fallback "recovered" path was used).
    self.switch_attack_classes = nil
    self.last_switch_id = id
    -- The native switch can emit its animation event synchronously.
    self:publish()
end

function M:trigger_native_secondary(direction, expected, recover)
    local current = self:sync_secondary_index()
    if current ~= 0 and current ~= 1 then return false end
    local index = 1-current
    local id = names(self.backpack.ShaqiWeapons)[index+1]
    if (expected ~= nil and expected ~= index) or not id or id == "None"
        or not self.backpack:HasWeapon(FName(id),false) then return false end
    if recover then
        local tag = secondary_tag()
        if self.config.WeaponSwitchCooldownAll then
            -- Shared-cooldown mode: Phantom Edge switching stays cooldown-free.
            if self.weapons:GetCurrentChangeWeaponCooldown(tag) > 0 then
                self.weapons:ResetChangeWeaponCooldowns()
            end
        elseif self.weapons:GetCurrentChangeWeaponCooldown(tag) > 0 then
            return false
        end
        local library = StaticFindObject("/Script/GameplayAbilities.Default__AbilitySystemBlueprintLibrary")
        local asc = valid(library) and library:GetAbilitySystemComponent(self.pawn)
        if not valid(asc) or asc:HasMatchingGameplayTag({TagName=FName("CharacterState.Action")})
            or asc:HasMatchingGameplayTag({TagName=FName("CharacterState.Deflect")})
            or asc:HasMatchingGameplayTag({TagName=FName("CharacterState.Dead")}) then return false end
        if self.weapons:IsInWeaponTransition() and self.weapons:GetCurrentWeaponIndex(tag,true) ~= index then return false end
        mark_secondary_animation(self,direction,index,id)
        self.switch_animating = true
        self.switch_capture_logged = nil
        self.switch_ability_logged = nil
        self.switch_dodge_miss_logged = nil
        self.switch_dodge_cancel_logged = nil
        self.switch_dodge_montage_logged = nil
        return self.weapons:PendingSetCurrentWeapon(tag,index)
    end
    for _, ability in ipairs(FindAllOf("GA_ChangeShachiWeapon_C") or {}) do
        if valid(ability) and same(ability["Character Weapons Component"], self.weapons) then
            mark_secondary_animation(self,direction,index,id)
            self.switch_animating = true
            self.switch_capture_logged = nil
            self.switch_ability_logged = nil
            self.switch_dodge_miss_logged = nil
        self.switch_dodge_cancel_logged = nil
        self.switch_dodge_montage_logged = nil
            if self.config.WeaponSwitchCooldownEnabled == false
                or (self.config.WeaponSwitchCooldownAll
                    and self.weapons:GetCurrentChangeWeaponCooldown(secondary_tag()) > 0) then
                self.weapons:ResetChangeWeaponCooldowns()
            end
            ability["On Input"](ability)
            return true
        end
    end
    return false
end

function M:restore()
    self.secondary_pending, self.secondary_token, self.secondary_flight = nil, nil, nil
    local library = find("/Script/EnhancedInput.Default__EnhancedInputLibrary")
    local affected = {}
    for _, item in ipairs(self.removed) do
        if valid(item.context) and valid(item.action) then
            local mapping = item.context:MapKey(item.action, {KeyName = FName(item.key)})
            mapping.Triggers, mapping.Modifiers = item.triggers, item.modifiers
            affected[item.context] = true
        end
    end
    for context in pairs(affected) do library:RequestRebuildControlMappingsUsingContext(context, true) end
    self.removed, self.prepared, self.request_slot = {}, false, nil
    self.seen_contexts, self.context_audit_cursor = nil, 0
    self.cycle_keys, self.detected_keys, self.profile_keys = {main = {}, secondary = {}}, {main = {}, secondary = {}}, {main = {}, secondary = {}}
    self.cycle_prev, self.cycle_signature, self.profile_checked_at = {}, nil, 0
    self.removed_seen, self.assignment_persisted = {}, nil
    self.profile_logged, self.last_physical_main, self.last_physical_secondary = {}, nil, nil
    self.profile_warned_dir, self.profile_warned_file = nil, nil
    self.profile_warned_read, self.profile_warned_empty = nil, nil
    self.profile_warned_error = nil
    self.switch_window_until, self.native_leak_count = nil, 0
    Bridge.write('{"enabled":false,"slots":["","","",""],"activeId":""}\n')
end

return M
