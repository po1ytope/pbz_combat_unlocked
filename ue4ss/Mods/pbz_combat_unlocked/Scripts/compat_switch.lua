-- Lua-only weapon driver for builds that validate their bundled JS scripts.
local M = {}
local PLAYER = "/Game/RenewalContent/Prototypes/Character/BP_RenewalPlayer.BP_RenewalPlayer_C:"
local MAIN, SECONDARY = "Weapon.Slot.Main", "Weapon.Slot.ShaChi"
local NORMAL_SWITCH = "Ability.Action.Hun.Weapon.Switch.Normal"
local SWITCH_INPUT = "/SGameCombatSystem/Weapon/Input/IA_ChangingWeapon.IA_ChangingWeapon"

local function valid(object) return object and object:IsValid() end
local function same(a, b)
    return valid(a) and valid(b) and a:GetAddress() == b:GetAddress()
end
local function tag(value) return {TagName = FName(value)} end
local function names(array)
    local result = {}
    array:ForEach(function(_, value) result[#result + 1] = value:get():ToString() end)
    return result
end
local function native(path)
    local object = StaticFindObject(path)
    return valid(object) and object or nil
end

local function secondary_target(adapter, direction, equipped, index)
    local available, order, seen = {}, {}, {}
    local sorted = adapter:owned(false)
    for _, id in ipairs(sorted) do available[id] = true end
    local function add(id)
        if id and available[id] and not seen[id] then
            seen[id] = true
            order[#order + 1] = id
        end
    end
    table.sort(sorted)
    for _, id in ipairs(adapter.compat_order or equipped) do add(id) end
    for _, id in ipairs(sorted) do add(id) end
    adapter.compat_order = order
    if #order == 0 then return end
    for i, id in ipairs(order) do
        if id == equipped[index + 1] then
            if #order > 1 then return order[(i - 1 + direction) % #order + 1] end
            return
        end
    end
    return order[direction == -1 and #order or 1]
end

local function horse_cost_pending(adapter, equipped)
    for _, id in ipairs(equipped) do
        if id:lower() == "zhanmablade" then
            local library = native("/Script/Engine.Default__SubsystemBlueprintLibrary")
            local class = native("/Script/PBZCombatAsset.UIChargeSubsystem")
            if not library or not class then return true end
            local subsystem = library:GetWorldSubsystem(adapter.pawn, class)
            if not valid(subsystem) then return true end
            local charge = subsystem:FindChargeObject(FName("ZhanMa_VirtualDamage"))
            if not valid(charge) then return false end
            local value = charge:GetValue()
            return type(value) ~= "number" or value ~= value or value > 0
        end
    end
    return false
end

local function get_asc(adapter)
    local library = native("/Script/GameplayAbilities.Default__AbilitySystemBlueprintLibrary")
    return library and library:GetAbilitySystemComponent(adapter.pawn)
end

-- v1.3.11: list the per-weapon switch-attack ability classes from the config
-- asset ("Change Weapon Abilities"). The generic BP_SwitchAttack_Default_C is
-- dodge-cancelable natively, the per-weapon *_SWT_* classes are the ones that
-- lock dodge. Knowing the class names lets us find the live instance later.
local function collect_from_config(config, list)
    pcall(function()
        if not valid(config) then return end
        config["Change Weapon Abilities"]:ForEach(function(_, ref)
            local class = ref:get()
            if valid(class) then
                local name = class:GetFName():ToString()
                if name and (name:find("SWT", 1, true) or name:find("Switch", 1, true)) then
                    list[#list + 1] = name
                end
            end
        end)
    end)
end

local function collect_attack_classes(adapter, config, id)
    local list = {}
    collect_from_config(config, list)
    if #list == 0 and adapter and id then
        -- No live config object on this path: resolve it from the weapon table.
        pcall(function()
            local data = adapter.backpack:GetMainWeaponTableData(FName(id))
            local path = data.WeaponConfig:GetObjectID():GetAssetPathName():ToString()
            collect_from_config(native(path), list)
        end)
    end
    return list
end

local function try_configured_attack(adapter, pending, asc)
    local config = pending.config
    if not valid(config) then
        local data = adapter.backpack:GetMainWeaponTableData(FName(pending.id))
        local path = data.WeaponConfig:GetObjectID():GetAssetPathName():ToString()
        config = native(path)
    end
    if not valid(config) then return false end
    local accepted, standard = false, nil
    config["Change Weapon Abilities"]:ForEach(function(_,ref)
        if accepted then return end
        local class = ref:get()
        if not valid(class) then return end
        local name = class:GetFName():ToString()
        if name == "BP_SwitchAttack_Default_C" then
            standard = class
        elseif name:match("_SWT_C$") or name:match("_SWT_P[12]_C$") then
            accepted = asc:TryActivateAbilityByClass(class,true)
        end
    end)
    return accepted or (standard and asc:TryActivateAbilityByClass(standard,true)) or false
end

function M.attach(adapter)
    local original_dispatch = adapter.dispatch
    local pending, queued, generation, idle_since, auto_attempt
    local hooks = {}
    local cooldowns = {}
    -- Switch-energy model: pips recharge continuously; every completed main
    -- switch consumes one. value/at is a lazily-updated snapshot, so the live
    -- amount is always stored_energy(self, now). value=nil means full.
    local energy, clock_running = {}, false
    -- switch_mode toggle state: mode_native means the native pair cooldowns
    -- are active; mode_saved caches the config.lua values for restoring.
    local mode_native, mode_saved = false, nil
    local function stored_energy(self, now)
        if not energy.at then return self.config.WeaponSwitchEnergyMax or 2 end
        -- Asymmetric recharge: the first pip (0->1) refills slowly as the
        -- burst penalty, the second (1->2) quickly to keep sustained single
        -- -pip pacing smooth.
        local rate1 = 1 / (self.config.WeaponSwitchEnergyRecharge1 or 8)
        local rate2 = 1 / (self.config.WeaponSwitchEnergyRecharge2 or 4)
        local value, elapsed = energy.value, now - energy.at
        if value < 1 then
            local slow = (1 - value) / rate1
            if elapsed < slow then
                return value + elapsed * rate1
            end
            elapsed, value = elapsed - slow, 1
        end
        return math.min(self.config.WeaponSwitchEnergyMax or 2, value + elapsed * rate2)
    end

    function adapter:main_cooldown_ratio(id, now)
        local cooldown = cooldowns[id]
        if self.config.WeaponSwitchCooldownEnabled == false or not cooldown then return 0 end
        return math.max(0, math.min(1, (cooldown.ends-now)/cooldown.duration))
    end

    -- Live switch-energy for the HUD; nil when the energy system is off.
    function adapter:switch_energy(now)
        if self.config.WeaponSwitchCooldownEnabled == false
            or self.config.WeaponSwitchEnergy == false then return nil end
        return stored_energy(self, now)
    end

    local function ready(context, config, slot, index)
        if not pending or pending.phase ~= "loading" or not same(adapter.pawn, context:get())
            or adapter.input_generation ~= generation or not valid(config:get()) or index:get() ~= pending.index then return end
        local slot_name = slot:get().TagName:ToString()
        if pending.direction or pending.secondary_slot then
            -- Secondary variants can use a different slot tag or loaded config asset.
            -- Match the completed native slot against the actual equipped Phantom Edge.
            if slot_name == "" or slot_name == "None" or slot_name == MAIN
                or names(adapter.backpack.ShaqiWeapons)[pending.index+1] ~= pending.id then return end
        elseif slot_name ~= MAIN then
            return
        end
        pending.config = config:get()
        pending.phase = "loaded"
    end

    local function can_load()
        for _, event in ipairs({"EquipmentWeaponConfigReady_Event", "ReplaceWeaponConfigReady_Event"}) do
            local path = PLAYER .. event
            if not hooks[event] and native(path) then
                local ok, pre = pcall(RegisterHook, path, ready)
                if ok and pre ~= nil then hooks[event] = true end
            end
        end
        return hooks.EquipmentWeaponConfigReady_Event and hooks.ReplaceWeaponConfigReady_Event
    end

    function adapter:dispatch(command)
        if command == "switch_mode" then
            -- Live toggle between the mod energy pacing and the native pair
            -- cooldowns, for A/B comparison. Session-only; the saved config
            -- values are captured on first use and restored when toggling back.
            if not mode_saved then
                mode_saved = {all = self.config.WeaponSwitchCooldownAll ~= false,
                    energy = self.config.WeaponSwitchEnergy ~= false}
            end
            mode_native = not mode_native
            if mode_native then
                self.config.WeaponSwitchCooldownAll, self.config.WeaponSwitchEnergy = false, false
            else
                self.config.WeaponSwitchCooldownAll, self.config.WeaponSwitchEnergy = mode_saved.all, mode_saved.energy
            end
            cooldowns, energy, clock_running = {}, {}, false
            self:notify(mode_native and "Weapon switch: NATIVE pacing" or "Weapon switch: MOD energy pacing")
            self.log("Switch pacing mode: " .. (mode_native and "native pair cooldowns" or "mod energy"))
            return true
        end
        -- Native switch keys (detected in pbz.prepare) send weapon_next /
        -- secondary_next. Resolve them to the next CONFIGURED slot so both
        -- rings cycle in order: 1 -> 2 -> 3 -> 4 -> 1. Empty slots are skipped.
        local cycle_commit
        if command == "weapon_next" or command == "secondary_next" then
            if not self:allowed() then return false end
            local main = command == "weapon_next"
            local slots = main and self.slots or self.secondary_slots
            local current_id
            if main then
                current_id = self:active_id()
            else
                local index = self:current_secondary_index()
                current_id = index and names(self.backpack.ShaqiWeapons)[index + 1] or nil
            end
            local current = 0
            for i = 1, 4 do
                if slots[i] and slots[i] == current_id then current = i; break end
            end
            if current == 0 then
                -- Active weapon is not in a configured slot (e.g. it was swapped
                -- in through the native menu). Resume from THIS ring's own
                -- cursor; never borrow the other ring's, and when the cursor is
                -- unknown start from the first configured slot.
                current = (main and self.last_main_slot) or (not main and self.last_secondary_slot) or 0
            end
            local target
            if current == 0 then
                for candidate = 1, 4 do
                    if slots[candidate] then target = candidate; break end
                end
            else
                for step = 1, 4 do
                    local candidate = (current - 1 + step) % 4 + 1
                    if slots[candidate] then target = candidate; break end
                end
            end
            if not target then
                self:notify(self.config.Language == "fr" and "Emplacement vide" or "Empty slot")
                return false
            end
            if main then
                cycle_commit = {main = true, slot = target}
                self.log("Cycle main weapon: slot " .. target .. " -> " .. tostring(slots[target]))
                command = "weapon_" .. target
            else
                cycle_commit = {main = false, slot = target}
                self.log("Cycle Phantom Edge: slot " .. target .. " -> " .. tostring(slots[target]))
                command = "secondary_" .. target
            end
        end
        local slot = tonumber(command:match("^weapon_([1-4])$"))
        local direction = command == "secondary_next" and 1 or command == "secondary_previous" and -1
        local secondary_slot = tonumber(command:match("^secondary_([1-4])$"))
        if not slot and not direction and not secondary_slot and command ~= "sheathe" then
            return original_dispatch(self, command)
        end
        if not self:allowed() then return false end
        local id = slot and self.slots[slot] or secondary_slot and self.secondary_slots[secondary_slot] or nil
        if (slot or secondary_slot) and not id then
            self:notify(self.config.Language == "fr" and "Emplacement vide" or "Empty slot")
            return false
        end
        -- Cooldown presses are ignored outright, like the native trigger.
        if slot and id then
            local cooldown = cooldowns[id]
            if cooldown and cooldown.ends > self:input_time() + 0.03 then
                self.log("Weapon switch ignored during cooldown: " .. id)
                self.switch_denied_flash = {id = id, expire = self:input_time() + 0.4}
                return false
            end
            -- Empty switch energy blocks the switch silently, like a cooldown.
            if self.config.WeaponSwitchEnergy ~= false
                and stored_energy(self, self:input_time()) < 0.97 then
                self.log("Weapon switch ignored without switch energy: " .. id)
                self.switch_denied_flash = {id = id, expire = self:input_time() + 0.4}
                return false
            end
        end
        -- The switch passed every gate: only now advance the cycle cursor.
        if cycle_commit then
            if cycle_commit.main then self.last_main_slot = cycle_commit.slot
            else self.last_secondary_slot = cycle_commit.slot end
        end
        -- Mark the next few seconds as mod-initiated so pbz.publish() does not
        -- mistake the resulting native switch animation for foreign input.
        self.switch_window_until = self:input_time() + 5
        queued = {id = id, direction = direction, secondary_slot = secondary_slot,
            sheathe = command == "sheathe",
            generation = self.input_generation, expires = self:input_time() + 4.5}
        idle_since = nil
        self.log("Lua shortcut " .. command .. (id and (": " .. id) or ""))
        return true
    end

    -- v1.3.5: remember the live weapon-switch ability instance(s) of the current
    -- switch animation so a dodge press can cancel it explicitly (some native
    -- switch attacks are not dodge-cancelable by themselves).
    function adapter:capture_switch_abilities()
        local asc = get_asc(self)
        local library = native("/Script/GameplayAbilities.Default__AbilitySystemBlueprintLibrary")
        if not valid(asc) or not valid(library) then return end
        local handles = {}
        local ok = pcall(function() asc:GetAllAbilities(handles) end)
        if not ok or type(handles) ~= "table" then return end
        local list = {}
        for _, handle in ipairs(handles) do
            local instance = {}
            local ability = library:GetGameplayAbilityFromSpecHandle(asc, handle, instance)
            if instance.bIsInstance and valid(ability) and library:IsGameplayAbilityActive(ability) then
                local okn, name = pcall(function()
                    return ability:GetClass():GetFName():ToString()
                end)
                if okn and type(name) == "string"
                    and (name:find("Switch", 1, true) or name:find("SWT", 1, true)
                        or name:find("ChangeShachi", 1, true) or name:find("ChangingWeapon", 1, true)
                        or name:find("ChangeWeapon", 1, true)) then
                    list[#list + 1] = ability
                end
            end
        end
        self.active_switch_abilities = (#list > 0) and list or nil
        if not self.switch_capture_logged then
            self.switch_capture_logged = true
            local names = {}
            for _, ability in ipairs(list) do
                local okn, nm = pcall(function() return ability:GetClass():GetFName():ToString() end)
                names[#names + 1] = okn and nm or "?"
            end
            self.log("Switch window active abilities: "
                .. (#names > 0 and table.concat(names, ", ") or "NONE"))
        end
    end

    -- v1.3.11: live instances of the current switch-attack ability (found by
    -- generated class name, because GetAllAbilities is unavailable in this build).
    function adapter:find_switch_abilities()
        local list = {}
        local classes = self.switch_attack_classes
        if not classes or #classes == 0 then classes = {"BP_SwitchAttack_Default_C"} end
        for _, name in ipairs(classes) do
            local ok, objects = pcall(function() return FindAllOf(name) end)
            if ok and objects then
                for _, ability in ipairs(objects) do
                    if valid(ability) then list[#list + 1] = ability end
                end
            end
        end
        return list
    end

    -- Called by compat_combat when the player dodges during a switch animation.
    function adapter:cancel_switch_animation()
        pending, queued, idle_since = nil, nil, nil
        self.compat_effect_target, self.compat_effect_until = nil, nil
        self.active_switch_abilities = nil
        self.switch_animating = false
    end

    function adapter:update_secondary()
        if generation ~= self.input_generation then
            generation = self.input_generation
            pending, idle_since, auto_attempt, self.compat_order = nil, nil, nil, nil
            cooldowns = {}
            energy, clock_running = {}, false
            self.compat_effect_target,self.compat_effect_until = nil,nil
            if queued and queued.generation ~= generation then queued = nil end
        end
        if not self:allowed() then
            if self:secondary_can_wait() then
                if queued and not (queued.direction or queued.secondary_slot) then queued = nil end
                if pending and (pending.direction or pending.secondary_slot) then return end
                if not pending and queued and (queued.direction or queued.secondary_slot) then return end
            end
            queued, idle_since, auto_attempt = nil, nil, nil
            if pending and pending.phase == "loading" then pending.cancelled = true
            else pending = nil end
            return
        end
        local now, weapons = self:input_time(), self.weapons
        if self.switch_animating and not pending
            and not (self.compat_effect_until and now < self.compat_effect_until) then
            self.switch_animating = false
        end
        local main, secondary = tag(MAIN), tag(SECONDARY)
        local current_secondary = self:sync_secondary_index()
        local transitioning = weapons:IsInWeaponTransition()
        local actual_main = weapons:GetCurrentWeaponIndex(main, false)
        local main_index = (actual_main == 0 or actual_main == 1) and actual_main or 0
        local main_ids = self:equipment()
        if self.config.WeaponSwitchCooldownEnabled == false then
            cooldowns = {}
            if weapons:GetCurrentChangeWeaponCooldown(main) > 0 or weapons:GetCurrentChangeWeaponCooldown(secondary) > 0 then
                weapons:ResetChangeWeaponCooldowns()
            end
        elseif self.config.WeaponSwitchCooldownAll then
            -- Phantom Edge switching stays cooldown-free. Clearing its native
            -- clock also resets the main clock, so main cooldown entries live
            -- on their own ends-times; every main switch is Lua-gated anyway.
            if weapons:GetCurrentChangeWeaponCooldown(secondary) > 0 then
                weapons:ResetChangeWeaponCooldowns()
            end
            -- Every other main weapon follows the native cooldown clock, so all
            -- four slots unlock at the same instant instead of in pairs.
            local remaining = weapons:GetCurrentChangeWeaponCooldown(main)
            if remaining > 0 then
                -- A rising native clock means a main switch just completed.
                local edge = not clock_running
                clock_running = true
                if edge and self.config.WeaponSwitchEnergy ~= false then
                    -- One completed switch costs one pip (recharges in
                    -- WeaponSwitchEnergyRecharge seconds).
                    local before = stored_energy(self, now)
                    energy.value, energy.at = math.max(0, before - 1), now
                    self.log("Switch energy spent: " .. string.format("%.2f", before)
                        .. " -> " .. string.format("%.2f", energy.value) .. " pips")
                end
                local ends, duration = now + remaining, remaining
                if remaining > 1.05 then
                    -- The native pair logic still escalates on rapid
                    -- switch-backs (4.5-9.5s). Energy pacing is the only long
                    -- gate here, so clamp the leak: reset the native clock and
                    -- re-impose the built-in 0.98s from the Lua gate instead.
                    self.log("Native escalation clamp: " .. string.format("%.2f", remaining) .. "s -> 0.98s")
                    weapons:ResetChangeWeaponCooldowns()
                    clock_running = false
                    ends, duration = now + 0.98, 0.98
                end
                local active_id = main_ids[main_index + 1]
                for i = 1, 4 do
                    local id = self.slots[i]
                    if id and id ~= active_id then
                        cooldowns[id] = {ends = ends, duration = duration}
                    end
                end
            else
                clock_running = false
                -- Only clear once every entry has actually expired; a secondary
                -- switch may have killed the native clock mid-cooldown.
                local cooling = false
                for _, entry in pairs(cooldowns) do
                    if entry.ends > now then cooling = true end
                end
                if not cooling then cooldowns = {} end
            end
        elseif actual_main == main_index and (not pending or pending.phase ~= "loading" and pending.phase ~= "loaded") then
            local inactive = main_ids[2 - main_index]
            local remaining = weapons:GetCurrentChangeWeaponCooldown(main)
            if remaining > 0 then
                -- Rising clock = a main switch just completed. Log the native
                -- pair cooldown value once per switch for pacing analysis.
                if not clock_running then
                    self.log("Native pair cooldown: " .. string.format("%.2f", remaining) .. "s"
                        .. (inactive and (" (blocks " .. inactive .. ")") or ""))
                end
                clock_running = true
                if inactive then
                    local previous = cooldowns[inactive]
                    local ends = now+remaining
                    local duration = previous and previous.ends > now and ends <= previous.ends+0.1
                        and math.max(previous.duration, remaining) or remaining
                    cooldowns[inactive] = {ends=ends,duration=duration}
                end
            else
                clock_running = false
                if inactive then cooldowns[inactive] = nil end
            end
        end
        if queued and now > queued.expires then queued = nil end
        if pending and now > pending.expires then
            if pending.phase == "loading" and (not (pending.direction or pending.secondary_slot) or transitioning) then
                -- Hold the loader lock until native completion or a different pawn.
                if not pending.cancelled then self.log("Weapon configuration still loading; request expired") end
                pending.cancelled = true
            else
                self.log("Lua weapon request expired: " .. tostring(pending.id or pending.phase))
                pending = nil
            end
        end
        if pending and (pending.direction or pending.secondary_slot) and pending.phase == "switching"
            and current_secondary ~= pending.index
            and not pending.recovered and now >= pending.retry_at then
            pending.retry_at = now+0.15
            local equipped = names(self.backpack.ShaqiWeapons)
            if equipped[pending.index+1] == pending.id
                and self:trigger_native_secondary(pending.direction or 1,pending.index,true) then
                pending.recovered = true
                self.log("Native secondary switch recovered: " .. pending.id)
            end
        end
        if transitioning then return end
        if pending and pending.phase == "loading" then return end
        if pending and pending.cancelled then pending = nil end
        local equipped_from_menu = self.compat_menu_equip
        if not pending and equipped_from_menu then
            self.compat_menu_equip = nil
            if not queued and equipped_from_menu.generation == generation
                and self.slots[equipped_from_menu.slot] == equipped_from_menu.id then
                self.switch_window_until = now + 5
                queued = {id=equipped_from_menu.id,slot_number=equipped_from_menu.slot,
                    expires=now+4.5,menu_equip=true}
            end
        end
        if not pending and queued then
            pending, queued = queued, nil
            pending.phase = "resolve"
        end
        if not pending then
            local delay = self.config.AutoSheatheAfterSeconds
            if delay <= 0 or not self.pawn:IsArmed() then idle_since = nil; return end
            local asc = get_asc(self)
            if not valid(asc) or asc:HasMatchingGameplayTag(tag("CharacterState.InCombat"))
                or asc:HasMatchingGameplayTag(tag("CharacterState.Action"))
                or asc:HasMatchingGameplayTag(tag("CharacterState.Dead")) then idle_since = nil; return end
            idle_since = idle_since or now
            if now - idle_since >= delay and (not auto_attempt or now - auto_attempt >= 0.25) then
                auto_attempt = now
                if self.pawn:Unarm() then idle_since = nil end
            end
            return
        end
        if pending.sheathe then
            if not self.pawn:IsArmed() or self.pawn:Unarm() then pending = nil end
            return
        end
        local secondary_switch = (pending.direction or pending.secondary_slot) and true or false
        if pending.menu_equip and self.slots[pending.slot_number] ~= pending.id then pending = nil; return end
        local equipped = secondary_switch and names(self.backpack.ShaqiWeapons) or main_ids
        local current = secondary_switch and current_secondary or actual_main
        if secondary_switch and current ~= 0 and current ~= 1 then pending = nil; return end
        if pending.phase == "resolve" then
            if secondary_switch and not pending.secondary_slot then
                if self.config.CycleAllSecondaryWeapons == false then
                    pending.id = equipped[2-current]
                else
                    local ok, id = pcall(secondary_target,self,pending.direction,equipped,current)
                    if not ok then
                        self.log("Could not read owned Phantom Edges: "..tostring(id))
                        pending = nil
                        return
                    end
                    pending.id = id
                end
            end
            if not pending.id or not self.backpack:HasWeapon(FName(pending.id), not secondary_switch) then pending = nil; return end
            local cooldown = cooldowns[pending.id]
            if not secondary_switch and not pending.menu_equip and cooldown and cooldown.ends > now + 0.03 then
                -- A cooldown that started after the request cancels it in
                -- shared-cooldown mode; the native pairing mode keeps waiting.
                if self.config.WeaponSwitchCooldownAll then pending = nil end
                return
            end
            if not secondary_switch and not pending.menu_equip
                and self.config.WeaponSwitchEnergy ~= false
                and stored_energy(self, now) < 0.97 then
                -- The last pip was spent while this request was queued.
                pending = nil
                return
            end
            pending.index = 1 - (secondary_switch and current or main_index)
            if not secondary_switch and equipped[main_index + 1] == pending.id then pending.index = main_index end
            -- Requesting the currently held Phantom Edge is already satisfied.
            if secondary_switch and pending.secondary_slot and equipped[current + 1] == pending.id then
                pending.index = current
            end
            if equipped[pending.index + 1] ~= pending.id then
                if not secondary_switch and horse_cost_pending(self, equipped) then return end
                -- Replacing the physical SnakeDual config ends its native passive.
                if not secondary_switch and self.protect_orbit and self:protect_orbit(equipped[pending.index+1]) then
                    if queued then pending = nil end
                    return
                end
                if not can_load() then
                    self.log("Native weapon configuration callbacks unavailable; replacement skipped")
                    pending = nil
                    return
                end
                pending.phase = "loading"
                self.log("Lua loading weapon " .. pending.id .. " in slot " .. pending.index)
                if secondary_switch then
                    self.backpack:ReplaceShaChiWeaponByIndex(FName(pending.id), pending.index)
                else
                    self.backpack:ReplaceWeaponByIndex(FName(pending.id), pending.index)
                end
                return
            end
            pending.phase = "ready"
        end
        if equipped[pending.index + 1] ~= pending.id then pending = nil; return end
        if pending.phase == "loaded" then
            if not secondary_switch and not pending.menu_equip then weapons:ResetChangeWeaponCooldowns() end
            pending.phase = "ready"
            self.log("Lua weapon configuration ready: " .. pending.id)
        end
        if current == pending.index then
            if secondary_switch then pending = nil; return end
            if pending.menu_equip or self.pawn:IsArmed() then
                self.backpack:SetCurrentWeaponByIndex(current, true)
                self.log((pending.menu_equip and "Menu weapon equipped: " or "Lua switch selected ") .. pending.id)
                pending = nil
            elseif not pending.draw_requested then
                pending.draw_requested = true
                self.pawn:ChangeArmed()
            end
        elseif pending.phase == "ready" then
            if pending.menu_equip then
                if weapons:SetCurrentWeapon(main,pending.index) then pending.phase = "switching" end
            elseif secondary_switch then
                if self:trigger_native_secondary(pending.direction or 1,pending.index) then
                    pending.phase = "switching"
                    pending.retry_at = now+0.35
                elseif not pending.warned then
                    pending.warned = true
                    self.log("Native secondary switch ability unavailable")
                end
            else
                local asc = get_asc(self)
                if not valid(asc) then
                    if not pending.warned then self.log("Native ability system unavailable"); pending.warned = true end
                    return
                end
                local action = native(SWITCH_INPUT)
                local inputs = native("/Script/SGameInputSystem.Default__AbilityInputUtils")
                if self.update_hud and not pending.visual_prepared then
                    pending.visual_prepared = true
                    self.compat_effect_target,self.compat_effect_until = pending.id,now+1
                    return
                end
                weapons:ForceSetNextWeapon(main, pending.index)
                local started
                if action then
                    local switch_tag = tag(NORMAL_SWITCH)
                    started = inputs and inputs:TryActivateAbilitiesByTagAndInput(asc, action, switch_tag)
                    if not started then
                        local component = self.pawn:GetAbilityInputComponent()
                        started = valid(component)
                            and component:TryActivateExternalActionAbilityByTag(switch_tag, action, -5)
                    end
                end
                if not started then
                    local ok, result = pcall(try_configured_attack,self,pending,asc)
                    started = ok and result
                end
                if started then
                    self.compat_effect_until = now+1
                    pending.phase = "switching"
                    self.switch_animating = true
                    self.last_switch_id = pending.id
                    self.switch_attack_classes = collect_attack_classes(self, pending.config, pending.id)
                    self.switch_capture_logged = nil
                    self.switch_ability_logged = nil
                    self.switch_dodge_miss_logged = nil
                    self.switch_dodge_cancel_logged = nil
                    self.switch_dodge_montage_logged = nil
                    self.switch_dodge_enum_logged = nil
                    self.log("Native Lua switch attack started: " .. pending.id)
                    return
                end
                -- Some configurations refuse the animated ability even outside
                -- combat. Equip via the same native setter used between finishers.
                -- Do not use this path to interrupt actions or skip cooldowns.
                if not asc:HasMatchingGameplayTag(tag("CharacterState.InCombat"))
                    and not asc:HasMatchingGameplayTag(tag("CharacterState.Action"))
                    and not asc:HasMatchingGameplayTag(tag("CharacterState.Dead"))
                    and weapons:GetCurrentChangeWeaponCooldown(main) <= 0 then
                    if weapons:SetCurrentWeapon(main,pending.index) then
                        self.compat_effect_until = now+1
                        if self.config.WeaponSwitchCooldownEnabled ~= false then
                            weapons:StartChangeWeaponCooldown(main,pending.index)
                        end
                        pending.phase = "switching"
                        self.log("Native Lua equip accepted: " .. pending.id)
                    end
                end
            end
        end
    end
end

return M
