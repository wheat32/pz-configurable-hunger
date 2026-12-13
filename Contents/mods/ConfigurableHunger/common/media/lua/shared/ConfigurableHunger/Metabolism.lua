-- Hunger rate, hunger only while sleeping, disabled hunger and the Full moodle.
--
-- The game raises hunger, burns calories and runs down the Full moodle's timer in Java, at rates
-- a Lua mod can't change. So every tick this looks at how far the game moved each value since the
-- mod last wrote it, and replaces that step with a scaled one.
--
-- The game keeps these values in 32-bit floats. At a 1% rate the step per tick can be smaller than
-- a float can resolve next to the value, so the mod keeps its own copy of each value in Lua's
-- 64-bit numbers and writes it back every tick. Nothing is saved: after a reload the copy starts
-- again from the game's value, which loses less than a float's rounding.
--
-- Where it runs: in single-player, and on the server in multiplayer, which is where the game
-- updates hunger and nutrition and from where it sends them to each player every few seconds. On a
-- multiplayer client the mod only holds the Full moodle steady between those updates.

local Config = require "ConfigurableHunger/Config"

local Metabolism = {}

-- A rise in hunger bigger than this in one tick isn't the game's slow increase but a direct set
-- (debug menu, admin tools), so it is kept as it is. The game's own rise per tick stays below
-- 0.005 even at the fastest day length, game speed and Stats Decrease setting.
Metabolism.MAX_NATURAL_HUNGER_RISE = 0.05

-- Calories, fat and protein are held at or above these while hunger is disabled, or only rises
-- while sleeping (sleep burns them much faster, compared with how hungry it makes you, than being
-- awake does, so eating only when hungry would slowly starve you of them). 0 is neutral
-- for fat and protein: below -1000 endurance recovers more slowly, and below -300 protein, Strength
-- and Fitness XP drop. Calories get their own floor, see calorieFloor().
Metabolism.MACRO_FLOOR = 0
Metabolism.CALORIE_FLOOR_MARGIN = 10

-- Full moodle levels come from the food timer: above 0 is Satiated (1), above 1x the standard
-- time Well Fed (2), above 2x Stuffed (3), above 3x Full to Bursting (4). The game only draws the
-- moodle from Stuffed up, and from Stuffed up it won't let you eat or drink anything filling.
-- The "always" settings hold the timer in the middle of a level.
Metabolism.HIDDEN_TIMER = 1.5 -- x standard time: Well Fed
Metabolism.SHOWN_TIMER = 2.5  -- x standard time: Stuffed

---------------------------------------------------------------------------
-- Tracked values

-- Each tracked value is a channel: how to read and write it, which direction of change to scale
-- (+1 rises, -1 falls) and the tolerance for noticing that the game clamped what was written.
local CHANNELS = {
    hunger = {
        direction = 1, tolerance = 1e-6, maxStep = Metabolism.MAX_NATURAL_HUNGER_RISE,
        get = function(p) return p:getStats():get(CharacterStat.HUNGER) end,
        set = function(p, v) p:getStats():set(CharacterStat.HUNGER, v) end,
    },
    foodTimer = {
        direction = -1, tolerance = 0.01, min = 0,
        get = function(p) return p:getBodyDamage():getHealthFromFoodTimer() end,
        set = function(p, v) p:getBodyDamage():setHealthFromFoodTimer(v) end,
    },
    calories = {
        direction = -1, tolerance = 0.01, nutrition = true,
        get = function(p) return p:getNutrition():getCalories() end,
        set = function(p, v) p:getNutrition():setCalories(v) end,
    },
    carbohydrates = {
        direction = -1, tolerance = 0.01, nutrition = true,
        get = function(p) return p:getNutrition():getCarbohydrates() end,
        set = function(p, v) p:getNutrition():setCarbohydrates(v) end,
    },
    lipids = {
        direction = -1, tolerance = 0.01, nutrition = true,
        get = function(p) return p:getNutrition():getLipids() end,
        set = function(p, v) p:getNutrition():setLipids(v) end,
    },
    proteins = {
        direction = -1, tolerance = 0.01, nutrition = true,
        get = function(p) return p:getNutrition():getProteins() end,
        set = function(p, v) p:getNutrition():setProteins(v) end,
    },
}
local CHANNEL_ORDER = { "hunger", "foodTimer", "calories", "carbohydrates", "lipids", "proteins" }
Metabolism.CHANNELS = CHANNELS

-- Per-player copies of the tracked values, keyed by the player object.
local tracked = {}
local tickCount = 0
local PRUNE_EVERY_TICKS = 3000

-- Moves one tracked value on by the game's step since the last write, scaled when the step goes
-- the channel's way (a rise in hunger, a fall in the others). Steps the other way (eating) are
-- kept whole. Returns the value to write, or nil when there's nothing to do.
function Metabolism.followStep(channel, track, current, rate)
    if track.exact == nil then
        track.exact, track.written = current, current
        return nil
    end
    local step = current - track.written
    if step == 0 then return nil end
    local natural = step * channel.direction > 0
        and (channel.maxStep == nil or math.abs(step) <= channel.maxStep)
    track.exact = track.exact + (natural and step * rate or step)
    if channel.min and track.exact < channel.min then track.exact = channel.min end
    return track.exact
end

-- Writes a value and remembers what the game actually stored (a float, maybe clamped).
local function write(player, channel, track, value)
    channel.set(player, value)
    local stored = channel.get(player)
    track.written = stored
    if math.abs(stored - value) > channel.tolerance then
        track.exact = stored -- the game clamped it (hunger 0..1, calories -2200..3700, ...)
    end
end

-- Hunger's own rate can differ from the rest (0 while awake with hunger only while sleeping).
local function scaleChannels(player, state, rate, hungerRate)
    local nutrition = Config.nutritionEnabled()
    for _, name in ipairs(CHANNEL_ORDER) do
        local channel = CHANNELS[name]
        if nutrition or not channel.nutrition then
            local track = state[name]
            if not track then
                track = {}
                state[name] = track
            end
            local channelRate = name == "hunger" and hungerRate or rate
            local value = Metabolism.followStep(channel, track, channel.get(player), channelRate)
            if value ~= nil then
                write(player, channel, track, value)
            end
        end
    end
end

---------------------------------------------------------------------------
-- Healthy nutrition floors (hunger disabled, or only while sleeping)

-- The game loses weight while calories are below min(0, (weight - 70) x 30) and gains it while
-- they're above about 1000 + (weight - 80) x 40. Just above the first keeps weight steady.
function Metabolism.calorieFloor(weight)
    local lossBelow = (weight - 70) * 30
    if lossBelow > 0 then lossBelow = 0 end
    return lossBelow + Metabolism.CALORIE_FLOOR_MARGIN
end

local NUTRITION_CHANNELS = { "calories", "carbohydrates", "lipids", "proteins" }

-- Raises calories, carbs, fat and protein to their floors. `state` is the player's tracked copies
-- when the mod is scaling them, so those move up with the values; nil when nothing is tracked.
local function raiseNutritionToFloors(player, state)
    if not Config.nutritionEnabled() then return end
    for _, name in ipairs(NUTRITION_CHANNELS) do
        local channel = CHANNELS[name]
        local floor = Metabolism.MACRO_FLOOR
        if name == "calories" then
            floor = Metabolism.calorieFloor(player:getNutrition():getWeight())
        end
        local track = state and state[name]
        local value = track and track.exact or channel.get(player)
        if value < floor then
            if track then
                track.exact = floor
                write(player, channel, track, floor)
            else
                channel.set(player, floor)
            end
        end
    end
end

---------------------------------------------------------------------------
-- Hunger disabled

local function holdFed(player)
    local stats = player:getStats()
    if stats:get(CharacterStat.HUNGER) > 0 then
        stats:set(CharacterStat.HUNGER, 0)
    end
    raiseNutritionToFloors(player, nil)
end

-- The food timer the Full Status setting asks for, or nil to leave it to the game.
function Metabolism.targetFoodTimer(fullStatus, standardTime)
    if fullStatus == Config.FULL_STATUS.ALWAYS_HIDDEN then
        return standardTime * Metabolism.HIDDEN_TIMER
    elseif fullStatus == Config.FULL_STATUS.ALWAYS_SHOWN then
        return standardTime * Metabolism.SHOWN_TIMER
    elseif fullStatus == Config.FULL_STATUS.NEVER then
        return 0
    end
    return nil
end

local function holdFoodTimer(player)
    local body = player:getBodyDamage()
    local target = Metabolism.targetFoodTimer(Config.fullStatus(), body:getStandardHealthFromFoodTime())
    if target ~= nil and body:getHealthFromFoodTimer() ~= target then
        body:setHealthFromFoodTimer(target)
    end
end

---------------------------------------------------------------------------
-- Per tick

-- `authoritative` is true where the game itself updates the player's hunger: single-player, or
-- the server in multiplayer.
function Metabolism.updatePlayer(player, authoritative)
    if player == nil or player:isDead() then return end

    if Config.hungerDisabled() then
        tracked[player] = nil
        if authoritative then holdFed(player) end
        holdFoodTimer(player)
        return
    end

    if not authoritative then return end
    local rate = Config.hungerRate()
    local sleepOnly = Config.hungerOnlyWhileAsleep()
    if rate == 1 and not sleepOnly then
        tracked[player] = nil -- vanilla: leave everything to the game
        return
    end
    local state = tracked[player]
    if not state then
        state = {}
        tracked[player] = state
    end
    state.lastTick = tickCount
    -- isAsleep() is the flag the game itself checks to choose between awake and sleeping hunger.
    local hungerRate = rate
    if sleepOnly and not player:isAsleep() then
        hungerRate = 0
    end
    scaleChannels(player, state, rate, hungerRate)
    if sleepOnly then
        raiseNutritionToFloors(player, state)
    end
end

-- Players who left or died stop being updated; drop their copies now and then.
function Metabolism.prune()
    for player, state in pairs(tracked) do
        if state.lastTick == nil or tickCount - state.lastTick > PRUNE_EVERY_TICKS then
            tracked[player] = nil
        end
    end
end

function Metabolism.onTick()
    tickCount = tickCount + 1
    local players = {}
    local authoritative = not isClient()
    if isServer() then
        local online = getOnlinePlayers()
        for i = 0, online:size() - 1 do
            players[#players + 1] = online:get(i)
        end
    else
        for i = 0, getNumActivePlayers() - 1 do
            local player = getSpecificPlayer(i)
            if player then players[#players + 1] = player end
        end
    end
    for _, player in ipairs(players) do
        Metabolism.updatePlayer(player, authoritative)
    end
    if tickCount % PRUNE_EVERY_TICKS == 0 then
        Metabolism.prune()
    end
end

-- For tests.
function Metabolism.reset()
    tracked = {}
    tickCount = 0
end

function Metabolism.trackedState(player)
    return tracked[player]
end

return Metabolism
