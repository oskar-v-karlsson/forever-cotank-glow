-- Test harness for Forever Co-Tank Glow: a fake WoW: Forever client with just enough of the unit,
-- threat, nameplate and frame APIs to load ForeverCoTankGlow/Glow.lua and drive it like the game.
local H = { failures = 0, passed = 0, current = nil }

H.ROOT = "ForeverCoTankGlow/"
H.ADDON_FILES = { "Glow.lua" }

function H.test(name, fn)
    local ok, err = xpcall(fn, debug.traceback)
    if ok then
        H.passed = H.passed + 1
    else
        H.failures = H.failures + 1
        print("FAIL " .. (H.current or "") .. " :: " .. name .. "\n" .. tostring(err))
    end
end

local function fmt(v) return type(v) == "string" and string.format("%q", v) or tostring(v) end

function H.eq(actual, expected, msg)
    if actual ~= expected then
        error((msg and msg .. ": " or "") .. "expected " .. fmt(expected) .. ", got " .. fmt(actual), 2)
    end
end

function H.ok(v, msg)
    if not v then error(msg or "expected truthy value", 2) end
end

function H.contains(list, needle)
    for _, line in ipairs(list) do
        if tostring(line):find(needle, 1, true) then return true end
    end
    return false
end

-- Values a restricted API returns. issecretvalue() reports them; comparing them is a test failure.
H.SECRET = setmetatable({}, {
    __lt = function() error("compared a secret value") end,
    __le = function() error("compared a secret value") end,
    __eq = function() error("compared a secret value") end,
    __tostring = function() return "<secret>" end,
})
H.ERROR = {} -- the API raises an error

H.RED = { 1, 0, 0 }
H.YELLOW = { 1, 1, 0.47 }

local function Color(rgb)
    return { GetRGB = function() return rgb[1], rgb[2], rgb[3] end, GetRGBA = function() return rgb[1], rgb[2], rgb[3], 1 end }
end

local function Texture(shown)
    local t = { r = 1, g = 1, b = 1, shown = shown or false }
    function t:SetVertexColor(r, g, b) self.r, self.g, self.b = r, g, b end
    function t:GetVertexColor() return self.r, self.g, self.b, 1 end
    function t:IsShown() return self.shown end
    function t:SetShown(v) self.shown = v and true or false end
    return t
end

-- A nameplate unit frame laid out like Blizzard_NamePlates.xml: a hidden driver texture that
-- CompactUnitFrame colors, and two visible glow textures that the mixin's UpdateAggroHighlight syncs.
local function UnitFrame()
    local f = {
        aggroHighlight = Texture(false),
        aggroHighlightBase = Texture(false),
        aggroHighlightAdditive = Texture(false),
        optionTable = { usePlayerForAggroHighlightThreat = true },
    }
    function f:UpdateAggroHighlight()
        local shown = self.aggroHighlight:IsShown()
        self.aggroHighlightBase:SetShown(shown)
        self.aggroHighlightAdditive:SetShown(shown)
        if shown then
            local r, g, b = self.aggroHighlight:GetVertexColor()
            self.aggroHighlightBase:SetVertexColor(r, g, b)
            self.aggroHighlightAdditive:SetVertexColor(r, g, b)
        end
    end
    function f:IsForbidden() return false end
    return f
end

-- A fresh client and addon. opts: raid (bool), tank (player effectively tank), members: list of
-- { role = "TANK"/"DAMAGER"/"HEALER", name = ... } for party1.. or raid tokens.
function H.New(opts)
    opts = opts or {}
    local env = {
        units = {}, lead = {}, plates = {}, clock = 100, chat = {}, frames = {},
        inGroup = opts.solo ~= true, raid = opts.raid or false, playerTank = opts.tank ~= false,
        saved = opts.saved,
    }
    env.units.player = { name = "Me", role = opts.tank ~= false and "TANK" or "DAMAGER", threat = {} }

    local members = opts.members or {}
    if env.raid then
        -- The player is raid1; the others follow.
        env.units.raid1 = env.units.player
        for i, m in ipairs(members) do
            env.units["raid" .. (i + 1)] = { name = m.name or ("Raider" .. i), role = m.role, threat = {} }
        end
        env.numMembers = #members + 1
    else
        for i, m in ipairs(members) do
            env.units["party" .. i] = { name = m.name or ("Member" .. i), role = m.role, threat = {} }
        end
        env.numMembers = #members
    end

    local function Read(v)
        if v == H.ERROR then error("restricted") end
        return v
    end

    _G.issecretvalue = function(v) return v == H.SECRET end
    _G.issecure = function() return false end
    _G.GetTime = function() return env.clock end
    _G.IsInGroup = function() return env.inGroup end
    _G.IsInRaid = function() return env.inGroup and env.raid end
    _G.GetNumGroupMembers = function() return env.inGroup and (env.raid and env.numMembers or env.numMembers + 1) or 0 end
    _G.GetNumSubgroupMembers = function() return env.inGroup and not env.raid and env.numMembers or 0 end
    _G.UnitExists = function(u) return env.units[u] ~= nil end
    _G.UnitIsUnit = function(a, b) return env.units[a] ~= nil and env.units[a] == env.units[b] end
    _G.UnitName = function(u)
        local unit = env.units[u]
        if unit then return Read(unit.name) end
        local mob = env.plates[u]
        if mob then return Read(mob.name) end
    end
    _G.UnitGroupRolesAssigned = function(u)
        local unit = env.units[u]
        return unit and Read(unit.role) or "NONE"
    end
    _G.PlayerUtil = { IsPlayerEffectivelyTank = function() return env.playerTank end }
    _G.UnitThreatSituation = function(u, mob)
        local unit = env.units[u]
        if not unit then return nil end
        return Read(unit.threat[mob])
    end
    _G.UnitThreatLeadSituation = function(u, mob)
        assert(u == "player")
        return Read(env.lead[mob])
    end
    _G.GetRaidTargetIndex = function(u) local mob = env.plates[u] return mob and mob.icon end
    _G.HIGH_THREAT_COLOR = Color(H.RED)
    _G.GAINING_THREAT_COLOR = Color(H.YELLOW)
    _G.hooksecurefunc = function(t, name, hook)
        local orig = t[name]
        t[name] = function(...)
            local r = { orig(...) }
            hook(...)
            return unpack(r)
        end
    end
    _G.C_NamePlate = {
        GetNamePlateForUnit = function(u)
            local mob = env.plates[u]
            if not mob or mob.forbidden then return nil end
            return { UnitFrame = mob.frame }
        end,
    }
    _G.DEFAULT_CHAT_FRAME = { AddMessage = function(_, msg) env.chat[#env.chat + 1] = msg end }
    _G.C_AddOns = { GetAddOnMetadata = function(name, key)
        if name == "ForeverCoTankGlow" and key == "Version" then return opts.tocVersion end
    end }
    _G.SlashCmdList = {}
    _G.SLASH_FOREVERCOTANKGLOW1 = nil
    _G.ForeverCoTankGlowCharDB = env.saved
    _G.CreateFrame = function()
        local f = { scripts = {}, registered = {} }
        function f:RegisterEvent(e) self.registered[e] = true end
        function f:SetScript(name, fn) self.scripts[name] = fn end
        env.frames[#env.frames + 1] = f
        env.eventFrame = env.eventFrame or f
        return f
    end

    local ns = {}
    for _, file in ipairs(H.ADDON_FILES) do
        local chunk = assert(loadfile(H.ROOT .. file))
        chunk("ForeverCoTankGlow", ns)
    end
    env.ns = ns

    function env:Fire(event, ...)
        local f = self.eventFrame
        f.scripts.OnEvent(f, event, ...)
    end

    -- Runs every OnUpdate script once, as the next frame would.
    function env:Tick()
        for _, f in ipairs(self.frames) do
            local fn = f.scripts.OnUpdate
            if fn then fn(f, 0.016) end
        end
    end

    -- A second later, next frame.
    function env:Later()
        self.clock = self.clock + 1
        self:Tick()
    end

    function env:Load()
        self:Fire("ADDON_LOADED", "ForeverCoTankGlow")
        self:Fire("PLAYER_ENTERING_WORLD")
        self:Tick()
    end

    -- CompactUnitFrame_UpdateAggroHighlight for an enemy plate, from the Forever UI source.
    function env:BlizzardUpdate(token)
        local mob = self.plates[token]
        local f = mob.frame
        local status
        if self.inGroup then
            if self.playerTank then
                status = self.lead[token]
            else
                status = self.units.player.threat[token]
            end
        end
        if status == H.SECRET or status == H.ERROR then status = nil end
        local show = status ~= nil and status > 0
        f.aggroHighlight:SetShown(show)
        if show then
            local c = status == 3 and H.RED or H.YELLOW
            f.aggroHighlight:SetVertexColor(c[1], c[2], c[3])
        end
        f:UpdateAggroHighlight()
    end

    -- A hostile mob gets a nameplate. frame: reuse a recycled unit frame.
    function env:AddPlate(token, mob, frame)
        mob = mob or {}
        mob.frame = frame or mob.frame or UnitFrame()
        mob.frame.unit = token
        self.plates[token] = mob
        self:BlizzardUpdate(token)
        self:Fire("NAME_PLATE_UNIT_ADDED", token)
        return mob.frame
    end

    function env:RemovePlate(token)
        self:Fire("NAME_PLATE_UNIT_REMOVED", token)
        local mob = self.plates[token]
        self.plates[token] = nil
        mob.frame.aggroHighlight:SetShown(false)
        return mob.frame
    end

    -- Sets threat on a mob: lead = the player's UnitThreatLeadSituation; statuses = token -> status.
    function env:SetThreat(token, lead, statuses)
        self.lead[token] = lead
        for _, data in pairs(self.units) do data.threat[token] = nil end
        for u, s in pairs(statuses or {}) do self.units[u].threat[token] = s end
        if self.plates[token] then self:BlizzardUpdate(token) end
    end

    function env:Glow(token)
        local t = self.plates[token].frame.aggroHighlightBase
        return t.r, t.g, t.b
    end

    function env:GlowIs(token, rgb)
        local r, g, b = self:Glow(token)
        local add = self.plates[token].frame.aggroHighlightAdditive
        return math.abs(r - rgb[1]) < 1e-6 and math.abs(g - rgb[2]) < 1e-6 and math.abs(b - rgb[3]) < 1e-6
            and add.r == r and add.g == g and add.b == b
    end

    function env:Slash(msg) _G.SlashCmdList.FOREVERCOTANKGLOW(msg) end

    return env
end

return H
