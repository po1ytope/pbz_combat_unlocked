-- Extend the existing weapon HUD on the game thread, with no script package.
local M = {}
local COLLAPSED, HIT_TEST_INVISIBLE, CENTER = 1, 3, 2
local SIZE = 80
local POSITIONS = {{64,6}, {122,64}, {64,122}, {6,64}}
-- Phantom Edge ring: same-size diamonds to the right of the main ring, sharing
-- its horizontal centerline (same y positions, shifted right by SEC_X_OFFSET).
local SEC_X_OFFSET = 216
local WIDTH, HEIGHT = SEC_X_OFFSET + 202 + 6, 268
-- Screen-space nudge of the whole HUD canvas (in pixels): right / down.
-- v1.3.4: Y reduced 171 -> 40 so the rings, dark-source vortex/count and the
-- kill-intent footer are fully on screen instead of clipped by the bottom edge.
-- Large Y: the rings sit low so their bottom diamonds hover just above the
-- native dark-source vortex at the bottom-right.
local HUD_SHIFT_X, HUD_SHIFT_Y = 270, 40
-- Resource footer: the stolen PureShaChi (= kill-intent) icon shows under
-- the MAIN ring's bottom diamond, on the same horizontal axis as the native
-- dark-source vortex. The icon is centred at footer-local (WIDTH/2, FLAME_Y);
-- the counter centre sits NUM_DX units right of the icon centre.
local FOOTER_Y, FOOTER_WIDTH, FOOTER_HEIGHT = 218, 120, 76
local FLAME_Y = 28
-- Native Q action hints (ShaChiAbilityAction / PureShaChiAction): hidden for
-- good. They live in an overlay frame that cannot be computed from readable
-- data (OverlaySlot has no positions; FGeometry is unusable in this build),
-- and re-parenting input-routed widgets hard-crashes. The game re-shows them
-- on state changes, so update_surge re-asserts COLLAPSED every tick.
local NUM_DX = 30
local COUNTER_X, COUNTER_Y = FOOTER_WIDTH/2 + NUM_DX, FLAME_Y
-- Geometry-anchored layout: rings, footer, dark-source count and the Q hint
-- all hang off the native vortex (spirtiShadow), measured from live Slate
-- geometry each tick, because native widget positions drift between sessions.
local GAP_DIAMOND = 14 -- sec-ring bottom diamond tip above the vortex top edge
-- v1.3.1: lift both rings a bit further off the bottom edge so the kill-intent
-- (PureShaChi) icon and the dark-source vortex/count underneath are not covered.
local RING_RAISE_Y = 120
local GAP_NUMBER = 8   -- dark-source count gap from the vortex right edge
local GAP_Q = 8        -- Q hint gap from the kill-intent icon's left edge
local RING_BOT = {x = 64 + SEC_X_OFFSET + SIZE/2, y = 122 + SIZE/2}
-- FGeometry measurement is impossible in this UE4SS build (noexport struct,
-- AbsoluteToLocal param zero-filled), so the cross-widget layout below is
-- calibrated from screenshots in canvas pixels. The struct probe in
-- update_surge collects native slot positions for an exact refactor later.
-- ENDGAME: the vortex and the dark-source count are STOLEN into our own
-- root canvas (the proven pattern behind the footer icon). spirtiShadow is
-- a retainer image and BulletNum a TextBlock — re-parenting is safe (only
-- InputActionWidget re-parenting crashes). Exact canvas coordinates, fully
-- immune to the native ShaqiWeapon frame whose actual size is unreadable
-- (its desired size flip-flopped 500x189 -> 888x699 between sessions, so
-- slot-padding math kept missing). Vortex centre = sec ring's bottom
-- diamond centre + (0, half diamond + gap + half vortex); the count rides
-- on the vortex's horizontal axis to its right.
local VORTEX_GAP = 14
local VORTEX_X = SEC_X_OFFSET + POSITIONS[3][1] + SIZE / 2
local VORTEX_Y = POSITIONS[3][2] + SIZE + VORTEX_GAP + 30
local BULLET_DX = 30  -- unified icon-to-count spacing (same as NUM_DX)
-- Switch-energy pips: two small diamonds centred under the MAIN ring (canvas
-- centre x = 104), in the gap between the ring's bottom tip and the footer.
-- Cloned from the cooldown-ring material, the only locally proven white
-- diamond renderer (texture brushes render black squares, TextBlock is
-- unsupported in this build). Charge sweeps the ring open exactly like a
-- cooldown, so both ring styles share one visual language.
local ENERGY_SIZE, ENERGY_Y = 18, 203
local ENERGY_X = {85, 105}
local WHITE = {R=1,G=1,B=1,A=1}
local FILL = 0

local function valid(object) return object and object:IsValid() end
local function same(a, b)
    return valid(a) and valid(b) and a:GetAddress() == b:GetAddress()
end
local function vector(x, y) return {X=x,Y=y} end
local function require_object(object, label)
    assert(valid(object), "Unavailable HUD object: " .. label)
    return object
end
local function center(slot)
    require_object(slot, "overlay slot")
    slot:SetHorizontalAlignment(CENTER)
    slot:SetVerticalAlignment(CENTER)
end

local function xy(v)
    if v == nil then return nil end
    local ok, x, y = pcall(function() return v.X, v.Y end)
    if ok and x ~= nil then return x, y end
    local ok2, x2, y2 = pcall(function() return v[1], v[2] end)
    if ok2 and x2 ~= nil then return x2, y2 end
    return nil
end

-- Absolute screen rect of a widget from live Slate geometry, trying every
-- accessor this UE4SS build might expose: FGeometry methods, reflected
-- fields, then the BP-callable USlateBlueprintLibrary::AbsoluteToLocal.
-- Returns abs_x, abs_y, abs_w, abs_h, scale, strategy, or nil.
local slate_lib = nil
local function get_slate_lib()
    if slate_lib ~= nil then return slate_lib or nil end
    local ok, lib = pcall(StaticFindObject, "/Script/UMG.Default__SlateBlueprintLibrary")
    if ok and valid(lib) then slate_lib = lib else slate_lib = false end
    return slate_lib or nil
end

local function lib_abs(geom, lx, ly)
    local lib = get_slate_lib()
    if not lib then return nil end
    local ok, v = pcall(function()
        return lib:AbsoluteToLocal(geom, {X=lx, Y=ly})
    end)
    if not ok or not v then return nil end
    return xy(v)
end

-- Same call but passing the widget's CachedGeometry property view instead of
-- the GetCachedGeometry() return value. Function-return struct userdata gets
-- silently zero-filled when marshalled into an FGeometry param (probe
-- returned NaN), while a live property view should copy real memory.
local function lib_abs_prop(widget, lx, ly)
    local lib = get_slate_lib()
    if not lib then return nil end
    local ok, v = pcall(function()
        return lib:AbsoluteToLocal(widget.CachedGeometry, {X=lx, Y=ly})
    end)
    if not ok or not v then return nil end
    return xy(v)
end

local function measure(widget, local_w, local_h)
    if not valid(widget) then return nil end
    local okg, geom = pcall(function() return widget:GetCachedGeometry() end)
    if not okg or not geom then return nil end
    -- Position + scale first: independent of local size, so a widget with an
    -- unreadable DesiredSize still yields a usable position.
    local ax, ay, sclx, scly, how
    local ok1, x1, y1, s1 = pcall(function()
        local p = geom:GetAbsolutePosition()
        return p.X, p.Y, geom:GetScale()
    end)
    if ok1 and x1 and s1 and s1 > 0 then
        ax, ay, sclx, scly, how = x1, y1, s1, s1, "A"
    else
        local p0x, p0y = lib_abs(geom, 0, 0)
        local p1x = lib_abs(geom, 1, 0)
        if p0x and p1x and (p1x - p0x) > 0 then
            ax, ay, sclx, scly, how = p0x, p0y, p1x - p0x, p1x - p0x, "C"
        else
            local q0x, q0y = lib_abs_prop(widget, 0, 0)
            local q1x = lib_abs_prop(widget, 1, 0)
            if q0x and q1x and (q1x - q0x) > 0 then
                ax, ay, sclx, scly, how = q0x, q0y, q1x - q0x, q1x - q0x, "D"
            else
                local ok2, ox, oy, sx, sy = pcall(function()
                    local acc = geom.AccumulatedRenderTransform
                    local o1, o2 = xy(acc.Offset)
                    local c1, c2 = xy(acc.Scale)
                    return o1, o2, c1, c2
                end)
                if ok2 and ox and sx and sx > 0 then
                    ax, ay, sclx, scly, how = ox, oy, sx, sy, "B"
                else
                    return nil
                end
            end
        end
    end
    -- Local size: explicit, then desired, then the canvas slot's Size; a
    -- zero size still carries valid position+scale.
    local lw, lh = local_w, local_h
    if not lw then
        local okd, dw, dh = pcall(function()
            local d = widget:GetDesiredSize()
            return d.X, d.Y
        end)
        if okd and dw and dw > 0 and dh and dh > 0 then
            lw, lh = dw, dh
        else
            local oks, sw, sh = pcall(function()
                local sz = widget.Slot.Size
                return sz.X, sz.Y
            end)
            if oks and sw and sw > 0 and sh and sh > 0 then
                lw, lh = sw, sh
            else
                lw, lh = 0, 0
            end
        end
    end
    return ax, ay, lw*sclx, lh*scly, sclx, how
end
local function overlay_slot(widget)
    local slot = widget.Slot
    local pad = slot.Padding
    return {
        widget=widget,parent=widget:GetParent(), horizontal=slot.HorizontalAlignment,vertical=slot.VerticalAlignment,
        padding={Left=pad.Left,Top=pad.Top,Right=pad.Right,Bottom=pad.Bottom}
    }
end
local function attach_overlay(parent, saved)
    saved.widget:RemoveFromParent()
    local slot = require_object(parent:AddChildToOverlay(saved.widget), "switch effect slot")
    slot:SetPadding(saved.padding)
    slot:SetHorizontalAlignment(saved.horizontal)
    slot:SetVerticalAlignment(saved.vertical)
end

local function create(classes, kind, tree)
    return require_object(StaticConstructObject(classes[kind], tree), kind)
end

local function clone(source, tree, classes, original, cell)
    local copy
    if source:IsA(classes.Image) then
        copy = create(classes, "Image", tree)
        copy:SetBrush(source.Brush)
        copy:SetColorAndOpacity(WHITE)
        copy:SetBrushTintColor({SpecifiedColor=WHITE,ColorUseRule=0})
        if same(source, original) then cell.icon = copy
        else cell.frames[#cell.frames+1] = copy end
    elseif source:IsA(classes.Overlay) then
        copy = create(classes, "Overlay", tree)
        for index = 0, source:GetChildrenCount()-1 do
            local child = source:GetChildAt(index)
            local image = clone(child, tree, classes, original, cell)
            if image then
                local slot = require_object(copy:AddChildToOverlay(image), "cloned overlay slot")
                slot:SetPadding(child.Slot.Padding)
                slot:SetHorizontalAlignment(child.Slot.HorizontalAlignment)
                slot:SetVerticalAlignment(child.Slot.VerticalAlignment)
            end
        end
    elseif source:IsA(classes.SizeBox) then
        copy = create(classes, "SizeBox", tree)
        local child = source:GetContent()
        local content = valid(child) and clone(child, tree, classes, original, cell)
        if content then copy:SetContent(content) end
        if source.bOverride_WidthOverride then copy:SetWidthOverride(source.WidthOverride) end
        if source.bOverride_HeightOverride then copy:SetHeightOverride(source.HeightOverride) end
    else
        return
    end
    copy:SetRenderTransform(source.RenderTransform)
    copy:SetRenderTransformPivot(source.RenderTransformPivot)
    copy:SetVisibility(HIT_TEST_INVISIBLE)
    return copy
end

-- v1.3.40: cache the resolved icon textures. The find-table lookup plus
-- StaticFindObject/LoadAsset ran on every repaint; the same weapon icon is
-- reused for the whole session, so cache it (validated on every use, because
-- a texture loaded here can be garbage-collected once nothing pins it).
local icon_cache = {}
local function load_icon(backpack, id, main)
    local key = id .. (main ~= false and "|main" or "|secondary")
    local cached = icon_cache[key]
    if cached then
        if valid(cached) then return cached end
        icon_cache[key] = nil
    end
    local soft = backpack:GetWeaponIconFindTable(FName(id), main ~= false)
    local path = soft and soft:GetObjectID():GetAssetPathName():ToString()
    assert(path and path:sub(1,1) == "/", "Missing weapon icon path for " .. id)
    local texture = StaticFindObject(path)
    if not valid(texture) then texture = LoadAsset(path) end
    texture = require_object(texture, "weapon texture for " .. id)
    icon_cache[key] = texture
    return texture
end

local function shield_native(hud, classes, tree, parent)
    local layer = create(classes,"Overlay",tree)
    layer:SetRenderOpacity(0)
    layer:SetVisibility(HIT_TEST_INVISIBLE)
    hud.hidden = layer
    local widget = hud.host.cd2
    if valid(widget) and hud.cooldown and same(widget:GetParent(),parent) then
        local saved = overlay_slot(widget)
        hud.shielded[#hud.shielded+1] = saved
        attach_overlay(layer,saved)
    end
    center(parent:AddChildToOverlay(layer))
end

local function make_effect(hud, classes, tree, canvas)
    local host = hud.host
    if not valid(host.NS_UI_WeaponSwitch_Finish_BG) and not valid(host.NS_UI_WeaponSwitch_Finish_FG) then return end
    local panel = create(classes,"Overlay",tree)
    local box = create(classes,"SizeBox",tree)
    local bounds = require_object(canvas:AddChildToCanvas(box),"effect position")
    bounds:SetAlignment(vector(0.5,0.5))
    hud.effect = {box=box,bounds=bounds,panel=panel}
    box:SetWidthOverride(120)
    box:SetHeightOverride(120)
    box:SetVisibility(COLLAPSED)
    box:SetClipping(0)
    box:SetContent(panel)
    for _, name in ipairs({"NS_UI_WeaponSwitch_Finish_BG","NS_UI_WeaponSwitch_Finish_FG"}) do
        local widget = host[name]
        if valid(widget) then
            hud.shielded[#hud.shielded+1] = overlay_slot(widget)
            widget:RemoveFromParent()
            local slot = require_object(panel:AddChildToOverlay(widget),"native switch effect")
            slot:SetHorizontalAlignment(FILL)
            slot:SetVerticalAlignment(FILL)
        end
    end
end

-- v1.3.9: place the native switch-finish flash on the diamond that is being
-- switched to: the main-weapon ring uses hud.effect, the Phantom-Edge ring uses
-- the second (secondary) effect box that make_surge fills.
local function place_cell_effect(hud, effect, cell, offset_x)
    if not effect or not valid(effect.box) or not valid(effect.bounds) then return end
    local frame = cell.frames and cell.frames[1]
    local x, y = cell.x + (offset_x or 0) + (hud.gx or 0) + SIZE / 2,
        cell.y + (hud.gy or 0) + SIZE / 2
    local sx, sy = SIZE, SIZE
    if valid(frame) then
        local size = frame:GetDesiredSize()
        local transform = frame.RenderTransform
        if size.X > 0 and size.Y > 0 then
            local fit = SIZE / math.max(size.X, size.Y)
            sx, sy = size.X * fit, size.Y * fit
            x, y = x + transform.Translation.X * fit, y + transform.Translation.Y * fit
        end
        sx, sy = sx * math.abs(transform.Scale.X), sy * math.abs(transform.Scale.Y)
    end
    effect.bounds:SetPosition(vector(x, y))
    effect.bounds:SetSize(vector(sx, sy))
    effect.box:SetVisibility(HIT_TEST_INVISIBLE)
end

local function place_effect(hud, id)
    if not id or id == "" then return end
    local main_effect = hud.effect
    if main_effect and main_effect.id == id then return end
    if hud.sec_effect and hud.sec_effect.id == id then return end
    for _, cell in ipairs(hud.cells or {}) do
        if cell.id == id then
            if hud.sec_effect and valid(hud.sec_effect.box) then
                hud.sec_effect.box:SetVisibility(COLLAPSED)
            end
            if main_effect then
                place_cell_effect(hud, main_effect, cell, 0)
                main_effect.id = id
            end
            return
        end
    end
    if hud.sec_cells then
        for _, cell in ipairs(hud.sec_cells or {}) do
            if cell.id == id then
                local target = hud.sec_effect
                local children = 0
                if target and valid(target.panel) then
                    local ok_count, count = pcall(target.panel.GetChildrenCount, target.panel)
                    children = ok_count and count or 0
                end
                if (not target) or children == 0 then
                    -- The native Phantom-Edge effect widgets went missing: use
                    -- the main-weapon effect box on the target diamond instead.
                    target = main_effect
                    if not hud.sec_effect_fallback_logged then
                        hud.sec_effect_fallback_logged = true
                        hud.log_secondary_fallback = true
                    end
                else
                    if main_effect and valid(main_effect.box) then
                        main_effect.box:SetVisibility(COLLAPSED)
                    end
                end
                if target then
                    place_cell_effect(hud, target, cell, SEC_X_OFFSET)
                    target.id = id
                end
                return
            end
        end
    end
end

local function make_cooldowns(hud, classes, tree)
    local source = hud.host.cd2
    if not valid(source) then return end
    local dynamic = source:GetDynamicMaterial()
    if not valid(dynamic) or not valid(dynamic.Parent) then return end
    for _, cell in ipairs(hud.cells) do
        local ring = create(classes,"Image",tree)
        ring:SetBrush(source.Brush)
        ring:SetBrushFromMaterial(dynamic.Parent)
        ring:SetColorAndOpacity(WHITE)
        ring:SetBrushTintColor({SpecifiedColor=WHITE,ColorUseRule=0})
        local meter = require_object(ring:GetDynamicMaterial(), "weapon cooldown material")
        local box = create(classes,"SizeBox",tree)
        box:SetWidthOverride(40)
        box:SetHeightOverride(40)
        box:SetContent(ring)
        box:SetVisibility(COLLAPSED)
        center(cell.content:AddChildToOverlay(box))
        cell.cooldown, cell.meter = box, meter
    end
    hud.cooldown = true
end

-- Two switch-energy pips under the main ring, cloned from the cooldown-ring
-- material so they render as small white diamonds.
local function make_energy_pips(hud, classes, tree, canvas)
    if hud.energy_pips then return end
    local source = hud.host.cd2
    if not valid(source) then return end
    local dynamic = source:GetDynamicMaterial()
    if not valid(dynamic) or not valid(dynamic.Parent) then return end
    hud.energy_pips = {}
    for index, x in ipairs(ENERGY_X) do
        local pip = create(classes, "Image", tree)
        pip:SetBrush(source.Brush)
        pip:SetBrushFromMaterial(dynamic.Parent)
        pip:SetColorAndOpacity(WHITE)
        pip:SetBrushTintColor({SpecifiedColor=WHITE, ColorUseRule=0})
        pip:SetVisibility(HIT_TEST_INVISIBLE)
        local position = require_object(canvas:AddChildToCanvas(pip), "energy pip position")
        position:SetPosition(vector(x, ENERGY_Y))
        position:SetSize(vector(ENERGY_SIZE, ENERGY_SIZE))
        local meter = require_object(pip:GetDynamicMaterial(), "energy pip material")
        meter:SetScalarParameterValue(FName("CD_Ratio"), 1)
        pip:SetRenderOpacity(0.9)
        hud.energy_pips[index] = {image=pip, meter=meter}
    end
end

-- v1.3.19: Phantom-Edge-only switch flash. Uses the same white diamond
-- material as the HUD diamonds and is placed exactly on the target diamond.
-- The main-weapon switch effect path is NOT touched.
local function make_switch_flash(hud, classes, tree, canvas)
    -- Use the cloned weapon-diamond frame sprite (same brush as the native
    -- diamond), NOT the cooldown-ring material (that rendered as a big red
    -- circle with a white arc).
    local sample = hud.cells and hud.cells[1] and hud.cells[1].frames
        and hud.cells[1].frames[1] or nil
    if not valid(sample) then return end
    local image = create(classes, "Image", tree)
    local ok_brush = pcall(function() image:SetBrush(sample.Brush) end)
    if not ok_brush then return end
    image:SetColorAndOpacity(WHITE)
    image:SetBrushTintColor({SpecifiedColor=WHITE, ColorUseRule=0})
    image:SetVisibility(COLLAPSED)
    local position = require_object(canvas:AddChildToCanvas(image), "switch flash position")
    position:SetAlignment(vector(0, 0))
    position:SetAutoSize(false)
    position:SetSize(vector(SIZE, SIZE))
    hud.switch_flash = {image=image, position=position}
end

local function release_surge(hud)
    local surge = hud.surge
    if not surge then return end
    hud.surge = nil
    for _, saved in ipairs(surge.originals) do
        if valid(saved.widget) and valid(saved.parent) then pcall(attach_overlay,saved.parent,saved) end
        if saved.translation and valid(saved.widget) then
            pcall(function() saved.widget:SetRenderTranslation(saved.translation) end)
        end
        if saved.visibility and valid(saved.widget) then
            pcall(function() saved.widget:SetVisibility(saved.visibility) end)
        end
        if saved.slot and valid(saved.slot) then
            if saved.pad then pcall(function() saved.slot:SetPadding(saved.pad) end) end
            if saved.h then pcall(function() saved.slot:SetHorizontalAlignment(saved.h) end) end
            if saved.v then pcall(function() saved.slot:SetVerticalAlignment(saved.v) end) end
        end
    end
    if valid(surge.footer) then pcall(function() surge.footer:RemoveFromParent() end) end
    for _, cell in ipairs(hud.cells) do
        if valid(cell.surge_box) then pcall(function() cell.surge_box:RemoveFromParent() end) end
        cell.surge_box,cell.surge_fill,cell.surge_material = nil,nil,nil
    end
end

local function make_surge(hud, classes, tree, canvas)
    local host = hud.host
    local image, counter = host.PureShachiImage,host.PureShachiNum
    if not valid(image) or not valid(counter) then return end
    local source = image:GetDynamicMaterial()
    if not valid(source) then return end
    local factory = create(classes,"Image",tree)
    local reserve
    if valid(source.Parent) then
        factory:SetBrushFromMaterial(source.Parent)
        reserve = factory:GetDynamicMaterial()
        if valid(reserve) then
            reserve:CopyInterpParameters(source)
            reserve:SetScalarParameterValue(FName("Ratio"),0.999)
        end
    end
    local footer = create(classes,"CanvasPanel",tree)
    hud.surge = {image=image,source=source,reserve=reserve,footer=footer,originals={}}
    local originals = hud.surge.originals
    local scale = image.RenderTransform.Scale
    local native_scale = math.max(math.abs(scale.X),math.abs(scale.Y),0.01)
    local size = host.MainWeaponOverlay:GetDesiredSize()
    for _, cell in ipairs(hud.cells) do
        local fill = create(classes,"Image",tree)
        local box = create(classes,"SizeBox",tree)
        cell.surge_box,cell.surge_fill = box,fill
        fill:SetBrush(image.Brush)
        fill:SetRenderScale(vector(native_scale,native_scale))
        fill:SetRenderTransformPivot(vector(0.5,0.5))
        fill:SetVisibility(COLLAPSED)
        box:SetWidthOverride(size.X > 0 and size.X or 120)
        box:SetHeightOverride(size.Y > 0 and size.Y or 120)
        box:SetContent(fill)
        box:SetRenderTransformPivot(vector(0.5,0.5))
        box:SetRenderScale(vector(0.88/native_scale,0.88/native_scale))
        box:SetVisibility(HIT_TEST_INVISIBLE)
        center(cell.content:AddChildToOverlay(box))
        local artwork = cell.icon
        while valid(artwork:GetParent()) and not same(artwork:GetParent(),cell.content) do
            artwork = artwork:GetParent()
        end
        if same(artwork:GetParent(),cell.content) then attach_overlay(cell.content,overlay_slot(artwork)) end
        if valid(cell.cooldown) then attach_overlay(cell.content,overlay_slot(cell.cooldown)) end
    end
    local position = require_object(canvas:AddChildToCanvas(footer),"Surge footer")
    -- Static fallback: icon centred under the MAIN ring's bottom diamond
    -- (POSITIONS[3] top-left + half diamond = canvas x of the diamond centre),
    -- on the estimated vortex horizontal axis. update_surge refines this.
    position:SetPosition(vector(POSITIONS[3][1]+SIZE/2-FOOTER_WIDTH/2,FOOTER_Y))
    position:SetSize(vector(FOOTER_WIDTH,FOOTER_HEIGHT))
    hud.surge.footer_position = position
    footer:SetVisibility(HIT_TEST_INVISIBLE)
    footer:SetClipping(1) -- Keep the animated particles clear of the weapon diamonds.
    local hidden = create(classes,"Overlay",tree)
    hidden:SetVisibility(HIT_TEST_INVISIBLE)
    local hidden_slot = require_object(footer:AddChildToCanvas(hidden),"hidden Surge material")
    -- Show the stolen native swirl image here (the kill-intent icon under
    -- the main ring) instead of hiding it at opacity 0.
    hidden_slot:SetPosition(vector(FOOTER_WIDTH/2,FLAME_Y))
    hidden_slot:SetAlignment(vector(0.5,0.5))
    hidden_slot:SetAutoSize(false)
    hidden_slot:SetSize(vector(FOOTER_WIDTH,FOOTER_HEIGHT))
    hidden:AddChildToOverlay(factory)
    -- v1.3.34: factory only exists to own the reserve material instance; it was
    -- still rendering the same kill-intent material a second time on top of the
    -- real icon (the no-parameter pass looks like a faint translucent purple
    -- blob). Keep it alive but out of the render tree.
    factory:SetVisibility(COLLAPSED)
    local saved_image = overlay_slot(image)
    saved_image.show = true
    local ok_saved_opacity, saved_opacity = pcall(function() return image:GetRenderOpacity() end)
    saved_image.opacity = (ok_saved_opacity and type(saved_opacity) == "number") and saved_opacity or 1
    originals[#originals+1] = saved_image
    attach_overlay(hidden,saved_image)
    -- The icon was previously invisible twice over: inherited native slot
    -- alignment/padding plus the native drift render translation threw it
    -- outside the clipped footer, and desired-size is 0x0 so CENTER
    -- alignment renders nothing. Fill the hidden overlay bounds explicitly
    -- and zero the drift translation (original saved for restore).
    local img_slot = image.Slot
    if valid(img_slot) then
        img_slot:SetHorizontalAlignment(3) -- HAlign_Fill
        img_slot:SetVerticalAlignment(3)   -- VAlign_Fill
        img_slot:SetPadding({Left=0,Top=0,Right=0,Bottom=0})
    end
    local image_translation = image.RenderTransform.Translation
    originals[#originals+1] = {widget=image,translation=vector(image_translation.X,image_translation.Y),show=true}
    image:SetRenderTranslation(vector(0,0))
    -- The native kill-intent icon can carry a render rotation / off-centre
    -- pivot from its native HUD slot; centred Fill inside the footer must
    -- render the icon upright and centred on the count axis.
    pcall(function()
        image:SetRenderTransformAngle(0)
        image:SetRenderTransformPivot(vector(0.5,0.5))
    end)
    image:SetVisibility(HIT_TEST_INVISIBLE)

    -- Collapse the native Q action widgets; originals keep visibility for
    -- restore, and update_surge re-asserts COLLAPSED every tick because the
    -- game re-shows them on state changes.
    for _, name in ipairs({"ShaChiAbilityAction","PureShaChiAction"}) do
        local w = host[name]
        if valid(w) then
            local okv, vis = pcall(function() return w:GetVisibility() end)
            originals[#originals+1] = {widget=w,visibility=okv and vis or 0}
            w:SetVisibility(COLLAPSED)
            -- The game re-shows these every frame in some states (vis=4),
            -- beating our 0.12s re-assert; zero render opacity as well —
            -- the game never resets opacity, so the widget stays invisible
            -- even while flagged visible.
            pcall(function() w:SetRenderOpacity(0) end)
        end
    end

    local function place(widget, x, y)
        local saved = overlay_slot(widget)
        saved.show = true -- stolen HUD piece: must stay visible
        originals[#originals+1] = saved
        widget:RemoveFromParent()
        local slot = require_object(footer:AddChildToCanvas(widget),"Surge indicator")
        slot:SetPosition(vector(x,y))
        slot:SetAlignment(vector(0.5,0.5))
        slot:SetAutoSize(true)
        return saved
    end
    -- Steal the dark-source vortex and its count into our own root canvas:
    -- exact canvas coordinates, no native-frame math. The footer clips to
    -- its own 120px rect, so these go into the HUD root canvas instead.
    local function place_canvas(widget, label, x, y)
        local saved = overlay_slot(widget)
        saved.show = true -- stolen HUD piece: must stay visible
        originals[#originals+1] = saved
        widget:RemoveFromParent()
        local slot = require_object(canvas:AddChildToCanvas(widget),label)
        slot:SetPosition(vector(x,y))
        slot:SetAlignment(vector(0.5,0.5))
        slot:SetAutoSize(true)
        -- Zero the native drift translation (original saved for restore);
        -- update_surge re-pins it every tick.
        local ok, tr = pcall(function() return widget.RenderTransform.Translation end)
        if ok and tr then
            originals[#originals+1] = {widget=widget,translation=vector(tr.X,tr.Y),show=true}
        end
        widget:SetRenderTranslation(vector(0,0))
        return saved
    end
    -- The dark-source consumption VFX can be a separate Niagara/NS_UI widget in
    -- the same native overlay as the vortex. It used to stay at the native spot
    -- while the vortex icon moved, so the animation no longer sat on the icon.
    -- Move those effect siblings together with the vortex (restored in release).
    if valid(host.spirtiShadow) then
        local source_parent = host.spirtiShadow:GetParent()
        if valid(source_parent) then
            local moved = {}
            pcall(function()
                local count = source_parent:GetChildrenCount()
                for i = 0, count - 1 do
                    local sibling = source_parent:GetChildAt(i)
                    if valid(sibling) and not same(sibling, host.spirtiShadow)
                        and not same(sibling, host.BulletNum) then
                        local okn, nm = pcall(function() return sibling:GetFName():ToString() end)
                        local okc, cls = pcall(function() return sibling:GetClass():GetFName():ToString() end)
                        if okn then
                            local niagara = okc and cls and cls:find("Niagara", 1, true) ~= nil
                            local effect = nm:find("NS_UI", 1, true) ~= nil
                            local excluded = nm:find("PureShaChi", 1, true) or nm:find("PureShachi", 1, true)
                                or nm:find("ShaChiWeapon_CD", 1, true) or nm:find("Overlay_ShaChi", 1, true)
                            local switch_effect = nm:find("NS_UI_WeaponSwitch_Finish", 1, true) ~= nil
                            if not excluded and switch_effect then
                                -- Phantom-Edge switch-finish flash: keep it out of
                                -- the dark-source vortex (it belongs on the target
                                -- Phantom Edge diamond, see place_effect).
                                if not hud.sec_effect then
                                    local panel = create(classes, "Overlay", tree)
                                    local box = create(classes, "SizeBox", tree)
                                    local bounds = require_object(canvas:AddChildToCanvas(box),
                                        "secondary effect position")
                                    bounds:SetAlignment(vector(0.5, 0.5))
                                    box:SetWidthOverride(120)
                                    box:SetHeightOverride(120)
                                    box:SetVisibility(COLLAPSED)
                                    box:SetClipping(0)
                                    box:SetContent(panel)
                                    hud.sec_effect = {box=box, bounds=bounds, panel=panel}
                                end
                                local saved = overlay_slot(sibling)
                                originals[#originals + 1] = saved
                                sibling:RemoveFromParent()
                                local slot = require_object(
                                    hud.sec_effect.panel:AddChildToOverlay(sibling),
                                    "secondary switch effect")
                                slot:SetHorizontalAlignment(FILL)
                                slot:SetVerticalAlignment(FILL)
                                moved[#moved + 1] = nm .. " (secondary effect)"
                            elseif not excluded and (niagara or effect) then
                                local saved = overlay_slot(sibling)
                                originals[#originals + 1] = saved
                                sibling:RemoveFromParent()
                                local slot = canvas:AddChildToCanvas(sibling)
                                slot:SetPosition(vector(VORTEX_X, VORTEX_Y))
                                slot:SetAlignment(vector(0.5, 0.5))
                                slot:SetAutoSize(false)
                                slot:SetSize(vector(240, 240))
                                -- v1.3.13: zero the native drift translation,
                                -- otherwise the consumption VFX plays offset
                                -- from the vortex icon.
                                local ok_tr, tr = pcall(function() return sibling.RenderTransform.Translation end)
                                if ok_tr and tr then
                                    originals[#originals + 1] = {widget=sibling,
                                        translation=vector(tr.X, tr.Y),show=true}
                                end
                                pcall(function() sibling:SetRenderTranslation(vector(0, 0)) end)
                                moved[#moved + 1] = nm
                            else
                                hud.dark_effect_candidates = hud.dark_effect_candidates or {}
                                local label = tostring(nm) .. "[" .. tostring(cls) .. "]"
                                if not hud.dark_effect_candidates[label] then
                                    hud.dark_effect_candidates[label] = true
                                end
                            end
                        end
                    end
                end
            end)
            hud.surge.moved_effects = moved
        end
        place_canvas(host.spirtiShadow,"Surge vortex",VORTEX_X,VORTEX_Y)
    end
    if valid(host.BulletNum) then
        place_canvas(host.BulletNum,"Surge count",VORTEX_X+BULLET_DX,VORTEX_Y)
    end
    for _, name in ipairs({"NS_UI_PureShaChi_Bullet_001","NS_UI_PureShaChi_Bullet_002",
        "NS_UI_PureShaChi_Full_002","NS_UI_PureShaChi_Full_001"}) do
        local effect = host[name]
        if valid(effect) then
            local baseline = name == "NS_UI_PureShaChi_Full_001" and 0 or 64
            place(effect,FOOTER_WIDTH/2,FLAME_Y-baseline)
        end
    end
    -- v1.3.34: the kill-intent count. The game writes the native TextBlock's
    -- render transform every frame (translation drift plus a rotation on state
    -- changes), which used to leave the digit rotated and detached from the
    -- icon inside our footer. Re-pin it in update_surge, and mirror its live
    -- text/font into a plain TextBlock we fully own so the glyphs always stay
    -- upright and next to the icon.
    local translation = counter.RenderTransform.Translation
    local counter_saved = place(counter,COUNTER_X-translation.X,COUNTER_Y-translation.Y)
    hud.surge.counter = counter
    if counter_saved then
        counter_saved.show = true
        local ok_counter_opacity, counter_opacity = pcall(function() return counter:GetRenderOpacity() end)
        counter_saved.opacity = (ok_counter_opacity and type(counter_opacity) == "number") and counter_opacity or 1
    end
    pcall(function()
        local mirror = create(classes,"TextBlock",tree)
        local ok_text, text = pcall(function() return counter:GetText() end)
        assert(ok_text and text, "kill-intent count text unreadable")
        local ok_font_read, font = pcall(function() return counter.Font end)
        if ok_font_read and font then
            local ok_font = pcall(function() mirror:SetFont(font) end)
            if not ok_font then
                pcall(function()
                    mirror:SetFont({FontObject=font.FontObject,Size=font.Size,
                        TypefaceFontName=font.TypefaceFontName})
                end)
            end
        end
        mirror:SetText(text)
        pcall(function() mirror:SetColorAndOpacity({SpecifiedColor=WHITE,ColorUseRule=0}) end)
        local slot = require_object(footer:AddChildToCanvas(mirror),"Kill-intent count")
        slot:SetPosition(vector(COUNTER_X,COUNTER_Y))
        slot:SetAlignment(vector(0.5,0.5))
        slot:SetAutoSize(true)
        hud.surge.counter_label = mirror
        -- Native counter is no longer displayed; the mirror carries its text.
        if counter_saved then counter_saved.show = nil end
        counter:SetVisibility(COLLAPSED)
        counter:SetRenderOpacity(0)
    end)
    local glyph = host.PureShaChiAction
    if valid(glyph) then
        -- CANNOT steal this into the footer: it is an InputActionWidget and
        -- RemoveFromParent on input-routed widgets hard-crashes the game
        -- (confirmed 2026-11-08). Keep it at the native corner with a render
        -- translation shift only.
        local native = glyph.RenderTransform.Translation
        originals[#originals+1] = {widget=glyph,translation=vector(native.X,native.Y)}
        glyph:SetRenderTranslation(vector(native.X-42,native.Y))
    end
    -- The dark-source count (BulletNum, the "5/6") and the Q hint
    -- (ShaChiAbilityAction) are anchored every tick from live geometry in
    -- update_surge. Render translation only — never re-parent an
    -- input-routed widget (confirmed hard crash 2026-11-08).
    local bullet_num = host.BulletNum
    if valid(bullet_num) then
        local native = bullet_num.RenderTransform.Translation
        originals[#originals+1] = {widget=bullet_num,translation=vector(native.X,native.Y),show=true}
        hud.surge.bullet, hud.surge.shadow = bullet_num, host.spirtiShadow
    end
end

local function update_surge(hud, adapter)
    local surge = hud.surge
    if not surge then return end
    -- Geometry-anchored layout. Everything hangs off the native dark-source
    -- vortex (spirtiShadow), whose absolute position drifts between sessions:
    --   1) both ring groups shift so the SECONDARY ring's bottom diamond sits
    --      directly above the vortex with a small gap;
    --   2) the kill-intent footer's icon centred below the MAIN ring's bottom
    --      diamond, on the vortex horizontal axis (counter to its right);
    --   3) the Q hint's right edge GAP_Q left of the icon, same axis;
    --   4) BulletNum ("5/6") hugging the vortex's right edge, vertically
    --      centred.
    -- Render translation / slot positions only; never re-parent an
    -- input-routed widget. Corrections converge in ~2 frames because the
    -- cached geometry lags one frame behind.
    local host = hud.host
    local shadow = valid(host.spirtiShadow) and host.spirtiShadow or surge.shadow
    if valid(shadow) then surge.shadow = shadow end
    local bullet = valid(host.BulletNum) and host.BulletNum or surge.bullet
    if valid(bullet) then surge.bullet = bullet end
    local vx, vy, vw, vh, vhow = measure(surge.shadow)
    local cx, cy, cw, ch, cs, chow = measure(hud.canvas, WIDTH, HEIGHT)
    -- The native action widgets are replaced by our own keycap; the game
    -- re-shows them on state changes, so keep them collapsed every tick.
    -- A re-show is logged once per widget so the log proves the loop runs.
    for _, name in ipairs({"ShaChiAbilityAction","PureShaChiAction"}) do
        local w = host[name]
        if valid(w) then
            local okv, v = pcall(function() return w:GetVisibility() end)
            if okv and v ~= COLLAPSED then
                surge.reshow_seen = surge.reshow_seen or {}
                if not surge.reshow_seen[name] then
                    surge.reshow_seen[name] = true
                    adapter.log("[Q] "..name.." re-showed by the game (vis="
                        ..tostring(v).."), re-collapsing")
                end
            end
            pcall(function() w:SetVisibility(COLLAPSED) end)
            pcall(function() w:SetRenderOpacity(0) end)
        end
    end
    -- Re-pin the stolen vortex/count every tick: zero their render
    -- translations so the native drift code can never nudge them off the
    -- exact canvas spots assigned in make_surge.
    pcall(function()
        if valid(surge.shadow) then surge.shadow:SetRenderTranslation(vector(0,0)) end
        if valid(surge.bullet) then surge.bullet:SetRenderTranslation(vector(0,0)) end
    end)
    if vx and cx then
        local s = (cs and cs > 0) and cs or (cw / WIDTH)
        local v_cx = (vx + vw/2 - cx) / s   -- vortex centre/top in canvas coords
        local v_cy = (vy + vh/2 - cy) / s
        local v_top = (vy - cy) / s
        -- 1) Shift both ring groups.
        local gx = v_cx - RING_BOT.x
        local gy = (v_top - GAP_DIAMOND - SIZE/2) - RING_BOT.y - RING_RAISE_Y
        if math.abs((hud.gx or 0) - gx) > 0.5 or math.abs((hud.gy or 0) - gy) > 0.5 then
            hud.gx, hud.gy = gx, gy
            for _, cell in ipairs(hud.cells) do
                cell.position:SetPosition(vector(cell.x+gx, cell.y+gy))
            end
            for _, cell in ipairs(hud.sec_cells or {}) do
                cell.position:SetPosition(vector(cell.x+SEC_X_OFFSET+gx, cell.y+gy))
            end
        end
        -- 2) Kill-intent footer on the vortex axis, below the main diamond.
        local icon_cx, icon_cy = v_cx - SEC_X_OFFSET, v_cy
        if valid(surge.footer_position) then
            local fx, fy = icon_cx - FOOTER_WIDTH/2, icon_cy - FLAME_Y
            if math.abs((surge.last_fx or 0) - fx) > 0.5 or math.abs((surge.last_fy or 0) - fy) > 0.5 then
                surge.last_fx, surge.last_fy = fx, fy
                surge.footer_position:SetPosition(vector(fx,fy))
            end
        end
        -- 3) Dark-source count hugging the vortex's right edge.
        if valid(surge.bullet) then
            local bx, by, bw, bh, bs = measure(surge.bullet)
            if bx and bw then
                local tx, ty = vx + vw + GAP_NUMBER, vy + vh/2 - bh/2
                local dx, dy = (tx - bx)/bs, (ty - by)/bs
                if math.abs(dx) > 0.5 or math.abs(dy) > 0.5 then
                    local tr = surge.bullet.RenderTransform.Translation
                    surge.bullet:SetRenderTranslation(vector(tr.X+dx, tr.Y+dy))
                    surge.anchor_moves = (surge.anchor_moves or 0) + 1
                    if surge.anchor_moves <= 3 then
                        adapter.log(string.format(
                            "BulletNum anchor #%d: vortex(%.0f,%.0f %+.0fx%+.0f) -> t(%.1f,%.1f)",
                            surge.anchor_moves,vx,vy,vw,vh,tr.X+dx,tr.Y+dy))
                    end
                end
            end
        end
    end
    -- v1.3.34: kill-intent count. The native counter is driven by the game's
    -- own HUD animation, so it cannot be trusted with transform/visibility;
    -- the mirrored TextBlock carries the live text at a fixed upright spot.
    if valid(surge.counter) then
        if valid(surge.counter_label) then
            local ok_text, text = pcall(function() return surge.counter:GetText() end)
            if ok_text and text then
                pcall(function() surge.counter_label:SetText(text) end)
            end
            pcall(function()
                surge.counter:SetVisibility(COLLAPSED)
                surge.counter:SetRenderOpacity(0)
            end)
        else
            -- Native fallback: keep the stolen TextBlock pinned right of the
            -- icon and force its render angle upright every tick.
            pcall(function() surge.counter:SetRenderTransformAngle(0) end)
            local fx, fy, fw, fh, fs = measure(surge.footer)
            local bx, by, bw, bh, bs = measure(surge.counter)
            if fx and fs and fs > 0 and bx and bs and bs > 0
                and bw and bw > 0 and bh and bh > 0 then
                local dx = (fx + COUNTER_X*fs - (bx + bw/2)) / bs
                local dy = (fy + COUNTER_Y*fs - (by + bh/2)) / bs
                if math.abs(dx) > 0.5 or math.abs(dy) > 0.5 then
                    local tr = surge.counter.RenderTransform.Translation
                    surge.counter:SetRenderTranslation(vector(tr.X+dx,tr.Y+dy))
                    surge.counter_moves = (surge.counter_moves or 0) + 1
                    if surge.counter_moves <= 2 then
                        adapter.log(string.format(
                            "PureShachiNum re-pin #%d: t(%.1f,%.1f) dx=%.1f dy=%.1f",
                            surge.counter_moves,tr.X,tr.Y,dx,dy))
                    end
                end
            end
        end
        if not surge.counter_logged then
            surge.counter_logged = true
            adapter.log("Kill-intent count: "
                ..(valid(surge.counter_label) and "upright mirror TextBlock" or "native TextBlock re-pinned"))
        end
    end
    if surge.moved_effects and not surge.effects_logged then
        surge.effects_logged = true
        adapter.log("Dark-source effect widgets moved with vortex: "
            .. (#surge.moved_effects > 0 and table.concat(surge.moved_effects, ", ") or "NONE"))
    end
    if hud.dark_effect_candidates and not hud.dark_effect_logged then
        hud.dark_effect_logged = true
        local names = {}
        for name in pairs(hud.dark_effect_candidates) do names[#names + 1] = name end
        table.sort(names)
        for i = 1, math.min(#names, 14) do adapter.log("Dark-source overlay candidate: " .. names[i]) end
    end
    if not surge.candidates_logged then
        -- One-time discovery: log NEW resource-candidate widget names only,
        -- so a rebuilt Q-hint widget (whose real name may differ from
        -- ShaChiAbilityAction) shows up in the log when it first appears.
        -- Kept one-shot: repeated tree walking has a native crash risk
        -- (hard crash 18:31 during hot-reload re-dump).
        surge.candidates_logged = true
        pcall(function()
            -- Multiple W_WeaponUI instances would explain a second cluster
            -- (the purple vortex + Q) that ignores our edits.
            local insts = FindAllOf("W_WeaponUI_C")
            adapter.log("W_WeaponUI instances: "..(insts and #insts or 0))
            for i, inst in ipairs(insts or {}) do
                if i <= 3 then
                    local okn, nm = pcall(function() return inst:GetFName():ToString() end)
                    adapter.log("  instance["..i.."] = "..(okn and nm or "?")
                        .." same_as_host="..tostring(same(inst, host)))
                end
            end
        end)
        pcall(function()
            -- Both action widgets are collapsed yet the Q still renders, so
            -- it lives OUTSIDE the W_WeaponUI tree. Climb to the topmost
            -- ancestor (the full HUD root) so sibling/parent trees are
            -- covered. One-shot and combat-only: combat walks are stable;
            -- equipment-screen walks hard-crashed (18:31, 18:50).
            local root = hud.tree.RootWidget
            for _ = 1, 10 do
                local okp, p = pcall(function() return root:GetParent() end)
                if not okp or not valid(p) then break end
                root = p
            end
            pcall(function()
                adapter.log("HUD root walk from: "
                    ..root:GetFName():ToString())
            end)
            local function dump(widget, depth)
                if not valid(widget) or depth > 12 then return end
                local okn, name = pcall(function() return widget:GetFName():ToString() end)
                if okn and (name:find("Num") or name:find("Count") or name:find("Kill")
                    or name:find("Essence") or name:find("Jing") or name:find("Sha")
                    or name:find("Action") or name:find("Input") or name:find("Hint")
                    or name:find("Prompt")) then
                    if not hud.dumped_names then hud.dumped_names = {} end
                    if not hud.dumped_names[name] then
                        hud.dumped_names[name] = true
                        local okv, v = pcall(function() return widget:IsVisible() end)
                        adapter.log("HUD resource candidate: " .. name
                            .. " visible=" .. tostring(okv and v or "?"))
                    end
                end
                local okc, count = pcall(widget.GetChildrenCount, widget)
                if okc and count then
                    for i = 0, count - 1 do
                        local okch, child = pcall(widget.GetChildAt, widget, i)
                        if okch and valid(child) then dump(child, depth + 1) end
                    end
                end
            end
            if valid(root) then dump(root, 0) end
        end)
    end
    local source = surge.image:GetDynamicMaterial()
    if not valid(source) then return end
    local count = adapter.backpack:GetCurrentUltimateCharge()
    local flame = hud.host.NS_UI_PureShaChi_Bullet_001
    local action = hud.host.CombatArtActionOverlay
    if count > 0 and valid(flame) and valid(action) and action:IsVisible() then
        local component = flame:GetNiagaraComponent()
        if valid(component) and not component:IsActive() then
            -- Use the native action so the game's combat-art restrictions still apply.
            hud.host:ChangeCombatAction(count)
        end
    end
    local full = count > 0 and valid(surge.reserve)
    local material = full and surge.reserve or source
    local opacity = full and 1 or surge.image:GetRenderOpacity()
    for _, cell in ipairs(hud.cells) do
        local fill = cell.surge_fill
        local shown = cell.id ~= "" and (full or surge.image:IsVisible())
        if not same(cell.surge_material,material) then
            fill:SetBrushFromMaterial(material)
            cell.surge_material = material
        end
        if cell.surge_shown ~= shown then
            fill:SetVisibility(shown and HIT_TEST_INVISIBLE or COLLAPSED)
            cell.surge_shown = shown
        end
        if cell.surge_opacity ~= opacity then
            fill:SetRenderOpacity(opacity)
            cell.surge_opacity = opacity
        end
    end
end

local function make_layer(hud, classes)
    hud.classes = classes
    local host = hud.host
    local tree = require_object(host.WidgetTree, "widget tree")
    local parent = require_object(host.Overlay_WeaponIcon, "weapon overlay")
    hud.parent = parent
    -- Kill orphaned canvases from a previous session (hot reload while the
    -- HUD was attached leaves the old box behind): our box is the only
    -- WIDTH-override SizeBox in this overlay.
    local ok_total, total = pcall(parent.GetChildrenCount, parent)
    if ok_total and total then
        for index = total - 1, 0, -1 do
            local ok_child, child = pcall(parent.GetChildAt, parent, index)
            if ok_child and valid(child) and child:IsA(classes.SizeBox) then
                local ok_width, width = pcall(function() return child.WidthOverride end)
                if ok_width and width == WIDTH then pcall(child.RemoveFromParent, child) end
            end
        end
    end
    local base = require_object(host.MainWeaponOverlay, "native diamond")
    local native_icon = require_object(host.weapon, "native weapon icon")
    local box = create(classes, "SizeBox", tree)
    local canvas = create(classes, "CanvasPanel", tree)
    hud.box,hud.canvas,hud.tree = box,canvas,tree
    hud.gx, hud.gy = 0, 0 -- group shift, recomputed from vortex geometry
    box:SetWidthOverride(WIDTH)
    box:SetHeightOverride(HEIGHT)
    box:SetVisibility(COLLAPSED)
    box:SetContent(canvas)
    local box_slot = parent:AddChildToOverlay(box)
    center(box_slot)
    hud.anchor_overlay = parent
    -- Nudge the ring group toward the bottom-right of the screen. With CENTER
    -- alignment, left/top padding shift the content right/down by half each.
    box_slot:SetPadding({Left=HUD_SHIFT_X*2, Top=HUD_SHIFT_Y*2, Right=0, Bottom=0})
    for index, xy in ipairs(POSITIONS) do
        local cell = {frames={}}
        local content = clone(base, tree, classes, native_icon, cell)
        require_object(cell.icon, "cloned weapon icon")
        content:SetRenderTranslation(vector(0,0))
        content:SetRenderScale(vector(1,1))
        local scaled = create(classes, "ScaleBox", tree)
        scaled:SetStretch(2) -- ScaleToFit
        scaled:SetVisibility(HIT_TEST_INVISIBLE)
        scaled:SetContent(content)
        local position = require_object(canvas:AddChildToCanvas(scaled), "diamond position")
        position:SetPosition(vector(xy[1],xy[2]))
        position:SetSize(vector(SIZE,SIZE))
        cell.widget, cell.content,cell.x,cell.y = scaled,content,xy[1],xy[2]
        cell.position = position
        hud.cells[index] = cell
    end
    local cooldown_ok, cooldown_error = pcall(make_cooldowns,hud,classes,tree)
    if not cooldown_ok then hud.cooldown_error = cooldown_error end
    shield_native(hud,classes,tree,parent)
    make_effect(hud,classes,tree,canvas)
    for _, name in ipairs({"MainWeaponOverlay","MainWeaponOverlay_1","SwitchMainWeaponAction"}) do
        local widget = host[name]
        if valid(widget) then
            hud.originals[#hud.originals+1] = {widget=widget,opacity=widget:GetRenderOpacity()}
        end
    end
end

local function make_secondary(hud, classes)
    local host = hud.host
    local base = require_object(host.MainWeaponOverlay, "native diamond")
    local native_icon = require_object(host.weapon, "native weapon icon")
    hud.sec_cells = {}
    for index, xy in ipairs(POSITIONS) do
        local cell = {frames={}}
        local content = clone(base, hud.tree, classes, native_icon, cell)
        require_object(cell.icon, "cloned secondary icon")
        content:SetRenderTranslation(vector(0,0))
        content:SetRenderScale(vector(1,1))
        local scaled = create(classes, "ScaleBox", hud.tree)
        scaled:SetStretch(2) -- ScaleToFit
        scaled:SetVisibility(COLLAPSED)
        scaled:SetContent(content)
        local position = require_object(hud.canvas:AddChildToCanvas(scaled), "secondary position")
        position:SetPosition(vector(xy[1]+SEC_X_OFFSET,xy[2]))
        position:SetSize(vector(SIZE,SIZE))
        cell.widget, cell.content = scaled, content
        cell.x, cell.y, cell.position = xy[1], xy[2], position
        hud.sec_cells[index] = cell
    end
end

-- True when the widget already sits inside one of the two switch-effect boxes.
local function inside_effect_box(hud, widget)
    for _, effect in ipairs({hud.effect or false, hud.sec_effect or false}) do
        if effect and valid(effect.box) then
            local node = widget
            for _ = 1, 12 do
                local ok_parent, parent = pcall(node.GetParent, node)
                if not ok_parent or not valid(parent) then break end
                if same(parent, effect.box) then return true end
                node = parent
            end
        end
    end
    return false
end

-- True when the widget hangs somewhere under the given HUD root widget.
local function inside_tree(widget, root)
    local node = widget
    for _ = 1, 40 do
        local ok_parent, parent = pcall(node.GetParent, node)
        if not ok_parent or not valid(parent) then return false end
        if same(parent, root) then return true end
        node = parent
    end
    return false
end

-- Move one native switch-finish effect widget into the matching effect box.
local function adopt_switch_effect(hud, widget, name, log)
    if not widget or not name or inside_effect_box(hud, widget) then return false end
    local secondary = name:find("_1", 1, true) ~= nil
    local target = secondary and hud.sec_effect or hud.effect
    if not target or not valid(target.panel) then return false end
    local ok_parent, parent = pcall(widget.GetParent, widget)
    if not ok_parent or not valid(parent) then return false end
    local saved = overlay_slot(widget)
    if not saved then return false end
    hud.originals[#hud.originals + 1] = saved
    widget:RemoveFromParent()
    local slot = target.panel:AddChildToOverlay(widget)
    if slot then
        slot:SetHorizontalAlignment(FILL)
        slot:SetVerticalAlignment(FILL)
    end
    pcall(function()
        local tr = widget.RenderTransform.Translation
        hud.originals[#hud.originals + 1] = {widget=widget,
            translation=vector(tr.X, tr.Y)}
        widget:SetRenderTranslation(vector(0, 0))
    end)
    target.count = (target.count or 0) + 1
    hud.effect_adopted = hud.effect_adopted or {}
    if not hud.effect_adopted[name] then
        hud.effect_adopted[name] = true
        log("Adopted stray switch effect: " .. name
            .. (secondary and " (secondary)" or " (main)"))
    end
    return true
end

-- Collapse the native current-ShaChi diamond; the Lua ring replaces it.
-- GetRootWidget is not exposed by UE4SS, so climb from a known widget to the
-- top of its parent chain and walk down from there with GetChildAt, the same
-- primitives clone() uses. Repurposed Pure* surge parts are excluded. This
-- runs periodically: opening the equipment screen can make the game rebuild
-- its HUD widgets, resurrecting the native diamond after the first pass.
-- v1.3.40: cache the widgets collapsed by the native-HUD sweep. A Phantom Edge
-- switch then only re-applies visibility/opacity on the cached objects; the
-- expensive full tree walk (plus FindAllOf("W_WeaponUI_C")) runs only when the
-- cache is empty/stale or when the periodic caller asks for a deep refresh.
local function apply_native_collapse(entry)
    if not entry or not valid(entry.widget) then return false end
    if entry.opacity then pcall(function() entry.widget:SetRenderOpacity(0) end) end
    local okv, vis = pcall(function() return entry.widget:GetVisibility() end)
    if not okv or vis ~= COLLAPSED then
        pcall(function() entry.widget:SetVisibility(COLLAPSED) end)
    end
    return true
end

local function hide_native_secondary(hud, log, deep)
    local cached = hud.collapsed_widgets
    if cached and not deep then
        local alive = #cached > 0
        if alive then
            for _, entry in ipairs(cached) do
                if not apply_native_collapse(entry) then alive = false; break end
            end
        end
        if alive then return end
        hud.collapsed_widgets = nil
    end
    local start = valid(hud.host.cd2) and hud.host.cd2 or nil
    if not valid(start) then
        for _, name in ipairs({"MainWeaponOverlay","weapon"}) do
            local widget = hud.host[name]
            if valid(widget) then start = widget; break end
        end
    end
    if not valid(start) then
        if not hud.native_secondary_hidden then
            hud.native_secondary_hidden = true
            log("Native ShaChi HUD skipped: no known widget to walk from")
        end
        return
    end
    local root = start
    for _ = 1, 48 do
        local ok_parent, parent = pcall(root.GetParent,root)
        if not ok_parent or not valid(parent) then break end
        root = parent
    end
    local hidden = {}
    local collapsed_refs = {}
    -- Weapon-named widgets that are VISIBLE right now get recorded (not
    -- collapsed): when the LB wheel is on screen its widgets show up here and
    -- the next iteration can target them precisely.
    local function record_candidate(name)
        for _, entry in ipairs(hidden) do
            if entry == name .. "(visible)" then return end
        end
        hidden[#hidden+1] = name .. "(visible)"
        hud.candidates_seen = true
    end
    local function walk(widget, depth)
        if depth > 24 or not valid(widget) then return end
        local ok_name, name = pcall(function() return widget:GetFName():ToString() end)
        if ok_name and type(name) == "string" then
            -- ShaChi* = native current-secondary diamond. Switch/wheel names =
            -- the native LB selection wheel, redundant with the Lua rings and
            -- previously rendered on top of them (double icons, white frames).
            local native_switch_fx = name:find("WeaponSwitch_Finish", 1, true) ~= nil
                or name:find("NS_UI_WeaponSwitch", 1, true) ~= nil
            if native_switch_fx and not inside_effect_box(hud, widget) then
                -- Stray native switch-finish VFX: hide it hard (opacity too, so a
                -- native re-show cannot flash it at the old position).
                pcall(function() widget:SetRenderOpacity(0) end)
                local okv, vis = pcall(function() return widget:GetVisibility() end)
                if okv and vis ~= COLLAPSED then widget:SetVisibility(COLLAPSED) end
                hidden[#hidden+1] = name
                collapsed_refs[#collapsed_refs+1] = {widget=widget, opacity=true}
            elseif (name:find("ShaChi") or name:find("Shachi") or name:find("shachi")
                or name:find("Shaqi") or name:find("shaqi"))
                and not name:find("Pure") and not name:find("NS_UI")
                and not name:find("Ability") then
                widget:SetVisibility(COLLAPSED)
                hidden[#hidden+1] = name
                collapsed_refs[#collapsed_refs+1] = {widget=widget}
            elseif (name:find("SwitchWeapon") or name:find("WeaponSwitch")
                or name:find("WeaponWheel") or name:find("SelectWeapon"))
                and not name:find("NS_UI") and not name:find("Finish") then
                widget:SetVisibility(COLLAPSED)
                hidden[#hidden+1] = name
                collapsed_refs[#collapsed_refs+1] = {widget=widget}
            elseif name:find("Weapon") and not name:find("NS_UI") then
                -- Record visible weapon widgets so the LB wheel can be caught
                -- the moment it pops (its widgets only exist while LB is held).
                local ok_vis, is_vis = pcall(widget.IsVisible,widget)
                if ok_vis and is_vis then record_candidate(name) end
            end
        end
        local ok_count, count = pcall(widget.GetChildrenCount,widget)
        if ok_count and type(count) == "number" then
            for i = 0, count-1 do
                local ok_child, child = pcall(widget.GetChildAt,widget,i)
                if ok_child and valid(child) then walk(child,depth+1) end
            end
        end
    end
    walk(root,0)
    -- v1.3.16: the native HUD lives in a second W_WeaponUI instance whose tree is
    -- not reachable from our host; collapse its ShaChi diamond as well, or its
    -- switch-finish effect keeps playing at the original screen position.
    pcall(function()
        for _, candidate in ipairs(FindAllOf("W_WeaponUI_C") or {}) do
            if valid(candidate) and not same(candidate, hud.host) then
                local ok_tree, tree = pcall(function() return candidate.WidgetTree end)
                if ok_tree and valid(tree) then
                    local ok_root, other_root = pcall(function() return tree.RootWidget end)
                    if ok_root and valid(other_root) then walk(other_root, 0) end
                end
            end
        end
    end)
    -- Diagnostic: dump visible UserWidget names with NO name filter. Names are
    -- accumulated in hud.known_widgets; anything visible that was never seen
    -- before is logged once. The first scan dumps the gameplay baseline; new
    -- names appearing while LB is held are the native switch wheel's real
    -- widget names (the wheel is created lazily on the first LB press).
    hud.collapsed_widgets = collapsed_refs
    hud.known_widgets = hud.known_widgets or {}
    local signature = table.concat(hidden,",")
    if signature ~= (hud.last_collapse_signature or "@") then
        hud.last_collapse_signature = signature
        log("Native ShaChi HUD collapsed: " .. (#hidden > 0 and signature or "nothing matched"))
    end
end

local function update_secondary_hud(hud, adapter, now)
    local flash = hud.sec_flash and hud.sec_flash.stop_at and hud.sec_flash.stop_at > now
        and hud.sec_flash.id or nil
    -- The four Phantom Edge slots stay visible like the main weapon ring;
    -- the currently held secondary is highlighted.
    local current = adapter:current_secondary_index()
    local ids = {}
    adapter.backpack.ShaqiWeapons:ForEach(function(_, value)
        local ok, text = pcall(function() return value:get():ToString() end)
        if ok then ids[#ids+1] = text end
    end)
    local active = (current == 0 or current == 1) and ids[current+1] or nil
    for index, cell in ipairs(hud.sec_cells) do
        -- Unassigned slots hold false (menu un-equip); normalize so the icon
        -- code never concatenates a boolean.
        local id = adapter.secondary_slots[index] or nil
        local visible = id ~= nil
        if cell.shown ~= visible then
            cell.shown = visible
            cell.widget:SetVisibility(visible and HIT_TEST_INVISIBLE or COLLAPSED)
            if not visible then
                cell.icon:SetVisibility(COLLAPSED)
                -- Forget the id so re-equipping the same weapon repaints the
                -- icon instead of leaving it collapsed forever.
                cell.id = nil
            end
        end
        if not visible then
            cell.icon_pending, cell.icon_retry = nil, nil
        else
            if cell.id ~= id then
                cell.id = id
                cell.icon:SetVisibility(COLLAPSED)
                cell.icon_pending, cell.icon_retry, cell.icon_warned = true, nil, nil
            end
            if cell.icon_pending and (not cell.icon_retry or now >= cell.icon_retry) then
                local loaded = pcall(function()
                    cell.icon:SetBrushFromTexture(load_icon(adapter.backpack, id, false), false)
                end)
                if loaded then
                    cell.icon:SetVisibility(HIT_TEST_INVISIBLE)
                    cell.icon_pending = false
                else
                    if not cell.icon_warned then
                        cell.icon_warned = true
                        adapter.log("Secondary icon temporarily unavailable: " .. id)
                    end
                    cell.icon_retry = now+0.5
                end
            end
            local selected = id == active
            local hot = flash ~= nil and id == flash
            local progress = 0
            if hot and hud.sec_flash and hud.sec_flash.stop_at and hud.sec_flash.stop_at
                and hud.sec_flash.stop_at > hud.sec_flash.from then
                progress = math.max(0, math.min(1,
                    (now - hud.sec_flash.from) / (hud.sec_flash.stop_at - hud.sec_flash.from)))
            end
            if cell.selected ~= selected or cell.hot ~= hot or hot then
                cell.selected, cell.hot = selected, hot
                -- v1.3.21: mimic the native switch effect: the whole diamond
                -- card flashes white and settles (border + interior are the
                -- cloned native frame images).
                -- v1.3.42: user video feedback - the target diamond visibly
                -- GREW after every Phantom Edge switch (1.44x flash then 1.12x
                -- selected), which read as the switch hitching. Keep the white
                -- flash / opacity settle, but never animate the scale.
                cell.widget:SetRenderScale(vector(1, 1))
                local opacity = (selected or hot) and 1 or 0.42
                if hot then opacity = 1 - 0.45 * progress end
                for _, frame in ipairs(cell.frames) do
                    frame:SetRenderOpacity(opacity)
                    if hot then
                        pcall(function()
                            frame:SetBrushTintColor({SpecifiedColor=WHITE, ColorUseRule=0})
                            frame:SetColorAndOpacity(WHITE)
                        end)
                    end
                end
                cell.icon:SetRenderOpacity(opacity)
            end
        end
    end
end

local function release(hud)
    if not hud then return end
    pcall(release_surge,hud)
    for _, saved in ipairs(hud.shielded) do
        if valid(saved.widget) and valid(saved.parent) then pcall(attach_overlay,saved.parent,saved) end
    end
    if valid(hud.hidden) then pcall(function() hud.hidden:RemoveFromParent() end) end
    if hud.effect and valid(hud.effect.box) then pcall(function() hud.effect.box:RemoveFromParent() end) end
    for _, original in ipairs(hud.originals) do
        if valid(original.widget) then pcall(original.widget.SetRenderOpacity, original.widget, original.opacity) end
    end
    if valid(hud.box) then pcall(hud.box.RemoveFromParent, hud.box) end
end

function M.attach(adapter)
    local hud, classes, next_poll, generation, retry_at, visual_id
    local original_restore = adapter.restore
    function adapter:restore()
        release(hud)
        hud = nil
        return original_restore(self)
    end
    function adapter:update_hud()
        if generation ~= self.input_generation then
            release(hud)
            hud, retry_at, next_poll, visual_id = nil, nil, nil, nil
            generation = self.input_generation
        end
        if not self.session_slots then return end
        local now = self:input_time()
        if retry_at and now < retry_at and now >= retry_at-1 then return end
        retry_at = nil
        local requested = self.compat_effect_until and now<self.compat_effect_until and self.compat_effect_target or nil
        if visual_id == requested and next_poll and now < next_poll and now >= next_poll-0.12 then return end
        visual_id = requested
        next_poll = now+0.12
        local ok, problem = pcall(function()
            local function visible_host(host)
                return valid(host) and host:IsVisible() and same(host:GetOwningPlayer(),self.pc)
                    and same(host:GetOwningPlayerPawn(),self.pawn)
                    and (host:IsInViewport() or valid(host:GetParent()))
                    and valid(host.Overlay_WeaponIcon) and host.Overlay_WeaponIcon:IsVisible()
            end
            if hud and (not visible_host(hud.host) or not same(hud.parent,hud.host.Overlay_WeaponIcon)
                or not valid(hud.box) or not same(hud.box:GetParent(),hud.parent)) then
                release(hud)
                hud = nil
            end
            if not hud then
                local host
                for _, candidate in ipairs(FindAllOf("W_WeaponUI_C") or {}) do
                    if visible_host(candidate) and valid(candidate.MainWeaponOverlay) then
                        host = candidate
                        break
                    end
                end
                if not host then return end
                classes = {}
                for _, kind in ipairs({"Image","Overlay","SizeBox","CanvasPanel","ScaleBox","TextBlock"}) do
                    classes[kind] = require_object(StaticFindObject("/Script/UMG."..kind), kind.." class")
                end
                hud = {host=host,cells={},originals={},shielded={}}
                make_layer(hud, classes)
                if hud.cooldown_error then self.log("Lua cooldown kept native: "..tostring(hud.cooldown_error)) end
            end
            local active = self:active_id()
            for index, cell in ipairs(hud.cells) do
                local id = self.slots[index] or ""
                if cell.id ~= id then
                    cell.icon:SetVisibility(COLLAPSED)
                    cell.id = id
                    cell.icon_pending = id ~= ""
                    cell.icon_retry = nil
                end
                if cell.icon_pending and (not cell.icon_retry or now >= cell.icon_retry) then
                    local loaded, icon_error = pcall(function()
                        cell.icon:SetBrushFromTexture(load_icon(self.backpack,id),false)
                    end)
                    if loaded then
                        cell.icon:SetVisibility(HIT_TEST_INVISIBLE)
                        cell.icon_pending = false
                    else
                        if not cell.icon_retry then self.log("Weapon icon temporarily unavailable: "..tostring(icon_error)) end
                        cell.icon_retry = now+0.5
                    end
                end
                local selected = id ~= "" and id == active
                if cell.selected ~= selected then
                    cell.selected = selected
                    local scale = selected and 1.08 or 0.9
                    cell.widget:SetRenderScale(vector(scale,scale))
                    for _, frame in ipairs(cell.frames) do
                        frame:SetRenderOpacity(selected and 1 or 0.42)
                    end
                    cell.icon:SetRenderOpacity(selected and 1 or 0.42)
                end
                if hud.cooldown then
                    local ratio = id ~= "" and not selected and self:main_cooldown_ratio(id,now) or 0
                    -- Unified gate display: while switch energy is still below
                    -- the dispatch threshold, the slot rings sweep open with
                    -- the charge, so an absent ring always means switchable.
                    if ratio == 0 and id ~= "" and not selected and self.config.WeaponSwitchEnergy ~= false then
                        local value = self:switch_energy(now)
                        if value and value < 0.97 then
                            ratio = math.max(0, math.min(1, 1 - value))
                        end
                    end
                    if cell.ratio ~= ratio then
                        cell.ratio = ratio
                        cell.meter:SetScalarParameterValue(FName("CD_Ratio"),ratio)
                        cell.cooldown:SetVisibility(ratio > 0 and HIT_TEST_INVISIBLE or COLLAPSED)
                    end
                end
            end
            if not hud.sec_cells and not hud.secondary_failed then
                local built, error_message = pcall(make_secondary,hud,classes)
                if not built then
                    hud.secondary_failed = true
                    self.log("Lua secondary HUD kept native: "..tostring(error_message))
                elseif hud.sec_cells then
                    self.log("Lua secondary slots HUD installed")
                    pcall(hide_native_secondary,hud,function(message)
                        self.log(message)
                    end)
                end
            end
            if hud.sec_cells then
                if now >= (hud.next_collapse or 0) then
                    hud.next_collapse = now + 1.5
                    -- Deep refresh every third tick (~4.5s) so a HUD rebuild
                    -- after the equipment screen is still picked up; the other
                    -- ticks only re-apply the cached widget references.
                    hud.collapse_ticks = (hud.collapse_ticks or 0) + 1
                    local deep = (hud.collapse_ticks % 3) == 0
                    pcall(hide_native_secondary,hud,function(message)
                        self.log(message)
                    end, deep)
                end
                local synced, error_message = pcall(update_secondary_hud,hud,self,now)
                if not synced then
                    hud.sec_cells, hud.secondary_failed = nil, true
                    self.log("Lua secondary HUD kept native: "..tostring(error_message))
                end
            end
            if not hud.surge and not hud.surge_failed then
                local built, error_message = pcall(make_surge,hud,classes,hud.tree,hud.canvas)
                if not built then
                    pcall(release_surge,hud)
                    hud.surge_failed = true
                    self.log("Lua Surge kept native: "..tostring(error_message))
                elseif hud.surge then
                    self.log("Lua Surge linked to four weapon diamonds; indicator grouped with L2")
                end
            end
            if hud.surge then
                local synced, error_message = pcall(update_surge,hud,self)
                if not synced then
                    pcall(release_surge,hud)
                    hud.surge_failed = true
                    self.log("Lua Surge kept native: "..tostring(error_message))
                end
            end
            if not hud.energy_pips and not hud.energy_failed and hud.cooldown then
                local built, error_message = pcall(make_energy_pips,hud,classes,hud.tree,hud.canvas)
                if not built then
                    hud.energy_failed = true
                    self.log("Lua energy pips kept native: "..tostring(error_message))
                end
            end
            if hud.energy_pips then
                local value = self:switch_energy(now)
                for index, pip in ipairs(hud.energy_pips) do
                    if not valid(pip.image) then
                        hud.energy_pips, hud.energy_failed = nil, true
                        break
                    end
                    if value then
                        -- Same visual language as the cooldown rings: the white
                        -- bar sweeps open as the pip charges (CD_Ratio 1 = dark
                        -- empty ring, 0 = fully lit).
                        local fraction = math.max(0, math.min(1, value - (index - 1)))
                        pip.meter:SetScalarParameterValue(FName("CD_Ratio"), 1 - fraction)
                        if pip.image:GetVisibility() ~= HIT_TEST_INVISIBLE then
                            pip.image:SetVisibility(HIT_TEST_INVISIBLE)
                        end
                    elseif pip.image:GetVisibility() ~= COLLAPSED then
                        pip.image:SetVisibility(COLLAPSED)
                    end
                end
            end
            -- Denied-switch feedback: flash the pressed weapon's diamond red
            -- while its switch is ignored (cooldown or empty energy).
            local denied = self.switch_denied_flash
            for _, cell in ipairs(hud.cells or {}) do
                if cell.id and cell.frames then
                    local hot = denied and denied.id == cell.id and now <= denied.expire
                    if hot ~= cell.flash_tinted then
                        cell.flash_tinted = hot
                        local tint = hot and {R=1,G=0.3,B=0.25,A=1} or WHITE
                        for _, frame in ipairs(cell.frames) do
                            if valid(frame) then
                                frame:SetBrushTintColor({SpecifiedColor=tint, ColorUseRule=0})
                                frame:SetColorAndOpacity(tint)
                            end
                        end
                    end
                end
            end
            if requested then
                for i = 1, 4 do
                    if self.secondary_slots and self.secondary_slots[i] == requested then
                        hud.sec_flash = {id=requested, from=now, stop_at=now+0.32}
                        -- Hide stray native switch VFX immediately (not 1.5s
                        -- later). The widget list is cached, so this is a few
                        -- SetVisibility calls instead of a HUD tree walk.
                        if hud.last_hide_id ~= requested then
                            hud.last_hide_id = requested
                            local ok_clock, started = pcall(function() return os.clock() end)
                            pcall(hide_native_secondary, hud, function(message) self.log(message) end)
                            if ok_clock and type(started) == "number" then
                                local ok_end, ended = pcall(function() return os.clock() end)
                                local cost = ok_end and type(ended) == "number"
                                    and (ended - started) * 1000 or 0
                                if cost > 8 then
                                    self.log(string.format("Phantom Edge switch HUD: %.1f ms", cost))
                                end
                            end
                        end
                        break
                    end
                end
            end
            place_effect(hud,requested or active)
            if hud.log_secondary_fallback then
                hud.log_secondary_fallback = nil
                self.log("Phantom Edge effect widgets missing: using main switch effect on the target diamond")
            end
            -- v1.3.34: widgets we deliberately display (stolen kill-intent
            -- icon/count, dark-source vortex/count and the consumption VFX)
            -- must keep their native render opacity. Forcing every original to
            -- 0 here made the kill-intent icon render half transparent (the
            -- native HUD animation kept restoring it between ticks).
            for _, original in ipairs(hud.originals) do
                if not original.show and original.widget:GetRenderOpacity() ~= 0 then
                    original.widget:SetRenderOpacity(0)
                end
            end
            if hud.box:GetVisibility() ~= HIT_TEST_INVISIBLE then
                hud.box:SetVisibility(HIT_TEST_INVISIBLE)
            end
            -- v1.3.15: hide the native switch-key hint widgets; the mod handles
            -- switching and these render the default keyboard key ("1").
            for _, hint_name in ipairs({"SwitchMainWeaponAction", "SwitchShaChiWeaponAction"}) do
                local hint = self.hud_host and self.hud_host[hint_name]
                    or (hud.host and hud.host[hint_name])
                if valid(hint) then
                    pcall(function() hint:SetRenderOpacity(0) end)
                    local okv, vis = pcall(function() return hint:GetVisibility() end)
                    if okv and vis ~= COLLAPSED then pcall(function() hint:SetVisibility(COLLAPSED) end) end
                end
            end
            if not hud.visible then
                hud.visible = true
                self.log("Lua four-weapon HUD installed")
            end
        end)
        if not ok then
            release(hud)
            hud, retry_at = nil, now+1
            self.log("Lua weapon HUD kept native: "..tostring(problem))
        end
    end
end

return M
