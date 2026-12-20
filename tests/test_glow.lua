local H = ...

local BLUE = { 0.20, 0.55, 1.00 }
local TEAL = { 0.00, 0.85, 0.75 }

local function Party(extra)
    local opts = { members = { { role = "TANK", name = "Other Tank" }, { role = "DAMAGER", name = "Dps One" },
        { role = "HEALER", name = "Healer One" } } }
    for k, v in pairs(extra or {}) do opts[k] = v end
    local env = H.New(opts)
    env:Load()
    return env
end

local function Debug(env)
    env:Slash("debug")
    env.chat = {}
end

-- Red handoffs -----------------------------------------------------------------------------------

H.test("party: red turns blue when the other assigned tank is tanking it", function()
    local env = Party()
    env:AddPlate("nameplate1")
    env:SetThreat("nameplate1", 3, { player = 0, party1 = 3, party2 = 0 })
    H.ok(env:GlowIs("nameplate1", BLUE), "glow should be blue")
    local driver = env.plates.nameplate1.frame.aggroHighlight
    H.eq(driver.r, 1, "driver keeps Blizzard's red") H.eq(driver.g, 0)
end)

H.test("party: insecurely tanking co-tank (2) also counts as tanking", function()
    local env = Party()
    env:AddPlate("nameplate1")
    env:SetThreat("nameplate1", 3, { player = 1, party1 = 2 })
    H.ok(env:GlowIs("nameplate1", BLUE))
end)

H.test("raid: red turns blue when a raid tank is tanking it", function()
    local env = H.New({ raid = true, members = {
        { role = "DAMAGER" }, { role = "HEALER" }, { role = "TANK", name = "Raid Tank" }, { role = "DAMAGER" } } })
    env:Load()
    H.eq(#env.ns.tanks, 1) H.eq(env.ns.tanks[1], "raid4")
    env:AddPlate("nameplate3")
    env:SetThreat("nameplate3", 3, { player = 0, raid4 = 3, raid2 = 0 })
    H.ok(env:GlowIs("nameplate3", BLUE))
end)

H.test("raid: the player's own raid token is never counted as the other tank", function()
    local env = H.New({ raid = true, members = { { role = "DAMAGER" } } })
    env:Load()
    H.eq(#env.ns.tanks, 0)
    env:AddPlate("nameplate1")
    env:SetThreat("nameplate1", 3, { player = 3 })
    H.ok(env:GlowIs("nameplate1", H.RED))
end)

H.test("a non-tank holding aggro keeps red even with a co-tank present", function()
    local env = Party()
    Debug(env)
    env:AddPlate("nameplate1")
    env:SetThreat("nameplate1", 3, { player = 0, party1 = 0, party2 = 3 })
    env:Later()
    H.ok(env:GlowIs("nameplate1", H.RED))
    H.ok(H.contains(env.chat, "a non-tank holds aggro"), table.concat(env.chat, "\n"))
end)

H.test("a pet holding aggro keeps red", function()
    local env = Party()
    env.units.partypet2 = { name = "Wolf", role = "NONE", threat = {} }
    env:AddPlate("nameplate1")
    env:SetThreat("nameplate1", 3, { player = 0, party1 = 0, partypet2 = 3 })
    H.ok(env:GlowIs("nameplate1", H.RED))
end)

H.test("player still tanking keeps red", function()
    local env = Party()
    Debug(env)
    env:AddPlate("nameplate1")
    env:SetThreat("nameplate1", 3, { player = 2, party1 = 0 })
    env:Later()
    H.ok(env:GlowIs("nameplate1", H.RED))
    H.ok(H.contains(env.chat, "you are still tanking it"))
end)

H.test("missing or restricted threat keeps the stock color", function()
    for _, case in ipairs({
        { lead = H.SECRET, statuses = { player = 0, party1 = 3 } },
        { lead = H.ERROR, statuses = { player = 0, party1 = 3 } },
        { lead = 3, statuses = { player = H.SECRET, party1 = 3 } },
        { lead = 3, statuses = { player = 0, party1 = H.SECRET } },
        { lead = 3, statuses = { player = 0, party1 = H.ERROR } },
    }) do
        local env = Party()
        Debug(env)
        env:AddPlate("nameplate1")
        env:SetThreat("nameplate1", 3, { player = 0, party1 = 3 })
        env:Later()
        H.ok(env:GlowIs("nameplate1", BLUE), "starts blue")
        env.lead.nameplate1 = case.lead
        for u, s in pairs(case.statuses) do env.units[u].threat.nameplate1 = s end
        env.clock = env.clock + 1
        env:Fire("UNIT_THREAT_LIST_UPDATE", "nameplate1")
        env:Tick()
        H.ok(env:GlowIs("nameplate1", H.RED), "back to Blizzard's red")
        H.ok(H.contains(env.chat, "threat data missing or restricted"), table.concat(env.chat, "\n"))
    end
end)

H.test("secret role data means no tank is assumed", function()
    local env = Party()
    env.units.party1.role = H.SECRET
    env:Fire("GROUP_ROSTER_UPDATE") env:Tick()
    env:AddPlate("nameplate1")
    env:SetThreat("nameplate1", 3, { player = 0, party1 = 3 })
    H.ok(env:GlowIs("nameplate1", H.RED))
end)

H.test("two other tanks both reporting tanking is ambiguous and keeps red", function()
    local env = H.New({ members = { { role = "TANK" }, { role = "TANK" } } })
    env:Load()
    env:AddPlate("nameplate1")
    env:SetThreat("nameplate1", 3, { player = 0, party1 = 3, party2 = 2 })
    H.ok(env:GlowIs("nameplate1", H.RED))
end)

H.test("an NPC outside the group holding aggro keeps red", function()
    local env = Party()
    Debug(env)
    env:AddPlate("nameplate1")
    env:SetThreat("nameplate1", 3, { player = 0, party1 = 0 })
    env:Later()
    H.ok(env:GlowIs("nameplate1", H.RED))
    H.ok(H.contains(env.chat, "no group tank is tanking it"))
end)

-- Groups and modes where the stock warning must stay --------------------------------------------

H.test("solo, non-tank mode and single-tank groups keep stock warnings", function()
    local solo = H.New({ solo = true }) solo:Load()
    solo:AddPlate("nameplate1")
    solo:SetThreat("nameplate1", 3, { player = 0 })
    H.ok(not solo.plates.nameplate1.frame.aggroHighlightBase.shown, "Blizzard shows no glow solo")
    H.eq(solo.ns.painted[solo.plates.nameplate1.frame], nil)

    local dps = Party({ tank = false })
    dps:AddPlate("nameplate1")
    dps:SetThreat("nameplate1", 3, { player = 2, party1 = 3 })
    H.eq(dps.ns.painted[dps.plates.nameplate1.frame], nil)

    local single = H.New({ members = { { role = "DAMAGER" }, { role = "HEALER" } } }) single:Load()
    single:AddPlate("nameplate1")
    single:SetThreat("nameplate1", 3, { player = 0, party1 = 3 })
    H.ok(single:GlowIs("nameplate1", H.RED))
end)

H.test("a hidden glow is never shown or recolored", function()
    local env = Party()
    env:AddPlate("nameplate1")
    env:SetThreat("nameplate1", 0, { player = 3, party1 = 0 })
    local f = env.plates.nameplate1.frame
    H.ok(not f.aggroHighlightBase.shown) H.ok(not f.aggroHighlightAdditive.shown)
    H.eq(env.ns.painted[f], nil)
    H.eq(f.aggroHighlightBase.r, 1) H.eq(f.aggroHighlightBase.b, 1) -- untouched initial color
end)

H.test("a forbidden plate is left alone", function()
    local env = Party()
    Debug(env)
    env.plates.nameplate1 = { forbidden = true, frame = nil }
    env:Fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
    H.eq(env.ns.plates.nameplate1, nil)
    H.ok(H.contains(env.chat, "forbidden frame"))
end)

H.test("an unexpected driver color keeps the stock glow", function()
    local env = Party()
    env:AddPlate("nameplate1")
    local f = env.plates.nameplate1.frame
    env.lead.nameplate1 = 3
    env.units.player.threat.nameplate1 = 0
    env.units.party1.threat.nameplate1 = 3
    f.aggroHighlight:SetShown(true)
    f.aggroHighlight:SetVertexColor(0.5, 0, 0.5)
    f:UpdateAggroHighlight()
    H.eq(env.ns.painted[f], nil)
    H.eq(f.aggroHighlightBase.r, 0.5)
end)

-- Teal (late yellow) -----------------------------------------------------------------------------

H.test("teal when a lone co-tank is the only one above your threat", function()
    local env = Party()
    env:AddPlate("nameplate1")
    env:SetThreat("nameplate1", 1, { player = 2, party1 = 1, party2 = 0 })
    H.ok(env:GlowIs("nameplate1", TEAL))
    env:SetThreat("nameplate1", 2, { player = 2, party1 = 1, party3 = 0 })
    H.ok(env:GlowIs("nameplate1", TEAL), "orange-level lead also shows yellow stock, so teal too")
end)

H.test("yellow stays when anyone else is above your threat or data is unreadable", function()
    local cases = {
        { s = { player = 2, party1 = 1, party2 = 1 }, why = "a non-tank is above your threat" },
        { s = { player = 2, party1 = 0, party2 = 1 }, why = "a non-tank is above your threat" },
        { s = { player = 2, party1 = 1, party2 = H.SECRET }, why = "threat data missing or restricted" },
        { s = { player = 2, party1 = 1, pet = H.SECRET }, why = "threat data missing or restricted" },
        { s = { player = 2, party1 = 1, partypet3 = 1 }, why = "a non-tank is above your threat" },
        { s = { player = 3, party1 = 0 }, why = "nobody has passed your threat yet" },
        { s = { player = 3, party1 = 1 }, why = "nobody has passed your threat yet" },
        { s = { player = 2, party1 = 0 }, why = "nobody in the group is above your threat" },
    }
    for i, case in ipairs(cases) do
        local env = Party()
        env.units.pet = { name = "Imp", role = "NONE", threat = {} }
        env.units.partypet3 = { name = "Cat", role = "NONE", threat = {} }
        Debug(env)
        env:AddPlate("nameplate1")
        env:SetThreat("nameplate1", 1, case.s)
        env:Later()
        H.ok(env:GlowIs("nameplate1", H.YELLOW), "case " .. i .. " stays yellow")
        H.ok(H.contains(env.chat, case.why), "case " .. i .. ": " .. table.concat(env.chat, "\n"))
    end
end)

H.test("two tanks above your threat keeps yellow", function()
    local env = H.New({ members = { { role = "TANK" }, { role = "TANK" }, { role = "DAMAGER" } } })
    env:Load()
    Debug(env)
    env:AddPlate("nameplate1")
    env:SetThreat("nameplate1", 1, { player = 2, party1 = 1, party2 = 1, party3 = 0 })
    env:Later()
    H.ok(env:GlowIs("nameplate1", H.YELLOW))
    H.ok(H.contains(env.chat, "more than one other tank"))
end)

H.test("raid teal checks every raid member and raid pet", function()
    local env = H.New({ raid = true, members = { { role = "TANK" }, { role = "HEALER" }, { role = "DAMAGER" } } })
    env:Load()
    env:AddPlate("nameplate1")
    env:SetThreat("nameplate1", 1, { player = 2, raid2 = 1, raid3 = 0, raid4 = 0 })
    H.ok(env:GlowIs("nameplate1", TEAL))
    env.units.raidpet4 = { name = "Wolf", role = "NONE", threat = {} }
    env:SetThreat("nameplate1", 1, { player = 2, raid2 = 1, raidpet4 = 1 })
    H.ok(env:GlowIs("nameplate1", H.YELLOW))
end)

-- Restoration, reuse and Blizzard updates --------------------------------------------------------

H.test("Blizzard's own updates keep the recolor (post-hook)", function()
    local env = Party()
    env:AddPlate("nameplate1")
    env:SetThreat("nameplate1", 3, { player = 0, party1 = 3 })
    for _ = 1, 3 do env:BlizzardUpdate("nameplate1") end
    H.ok(env:GlowIs("nameplate1", BLUE))
end)

H.test("stock color returns after a role change without a Blizzard update", function()
    local env = Party()
    env:AddPlate("nameplate1")
    env:SetThreat("nameplate1", 3, { player = 0, party1 = 3 })
    H.ok(env:GlowIs("nameplate1", BLUE))
    env.units.party1.role = "DAMAGER"
    env:Fire("PLAYER_ROLES_ASSIGNED")
    H.ok(env:GlowIs("nameplate1", BLUE), "coalesced until the next frame")
    env:Tick()
    H.ok(env:GlowIs("nameplate1", H.RED))
    H.eq(env.ns.painted[env.plates.nameplate1.frame], nil)
end)

H.test("a co-tank threat change without a plate update re-evaluates on the next frame", function()
    local env = Party()
    env:AddPlate("nameplate1")
    env:SetThreat("nameplate1", 3, { player = 0, party1 = 0, party2 = 3 })
    H.ok(env:GlowIs("nameplate1", H.RED))
    env.units.party2.threat.nameplate1 = 0
    env.units.party1.threat.nameplate1 = 3
    env:Fire("UNIT_THREAT_SITUATION_UPDATE", "party1")
    env:Tick()
    H.ok(env:GlowIs("nameplate1", BLUE))
end)

H.test("leaving tank mode restores the stock color", function()
    local env = Party()
    env:AddPlate("nameplate1")
    env:SetThreat("nameplate1", 3, { player = 0, party1 = 3 })
    env.playerTank = false
    env:Fire("PLAYER_SPECIALIZATION_CHANGED", "player") env:Tick()
    H.ok(env:GlowIs("nameplate1", H.RED))
end)

H.test("plate removal restores the color and a recycled frame starts stock", function()
    local env = Party()
    env:AddPlate("nameplate1")
    env:SetThreat("nameplate1", 3, { player = 0, party1 = 3 })
    H.ok(env:GlowIs("nameplate1", BLUE))
    local f = env:RemovePlate("nameplate1")
    H.eq(env.ns.painted[f], nil)
    H.eq(f.aggroHighlightBase.r, 1) H.eq(f.aggroHighlightBase.g, 0) H.eq(f.aggroHighlightBase.b, 0)

    env.lead.nameplate2 = 3
    env.units.player.threat.nameplate2 = 2
    env:AddPlate("nameplate2", nil, f)
    H.ok(env:GlowIs("nameplate2", H.RED), "reused frame shows the new mob's stock red")
    H.eq(env.ns.plates.nameplate1, nil)
end)

H.test("a recycled frame is hooked only once", function()
    local env = Party()
    local f = env:AddPlate("nameplate1")
    local method = f.UpdateAggroHighlight
    env:RemovePlate("nameplate1")
    env:AddPlate("nameplate2", nil, f)
    H.eq(f.UpdateAggroHighlight, method)
end)

H.test("leaving the group restores the stock color", function()
    local env = Party()
    env:AddPlate("nameplate1")
    env:SetThreat("nameplate1", 3, { player = 0, party1 = 3 })
    env.inGroup = false
    env:Fire("GROUP_ROSTER_UPDATE") env:Tick()
    H.eq(env.ns.painted[env.plates.nameplate1.frame], nil)
    H.ok(env:GlowIs("nameplate1", H.RED))
end)

-- Debug mode -------------------------------------------------------------------------------------

H.test("debug is off by default and saved per character", function()
    local env = Party()
    H.eq(_G.ForeverCoTankGlowCharDB.debug, false)
    env:Slash("debug")
    H.eq(_G.ForeverCoTankGlowCharDB.debug, true)
    local again = H.New({ saved = { debug = true } })
    again:Load()
    H.eq(again.ns.db.debug, true)
end)

H.test("debug prints one line per decision change, not per update", function()
    local env = Party()
    Debug(env)
    env:AddPlate("nameplate1", { name = "Defias Thug", icon = 8 })
    env:SetThreat("nameplate1", 3, { player = 0, party1 = 3 })
    for _ = 1, 5 do env:BlizzardUpdate("nameplate1") end
    env:Later()
    for _ = 1, 5 do env:BlizzardUpdate("nameplate1") end
    env:Fire("UNIT_THREAT_LIST_UPDATE", "nameplate1") env:Later()
    local blue = 0
    for _, line in ipairs(env.chat) do if line:find("recolored blue", 1, true) then blue = blue + 1 end end
    H.eq(blue, 1, table.concat(env.chat, "\n"))
    H.ok(H.contains(env.chat, "nameplate1 {Skull} Defias Thug: recolored blue: Other Tank is tanking it"),
        table.concat(env.chat, "\n"))
end)

H.test("debug throttles rapid flips on one plate and reports the latest state later", function()
    local env = Party()
    Debug(env)
    env:AddPlate("nameplate1")
    env:SetThreat("nameplate1", 3, { player = 0, party1 = 3 })
    env:SetThreat("nameplate1", 3, { player = 2, party1 = 0 }) -- same instant: throttled
    H.ok(not H.contains(env.chat, "recolored blue"))
    H.ok(not H.contains(env.chat, "still tanking"))
    env:Tick()
    H.ok(not H.contains(env.chat, "still tanking"), "still inside the throttle window")
    env:Later() -- no Blizzard update needed: the throttled line is flushed on its own
    H.ok(H.contains(env.chat, "still tanking"))
    H.ok(not H.contains(env.chat, "recolored blue"), "the superseded state is never printed")
end)

H.test("secret mob names are left out of debug lines", function()
    local env = Party()
    Debug(env)
    env:AddPlate("nameplate1", { name = H.SECRET })
    env:SetThreat("nameplate1", 3, { player = 0, party1 = 3 })
    env:Later()
    H.ok(H.contains(env.chat, "nameplate1: recolored blue"), table.concat(env.chat, "\n"))
end)

H.test("debug never changes colors", function()
    local scenarios = {
        { lead = 3, s = { player = 0, party1 = 3 } },
        { lead = 3, s = { player = 0, party2 = 3 } },
        { lead = 1, s = { player = 2, party1 = 1 } },
        { lead = 1, s = { player = 2, party1 = 1, party2 = 1 } },
        { lead = 3, s = { player = 0, party1 = H.SECRET } },
    }
    for i, sc in ipairs(scenarios) do
        local colors = {}
        for _, debug in ipairs({ false, true }) do
            local env = Party()
            if debug then Debug(env) end
            env:AddPlate("nameplate1")
            env:SetThreat("nameplate1", sc.lead, sc.s)
            env:Later()
            colors[debug] = { env:Glow("nameplate1") }
            if debug then H.ok(#env.chat > 0, "debug printed a reason") end
        end
        for k = 1, 3 do H.eq(colors[true][k], colors[false][k], "scenario " .. i) end
    end
end)

-- Slash command ----------------------------------------------------------------------------------

H.test("/cotankglow shows status", function()
    local env = Party()
    env:AddPlate("nameplate1")
    env:Slash("")
    H.ok(H.contains(env.chat, "Debug off"), table.concat(env.chat, "\n"))
    H.ok(H.contains(env.chat, "Other assigned tanks: Other Tank"))
    H.ok(H.contains(env.chat, "Enemy plates tracked: 1"))
    H.eq(_G.SLASH_FOREVERCOTANKGLOW1, "/cotankglow")
end)

H.test("/cotankglow debug toggles on and off", function()
    local env = Party()
    env:Slash("debug")
    H.ok(H.contains(env.chat, "debug on"))
    env:Slash("DEBUG")
    H.ok(H.contains(env.chat, "debug off"))
    H.eq(env.ns.db.debug, false)
    env:Slash("nonsense")
    H.ok(H.contains(env.chat, "/cotankglow debug toggles"))
end)

H.test("status reports the packaged .toc version", function()
    local env = H.New({ tocVersion = "0.1.7" })
    env:Load()
    env:Slash("status")
    H.ok(H.contains(env.chat, "v0.1.7."), table.concat(env.chat, "\n"))
    local plain = Party()
    plain:Slash("")
    H.ok(H.contains(plain.chat, "v" .. plain.ns.VERSION .. "."))
end)
