--[[
  Forever Co-Tank Glow

  Blizzard's enemy nameplates show tanks a progressive aggro glow above the health bar: yellow while
  another unit is closing in on their threat lead, red once they are no longer first on threat
  (CompactUnitFrame: UnitThreatLeadSituation("player", plate) -> 1/2 yellow, 3 red).

  With two tanks, red and yellow often only mean "the other tank has it" or "the other tank is
  taking it". This addon recolors that same glow, and nothing else:

    blue  red glow, and you are no longer tanking the mob, and exactly one other group member
          assigned TANK reports tanking it (UnitThreatSituation >= 2).
    teal  yellow glow, and you are tanking it insecurely (UnitThreatSituation 2), and exactly one
          other assigned tank has more threat than you (1), and every other group member and
          group pet has a readable value that is not 1.

  Anything missing, secret, ambiguous or unknown leaves Blizzard's color untouched. The addon
  post-hooks the plate's UpdateAggroHighlight (it never replaces Blizzard code), recolors only the
  two visible glow textures, and puts Blizzard's color back when its reason goes away.
]]

local ADDON_NAME, ns = ...
ns = ns or {}

ns.VERSION = "0.1.0"
ns.COLORS = {
    blue = { 0.20, 0.55, 1.00 },
    teal = { 0.00, 0.85, 0.75 },
}
ns.DEBUG_THROTTLE = 0.5 -- seconds between two debug lines for the same plate

local PREFIX = "|cff4da6ffCo-Tank Glow|r: "

----------------------------------------------------------------------------
-- Secret-safe readers. Forever returns "secret" values for restricted data; an addon may not
-- compare them, so anything secret, errored or of the wrong type counts as unreadable.
----------------------------------------------------------------------------
local function IsSecret(v)
    local check = issecretvalue
    if v == nil or type(check) ~= "function" then return false end
    local ok, secret = pcall(check, v)
    return not ok or secret == true
end
ns.IsSecret = IsSecret

-- -> value, readable
local function Safe(fn, ...)
    if type(fn) ~= "function" then return nil, false end
    local ok, result = pcall(fn, ...)
    if not ok or IsSecret(result) then return nil, false end
    return result, true
end
ns.Safe = Safe

-- UnitThreatSituation(unit, mob) -> status (0-3, or nil when not on the threat table), readable
local function Threat(unit, mob)
    local s, ok = Safe(UnitThreatSituation, unit, mob)
    if not ok or (s ~= nil and type(s) ~= "number") then return nil, false end
    return s, true
end

local function Exists(unit)
    return Safe(UnitExists, unit) == true
end

local function IsPlayerUnit(unit)
    return Safe(UnitIsUnit, unit, "player") == true
end

local function UnitLabel(unit)
    local name = Safe(UnitName, unit)
    if type(name) == "string" and name ~= "" then return name end
    return unit
end

----------------------------------------------------------------------------
-- Roster: other members assigned TANK, and every other member and pet (for the teal check).
----------------------------------------------------------------------------
ns.tanks = {}      -- unit tokens of other group members whose assigned role is TANK
ns.others = {}     -- unit tokens of other group members and all group pets, tanks excluded
ns.rosterDirty = true

function ns.InGroup()
    return Safe(IsInGroup) == true
end

function ns.PlayerIsTank()
    -- Match Blizzard's own choice of tank or DPS threat display.
    local util = PlayerUtil
    if type(util) == "table" and type(util.IsPlayerEffectivelyTank) == "function" then
        local isTank, ok = Safe(util.IsPlayerEffectivelyTank)
        return ok and isTank == true
    end
    return Safe(UnitGroupRolesAssigned, "player") == "TANK"
end

function ns.RebuildRoster()
    local tanks, others = {}, {}
    local members, pets = {}, {}
    if Safe(IsInRaid) == true then
        local n = Safe(GetNumGroupMembers) or 0
        for i = 1, n do
            members[#members + 1] = "raid" .. i
            pets[#pets + 1] = "raidpet" .. i
        end
    elseif ns.InGroup() then
        local n = Safe(GetNumSubgroupMembers) or 0
        for i = 1, n do
            members[#members + 1] = "party" .. i
            pets[#pets + 1] = "partypet" .. i
        end
        pets[#pets + 1] = "pet"
    end
    for _, unit in ipairs(members) do
        if Exists(unit) and not IsPlayerUnit(unit) then
            if Safe(UnitGroupRolesAssigned, unit) == "TANK" then
                tanks[#tanks + 1] = unit
            else
                others[#others + 1] = unit
            end
        end
    end
    -- Pets come and go without a roster update: keep every token and check UnitExists when used.
    for _, unit in ipairs(pets) do others[#others + 1] = unit end
    ns.tanks, ns.others = tanks, others
    ns.rosterDirty = false
end

----------------------------------------------------------------------------
-- Decision
----------------------------------------------------------------------------
-- key -> debug text. Keys starting with "keep" leave Blizzard's color.
ns.REASONS = {
    blue = "recolored blue: %s is tanking it",
    teal = "recolored teal: %s is the only one above your threat",
    keepSolo = "kept stock: not in a party or raid",
    keepNotTank = "kept stock: you are not in tank mode",
    keepGlowOff = "kept stock: glow not active",
    keepForbidden = "kept stock: forbidden frame",
    keepRestricted = "kept stock: threat data missing or restricted",
    keepColor = "kept stock: glow color not recognised",
    keepStillTanking = "kept red: you are still tanking it",
    keepNoTank = "kept stock: no other assigned tank in the group",
    keepNonTank = "kept red: a non-tank holds aggro",
    keepNoHolder = "kept red: no group tank is tanking it",
    keepMultiTank = "kept stock: more than one other tank, ambiguous",
    keepEarlyYellow = "kept yellow: nobody has passed your threat yet",
    keepNonTankAbove = "kept yellow: a non-tank is above your threat",
    keepNoChallenger = "kept yellow: nobody in the group is above your threat",
    keepNotTanking = "kept yellow: you are not tanking it",
}

local function Near(a, b) return math.abs(a - b) < 0.02 end

-- Blizzard colors the hidden driver texture with HIGH_THREAT_COLOR (red) or GAINING_THREAT_COLOR
-- (yellow). When both colors are readable and the driver has neither, something else colored it.
local function DriverColorMatches(frame, lead)
    local color = lead == 3 and HIGH_THREAT_COLOR or GAINING_THREAT_COLOR
    if type(color) ~= "table" or type(color.GetRGB) ~= "function" then return true end
    local ok, er, eg, eb = pcall(color.GetRGB, color)
    if not ok or type(er) ~= "number" or IsSecret(er) or IsSecret(eg) or IsSecret(eb) then return true end
    local driver = frame.aggroHighlight
    local ok2, r, g, b = pcall(driver.GetVertexColor, driver)
    if not ok2 or type(r) ~= "number" or IsSecret(r) or IsSecret(g) or IsSecret(b) then return true end
    return Near(r, er) and Near(g, eg) and Near(b, eb)
end

-- Red glow: is exactly one other assigned tank tanking it, and the player not?
local function DecideRed(unit)
    local mine, ok = Threat("player", unit)
    if not ok then return nil, "keepRestricted" end
    if mine and mine >= 2 then return nil, "keepStillTanking" end
    if #ns.tanks == 0 then return nil, "keepNoTank" end

    local holder, holders, unreadable = nil, 0, false
    for _, tank in ipairs(ns.tanks) do
        if Exists(tank) then
            local s, readable = Threat(tank, unit)
            if not readable then
                unreadable = true
            elseif s and s >= 2 then
                holders = holders + 1
                holder = tank
            end
        end
    end
    if unreadable then return nil, "keepRestricted" end
    if holders == 1 then return "blue", "blue", holder end
    if holders > 1 then return nil, "keepMultiTank" end

    for _, other in ipairs(ns.others) do
        if Exists(other) then
            local s, readable = Threat(other, unit)
            if readable and s and s >= 2 then return nil, "keepNonTank" end
        end
    end
    return nil, "keepNoHolder"
end

-- Yellow glow: has exactly one other assigned tank (and nobody else in the group) passed the
-- player's threat? Before anyone passes it the challenger is unknown and yellow stays.
local function DecideYellow(unit)
    local mine, ok = Threat("player", unit)
    if not ok then return nil, "keepRestricted" end
    if mine == 3 then return nil, "keepEarlyYellow" end
    if mine ~= 2 then return nil, "keepNotTanking" end
    if #ns.tanks == 0 then return nil, "keepNoTank" end

    local above, aboveCount, unreadable, nonTankAbove = nil, 0, false, false
    for _, tank in ipairs(ns.tanks) do
        if Exists(tank) then
            local s, readable = Threat(tank, unit)
            if not readable then
                unreadable = true
            elseif s == 1 then
                aboveCount = aboveCount + 1
                above = tank
            end
        end
    end
    for _, other in ipairs(ns.others) do
        if Exists(other) then
            local s, readable = Threat(other, unit)
            if not readable then
                unreadable = true
            elseif s == 1 then
                nonTankAbove = true
            end
        end
    end
    if unreadable then return nil, "keepRestricted" end
    if nonTankAbove then return nil, "keepNonTankAbove" end
    if aboveCount > 1 then return nil, "keepMultiTank" end
    if aboveCount == 1 then return "teal", "teal", above end
    return nil, "keepNoChallenger"
end

-- -> color key or nil, reason key, tank unit token. reason nil: not a plate this addon handles.
function ns.Decide(frame, unit)
    if type(unit) ~= "string" or not unit:match("^nameplate%d+$") then return nil, nil end
    if frame.explicitThreatSituation ~= nil then return nil, nil end -- options preview plate
    local opts = frame.optionTable
    if type(opts) == "table" and opts.usePlayerForAggroHighlightThreat == false then return nil, nil end
    if not ns.InGroup() then return nil, "keepSolo" end
    if not ns.PlayerIsTank() then return nil, "keepNotTank" end

    local driver = frame.aggroHighlight
    if not driver or Safe(driver.IsShown, driver) ~= true then return nil, "keepGlowOff" end

    local lead, ok = Safe(UnitThreatLeadSituation, "player", unit)
    if not ok or type(lead) ~= "number" then return nil, "keepRestricted" end
    if lead ~= 1 and lead ~= 2 and lead ~= 3 then return nil, "keepGlowOff" end
    if not DriverColorMatches(frame, lead) then return nil, "keepColor" end

    if ns.rosterDirty then ns.RebuildRoster() end
    if lead == 3 then return DecideRed(unit) end
    return DecideYellow(unit)
end

----------------------------------------------------------------------------
-- Painting
----------------------------------------------------------------------------
ns.painted = setmetatable({}, { __mode = "k" }) -- frame -> "blue"/"teal" while recolored

local function SetGlowColor(frame, r, g, b)
    for _, key in ipairs({ "aggroHighlightBase", "aggroHighlightAdditive" }) do
        local tex = frame[key]
        if tex and tex.SetVertexColor then pcall(tex.SetVertexColor, tex, r, g, b) end
    end
end

-- Put Blizzard's color back: it lives on the hidden driver texture, which this addon never touches.
function ns.Restore(frame)
    if not ns.painted[frame] then return end
    ns.painted[frame] = nil
    local driver = frame.aggroHighlight
    if not driver then return end
    local ok, r, g, b = pcall(driver.GetVertexColor, driver)
    if ok and type(r) == "number" and not IsSecret(r) and not IsSecret(g) and not IsSecret(b) then
        SetGlowColor(frame, r, g, b)
    end
end

function ns.IsForbidden(frame)
    if type(frame.IsForbidden) ~= "function" then return false end
    local forbidden, ok = Safe(frame.IsForbidden, frame)
    return not ok or forbidden == true
end

function ns.Apply(frame, unit)
    if not frame then return end
    if ns.IsForbidden(frame) then
        ns.Report(unit, "keepForbidden")
        return
    end
    unit = unit or frame.unit
    local kind, reason, tank = ns.Decide(frame, unit)
    if kind then
        local c = ns.COLORS[kind]
        SetGlowColor(frame, c[1], c[2], c[3])
        ns.painted[frame] = kind
    else
        ns.Restore(frame)
    end
    if reason then ns.Report(unit, reason, tank) end
end

----------------------------------------------------------------------------
-- Debug: one line per plate when its decision changes. Never affects coloring.
----------------------------------------------------------------------------
ns.debugLast = {} -- unit -> { key = reason key + tank, at = time, pending = throttled report }

function ns.Print(msg)
    local frame = DEFAULT_CHAT_FRAME
    if frame and frame.AddMessage then frame:AddMessage(PREFIX .. msg) else print(PREFIX .. msg) end
end

local function Now()
    return Safe(GetTime) or 0
end

local RAID_ICONS = { "Star", "Circle", "Diamond", "Triangle", "Moon", "Square", "Cross", "Skull" }

function ns.Report(unit, reason, tank)
    pcall(function()
        local db = ns.db
        if not db or not db.debug or type(unit) ~= "string" then return end
        local key = reason .. ":" .. tostring(tank)
        local last = ns.debugLast[unit]
        if last and last.key == key then
            last.pending = nil
            return
        end
        local now = Now()
        if last and now - last.at < ns.DEBUG_THROTTLE then
            last.pending = { reason = reason, tank = tank } -- printed once the throttle window ends
            ns.ScheduleDebug()
            return
        end
        ns.debugLast[unit] = { key = key, at = now }

        local label = unit
        local icon = Safe(GetRaidTargetIndex, unit)
        if type(icon) == "number" and RAID_ICONS[icon] then label = label .. " {" .. RAID_ICONS[icon] .. "}" end
        local name = Safe(UnitName, unit)
        if type(name) == "string" and name ~= "" then label = label .. " " .. name end
        local text = ns.REASONS[reason] or reason
        if tank then text = text:format(UnitLabel(tank)) end
        ns.Print(label .. ": " .. text)
    end)
end

local function FlushDebug(frame)
    local now, waiting = Now(), false
    for unit, last in pairs(ns.debugLast) do
        local p = last.pending
        if p then
            if now - last.at >= ns.DEBUG_THROTTLE then
                last.pending = nil
                ns.Report(unit, p.reason, p.tank)
            else
                waiting = true
            end
        end
    end
    if not waiting then frame:SetScript("OnUpdate", nil) end
end

function ns.ScheduleDebug()
    if type(CreateFrame) ~= "function" then return end
    ns.debugFrame = ns.debugFrame or CreateFrame("Frame")
    ns.debugFrame:SetScript("OnUpdate", FlushDebug)
end

----------------------------------------------------------------------------
-- Nameplate wiring
----------------------------------------------------------------------------
ns.hooked = setmetatable({}, { __mode = "k" })
ns.plates = {} -- unit token -> unit frame

local function OnUpdateAggroHighlight(frame)
    ns.Apply(frame, frame.unit)
end

function ns.FrameForUnit(unit)
    local api = C_NamePlate
    if type(api) ~= "table" or type(api.GetNamePlateForUnit) ~= "function" then return nil end
    local plate = Safe(api.GetNamePlateForUnit, unit, Safe(issecure) == true)
    local frame = plate and plate.UnitFrame
    if not frame or ns.IsForbidden(frame) then return nil end
    return frame
end

function ns.Track(unit)
    local frame = ns.FrameForUnit(unit)
    if not frame then
        ns.Report(unit, "keepForbidden")
        return
    end
    if not ns.hooked[frame] and type(frame.UpdateAggroHighlight) == "function" then
        -- Post-hook: Blizzard's method runs first and syncs its own color, then this recolors.
        hooksecurefunc(frame, "UpdateAggroHighlight", OnUpdateAggroHighlight)
        ns.hooked[frame] = true
    end
    ns.plates[unit] = frame
    ns.Apply(frame, unit)
end

function ns.Untrack(unit)
    local frame = ns.plates[unit]
    ns.plates[unit] = nil
    ns.debugLast[unit] = nil
    if frame then ns.Restore(frame) end
end

function ns.UpdateAll()
    for unit, frame in pairs(ns.plates) do ns.Apply(frame, unit) end
end

----------------------------------------------------------------------------
-- Slash command and saved settings
----------------------------------------------------------------------------
function ns.InitDB(saved)
    if type(saved) ~= "table" then saved = {} end
    if saved.debug == nil then saved.debug = false end
    ns.db = saved
    return saved
end

-- The release zip writes its version into the .toc; ns.VERSION is the repo's base version.
function ns.Version()
    local api = C_AddOns
    local get = type(api) == "table" and api.GetAddOnMetadata or GetAddOnMetadata
    local v = Safe(get, ADDON_NAME, "Version")
    return type(v) == "string" and v ~= "" and v or ns.VERSION
end

function ns.Status()
    if ns.rosterDirty then ns.RebuildRoster() end
    local names = {}
    for _, tank in ipairs(ns.tanks) do names[#names + 1] = UnitLabel(tank) end
    local plates = 0
    for _ in pairs(ns.plates) do plates = plates + 1 end
    ns.Print(("v%s. Debug %s. Tank mode: %s. In group: %s. Other assigned tanks: %s. Enemy plates tracked: %d.")
        :format(ns.Version(), ns.db.debug and "on" or "off", ns.PlayerIsTank() and "yes" or "no",
            ns.InGroup() and "yes" or "no", #names > 0 and table.concat(names, ", ") or "none", plates))
end

function ns.Slash(msg)
    local cmd = (msg or ""):lower():match("^%s*(%S*)")
    if cmd == "debug" then
        ns.db.debug = not ns.db.debug
        ns.debugLast = {}
        ns.Print("debug " .. (ns.db.debug and "on: one line per nameplate when its glow decision changes." or "off."))
        if ns.db.debug then ns.UpdateAll() end
    elseif cmd == "" or cmd == "status" then
        ns.Status()
    else
        ns.Print("/cotankglow shows status, /cotankglow debug toggles the debug chat lines.")
    end
end

----------------------------------------------------------------------------
-- Events. Roster and group threat changes are coalesced into one update on the next frame.
----------------------------------------------------------------------------
ns.pending = false

local function Schedule(roster)
    if roster then ns.rosterDirty = true end
    if not ns.pending and ns.eventFrame then
        ns.pending = true
        ns.eventFrame:SetScript("OnUpdate", ns.Flush)
    end
end

function ns.Flush()
    ns.pending = false
    if ns.eventFrame then ns.eventFrame:SetScript("OnUpdate", nil) end
    if ns.rosterDirty then ns.RebuildRoster() end
    ns.UpdateAll()
end

local ROSTER_EVENTS = {
    GROUP_ROSTER_UPDATE = true, PLAYER_ROLES_ASSIGNED = true, PLAYER_SPECIALIZATION_CHANGED = true,
    ACTIVE_TALENT_GROUP_CHANGED = true, PLAYER_ENTERING_WORLD = true, UNIT_PET = true,
}

function ns.OnEvent(_, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 == ADDON_NAME then
            ForeverCoTankGlowCharDB = ns.InitDB(ForeverCoTankGlowCharDB)
        end
    elseif event == "NAME_PLATE_UNIT_ADDED" then
        if ns.rosterDirty then ns.RebuildRoster() end
        ns.Track(arg1)
    elseif event == "NAME_PLATE_UNIT_REMOVED" then
        ns.Untrack(arg1)
    elseif ROSTER_EVENTS[event] then
        Schedule(true)
    elseif event == "UNIT_THREAT_SITUATION_UPDATE" or event == "UNIT_THREAT_LIST_UPDATE" then
        -- A co-tank's threat can change without Blizzard updating this plate.
        Schedule(false)
    end
end

function ns.Init()
    ns.InitDB(nil)
    if type(CreateFrame) ~= "function" then return end
    local f = CreateFrame("Frame")
    ns.eventFrame = f
    for _, event in ipairs({
        "ADDON_LOADED", "NAME_PLATE_UNIT_ADDED", "NAME_PLATE_UNIT_REMOVED", "GROUP_ROSTER_UPDATE",
        "PLAYER_ROLES_ASSIGNED", "PLAYER_SPECIALIZATION_CHANGED", "ACTIVE_TALENT_GROUP_CHANGED",
        "PLAYER_ENTERING_WORLD", "UNIT_PET", "UNIT_THREAT_SITUATION_UPDATE", "UNIT_THREAT_LIST_UPDATE",
    }) do
        pcall(f.RegisterEvent, f, event)
    end
    f:SetScript("OnEvent", ns.OnEvent)

    SLASH_FOREVERCOTANKGLOW1 = "/cotankglow"
    SlashCmdList = SlashCmdList or {}
    SlashCmdList.FOREVERCOTANKGLOW = ns.Slash
end

ns.Init()
