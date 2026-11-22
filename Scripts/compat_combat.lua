-- Port combat additions through reflected game functions on the game thread.
local M = {}
local CAMERA_NAME = "PhantomArsenalCrowd"
local DEAD = "CharacterState.Dead"
local ORBIT = "CharacterState.AbilityState.SnakeDual.HasProjectile.Drone"
local KEEP = "CharacterState.WeaponUpgrade.SnakeDual.KeepProjectile"
local ART = "Ability.Action.Hun.CombatArt"
local ART_BASE = "/PBZCombatAsset/Prototypes/Abilities/Base/BP_CombatArt_Base.BP_CombatArt_Base_C"
local DODGE = "/PBZDeflectSystem/Input/IA_PerfectDodge.IA_PerfectDodge"
local SNAKE = "/PBZCombatAsset/ActorData/Players/Hun/Abilities/SnakeDual/Passive/GA_Hun_SnakeDual_Passive.GA_Hun_SnakeDual_Passive_C"
local LOW = "CharacterState.CanWeakExecute.LowHealth"
local EXCLUDED = {"CharacterState.CanNotBeExecuted", "CharacterType.AI.Boss", "CharacterType.GiantEnemy",
    "CharacterType.Animal", "CharacterState.Immortal.Generic", "CharacterState.Unselectable",
    "CharacterState.Stand.Invulnerable", "Driver.Driving", "CharacterState.HitReact.State.Executing"}
local ZERO = {X=0,Y=0,Z=0}

local function valid(object) return object and object:IsValid() end
local function same(a,b)
    return valid(a) and valid(b) and a:GetAddress() == b:GetAddress()
end
local tags = {}
local function tag(name)
    if not tags[name] then tags[name] = {TagName=FName(name)} end
    return tags[name]
end
local function has(asc,name) return asc:HasMatchingGameplayTag(tag(name)) end
local function native(path)
    local object = StaticFindObject(path)
    assert(valid(object),"Missing "..path)
    return object
end
local function combat_context(state, adapter)
    if not valid(state.library) then
        state.library = native("/Script/GameplayAbilities.Default__AbilitySystemBlueprintLibrary")
    end
    return state.library, state.library:GetAbilitySystemComponent(adapter.pawn)
end

local function find_abilities(asc, library, pawn, class)
    local handles, abilities = {}, {}
    asc:GetAllAbilities(handles)
    for _, handle in ipairs(handles) do
        local instance = {}
        local ability = library:GetGameplayAbilityFromSpecHandle(asc,handle,instance)
        if instance.bIsInstance and valid(ability) and ability:IsA(class)
            and same(ability:GetAvatarActorFromActorInfo(),pawn)
            and library:IsGameplayAbilityActive(ability) then
            abilities[#abilities+1] = ability
        end
    end
    return abilities
end

-- v1.3.32: dodge-cancel reliability helpers. The synthetic Enhanced Input
-- trigger can be swallowed by the input component on the cancel frame; these
-- helpers detect whether a dodge actually started and, as a last resort,
-- activate the dodge gameplay ability directly through GAS.
local DODGE_ABILITY_PATTERNS = {"AdvancedDash", "SpecialDash"}
local function passive_ability(name)
    return type(name) == "string" and name:find("Passive", 1, true) ~= nil
end

local function granted_ability_map(asc)
    local map, order = {}, {}
    if not asc then return map, order end
    pcall(function()
        local container = asc.ActivatableAbilities
        local items = container and container.Items
        if not items then return end
        items:ForEach(function(_, entry)
            pcall(function()
                local spec = entry
                pcall(function() if entry.get then spec = entry:get() end end)
                local ability = spec and spec.Ability
                local name
                pcall(function() name = ability and ability:GetFName():ToString() end)
                if name and ability ~= nil then
                    if not map[name] then order[#order + 1] = name end
                    map[name] = ability
                end
            end)
        end)
    end)
    return map, order
end

local function current_montage_name(pawn)
    local name
    pcall(function()
        local montage = pawn:GetCurrentMontage()
        if valid(montage) then name = montage:GetFName():ToString() end
    end)
    return name
end

local function dodge_started(asc, pawn)
    local montage = current_montage_name(pawn)
    if montage then
        local lower = string.lower(montage)
        if lower:find("dash", 1, true) or lower:find("dodge", 1, true)
            or lower:find("evade", 1, true) then
            return true, "montage:" .. montage
        end
    end
    local found
    pcall(function()
        local container = asc.ActivatableAbilities
        local items = container and container.Items
        if not items then return end
        items:ForEach(function(_, entry)
            pcall(function()
                local spec = entry
                pcall(function() if entry.get then spec = entry:get() end end)
                local active = spec and spec.ActiveCount
                if type(active) == "number" and active > 0 then
                    local name
                    pcall(function() name = spec.Ability and spec.Ability:GetFName():ToString() end)
                    if name and not passive_ability(name) then
                        for _, pattern in ipairs(DODGE_ABILITY_PATTERNS) do
                            if name:find(pattern, 1, true) then found = name; return end
                        end
                    end
                end
            end)
        end)
    end)
    if found then return true, "ability:" .. found end
    return false
end

local function activate_dodge_directly(asc, adapter)
    local map, order = granted_ability_map(asc)
    local weapon = ""
    pcall(function() weapon = tostring(adapter:active_id() or "") end)
    local groups = {{pattern = "AdvancedDash", bonus = 2}, {pattern = "SpecialDash", bonus = 0}}
    for _, group in ipairs(groups) do
        local candidates = {}
        for _, name in ipairs(order) do
            if name:find(group.pattern, 1, true) and not passive_ability(name)
                and not name:find("Continuous", 1, true) then
                local score = group.bonus
                if weapon ~= "" and name:find(weapon, 1, true) then score = score + 4 end
                if name:find("Common", 1, true) then score = score + 1 end
                if name:find("Unarmed", 1, true) then score = score + 1 end
                candidates[#candidates + 1] = {name = name, ability = map[name], score = score}
            end
        end
        table.sort(candidates, function(a, b) return a.score > b.score end)
        for _, candidate in ipairs(candidates) do
            local ability = candidate.ability
            local ok, activated = pcall(function()
                return asc:TryActivateAbilityByClass(ability, true)
            end)
            if ok and activated == true then return true, candidate.name end
            local cls
            pcall(function() cls = ability:GetClass() end)
            if cls ~= nil then
                local ok2, activated2 = pcall(function()
                    return asc:TryActivateAbilityByClass(cls, true)
                end)
                if ok2 and activated2 == true then return true, candidate.name end
            end
        end
    end
    return false
end

local function try_dodge(state, adapter, asc, library, pressed, now)
    if state.dodge_pending then
        local pending = state.dodge_pending
        if now >= pending.expires then state.dodge_pending = nil; return end
        for _, ability in ipairs(pending.abilities) do
            if valid(ability) and library:IsGameplayAbilityActive(ability) then return true end
        end
        state.dodge_pending = nil
        adapter.input:ForceTrigger(pending.action)
        return true
    end
    if not pressed or not has(asc,ART) then return end
    local class, action = StaticFindObject(ART_BASE), StaticFindObject(DODGE)
    if not valid(action) then action = LoadAsset(DODGE) end
    if not valid(class) or not valid(action) then return end
    local abilities = find_abilities(asc,library,adapter.pawn,class)
    if #abilities == 0 then return end
    for _, ability in ipairs(abilities) do
        ability:SetCanBeCanceled(true)
        ability:K2_CancelAbility()
    end
    for _, ability in ipairs(abilities) do
        if valid(ability) and library:IsGameplayAbilityActive(ability) then
            state.dodge_pending = {abilities=abilities,action=action,expires=now+0.15}
            return true
        end
    end
    adapter.input:ForceTrigger(action)
    return true
end

-- v1.3.10: dodge cancels the weapon-switch animation for every weapon.
-- This UE4SS build exposes neither CancelAllAbilities nor GetAllAbilities, so
-- walk every loaded GameplayAbility instance (FindAllOf) and cancel the active
-- switch attack (the same thing the game allows natively for some weapons).
-- Fall back to stopping the switch montage for montage-only switch attacks.
local function cancel_switch_with_dodge(state, adapter, asc, library, now)
    if not adapter or adapter.config.DodgeCancelsSwitch == false then return false end
    -- If the dodge already started natively, do not cancel it again.
    local montage_name
    pcall(function()
        local montage = adapter.pawn:GetCurrentMontage()
        if valid(montage) then montage_name = montage:GetFName():ToString() end
    end)
    if montage_name and not adapter.switch_dodge_montage_logged then
        adapter.switch_dodge_montage_logged = true
        adapter.log("Switch dodge: current montage = " .. tostring(montage_name))
    end
    if montage_name then
        local lower = string.lower(montage_name)
        if lower:find("dodge", 1, true) or lower:find("evade", 1, true)
            or lower:find("perfectstep", 1, true) or lower:find("sidestep", 1, true)
            or lower:find("dash", 1, true) then
            return true
        end
    end
    -- v1.3.11: cancel the live per-weapon switch-attack ability instance
    -- (class list recorded when the switch started). NEVER stop the montage
    -- without ending its ability: that leaves the character frozen.
    local canceled, names = 0, {}
    local abilities = {}
    if adapter.find_switch_abilities then
        pcall(function() abilities = adapter:find_switch_abilities() or {} end)
    end
    for _, ability in ipairs(abilities) do
        local ok_active, is_active = pcall(function()
            return library:IsGameplayAbilityActive(ability)
        end)
        -- FindAllOf only returns live (non-default) instances; if the active
        -- check is unavailable just try to cancel, it is the switch attack.
        if (not ok_active) or is_active then
            local ok_name, class_name = pcall(function()
                return ability:GetClass():GetFName():ToString()
            end)
            local label = ok_name and tostring(class_name) or "?"
            pcall(function() ability:SetCanBeCanceled(true) end)
            local ok_cancel = pcall(function() ability:K2_CancelAbility() end)
            if ok_cancel then
                canceled = canceled + 1
                names[#names + 1] = label
            end
        end
    end
    if canceled == 0 then
        if not adapter.switch_dodge_cancel_logged then
            adapter.switch_dodge_cancel_logged = true
            local known = adapter.switch_attack_classes
            adapter.log("Dodge during switch: no active switch attack instance"
                .. (known and #known > 0 and (" (classes: " .. table.concat(known, ", ") .. ")") or " (no class list)"))
        end
        return false
    end
    if adapter.cancel_switch_animation then
        pcall(function() adapter:cancel_switch_animation() end)
    end
    local action = StaticFindObject(DODGE)
    if not valid(action) then action = LoadAsset(DODGE) end
    if valid(action) and valid(adapter.input) then pcall(function() adapter.input:ForceTrigger(action) end) end
    -- v1.3.32: the synthetic Enhanced Input trigger can be swallowed on the
    -- cancel frame, which left the character standing after the switch
    -- animation disappeared. A follow-up state machine re-triggers the input
    -- and, as a last resort, activates the dodge gameplay ability directly.
    state.switch_dodge_follow = {
        action = DODGE, started = now, next_at = now + 0.02, attempts = 0,
    }
    adapter.log("Switch animation dodge-cancelled (" .. (canceled > 0
        and ("abilities: " .. table.concat(names, ", ")) or "montage stop") .. ")")
    adapter.log("Switch dodge: action=" .. (valid(action) and tostring(action) or "MISSING"))
    return true
end

local function release_orbit(state)
    local lease = state.orbit
    if lease and valid(lease.asc) then
        lease.utils:RemoveLooseGameplayTagForSystem(lease.asc,tag(KEEP),false)
    end
    state.orbit = nil
end

local function update_orbit(state, adapter, asc, library, pressed)
    if not has(asc,ORBIT) then release_orbit(state); return end
    if not state.orbit and not has(asc,KEEP) then
        local utils = native("/Script/SGameUtils.Default__AbilityUtils")
        utils:AddLooseGameplayTagForSystem(asc,tag(KEEP),false)
        state.orbit = {asc=asc,utils=utils}
    end
    if not pressed then return end
    local current = adapter.weapons:GetCurrentWeaponIndex(tag("Weapon.Slot.Main"),false)
    if (adapter:equipment()[current+1] or ""):lower() ~= "snakedual" then return end
    local class = StaticFindObject(SNAKE)
    if not valid(class) then return end
    for _, ability in ipairs(find_abilities(asc,library,adapter.pawn,class)) do
        if same(ability["Character Weapons Component"],adapter.weapons) then
            ability["Force Cancel Projectile"](ability)
            release_orbit(state)
            state.orbit_active = has(asc,ORBIT)
            return
        end
    end
end

local function set_distance(state, distance, blend)
    if valid(state.camera) and state.distance ~= distance then
        state.camera:SetAdditiveParameter_Distance(FName(CAMERA_NAME,1),distance,blend)
        state.distance = distance
    end
end

local function clear_indicators(state, current)
    for key, component in pairs(state.indicators) do
        if not current or not current[key] then
            if valid(component) then component:SetForceShowExecutionWidget(false) end
            state.indicators[key] = nil
        end
    end
end

local function sample(state, adapter, library)
    local pawn = adapter.pawn
    local position = pawn:K2_GetActorLocation()
    local actors, seen, visible = {}, {}, {}
    if not state.pawn_type then
        local blueprint = native("/Script/ProjectPBZ.Default__PBZBlueprintFunctionLibrary")
        state.overlap = native("/Script/Engine.Default__KismetSystemLibrary")
        state.pawn_class = native("/Script/Engine.Pawn")
        state.faction = native("/Script/SGameCombatSystem.Default__FactionUtils")
        state.execution = native("/Script/SGameExecution.ExecutionComponent")
        state.pawn_type = blueprint:ConvertToObjectType(2) -- ECC_Pawn
    end
    state.overlap:SphereOverlapActors(pawn,position,1400,{state.pawn_type},state.pawn_class,{pawn},actors)
    local count = 0
    for _, enemy in ipairs(actors) do
        if valid(enemy) and not seen[enemy:GetAddress()] and state.faction:GetFactionRelation(pawn,enemy) == 2 then
            local key = enemy:GetAddress()
            seen[key] = true
            local location = enemy:K2_GetActorLocation()
            local dx,dy = location.X-position.X,location.Y-position.Y
            local distance = dx*dx+dy*dy
            local asc = library:GetAbilitySystemComponent(enemy)
            if valid(asc) and not has(asc,DEAD) and math.abs(location.Z-position.Z) <= 300
                and distance <= 1400*1400 and adapter.pc:LineOfSightTo(enemy,ZERO,false) then
                count = count+1
                -- Keep the native prompt only while the game considers this enemy weakened.
                if distance <= 500*500 and has(asc,LOW) then
                    local excluded = false
                    for _, name in ipairs(EXCLUDED) do
                        if has(asc,name) then excluded = true; break end
                    end
                    if not excluded then
                        local component = enemy:GetComponentByClass(state.execution)
                        if valid(component) and component:GetPrimaryTargetPoint(tag("Execution.Type.Combat"),{}) then
                            if not same(state.indicators[key],component) then
                                component:SetForceShowExecutionWidget(true)
                                state.indicators[key] = component
                            end
                            visible[key] = true
                        end
                    end
                end
            end
        end
    end
    clear_indicators(state,visible)
    return count
end

local function update_crowd(state, adapter, library, allowed, in_combat, now)
    if not allowed or not in_combat then
        set_distance(state,0,0.5)
        clear_indicators(state)
        state.next_sample, state.wanted = nil,nil
        return
    end
    if state.next_sample and now < state.next_sample then return end
    state.next_sample = now+0.25
    if not valid(state.camera) then
        state.camera = adapter.pawn:GetComponentByClass(native("/Script/AdvancedThirdPersonCamera.ATPCCameraComponent"))
        state.distance = 0
    end
    local lock = valid(state.camera) and state.camera:GetCameraLockOnTargetObject()
    if valid(lock) and valid(lock:GetTargetActor(FName("LockView"))) then
        set_distance(state,0,0.5)
        clear_indicators(state)
        state.wanted = nil
        return
    end
    local count = sample(state,adapter,library)
    local desired = count < 2 and 0 or math.min(220,70+(count-2)*45)
    if desired ~= state.wanted then state.wanted,state.wanted_at = desired,now end
    if desired >= state.distance or now-state.wanted_at >= 0.6 then
        set_distance(state,desired,desired > state.distance and 0.65 or 1)
    end
end

function M.attach(adapter)
    local original_restore = adapter.restore
    local state
    local function release()
        if not state then return end
        pcall(release_orbit,state)
        pcall(set_distance,state,0,0.35)
        pcall(clear_indicators,state)
        state = nil
    end

    function adapter:restore()
        release()
        return original_restore(self)
    end

    function adapter:release_combat() release() end

    function adapter:protect_orbit(weapon)
        return state and state.orbit_active and weapon and weapon:lower() == "snakedual"
    end

    function adapter:update_combat()
        if not state or state.generation ~= self.input_generation then
            release()
            state = {generation=self.input_generation,indicators={},distance=0,errors={},retry={},
                r1_key={KeyName=FName("Gamepad_RightShoulder")}}
        end
        local now = self:input_time()
        local function run(name, action, ...)
            if state.retry[name] and now < state.retry[name] then return end
            local ok, result, second = pcall(action,state,self,...)
            if ok then return result, second end
            state.retry[name] = now+2
            if not state.errors[name] then
                self.log("Lua "..name.." unavailable: "..tostring(result))
                state.errors[name] = true
            end
            if name == "crowd camera and execution prompt" then
                pcall(set_distance,state,0,0.5)
                pcall(clear_indicators,state)
            end
        end
        local library, asc = run("combat context",combat_context)
        if not library then return end
        if not valid(asc) or has(asc,DEAD) then release(); return end
        -- v1.3.11: keep the live switch-attack ability dodge-cancelable for the
        -- whole switch window (the native default attack is; the per-weapon
        -- *_SWT_* ones are not, which is why dodge gets locked).
        if adapter.switch_animating and adapter.find_switch_abilities
            and (not state.next_cancelable or now >= state.next_cancelable) then
            state.next_cancelable = now + 0.05
            pcall(function()
                local classes = adapter.switch_attack_classes or {}
                for _, name in ipairs(classes) do
                    if not tostring(name):find("ChangeShachi", 1, true)
                        and not tostring(name):find("ChangeWeapon", 1, true) then
                        local objects = FindAllOf(name)
                        for _, ability in ipairs(objects or {}) do
                            pcall(function() ability:SetCanBeCanceled(true) end)
                        end
                    end
                end
            end)
        end
        -- v1.3.32: verify that the dodge which cancelled the switch animation
        -- actually starts; retrigger the input, then fall back to activating
        -- the dodge ability directly so the dodge is never silently lost.
        if state.switch_dodge_follow then
            local follow = state.switch_dodge_follow
            local ok_dodge, how = dodge_started(asc, self.pawn)
            if ok_dodge and now >= follow.started + 0.02 then
                self.log("Switch dodge: dodge started (" .. tostring(how) .. ")")
                state.switch_dodge_follow = nil
            elseif now >= follow.next_at then
                follow.attempts = follow.attempts + 1
                if follow.attempts <= 2 then
                    local action = StaticFindObject(follow.action)
                    if not valid(action) then action = LoadAsset(follow.action) end
                    if valid(action) and valid(self.input) then
                        local retry_ok, retry_err = pcall(function()
                            self.input:ForceTrigger(action)
                        end)
                        self.log("Switch dodge: retrigger " .. follow.attempts
                            .. " ok=" .. tostring(retry_ok)
                            .. (retry_ok and "" or (" (" .. tostring(retry_err) .. ")")))
                    else
                        self.log("Switch dodge: input action unavailable")
                    end
                    follow.next_at = now + 0.07
                elseif follow.attempts <= 4 then
                    -- The input route failed: activate the dodge ability through
                    -- GAS directly (twice, in case the first frame is blocked).
                    local activated, name = activate_dodge_directly(asc, self)
                    self.log("Switch dodge: direct ability fallback " .. follow.attempts
                        .. " activated=" .. tostring(activated) .. " (" .. tostring(name) .. ")")
                    if activated then
                        state.switch_dodge_follow = nil
                    else
                        follow.next_at = now + 0.15
                    end
                else
                    self.log("Switch dodge: FAILED to start a dodge")
                    state.switch_dodge_follow = nil
                end
            end
        end
        local down = self.pc:IsInputKeyDown(state.r1_key)
        local executing = has(asc,"Ability.Action.Execution")
        local allowed = self:secondary_can_wait() and not self.pawn:IsCharacterFrozen() and not executing
        if not allowed then
            state.r1_armed, state.dodge_pending = false,nil
        elseif not down then
            state.r1_armed = true
        end
        -- Raw (un-gated) dodge edges: during a weapon-switch animation the
        -- character can be frozen, which makes the regular "allowed" gate false,
        -- yet dodge must still cancel the switch.
        if not down then state.r1_armed_raw = true end
        local pressed_raw = state.r1_armed_raw and down and not state.r1_down_raw
        state.r1_down_raw = down
        local shifts_down = false
        pcall(function()
            shifts_down = self.pc:IsInputKeyDown({KeyName = FName("LeftShift")}) == true
                or self.pc:IsInputKeyDown({KeyName = FName("RightShift")}) == true
        end)
        if not shifts_down then state.shift_armed_raw = true end
        local shift_pressed_raw = state.shift_armed_raw and shifts_down and not state.shift_down_raw
        state.shift_down_raw = shifts_down
        local switch_canceled = false
        if adapter.switch_animating and not executing and (pressed_raw or shift_pressed_raw) then
            switch_canceled = run("switch dodge cancel", cancel_switch_with_dodge, asc, library, now) or false
        end
        local pressed = allowed and state.r1_armed and down and not state.r1_down
        state.r1_down = down
        if not allowed then
            state.shift_armed = false
        elseif not shifts_down then
            state.shift_armed = true
        end
        local shift_pressed = allowed and state.shift_armed and shifts_down and not state.shift_down
        state.shift_down = shifts_down
        if switch_canceled then pressed = false end
        local canceled = allowed and run("L2 dodge cancel",try_dodge,asc,library,pressed,now)
        state.orbit_active = has(asc,ORBIT)
        if allowed or state.orbit then
            run("SnakeDual orbit",update_orbit,asc,library,pressed and not canceled)
        end
        run("crowd camera and execution prompt",update_crowd,library,self:allowed() and not executing,
            has(asc,"CharacterState.InCombat") or has(asc,"AI.State.Combat"),now)
    end
end

return M