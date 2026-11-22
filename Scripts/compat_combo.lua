-- v1.3.32: 行云流水 (flow) combo carry + passive state probe.
-- Read-only diagnostics used to locate PBZ's runtime combo state before the
-- combo carry-over feature is implemented. Every game-object access is
-- pcall-guarded: a failed probe must never disturb the mod's main loop.
--
-- What it does
--   1) One-shot static reflection dump (DIAG8 ...) about 5 s after gameplay
--      resumes: ability input component, granted abilities, owned gameplay
--      tags, RuntimeWeaponData, GlobalConfig "Combat Config", ActorConfig
--      tag/ability lists, interesting blueprint classes.
--   2) Continuous low-rate sampling (PROBE ...): logs only VALUES THAT CHANGE,
--      so the log shows the combo state transitions while the player attacks,
--      switches weapons and dodges.
local M = {}

local CHANGE_LIMIT = 1400
local TAG_LOG_LIMIT = 480
local CLASS_LOG_LIMIT = 500
local FUNCTION_LOG_LIMIT = 320
local SAMPLE_SECONDS = 0.2
local TAG_SAMPLE_LIMIT = 160

local function valid(object)
    if object == nil then return false end
    local ok, result = pcall(function() return object:IsValid() end)
    return ok and result == true
end

local function text(object)
    local ok, result = pcall(function() return tostring(object) end)
    if ok then return result end
    return "<?>"
end

local function class_text(object)
    local ok, result = pcall(function() return object:GetClass():GetFName():ToString() end)
    if ok and type(result) == "string" then return result end
    return nil
end

local function name_text(object)
    local ok, result = pcall(function() return object:GetFName():ToString() end)
    if ok and type(result) == "string" then return result end
    ok, result = pcall(function() return object:ToString() end)
    if ok and type(result) == "string" then return result end
    return nil
end

-- TArray/TMap/param wrappers expose :get(); plain values do not.
local function structure(value)
    if value == nil then return nil end
    local ok, result = pcall(function() return value:get() end)
    if ok then return result end
    return value
end

local function describe(value)
    local kind = type(value)
    if kind == "number" or kind == "boolean" or kind == "string" then
        return tostring(value)
    end
    if kind == "userdata" or kind == "table" then
        local cls, name = class_text(value), name_text(value)
        if cls then
            return "obj<" .. cls .. ">" .. (name and (":" .. name) or "")
        end
        local plain = text(value)
        if #plain > 180 then plain = plain:sub(1, 180) .. "..." end
        return plain
    end
    return kind
end

-- describe() may call GetClass/GetFName on wrappers whose FName index is not a
-- real UObject (e.g. struct params); in this UE4SS build that raises a native
-- "TArray index out of range" exception which crashed the game. safe_describe
-- only formats reflective names for objects that pass IsValid() and otherwise
-- falls back to a plain tostring, so bulk dumps can never trip that path.
local function safe_describe(value)
    local kind = type(value)
    if kind == "number" or kind == "boolean" or kind == "string" then
        return tostring(value)
    end
    if kind ~= "userdata" and kind ~= "table" then return kind end
    if valid(value) then
        local cls, name = class_text(value), name_text(value)
        if cls then return "obj<" .. cls .. ">" .. (name and (":" .. name) or "") end
    end
    local ok, plain = pcall(function() return tostring(value) end)
    return ok and plain or "<?>"
end

local function read_property(object, name)
    local ok, value = pcall(function() return object[name] end)
    if ok then return value end
    return nil
end

local function list_property_names(adapter, object, label)
    local names, seen = {}, {}
    local ok = pcall(function()
        object:GetClass():ForEachProperty(function(prop)
            local name
            pcall(function() name = prop:GetFName():ToString() end)
            if name and not seen[name] then
                seen[name] = true
                names[#names + 1] = name
            end
        end)
    end)
    if not ok then
        adapter.log("DIAG8 " .. label .. ": property enumeration failed")
    end
    table.sort(names)
    return names
end

local function list_function_names(adapter, object, label, filter)
    local names, seen = {}, {}
    local ok = pcall(function()
        object:GetClass():ForEachFunction(function(fn)
            local name
            pcall(function() name = fn:GetFName():ToString() end)
            if name and not seen[name] then
                seen[name] = true
                if (not filter) or filter(name) then names[#names + 1] = name end
            end
        end)
    end)
    if not ok then
        adapter.log("DIAG8 " .. label .. ": function enumeration failed")
    end
    table.sort(names)
    return names
end

local INTEREST = {
    "combo", "attack", "flow", "montage", "weapon", "state", "action", "index",
    "idle", "input", "next", "phase", "active", "switch", "chain", "keep",
    "count", "step", "inherit", "continu", "talent", "queue",
}
local EXCLUDED_ANIM = {
    "animgraphnode", "k2node", "ubergraphframe", "customproperty", "extension",
    "__animblueprintmutables", "linkedinputpose", "propertyaccess",
}

local function interesting(name)
    if type(name) ~= "string" then return false end
    local lower = string.lower(name)
    for _, word in ipairs(INTEREST) do
        if lower:find(word, 1, true) then return true end
    end
    return false
end

local function anim_interesting(name)
    if not interesting(name) then return false end
    local lower = string.lower(name)
    for _, word in ipairs(EXCLUDED_ANIM) do
        if lower:find(word, 1, true) then return false end
    end
    return true
end

-- Talent tags mined from PBZ.exe; their presence tells us which talents the
-- player has learned (checked once in the static dump). Must be declared before
-- dump_talent_tags so the name resolves to this local, not a global.
local TALENT_TAGS = {
    "CharacterState.Talent.EnableAirDash",
    "CharacterState.Talent.EnableContinuousDash",
    "CharacterState.Talent.EnableDashCancelBAndDashB",
    "CharacterState.Talent.EnableDashDuringLightAttack",
    "CharacterState.Talent.EnableDeflectWhenAttack",
    "CharacterState.Talent.EnableDrawAttack",
    "CharacterState.Talent.EnablePerfectDodgeWhenStun",
    "CharacterState.Talent.EnableTenacity",
    "CharacterState.Talent.EnableGhostStep",
    "CharacterState.Talent.EnableIntoSuperSprint",
    "CharacterState.Talent.EnablePerfectDeflectRecoveryShachi",
    "CharacterState.Talent.IncreaseSwitchWeaponShachiRecovery",
    "CharacterState.Talent.DecreaseSwitchWeaponCooldown",
}

-- Build a list of primitive-valued properties worth sampling: reading a large
-- struct every frame is both slow and useless for diffing.
local function dynamic_properties(adapter, object, label, name_filter)
    local result = {}
    local names = list_property_names(adapter, object, label)
    for _, name in ipairs(names) do
        if not name_filter or name_filter(name) then
            local value = read_property(object, name)
            if value ~= nil then
                local kind = type(value)
                if kind == "number" or kind == "boolean" or kind == "string" then
                    result[#result + 1] = {name = name, kind = "prim"}
                end
                -- TMap/TArray/struct wrappers are deliberately skipped here:
                -- every property read returns a fresh wrapper whose tostring
                -- address changes, which flooded the change log. Small structs
                -- that matter (ActionPhase) have dedicated trackers.
            end
        end
    end
    return result
end

local function snapshot(object, properties)
    local result = {}
    for _, entry in ipairs(properties) do
        local value = read_property(object, entry.name)
        if value ~= nil then
            if entry.kind == "prim" then
                if type(value) == "number" and value % 1 ~= 0 then
                    result[entry.name] = string.format("%.2f", value)
                else
                    result[entry.name] = tostring(value)
                end
            else
                local plain = text(value)
                if plain ~= nil then result[entry.name] = plain end
            end
        end
    end
    return result
end

-- ---------------------------------------------------------------------------
-- Game-object lookups (all guarded; nil on any failure)
-- ---------------------------------------------------------------------------
local function ability_library()
    local object = StaticFindObject("/Script/GameplayAbilities.Default__AbilitySystemBlueprintLibrary")
    if valid(object) then return object end
    return nil
end

local function ability_system(adapter, library)
    if not library then return nil end
    local asc
    pcall(function() asc = library:GetAbilitySystemComponent(adapter.pawn) end)
    if valid(asc) then return asc end
    return nil
end

local function ability_input_component(adapter)
    local component
    pcall(function()
        if adapter.pawn and adapter.pawn.GetAbilityInputComponent then
            component = adapter.pawn:GetAbilityInputComponent()
        end
    end)
    if valid(component) then return component end
    pcall(function() component = adapter.weapons and adapter.weapons.AbilityInput end)
    if valid(component) then return component end
    return nil
end

local function anim_instance(adapter)
    local anim
    pcall(function()
        local mesh = read_property(adapter.pawn, "Mesh")
        if not valid(mesh) and adapter.pawn and adapter.pawn.GetMesh then
            mesh = adapter.pawn:GetMesh()
        end
        if valid(mesh) then anim = mesh:GetAnimInstance() end
    end)
    if valid(anim) then return anim end
    pcall(function()
        for _, candidate in ipairs(FindAllOf("AnimInstance") or {}) do
            if valid(candidate) then
                local owner
                pcall(function() owner = candidate:GetOwningActor() end)
                if valid(owner) and adapter.pawn and owner:GetAddress() == adapter.pawn:GetAddress() then
                    anim = candidate
                    break
                end
            end
        end
    end)
    if valid(anim) then return anim end
    return nil
end

local function active_ability_names(adapter, library, asc)
    if not asc then return nil end
    -- Primary: the granted-ability spec container exposes ActiveCount for every
    -- ability, which is cheap and reliable (GetAllAbilities is unavailable in
    -- this UE4SS build, as the switch driver already found).
    local container_names
    local container_ok = pcall(function()
        local container = asc.ActivatableAbilities
        local items = container and container.Items
        if not items then return end
        local names = {}
        items:ForEach(function(_, entry)
            local spec = structure(entry)
            local ability = read_property(spec, "Ability")
            local active = read_property(spec, "ActiveCount")
            if active == nil then
                pcall(function() active = spec.ActiveCount end)
            end
            if type(active) == "number" and active > 0 then
                local name = name_text(ability)
                if name then names[#names + 1] = name end
            end
        end)
        table.sort(names)
        container_names = names
    end)
    if container_ok and container_names then return container_names end
    if not library then return nil end
    local handles = {}
    local ok = pcall(function() asc:GetAllAbilities(handles) end)
    if not ok or type(handles) ~= "table" then return nil end
    local names = {}
    for _, handle in ipairs(handles) do
        local instance = {}
        local got, ability = pcall(function()
            return library:GetGameplayAbilityFromSpecHandle(asc, handle, instance)
        end)
        if got and valid(ability) and instance.bIsInstance then
            local active = false
            pcall(function() active = library:IsGameplayAbilityActive(ability) == true end)
            if active then
                local name = class_text(ability)
                if name then names[#names + 1] = name end
            end
        end
    end
    table.sort(names)
    return names
end

-- ---------------------------------------------------------------------------
-- Static reflection dump
-- ---------------------------------------------------------------------------
local function dump_ability_input(adapter)
    local component = ability_input_component(adapter)
    if not component then
        adapter.log("DIAG8 input component: unavailable")
        return
    end
    adapter.log("DIAG8 input component: " .. tostring(class_text(component)))
    local names = list_property_names(adapter, component, "input component")
    for _, name in ipairs(names) do
        local value = read_property(component, name)
        adapter.log("DIAG8 input property " .. name .. " = " .. safe_describe(value))
    end
    -- Shallow state reads only (no reflective formatting of unknown values).
    pcall(function()
        local phase = read_property(component, "ActionPhase")
        local phase_name
        pcall(function() phase_name = phase.TagName:ToString() end)
        adapter.log("DIAG8 action phase: " .. tostring(phase_name))
    end)
    for _, field in ipairs({"ValidBufferInputs", "CurrentInputSets", "InputBindings", "InputSets"}) do
        local count
        pcall(function() count = #read_property(component, field) end)
        adapter.log("DIAG8 input count " .. field .. " = " .. tostring(count))
    end
    local functions = list_function_names(adapter, component, "input component")
    for index = 1, math.min(#functions, FUNCTION_LOG_LIMIT) do
        adapter.log("DIAG8 input function " .. functions[index])
    end
end

local function dump_utility_classes(adapter)
    local paths = {
        {label = "AbilityUtils", path = "/Script/SGameUtils.Default__AbilityUtils"},
        {label = "AbilityInputUtils", path = "/Script/SGameInputSystem.Default__AbilityInputUtils"},
        {label = "SGameInputUtils", path = "/Script/SGameInputSystem.Default__SGameInputUtils"},
        {label = "SGameAIStateUtils", path = "/Script/SGameAI.Default__SGameAIStateUtils"},
        {label = "SGameCombatUtils", path = "/Script/SGameCombatSystem.Default__SGameCombatUtils"},
        {label = "PBZBlueprintFunctionLibrary", path = "/Script/ProjectPBZ.Default__PBZBlueprintFunctionLibrary"},
    }
    for _, entry in ipairs(paths) do
        local object = StaticFindObject(entry.path)
        if valid(object) then
            adapter.log("DIAG8 utils " .. entry.label .. ": " .. tostring(class_text(object)))
            local functions = list_function_names(adapter, object, entry.label)
            for index = 1, math.min(#functions, FUNCTION_LOG_LIMIT) do
                adapter.log("DIAG8 utils function " .. entry.label .. ": " .. functions[index])
            end
        else
            adapter.log("DIAG8 utils " .. entry.label .. ": unavailable")
        end
    end
end

local function dump_granted_abilities(adapter, asc)
    if not asc then
        adapter.log("DIAG8 granted: ability system unavailable")
        return
    end
    local container_ok = pcall(function()
        local container = asc.ActivatableAbilities
        local items = container and container.Items
        if not items then
            adapter.log("DIAG8 granted: ActivatableAbilities.Items unavailable")
            return
        end
        local count = 0
        items:ForEach(function(_, entry)
            count = count + 1
            if count > 400 then return end
            local spec = structure(entry)
            local ability = read_property(spec, "Ability")
            local active = read_property(spec, "ActiveCount")
            local via = "?"
            pcall(function() via = ability:GetClass():GetFName():ToString() end)
            local own = name_text(ability)
            adapter.log("DIAG8 granted: " .. tostring(own) .. " via=" .. tostring(via)
                .. " active=" .. tostring(active))
        end)
        adapter.log("DIAG8 granted: container entries " .. tostring(count))
    end)
    if not container_ok then
        adapter.log("DIAG8 granted: container enumeration failed")
    end
end

local function dump_tags(adapter, asc, state)
    if not asc then
        adapter.log("DIAG8 tags: ability system unavailable")
        return
    end
    local candidates = {}
    local ok = pcall(function()
        local map = asc.GameplayTagCountMap
        if not map then
            adapter.log("DIAG8 tags: GameplayTagCountMap unavailable")
            return
        end
        local total, logged = 0, 0
        map:ForEach(function(key, value)
            total = total + 1
            local tag = structure(key)
            local amount = structure(value)
            local tagged
            pcall(function() tagged = tag.TagName:ToString() end)
            if not tagged then
                pcall(function() tagged = tostring(tag.TagName) end)
            end
            if not tagged then tagged = text(tag) end
            if interesting(tagged) and #candidates < TAG_SAMPLE_LIMIT then
                candidates[#candidates + 1] = tagged
            end
            if logged < TAG_LOG_LIMIT then
                logged = logged + 1
                adapter.log("DIAG8 tag " .. tostring(tagged) .. " = " .. tostring(amount))
            end
        end)
        adapter.log("DIAG8 tags: total=" .. tostring(total) .. " logged=" .. tostring(logged))
    end)
    if not ok then
        adapter.log("DIAG8 tags: enumeration failed")
    end
    if state then
        state.candidate_tags = candidates
        state.tag_proxies = nil
        state.tag_counts = {}
        state.tag_primed = false
        adapter.log("DIAG8 tags: watching " .. tostring(#candidates) .. " candidate tags")
    end
end

local function dump_talent_tags(adapter, asc)
    if not asc then
        adapter.log("DIAG8 talents: ability system unavailable")
        return
    end
    local learned = {}
    for _, name in ipairs(TALENT_TAGS) do
        local count = 0
        pcall(function() count = asc:GetGameplayTagCount({TagName = FName(name)}) end)
        if type(count) ~= "number" then count = 0 end
        if count > 0 then learned[#learned + 1] = name end
        adapter.log("DIAG8 talent " .. name .. " = " .. tostring(count))
    end
    adapter.log("DIAG8 talents learned: "
        .. (#learned > 0 and table.concat(learned, ", ") or "NONE"))
end

local function dump_runtime_weapon_data(adapter)
    local data = valid(adapter.weapons) and read_property(adapter.weapons, "RuntimeWeaponData") or nil
    if data == nil then
        adapter.log("DIAG8 rwd: unavailable")
        return
    end
    adapter.log("DIAG8 rwd: type=" .. type(data) .. " " .. text(data))
    local ok = pcall(function()
        local count = 0
        data:ForEach(function(key, value)
            count = count + 1
            if count > 8 then return end
            adapter.log("DIAG8 rwd entry " .. count .. ": key=" .. safe_describe(key)
                .. " value=" .. safe_describe(value))
            local k, v = structure(key), structure(value)
            adapter.log("DIAG8 rwd entry " .. count .. " struct: key=" .. safe_describe(k)
                .. " (" .. type(k) .. ") value=" .. safe_describe(v) .. " (" .. type(v) .. ")")
            -- Plain Lua-table struct proxies can be walked with pairs().
            pcall(function()
                local fields = {}
                for field_name, field_value in pairs(v) do
                    fields[#fields + 1] = tostring(field_name) .. "=" .. safe_describe(field_value)
                    if #fields >= 40 then break end
                end
                if #fields > 0 then
                    adapter.log("DIAG8 rwd value fields: " .. table.concat(fields, ", "))
                end
            end)
            -- UObject values: dump their properties.
            pcall(function()
                if valid(v) then
                    local names = list_property_names(adapter, v, "rwd value")
                    for _, name in ipairs(names) do
                        adapter.log("DIAG8 rwd value property " .. name .. " = "
                            .. safe_describe(read_property(v, name)))
                    end
                end
            end)
        end)
        adapter.log("DIAG8 rwd entries=" .. tostring(count))
    end)
    if not ok then
        adapter.log("DIAG8 rwd: ForEach failed")
    end
end

local function dump_interesting_array(adapter, object, property, label)
    local array = read_property(object, property)
    if array == nil then
        adapter.log("DIAG8 " .. label .. ": unavailable")
        return
    end
    -- FGameplayTagContainer wraps its tags in GameplayTags; TArrays do not.
    pcall(function()
        local nested = array.GameplayTags
        if nested then array = nested end
    end)
    local count = 0
    local ok = pcall(function()
        array:ForEach(function(_, item)
            count = count + 1
            if count > 120 then return end
            local entry = structure(item)
            local tagged
            pcall(function() tagged = entry.TagName:ToString() end)
            if not tagged then
                pcall(function()
                    local nested = entry.TagName
                    if nested then tagged = tostring(nested) end
                end)
            end
            adapter.log("DIAG8 " .. label .. " " .. count .. ": " .. safe_describe(entry)
                .. (tagged and (" tag=" .. tostring(tagged)) or ""))
        end)
        adapter.log("DIAG8 " .. label .. ": entries=" .. tostring(count))
    end)
    if not ok then
        adapter.log("DIAG8 " .. label .. ": ForEach failed")
    end
end

local function dump_global_combat_config(adapter)
    local global = valid(adapter.weapons) and read_property(adapter.weapons, "GlobalConfig") or nil
    if not valid(global) then
        adapter.log("DIAG8 combat config: GlobalConfig unavailable")
        return
    end
    local combat = read_property(global, "Combat Config")
    if not valid(combat) then
        adapter.log("DIAG8 combat config: object unavailable")
        return
    end
    adapter.log("DIAG8 combat config: " .. tostring(class_text(combat)))
    local names = list_property_names(adapter, combat, "combat config")
    for _, name in ipairs(names) do
        local value = read_property(combat, name)
        adapter.log("DIAG8 combat property " .. name .. " = " .. safe_describe(value))
    end
    local functions = list_function_names(adapter, combat, "combat config", interesting)
    for index = 1, math.min(#functions, FUNCTION_LOG_LIMIT) do
        adapter.log("DIAG8 combat function " .. functions[index])
    end
end

local function dump_actor_config(adapter)
    local actor = valid(adapter.weapons) and read_property(adapter.weapons, "ActorConfig") or nil
    if not valid(actor) then
        adapter.log("DIAG8 actor config: unavailable")
        return
    end
    adapter.log("DIAG8 actor config: " .. tostring(class_text(actor)))
    for _, property in ipairs({"InitialTags", "Passive Abilities", "Passive GameplayEffects", "Abilities"}) do
        dump_interesting_array(adapter, actor, property, "actor " .. property)
    end
    -- Sub-objects of interest are logged by class only: dumping the nested
    -- input-binding map hit an unloaded object inside a ForEach callback and
    -- crashed UE4SS (v1.3.27). Never iterate nested config collections here.
    local names = list_property_names(adapter, actor, "actor config")
    for _, name in ipairs(names) do
        if interesting(name) then
            local value = safe_describe(read_property(actor, name))
            adapter.log("DIAG8 actor object " .. name .. " = " .. value)
        end
    end
end

local function dump_owner_components(adapter, state, owners)
    -- One global component scan: only components owned by the local player
    -- actors are interesting. Combat-ish component classes are dumped in
    -- detail and registered for continuous change sampling.
    local by_address, labels = {}, {}
    for label, owner in pairs(owners) do
        if valid(owner) then
            local ok, address = pcall(function() return owner:GetAddress() end)
            if ok and address then
                by_address[address] = label
            end
        end
    end
    local count, watched = 0, 0
    local ok = pcall(function()
        for _, component in ipairs(FindAllOf("ActorComponent") or {}) do
            if valid(component) then
                local owner, address
                pcall(function() owner = component:GetOwner() end)
                if valid(owner) then
                    pcall(function() address = owner:GetAddress() end)
                end
                local label = address and by_address[address]
                if label then
                    local cls = class_text(component)
                    if cls then
                        count = count + 1
                        adapter.log("DIAG8 component " .. label .. ": " .. cls)
                        if interesting(cls) and watched < 10 then
                            watched = watched + 1
                            local names = list_property_names(adapter, component, cls)
                            for index = 1, math.min(#names, 80) do
                                adapter.log("DIAG8 component property " .. cls .. "." .. names[index]
                                    .. " = " .. safe_describe(read_property(component, names[index])))
                            end
                            local functions = list_function_names(adapter, component, cls, interesting)
                            for index = 1, math.min(#functions, 80) do
                                adapter.log("DIAG8 component function " .. cls .. ": " .. functions[index])
                            end
                            state.watch_targets = state.watch_targets or {}
                            state.watch_targets[#state.watch_targets + 1] = {
                                object = component, label = cls, filter = nil,
                            }
                        end
                    end
                end
            end
        end
    end)
    if not ok then
        adapter.log("DIAG8 components: scan failed")
    end
    adapter.log("DIAG8 components: owned=" .. tostring(count) .. " watched=" .. tostring(watched))
end

local function dump_owner_objects(adapter, state, owners)
    state.watch_targets = state.watch_targets or {}
    for label, owner in pairs(owners) do
        if valid(owner) then
            adapter.log("DIAG8 owner " .. label .. ": " .. tostring(class_text(owner)))
            local names = list_property_names(adapter, owner, label)
            for index = 1, math.min(#names, 120) do
                if interesting(names[index]) then
                    adapter.log("DIAG8 owner property " .. label .. "." .. names[index]
                        .. " = " .. safe_describe(read_property(owner, names[index])))
                end
            end
            local functions = list_function_names(adapter, owner, label, interesting)
            for index = 1, math.min(#functions, 120) do
                adapter.log("DIAG8 owner function " .. label .. ": " .. functions[index])
            end
            if #state.watch_targets < 14 then
                state.watch_targets[#state.watch_targets + 1] = {
                    object = owner, label = label, filter = interesting,
                }
            end
        end
    end
end

local function weapon_config(adapter, id)
    local config
    pcall(function()
        local data = adapter.backpack:GetMainWeaponTableData(FName(id))
        local path = data.WeaponConfig:GetObjectID():GetAssetPathName():ToString()
        local object = StaticFindObject(path)
        if valid(object) then config = object end
    end)
    return config
end

local function dump_combo_entries(adapter, config, label)
    local combos = read_property(config, "Weapon Combos")
    if combos == nil then
        adapter.log("DIAG8 combos " .. label .. ": unavailable")
        return
    end
    local count
    pcall(function() count = #combos end)
    adapter.log("DIAG8 combos " .. label .. ": count=" .. tostring(count))
    pcall(function()
        local index = 0
        combos:ForEach(function(_, raw)
            index = index + 1
            if index > 8 then return end
            local entry = structure(raw)
            if not valid(entry) then
                adapter.log("DIAG8 combo " .. label .. "[" .. index .. "] invalid entry")
                return
            end
            adapter.log("DIAG8 combo " .. label .. "[" .. index .. "] " .. safe_describe(entry))
            pcall(function()
                adapter.log("DIAG8 combo " .. label .. "[" .. index .. "] class="
                    .. tostring(class_text(entry)) .. " full=" .. tostring(name_text(entry)))
            end)
            pcall(function()
                local names = list_property_names(adapter, entry, "combo entry")
                for property_index = 1, math.min(#names, 80) do
                    local field = read_property(entry, names[property_index])
                    adapter.log("DIAG8 combo " .. label .. "[" .. index .. "]."
                        .. names[property_index] .. " = " .. safe_describe(field))
                end
            end)
        end)
    end)
end

local function dump_weapon_combos(adapter)
    local ids = {}
    pcall(function()
        for _, id in ipairs(adapter:equipment()) do ids[#ids + 1] = id end
    end)
    if #ids == 0 then
        adapter.log("DIAG8 combos: no equipped weapons")
        return
    end
    for _, id in ipairs(ids) do
        local config = weapon_config(adapter, id)
        if config then
            dump_combo_entries(adapter, config, id)
        else
            adapter.log("DIAG8 combos " .. tostring(id) .. ": config unavailable")
        end
    end
end

local function dump_class_scan(adapter)
    local patterns = {"combo", "flow", "keep", "inherit", "continu", "talent",
        "chain", "switchstate", "attackstate", "actionstate", "inputstate"}
    local function matches(name)
        local lower = string.lower(name)
        for _, pattern in ipairs(patterns) do
            if lower:find(pattern, 1, true) then return true end
        end
        return false
    end
    local found, seen = {}, {}
    local function collect(class_name)
        local ok, list = pcall(function() return FindAllOf(class_name) end)
        if not ok or not list then return false end
        for _, cls in ipairs(list) do
            local name = name_text(cls)
            if name and not seen[name] and matches(name) then
                seen[name] = true
                found[#found + 1] = name
            end
        end
        return true
    end
    local ok = collect("BlueprintGeneratedClass")
    if not ok then
        collect("Class")
    end
    table.sort(found)
    for index = 1, math.min(#found, CLASS_LOG_LIMIT) do
        adapter.log("DIAG8 class: " .. found[index])
    end
    adapter.log("DIAG8 class scan: matches=" .. tostring(#found))
end

local function dump_player_class_functions(adapter)
    local pawn = adapter.pawn
    if not valid(pawn) then return end
    local functions = list_function_names(adapter, pawn, "player class", interesting)
    for index = 1, math.min(#functions, FUNCTION_LOG_LIMIT) do
        adapter.log("DIAG8 player function " .. functions[index])
    end
end

local function dump_initial_state(adapter, library, asc)
    local montage
    pcall(function()
        local current = adapter.pawn:GetCurrentMontage()
        if valid(current) then montage = name_text(current) end
    end)
    adapter.log("DIAG8 montage: " .. tostring(montage))
    local anim = anim_instance(adapter)
    if valid(anim) then
        adapter.log("DIAG8 anim: " .. tostring(class_text(anim)))
        local properties = dynamic_properties(adapter, anim, "anim", anim_interesting)
        for _, entry in ipairs(properties) do
            adapter.log("DIAG8 anim property " .. entry.name .. " = "
                .. safe_describe(read_property(anim, entry.name)))
        end
    else
        adapter.log("DIAG8 anim: unavailable")
    end
    local weapons = adapter.weapons
    if valid(weapons) then
        local current, transitioning
        pcall(function()
            current = weapons:GetCurrentWeaponIndex({TagName = FName("Weapon.Slot.Main")}, false)
        end)
        pcall(function() transitioning = weapons:IsInWeaponTransition() end)
        adapter.log("DIAG8 weapon state: current=" .. tostring(current)
            .. " transitioning=" .. tostring(transitioning))
    end
    local names = active_ability_names(adapter, library, asc)
    adapter.log("DIAG8 active abilities: "
        .. (names and (#names > 0 and table.concat(names, ", ") or "NONE") or "unavailable"))
end

local function run_section(adapter, name, fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok then
        adapter.log("DIAG8 section " .. name .. " failed: " .. tostring(err))
    end
end

local function static_dump(adapter)
    local library = ability_library()
    local asc = ability_system(adapter, library)
    adapter.log("DIAG8 ===== combo probe static dump begin =====")
    run_section(adapter, "ability input", dump_ability_input, adapter)
    run_section(adapter, "utility classes", dump_utility_classes, adapter)
    run_section(adapter, "granted abilities", dump_granted_abilities, adapter, asc)
    run_section(adapter, "owned tags", dump_tags, adapter, asc, adapter.combo_probe_state)
    -- Dormant: talent-tag GetGameplayTagCount queries are a known native-crash
    -- path in this build (unregistered tags). Not run any more.
    run_section(adapter, "runtime weapon data", dump_runtime_weapon_data, adapter)
    run_section(adapter, "weapon combos", dump_weapon_combos, adapter)
    run_section(adapter, "combat config", dump_global_combat_config, adapter)
    run_section(adapter, "actor config", dump_actor_config, adapter)
    local state = adapter.combo_probe_state or {}
    local playerstate
    pcall(function() playerstate = read_property(adapter.pc, "PlayerState") end)
    local owners = {pawn = adapter.pawn, pc = adapter.pc, playerstate = playerstate}
    run_section(adapter, "owner components", dump_owner_components, adapter, state, owners)
    run_section(adapter, "owner objects", dump_owner_objects, adapter, state, owners)
    run_section(adapter, "class scan", dump_class_scan, adapter)
    run_section(adapter, "player class functions", dump_player_class_functions, adapter)
    run_section(adapter, "initial state", dump_initial_state, adapter, library, asc)
    adapter.log("DIAG8 ===== combo probe static dump end =====")
end

-- ---------------------------------------------------------------------------
-- Dynamic sampling: log only values that change, so combo transitions stand
-- out in the log without flooding it.
-- ---------------------------------------------------------------------------
local FIXED_TAGS = {
    "CharacterState.Action", "CharacterState.InCombat", "CharacterState.Deflect",
    "CharacterState.Dead", "Ability.Action.Hun", "Ability.Action.Hun.Weapon.Switch",
    "Ability.Action.Hun.Weapon.Switch.Normal", "Ability.Action.Hun.CombatArt",
    "Ability.Action.Execution",
    -- Combo phase tags mined from PBZ.exe (see combo_intel.md section 6.3).
    "CharacterState.Action.Phase", "CharacterState.Action.Phase.Start",
    "CharacterState.Action.Phase.Act", "CharacterState.Action.Phase.Cancel",
    "CharacterState.Action.Phase.Combo",
    "CharacterState.Hitreact.Phase", "CharacterState.Hitreact.Phase.Combo",
    "CharacterState.Hitreact.Phase.EnableInputBuffer",
    "CharacterState.FlowIdle",
    "CharacterState.Hitreact.Endure.Stand.Abstract.Hun.SwitchAttack",
    "CharacterState.Talent.EnableDeflectWhenAttack",
    "CharacterState.Talent.EnableDashDuringLightAttack",
    "CharacterState.Talent.EnableDashCancelBAndDashB",
    "CharacterState.Talent.EnableDrawAttack",
}

local function new_state(generation)
    return {
        generation = generation,
        next_sample = 0,
        changes = 0,
        input = nil,
        input_props = nil,
        input_snapshot = {},
        anim = nil,
        anim_props = nil,
        anim_snapshot = {},
        montage = nil,
        active_signature = nil,
        weapon_state = nil,
        action_phase = nil,
        buffer_state = nil,
        flow = nil,
        was_switching = false,
        last_attack = nil,
        carry = nil,
        candidate_tags = nil,
        tag_proxies = nil,
        tag_counts = {},
        heartbeat = 0,
        limit_logged = false,
    }
end

local function ensure_state(adapter)
    local state = adapter.combo_probe_state
    if not state or state.generation ~= adapter.input_generation then
        state = new_state(adapter.input_generation)
        adapter.combo_probe_state = state
    end
    return state
end

local function log_change(adapter, state, line)
    if state.changes >= CHANGE_LIMIT then
        if not state.limit_logged then
            state.limit_logged = true
            adapter.log("PROBE change limit reached; further changes are not logged")
        end
        return
    end
    state.changes = state.changes + 1
    adapter.log("PROBE " .. line)
end

local function diff(adapter, state, label, before, after)
    if next(before) == nil then return end
    local keys, seen = {}, {}
    for key in pairs(after) do
        if before[key] ~= after[key] then keys[#keys + 1] = key end
        seen[key] = true
    end
    for key in pairs(before) do
        if not seen[key] then keys[#keys + 1] = key end
    end
    table.sort(keys)
    for _, key in ipairs(keys) do
        log_change(adapter, state, label .. "." .. key .. ": "
            .. tostring(before[key]) .. " -> " .. tostring(after[key]))
    end
end

local function watch_properties(adapter, state, label, key, object, name_filter, watched_key, snapshot_key)
    local ok, properties = pcall(dynamic_properties, adapter, object, label, name_filter)
    if not ok then
        adapter.log("PROBE " .. label .. " property watch failed: " .. tostring(properties))
        return
    end
    state[watched_key] = properties
    state[snapshot_key] = {}
    adapter.log("PROBE " .. label .. " properties watched: " .. tostring(#properties))
    for index = 1, math.min(#properties, 120) do
        adapter.log("PROBE watch " .. label .. "." .. properties[index].name
            .. " [" .. properties[index].kind .. "]")
    end
end

local function sample_input(adapter, state)
    local component = state.input
    if not valid(component) then
        component = ability_input_component(adapter)
        state.input = component
        state.input_props = nil
        state.input_snapshot = {}
        if valid(component) then
            adapter.log("PROBE watching ability input component: "
                .. tostring(class_text(component)))
        elseif not state.input_missing_logged then
            state.input_missing_logged = true
            adapter.log("PROBE ability input component unavailable")
        end
    end
    if not valid(component) then return end
    if not state.input_props then
        watch_properties(adapter, state, "input", nil, component, nil,
            "input_props", "input_snapshot")
    end
    local current = snapshot(component, state.input_props)
    diff(adapter, state, "input", state.input_snapshot, current)
    state.input_snapshot = current
end

local function sample_input_state(adapter, state)
    local component = state.input
    if not valid(component) then return end
    -- ActionPhase is a GameplayTag: read only its tag name (safe shallow read).
    local phase
    pcall(function()
        local value = read_property(component, "ActionPhase")
        if value then pcall(function() phase = value.TagName:ToString() end) end
    end)
    if phase ~= state.action_phase then
        log_change(adapter, state, "actionPhase: " .. tostring(state.action_phase)
            .. " -> " .. tostring(phase))
        state.action_phase = phase
    end
    -- Combo input buffer / input-set sizes: length reads are cheap and safe.
    local parts = {}
    for _, field in ipairs({"ValidBufferInputs", "CurrentInputSets", "InputBindings", "InputSets"}) do
        local count
        pcall(function() count = #read_property(component, field) end)
        parts[#parts + 1] = tostring(count)
    end
    local composite = table.concat(parts, "/")
    if composite ~= state.buffer_state then
        log_change(adapter, state, "inputCounts: " .. tostring(state.buffer_state)
            .. " -> " .. composite)
        state.buffer_state = composite
    end
end

local function sample_anim(adapter, state)
    local anim = state.anim
    if not valid(anim) then
        anim = anim_instance(adapter)
        state.anim = anim
        state.anim_props = nil
        state.anim_snapshot = {}
    end
    if not valid(anim) then return end
    if not state.anim_props then
        watch_properties(adapter, state, "anim", nil, anim, anim_interesting,
            "anim_props", "anim_snapshot")
    end
    local current = snapshot(anim, state.anim_props)
    diff(adapter, state, "anim", state.anim_snapshot, current)
    state.anim_snapshot = current
end

local function sample_montage(adapter, state)
    local montage
    pcall(function()
        local current = adapter.pawn:GetCurrentMontage()
        if valid(current) then montage = name_text(current) end
    end)
    if montage ~= state.montage then
        log_change(adapter, state, "montage: " .. tostring(state.montage)
            .. " -> " .. tostring(montage))
        state.montage = montage
    end
end

-- ---------------------------------------------------------------------------
-- v1.3.30: combo carry. The native combo progression is not exposed as a
-- readable counter, so the mod tracks the last light-attack stage from the
-- granted ability spec list. When a weapon-switch animation is cancelled by
-- dodge, the next attack of the new weapon is replaced with the inherited
-- (next) stage ability, emulating the 行云流水 talent across weapon switches.
-- ---------------------------------------------------------------------------
local CARRY_WINDOW = 3.0
local CARRY_RECENT = 2.5

-- The game's ability names encode the actual input sequence of the combo:
-- A, AA, AB, AAB, ABB, B, BB, ... (e.g. GA_Hun_HeiMoShang_AB_C). Special
-- variants end with Dash/Draw/DashDraw/Reinforced/Snap/Alt/Power/SWT, which are
-- stripped before the sequence match.
local ABILITY_SUFFIXES = {
    "_Snap_Reinforced", "_DashDraw", "_Dash", "_Draw", "_Snap", "_Reinforced",
    "_Alt", "_Power", "_SWT",
}

local function parse_ability(class_name)
    if type(class_name) ~= "string" then return nil end
    -- Granted spec.Ability names are CDO object names ("Default__GA_Hun_..._C").
    local clean = class_name:gsub("^Default__", "")
    local body = clean:match("^GA_Hun_(.+)_C$")
    if not body then return nil end
    local variant = ""
    for _, suffix in ipairs(ABILITY_SUFFIXES) do
        local stripped = body:match("^(.*)" .. suffix .. "$")
        if stripped then body, variant = stripped, suffix:sub(2); break end
    end
    local prefix, token = body:match("^(.-)_([AB]+)$")
    if not prefix or #token == 0 then return nil end
    return {prefix = prefix, token = token, variant = variant, name = class_name}
end

local function montage_token(montage_name)
    if type(montage_name) ~= "string" then return nil end
    local body = montage_name:gsub("_Montage$", "")
    for _, suffix in ipairs({"_DashDraw", "_Dash", "_Draw"}) do
        local stripped = body:match("^(.*)" .. suffix .. "$")
        if stripped then body = stripped; break end
    end
    return body:match("_([AB]+)$")
end

local function shared_prefix(a, b)
    local shared = 0
    for index = 1, math.min(#a, #b) do
        if a:sub(index, index) == b:sub(index, index) then shared = shared + 1 else break end
    end
    return shared
end

-- Pick the new weapon's ability that continues the inherited input string:
-- the exact next sequence first, then the closest same-length sequence ending
-- with the pressed input, then the furthest sequence still ending with it.
local function choose_carry_target(classes, prefix, target_token)
    local input_char = target_token:sub(-1)
    local exact, same_length, furthest
    for name in pairs(classes) do
        local parsed = parse_ability(name)
        if parsed and parsed.prefix == prefix then
            if parsed.token == target_token and parsed.variant == "" then
                exact = name
            elseif #parsed.token == #target_token and parsed.token:sub(-1) == input_char then
                local score = shared_prefix(parsed.token, target_token)
                if not same_length or score > same_length.score
                    or (score == same_length.score and parsed.variant == "") then
                    same_length = {name = name, score = score}
                end
            elseif parsed.token:sub(-1) == input_char then
                if not furthest or #parsed.token > furthest.length
                    or (#parsed.token == furthest.length and parsed.variant == "") then
                    furthest = {name = name, length = #parsed.token}
                end
            end
        end
    end
    if exact then return exact, "exact" end
    if same_length then return same_length.name, "same-length" end
    if furthest then return furthest.name, "furthest" end
    return nil
end

local function granted_ability_classes(asc)
    local map = {}
    if not asc then return map end
    pcall(function()
        local container = asc.ActivatableAbilities
        local items = container and container.Items
        if not items then return end
        items:ForEach(function(_, entry)
            -- pcall inside the C++ ForEach callback: a Lua error escaping it is
            -- what crashed the game in v1.3.27.
            pcall(function()
                local spec = structure(entry)
                local ability = read_property(spec, "Ability")
                local name = name_text(ability)
                if name and ability ~= nil then map[name] = ability end
            end)
        end)
    end)
    return map
end

local function track_switch(adapter, state, now)
    local switching = adapter.switch_animating and true or false
    if switching and not state.was_switching then
        adapter.combo_carry_snapshot = nil
        state.pending_carry = nil
        if adapter.config.ComboCarry ~= false then
            local last = state.last_attack
            if last and last.token and #last.token > 0 and (now - last.at) <= CARRY_RECENT then
                state.pending_carry = {
                    token = last.token, prefix = last.prefix, name = last.name, at = now,
                }
                adapter.combo_carry_snapshot = state.pending_carry
                adapter.log("CARRY snapshot: last input " .. tostring(last.token)
                    .. " (" .. tostring(last.name) .. ")")
            end
        end
    elseif not switching and state.was_switching then
        -- Switch animation finished without being cancelled by dodge: arm the
        -- carry anyway, so a dodge/attack right after the transition still
        -- inherits the combo stage.
        local pending = state.pending_carry
        if pending and adapter.config.ComboCarry ~= false then
            state.carry = {token = pending.token, prefix = pending.prefix,
                source = pending.name, expires = now + CARRY_WINDOW}
            adapter.log("CARRY armed after switch: inherit input "
                .. tostring(pending.token) .. " from " .. tostring(pending.name))
        end
        state.pending_carry = nil
        adapter.combo_carry_snapshot = nil
    end
    state.was_switching = switching
end

local function carry_tick(adapter, state, now)
    if adapter.config.ComboCarry == false then state.carry = nil; return end
    local carry = state.carry
    if not carry or not valid(adapter.pawn) then return end
    if now > carry.expires then
        adapter.log("CARRY expired (wanted input " .. tostring(carry.token) .. ")")
        state.carry = nil
        return
    end
    if adapter.switch_animating or not adapter.prepared then return end
    local montage_name
    pcall(function()
        local montage = adapter.pawn:GetCurrentMontage()
        if valid(montage) then montage_name = name_text(montage) end
    end)
    local token = montage_token(montage_name)
    -- Wait for the first attack after the switch: a single-input stage (A or B).
    if not token or #token ~= 1 then return end
    if carry.montage == montage_name then return end
    carry.montage = montage_name
    local library = valid(state.library) and state.library or ability_library()
    if not valid(library) then return end
    local asc = valid(state.asc) and state.asc or ability_system(adapter, library)
    if not valid(asc) then return end
    local classes = granted_ability_classes(asc)
    local active = active_ability_names(adapter, library, asc) or {}
    local start_name, start_parsed
    for _, name in ipairs(active) do
        local parsed = parse_ability(name)
        if parsed and #parsed.token == 1 and parsed.token == token then
            start_name, start_parsed = name, parsed
            break
        end
    end
    if not start_name then
        carry.montage = nil
        return
    end
    local target_token = carry.token .. token
    local target_name, match_kind = choose_carry_target(classes, start_parsed.prefix, target_token)
    if not target_name then
        adapter.log("CARRY apply skipped: no continuation for "
            .. tostring(start_parsed.prefix) .. " " .. tostring(carry.token)
            .. "+" .. tostring(token))
        state.carry = nil
        return
    end
    state.carry = nil
    local canceled = false
    local start_class = start_name:gsub("^Default__", "")
    pcall(function()
        for _, ability in ipairs(FindAllOf(start_class) or {}) do
            if valid(ability) then
                pcall(function() ability:SetCanBeCanceled(true) end)
                local ok = pcall(function() ability:K2_CancelAbility() end)
                canceled = canceled or ok
            end
        end
    end)
    local activated = false
    local target = classes[target_name]
    if target ~= nil then
        pcall(function() activated = asc:TryActivateAbilityByClass(target, true) == true end)
        if not activated then
            pcall(function() activated = asc:TryActivateAbilityByClass(target:GetClass(), true) == true end)
        end
    end
    adapter.log("CARRY apply: " .. tostring(start_name) .. " -> " .. tostring(target_name)
        .. " (" .. tostring(carry.token) .. "+" .. tostring(token) .. " => "
        .. tostring(target_token) .. ", match=" .. tostring(match_kind)
        .. ", canceled=" .. tostring(canceled) .. ", activated=" .. tostring(activated) .. ")")
    if not activated then
        -- Never swallow the player's attack input: restart the cancelled stage.
        local start = classes[start_name]
        if start ~= nil then
            pcall(function() asc:TryActivateAbilityByClass(start, true) end)
            pcall(function() asc:TryActivateAbilityByClass(start:GetClass(), true) end)
        end
        adapter.log("CARRY fallback: restarted " .. tostring(start_name))
    end
end

local function sample_abilities(adapter, state, library, asc, now)
    local names = active_ability_names(adapter, library, asc)
    if not names then return end
    local signature = table.concat(names, "|")
    if signature ~= state.active_signature then
        log_change(adapter, state, "active: "
            .. (#names > 0 and table.concat(names, ", ") or "NONE"))
        state.active_signature = signature
    end
    -- Track the newest attack input sequence for combo carry (A/AA/AB/ABB/B/BB...).
    local best
    for _, name in ipairs(names) do
        local parsed = parse_ability(name)
        if parsed and (not best or #parsed.token > best.token_len) then
            best = {name = name, prefix = parsed.prefix, token = parsed.token,
                token_len = #parsed.token, at = now}
        end
    end
    if best then state.last_attack = best end
end

local function sample_weapons(adapter, state)
    local current, transitioning, switching
    pcall(function()
        current = adapter.weapons:GetCurrentWeaponIndex({TagName = FName("Weapon.Slot.Main")}, false)
    end)
    pcall(function() transitioning = adapter.weapons:IsInWeaponTransition() end)
    switching = adapter.switch_animating
    local composite = tostring(current) .. "/" .. tostring(transitioning) .. "/" .. tostring(switching)
    if composite ~= state.weapon_state then
        log_change(adapter, state, "weapon: current=" .. tostring(current)
            .. " transitioning=" .. tostring(transitioning)
            .. " modSwitching=" .. tostring(switching))
        state.weapon_state = composite
    end
end

local function sample_flow_tags(adapter, state)
    local flow
    pcall(function()
        local tags = read_property(adapter.pawn, "FlowTags")
        if tags then
            -- FGameplayTagContainer: iterate its GameplayTags array.
            pcall(function()
                local nested = tags.GameplayTags
                if nested then tags = nested end
            end)
            local parts = {}
            tags:ForEach(function(_, item)
                local entry = structure(item)
                local name
                pcall(function() name = entry.TagName:ToString() end)
                parts[#parts + 1] = name or tostring(entry)
            end)
            flow = table.concat(parts, ",")
        end
    end)
    if flow ~= state.flow then
        log_change(adapter, state, "flowTags: " .. tostring(state.flow) .. " -> " .. tostring(flow))
        state.flow = flow
    end
end

local function sample_tags(adapter, state, asc)
    if not asc then return end
    if not state.tag_proxies then
        local names, seen = {}, {}
        for _, name in ipairs(FIXED_TAGS) do
            if not seen[name] then seen[name] = true; names[#names + 1] = name end
        end
        for _, name in ipairs(state.candidate_tags or {}) do
            if not seen[name] then seen[name] = true; names[#names + 1] = name end
        end
        state.tag_proxies = {}
        for _, name in ipairs(names) do
            state.tag_proxies[#state.tag_proxies + 1] = {name = name, value = {TagName = FName(name)}}
        end
        adapter.log("PROBE tag watches armed: " .. tostring(#state.tag_proxies))
    end
    local primed = state.tag_primed == true
    for _, entry in ipairs(state.tag_proxies) do
        local count = 0
        pcall(function() count = asc:GetGameplayTagCount(entry.value) end)
        if type(count) ~= "number" then count = 0 end
        local previous = state.tag_counts[entry.name] or 0
        if count ~= previous then
            if primed then
                log_change(adapter, state, "tag " .. entry.name .. ": "
                    .. tostring(previous) .. " -> " .. tostring(count))
            end
            state.tag_counts[entry.name] = count
        end
    end
    state.tag_primed = true
end

local function sample_targets(adapter, state)
    local targets = state.watch_targets or {}
    for index = #targets, 1, -1 do
        local target = targets[index]
        if not valid(target.object) then
            table.remove(targets, index)
        else
            if not target.props then
                local ok, properties = pcall(dynamic_properties, adapter, target.object,
                    target.label, target.filter)
                if not ok then
                    table.remove(targets, index)
                else
                    target.props = properties
                    target.snapshot = {}
                    adapter.log("PROBE " .. target.label .. " properties watched: "
                        .. tostring(#properties))
                    for entry_index = 1, math.min(#properties, 100) do
                        adapter.log("PROBE watch " .. target.label .. "."
                            .. properties[entry_index].name .. " [" .. properties[entry_index].kind .. "]")
                    end
                end
            end
            if target.props then
                local current = snapshot(target.object, target.props)
                diff(adapter, state, target.label, target.snapshot, current)
                target.snapshot = current
            end
        end
    end
end

local function sample(adapter, state, now)
    local library = state.library
    if not valid(library) then
        library = ability_library()
        state.library = library
    end
    local asc = state.asc
    if not valid(asc) then
        asc = ability_system(adapter, library)
        state.asc = asc
    end
    sample_input(adapter, state)
    sample_input_state(adapter, state)
    sample_anim(adapter, state)
    sample_montage(adapter, state)
    sample_abilities(adapter, state, library, asc, now)
    sample_weapons(adapter, state)
    sample_flow_tags(adapter, state)
    -- v1.3.29: gameplay-tag count queries are DISABLED. Calling
    -- asc:GetGameplayTagCount with a tag that is not registered in this build
    -- raises a native "TArray index out of range" exception (pcall cannot stop
    -- it) and crashed the game twice. Only direct property reads are sampled.
    sample_targets(adapter, state)
end

local function update(adapter)
    if not valid(adapter.pawn) then return end
    local time_ok, now = pcall(function() return adapter:input_time() end)
    if not time_ok or type(now) ~= "number" then return end
    local state = ensure_state(adapter)
    -- Per-tick combo-carry handling (cheap: one plain field + one montage read
    -- only while a carry is armed).
    track_switch(adapter, state, now)
    carry_tick(adapter, state, now)
    if now < state.next_sample then return end
    state.next_sample = now + SAMPLE_SECONDS
    if not adapter:alive() or not adapter.prepared then return end
    if not state.armed then
        state.armed = true
        adapter.log("PROBE combo probe armed (sampling every " .. SAMPLE_SECONDS .. "s)")
    end
    local ok, err = pcall(sample, adapter, state, now)
    if not ok and not state.sample_error_logged then
        state.sample_error_logged = true
        adapter.log("PROBE sample error: " .. tostring(err))
    end
    if now - state.heartbeat >= 10 then
        state.heartbeat = now
        adapter.log("PROBE heartbeat changes=" .. tostring(state.changes)
            .. " active=" .. tostring(state.active_signature or "?"))
    end
end

local function dump(adapter)
    local state = ensure_state(adapter)
    local ok, err = pcall(static_dump, adapter)
    if not ok then
        adapter.log("PROBE static dump error: " .. tostring(err))
    end
    adapter.log("PROBE static dump done (changes so far=" .. tostring(state.changes) .. ")")
end

function M.attach(adapter)
    function adapter:update_combo_probe()
        local ok, err = pcall(update, self)
        if not ok and not self.combo_probe_disabled then
            self.combo_probe_disabled = true
            self.log("PROBE disabled after error: " .. tostring(err))
        end
    end
    function adapter:dump_combo_probe()
        pcall(dump, self)
    end
    -- compat_switch owns cancel_switch_animation; compat_combat calls it when a
    -- switch animation is cancelled by dodge. Wrap it to arm the combo carry
    -- with the stage snapshot taken when that switch started.
    local original_cancel = adapter.cancel_switch_animation
    if type(original_cancel) == "function" then
        adapter.cancel_switch_animation = function(self, ...)
            if self.config.ComboCarry ~= false then
                local ok, err = pcall(function()
                    local snapshot = self.combo_carry_snapshot
                    if snapshot and valid(self.pawn) then
                        local state = ensure_state(self)
                        local now = self:input_time()
                        state.carry = {token = snapshot.token, prefix = snapshot.prefix,
                            source = snapshot.name, expires = now + CARRY_WINDOW}
                        self.log("CARRY armed: inherit input " .. tostring(snapshot.token)
                            .. " from " .. tostring(snapshot.name))
                    end
                    self.combo_carry_snapshot = nil
                    local state = ensure_state(self)
                    state.pending_carry = nil
                end)
                if not ok then self.log("CARRY arm error: " .. tostring(err)) end
            end
            return original_cancel(self, ...)
        end
    end
end

return M
