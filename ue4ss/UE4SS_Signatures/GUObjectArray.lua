-- PBZ Steam builds 26266538, 26367565 and 26936481; UE4SS 1183/cdbc0b66.
-- Audited EXE SHA-256 identities (documentation, not runtime hash checks):
-- 26266538: 7b4fcd286a350780faf0824d73aa150b21cbf1bccde883e6a96386cbe09973b4
-- 26367565: 4415933ce33476f14c837abb61a1b60af8b78cd81783896501913a7aac69e423
-- 26936481: 044f0c0436ea59b09c542a06cf7efda6d79513c6694e8718c5dfff57745d4bf7
-- Unknown builds are refused; preserve the PE, section and RIP cross-checks.
local Pattern = "48 89 5C 24 08 57 48 83 EC 20 48 C7 41 10 00 00 00 00 48 8D 05 ?? ?? ?? ?? 48 89 01 B8 FF FF FF FF 89 41 08 4C 8B D2 48 8B D9 45 84 C0 74 0F 8B 05 ?? ?? ?? ?? 89 41 08 8B 05 ?? ?? ?? ?? 44 8D 40 01 44 89 41 08 44 3B 05 ?? ?? ?? ?? 7D 3D 90 41 0F B7 C0 41 8B C8 48 C1 E9 10 48 8D 14 40 48 8B 05 ?? ?? ?? ?? 48 8B 0C C8 48 83 7C D1 08 00 48 8D 04 D1 75 12 41 FF C0 44 89 43 08 44 3B 05 ?? ?? ?? ?? 7C CA EB 04 48 89 43 10 4C 89 53 18 44 89 4B 20"
local Builds = {
    {Id = 26266538, Timestamp = 1793170810, ImageSize = 516243456,
        FunctionRVA = 0x014EBAE0, GlobalRVA = 0x0DDB3C40},
    {Id = 26367565, Timestamp = 1793568319, ImageSize = 504082432,
        FunctionRVA = 0x014EAE70, GlobalRVA = 0x0DE28C50},
    {Id = 26936481, Timestamp = 1795633005, ImageSize = 490778624,
        FunctionRVA = 0x014ED630, GlobalRVA = 0x0DE22C50},
}

local function u32(address)
    local value = DerefToInt32(address)
    if value == nil then return nil end
    return value & 0xFFFFFFFF
end

local function rip(address, displacement_offset, next_offset)
    local displacement = DerefToInt32(address + displacement_offset)
    if displacement == nil then return nil end
    return address + next_offset + displacement
end

local function mapped_section(module_base, first_section, count, address, span, executable)
    local rva = address - module_base
    for index = 0, count - 1 do
        local header = first_section + index * 40
        local size, start, flags = u32(header + 8), u32(header + 12), u32(header + 36)
        if size ~= nil and start ~= nil and flags ~= nil and rva >= start and rva + span <= start + size then
            if executable then return (flags & 0x20000000) ~= 0 end
            return (flags & 0x80000000) ~= 0 and (flags & 0x20000000) == 0
        end
    end
    return false
end

local function identify_build(address)
    if math.type(address) ~= "integer" or address <= 0 or address >= 0x800000000000 then return nil end
    local selected, selected_base, selected_nt
    for _, build in ipairs(Builds) do
        -- The match moves between builds, so determine the candidate base
        -- from this record before reading its timestamp. Never scan for a PE.
        local base = address - build.FunctionRVA
        if base > 0 and base + build.ImageSize <= 0x800000000000 and base % 0x10000 == 0 then
            local mz, nt_offset = u32(base), u32(base + 0x3C)
            if mz ~= nil and (mz & 0xFFFF) == 0x5A4D and nt_offset ~= nil
                and nt_offset >= 0x40 and nt_offset <= 0x1000 then
                local nt = base + nt_offset
                local signature, timestamp = u32(nt), u32(nt + 8)
                local machine_sections, optional_size, magic = u32(nt + 4), u32(nt + 20), u32(nt + 24)
                if signature == 0x4550 and timestamp == build.Timestamp
                    and machine_sections == ((15 << 16) | 0x8664)
                    and optional_size ~= nil and (optional_size & 0xFFFF) == 0xF0
                    and magic ~= nil and (magic & 0xFFFF) == 0x20B
                    and u32(nt + 24 + 56) == build.ImageSize then
                    if selected ~= nil then return nil end -- Ambiguous records fail closed.
                    selected, selected_base, selected_nt = build, base, nt
                end
            end
        end
    end
    return selected, selected_base, selected_nt
end

function Register()
    return Pattern
end

function OnMatchFound(address)
    local build, module_base, nt = identify_build(address)
    if build == nil then return nil end
    local count, first_section = 15, nt + 24 + 0xF0
    -- Validate every section bound before trusting a matching section.
    for index = 0, count - 1 do
        local header = first_section + index * 40
        local size, start, flags = u32(header + 8), u32(header + 12), u32(header + 36)
        if size == nil or start == nil or flags == nil or start + size > build.ImageSize then return nil end
    end
    if not mapped_section(module_base, first_section, count, address, 148, true) then return nil end

    local global = rip(address, 21, 25)
    if global == nil or global % 8 ~= 0 or global - module_base ~= build.GlobalRVA then return nil end
    if not mapped_section(module_base, first_section, count, global, 0xE8, false) then return nil end
    -- Independent instructions agree on last non-GC index, object count and chunk table.
    if rip(address, 49, 53) ~= global + 4 then return nil end
    if rip(address, 58, 62) ~= global + 4 then return nil end
    if rip(address, 73, 77) ~= global + 0x20 then return nil end
    if rip(address, 98, 102) ~= global + 0x18 then return nil end
    if rip(address, 128, 132) ~= global + 0x20 then return nil end
    print(string.format("[PBZ] GUObjectArray resolved: 0x%X (Steam build %d)", global, build.Id))
    return global
end
