local ADDON_NAME = ...

-- Global SavedVariables table (declared in .toc)
HardcoreStatsDB = HardcoreStatsDB or {}

------------------------------------------------------------
-- CHARACTER KEY + STATS DATA
------------------------------------------------------------
local charKey   -- "Name-Realm"
local charDB    -- per-character table

local stats = {
    lowestHPPercent         = 100,  -- lifetime (per character)
    lowestHPPercentSession  = 100,  -- resets each login/reload
    enemiesSlain            = 0,
    totalJumps              = 0,
    highestCrit             = 0,
}

------------------------------------------------------------
-- MAIN UI FRAME (minimal, semi-transparent)
------------------------------------------------------------
local frame = CreateFrame("Frame", "HardcoreStatsFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
frame:SetSize(180, 135)
frame:SetPoint("CENTER")

if frame.SetBackdrop then
    frame:SetBackdrop({
        bgFile   = "Interface/Tooltips/UI-Tooltip-Background",
        edgeFile = nil,
        tile     = true,
        tileSize = 16,
        edgeSize = 0,
        insets   = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    frame:SetBackdropColor(0, 0, 0, 0.45)
end

frame:SetMovable(true)
frame:EnableMouse(true)
frame:RegisterForDrag("LeftButton")
frame:SetScript("OnDragStart", frame.StartMoving)
frame:SetScript("OnDragStop", frame.StopMovingOrSizing)

------------------------------------------------------------
-- FONTS
------------------------------------------------------------
local labelFont = "GameFontNormal"
local valueFont = "GameFontHighlight"

local function CreateRow(key, label, order)
    local yOffset = -12 - (order - 1) * 20

    local labelFS = frame:CreateFontString(nil, "OVERLAY", labelFont)
    labelFS:SetPoint("TOPLEFT", 8, yOffset)
    labelFS:SetText(label .. ":")

    local valueFS = frame:CreateFontString(nil, "OVERLAY", valueFont)
    valueFS:SetPoint("LEFT", labelFS, "RIGHT", 4, 0)
    valueFS:SetText("0")

    frame[key] = valueFS
end

-- Rows
CreateRow("levelText",           "Level",         1)
CreateRow("lowestHPText",        "Lowest HP",     2)
CreateRow("sessionLowHPText",    "Session Low",   3)
CreateRow("killsText",           "Enemies slain", 4)
CreateRow("jumpsText",           "Jumps",         5)
CreateRow("critText",            "Highest Crit",  6)

------------------------------------------------------------
-- UPDATE HELPERS
------------------------------------------------------------
local function UpdateLevelText()
    if frame.levelText then
        frame.levelText:SetText(UnitLevel("player") or "?")
    end
end

local function UpdateLowestHPText()
    if frame.lowestHPText then
        frame.lowestHPText:SetText((stats.lowestHPPercent or 100) .. "%")
    end
end

local function UpdateSessionLowHPText()
    if frame.sessionLowHPText then
        frame.sessionLowHPText:SetText((stats.lowestHPPercentSession or 100) .. "%")
    end
end

local function UpdateKillsText()
    if frame.killsText then
        frame.killsText:SetText(stats.enemiesSlain or 0)
    end
end

local function UpdateJumpsText()
    if frame.jumpsText then
        frame.jumpsText:SetText(stats.totalJumps or 0)
    end
end

local function UpdateCritText()
    if frame.critText then
        frame.critText:SetText(stats.highestCrit or 0)
    end
end

local function UpdateAllTexts()
    UpdateLevelText()
    UpdateLowestHPText()
    UpdateSessionLowHPText()
    UpdateKillsText()
    UpdateJumpsText()
    UpdateCritText()
end

------------------------------------------------------------
-- LOGIC: LOWEST HP (LIFETIME + SESSION)
------------------------------------------------------------
local function CheckLowestHP()
    local hp = UnitHealth("player")
    local maxHP = UnitHealthMax("player")
    if maxHP and maxHP > 0 then
        local perc = math.floor((hp / maxHP) * 100 + 0.5)

        if perc < (stats.lowestHPPercentSession or 100) then
            stats.lowestHPPercentSession = perc
            UpdateSessionLowHPText()
        end

        if perc < (stats.lowestHPPercent or 100) then
            stats.lowestHPPercent = perc
            UpdateLowestHPText()
        end
    end
end

------------------------------------------------------------
-- LOGIC: ENEMIES SLAIN + HIGHEST CRIT
------------------------------------------------------------
local function HandleCombatLog()
    local timestamp, subevent, hideCaster,
          sourceGUID, sourceName, sourceFlags, sourceRaidFlags,
          destGUID, destName, destFlags, destRaidFlags,
          p12, p13, p14, p15, p16, p17, p18, p19, p20, p21, p22, p23 = CombatLogGetCurrentEventInfo()

    if sourceGUID ~= UnitGUID("player") then
        return
    end

    -- Kills
    if subevent == "PARTY_KILL" then
        stats.enemiesSlain = (stats.enemiesSlain or 0) + 1
        UpdateKillsText()
        return
    end

    -- Highest crit tracking
    local amount, critical

    if subevent == "SWING_DAMAGE" then
        amount   = p12       -- damage amount
        critical = p18       -- critical flag
    elseif subevent == "SPELL_DAMAGE" or subevent == "RANGE_DAMAGE" then
        amount   = p15       -- damage amount
        critical = p21       -- critical flag
    end

    if amount and critical and amount > (stats.highestCrit or 0) then
        stats.highestCrit = amount
        UpdateCritText()
    end
end

------------------------------------------------------------
-- LOGIC: JUMPS (full jumps, ignore taxi/vehicles)
------------------------------------------------------------
local jumpState = {
    pending = false,
    seenAir = false,
}

local function IsPlayerInVehicle()
    return UnitInVehicle and UnitInVehicle("player")
end

hooksecurefunc("JumpOrAscendStart", function()
    if IsSwimming() or UnitOnTaxi("player") or IsPlayerInVehicle() then
        return
    end

    if not IsFalling() then
        jumpState.pending = true
        jumpState.seenAir = false
    end
end)

------------------------------------------------------------
-- EVENTS
------------------------------------------------------------
local eventFrame = CreateFrame("Frame")

eventFrame:RegisterEvent("PLAYER_LOGIN")
eventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
eventFrame:RegisterEvent("PLAYER_LEVEL_UP")
eventFrame:RegisterEvent("UNIT_LEVEL")                -- extra safety for level updates
eventFrame:RegisterEvent("UNIT_HEALTH")
eventFrame:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED")
eventFrame:RegisterEvent("PLAYER_LOGOUT")

eventFrame:SetScript("OnEvent", function(self, event, ...)
    if event == "PLAYER_LOGIN" or event == "PLAYER_ENTERING_WORLD" then
        HardcoreStatsDB = HardcoreStatsDB or {}

        local name  = UnitName("player") or "Unknown"
        local realm = GetRealmName() or "Unknown"
        charKey     = name .. "-" .. realm

        HardcoreStatsDB[charKey] = HardcoreStatsDB[charKey] or {}
        charDB = HardcoreStatsDB[charKey]

        stats.lowestHPPercent = charDB.lowestHPPercent or 100
        stats.enemiesSlain    = charDB.enemiesSlain or 0
        stats.totalJumps      = charDB.totalJumps or 0
        stats.highestCrit     = charDB.highestCrit or 0

        stats.lowestHPPercentSession = 100

        UpdateAllTexts()

    elseif event == "PLAYER_LEVEL_UP" then
        UpdateLevelText()

    elseif event == "UNIT_LEVEL" then
        local unit = ...
        if unit == "player" then
            UpdateLevelText()
        end

    elseif event == "UNIT_HEALTH" then
        local unit = ...
        if unit == "player" then
            CheckLowestHP()
        end

    elseif event == "COMBAT_LOG_EVENT_UNFILTERED" then
        HandleCombatLog()

    elseif event == "PLAYER_LOGOUT" then
        if charDB then
            charDB.lowestHPPercent = stats.lowestHPPercent or 100
            charDB.enemiesSlain    = stats.enemiesSlain or 0
            charDB.totalJumps      = stats.totalJumps or 0
            charDB.highestCrit     = stats.highestCrit or 0
        end
    end
end)

------------------------------------------------------------
-- OnUpdate: detect jump arcs
------------------------------------------------------------
local jumpCheckElapsed = 0
eventFrame:SetScript("OnUpdate", function(self, elapsed)
    jumpCheckElapsed = jumpCheckElapsed + elapsed
    if jumpCheckElapsed < 0.03 then
        return
    end
    jumpCheckElapsed = 0

    if not jumpState.pending then
        return
    end

    if UnitOnTaxi("player") or IsPlayerInVehicle() then
        jumpState.pending = false
        jumpState.seenAir = false
        return
    end

    local falling = IsFalling()

    if falling then
        jumpState.seenAir = true
        return
    end

    if jumpState.seenAir and not falling then
        stats.totalJumps = (stats.totalJumps or 0) + 1
        UpdateJumpsText()
        jumpState.pending = false
        jumpState.seenAir = false
    end
end)

------------------------------------------------------------
-- SLASH COMMAND
------------------------------------------------------------
SLASH_HARDCORESTATS1 = "/hcstats"
SlashCmdList["HARDCORESTATS"] = function()
    if HardcoreStatsFrame:IsShown() then
        HardcoreStatsFrame:Hide()
    else
        HardcoreStatsFrame:Show()
    end
end

-- ESC closing intentionally disabled so it behaves like a HUD
-- table.insert(UISpecialFrames, "HardcoreStatsFrame")
