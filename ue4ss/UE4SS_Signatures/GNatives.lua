-- PBZ Steam builds 26266538, 26367565 and 26936481; UE4SS 1183/cdbc0b66.
-- Audited EXE SHA-256 identities (documentation, not runtime hash checks):
-- 26266538: 7b4fcd286a350780faf0824d73aa150b21cbf1bccde883e6a96386cbe09973b4
-- 26367565: 4415933ce33476f14c837abb61a1b60af8b78cd81783896501913a7aac69e423
-- 26936481: 044f0c0436ea59b09c542a06cf7efda6d79513c6694e8718c5dfff57745d4bf7
-- Unknown builds are refused; preserve the PE, section and RIP cross-checks.
local Pattern = "48 89 5C 24 20 56 57 41 56 48 83 EC 70 48 8B 05 ?? ?? ?? ?? 48 33 C4 48 89 44 24 60 48 8B 42 20 4C 8D 35 ?? ?? ?? ?? 48 8B 72 10 49 8B F8 48 8B DA 80 38 04 74 40 48 8B D0 0F 1F 80 00 00 00 00 80 BB A1 00 00 00 00 48 8B C2 75 5C 0F B6 0A 48 8D 42 01 48 89 43 20 4C 8D 44 24 20 48 8B D3 4D 8B 0C CE 48 8B 4B 18 41 FF D1 48 8B 43 20 48 8B D0 80 38 04 75 CA 80 BB A1 00 00 00 00 75 29 48 FF C0 48 89 43 20 0F B6 08 48 FF C0 48 89 43 20 80 F9 0B 74 7F 4D 8B 0C CE 4C 8B C7 48 8B 4B 18 48 8B D3 41 FF D1 EB 6C"
local Builds = {
    {Id = 26266538, Timestamp = 1793170810, ImageSize = 516243456,
        FunctionRVA = 0x01631900, TableRVA = 0x0D9F9E20, StepRVA = 0x01633E20, RegistrationRVA = 0x0F90B6F5},
    {Id = 26367565, Timestamp = 1793568319, ImageSize = 504082432,
        FunctionRVA = 0x01630DC0, TableRVA = 0x0DA6EE20, StepRVA = 0x01633300, RegistrationRVA = 0x0F88C5C5},
    {Id = 26936481, Timestamp = 1795633005, ImageSize = 490778624,
        FunctionRVA = 0x01633580, TableRVA = 0x0DA66E20, StepRVA = 0x01635AC0, RegistrationRVA = 0x0F8AA2C5},
}
-- EX_Max is 0xFF: 255 eight-byte entries; index 255 is outside this array.
local EntryCount = 0xFF

local function u32(address)
    local value = DerefToInt32(address)
    if value == nil then return nil end
    return value & 0xFFFFFFFF
end

local function rip(address, displacement_offset, next_offset)
    -- DerefToInt32 returns a signed displacement; retain its sign.
    local displacement = DerefToInt32(address + displacement_offset)
    if displacement == nil then return nil end
    return address + next_offset + displacement
end

local function contains(ranges, address, span)
    for _, range in ipairs(ranges) do
        if address >= range[1] and address + span <= range[2] then return true end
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
    local count = 15

    local executable, writable = {}, {}
    local first_section = nt + 24 + 0xF0
    for index = 0, count - 1 do
        local header = first_section + index * 40
        local size, start, flags = u32(header + 8), u32(header + 12), u32(header + 36)
        if size == nil or start == nil or flags == nil or start + size > build.ImageSize then return nil end
        local range = {module_base + start, module_base + start + size}
        if (flags & 0x20000000) ~= 0 and (flags & 0x40000000) ~= 0 then
            executable[#executable + 1] = range
        elseif (flags & 0xC0000000) == 0xC0000000 then
            writable[#writable + 1] = range
        end
    end
    if not contains(executable, address, 0xA8) then return nil end

    local native_table = rip(address, 0x23, 0x27)
    if native_table == nil or native_table % 8 ~= 0 or native_table - module_base ~= build.TableRVA then return nil end
    if not contains(writable, native_table, EntryCount * 8) then return nil end

    -- A separate native bytecode dispatcher agrees on the base and ABI.
    local step = module_base + build.StepRVA
    if not contains(executable, step, 0x33) then return nil end
    if u32(step + 4) ~= 0x20428B48 or u32(step + 0x23) ~= 0xC90C8B4D then return nil end
    if u32(step + 0x2B) ~= 0x48D1FF41 or rip(step, 0x0B, 0x0F) ~= native_table then return nil end

    -- Static registration for opcode 1 lies above the table: negative disp32.
    local registration = module_base + build.RegistrationRVA
    if not contains(executable, registration - 7, 14) then return nil end
    local store = u32(registration)
    if store == nil or (store & 0xFFFFFF) ~= 0x058948 then return nil end
    if rip(registration, 3, 7) ~= native_table + 8 then return nil end

    -- The mapped table may still contain valid undefined-opcode handlers during
    -- startup. Check every slot's pointer, without pretending registration ran.
    for index = 0, EntryCount - 1 do
        local slot = native_table + index * 8
        local low, high = u32(slot), u32(slot + 4)
        if low == nil or high == nil then return nil end
        local handler = (high << 32) | low
        if not contains(executable, handler, 1) then return nil end
    end

    print(string.format("[PBZ] GNatives resolved: 0x%X (255 executable entries, Steam build %d)", native_table, build.Id))
    return native_table
end
