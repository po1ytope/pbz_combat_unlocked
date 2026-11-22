-- Strict text interchange with the native JavaScript UI. Never evaluates files.
-- Persistent state (loadout.ini, secondary-loadout.ini, settings.ini, state.json)
-- lives INSIDE the mod folder. The game installation is never written to.
-- v1.2: older builds pointed at ProjectPBZ/Saved/PhantomArsenal, a folder that
-- no longer exists on a clean install: every save silently failed and the HUD /
-- equipment screen kept showing the old weapon icons. Writing next to this
-- script (which is writable even under Program Files) fixes that for good.
local M = {}
local script_directory = debug.getinfo(1, "S").source:match("^@(.*[/\\])")
M.directory = script_directory

local function writable(directory)
    if type(directory) ~= "string" or directory == "" then return false end
    local file = io.open(directory .. "phantom-arsenal-probe.tmp", "w")
    if not file then return false end
    local written = file:write("probe")
    file:close()
    if not written then return false end
    pcall(os.remove, directory .. "phantom-arsenal-probe.tmp")
    return true
end

local function normalize(directory)
    if type(directory) ~= "string" or directory == "" then return nil end
    directory = directory:gsub("/", "\\")
    if directory:sub(-1) ~= "\\" then directory = directory .. "\\" end
    return directory
end

-- Read-only view of the game's own Saved directory (used to read the player's
-- remapped switch keys). Nothing here ever writes to the game installation.
local project_saved
local function readable(path)
    local file = io.open(path, "rb")
    if not file then return false end
    file:close()
    return true
end
function M.project_saved_directory()
    if project_saved then return project_saved end
    local candidates = {}
    local function add(directory)
        directory = normalize(directory)
        if directory and directory ~= "" then candidates[#candidates + 1] = directory end
    end
    -- 1) Relative to this script: <game>\platform\steam\ue4ss\Mods\<mod>\Scripts\
    --    -> <game>\ProjectPBZ\Saved\. Independent of the game's reflection APIs.
    if script_directory then add(script_directory .. "../../../../../../ProjectPBZ/Saved/") end
    -- Game process CWD is usually <game>\platform\steam: two levels up is the game root.
    add("../../ProjectPBZ/Saved/")
    -- 2) KismetSystemLibrary.GetProjectSavedDirectory() (used elsewhere by the mod).
    pcall(function()
        local library = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
        if not library or not library:IsValid() then return end
        local saved = library:GetProjectSavedDirectory()
        if type(saved) ~= "string" then saved = saved:ToString() end
        add(saved)
    end)
    -- 3) BlueprintPathsLibrary.ProjectSavedDir().
    pcall(function()
        local library = StaticFindObject("/Script/Engine.Default__BlueprintPathsLibrary")
        if not library or not library:IsValid() then return end
        local saved = library:ProjectSavedDir()
        if type(saved) ~= "string" then saved = saved:ToString() end
        add(saved)
    end)
    -- Prefer a candidate that demonstrably contains the game's save files.
    for _, directory in ipairs(candidates) do
        if readable(directory .. "EnhancedInputUserSettings.sav") then
            project_saved = directory
            return directory
        end
    end
    for _, directory in ipairs(candidates) do
        if readable(directory .. "PBZLocalSetting.sav") then
            project_saved = directory
            return directory
        end
    end
    -- Unverified guess: do not cache, retry on the next forced pass.
    return candidates[1]
end

local resolved = false
function M.resolve()
    if resolved then return M.directory ~= nil end
    resolved = true
    -- State files live in the mod's own Scripts folder: nothing outside the mod
    -- is ever created or written to. Try debug info first, then package.path
    -- entries (some UE4SS builds set the mod Scripts folder there).
    local candidates = {}
    local function add(directory)
        directory = normalize(directory)
        if directory then candidates[#candidates + 1] = directory end
    end
    add(script_directory)
    pcall(function()
        for entry in package.path:gmatch("[^;]+") do
            local directory = entry:match("^(.*)[/\\]%?%.lua$")
            if directory then add(directory) end
        end
    end)
    for _, directory in ipairs(candidates) do
        if writable(directory) then
            M.directory = directory
            return true
        end
    end
    -- Read-only mod folder: keep it as the nominal location and let the
    -- in-memory fallbacks keep assignments and icon refreshes working. Files
    -- outside the mod are NEVER written as a fallback.
    M.directory = normalize(script_directory)
    return false
end

function M.read()
    if not M.directory then return nil end
    local file = io.open(M.directory .. "loadout.ini", "r")
    if not file then return nil end
    local content = file:read(2048) or ""; file:close()
    if #content > 1024 then return nil end
    local slots, seen, revision = {}, {}, nil
    for raw in (content .. "\n"):gmatch("([^\n]*)\n") do
        local line = raw:gsub("\r$", "")
        if line ~= "" then
            local index, id = line:match("^([1-4])=([A-Za-z0-9_]*)$")
            if index then
                index = tonumber(index)
                if seen[index] then return nil end
                seen[index], slots[index] = true, id ~= "" and id or false
            else
                local value = line:match("^revision=(%d+)$")
                if not value or revision then return nil end
                revision = tonumber(value)
            end
        end
    end
    if not revision then return nil end
    for i = 1, 4 do if not seen[i] then return nil end end
    return slots, revision
end

function M.read_secondary()
    if not M.directory then return nil end
    local file = io.open(M.directory .. "secondary-ready.ini", "r")
    if not file then return nil end
    local content = file:read(513) or ""; file:close()
    if #content > 512 then return nil end
    local token, index, id = content:match("^token=([A-Za-z0-9-]+)\nindex=([01])\nid=([A-Za-z0-9_]+)\n$")
    if not token then return nil end
    return token, tonumber(index), id
end

-- Saved Phantom Edge slot assignments, same format as loadout.ini.
function M.read_secondary_loadout()
    if not M.directory then return nil end
    local file = io.open(M.directory .. "secondary-loadout.ini", "r")
    if not file then return nil end
    local content = file:read(2048) or ""; file:close()
    if #content > 1024 then return nil end
    local slots, seen, revision = {}, {}, nil
    for raw in (content .. "\n"):gmatch("([^\n]*)\n") do
        local line = raw:gsub("\r$", "")
        if line ~= "" then
            local index, id = line:match("^([1-4])=([A-Za-z0-9_]*)$")
            if index then
                index = tonumber(index)
                if seen[index] then return nil end
                seen[index], slots[index] = true, id ~= "" and id or false
            else
                local value = line:match("^revision=(%d+)$")
                if not value or revision then return nil end
                revision = tonumber(value)
            end
        end
    end
    if not revision then return nil end
    for i = 1, 4 do if not seen[i] then return nil end end
    return slots, revision
end

function M.read_settings()
    if not M.directory then return nil end
    local file = io.open(M.directory .. "settings.ini", "r")
    if not file then return nil end
    local content = file:read(513) or "";file:close()
    if #content>512 then return nil end
    local result,seen={},{}
    for raw in (content .. "\n"):gmatch("([^\n]*)\n") do
        local line=raw:gsub("\r$", "")
        if line~="" then
            local key,value=line:match("^([A-Za-z]+)=([A-Za-z0-9]+)$")
            if not key or seen[key] then return nil end
            seen[key]=true
            if key=="version" then
                if value~="1" then return nil end
            elseif key=="CycleAllSecondaryWeapons" or key=="WeaponSwitchCooldownEnabled" then
                if value~="true" and value~="false" then return nil end
                result[key]=value=="true"
            else return nil end
        end
    end
    if not seen.version or not seen.CycleAllSecondaryWeapons or not seen.WeaponSwitchCooldownEnabled then return nil end
    return result
end

function M.initial_state(config)
    return '{"enabled":false,"slots":["","","",""],"activeId":""'
        .. ',"cycleAllSecondaryWeapons":' .. tostring(config.CycleAllSecondaryWeapons==true)
        .. ',"weaponSwitchCooldownEnabled":' .. tostring(config.WeaponSwitchCooldownEnabled~=false) .. '}\n'
end

function M.encode(slots, active, revision, allowed, serial, slot, kind, auto_sheathe, secondary_token, secondary_direction, secondary_issued, hints, cycle_all_secondaries, switch_cooldown_enabled, animation)
    local values = {}
    for i = 1, 4 do
        local id = slots[i] or ""
        assert(id == "" or id:match("^[A-Za-z0-9_]+$"), "Invalid inventory ID")
        values[i] = '"' .. id .. '"'
    end
    assert(active == "" or active:match("^[A-Za-z0-9_]+$"), "Invalid active weapon ID")
    secondary_token = secondary_token or ""
    assert(secondary_token == "" or secondary_token:match("^[A-Za-z0-9-]+$"), "Invalid secondary token")
    secondary_issued = secondary_issued or ""
    assert(secondary_issued == "" or secondary_issued:match("^[A-Za-z0-9-]+$"), "Invalid issued token")
    local hint_fields = ""
    if animation then
        assert(type(animation.serial)=="number" and animation.serial>0 and animation.serial%1==0, "Invalid animation serial")
        assert(animation.index==0 or animation.index==1, "Invalid animation index")
        assert(type(animation.at)=="number" and animation.at==animation.at and math.abs(animation.at)<1e12, "Invalid animation time")
        assert(type(animation.id)=="string" and animation.id:match("^[A-Za-z0-9_]+$"), "Invalid animation weapon")
        hint_fields = ',"secondaryAnimation":{"serial":' .. string.format("%.0f",animation.serial)
            .. ',"index":' .. animation.index .. ',"direction":' .. (animation.direction==-1 and -1 or 1)
            .. ',"at":' .. tostring(animation.at) .. ',"id":"' .. animation.id .. '"}'
    end
    if hints then
        for _, action in ipairs({"medicine_top", "medicine_bottom", "secondary_next"}) do
            local label = hints[action] or ""
            assert(type(label) == "string" and not label:find("[^A-Za-z0-9_+|]"), "Invalid control hint")
            hint_fields = hint_fields .. ',"' .. action .. 'Bindings":"' .. label .. '"'
        end
    end
    return '{"enabled":true,"slots":[' .. table.concat(values, ",") .. '],"activeId":"' .. active
        .. '","assignmentRevision":' .. string.format("%.0f", revision or 0)
        .. ',"allowed":' .. tostring(allowed == true)
        .. ',"requestSerial":' .. string.format("%.0f", serial or 0)
        .. ',"requestSlot":' .. tostring(slot or 0)
        .. ',"requestKind":"' .. (kind == "sheathe" and "sheathe" or "weapon")
        .. '","autoSheatheSeconds":' .. tostring(auto_sheathe or 0)
        .. ',"secondaryToken":"' .. secondary_token .. '","secondaryDirection":'
        .. tostring(secondary_direction == -1 and -1 or 1) .. ',"secondaryIssued":"' .. secondary_issued .. '"'
        .. ',"cycleAllSecondaryWeapons":' .. tostring(cycle_all_secondaries == true)
        .. ',"weaponSwitchCooldownEnabled":' .. tostring(switch_cooldown_enabled ~= false) .. hint_fields .. '}\n'
end

function M.write(content)
    if not M.directory then return false end
    local file = io.open(M.directory .. "state.json", "w")
    if not file then return false end
    local ok = file:write(content)
    file:close()
    return ok ~= nil
end
return M
