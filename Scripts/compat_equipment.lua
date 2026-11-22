local Bridge = require("bridge")
local M = {}
local EQUIPMENT = {
    "WB_Character_V4_C",
    "WB_CharacterV5_C",
}
local WEAPON_BUTTON = "/Game/PBZContent/UI/UINew/HUD/W_ButtonBase_Weapon.W_ButtonBase_Weapon_C"
local CLICKED = "/Script/CommonUI.CommonButtonBase:HandleButtonClicked"
local CONFIRM_KEYS = {"SpaceBar","Gamepad_FaceButton_Bottom"}
local MOUSE_KEY = "LeftMouseButton"
local REMOVE_KEYS = {"R","Gamepad_FaceButton_Left"}
local COLLAPSED, HIT_TEST_INVISIBLE = 1, 3
-- One-shot ShaChi icon diagnostics. DISABLED: widget-tree walking carries a
-- native crash risk (hard crash 18:31 mid-dump during hot-reload re-init),
-- and the dumps already served their purpose.
local SHACHI_DUMP_ENABLED = false
-- One-shot reflection probes for native ShaChi init/cast functions. Their
-- data is captured (all candidates absent; donor approach shipped instead).
-- They ran a ~30-property reflection sweep against native widgets on EVERY
-- HUD build and hard-crashed the game once (01:17, right after the last
-- probe line) — keep OFF per the init-window diagnostic ban.
local SHACHI_PROBE_ENABLED = false

local function valid(object) return object and object:IsValid() end
local function same(a,b)
    return valid(a) and valid(b) and a:GetAddress() == b:GetAddress()
end

local function key_held(adapter, key)
    local input = {KeyName=FName(key)}
    return (adapter.router.IsUIKeyHeld and adapter.router:IsUIKeyHeld(input)) or adapter.pc:IsInputKeyDown(input)
end

local function any_held(adapter, keys)
    for _, key in ipairs(keys) do if key_held(adapter,key) then return true end end
    return false
end

local function save_assignment(adapter, slot, id, active_before)
    -- v1.2: the assignment is applied in memory even if the loadout file cannot
    -- be written, so the equipment screen and the in-game HUD always repaint the
    -- newly chosen weapon icon. Persistence is best-effort on top.
    if not adapter.session_slots then return false end
    if id and (not id:match("^[A-Za-z0-9_]+$") or not adapter.backpack:HasWeapon(FName(id),true)) then return false end
    local previous = adapter.slots[slot]
    if (previous or false) == (id or false) then return true end
    local refresh = id and (not previous or (active_before or adapter:active_id()) == previous)
    local next_slots = {}
    for index=1,4 do
        local assigned = adapter.slots[index]
        next_slots[index] = assigned
        if id and assigned == id and index ~= slot then next_slots[index] = adapter.slots[slot] or false end
    end
    next_slots[slot] = id or false
    local revision = math.max(os.time()*1000,(adapter.assignment_revision or 0)+1)
    local lines = {}
    for index=1,4 do lines[index] = index .. "=" .. (next_slots[index] or "") end
    lines[5] = "revision=" .. string.format("%.0f",revision)
    local persisted = false
    if Bridge.directory then
        local file = io.open(Bridge.directory .. "loadout.ini","w")
        if file then
            local written = file:write(table.concat(lines,"\n") .. "\n")
            local closed = file:close()
            persisted = (written and closed) and true or false
        end
    end
    adapter.slots,adapter.session_slots,adapter.assignment_revision = next_slots,next_slots,revision
    if adapter.compat_menu_equip and next_slots[adapter.compat_menu_equip.slot] ~= adapter.compat_menu_equip.id then
        adapter.compat_menu_equip = nil
    end
    if refresh then
        adapter.compat_menu_equip = {slot=slot,id=id,generation=adapter.input_generation}
    end
    adapter.compat_equipment_focus = slot
    -- pbz.sync_assignments checks this: a stale loadout.ini must not revert a
    -- fresh in-memory assignment when persistence failed.
    adapter.assignment_persisted = persisted
    adapter.log((persisted and "Equipment assignment saved: " or "Equipment assignment applied (loadout file unavailable): ")
        .. slot .. " = " .. (id or "EMPTY"))
    return true
end

local function in_picker(widget)
    if not valid(widget) or not widget:IsVisible() then return false end
    local switcher = widget.WidgetSwitcher_53
    if valid(switcher) then return switcher:GetActiveWidgetIndex() == 1 end
    return widget.IsEnterSecond == true
end

local function find_equipment(adapter)
    for _, class in ipairs(EQUIPMENT) do
        for _, candidate in ipairs(FindAllOf(class) or {}) do
            if valid(candidate) and candidate:IsVisible() and same(candidate:GetOwningPlayer(),adapter.pc)
                and valid(candidate.MainWeapon_Current) and valid(candidate.MainWeapon_Other) then
                return candidate
            end
        end
    end
end

local function object(path)
    local result = StaticFindObject(path)
    assert(valid(result),"Equipment object unavailable: "..path)
    return result
end

local function show_actions(layout, adapter, slot)
    if not valid(layout.screen) then
        for _, candidate in ipairs(FindAllOf("W_Systembase_C") or {}) do
            if valid(candidate) and candidate:IsVisible() and same(candidate:GetOwningPlayer(),adapter.pc) then
                layout.screen = candidate
                break
            end
        end
    end
    if not valid(layout.screen) or not slot then return end
    local remove = slot and adapter.slots[slot] and true or false
    if layout.action_slot ~= slot or layout.action_remove ~= remove then
        layout.screen:ChangeInputBar(true,FName("WeaponConfirm"))
        layout.screen:ChangeInputBar(remove,FName("RemoveWeapon_V1"))
        layout.action_slot,layout.action_remove = slot,remove
    end
end

local function restore_alias(layout)
    if layout and layout.alias then
        if valid(layout.host) and same(layout.host.MainWeapon_Other,layout.alias) then
            layout.host.MainWeapon_Other = layout.native_other
        end
        layout.alias = nil
    end
end

local function hovered_slot(layout)
    for index, button in ipairs(layout.buttons) do
        local ok, hovered = pcall(function() return button:IsHovered() end)
        if ok and hovered then return index, "main" end
    end
    for index, button in ipairs(layout.shachi_buttons or {}) do
        local ok, hovered = pcall(function() return button:IsHovered() end)
        if ok and hovered then return index, "secondary" end
    end
end

local function slot_button(layout, index, kind)
    if not index then return nil end
    if kind == "secondary" then return (layout.shachi_buttons or {})[index] end
    return layout.buttons[index]
end

local function pointer_slot(layout, adapter)
    local hovered, hovered_kind = hovered_slot(layout)
    if hovered then return hovered, hovered_kind end
    local ok_all, index, kind = pcall(function()
        local widgets = StaticFindObject("/Script/UMG.Default__WidgetLayoutLibrary")
        local slate = StaticFindObject("/Script/UMG.Default__SlateBlueprintLibrary")
        if not valid(widgets) or not valid(slate) then return end
        local mouse = widgets:GetMousePositionOnViewport(adapter.pc)
        local absolute = slate:LocalToAbsolute(widgets:GetViewportWidgetGeometry(adapter.pc),mouse)
        for button_index, button in ipairs(layout.buttons) do
            if slate:IsUnderLocation(button:GetCachedGeometry(),absolute) then return button_index, "main" end
        end
        for button_index, button in ipairs(layout.shachi_buttons or {}) do
            if slate:IsUnderLocation(button:GetCachedGeometry(),absolute) then return button_index, "secondary" end
        end
    end)
    if ok_all then return index, kind end
end

local function release_layout(layout)
    if not layout then return end
    pcall(restore_alias,layout)
    if valid(layout.frame) and valid(layout.original) then
        pcall(function()
            layout.original:RemoveFromParent()
            layout.frame:SetContent(layout.original)
            layout.original:SetRenderOpacity(layout.original_opacity)
            layout.original:SetVisibility(layout.original_visibility)
            if layout.width_override then layout.frame:SetWidthOverride(layout.width)
            else layout.frame:ClearWidthOverride() end
        end)
    end
    for _, saved in ipairs(layout.companions) do
        if valid(saved.button) and valid(saved.box) then
            pcall(function() saved.button:RemoveFromParent(); saved.box:SetContent(saved.button) end)
        end
    end
    if layout.heading and valid(layout.heading.frame) then
        local heading = layout.heading
        pcall(function()
            heading.original:RemoveFromParent()
            heading.frame:SetContent(heading.original)
            heading.original:SetRenderOpacity(heading.opacity)
            if heading.override then heading.frame:SetWidthOverride(heading.width)
            else heading.frame:ClearWidthOverride() end
        end)
        for _, saved in ipairs(heading.contents) do
            if valid(saved.box) and valid(saved.content) then
                pcall(function() saved.content:RemoveFromParent(); saved.box:SetContent(saved.content) end)
            end
        end
    end
    for _, button in ipairs(layout.buttons) do
        if valid(button) then
            if valid(layout.group) then pcall(function() layout.group:RemoveWidget(button) end) end
            pcall(function() button:RemoveFromParent() end)
        end
    end
    for _, button in ipairs(layout.shachi_buttons or {}) do
        if valid(button) then
            if valid(layout.group) then pcall(function() layout.group:RemoveWidget(button) end) end
            pcall(function() button:RemoveFromParent() end)
        end
    end
    -- Put the native ShaChi buttons back so the fallback native layout is intact.
    for index, saved in ipairs(layout.shachi_boxes or {}) do
        local button = layout.shachi[index]
        if valid(button) and valid(saved) then
            pcall(function() button:RemoveFromParent(); saved:SetContent(button) end)
        end
    end
end

local function reflow_headings(layout, host, tree, size)
    local headings = {}
    for _, name in ipairs({"Category_Weapon_First","Category_ShaChiWeapon_First","Category_Medicine_First"}) do
        local text = host[name]
        if not valid(text) then return end
        local parent = text:GetParent()
        local box = valid(parent) and parent:GetParent()
        if not valid(box) or not box:IsA(size) then return end
        headings[#headings+1] = {box=box,content=box:GetContent()}
    end
    local row = headings[1].box:GetParent()
    local frame = valid(row) and row:GetParent()
    if not valid(frame) or not frame:IsA(size) then return end
    local canvas = StaticConstructObject(object("/Script/UMG.CanvasPanel"),tree)
    local overlay = StaticConstructObject(object("/Script/UMG.Overlay"),tree)
    layout.heading = {frame=frame,original=row,opacity=row:GetRenderOpacity(),contents=headings,
        override=frame.bOverride_WidthOverride,width=frame.WidthOverride}
    for index,saved in ipairs(headings) do
        local box = StaticConstructObject(size,tree)
        local width = index==3 and 95 or 182
        box:SetWidthOverride(width)
        box:SetHeightOverride(60)
        saved.content:RemoveFromParent()
        box:SetContent(saved.content)
        local slot = canvas:AddChildToCanvas(box)
        slot:SetPosition({X=({0,206,404})[index],Y=0})
        slot:SetSize({X=width,Y=60})
    end
    frame:SetContent(overlay)
    row:SetRenderOpacity(0)
    overlay:AddChildToOverlay(row)
    overlay:AddChildToOverlay(canvas)
    frame:SetWidthOverride(500)
end

local function make_layout(layout, adapter, host)
    local first = host.MainWeapon_Current
    layout.host,layout.native_first,layout.native_other = host,first,host.MainWeapon_Other
    local group = host.ButtonGroup
    local grid = first:GetParent():GetParent()
    local frame = grid:GetParent()
    local tree = host.WidgetTree
    local size = object("/Script/UMG.SizeBox")
    assert(valid(group) and valid(tree) and valid(frame) and frame:IsA(size),"Unsupported equipment panel")
    layout.frame,layout.original,layout.group = frame,grid,group
    layout.width,layout.width_override = frame.WidthOverride,frame.bOverride_WidthOverride
    layout.original_opacity = grid:GetRenderOpacity()
    layout.original_visibility = grid:GetVisibility()
    local overlay = StaticConstructObject(object("/Script/UMG.Overlay"),tree)
    local canvas = StaticConstructObject(object("/Script/UMG.CanvasPanel"),tree)
    local library = object("/Script/UMG.Default__WidgetBlueprintLibrary")
    local function place(button,x,y,width)
        local box = StaticConstructObject(size,tree)
        box:SetWidthOverride(width)
        box:SetHeightOverride(width)
        box:SetContent(button)
        local slot = canvas:AddChildToCanvas(box)
        slot:SetPosition({X=x,Y=y})
        slot:SetSize({X=width,Y=width})
    end
    for index=1,4 do
        local button = library:Create(host,first:GetClass(),adapter.pc)
        assert(valid(button),"Cannot create weapon button")
        layout.buttons[index] = button
        button:SetIsSelectable(true)
        button:SetShouldSelectUponReceivingFocus(true)
        button:SetIsEnabled(true)
        button:SetIsInteractionEnabled(true)
        button:SetVisibility(0)
        group:AddWidget(button)
        place(button,(index-1)%2*96,math.floor((index-1)/2)*132,86)
    end
    -- Phantom Edges: the two native buttons survive as hidden proxies for
    -- opening the native picker; four clones show the Lua slots.
    for _, name in ipairs({"ShaChiWeapon_Other","ShaChiWeapon_Current"}) do
        local button = host[name]
        assert(valid(button),"Missing ShaChi companion")
        local box = button:GetParent()
        assert(valid(box) and box:IsA(size),"Unsupported ShaChi slot")
        layout.shachi[#layout.shachi+1] = button
        layout.shachi_boxes[#layout.shachi_boxes+1] = box
        button:RemoveFromParent()
    end
    for index=1,4 do
        -- Reuse the main weapon button class: the native ShaChi class has no
        -- InitMainWeapon, and icons resolve from WeaponID regardless.
        local button = library:Create(host,first:GetClass(),adapter.pc)
        assert(valid(button),"Cannot create ShaChi button")
        layout.shachi_buttons[index] = button
        button:SetIsSelectable(true)
        button:SetShouldSelectUponReceivingFocus(true)
        button:SetIsEnabled(true)
        button:SetIsInteractionEnabled(true)
        button:SetVisibility(0)
        group:AddWidget(button)
        -- Own Image layered above the button for the icon: the button's
        -- internal Image widget is not reachable (no tree-walk API on cloned
        -- UserWidgets), but a fresh Image set from the HUD-proven find table
        -- needs no introspection. Hit-test invisible so clicks reach the button.
        local x,y,width = 206+(index-1)%2*96, math.floor((index-1)/2)*132, 86
        local image = StaticConstructObject(object("/Script/UMG.Image"),tree)
        image:SetVisibility(3)
        local stack = StaticConstructObject(object("/Script/UMG.Overlay"),tree)
        layout.shachi_stacks = layout.shachi_stacks or {}
        layout.shachi_stacks[index] = stack
        stack:AddChildToOverlay(button)
        -- Opaque backdrop (cast slots only): the card art has transparent
        -- margins and the clone's unreachable internal icon would show
        -- through them.
        local backdrop = StaticConstructObject(object("/Script/UMG.Image"),tree)
        -- Collapsed: renders nothing and never swallows mouse clicks (a
        -- HitTestInvisible image would render the dark square on every slot).
        pcall(function() backdrop:SetVisibility(COLLAPSED) end)
        pcall(function() backdrop:SetColorAndOpacity(
            {SpecifiedColor={R=0.09,G=0.09,B=0.09,A=1.0},ColorUseRule=0}) end)
        stack:AddChildToOverlay(backdrop)
        layout.shachi_backdrops = layout.shachi_backdrops or {}
        layout.shachi_backdrops[index] = backdrop
        stack:AddChildToOverlay(image)
        -- Purple 铸 cast marker (top-left). A plain TextBlock needs no native
        -- badge internals and cannot corrupt the level badge.
        local gem = StaticConstructObject(object("/Script/UMG.TextBlock"),tree)
        pcall(function() gem:SetText("铸") end)
        pcall(function() gem:SetColorAndOpacity(
            {SpecifiedColor={R=0.72,G=0.5,B=1.0,A=1.0},ColorUseRule=0}) end)
        pcall(function() gem:SetVisibility(1) end)
        stack:AddChildToOverlay(gem)
        layout.shachi_gems = layout.shachi_gems or {}
        layout.shachi_gems[index] = gem
        -- Relocation target for the native level badge on cast slots: an
        -- empty SizeBox pinned bottom-right; the badge moves in at paint
        -- time (above the cover image).
        local badge_box = StaticConstructObject(size,tree)
        badge_box:SetWidthOverride(48)
        badge_box:SetHeightOverride(48)
        pcall(function() badge_box:SetVisibility(HIT_TEST_INVISIBLE) end)
        local badge_slot = stack:AddChildToOverlay(badge_box)
        pcall(function() badge_slot:SetHorizontalAlignment(3) end)
        pcall(function() badge_slot:SetVerticalAlignment(1) end)
        layout.shachi_badge_boxes = layout.shachi_badge_boxes or {}
        layout.shachi_badge_boxes[index] = badge_box
        local box = StaticConstructObject(size,tree)
        box:SetWidthOverride(width)
        box:SetHeightOverride(width)
        box:SetContent(stack)
        local slot = canvas:AddChildToCanvas(box)
        slot:SetPosition({X=x,Y=y})
        slot:SetSize({X=width,Y=width})
        layout.shachi_boxes = layout.shachi_boxes or {}
        layout.shachi_boxes[index] = box
        layout.shachi_images[index] = image
    end
    for index, name in ipairs({"TopMedicine","BottomMedicine"}) do
        local button = host[name]
        assert(valid(button),"Missing equipment companion")
        local box = button:GetParent()
        assert(valid(box) and box:IsA(size),"Unsupported companion slot")
        layout.companions[index] = {button=button,box=box}
        button:RemoveFromParent()
        place(button,404,(index-1)*132,95)
    end
    frame:SetContent(overlay)
    grid:SetRenderOpacity(0)
    local legacy = overlay:AddChildToOverlay(grid)
    legacy:SetHorizontalAlignment(0)
    legacy:SetVerticalAlignment(0)
    grid:SetVisibility(HIT_TEST_INVISIBLE)
    overlay:AddChildToOverlay(canvas)
    frame:SetWidthOverride(500)
    reflow_headings(layout,host,tree,size)
    local buttons = layout.buttons
    -- EUINavigation Left, Right, Up, Down are 0, 1, 2, 3.
    for _, edge in ipairs({{1,1,2},{2,0,1},{3,1,4},{4,0,3},{1,3,3},{3,2,1},{2,3,4},{4,2,2}}) do
        buttons[edge[1]]:SetNavigationRuleExplicit(edge[2],buttons[edge[3]])
    end
    for row=1,2 do
        local main = buttons[row*2]
        local shachi_left, shachi_right = layout.shachi_buttons[row*2-1],layout.shachi_buttons[row*2]
        local medicine = layout.companions[row].button
        main:SetNavigationRuleExplicit(1,shachi_left)
        shachi_left:SetNavigationRuleExplicit(0,main)
        shachi_left:SetNavigationRuleExplicit(1,shachi_right)
        shachi_right:SetNavigationRuleExplicit(0,shachi_left)
        shachi_right:SetNavigationRuleExplicit(1,medicine)
        medicine:SetNavigationRuleExplicit(0,shachi_right)
    end
end

-- InitMainWeapon resolves main-weapon icons only; ShaChi icons live in a
-- separate find table (same call the HUD uses). Paint the button's Image
-- widget directly after the init.
--
-- v1.3.40 card-art pipeline:
--   * The HUD find table gives the HUD icon path; real card art is a sibling
--     texture named T_Icon_ShaqiWeapon_<art> / T_ShaqiWeapon_<art>.
--   * It is resolved with plain LoadAsset against a short, curated folder
--     list, cached, and preloaded once per session before the menu opens.
--     No periodic FindAllOf("Texture2D") scans (the v1.3.37/38 lag source).
--   * A single inventory scan (max 3 per session, 4s apart) only runs when a
--     slot still shows the 45-degree HUD icon after the open animation; it
--     learns the real name/folder from the objects the native menu loaded.
local shachi_card_cache = {}     -- id -> card-art Texture2D
local shachi_card_folders = {}   -- folders where card art really loaded
local shachi_card_names = {}     -- id -> card-art texture name (diagnostics)
local shachi_art_cache = {}      -- id -> HUD art suffix
local shachi_hud_paths = {}      -- id -> HUD icon asset path
local shachi_prewarm_at = {}     -- id -> next allowed preload attempt
local shachi_prewarm_attempts = {}
local shachi_prewarm_log = {}
local shachi_prewarm_ok = {}
local shachi_prewarm_idle = 0
local shachi_card_retry_at = {}  -- id -> throttle for LoadAsset attempts
local shachi_icon_cache = {}     -- id -> HUD-icon Texture2D
local shachi_helpers_probed = false
local shachi_scan_count, shachi_scan_logged = 0, false
local shachi_native_cache = {}   -- id -> native render-white-hud Texture2D, or false
local shachi_native_kind = {}    -- id -> source label for the fallback above
local shachi_icon_paths = {}     -- id -> resolved card-art asset path (nil / false / string)
local shachi_icon_kinds = {}     -- id -> label for the path above
local shachi_path_probe_done = {} -- id -> true once the (cheap) path probe ran
local shachi_slow_log = {}       -- id -> true once a slow resolve was logged
local shachi_settle_logged = false

-- LoadAsset returns (UObject, was_found, did_load) and, on failure, the first
-- value is an invalid-but-truthy UObject; it also throws when the asset
-- registry is not ready yet. pcall + IsValid are therefore both required.
local function try_load_texture(pkg)
    local texture = StaticFindObject(pkg)
    if valid(texture) then return texture end
    local ok, object = pcall(LoadAsset, pkg)
    if ok and valid(object) then return object end
    return nil
end

-- Only real UTexture2D assets may reach SetBrushFromTexture; material/atlas
-- proxies render as a blank white square (v1.3.34 regression).
local function is_texture(texture)
    if not valid(texture) then return false end
    local ok, result = pcall(function() return texture:IsA("/Script/Engine.Texture2D") end)
    return ok and result and true or false
end

local function texture_name(texture)
    local ok, name = pcall(function() return texture:GetFName():ToString() end)
    return ok and type(name) == "string" and name or nil
end

-- This build does not expose GetPathName reliably: in v1.3.38 the
-- "ShaChi card folder" line never appeared because the call raised and the
-- enclosing pcall swallowed it. Try the accessors that are bound and only
-- report what actually worked.
local function texture_path(texture)
    if not valid(texture) then return nil end
    local path
    pcall(function() path = texture:GetPathName() end)
    if type(path) ~= "string" then pcall(function() path = texture:GetFullName() end) end
    if type(path) ~= "string" then
        local outer, name
        pcall(function() outer = texture:GetOuter():GetFullName() end)
        pcall(function() name = texture:GetFName():ToString() end)
        if type(outer) == "string" and type(name) == "string" then path = outer .. "." .. name end
    end
    if type(path) ~= "string" then return nil end
    -- GetFullName prefixes the class name ("Texture2D /Game/.../Name.Name"), so
    -- extract the asset path before deriving the folder.
    local asset = path:match("(/Game/[^%s]+)") or path
    return path, asset:match("^(.*/)")
end

-- Clean /Game/... asset path of an object (GetFullName carries a class prefix).
local function object_asset_path(texture)
    local path = texture_path(texture)
    if type(path) ~= "string" then return nil end
    return path:match("(/Game/[^%s]+)")
end

local function remember_card_folder(adapter, texture)
    local path, folder = texture_path(texture)
    local name = texture_name(texture) or "?"
    if not folder then
        adapter.log("ShaChi card folder: unknown for " .. name)
        return
    end
    for _, known in ipairs(shachi_card_folders) do
        if known == folder then return end
    end
    shachi_card_folders[#shachi_card_folders+1] = folder
    adapter.log("ShaChi card folder: " .. folder .. " (" .. name .. ")")
end

-- HUD icon path for one Phantom Edge weapon (the proven-working HUD source).
local function shachi_hud_path(adapter, id)
    local ok, soft = pcall(function()
        return adapter.backpack:GetWeaponIconFindTable(FName(id), false)
    end)
    if not ok or not soft then return nil end
    local path
    pcall(function() path = soft:GetObjectID():GetAssetPathName():ToString() end)
    if type(path) ~= "string" or path:sub(1,1) ~= "/" then
        pcall(function() path = soft:GetPathName() end)
    end
    if type(path) == "string" and path:sub(1,1) == "/" then return path end
    return nil
end

local CARD_PREFIXES = {"T_Icon_ShaqiWeapon_", "T_ShaqiWeapon_"}

local function card_name_candidates(art)
    local names = {}
    for _, prefix in ipairs(CARD_PREFIXES) do names[#names+1] = prefix .. art end
    return names
end

-- Soft object pointer -> asset path string (safe: TSoftObjectPtr has no IsValid
-- on this build, and GetPathName is not registered at all).
local function soft_path(soft)
    if not soft then return nil end
    local path
    pcall(function() path = soft:GetObjectID():GetAssetPathName():ToString() end)
    if type(path) ~= "string" or path:sub(1,1) ~= "/" then
        pcall(function() path = soft:GetPathName() end)
    end
    if type(path) == "string" and path:sub(1,1) == "/" then return path end
    return nil
end

-- v1.3.41: resolve the EXACT texture the native cards use instead of guessing
-- asset paths. The helper probe found the native getters:
--   GetWeaponRenderIconFindTable / GetWeaponWhiteIconFindTable /
--   GetWeaponIconFindTable (soft pointer) and GetWeaponRenderIcon (object).
-- The first ones are asked with bMainWeapon=false for a Phantom Edge id.
local NATIVE_ICON_GETTERS = {
    {name = "GetWeaponRenderIconFindTable", kind = "render"},
    {name = "GetWeaponWhiteIconFindTable", kind = "white"},
    {name = "GetWeaponIconFindTable", kind = "hud"},
}
local function describe_icon_value(value)
    if value == nil then return "nil" end
    local path = soft_path(value)
    if path then return "soft:" .. path end
    local ok_valid, is_valid = pcall(function() return value:IsValid() end)
    if ok_valid and is_valid then
        local name = texture_name(value) or "?"
        local ok_class, cls = pcall(function() return value:GetClass():GetFName():ToString() end)
        return "obj:" .. tostring(ok_class and cls or "?") .. ":" .. name
    end
    return "value:" .. tostring(value)
end

-- v1.3.42: call the native getters with LITERAL method syntax (dynamic
-- adapter.backpack[name](...) did not resolve them at all on the 2026-11-22
-- run) and log every raw return once per weapon so the log tells us exactly
-- which getter carries the card art. GetWeaponIconFindTable is included for
-- diagnostics only - it is the 45-degree HUD icon family.
local function shachi_native_card_texture(adapter, id)
    -- v1.3.44: the cached UObject pointer can be garbage-collected and its
    -- memory reused by a DIFFERENT texture - the 2026-11-22 log showed a slot
    -- displaying another weapon's icon (KuYeSiZhuChuan -> YouLongTou icon).
    -- Cache the asset PATH instead and re-resolve it on every use.
    local known = shachi_icon_paths[id]
    if known == false then return nil end
    if type(known) == "string" then
        local texture = try_load_texture(known)
        if is_texture(texture) then return texture, shachi_icon_kinds[id] end
        shachi_icon_paths[id] = nil
    end
    local probes = {}
    local candidates = {}
    local function short_error(err)
        local text = tostring(err)
        local first = text:match("^[^\n]*") or text
        if #first > 180 then first = first:sub(1, 180) .. "..." end
        return first
    end
    local function probe(label, fn)
        local ok, value = pcall(fn)
        probes[#probes+1] = label .. "=" .. (ok and describe_icon_value(value)
            or ("ERR:" .. short_error(value)))
        if ok and value then candidates[#candidates+1] = {label = label, value = value} end
    end
    -- v1.3.43: whiteF returns /Game/.../Hud/Art/Temp_Render/T_Icon_ShaqiWeapon_<art>,
    -- the full-bleed card art family (what the native cards/picker show).
    -- renderF/renderT return Temp_Render/T_ShaqiWeapon_<art>, a 3D render
    -- thumbnail with big transparent margins -> looks small in the card.
    probe("whiteF", function() return adapter.backpack:GetWeaponWhiteIconFindTable(FName(id), false) end)
    probe("renderF", function() return adapter.backpack:GetWeaponRenderIconFindTable(FName(id), false) end)
    probe("whiteT", function() return adapter.backpack:GetWeaponWhiteIconFindTable(FName(id), true) end)
    probe("renderT", function() return adapter.backpack:GetWeaponRenderIconFindTable(FName(id), true) end)
    probe("renderObj", function() return adapter.backpack:GetWeaponRenderIcon(FName(id), false) end)
    probe("iconObj", function() return adapter.backpack:GetWeaponIcon(FName(id), false) end)
    probe("iconF", function() return adapter.backpack:GetWeaponIconFindTable(FName(id), false) end)
    for _, candidate in ipairs(candidates) do
        if candidate.label ~= "iconF" then
            local value = candidate.value
            local texture
            local path = soft_path(value)
            if path then texture = try_load_texture(path) end
            if not is_texture(texture) then
                local ok_valid, is_valid = pcall(function() return value:IsValid() end)
                if ok_valid and is_valid and is_texture(value) then texture = value end
            end
            if is_texture(texture) then
                local asset = path or object_asset_path(texture)
                if asset then
                    shachi_icon_paths[id] = asset
                    shachi_icon_kinds[id] = candidate.label
                else
                    shachi_native_cache[id] = texture
                    shachi_native_kind[id] = candidate.label
                end
                adapter.log("ShaChi native icons " .. id .. ": " .. table.concat(probes, " ; "))
                adapter.log("ShaChi card icon for " .. id .. ": "
                    .. tostring(texture_name(texture) or "?") .. " (" .. candidate.label .. ")")
                return texture, candidate.label
            end
        end
    end
    shachi_icon_paths[id] = false
    adapter.log("ShaChi native icons " .. id .. ": " .. table.concat(probes, " ; "))
    return nil
end
-- Path-based fallback for the card art. The HUD find table gives the HUD art
-- suffix, so try the two card-art names next to the HUD icon. On the
-- 2026-11-22 build these assets never resolved by path (the real texture comes
-- from the native render-icon getters above), so this now runs at most ONCE
-- per id per session and costs two LoadAsset attempts - never on menu opens.
local function shachi_card_texture(adapter, id, hud_path)
    local cached = shachi_card_cache[id]
    if cached then
        if valid(cached) then return cached end
        shachi_card_cache[id] = nil
    end
    local art = hud_path and hud_path:match("Icon_Hud_ShaqiWeapon_([%w_]+)")
    if art then shachi_art_cache[id] = art end
    art = art or shachi_art_cache[id]
    if not art then return nil end
    if shachi_path_probe_done[id] then return nil end
    shachi_path_probe_done[id] = true
    local folder = hud_path and hud_path:match("^(.*/)")
    if not folder then return nil end
    for _, name in ipairs(card_name_candidates(art)) do
        local texture = try_load_texture(folder .. name .. "." .. name)
        if is_texture(texture) then
            shachi_card_cache[id] = texture
            shachi_card_names[id] = name
            shachi_icon_paths[id] = folder .. name .. "." .. name
            shachi_icon_kinds[id] = "path"
            remember_card_folder(adapter, texture)
            adapter.log("ShaChi card icon for " .. id .. ": " .. name)
            return texture
        end
    end
    return nil
end
-- v1.3.41: resolve card art before the menu opens (called from the poll loop
-- via update_equipment). Native render-icon getters are tried first (exact
-- texture the native cards use), then the one-shot path probe. At most three
-- attempts per id per session, one weapon per tick, so menu opens never pay
-- for texture resolution.
local function prewarm_shachi_cards(adapter, only_id, now)
    if not valid(adapter.backpack) then return end
    local ids = {}
    if only_id then
        ids[1] = only_id
    elseif shachi_prewarm_idle < 3 then
        local ok, owned = pcall(function() return adapter:owned(false) end)
        if ok and type(owned) == "table" then ids = owned end
    else
        return
    end
    local attempted = false
    for _, id in ipairs(ids) do
        if type(id) == "string" and id ~= "" and id ~= "None" then
            local attempts = shachi_prewarm_attempts[id] or 0
            if attempts < 3 then
                local wait = shachi_prewarm_at[id] or 0
                if type(now) ~= "number" or now >= wait then
                    attempted = true
                    shachi_prewarm_attempts[id] = attempts + 1
                    shachi_prewarm_at[id] = (type(now) == "number" and now or 0) + 6.0
                    local hud_path = shachi_hud_paths[id]
                    if not hud_path then
                        local ok_path, value = pcall(shachi_hud_path, adapter, id)
                        hud_path = (ok_path and value) or nil
                        if hud_path then shachi_hud_paths[id] = hud_path end
                    end
                    local texture, kind = shachi_native_card_texture(adapter, id)
                    if not texture then
                        texture = shachi_card_texture(adapter, id, hud_path)
                        kind = texture and "card" or nil
                    end
                    if not shachi_prewarm_log[id] then
                        shachi_prewarm_log[id] = true
                        shachi_prewarm_ok[id] = texture and true or false
                        adapter.log("ShaChi prewarm " .. id .. ": card="
                            .. tostring(texture and (texture_name(texture) or "?") or "pending")
                            .. " kind=" .. tostring(kind)
                            .. " hud=" .. tostring(hud_path))
                    end
                    -- Spread the (one-time) package probing over frames.
                    if not only_id then break end
                end
            end
        end
    end
    if only_id then
        shachi_prewarm_idle = 0
    elseif attempted then
        shachi_prewarm_idle = 0
    elseif #ids > 0 then
        shachi_prewarm_idle = shachi_prewarm_idle + 1
    end
end
-- Walk the button's own widget tree (WidgetTree.RootWidget + GetChildAt,
-- both proven working in compat_hud) and return its icon Image. Painting the
-- card art on the internal image keeps native layering: the level badge
-- (with cast-purple styling) renders above the icon.
local function find_inner_icon(button)
    local ok_tree, tree = pcall(function() return button.WidgetTree end)
    if not ok_tree or not valid(tree) then return nil end
    local ok_root, root = pcall(function() return tree.RootWidget end)
    if not ok_root or not valid(root) then return nil end
    local fallback = nil
    local function visit(widget)
        local ok_name, name = pcall(function() return widget:GetFName():ToString() end)
        if ok_name then
            if name == "IconImage" then return widget end
            if not fallback and not name:find("Swipe") and not name:find("Light")
                and not name:find("Shadow") and not name:find("BG")
                and (name:find("Icon") or name:find("icon")) then
                fallback = widget
            end
        end
        return nil
    end
    local function walk(widget)
        local found = visit(widget)
        if found then return found end
        local ok_count, count = pcall(widget.GetChildrenCount,widget)
        if ok_count and count and count > 0 then
            for i = 0, count - 1 do
                local ok_child, child = pcall(widget.GetChildAt,widget,i)
                if ok_child and valid(child) then
                    found = walk(child)
                    if found then return found end
                end
            end
        end
        return nil
    end
    return walk(root) or fallback
end

-- Resolve (and cache) the HUD icon texture for one Phantom Edge weapon.
-- Never cache misses: the texture may not be loaded yet on early menu opens.
-- Resolve (and cache) the HUD icon texture for one Phantom Edge weapon.
-- Never cache misses: the texture may not be loaded yet on early menu opens.
local function shachi_hud_texture(adapter, id)
    local cached = shachi_icon_cache[id]
    if cached then
        if valid(cached) then return cached end
        shachi_icon_cache[id] = nil
    end
    local path = shachi_hud_paths[id]
    if not path then path = shachi_hud_path(adapter, id) end
    if not path then return nil end
    shachi_hud_paths[id] = path
    local texture = try_load_texture(path)
    if not is_texture(texture) then return nil end
    shachi_icon_cache[id] = texture
    return texture
end

local function brush_texture(image)
    local ok_brush, brush = pcall(function() return image.Brush end)
    local resource = ok_brush and brush and brush.ResourceObject or nil
    if valid(resource) then return resource end
    return nil
end

-- One-time probe of the backpack class for a native card-art getter. Static
-- UFunction enumeration is safe (the v1.3.27/28 crashes came from deep ForEach
-- over loaded structs); every callback is still pcall-wrapped.
local function probe_backpack_helpers(adapter)
    if shachi_helpers_probed then return end
    shachi_helpers_probed = true
    pcall(function()
        local names, seen = {}, {}
        adapter.backpack:GetClass():ForEachFunction(function(fn)
            pcall(function()
                local name = fn:GetFName():ToString()
                if type(name) ~= "string" or seen[name] then return end
                local lower = string.lower(name)
                if lower:find("shaqi", 1, true) or lower:find("shachi", 1, true)
                    or lower:find("icon", 1, true) or lower:find("card", 1, true)
                    or lower:find("tabledata", 1, true) then
                    seen[name] = true
                    names[#names+1] = name
                end
            end)
        end)
        table.sort(names)
        for index = 1, math.min(#names, 60) do
            adapter.log("ShaChi helper: " .. names[index])
        end
    end)
end

local function set_shachi_icon(adapter, id, image)
    if not valid(image) then return false, nil end
    local started
    pcall(function() started = os.clock() end)
    local hud_path = shachi_hud_paths[id]
    if not hud_path then
        local ok_path, value = pcall(shachi_hud_path, adapter, id)
        hud_path = (ok_path and value) or nil
        if hud_path then shachi_hud_paths[id] = hud_path end
    end
    adapter.shachi_paths = adapter.shachi_paths or {}
    if not adapter.shachi_paths[id] then
        adapter.shachi_paths[id] = true
        adapter.log("ShaChi find tables " .. id .. ": hud=" .. tostring(hud_path))
        probe_backpack_helpers(adapter)
    end
    local texture, kind
    -- 1) re-load the resolved card art from its PATH (never trust a cached
    -- UObject pointer: after GC the address can belong to another texture)
    local icon_path = shachi_icon_paths[id]
    if type(icon_path) == "string" then
        local candidate = try_load_texture(icon_path)
        if is_texture(candidate) then texture, kind = candidate, shachi_icon_kinds[id] end
    end
    -- 2) native getters (whiteF -> T_Icon_* card art, renderF -> T_* render)
    if not texture then
        texture, kind = shachi_native_card_texture(adapter, id)
    end
    -- 3) harvested texture fallback (short-lived; validated before use)
    if not texture then
        local harvested = shachi_native_cache[id]
        if valid(harvested) then texture, kind = harvested, shachi_native_kind[id] end
    end
    -- 4) card art resolved by the one-shot path probe / inventory scan
    if not texture then
        texture = shachi_card_texture(adapter, id, hud_path)
        if texture then kind = "card" end
    end
    -- 3) HUD icon: 45-degree HUD art, only a temporary stand-in
    if not texture and hud_path then
        local candidate = shachi_hud_texture(adapter, id)
        if is_texture(candidate) then texture, kind = candidate, "hud" end
    end
    if not texture then return false, nil end
    adapter.shachi_texture_sources = adapter.shachi_texture_sources or {}
    if not adapter.shachi_texture_sources[id] then
        adapter.shachi_texture_sources[id] = true
        adapter.log("ShaChi icon texture " .. id .. ": " .. tostring(texture_name(texture))
            .. " (" .. tostring(kind) .. ")")
    end
    if not same(brush_texture(image), texture) then
        pcall(function() image:SetBrushFromTexture(texture, true) end)
    end
    if started and not shachi_slow_log[id] then
        local ok_end, ended = pcall(function() return os.clock() end)
        if ok_end and type(ended) == "number" and (ended - started) * 1000 > 25 then
            shachi_slow_log[id] = true
            adapter.log(string.format("ShaChi slot icon slow: %s %.1f ms (%s)",
                tostring(id), (ended - started) * 1000, tostring(kind)))
        end
    end
    return true, kind
end
-- Cast badges: the game offers no cast API for ShaChi weapons, so the cast
-- list is manual (config.CastSecondaryWeapons). The button tree contains a
-- jhsy/Upgrade/ZhuHun group (cast ornament) and W_ItemLevelIconWidget (level
-- badge): light up ZhuHun and tint the whole level badge purple.
local PURPLE = {R=0.65,G=0.5,B=1.0,A=1.0}
local PURPLE_TEXT = {SpecifiedColor={R=0.65,G=0.5,B=1.0,A=1.0},ColorUseRule=0}

local function tint_widget(widget,stats)
    local ok1 = pcall(function() widget:SetBrushTintColor(PURPLE) end)
    local ok2 = pcall(function() widget:SetColorAndOpacity(PURPLE_TEXT) end)
    if ok1 or ok2 then stats.tinted = stats.tinted + 1 end
end

local function tint_cast_badge(adapter,button,id)
    local stats = {tinted = 0, zhuhun = false, badge = false}
    local ok_tree, tree = pcall(function() return button.WidgetTree end)
    if not ok_tree or not valid(tree) then return end
    local ok_root, root = pcall(function() return tree.RootWidget end)
    if not ok_root or not valid(root) then return end
    local function walk(widget)
        local okn,name = pcall(function() return widget:GetFName():ToString() end)
        if okn then
            if name == "ZhuHun" then
                pcall(function() widget:SetVisibility(0) end)
                stats.zhuhun = true
            elseif name == "W_ItemLevelIconWidget" then
                stats.badge = true
                stats.badge_widget = widget
                tint_widget(widget,stats)
                local okt,wt = pcall(function() return widget.WidgetTree end)
                local okr,rw = okt and valid(wt) and pcall(function() return wt.RootWidget end) or nil
                if okr and valid(rw) then
                    local function inner(w)
                        tint_widget(w,stats)
                        local okc,count = pcall(w.GetChildrenCount,w)
                        if okc and count and count > 0 then
                            for i = 0, count - 1 do
                                local okch,child = pcall(w.GetChildAt,w,i)
                                if okch and valid(child) then inner(child) end
                            end
                        end
                        local okt2,wt2 = pcall(function() return w.WidgetTree end)
                        if okt2 and valid(wt2) then
                            local okr2,rw2 = pcall(function() return wt2.RootWidget end)
                            if okr2 and valid(rw2) then inner(rw2) end
                        end
                    end
                    inner(rw)
                end
            end
        end
        local okc,count = pcall(widget.GetChildrenCount,widget)
        if okc and count and count > 0 then
            for i = 0, count - 1 do
                local okch,child = pcall(widget.GetChildAt,widget,i)
                if okch and valid(child) then walk(child) end
            end
        end
    end
    walk(root)
    -- The badge exposes native cast-state properties (CastLevel/ZhuHunLevel).
    -- Setting them lets the game's own styling paint the badge purple — far
    -- more reliable than manual tinting, so try that first.
    local badge = stats.badge_widget
    if valid(badge) then
        local set_log = {}
        local ok_set = pcall(function() badge.CastLevel = 1 end)
        set_log[#set_log+1] = "CastLevel=" .. (ok_set and "set" or "ro")
        if not ok_set then
            ok_set = pcall(function() badge.ZhuHunLevel = 1 end)
            set_log[#set_log+1] = "ZhuHunLevel=" .. (ok_set and "set" or "ro")
        end
        -- Probe values of every cast-related property for comparison across
        -- cast and non-cast weapons.
        local parts = {}
        for _, prop in ipairs({"CastLevel","ZhuHunLevel","Quality","Rarity","Rank","Grade"}) do
            local okv,value = pcall(function() return badge[prop] end)
            if okv and value ~= nil then parts[#parts+1] = prop .. "=" .. tostring(value) end
        end
        adapter.log("ShaChi badge props " .. id .. ": "
            .. (#parts > 0 and table.concat(parts,", ") or "none")
            .. " | " .. table.concat(set_log, " "))
    end
    adapter.log("ShaChi cast tint " .. id .. ": badge=" .. tostring(stats.badge)
        .. " zhuhun=" .. tostring(stats.zhuhun) .. " tinted=" .. stats.tinted)
end

-- Re-assert identity render transforms on the widgets WE own (never on native
-- ones). The card Image is new, but the native screen animates the panel it
-- is nested in while the menu opens, and a stale rotation can be left on our
-- Image/stack. Returns true when a non-zero angle was found and repaired, so
-- the caller can log it once.
local function widget_angle(widget)
    local ok, value = pcall(function() return widget.RenderTransform.Angle end)
    if ok and type(value) == "number" then return value end
    ok, value = pcall(function() return widget:GetRenderTransformAngle() end)
    if ok and type(value) == "number" then return value end
    return 0
end

local function inherited_angle(widget, limit)
    local total, current, depth = 0, widget, 0
    while valid(current) and depth < limit do
        local ok, parent = pcall(function() return current:GetParent() end)
        if not ok or not valid(parent) then break end
        current = parent
        total = total + widget_angle(current)
        depth = depth + 1
    end
    return total
end

-- v1.3.36: the equipment panel entrance animation rotates native ancestors, so
-- the card art used to appear rotated while/after the menu opened. Our overlay
-- is not a child of the animated card, but it is nested in the panel, so we
-- counter-rotate by the inherited parent angle to keep the art upright.
local function reassert_icon_transform(layout, index)
    local image = layout.shachi_images and layout.shachi_images[index]
    if not valid(image) then return false end
    local stack = layout.shachi_stacks and layout.shachi_stacks[index]
    if valid(stack) then pcall(function() stack:SetRenderTransformAngle(0) end) end
    local inherited = inherited_angle(image, 8)
    local wanted = -inherited
    local angle = widget_angle(image)
    local repaired = math.abs(angle - wanted) > 0.01
    pcall(function()
        image:SetRenderTransformPivot({X=0.5, Y=0.5})
        image:SetRenderTransformAngle(wanted)
    end)
    return repaired
end

-- One-shot diagnostic (direct property reads only, no widget-tree walking):
-- log the angle of our overlay and of the native containers it is nested in.
-- If a rotation is inherited this line shows it; if all are zero the overlay
-- path itself is clean.
local function log_icon_chain(layout, adapter, index)
    local image = layout.shachi_images and layout.shachi_images[index]
    if not valid(image) then return end
    local parts = {}
    local function angle(label, widget)
        if not valid(widget) then parts[#parts+1] = label .. "=invalid"; return end
        local ok, value = pcall(function() return widget.RenderTransform.Angle end)
        parts[#parts+1] = label .. "="
            .. (ok and type(value) == "number" and string.format("%.1f", value) or "?")
    end
    angle("image", image)
    angle("stack", layout.shachi_stacks and layout.shachi_stacks[index])
    angle("box", layout.shachi_boxes and layout.shachi_boxes[index])
    angle("frame", layout.frame)
    adapter.log("ShaChi card transform slot " .. index .. ": " .. table.concat(parts, " "))
end

local function paint_secondary_slot(layout, adapter, index)
    local button = layout.shachi_buttons and layout.shachi_buttons[index]
    if not valid(button) then return false end
    local id = (adapter.secondary_slots and adapter.secondary_slots[index]) or "None"
    local cast = id ~= "None" and adapter.config.CastSecondaryWeapons
        and adapter.config.CastSecondaryWeapons[id] or false
    layout.shachi_last = layout.shachi_last or {}
    layout.shachi_last[index] = id
    local inner = layout.shachi_inner[index]
    -- Once the inner icon is known to be unreachable, do not walk the widget
    -- tree again on every repaint (that walk is both slow and crash-prone).
    if not valid(inner)
        and not (layout.shachi_inner_missed and layout.shachi_inner_missed[index]) then
        local ok_find, found = pcall(find_inner_icon,button)
        inner = ok_find and found or nil
        if valid(inner) then
            layout.shachi_inner[index] = inner
        else
            layout.shachi_inner_missed = layout.shachi_inner_missed or {}
            layout.shachi_inner_missed[index] = true
            adapter.log("ShaChi inner icon not found for slot " .. index .. ", using overlay")
        end
    end
    local external = layout.shachi_images[index]
    if id == "None" then
        -- Unequipped: clear our art so the native empty (plus) state
        -- shows through.
        if valid(inner) then pcall(function() inner:SetVisibility(COLLAPSED) end) end
        if valid(external) then external:SetVisibility(COLLAPSED) end
    else
        local ok_set = false
        local painted_via
        -- Paint our own overlay Image instead of the clone's internal icon
        -- widget: reflection into the cloned tree is unreliable on this build
        -- (blank or 90-degree rotated card art). A fresh Image is fully under
        -- our control, and resetting its render transform removes any inherited
        -- rotation.
        if valid(inner) then pcall(function() inner:SetVisibility(COLLAPSED) end) end
        if valid(external) then
            pcall(function()
                external:SetVisibility(HIT_TEST_INVISIBLE)
                external:SetRenderOpacity(1)
            end)
            pcall(reassert_icon_transform, layout, index)
            local ok_call, painted, kind = pcall(set_shachi_icon, adapter, id, external)
            ok_set = ok_call and painted
            if ok_set then
                painted_via = "overlay"
                layout.shachi_source = layout.shachi_source or {}
                layout.shachi_source[index] = kind or "hud"
                if (kind or "hud") ~= "card" then
                    layout.shachi_retry_at = layout.shachi_retry_at or {}
                    layout.shachi_retry_at[index] = (layout.shachi_retry_at[index] or 0)
                    layout.shachi_retry_count = layout.shachi_retry_count or {}
                    layout.shachi_retry_count[index] = 0
                end
            end
        end
        if not ok_set and valid(inner) then
            -- Last resort: the old inner-icon path.
            pcall(function()
                inner:SetVisibility(0)
                inner:SetRenderTransformAngle(0)
            end)
            ok_set = pcall(set_shachi_icon, adapter, id, inner)
            if ok_set then painted_via = "inner" end
        end
        layout.shachi_paint_log = layout.shachi_paint_log or {}
        local paint_key = tostring(index) .. ":" .. id
        if layout.shachi_paint_log[paint_key] == nil then
            local used = painted_via or "FAILED"
            layout.shachi_paint_log[paint_key] = used
            adapter.log("ShaChi card slot " .. index .. " = " .. id .. " painted via " .. used)
        end
        if not layout.shachi_transform_logged then
            layout.shachi_transform_logged = true
            pcall(log_icon_chain, layout, adapter, index)
        end
        if ok_set then
            layout.shachi_icon_done[id] = true
        elseif not layout.shachi_icon_warned[id] then
            layout.shachi_icon_warned[id] = true
            adapter.log("ShaChi icon unavailable: " .. id)
        end
        if cast and SHACHI_DUMP_ENABLED then
            -- One-time diagnostic: dump every Image in the button
            -- with name, visibility and brush texture, so we can see
            -- which widget actually carries the donor sword art.
            pcall(function()
                local wtree = button.WidgetTree
                local wroot = valid(wtree) and wtree.RootWidget or nil
                if not layout.shachi_dumped then layout.shachi_dumped = {} end
                local function dump(widget, depth, path)
                    if not valid(widget) or depth > 9 then return end
                    local okn, name = pcall(function() return widget:GetFName():ToString() end)
                    name = okn and name or "?"
                    local okcl, cls = pcall(function() return widget:GetClass():GetFName():ToString() end)
                    cls = okcl and cls or "?"
                    local okc, count = pcall(widget.GetChildrenCount, widget)
                    local key = id .. "|" .. path .. "|" .. name
                    if not layout.shachi_dumped[key] then
                        layout.shachi_dumped[key] = true
                        local okv, v = pcall(function() return widget:GetVisibility() end)
                        local okb, brush = pcall(function()
                            local ro = widget.Brush and widget.Brush.ResourceObject or nil
                            return ro and ro:GetFName():ToString() or "nil-brush"
                        end)
                        adapter.log(("ShaChi dump %s %s/%s cls=%s depth=%s vis=%s brush=%s"):format(
                            id, path, name, cls, tostring(depth),
                            okv and tostring(v) or "?",
                            okb and tostring(brush) or "?"))
                    end
                    if okc and count then
                        for i = 0, count - 1 do
                            local okch, child = pcall(widget.GetChildAt, widget, i)
                            if okch and valid(child) then dump(child, depth + 1, path .. "/" .. name) end
                        end
                    end
                end
                if valid(wroot) then dump(wroot, 0, "root") end
            end)
            -- Single-icon target state: our card art on IconImage
            -- (via the inner path above), native extras hidden.
            pcall(function()
                local wtree = button.WidgetTree
                local wroot = valid(wtree) and wtree.RootWidget or nil
                local function hide_extra(widget, depth)
                    if not valid(widget) or depth > 9 then return end
                    local okn, name = pcall(function() return widget:GetFName():ToString() end)
                    if okn and (name == "EquipImage" or name == "Image_23") then
                        pcall(widget.SetVisibility, widget, 1)
                    elseif okn and name == "ShadowImage" then
                        -- The retainer may keep rendering a stale
                        -- phase or the BP may re-show it, so also
                        -- replace the sword brush with the card art.
                        pcall(set_shachi_icon, adapter, id, widget)
                        pcall(widget.SetVisibility, widget, 1)
                    elseif okn and name == "RetainerBox_0" then
                        -- The retainer renders its children into a
                        -- cached phase texture and can keep showing
                        -- the donor sword even with ShadowImage
                        -- collapsed. Collapse the retainer itself;
                        -- its only children are decorative BG/shadow
                        -- images, so nothing of value is lost.
                        pcall(widget.SetVisibility, widget, 1)
                    end
                    local okc, count = pcall(widget.GetChildrenCount, widget)
                    if okc and count then
                        for i = 0, count - 1 do
                            local okch, child = pcall(widget.GetChildAt, widget, i)
                            if okch and valid(child) then hide_extra(child, depth + 1) end
                        end
                    end
                end
                if valid(wroot) then hide_extra(wroot, 0) end
            end)
        end
    end
    -- Cast gem (purple "铸" mark) is disabled at the user's request:
    -- the engine font lacks CJK glyphs and the fallback never
    -- rendered either. Cast status is simply not marked.
    local gem = layout.shachi_gems and layout.shachi_gems[index]
    if valid(gem) then
        pcall(function() gem:SetVisibility(1) end)
    end
    return true
end

-- v1.3.40: last-resort inventory pass. The native menu loads some card-art
-- textures lazily and under per-weapon names (T_Icon_... / T_...), so only the
-- loaded objects can tell us the real name. One FindAllOf pass after the open
-- animation, at most three per session and at least 4s apart, only while a
-- slot still shows the HUD icon. The result is cached and repainted.
local function scan_card_inventory(adapter, layout, force)
    if not layout or shachi_scan_count >= 3 then return end
    local ok_time, now = pcall(function() return adapter:input_time() end)
    now = (ok_time and type(now) == "number") and now or 0
    if not force and layout.shachi_scan_at and now < layout.shachi_scan_at then return end
    local missing = {}
    for index = 1, 4 do
        local id = layout.shachi_last and layout.shachi_last[index]
        local source = layout.shachi_source and layout.shachi_source[index]
        -- anything but the 45-degree HUD icon (or "not painted yet") counts
        if id and id ~= "None" and (source == nil or source == "hud") then
            missing[#missing+1] = index
        end
    end
    if #missing == 0 then return end
    layout.shachi_scan_at = now + 4.0
    shachi_scan_count = shachi_scan_count + 1
    adapter.log("ShaChi inventory scan: missing=" .. #missing)
    local ok, textures = pcall(function() return FindAllOf("Texture2D") end)
    if not ok or type(textures) ~= "table" then
        adapter.log("ShaChi inventory scan unavailable: " .. tostring(ok))
        return
    end
    local by_name, inventory = {}, {}
    for _, texture in ipairs(textures) do
        if is_texture(texture) then
            local name = texture_name(texture)
            if type(name) == "string" then
                by_name[name] = texture
                if not shachi_scan_logged and name:find("ShaqiWeapon", 1, true) then
                    inventory[#inventory+1] = name
                end
            end
        end
    end
    if not shachi_scan_logged then
        shachi_scan_logged = true
        table.sort(inventory)
        adapter.log("ShaChi inventory textures: "
            .. (#inventory > 0 and table.concat(inventory, ",") or "none"))
    end
    local landed = 0
    for _, index in ipairs(missing) do
        local id = layout.shachi_last[index]
        local art = shachi_art_cache[id]
        if art then
            local texture, name
            for _, wanted in ipairs(card_name_candidates(art)) do
                if by_name[wanted] then texture, name = by_name[wanted], wanted; break end
            end
            if not texture then
                for candidate_name, candidate in pairs(by_name) do
                    if candidate_name:sub(1, 2) == "T_"
                        and not candidate_name:find("Icon_Hud", 1, true)
                        and candidate_name:find("ShaqiWeapon", 1, true)
                        and candidate_name:find(art, 1, true) then
                        texture, name = candidate, candidate_name
                        break
                    end
                end
            end
            if texture then
                shachi_card_cache[id] = texture
                shachi_card_names[id] = name
                local asset = object_asset_path(texture)
                if asset then
                    shachi_icon_paths[id] = asset
                    shachi_icon_kinds[id] = "scan"
                end
                remember_card_folder(adapter, texture)
                adapter.log("ShaChi card art learned: slot " .. index .. " = " .. id
                    .. " (" .. tostring(name) .. ")")
                layout.shachi_last[index] = nil
                layout.shachi_source[index] = "card"
                landed = landed + 1
            end
        end
    end
    if landed > 0 then
        adapter.log("ShaChi card art upgraded: " .. landed .. " slot(s)")
    end
end

-- v1.3.42: harvest the card-art textures the NATIVE widgets are actually
-- displaying. Tree walking + reading image.Brush is read-only and bounded;
-- this is independent of asset paths and of the native getter signatures.
local function widget_weapon_id(button)
    local ok, id = pcall(function() return button.WeaponID end)
    if not ok or not id then return nil end
    local ok_name, name = pcall(function() return id:ToString() end)
    if not ok_name or type(name) ~= "string" or name == "" or name == "None" then return nil end
    return name
end

local function harvest_button_texture(adapter, button, tag)
    local id = widget_weapon_id(button)
    if not id then return nil end
    local ok_find, image = pcall(find_inner_icon, button)
    local texture = nil
    if ok_find and valid(image) then
        local ok_brush, value = pcall(brush_texture, image)
        if ok_brush then texture = value end
    end
    local name
    if valid(texture) then
        name = texture_name(texture)
        local lower = string.lower(name or "")
        adapter.harvest_seen = adapter.harvest_seen or {}
        if not adapter.harvest_seen[id] then
            adapter.harvest_seen[id] = true
            adapter.log("ShaChi harvest " .. tag .. " " .. id .. ": "
                .. tostring(name) .. (is_texture(texture) and " (texture)" or " (not-texture)"))
        end
        if is_texture(texture)
            and not lower:find("icon_hud", 1, true)
            and not lower:find("t_isnew", 1, true) then
            local asset = object_asset_path(texture)
            if asset then
                shachi_icon_paths[id] = asset
                shachi_icon_kinds[id] = tag
            else
                shachi_native_cache[id] = texture
                shachi_native_kind[id] = tag
            end
            return texture
        end
    end
    return nil
end

-- Picker pass: every owned Phantom Edge gets a card here, so this is the
-- reliable way to obtain the card art for ALL slots on the first menu visit.
-- Bounded to a few cards per tick (tree walking 20+ widgets per card).
local PICKER_HARVEST_BUDGET = 4
local function harvest_picker_cards(adapter)
    if not layout or not layout_host then return false end
    local panel = layout_host.W_SystemPanel_V1
    if not valid(panel) or not valid(panel.ButtonGroup) then return true end
    local group = panel.ButtonGroup
    local ok_count, count = pcall(function() return group:GetButtonCount() end)
    if not ok_count or type(count) ~= "number" or count <= 0 then return true end
    if count > 64 then count = 64 end
    local cursor = layout.picker_harvest_cursor or 0
    local learned = 0
    local stop = math.min(count, cursor + PICKER_HARVEST_BUDGET)
    for index = cursor, stop - 1 do
        local ok_button, button = pcall(function() return group:GetButtonBaseAtIndex(index) end)
        if ok_button and valid(button) then
            if harvest_button_texture(adapter, button, "picker") then learned = learned + 1 end
        end
    end
    layout.picker_harvest_cursor = stop
    if learned > 0 then
        layout.shachi_last = layout.shachi_last or {}
        for slot_index = 1, 4 do
            local id = adapter.secondary_slots and adapter.secondary_slots[slot_index]
            if id and shachi_native_cache[id] then
                layout.shachi_last[slot_index] = nil
                pcall(paint_secondary_slot, layout, adapter, slot_index)
            end
        end
    end
    if stop >= count then
        adapter.log("ShaChi picker harvest: "
            .. tostring(layout.picker_harvest_cursor) .. " cards scanned")
        return true
    end
    return false
end

-- Native equipment screen's own two ShaChi buttons (kept as hidden proxies)
-- also carry the card art for the natively equipped slots.
local function harvest_native_buttons(adapter)
    if not layout then return end
    for _, button in ipairs(layout.shachi or {}) do
        if valid(button) then pcall(harvest_button_texture, adapter, button, "native") end
    end
end
local function update_buttons(layout, adapter, host)
    for index, button in ipairs(layout.buttons) do
        local id = adapter.slots[index] or "None"
        local displayed = button.WeaponID
        if layout.ids[index] ~= id or (displayed and displayed:ToString() ~= id) then
            local level = id == "None" and 0 or adapter.backpack:GetWeaponLevel(FName(id),true)
            button:InitMainWeapon(FName(id),level,false,false,host.UIGameplayLogicComponent)
            -- The game's empty-slot setup may disable a freshly cleared button.
            button:SetIsEnabled(true)
            button:SetIsInteractionEnabled(true)
            button:SetVisibility(0)
            layout.ids[index] = id
        end
    end
    for index, button in ipairs(layout.shachi_buttons) do
        local id = adapter.secondary_slots[index] or "None"
        local cast = id ~= "None" and adapter.config.CastSecondaryWeapons
            and adapter.config.CastSecondaryWeapons[id] or false
        -- Donor init (borrowing a cast main-weapon id for a purple badge)
        -- is disabled for good: it paints the donor sword into the clone's
        -- unreachable internal icon, which no overlay could cover (the
        -- tree we can walk is a shared template, not what the clone
        -- renders). Real-id init keeps native icons correct; cast state is
        -- marked by the purple gem instead.
        local init_id = id
        if layout.shachi_ids[index] ~= id then
            -- Some secondary ids resolve only through the main table (the
            -- game's own level query is inconsistent) — fall back so the
            -- level badge never silently disappears.
            local level = id == "None" and 0 or adapter.backpack:GetWeaponLevel(FName(id),false)
            if level == nil and id ~= "None" then
                level = adapter.backpack:GetWeaponLevel(FName(id),true)
            end
            level = level or 0
            layout.shachi_level_logged = layout.shachi_level_logged or {}
            if id ~= "None" and not layout.shachi_level_logged[id] then
                layout.shachi_level_logged[id] = true
                adapter.log("ShaChi level " .. id .. "=" .. tostring(level) .. " (slot " .. index .. ")")
            end
            -- Menu/quit transitions re-run the layout install with a fresh
            -- layout table; calling InitMainWeapon AGAIN on an already-live
            -- button in those windows hard-crashes (dumps 18:50 and 19:20,
            -- both 0.3-0.6ms after the level log). The button keeps its
            -- native state, so skip unless the instance or id actually
            -- changed.
            adapter.shachi_inited = adapter.shachi_inited or {}
            local sig = tostring(index)..":"..init_id
            local done = adapter.shachi_inited[sig]
            local inited = done and same(done,button) or false
            if not inited then
                -- Also skip when this very button instance was initialised
                -- under another id: re-running InitMainWeapon on a live button
                -- is crash-prone and resets the card art (rotated/blank icon).
                for _, other in pairs(adapter.shachi_inited) do
                    if same(other, button) then inited = true; break end
                end
            end
            if not inited then
                button:InitMainWeapon(FName(init_id),level,false,false,host.UIGameplayLogicComponent)
            end
            adapter.shachi_inited[sig] = button
            button:SetIsEnabled(true)
            button:SetIsInteractionEnabled(true)
            button:SetVisibility(0)
            if init_id ~= id then
                -- The badge keeps its donor-painted purple state, but every
                -- native reader of WeaponID must see the real ShaChi id: a
                -- stray main id here gets routed into ShaChi-only table
                -- lookups and hard-crashes the game (observed ~0.25s after
                -- layout install).
                pcall(function() button.WeaponID = FName(id) end)
            end
            layout.shachi_ids[index] = id
        end
        if SHACHI_DUMP_ENABLED and not layout.shachi_tree_dumped then
            -- One-shot tree dump. DISABLED together with the other ShaChi
            -- diagnostics: tree walking has a native crash risk right after
            -- state reset (hard crashes 18:31 and 18:50 mid-walk), and the
            -- data it captured is already applied.
            layout.shachi_tree_dumped = true
            pcall(function()
                local tree = button.WidgetTree
                local root = valid(tree) and tree.RootWidget or nil
                local function dump(widget,depth)
                    if not valid(widget) or depth > 8 then return end
                    local okn,name = pcall(function() return widget:GetFName():ToString() end)
                    local okc,count = pcall(widget.GetChildrenCount,widget)
                    adapter.log("ShaChi btn tree: " .. string.rep("  ",depth)
                        .. tostring(name) .. (okc and count and (" (" .. count .. ")") or ""))
                    if okc and count and count > 0 then
                        for i = 0, count - 1 do
                            local okch,child = pcall(widget.GetChildAt,widget,i)
                            if okch and valid(child) then dump(child,depth+1) end
                        end
                    end
                end
                if valid(root) then dump(root,0) end
            end)
        end
        if SHACHI_PROBE_ENABLED and not layout.shachi_cast_probed then
            layout.shachi_cast_probed = true
            for _, name in ipairs({"GetShaqiWeaponTableData","GetShaChiWeaponTableData",
                "GetWeaponTableData","GetShaqiWeaponInfo","GetWeaponCastLevel",
                "GetWeaponZhuHunLevel","IsWeaponCast","GetWeaponCastData"}) do
                local fn = adapter.backpack[name]
                adapter.log("ShaChi cast probe: " .. name .. "=" .. (type(fn) == "function" and "YES" or "no"))
            end
            -- The native ShaChi button class must have its own init (the native
            -- menu renders cast-purple badges through it); UE4SS cannot enum
            -- UFunctions, so probe candidate names on the kept native buttons.
            local native_btn = layout.shachi and layout.shachi[1]
            if valid(native_btn) then
                for _, name in ipairs({"InitMainWeapon","InitShaChiWeapon","InitShaqiWeapon",
                    "InitShaChi","InitWeapon","InitWeaponInfo","InitByWeapon","InitData",
                    "SetShaChiWeapon","SetShaqiWeapon","UpdateShaChiWeapon","SetWeaponInfo",
                    "UpdateWeaponInfo","InitUI","OnWeaponChanged"}) do
                    local ok_fn, fn = pcall(function() return native_btn[name] end)
                    adapter.log("ShaChi native init probe: " .. name
                        .. "=" .. (ok_fn and type(fn) == "function" and "YES" or "no"))
                end
            end
            -- InitMainWeapon receives UIGameplayLogicComponent; the BP likely
            -- resolves cast state through it. Probe it for cast queries too.
            local comp = host.UIGameplayLogicComponent
            if valid(comp) then
                for _, name in ipairs({"GetShaqiWeaponTableData","GetWeaponCastLevel",
                    "GetWeaponZhuHunLevel","IsWeaponCast","GetWeaponCastData",
                    "GetWeaponQuality","GetWeaponRank","GetCastWeaponList",
                    "GetWeaponCastInfo","GetZhuHunLevel"}) do
                    local ok_fn, fn = pcall(function() return comp[name] end)
                    adapter.log("ShaChi comp probe: " .. name
                        .. "=" .. (ok_fn and type(fn) == "function" and "YES" or "no"))
                end
            end
        end
        -- Icon update: repaint only when the slot id actually changed. The old
        -- 2s / 0.1s re-assert loop rebuilt an identical brush over and over
        -- (SetBrushFromTexture recreates the Slate resource) and re-ran the
        -- native icon find table -- that was the visible hitch on icon
        -- switches. The very first paint waits until the equipment panel has
        -- finished its open animation, so the art is not painted mid-animation.
        local now = adapter:input_time()
        if layout.shachi_last[index] ~= id
            and (not layout.shachi_first_paint_at or now >= layout.shachi_first_paint_at) then
            paint_secondary_slot(layout, adapter, index)
        end
        -- Bounded settle guard: only just after the layout install or a live
        -- switch (~1s, 0.1s cadence) re-assert the brush and identity
        -- transforms so a late native repaint or open animation cannot leave
        -- stale/rotated art. Outside this window nothing periodic runs.
        if layout.shachi_guard_until and now < layout.shachi_guard_until then
            layout.shachi_assert_at = layout.shachi_assert_at or {}
            if now >= (layout.shachi_assert_at[index] or 0) then
                layout.shachi_assert_at[index] = now + 0.1
                local repaired = reassert_icon_transform(layout, index)
                if repaired and not (layout.shachi_repair_logged
                    and layout.shachi_repair_logged[index]) then
                    layout.shachi_repair_logged = layout.shachi_repair_logged or {}
                    layout.shachi_repair_logged[index] = true
                    adapter.log("ShaChi card transform repaired: slot " .. index)
                end
                -- Cheap when the texture is already on the brush (address
                -- compare); still heals a late native brush repaint.
                if id ~= "None" and layout.shachi_last[index] == id then
                    local external = layout.shachi_images and layout.shachi_images[index]
                    if valid(external) then pcall(set_shachi_icon, adapter, id, external) end
                end
            end
        end
        -- v1.3.40: no timed FindAllOf("Texture2D") retries here (the v1.3.37/38
        -- repaint lag). Missing art is learned by scan_card_inventory() once the
        -- open animation has settled; the brush is only rebuilt on real change.
        -- Cheap (transform only, no brush rebuild) maintenance: once a
        -- second re-check the counter-rotation so a late parent animation
        -- cannot leave the art rotated.
        layout.shachi_slow_at = layout.shachi_slow_at or 0
        if now >= layout.shachi_slow_at then
            layout.shachi_slow_at = now + 1.0
            for slow_index = 1, 4 do
                pcall(reassert_icon_transform, layout, slow_index)
            end
        end
        -- One-shot post-animation check: log the overlay/parent angle chain
        -- after the equipment screen has finished opening, so a persistent
        -- rotation can be told apart from the entrance animation.
    end
end

-- Picker "equipped" marker (EquipImage) inside a native weapon card. The native
-- picker marks the two physically equipped weapons; the mod re-targets the
-- marker to the card that matches the slot being edited. Tree walking follows
-- the same proven primitives as find_inner_icon/tint_cast_badge (depth limit,
-- no re-parenting).
local function find_equip_marker(button)
    local ok_tree, tree = pcall(function() return button.WidgetTree end)
    if not ok_tree or not valid(tree) then return nil end
    local ok_root, root = pcall(function() return tree.RootWidget end)
    if not ok_root or not valid(root) then return nil end
    local exact, fallback = nil, nil
    local function walk(widget, depth)
        if exact or not valid(widget) or depth > 10 then return end
        local ok_name, name = pcall(function() return widget:GetFName():ToString() end)
        if ok_name and type(name) == "string" then
            if name == "EquipImage" then
                exact = widget
                return
            elseif not fallback and not name:find("EquipSlot", 1, true) then
                local equip = name:find("Equip", 1, true)
                local mark = name:find("Image", 1, true) or name:find("Icon", 1, true) or name:find("Mark", 1, true)
                if equip and mark then fallback = widget end
            end
        end
        local ok_count, count = pcall(widget.GetChildrenCount, widget)
        if ok_count and type(count) == "number" and count > 0 then
            for index = 0, count - 1 do
                local ok_child, child = pcall(widget.GetChildAt, widget, index)
                if ok_child and valid(child) then
                    walk(child, depth + 1)
                    if exact then return end
                end
            end
        end
    end
    walk(root, 0)
    return exact or fallback
end


local function find_picker(adapter)
    for _, class in ipairs(EQUIPMENT) do
        for _, candidate in ipairs(FindAllOf(class) or {}) do
            if in_picker(candidate)
                and same(candidate:GetOwningPlayer(),adapter.pc) and valid(candidate.W_SystemPanel_V1) then
                return candidate
            end
        end
    end
end

function M.attach(adapter)
    local picker, previous_keys, previous_id, next_search, next_layout_search, hook
    local replacement, layout, layout_host, layout_failed, clicked_hook
    local target_slot, native_proxy, opening, confirm_down, mouse_down, preview_click, opens_until
    local target_secondary, shachi_hook, shachi_request, shachi_click, selected_secondary
    local remove_hook, minimum_hook, remove_request, selected_slot, remove_down, raw_click, raw_remove, picker_click
    local suppress_open
    if RegisterKeyBind and Key then
        if Key.LEFT_MOUSE_BUTTON then RegisterKeyBind(Key.LEFT_MOUSE_BUTTON,function() raw_click = true end) end
        if Key.R then RegisterKeyBind(Key.R,function() raw_remove = true end) end
    end
    local function menu(self)
        return self.session_slots and valid(self.router) and self.router:IsMenuInputModeUI()
            and not self.backpack:HasForcedWeaponLoadout() and not self.backpack:HasEquippedWeaponsSnapshot()
    end

    local function picker_slot()
        if target_slot then return target_slot end
        if layout and layout.alias then
            for index, button in ipairs(layout.buttons) do
                if same(button,layout.alias) then return index end
            end
        end
    end

    local function consume_confirmation()
        suppress_open = true
        preview_click, raw_click, picker_click = nil,false,false
        confirm_down, mouse_down = true,true
    end

    -- Immediately repaint one Phantom Edge slot after an assignment. Normally
    -- the card art is only refreshed by update_buttons; while the native ShaChi
    -- picker is still open that function does not run, so the old icon stayed
    -- visible until the menu was reopened. Also opens a fast re-assert window so
    -- a late native repaint cannot overwrite the new art.
    local function refresh_secondary_slot(index)
        if not layout or not index then return end
        layout.shachi_last = layout.shachi_last or {}
        layout.shachi_assert_at = layout.shachi_assert_at or {}
        layout.shachi_last[index] = nil
        layout.shachi_assert_at[index] = 0
        local ok_time, now = pcall(function() return adapter:input_time() end)
        now = (ok_time and type(now) == "number" and now) or 0
        -- Live switch: make one cheap preload attempt for the newly assigned
        -- weapon (its card art may have been streamed in by the picker), then
        -- paint immediately. No inner-icon tree walk and no InitMainWeapon
        -- re-run here (both were hitch/crash sources).
        pcall(prewarm_shachi_cards, adapter,
            adapter.secondary_slots and adapter.secondary_slots[index] or nil, now)
        layout.shachi_first_paint_at = 0
        layout.shachi_guard_until = now + 1.0
        layout.shachi_settle_at = now + 1.5
        local ok, problem = pcall(paint_secondary_slot, layout, adapter, index)
        if not ok and not layout.shachi_paint_warned then
            layout.shachi_paint_warned = true
            adapter.log("ShaChi immediate repaint unavailable: " .. tostring(problem))
        end
    end

    -- Picker equipped-marker re-targeting (see find_equip_marker). Throttled to
    -- ~0.12s; only the card matching the slot being edited keeps its marker.
    local picker_marker, picker_mouse_down, picker_last_card, picker_last_id
    local function picker_card_id(button)
        local ok, id = pcall(function() return button.WeaponID end)
        if not ok or not id then return nil end
        local ok_name, name = pcall(function() return id:ToString() end)
        if not ok_name or type(name) ~= "string" or name == "" or name == "None" then return nil end
        return name
    end
    local function update_picker_marker(self)
        if not valid(layout_host) or not in_picker(layout_host) then return end
        if not target_slot then return end
        local ok_now, now = pcall(function() return self:input_time() end)
        if not ok_now or type(now) ~= "number" then return end
        picker_marker = picker_marker or {cache={}, shown={}, next_at=0}
        if now < picker_marker.next_at then return end
        picker_marker.next_at = now + 0.12
        local panel = layout_host.W_SystemPanel_V1
        if not valid(panel) or not valid(panel.ButtonGroup) then return end
        local group = panel.ButtonGroup
        local wanted
        if target_secondary then wanted = self.secondary_slots[target_slot]
        else wanted = self.slots[target_slot] end
        if wanted == false or wanted == nil or wanted == "" then wanted = nil end
        local ok_count, count = pcall(function() return group:GetButtonCount() end)
        if not ok_count or type(count) ~= "number" or count <= 0 then return end
        local any_marker = false
        for card = 0, count - 1 do
            local ok_button, button = pcall(function() return group:GetButtonBaseAtIndex(card) end)
            if ok_button and valid(button) then
                local id = picker_card_id(button)
                if id then
                    local ok_addr, addr = pcall(function() return button:GetAddress() end)
                    local marker
                    if ok_addr and addr then marker = picker_marker.cache[addr] end
                    if not valid(marker) then
                        marker = nil
                        local ok_find, found = pcall(find_equip_marker, button)
                        if ok_find and valid(found) then
                            marker = found
                            if ok_addr and addr then picker_marker.cache[addr] = marker end
                        end
                    end
                    if valid(marker) then
                        any_marker = true
                        if not picker_marker.named then
                            picker_marker.named = true
                            pcall(function()
                                adapter.log("picker equipped marker widget: "
                                    .. marker:GetFName():ToString())
                            end)
                        end
                        local show = wanted ~= nil and id == wanted
                        local ok_vis, vis = pcall(function() return marker:GetVisibility() end)
                        local shown_vis = ok_vis and (vis == 0 or vis == 3 or vis == 4)
                        if show then
                            if not shown_vis then
                                local style = (ok_addr and addr and picker_marker.shown[addr]) or HIT_TEST_INVISIBLE
                                pcall(function() marker:SetVisibility(style) end)
                            end
                            pcall(function() marker:SetRenderOpacity(1) end)
                        elseif not (ok_vis and (vis == 1 or vis == 2)) then
                            pcall(function() marker:SetVisibility(COLLAPSED) end)
                        end
                        if shown_vis and ok_addr and addr then picker_marker.shown[addr] = vis end
                    end
                end
            end
        end
        if not any_marker and not picker_marker.warned then
            picker_marker.warned = true
            adapter.log("picker equipped marker not found")
        end
    end


    -- Card under the mouse inside the native picker (geometry based, because
    -- CommonUI click events are not reliable for every shadow-arm card class).
    local function picker_pointer_card(self)
        local panel = layout_host and layout_host.W_SystemPanel_V1
        if not valid(panel) or not valid(panel.ButtonGroup) then return nil end
        local group = panel.ButtonGroup
        local ok_found, found = pcall(function()
            local widgets = StaticFindObject("/Script/UMG.Default__WidgetLayoutLibrary")
            local slate = StaticFindObject("/Script/UMG.Default__SlateBlueprintLibrary")
            if not valid(widgets) or not valid(slate) then return nil end
            local mouse = widgets:GetMousePositionOnViewport(self.pc)
            local absolute = slate:LocalToAbsolute(widgets:GetViewportWidgetGeometry(self.pc),mouse)
            local ok_count, count = pcall(function() return group:GetButtonCount() end)
            if not ok_count or type(count) ~= "number" or count <= 0 then return nil end
            for card = 0, count - 1 do
                local ok_button, button = pcall(function() return group:GetButtonBaseAtIndex(card) end)
                if ok_button and valid(button) then
                    local ok_under, under = pcall(function()
                        return slate:IsUnderLocation(button:GetCachedGeometry(),absolute)
                    end)
                    if ok_under and under then return button end
                end
            end
        end)
        if ok_found and valid(found) then return found end
        return nil
    end


    local function install_hook()
        local path = "/Script/ProjectPBZ.PBZBackPackSubsystem:ReplaceWeaponByIndex"
        local object = StaticFindObject(path)
        if not valid(object) then return end
        hook = RegisterHook(path,function(context,new_id,index)
            replacement = nil
            if not menu(adapter) or not same(adapter.backpack,context:get()) then return end
            local physical = index:get()+1
            if physical ~= 1 and physical ~= 2 then return end
            local active = adapter:active_id()
            local slot = in_picker(layout_host) and picker_slot()
            if slot then
                target_slot = slot
                layout.was_picker = true
                replacement = {slot=slot,physical=physical,id=new_id:get():ToString(),active=active,from_picker=true}
                return
            end
            local previous = adapter:equipment()[physical]
            for slot=1,4 do
                if adapter.slots[slot] == previous then
                    replacement = {slot=slot,physical=physical,id=new_id:get():ToString(),active=active}
                    return
                end
            end
            if not adapter.slots[physical] then
                replacement = {slot=physical,physical=physical,id=new_id:get():ToString(),active=active}
            end
        end,function()
            local request = replacement
            replacement = nil
            if request and adapter:equipment()[request.physical] == request.id then
                if request.from_picker then consume_confirmation() end
                if not save_assignment(adapter,request.slot,request.id,request.active) then
                    adapter.log("Could not save weapon assignment for slot " .. request.slot)
                end
            end
        end)
    end

    local function install_remove_hook()
        local path = "/Script/ProjectPBZ.PBZBackPackSubsystem:RemoveWeaponByID"
        if not valid(StaticFindObject(path)) then return end
        remove_hook = RegisterHook(path,function(context,name,main)
            remove_request = nil
            if not selected_slot or not menu(adapter) or in_picker(layout_host)
                or not same(adapter.backpack,context:get()) or not main:get() then return end
            local id = name:get():ToString()
            if adapter.slots[selected_slot] == id then remove_request = {slot=selected_slot,id=id} end
        end,function()
            local request = remove_request
            remove_request = nil
            if not request then return end
            for _, id in ipairs(adapter:equipment()) do if id == request.id then return end end
            save_assignment(adapter,request.slot,nil)
        end)
    end

    local function install_shachi_hook()
        local path = "/Script/ProjectPBZ.PBZBackPackSubsystem:ReplaceShaChiWeaponByIndex"
        if not valid(StaticFindObject(path)) then return end
        shachi_hook = RegisterHook(path,function(context,new_id,index)
            shachi_request = nil
            if not menu(adapter) or not same(adapter.backpack,context:get()) then return end
            if target_slot and target_secondary then
                shachi_request = {slot=target_slot,id=new_id:get():ToString()}
            end
        end,function()
            local request = shachi_request
            shachi_request = nil
            if not request then return end
            if adapter:assign_secondary(request.slot,request.id) then
                consume_confirmation()
                refresh_secondary_slot(request.slot)
                adapter.log("ShaChi picker confirmed slot " .. request.slot .. ": " .. request.id)
            end
        end)
    end

    local function install_minimum_hook()
        local path = "/Script/ProjectPBZ.PBZBackPackSubsystem:IsFullEquipNormalWeapons"
        if not valid(StaticFindObject(path)) then return end
        minimum_hook = RegisterHook(path,function() end,function(context)
            -- The native equipment screen checks this before calling removal.
            -- Override it only for an explicit remove gesture on our selected cell.
            if not selected_slot or not layout or in_picker(layout_host) or not menu(adapter)
                or not same(adapter.backpack,context:get())
                or not same(layout.group:GetSelectedButtonBase(),layout.buttons[selected_slot])
                or not (raw_remove or any_held(adapter,REMOVE_KEYS)) then return end
            local id = adapter.slots[selected_slot]
            if id then
                for _, resident in ipairs(adapter:equipment()) do
                    if resident == id then return true end
                end
            end
        end)
    end

    local function get_native_slot(index)
        local physical = adapter:equipment()
        local active = adapter.backpack:GetCurrentMainWeaponIndex()
        local wanted = adapter.slots[index]
        if wanted and wanted == physical[active+1] then return layout.native_first end
        return layout.native_other
    end

    local function confirm_picker_fallback(self)
        if not target_slot then return end
        local panel = layout_host.W_SystemPanel_V1
        if not valid(panel) or not valid(panel.ButtonGroup) then return end
        local button = panel.ButtonGroup:GetSelectedButtonBase()
        local class = StaticFindObject(WEAPON_BUTTON)
        if not valid(button) or not valid(class) or not button:IsA(class) then return end
        local id = button.WeaponID
        local name = id:ToString()
        if name == "" or name == "None" or not self.backpack:HasWeapon(id,true) then return end
        local equipped, resident, empty = self:equipment(), false, true
        for _, weapon in ipairs(equipped) do
            if weapon == name then resident = true end
            if weapon ~= "" and weapon ~= "None" then empty = false end
        end
        if not resident and (not empty or self.slots[target_slot]) then return end
        local library = StaticFindObject("/Script/Engine.Default__SubsystemBlueprintLibrary")
        local manager_class = StaticFindObject("/Script/ProjectPBZ.EventPipelineManager")
        if valid(library) and valid(manager_class) then
            local manager = library:GetWorldSubsystem(self.pawn,manager_class)
            if valid(manager) and manager:HasTagWithOutSource({TagName=FName("dhs.击杀.左殇义体二阶段")})
                and not manager:HasTagWithOutSource({TagName=FName("jhsy.镜花水月.结局传送进入")}) then return end
        end
        if resident then
            if not save_assignment(self,target_slot,name) then return end
        else
            self.backpack:ReplaceWeaponByIndex(id,0)
            if self.slots[target_slot] ~= name then return end
        end
        consume_confirmation()
        if in_picker(layout_host) then layout_host:BackInput() end
    end

    local function button_index(group, button)
        for button_index=0,group:GetButtonCount()-1 do
            if same(group:GetButtonBaseAtIndex(button_index),button) then return button_index end
        end
    end

    -- Mouse confirmation for the native ShaChi picker: clicking the already
    -- selected card assigns it to the Lua slot and closes the picker. Space
    -- keeps using the native ReplaceShaChiWeaponByIndex hook path.
    local function confirm_secondary_picker_fallback(self, clicked_id)
        if not target_secondary or not target_slot then return false end
        local name = clicked_id
        if type(name) ~= "string" or name == "" or name == "None" then
            -- Geometry click detection is authoritative; only fall back to the
            -- ButtonGroup selection when no geometry id was captured.
            local panel = layout_host and layout_host.W_SystemPanel_V1
            if not valid(panel) or not valid(panel.ButtonGroup) then return false end
            local group = panel.ButtonGroup
            local ok_button, button = pcall(function() return group:GetSelectedButtonBase() end)
            if not ok_button or not valid(button) then return false end
            local ok_index, index = pcall(button_index,group,button)
            if not ok_index or not index then return false end
            local ok_id, id = pcall(function() return button.WeaponID end)
            if not ok_id or not id then return false end
            local ok_name, value = pcall(function() return id:ToString() end)
            if not ok_name or type(value) ~= "string" then return false end
            name = value
        end
        if type(name) ~= "string" or name == "" or name == "None" then return false end
        local ok_own, owned = pcall(function() return self.backpack:HasWeapon(FName(name),false) end)
        if not ok_own or not owned then return false end
        if not self:assign_secondary(target_slot,name) then return false end
        adapter.log("ShaChi mouse confirmed slot " .. target_slot .. ": " .. name)
        refresh_secondary_slot(target_slot)
        consume_confirmation()
        if in_picker(layout_host) then
            pcall(function() layout_host:BackInput() end)
        end
        return true
    end


    local function select_native(native_slot)
        local group = layout.group
        local index = button_index(group,native_slot)
        if index then group:SelectButtonAtIndex(index,false) end
        if not same(group:GetSelectedButtonBase(),native_slot) then native_slot:PBZSetSelected(true) end
    end

    local function preview_weapon(self, slot)
        local button, proxy = layout.buttons[slot], layout.native_other
        -- The game's description handler is bound to its original equipment button.
        if pcall(function() proxy.OnSelectedChangedBase:Broadcast(button,true) end) then return end
        local id = proxy.WeaponID:ToString()
        proxy.WeaponID = FName(layout.ids[slot])
        local ok, problem = pcall(select_native,proxy)
        proxy.WeaponID = FName(id)
        button:PBZSetSelected(true)
        button:SetUserFocus(self.pc)
        if not ok then error(problem) end
    end

    local function preview_secondary(self, slot)
        local button, proxy = layout.shachi_buttons[slot], layout.shachi[2]
        if pcall(function() proxy.OnSelectedChangedBase:Broadcast(button,true) end) then return end
        local id = proxy.WeaponID:ToString()
        proxy.WeaponID = FName(layout.shachi_ids[slot] or "")
        local ok, problem = pcall(select_native,proxy)
        proxy.WeaponID = FName(id)
        button:PBZSetSelected(true)
        button:SetUserFocus(self.pc)
        if not ok then error(problem) end
    end

    local function remove_selected(self,index)
        local id = self.slots[index]
        if not id then return end
        local library = StaticFindObject("/Script/GameplayAbilities.Default__AbilitySystemBlueprintLibrary")
        local asc = valid(library) and library:GetAbilitySystemComponent(self.pawn)
        if not valid(asc) or asc:HasMatchingGameplayTag({TagName=FName("CharacterState.InCombat")}) then return end
        for _, physical in ipairs(self:equipment()) do
            if physical == id then
                self.backpack:RemoveWeaponByID(FName(id),true)
                for _, remaining in ipairs(self:equipment()) do if remaining == id then return end end
                break
            end
        end
        if self.slots[index] == id then save_assignment(self,index,nil) end
    end

    local function open_picker(index, now)
        if suppress_open or opening or not valid(layout_host) or in_picker(layout_host) then return end
        restore_alias(layout)
        local native_slot = get_native_slot(index)
        opening = true
        target_slot = index
        native_proxy = native_slot
        opens_until = now+0.4
        local ok, problem = pcall(function()
            select_native(native_slot)
            native_slot:HandleButtonClicked()
        end)
        opening = false
        if not ok then target_slot = nil; error(problem) end
        adapter.log("Equipment picker requested for slot " .. index)
    end

    local function open_secondary_picker(index, now)
        if suppress_open or opening or not valid(layout_host) or in_picker(layout_host) then return end
        local native_slot = layout.shachi[2]
        opening = true
        target_slot, target_secondary = index, true
        native_proxy = native_slot
        opens_until = now+0.4
        local ok, problem = pcall(function()
            select_native(native_slot)
            native_slot:HandleButtonClicked()
        end)
        opening = false
        if not ok then target_slot, target_secondary = nil, nil; error(problem) end
        adapter.log("ShaChi picker requested for slot " .. index)
    end

    local function update_layout(self, now)
        if layout_host and (not valid(layout_host) or not layout_host:IsVisible()) then
            release_layout(layout)
            layout,layout_host,layout_failed,target_slot,confirm_down,mouse_down = nil,nil,nil,nil,nil,nil
            target_secondary = nil
        end
        if layout_failed then return end
        if not layout then
            if next_layout_search and now < next_layout_search and now >= next_layout_search-0.2 then return end
            next_layout_search = now+0.2
            local host = find_equipment(self)
            if not host or in_picker(host) then return end
            if not clicked_hook then
                if not valid(StaticFindObject(CLICKED)) then return end
                clicked_hook = RegisterHook(CLICKED,function(context)
                    if not layout or opening or suppress_open or not menu(self) then return end
                    local button = context:get()
                    if in_picker(layout_host) then
                        local panel = layout_host.W_SystemPanel_V1
                        local slot = picker_slot()
                        if slot and valid(panel) and valid(panel.ButtonGroup) then
                            local group = panel.ButtonGroup
                            if not valid(button) then return end
                            local ok_group, in_group = pcall(button_index,group,button)
                            if not ok_group or not in_group then return end
                            if not target_secondary then
                                -- Main picker cards are the native weapon buttons.
                                local class = StaticFindObject(WEAPON_BUTTON)
                                if not valid(class) or not button:IsA(class) then return end
                            end
                            local selected = same(button,group:GetSelectedButtonBase())
                            if not target_slot then
                                target_slot = slot
                                if not target_secondary then
                                    native_proxy = get_native_slot(slot)
                                    restore_alias(layout)
                                    select_native(native_proxy)
                                end
                            end
                            if not selected then pcall(function() button:PBZSetSelected(true) end) end
                            picker_click = same(button,group:GetSelectedButtonBase())
                        end
                        return
                    end
                    for index, current in ipairs(layout.buttons) do
                        if same(current,button) then
                            preview_click = index
                            return
                        end
                    end
                    for index, current in ipairs(layout.shachi_buttons) do
                        if same(current,button) then
                            shachi_click = index
                            return
                        end
                    end
                end)
            end
            layout = {buttons={},companions={},ids={},shachi={},shachi_boxes={},shachi_buttons={},
                shachi_gems={},shachi_badges={},shachi_badge_boxes={},shachi_badge_moved={},
                shachi_backdrops={},shachi_stacks={},
                shachi_ids={},shachi_images={},shachi_inner={},shachi_icon_done={},shachi_icon_warned={},
                shachi_last={}}
            layout_host = host
            make_layout(layout,self,host)
            -- Do not paint during the native open animation; start re-asserting
            -- right after it settles.
            layout.shachi_first_paint_at = now
            layout.shachi_guard_until = now + 1.2
            layout.shachi_settle_at = now + 1.6
            update_buttons(layout,self,host)
            layout.buttons[1]:PBZSetSelected(true)
            layout.buttons[1]:SetUserFocus(self.pc)
            self.log("Four Lua equipment slots installed")
        end
        if in_picker(layout_host) then
            local entered = not layout.was_picker
            if entered then
                picker_marker, picker_last_card, picker_last_id, picker_mouse_down = nil, nil, nil, nil
                -- v1.3.40: the native picker builds a card for every owned
                -- Phantom Edge, so its card-art textures get loaded here even
                -- for slots the native HUD never shows. Schedule one capped
                -- inventory pass a moment after the picker opens to learn them.
                layout.shachi_picker_scan_at = now + 0.8
            end
            if layout.shachi_picker_scan_at and now >= layout.shachi_picker_scan_at then
                layout.shachi_picker_scan_at = nil
                pcall(scan_card_inventory, adapter, layout, true)
            end
            layout.was_picker = true
            opens_until,preview_click,shachi_click = nil,nil,nil
            layout.preview_slot,layout.preview_id,layout.hovered = nil,nil,nil
            layout.mouse_slot, layout.mouse_slot_kind, layout.hovered_kind = nil, nil, nil
            if not target_slot and not target_secondary and picker_slot() then
                target_slot = picker_slot()
                native_proxy = get_native_slot(target_slot)
            end
            restore_alias(layout)
            if target_slot and valid(native_proxy) and not same(layout.group:GetSelectedButtonBase(),native_proxy) then
                select_native(native_proxy)
            end
            local pressed = any_held(self,CONFIRM_KEYS)
            local mouse = key_held(self,MOUSE_KEY)
            local mouse_press = (raw_click or (mouse and not picker_mouse_down)) and true or false
            local secondary_click_id
            if target_secondary and not entered and not suppress_open and (mouse_press or picker_click) then
                local card = picker_pointer_card(self)
                if not valid(card) and picker_click then
                    local ok_card, selected_card = pcall(function()
                        local panel = layout_host.W_SystemPanel_V1
                        if not valid(panel) or not valid(panel.ButtonGroup) then return nil end
                        return panel.ButtonGroup:GetSelectedButtonBase()
                    end)
                    if ok_card and valid(selected_card) then card = selected_card end
                end
                if valid(card) then
                    local ok_addr, card_address = pcall(function() return card:GetAddress() end)
                    if ok_addr and card_address and card_address == picker_last_card then
                        -- Second click on the same card: confirm the id captured
                        -- from the clicked card itself. Native selection can lag
                        -- one frame, so do not trust GetSelectedButtonBase here.
                        secondary_click_id = picker_last_id or picker_card_id(card)
                    else
                        -- First click: select only; the second click confirms.
                        pcall(function() card:PBZSetSelected(true) end)
                        if ok_addr then picker_last_card = card_address end
                        picker_last_id = picker_card_id(card)
                    end
                end
            end

            if not entered and not suppress_open then
                if target_secondary then
                    -- ShaChi picker: Space keeps using the native confirm ->
                    -- ReplaceShaChiWeaponByIndex hook path. Mouse users confirm
                    -- by clicking the already-selected card again.
                    local clicked_id = secondary_click_id or (picker_click and picker_last_card and picker_last_id) or nil
                    if clicked_id then
                        local ok, problem = pcall(confirm_secondary_picker_fallback,self,clicked_id)
                        if not ok then self.log("ShaChi confirmation fallback unavailable: "..tostring(problem)) end
                    end
                elseif picker_click or pressed and confirm_down==false then
                    -- Main picker: mouse confirm or Space confirm fallback.
                    -- (ShaChi uses the native ReplaceShaChiWeaponByIndex hook
                    -- for Space and confirm_secondary_picker_fallback for mouse.)
                    local ok, problem = pcall(confirm_picker_fallback,self)
                    if not ok then self.log("Equipment confirmation fallback unavailable: "..tostring(problem)) end
                end
            end
            pcall(update_picker_marker,self)
            confirm_down,picker_click = pressed,false
            raw_click = false
            picker_mouse_down = mouse
            return
        end
        if opens_until and now<opens_until then return end
        if opens_until and target_slot then self.log("Native equipment picker did not open for slot " .. target_slot) end
        if layout.was_picker then
            consume_confirmation()
            local button = target_secondary and layout.shachi_buttons[target_slot or 1]
                or layout.buttons[target_slot or 1]
            button:PBZSetSelected(true)
            button:SetUserFocus(self.pc)
            layout.was_picker,layout.action_slot = nil,nil
        end
        target_slot,target_secondary,native_proxy = nil,nil,nil
        opens_until = nil
        update_buttons(layout,self,layout_host)
        if self.compat_equipment_focus then
            local button = layout.buttons[self.compat_equipment_focus]
            self.compat_equipment_focus = nil
            button:PBZSetSelected(true)
            button:SetUserFocus(self.pc)
            layout.action_slot = nil
        end
        local pressed = any_held(self,CONFIRM_KEYS)
        local mouse = key_held(self,MOUSE_KEY)
        local hovered, hovered_kind = hovered_slot(layout)
        local mouse_confirm, mouse_confirm_kind
        -- Main slots: a stale mouse cursor is cleared when the selection moves.
        -- Phantom Edges keep their cursor while the pointer stays on the slot so
        -- the two-click select -> confirm gesture survives CommonUI's focus
        -- changes (their group selection can lag one frame).
        if hovered ~= layout.hovered or hovered_kind ~= layout.hovered_kind
            or (layout.mouse_slot and not valid(slot_button(layout,layout.mouse_slot,layout.mouse_slot_kind)))
            or (layout.mouse_slot and layout.mouse_slot_kind ~= "secondary"
                and not same(layout.group:GetSelectedButtonBase(),
                    slot_button(layout,layout.mouse_slot,layout.mouse_slot_kind))) then
            layout.mouse_slot, layout.mouse_slot_kind = nil, nil
        end
        if not suppress_open then
            local pointer, pointer_kind
            if preview_click then pointer, pointer_kind = preview_click, "main"
            elseif shachi_click then pointer, pointer_kind = shachi_click, "secondary" end
            -- Count the press once. CommonUI may also report a click on release.
            if not mouse_down and (raw_click or preview_click or shachi_click or mouse and mouse_down==false) then
                local ok, index, kind = pcall(pointer_slot,layout,self)
                local clicked, clicked_kind
                if ok and index then clicked, clicked_kind = index, kind or "main" end
                if not clicked then
                    if preview_click then clicked, clicked_kind = preview_click, "main"
                    elseif shachi_click then clicked, clicked_kind = shachi_click, "secondary" end
                end
                if clicked and clicked == layout.mouse_slot
                    and (clicked_kind or "main") == (layout.mouse_slot_kind or "main") then
                    mouse_confirm, mouse_confirm_kind = clicked, clicked_kind
                end
                layout.mouse_slot, layout.mouse_slot_kind = clicked, clicked_kind
                if clicked then pointer, pointer_kind = clicked, clicked_kind end
            end
            if not pointer and hovered ~= layout.hovered then pointer, pointer_kind = hovered, hovered_kind end
            if pointer then
                local button = slot_button(layout,pointer,pointer_kind)
                if valid(button) then
                    pcall(function() button:PBZSetSelected(true) end)
                    pcall(function() button:SetUserFocus(self.pc) end)
                end
            end
        end
        layout.hovered, layout.hovered_kind = hovered, hovered_kind
        preview_click,raw_click,shachi_click = nil,false,nil
        local selected = layout.group:GetSelectedButtonBase()
        selected_slot,selected_secondary = nil,nil
        for index,button in ipairs(layout.buttons) do
            if same(selected,button) then selected_slot = index; break end
        end
        if not selected_slot then
            for index,button in ipairs(layout.shachi_buttons) do
                if same(selected,button) then selected_secondary = index; break end
            end
        end
        local preview_id = selected_slot and layout.ids[selected_slot]
        if selected_secondary then preview_id = layout.shachi_ids[selected_secondary] end
        local preview_kind = selected_secondary and "s" or "m"
        if (selected_slot or selected_secondary)
            and (layout.preview_slot ~= (selected_slot or selected_secondary)
                or layout.preview_id ~= preview_id or layout.preview_kind ~= preview_kind) then
            local ok, problem
            if selected_secondary then
                ok, problem = pcall(preview_secondary,self,selected_secondary)
            else
                ok, problem = pcall(preview_weapon,self,selected_slot)
            end
            if not ok then self.log("Equipment preview unavailable: "..tostring(problem)) end
            layout.action_slot = nil
        end
        layout.preview_slot,layout.preview_id,layout.preview_kind = selected_slot or selected_secondary,preview_id,preview_kind
        local alias = not suppress_open and selected_slot and layout.buttons[selected_slot] or nil
        if alias ~= layout.alias and not same(alias,layout.alias) then
            restore_alias(layout)
            if alias then
                layout_host.MainWeapon_Other = alias
                layout.alias = alias
            end
        end
        pcall(show_actions,layout,self,selected_slot)
        if suppress_open then
            confirm_down,mouse_down = pressed,mouse
            if not pressed and not mouse then suppress_open = nil end
            return
        end
        local confirm_slot, confirm_secondary
        if mouse_confirm then
            confirm_slot, confirm_secondary = mouse_confirm, mouse_confirm_kind == "secondary"
        elseif pressed and confirm_down==false and (selected_slot or selected_secondary) then
            confirm_slot = selected_slot or selected_secondary
            confirm_secondary = selected_secondary ~= nil
        end
        local remove = any_held(self,REMOVE_KEYS)
        if selected_slot and (raw_remove or remove and remove_down==false) then remove_selected(self,selected_slot) end
        -- Phantom Edge slots only record assignments; no native weapon removal.
        if selected_secondary and (raw_remove or remove and remove_down==false)
            and self.secondary_slots[selected_secondary] then
            if self:assign_secondary(selected_secondary,nil) then
                refresh_secondary_slot(selected_secondary)
            end
        end
        raw_remove,remove_down = false,remove
        confirm_down = pressed
        mouse_down = mouse
        if confirm_slot then
            layout.mouse_slot, layout.mouse_slot_kind = nil, nil
            if confirm_secondary then open_secondary_picker(confirm_slot,now)
            else open_picker(confirm_slot,now) end
        end
    end

    local function update(self)
        if not menu(self) then
            restore_alias(layout)
            picker,previous_keys,previous_id,next_search,next_layout_search = nil,nil,nil,nil,nil
            confirm_down,mouse_down,preview_click,opens_until,target_slot,native_proxy = nil,nil,nil,nil,nil,nil
            target_secondary = nil
            picker_marker, picker_last_card, picker_last_id, picker_mouse_down = nil, nil, nil, nil
            if layout then
                layout.preview_slot,layout.preview_id,layout.hovered,layout.mouse_slot = nil,nil,nil,nil
                layout.hovered_kind,layout.mouse_slot_kind = nil,nil
            end
            selected_slot,remove_down,raw_click,raw_remove = nil,nil,false,false
            picker_click = false
            suppress_open = nil
            self.compat_equipment_focus = nil
            return
        end
        if not hook then install_hook() end
        if not remove_hook then install_remove_hook() end
        if not minimum_hook then install_minimum_hook() end
        if not shachi_hook then install_shachi_hook() end
        local now = self:input_time()
        local layout_ok, layout_error = pcall(update_layout,self,now)
        if not layout_ok then
            release_layout(layout)
            picker_marker, picker_last_card, picker_last_id, picker_mouse_down = nil, nil, nil, nil
            layout,layout_failed = nil,true
            self.log("Equipment layout kept native: "..tostring(layout_error))
        end
        if not in_picker(picker) then
            if next_search and now < next_search and now >= next_search-0.2 then return end
            next_search = now+0.2
            picker,previous_keys,previous_id = find_picker(self),nil,nil
        end
        if not valid(picker) then return end
        local group = picker.W_SystemPanel_V1.ButtonGroup
        if not valid(group) then return end
        local selected = group:GetSelectedButtonBase()
        local weapon_class = StaticFindObject(WEAPON_BUTTON)
        local id
        if valid(selected) and valid(weapon_class) and selected:IsA(weapon_class) then
            id = selected.WeaponID:ToString()
        end
        local directions, modifier = self:read()
        local keyboard = self:read_keyboard()
        local keys = {}
        for slot=1,4 do keys[slot] = keyboard[slot] or (modifier and directions[slot]) end
        if previous_keys and previous_id then
            for slot=1,4 do
                if keys[slot] and not previous_keys[slot] then
                    -- The ShaChi picker assigns to the Lua Phantom Edge slots.
                    if target_secondary then
                        if self:assign_secondary(slot,previous_id) then
                            refresh_secondary_slot(slot)
                            self:notify("Phantom Edge assigned to slot " .. slot)
                        end
                    elseif save_assignment(self,slot,previous_id) then
                        self:notify(self.config.Language == "fr" and ("Arme affectée à l’emplacement " .. slot)
                            or ("Weapon assigned to slot " .. slot))
                    end
                    break
                end
            end
        end
        previous_keys,previous_id = keys,id
    end
    local failed
    function adapter:update_equipment()
        if failed then return end
        -- v1.3.40: preload Phantom Edge card art while the menu is closed, so
        -- the first equipment open paints the real card texture immediately.
        pcall(function()
            if not valid(self.backpack) then return end
            local ok_time, now = pcall(function() return self:input_time() end)
            prewarm_shachi_cards(self, nil, (ok_time and type(now) == "number") and now or 0)
        end)
        local ok, problem = pcall(update,self)
        -- v1.3.42: menu maintenance that must run every tick even when the
        -- native flow makes update() return early (the v1.3.40/41 logs showed
        -- the settle/inventory code inside update_buttons never executed).
        if not failed then
            pcall(function()
                if not valid(self.backpack) then return end
                local ok_time, now = pcall(function() return self:input_time() end)
                now = (ok_time and type(now) == "number") and now or 0
                if layout then
                    if layout.shachi_settle_at and now >= layout.shachi_settle_at then
                        layout.shachi_settle_at = nil
                        for settle_index = 1, 4 do
                            pcall(log_icon_chain, layout, adapter, settle_index)
                        end
                        if not shachi_settle_logged then
                            shachi_settle_logged = true
                            local sources = {}
                            for settle_index = 1, 4 do
                                sources[#sources+1] = tostring(settle_index) .. "="
                                    .. tostring(layout.shachi_source
                                        and layout.shachi_source[settle_index] or "?")
                            end
                            adapter.log("ShaChi settle sources: "
                                .. table.concat(sources, ","))
                        end
                        for slot_index = 1, 4 do
                            local id = self.secondary_slots and self.secondary_slots[slot_index]
                            if id and shachi_icon_paths[id] == false then
                                shachi_icon_paths[id] = nil
                            end
                        end
                        pcall(harvest_native_buttons, adapter)
                        for slot_index = 1, 4 do
                            local id = self.secondary_slots and self.secondary_slots[slot_index]
                            if id and shachi_native_cache[id] then
                                layout.shachi_last[slot_index] = nil
                                pcall(paint_secondary_slot, layout, adapter, slot_index)
                            end
                        end
                        pcall(scan_card_inventory, adapter, layout)
                    end
                    local in_native_picker = in_picker(layout_host)
                    if in_native_picker and not layout.picker_harvested then
                        if not layout.picker_harvest_at then layout.picker_harvest_at = now + 0.6 end
                    elseif not in_native_picker then
                        layout.picker_harvested = nil
                        layout.picker_harvest_at = nil
                        layout.picker_harvest_cursor = nil
                    end
                    if layout.picker_harvest_at and not layout.picker_harvested
                        and now >= layout.picker_harvest_at then
                        local ok_done, done = pcall(harvest_picker_cards, adapter)
                        if ok_done and done then layout.picker_harvested = true end
                    end
                end
            end)
        end
        if not ok then
            failed = true
            self.log("Equipment shortcuts unavailable: " .. tostring(problem))
        end
    end
end

return M
