-- Run from the repository root:  lua5.1 tests/run_tests.lua

package.path = "tests/?.lua;" .. package.path
local Mock = require "mock_game"
local say = print -- the mock replaces print to capture the mod's log lines

local tests, failures = {}, 0
local function test(name, fn) tests[#tests + 1] = { name = name, fn = fn } end

local function eq(actual, expected, label)
    if actual ~= expected then
        error(string.format("%s: expected %s, got %s", label or "value", tostring(expected), tostring(actual)), 2)
    end
end

local function near(actual, expected, tolerance, label)
    if math.abs(actual - expected) > tolerance then
        error(string.format("%s: expected %.9g +/- %.3g, got %.9g", label or "value", expected, tolerance, actual), 2)
    end
end

-- Loads the whole mod the way the game does: modules, then the wiring file.
local function loadMod(settings)
    Mock.install()
    for k, v in pairs(settings or {}) do SandboxVars.ConfigurableHunger[k] = v end
    local mod = {
        Config = require "ConfigurableHunger/Config",
        Metabolism = require "ConfigurableHunger/Metabolism",
        FoodSpawns = require "ConfigurableHunger/FoodSpawns",
    }
    dofile("Contents/mods/ConfigurableHunger/common/media/lua/shared/ConfigurableHunger_Main.lua")
    return mod
end

local function addPlayer(opts)
    local p = Mock.Player(opts)
    table.insert(Mock.players, p)
    return p
end

-- One game tick: the game changes the player's values, then the mod's OnTick runs.
local function tick(change)
    if change then change() end
    Mock.fire("OnTick")
end

-- About the vanilla hunger rise per tick while awake and idle. A power of two, so the stand-in
-- game's own float additions are exact and the checks below measure only the mod's rounding.
local HUNGER_STEP = 2 ^ -18 -- 3.8e-6

---------------------------------------------------------------------------
-- Config

test("defaults: 100%, awake and asleep, hunger on, always full (hidden), food spawns on", function()
    local mod = loadMod()
    eq(mod.Config.hungerRate(), 1, "rate")
    eq(mod.Config.hungerOnlyWhileAsleep(), false, "only while sleeping")
    eq(mod.Config.hungerDisabled(), false, "disabled")
    eq(mod.Config.fullStatus(), mod.Config.FULL_STATUS.ALWAYS_HIDDEN, "full status")
    eq(mod.Config.foodSpawnsDisabled(), false, "food spawns disabled")
end)

test("hunger rate is clamped to 1..1000 percent", function()
    local mod = loadMod({ HungerRate = 0 })
    eq(mod.Config.hungerRate(), 0.01, "below 1")
    SandboxVars.ConfigurableHunger.HungerRate = 5000
    eq(mod.Config.hungerRate(), 10, "above 1000")
    SandboxVars.ConfigurableHunger.HungerRate = 250
    eq(mod.Config.hungerRate(), 2.5, "250")
end)

test("an unknown Full Status value falls back to the default", function()
    local mod = loadMod({ FullStatus = 9 })
    eq(mod.Config.fullStatus(), mod.Config.FULL_STATUS.ALWAYS_HIDDEN, "fallback")
end)

---------------------------------------------------------------------------
-- Hunger rate

test("100% leaves every value to the game (no writes)", function()
    loadMod({ HungerRate = 100 })
    local p = addPlayer({ hunger = 0.2 })
    for _ = 1, 1000 do
        tick(function()
            p:gameAddHunger(HUNGER_STEP)
            p:gameAddCalories(-0.01)
            p:gameAddFoodTimer(-1)
        end)
    end
    eq(next(p.sets), nil, "writes")
    near(p.hunger, 0.2 + 1000 * HUNGER_STEP, 1e-5, "hunger")
end)

test("50%: hunger rises half as fast", function()
    loadMod({ HungerRate = 50 })
    local p = addPlayer({ hunger = 0.2 })
    tick() -- the mod's first look
    for _ = 1, 20000 do tick(function() p:gameAddHunger(HUNGER_STEP) end) end
    near(p.hunger, 0.2 + 0.5 * 20000 * HUNGER_STEP, 1e-6, "hunger")
end)

test("1%: hunger still rises, at a hundredth, below what a float can resolve per tick", function()
    loadMod({ HungerRate = 1 })
    local p = addPlayer({ hunger = 0.5 })
    tick()
    -- The scaled step (3.8e-8) is under half a float step at 0.5 (6e-8): written naively it
    -- would round away every tick and hunger would never rise.
    for _ = 1, 100000 do tick(function() p:gameAddHunger(HUNGER_STEP) end) end
    near(p.hunger, 0.5 + 0.01 * 100000 * HUNGER_STEP, 2e-7, "hunger")
end)

test("1000%: hunger rises ten times as fast and stops at the maximum", function()
    loadMod({ HungerRate = 1000 })
    local p = addPlayer({ hunger = 0.1 })
    tick()
    for _ = 1, 1000 do tick(function() p:gameAddHunger(HUNGER_STEP) end) end
    near(p.hunger, 0.1 + 10 * 1000 * HUNGER_STEP, 1e-6, "hunger")
    for _ = 1, 30000 do tick(function() p:gameAddHunger(HUNGER_STEP) end) end
    eq(p.hunger, 1, "capped at 1")
    tick(function() p:gameAddHunger(-0.3) end)
    near(p.hunger, 0.7, 1e-6, "eating right after the cap counts in full")
end)

test("eating lowers hunger by the full amount at any rate", function()
    loadMod({ HungerRate = 1 })
    local p = addPlayer({ hunger = 0.6 })
    tick() -- first look
    tick(function() p:gameAddHunger(-0.25) end)
    near(p.hunger, 0.35, 1e-6, "after eating")
end)

test("a sudden big rise (debug menu, admin) is kept, not scaled", function()
    loadMod({ HungerRate = 10 })
    local p = addPlayer({ hunger = 0.1 })
    tick()
    tick(function() p.hunger = Mock.f32(0.6) end)
    near(p.hunger, 0.6, 1e-6, "after set")
end)

test("50%: calories, carbs, fat and protein burn half as fast; eating adds in full", function()
    loadMod({ HungerRate = 50 })
    local p = addPlayer({ calories = 1000, carbohydrates = 100, lipids = 100, proteins = 100 })
    tick()
    for _ = 1, 1000 do
        tick(function()
            p:gameAddCalories(-2 ^ -6)
            p:gameBurnMacros(2 ^ -8, 2 ^ -10, 2 ^ -10)
        end)
    end
    near(p.calories, 1000 - 0.5 * 1000 * 2 ^ -6, 1e-3, "calories")
    near(p.carbohydrates, 100 - 0.5 * 1000 * 2 ^ -8, 1e-4, "carbohydrates")
    near(p.lipids, 100 - 0.5 * 1000 * 2 ^ -10, 1e-4, "lipids")
    near(p.proteins, 100 - 0.5 * 1000 * 2 ^ -10, 1e-4, "proteins")
    local before = p.calories
    tick(function() p:gameAddCalories(350) end)
    near(p.calories, before + 350, 1e-3, "after eating")
end)

test("1%: calories near the top of their range still burn, a hundredth as fast", function()
    loadMod({ HungerRate = 1 })
    local p = addPlayer({ calories = 3000 })
    tick()
    -- The scaled step (4e-5) is under half a float step at 3000 (1.2e-4).
    for _ = 1, 100000 do tick(function() p:gameAddCalories(-2 ^ -8) end) end
    near(p.calories, 3000 - 0.01 * 100000 * 2 ^ -8, 2e-4, "calories")
end)

test("calories pinned at the game's minimum don't drift", function()
    loadMod({ HungerRate = 50 })
    local p = addPlayer({ calories = -2199.9 })
    tick()
    for _ = 1, 100 do tick(function() p:gameAddCalories(-1) end) end
    near(p.calories, -2200, 1e-3, "calories")
end)

test("with the game's Nutrition option off, nutrition is never touched", function()
    loadMod({ HungerRate = 50 })
    SandboxVars.Nutrition = false
    local p = addPlayer({ calories = 500 })
    tick()
    for _ = 1, 100 do tick(function() p:gameAddCalories(-1) end) end
    eq(p.sets.calories, nil, "calorie writes")
end)

test("50%: the Full moodle wears off half as fast; eating extends it in full", function()
    loadMod({ HungerRate = 50 })
    local p = addPlayer({ foodTimer = 3000 })
    tick()
    for _ = 1, 1000 do tick(function() p:gameAddFoodTimer(-1) end) end
    near(p.foodTimer, 2500, 1e-3, "after 1000 ticks")
    tick(function() p:gameAddFoodTimer(2600) end)
    near(p.foodTimer, 5100, 1e-3, "after eating")
end)

test("the food timer never goes below zero", function()
    loadMod({ HungerRate = 1000 })
    local p = addPlayer({ foodTimer = 5 })
    tick()
    for _ = 1, 10 do tick(function() p:gameAddFoodTimer(-1) end) end
    eq(p.foodTimer, 0, "timer")
end)

test("a multiplayer client changes nothing at a custom rate (the server does it)", function()
    loadMod({ HungerRate = 10 })
    Mock.client = true
    local p = addPlayer({ hunger = 0.2 })
    for _ = 1, 100 do tick(function() p:gameAddHunger(HUNGER_STEP) end) end
    eq(next(p.sets), nil, "writes")
end)

test("a server scales every online player", function()
    loadMod({ HungerRate = 50 })
    Mock.server = true
    local a, b = addPlayer({ hunger = 0.1 }), addPlayer({ hunger = 0.3 })
    tick()
    for _ = 1, 1000 do
        tick(function()
            a:gameAddHunger(HUNGER_STEP)
            b:gameAddHunger(HUNGER_STEP)
        end)
    end
    near(a.hunger, 0.1 + 0.5 * 1000 * HUNGER_STEP, 1e-6, "player a")
    near(b.hunger, 0.3 + 0.5 * 1000 * HUNGER_STEP, 1e-6, "player b")
end)

test("a rate change mid-game applies from the next tick", function()
    local mod = loadMod({ HungerRate = 50 })
    local p = addPlayer({ hunger = 0.2 })
    tick()
    for _ = 1, 1000 do tick(function() p:gameAddHunger(HUNGER_STEP) end) end
    SandboxVars.ConfigurableHunger.HungerRate = 200
    for _ = 1, 1000 do tick(function() p:gameAddHunger(HUNGER_STEP) end) end
    near(p.hunger, 0.2 + (0.5 + 2) * 1000 * HUNGER_STEP, 1e-6, "hunger")
    eq(mod.Metabolism.trackedState(p) ~= nil, true, "tracked")
end)

test("dead players are skipped", function()
    loadMod({ HungerRate = 50 })
    local p = addPlayer({ hunger = 0.2 })
    p.dead = true
    for _ = 1, 10 do tick(function() p:gameAddHunger(HUNGER_STEP) end) end
    eq(next(p.sets), nil, "writes")
end)

---------------------------------------------------------------------------
-- Hunger only while sleeping

test("only while sleeping, awake: hunger doesn't rise, even at 100%", function()
    loadMod({ HungerOnlyWhileAsleep = true })
    local p = addPlayer({ hunger = 0.2 })
    tick()
    for _ = 1, 10000 do tick(function() p:gameAddHunger(HUNGER_STEP) end) end
    near(p.hunger, 0.2, 1e-7, "hunger")
end)

test("only while sleeping, asleep: hunger rises at the hunger rate", function()
    for _, percent in ipairs({ 100, 50, 1, 1000 }) do
        loadMod({ HungerOnlyWhileAsleep = true, HungerRate = percent })
        local p = addPlayer({ hunger = 0.2, asleep = true })
        tick()
        for _ = 1, 1000 do tick(function() p:gameAddHunger(HUNGER_STEP) end) end
        near(p.hunger, 0.2 + percent / 100 * 1000 * HUNGER_STEP, 1e-6, percent .. "%")
    end
end)

test("only while sleeping: falling asleep and waking up switch it on and off", function()
    loadMod({ HungerOnlyWhileAsleep = true, HungerRate = 50 })
    local p = addPlayer({ hunger = 0.2 })
    tick()
    local function ticks(n) for _ = 1, n do tick(function() p:gameAddHunger(HUNGER_STEP) end) end end
    ticks(500)
    p.asleep = true
    ticks(1000)
    p.asleep = false
    ticks(500)
    near(p.hunger, 0.2 + 0.5 * 1000 * HUNGER_STEP, 1e-6, "only the sleeping ticks count")
end)

test("only while sleeping: eating while awake lowers hunger in full", function()
    loadMod({ HungerOnlyWhileAsleep = true })
    local p = addPlayer({ hunger = 0.4 })
    tick()
    tick(function() p:gameAddHunger(-0.25) end)
    near(p.hunger, 0.15, 1e-6, "after eating")
end)

test("only while sleeping: nutrition burns at the hunger rate while awake, down to healthy levels", function()
    loadMod({ HungerOnlyWhileAsleep = true, HungerRate = 50 })
    local p = addPlayer({ calories = 20, carbohydrates = 1, lipids = -1200, proteins = 0.25, weight = 80 })
    tick()
    eq(p.lipids, 0, "fat raised at once")
    for _ = 1, 1000 do
        tick(function()
            p:gameAddCalories(-2 ^ -6)
            p:gameBurnMacros(2 ^ -10, 2 ^ -10, 2 ^ -12)
        end)
    end
    near(p.calories, 20 - 0.5 * 1000 * 2 ^ -6, 1e-3, "calories at half speed")
    near(p.proteins, 0.25 - 0.5 * 1000 * 2 ^ -12, 1e-4, "protein at half speed")
    for _ = 1, 3000 do
        tick(function()
            p:gameAddCalories(-2 ^ -6)
            p:gameBurnMacros(2 ^ -10, 2 ^ -10, 2 ^ -12)
        end)
    end
    eq(p.calories, 10, "calories stop at the floor")
    eq(p.carbohydrates, 0, "carbohydrates stop at 0")
    eq(p.lipids, 0, "fat stays at 0")
    eq(p.proteins, 0, "protein stops at 0")
    tick(function() p:gameAddCalories(600) end)
    near(p.calories, 610, 1e-3, "eating still adds calories in full")
end)

test("only while sleeping: the Full moodle keeps wearing off at the hunger rate while awake", function()
    loadMod({ HungerOnlyWhileAsleep = true, HungerRate = 50 })
    local p = addPlayer({ foodTimer = 3000 })
    tick()
    for _ = 1, 1000 do tick(function() p:gameAddFoodTimer(-1) end) end
    near(p.foodTimer, 2500, 1e-3, "timer")
end)

test("only while sleeping is ignored while hunger is disabled", function()
    loadMod({ HungerOnlyWhileAsleep = true, DisableHunger = true })
    local p = addPlayer({ hunger = 0.3, asleep = true })
    for _ = 1, 100 do tick(function() p:gameAddHunger(HUNGER_STEP) end) end
    eq(p.hunger, 0, "held at zero")
end)

test("only while sleeping on a multiplayer client changes nothing (the server does it)", function()
    loadMod({ HungerOnlyWhileAsleep = true })
    Mock.client = true
    local p = addPlayer({ hunger = 0.2, proteins = -400 })
    for _ = 1, 100 do tick(function() p:gameAddHunger(HUNGER_STEP) end) end
    eq(next(p.sets), nil, "writes")
end)

test("only while sleeping on a server: each player by their own sleep", function()
    loadMod({ HungerOnlyWhileAsleep = true })
    Mock.server = true
    local awake, asleep = addPlayer({ hunger = 0.1 }), addPlayer({ hunger = 0.1, asleep = true })
    tick()
    for _ = 1, 1000 do
        tick(function()
            awake:gameAddHunger(HUNGER_STEP)
            asleep:gameAddHunger(HUNGER_STEP)
        end)
    end
    near(awake.hunger, 0.1, 1e-7, "awake player")
    near(asleep.hunger, 0.1 + 1000 * HUNGER_STEP, 1e-6, "sleeping player")
end)

---------------------------------------------------------------------------
-- Hunger disabled

test("disabled: hunger is held at zero, and the rate is ignored", function()
    loadMod({ DisableHunger = true, HungerRate = 1000 })
    local p = addPlayer({ hunger = 0.7 })
    tick()
    eq(p.hunger, 0, "reset")
    for _ = 1, 100 do tick(function() p:gameAddHunger(HUNGER_STEP) end) end
    eq(p.hunger, 0, "held")
end)

test("calorie floor keeps weight steady: 0 from 70 kg up, lower below", function()
    local mod = loadMod()
    eq(mod.Metabolism.calorieFloor(80), 10, "80 kg")
    eq(mod.Metabolism.calorieFloor(70), 10, "70 kg")
    eq(mod.Metabolism.calorieFloor(60), -290, "60 kg")
    eq(mod.Metabolism.calorieFloor(45), -740, "45 kg")
    -- The game gains weight above about 1000 + (weight - 80) x 40, so each floor sits below that.
    for _, w in ipairs({ 45, 50, 60, 70, 80, 100, 120 }) do
        local gainAbove = 1000 + (w - 80) * 40
        eq(mod.Metabolism.calorieFloor(w) < gainAbove, true, "below the gain threshold at " .. w)
    end
end)

test("disabled: calories, carbs, fat and protein don't drop below healthy levels", function()
    loadMod({ DisableHunger = true })
    local p = addPlayer({ calories = 300, carbohydrates = 50, lipids = -1200, proteins = -400, weight = 80 })
    tick()
    eq(p.lipids, 0, "fat raised at once")
    eq(p.proteins, 0, "protein raised at once")
    for _ = 1, 100000 do
        tick(function()
            p:gameAddCalories(-0.02)
            p:gameBurnMacros(0.004, 0.001, 0.001)
        end)
    end
    eq(p.calories, 10, "calories stop at the floor")
    eq(p.carbohydrates, 0, "carbohydrates stop at 0")
    eq(p.lipids, 0, "fat stays at 0")
    eq(p.proteins, 0, "protein stays at 0")
end)

test("disabled: eating still raises calories, which burn back down to the floor", function()
    loadMod({ DisableHunger = true })
    local p = addPlayer({ calories = 10, weight = 80 })
    tick()
    tick(function() p:gameAddCalories(600) end)
    near(p.calories, 610, 1e-3, "after eating")
    for _ = 1, 2000 do tick(function() p:gameAddCalories(-0.5) end) end
    eq(p.calories, 10, "back at the floor")
end)

test("disabled, always full (hidden): Well Fed, a level the game hides, and eating doesn't change it", function()
    loadMod({ DisableHunger = true, FullStatus = 1 })
    local p = addPlayer({ foodTimer = 0 })
    tick()
    eq(p.foodTimer, 2400, "timer (Well Fed is 1600..3200)")
    tick(function() p:gameAddFoodTimer(-1) end)
    eq(p.foodTimer, 2400, "held")
    tick(function() p:gameAddFoodTimer(5200) end)
    eq(p.foodTimer, 2400, "eating doesn't push it to Stuffed")
end)

test("disabled, always full (shown): Stuffed", function()
    loadMod({ DisableHunger = true, FullStatus = 2 })
    local p = addPlayer()
    tick()
    eq(p.foodTimer, 4000, "timer (Stuffed is 3200..4800)")
end)

test("disabled, only after eating: the timer is left to the game", function()
    loadMod({ DisableHunger = true, FullStatus = 3 })
    local p = addPlayer({ foodTimer = 3000 })
    for _ = 1, 100 do tick(function() p:gameAddFoodTimer(-1) end) end
    eq(p.foodTimer, 2900, "vanilla decay")
    eq(p.sets.foodTimer, nil, "no writes")
end)

test("disabled, never: no Full moodle", function()
    loadMod({ DisableHunger = true, FullStatus = 4 })
    local p = addPlayer({ foodTimer = 3000 })
    tick()
    eq(p.foodTimer, 0, "cleared")
    tick(function() p:gameAddFoodTimer(2000) end)
    eq(p.foodTimer, 0, "eating doesn't bring it back")
end)

test("disabled on a multiplayer client: only the Full moodle is held, the server does the rest", function()
    loadMod({ DisableHunger = true, FullStatus = 1 })
    Mock.client = true
    local p = addPlayer({ hunger = 0.4, calories = -100 })
    tick()
    eq(p.foodTimer, 2400, "food timer held locally")
    near(p.hunger, 0.4, 1e-6, "hunger left to the server")
    near(p.calories, -100, 1e-6, "calories left to the server")
end)

test("turning hunger back on starts scaling again from the current values", function()
    loadMod({ DisableHunger = true, HungerRate = 50 })
    local p = addPlayer({ hunger = 0.3 })
    tick()
    eq(p.hunger, 0, "disabled")
    SandboxVars.ConfigurableHunger.DisableHunger = false
    tick()
    for _ = 1, 1000 do tick(function() p:gameAddHunger(HUNGER_STEP) end) end
    near(p.hunger, 0.5 * 1000 * HUNGER_STEP, 1e-6, "scaled from 0")
end)

---------------------------------------------------------------------------
-- Disable Food Spawns

local function foodScripts()
    Mock.ScriptItem("Base.TinnedBeans", "Food")
    Mock.ScriptItem("Base.Apple", "Food")
    Mock.ScriptItem("Base.Pop", "Food")
    Mock.ScriptItem("Base.Whiskey", "Food")
    Mock.ScriptItem("Base.WaterRationCan", "Food")
    Mock.ScriptItem("Base.WaterBottle", "Water")
    Mock.ScriptItem("Base.CigaretteSingle", "Junk")
    Mock.ScriptItem("Base.BarleySeed", "Gardening")
    Mock.ScriptItem("Base.Hammer", "ToolWeapon")
    Mock.ScriptItem("Base.Bag_Schoolbag", "Bag")
    Mock.ScriptItem("Base.Twigs", "Material")
end

test("food is the Food category, minus water ration cans", function()
    local mod = loadMod()
    foodScripts()
    local isFood = function(t) return mod.FoodSpawns.isFoodScript(Mock.scriptItems[t]) end
    eq(isFood("Base.TinnedBeans"), true, "tinned beans")
    eq(isFood("Base.Apple"), true, "apple")
    eq(isFood("Base.Pop"), true, "pop")
    eq(isFood("Base.Whiskey"), true, "whiskey")
    eq(isFood("Base.WaterRationCan"), false, "water ration can")
    eq(isFood("Base.WaterBottle"), false, "water bottle")
    eq(isFood("Base.CigaretteSingle"), false, "cigarette")
    eq(isFood("Base.BarleySeed"), false, "seed")
    eq(mod.FoodSpawns.isFoodScript(nil), false, "missing script")
end)

local function lootedContainer()
    local bag = Mock.Item("Base.Bag_Schoolbag", { Mock.Item("Base.Apple"), Mock.Item("Base.Hammer") })
    local container = Mock.Container({
        Mock.Item("Base.TinnedBeans"), Mock.Item("Base.WaterBottle"), Mock.Item("Base.Pop"), bag,
        Mock.Item("Base.CigaretteSingle"), Mock.Item("Base.WaterRationCan"),
    })
    return container, bag
end

test("off (default): filled containers keep their food", function()
    loadMod()
    foodScripts()
    local container = lootedContainer()
    Mock.fire("OnFillContainer", "kitchen", "fridge", container)
    eq(#container.items, 6, "items")
end)

test("on: food goes from filled containers and the bags in them; everything else stays", function()
    local mod = loadMod({ DisableFoodSpawns = true })
    foodScripts()
    local container, bag = lootedContainer()
    Mock.fire("OnFillContainer", "kitchen", "fridge", container)
    eq(Mock.types(container), "Base.Bag_Schoolbag,Base.CigaretteSingle,Base.WaterBottle,Base.WaterRationCan", "container")
    eq(Mock.types(bag.container), "Base.Hammer", "bag")
    local counts = mod.FoodSpawns.takeCounts()
    eq(counts.container, 3, "counted")
    eq(mod.FoodSpawns.takeCounts().container, 0, "counts reset")
end)

test("on: a fill event with something other than a container is ignored", function()
    loadMod({ DisableFoodSpawns = true })
    Mock.fire("OnFillContainer", "Zombie Bag", "Bag_Schoolbag", { class = "ItemPickerContainer" })
    Mock.fire("OnFillContainer", "Zombie Bag", "Bag_Schoolbag", nil)
end)

test("on, multiplayer client: nothing is removed (the server generates loot)", function()
    loadMod({ DisableFoodSpawns = true })
    foodScripts()
    Mock.client = true
    local container = lootedContainer()
    Mock.fire("OnFillContainer", "kitchen", "fridge", container)
    eq(#container.items, 6, "items")
end)

local function storyChunk(isNew)
    foodScripts()
    local fridge = Mock.Container({ Mock.Item("Base.Apple"), Mock.Item("Base.Hammer") })
    local picnic = Mock.Square({ Mock.Item("Base.TinnedBeans"), Mock.Item("Base.Pop"), Mock.Item("Base.Twigs") })
    local kitchen = Mock.Square({ Mock.Item("Base.Bag_Schoolbag", { Mock.Item("Base.Whiskey") }) }, { fridge })
    local chunk = Mock.Chunk(isNew, { ["3,4,0"] = picnic, ["7,7,1"] = kitchen })
    return chunk, picnic, kitchen, fridge
end

test("on: a newly generated chunk loses food on the ground, in furniture and in bags", function()
    local mod = loadMod({ DisableFoodSpawns = true })
    local chunk, picnic, kitchen, fridge = storyChunk(true)
    Mock.fire("LoadChunk", chunk)
    eq(picnic:groundTypes(), "Base.Twigs", "picnic ground")
    eq(Mock.types(fridge), "Base.Hammer", "fridge")
    eq(Mock.types(kitchen.ground[1].item.container), "", "bag on the floor")
    eq(mod.FoodSpawns.takeCounts().ground, 4, "counted")
end)

test("on: a chunk loaded from the save keeps its food (it may be the player's)", function()
    loadMod({ DisableFoodSpawns = true })
    local chunk, picnic, _, fridge = storyChunk(false)
    Mock.fire("LoadChunk", chunk)
    eq(#picnic.ground, 3, "ground")
    eq(#fridge.items, 2, "fridge")
end)

test("on: food leaves the foraging tables, other finds stay", function()
    loadMod({ DisableFoodSpawns = true })
    foodScripts()
    local forage = { itemDefs = {
        ["Base.Apple"] = {}, ["Base.Twigs"] = {}, ["Base.BarleySeed"] = {}, ["Base.Pop"] = {}, ["Base.Missing"] = {},
    } }
    Mock.fire("onAddForageDefs", forage)
    local left = {}
    for k in pairs(forage.itemDefs) do left[#left + 1] = k end
    table.sort(left)
    eq(table.concat(left, ","), "Base.BarleySeed,Base.Missing,Base.Twigs", "left")
end)

test("off: the foraging tables are left alone", function()
    loadMod()
    foodScripts()
    local forage = { itemDefs = { ["Base.Apple"] = {} } }
    Mock.fire("onAddForageDefs", forage)
    eq(forage.itemDefs["Base.Apple"] ~= nil, true, "apple")
end)

---------------------------------------------------------------------------
-- Wiring

test("a failing tick is logged once and doesn't stop later ticks", function()
    loadMod({ HungerRate = 50 })
    local p = addPlayer()
    p.getStats = function() error("boom") end
    tick()
    tick()
    local failures = 0
    for _, line in ipairs(Mock.printed) do
        if line:find("tick handler failed") then failures = failures + 1 end
    end
    eq(failures, 1, "logged once")
end)

test("settings are logged at start", function()
    loadMod({ HungerRate = 25 })
    Mock.fire("OnGameStart")
    eq(Mock.printed[#Mock.printed], "[ConfigurableHunger] Settings: hunger rate 25%, food spawns normal.", "log")
end)

test("settings log names hunger only while sleeping", function()
    loadMod({ HungerRate = 50, HungerOnlyWhileAsleep = true })
    Mock.fire("OnGameStart")
    eq(Mock.printed[#Mock.printed],
        "[ConfigurableHunger] Settings: hunger rate 50%, only while sleeping, food spawns normal.", "log")
end)

---------------------------------------------------------------------------

for _, t in ipairs(tests) do
    local ok, err = pcall(t.fn)
    if ok then
        say("PASS " .. t.name)
    else
        failures = failures + 1
        say("FAIL " .. t.name .. "\n     " .. tostring(err))
    end
end
say(string.format("\n%d tests, %d failed", #tests, failures))
os.exit(failures == 0 and 0 or 1)
