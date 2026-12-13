-- Configurable Hunger: wiring. See ConfigurableHunger/Metabolism.lua (hunger rate, disabled hunger,
-- Full moodle) and ConfigurableHunger/FoodSpawns.lua (Disable Food Spawns).

local Config = require "ConfigurableHunger/Config"
local Metabolism = require "ConfigurableHunger/Metabolism"
local FoodSpawns = require "ConfigurableHunger/FoodSpawns"

local SETTINGS_CHECK_TICKS = 300
local REPORT_EVERY_TICKS = 18000 -- about 5 minutes
local ticks = 0
local lastSettings = nil

-- Logs the settings in effect when a world starts and whenever an admin changes them.
local function logSettings()
    local settings = Config.describe()
    if settings ~= lastSettings then
        lastSettings = settings
        print(Config.LOG_PREFIX .. "Settings: " .. settings .. ".")
    end
end

local function reportRemovedFood()
    local counts = FoodSpawns.takeCounts()
    if counts.container + counts.ground > 0 then
        print(Config.LOG_PREFIX .. "Disable Food Spawns: removed " .. counts.container
            .. " food items from new loot and " .. counts.ground .. " from new world stories.")
    end
end

local function onTick()
    ticks = ticks + 1
    if ticks % SETTINGS_CHECK_TICKS == 0 then logSettings() end
    if ticks % REPORT_EVERY_TICKS == 0 then reportRemovedFood() end
    Metabolism.onTick()
end

-- One broken tick shouldn't spam the log every frame, or stop the game.
local function guarded(name, fn)
    local failed = false
    return function(...)
        local ok, err = pcall(fn, ...)
        if not ok and not failed then
            failed = true
            print(Config.LOG_PREFIX .. name .. " failed: " .. tostring(err))
        end
    end
end

Events.OnGameStart.Add(logSettings)
if Events.OnServerStarted then
    Events.OnServerStarted.Add(logSettings)
end
Events.OnTick.Add(guarded("tick handler", onTick))
Events.OnFillContainer.Add(guarded("OnFillContainer handler", FoodSpawns.onFillContainer))
Events.LoadChunk.Add(guarded("LoadChunk handler", FoodSpawns.onLoadChunk))
Events.onAddForageDefs.Add(guarded("onAddForageDefs handler", FoodSpawns.onAddForageDefs))
