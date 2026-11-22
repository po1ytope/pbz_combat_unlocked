local PREFIX = "[pbz_combat_unlocked] "
local function log(message) print(PREFIX .. tostring(message) .. "\n") end
local function disable(message)
    pcall(function()
        require("bridge").write('{"enabled":false,"slots":["","","",""],"activeId":""}\n')
    end)
    log("Disabled: " .. message)
end
local Core = require("core")
local ok, raw = pcall(require, "config")
if not ok then disable("Config not loaded: " .. tostring(raw)); return end
local config, error_message = Core.validate(raw)
if not config then disable(error_message); return end
if not config.Enabled then
    require("bridge").write('{"enabled":false,"slots":["","","",""],"activeId":""}\n')
    log("Disabled in config.lua"); return
end
local bindings_ok, overrides = pcall(require, "keybinds")
if not bindings_ok then disable("keybinds.lua not loaded: " .. tostring(overrides)); return end
local bindings, binding_error = Core.bindings(config, overrides)
if not bindings then disable(binding_error); return end
local Bridge=require("bridge")
pcall(Bridge.resolve)
log("State directory: " .. tostring(Bridge.directory))
local saved_options=Bridge.read_settings()
if saved_options then for key,value in pairs(saved_options) do config[key]=value end end
-- Commands belong to this launch only. Do not let a new HUD consume the last
-- saved state.json request while the player inventory is still loading.
Bridge.write(Bridge.initial_state(config))
local adapter = require("pbz").new(config, log)
require("compat_switch").attach(adapter)
require("compat_hud").attach(adapter)
require("compat_equipment").attach(adapter)
require("compat_combat").attach(adapter)
require("compat_combo").attach(adapter)
adapter.binding_reservations = bindings.reserved
adapter.binding_hints = bindings.hints
local state, queued, errors, tick, logged_errors = Core.new(), false, 0, 0, 0
local input_generation
local previous_status
local previous_allowed
log("v1.3.45 loaded.")
-- Keep the async callback strongly rooted for the lifetime of the Lua mod.
PhantomArsenalRuntime = {adapter = adapter}

-- Never let an async callback retain UObject references or touch Unreal memory.
-- One queued job maximum, even when paused/loading or when the game stalls.
PhantomArsenalRuntime.poll = function()
    if queued then return false end
    queued = true
    ExecuteInGameThread(function()
        local success, problem = pcall(function()
            tick = tick + 1
            if tick % 30 == 1 or not adapter:alive() then adapter:refresh() end
            if tick % 120 == 1 then
                local status = adapter:status()
                if status ~= previous_status then log(status); previous_status = status end
            end
            if not adapter:alive() then
                adapter:release_combat()
                previous_allowed = false
                state = Core.new()
                return
            end
            if input_generation ~= adapter.input_generation then
                state = Core.new()
                input_generation = adapter.input_generation
            end
            if tick % 30 == 0 then adapter:sync_options();adapter:sync_assignments() end
            local allowed = adapter:allowed()
            if allowed and (not adapter.prepared or not previous_allowed) then
                -- Menu/preset changes are applied immediately when gameplay resumes.
                adapter:prepare(true)
                adapter:sync_assignments()
            elseif allowed and tick % 120 == 0 then
                adapter:prepare()
            end
            previous_allowed = allowed
            if allowed and adapter.deferred_slot then
                if adapter:dispatch("weapon_" .. adapter.deferred_slot) then adapter.deferred_slot = nil end
            end
            local now = adapter:input_time()
            local command, diagnostic = Core.bound_input(state, bindings, adapter:read_bindings(bindings),
                allowed and adapter.prepared, now, config.HoldToSheatheSeconds, config.HoldToSheatheEnabled)
            if command then adapter:dispatch(command) end
            -- Native switch / shadow-arm keys: one "next slot" step per press.
            -- Edges are tracked even outside allowed frames so a key held
            -- through a menu never fires a stray switch on resume.
            local cycle = adapter:poll_cycles(allowed and adapter.prepared)
            if cycle and allowed then adapter:dispatch(cycle) end
            if diagnostic then
                log(adapter:status())
                log("Gameplay allowed=" .. tostring(allowed))
                adapter:refresh_slots(); adapter:report()
            end
            adapter:update_combat()
            adapter:update_combo_probe()
            adapter:update_secondary()
            adapter:update_hud()
            adapter:update_equipment()
            adapter:publish()
            -- v1.3.29: the one-shot DIAG8 reflection dump is intentionally not
            -- triggered. Its data was captured in v1.3.27/28; the deep-reflection
            -- paths are the only ones that ever crashed UE4SS, so a normal run
            -- now performs passive sampling only.
        end)
        queued = false
        if not success then
            errors = errors + 1
            logged_errors = logged_errors + 1
            state = Core.new()
            if logged_errors <= 8 then log("Runtime error: " .. tostring(problem)) end
            if errors >= 8 then
                config.Enabled = false
                local restored, why = pcall(function() adapter:restore() end)
                log(restored and "Disabled; native mappings restored. Restart game before retrying."
                    or ("Disabled. Restart game to restore controls: " .. tostring(why)))
            end
        else
            errors = 0
        end
    end)
    return not config.Enabled
end
LoopAsync(config.PollIntervalMs, PhantomArsenalRuntime.poll)
