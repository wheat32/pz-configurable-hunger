-- In-engine self-test. tests/server_smoke.sh copies this into a throwaway copy of the mod (never
-- the shipped one) and boots a dedicated server, so the mod's Lua runs against the real game
-- classes and item scripts. Results are printed with the prefix below.

local Config = require "ConfigurableHunger/Config"
local Metabolism = require "ConfigurableHunger/Metabolism"
local FoodSpawns = require "ConfigurableHunger/FoodSpawns"

local PREFIX = "[ConfigurableHunger-selftest] "
local passed, failed = 0, 0

local function check(label, ok, detail)
    if ok then passed = passed + 1 else failed = failed + 1 end
    print(PREFIX .. (ok and "PASS " or "FAIL ") .. label .. (detail ~= nil and (" (" .. tostring(detail) .. ")") or ""))
end

local function near(a, b, tolerance) return math.abs(a - b) <= tolerance end

local function setOption(name, value)
    local sandbox = getSandboxOptions()
    sandbox:set("ConfigurableHunger." .. name, value)
    sandbox:toLua()
end

local function isFood(fullType)
    return FoodSpawns.isFoodScript(getScriptManager():getItem(fullType))
end

local function checkApi()
    check("CharacterStat.HUNGER exists", CharacterStat ~= nil and CharacterStat.HUNGER ~= nil)
    check("MoodleType.FOOD_EATEN exists", MoodleType ~= nil and MoodleType.FOOD_EATEN ~= nil)
    check("LoadChunk event exists", Events.LoadChunk ~= nil)
    check("OnFillContainer event exists", Events.OnFillContainer ~= nil)
    check("onAddForageDefs event exists", Events.onAddForageDefs ~= nil)
    check("sandbox defaults reach SandboxVars", SandboxVars.ConfigurableHunger ~= nil
        and SandboxVars.ConfigurableHunger.HungerRate == 100 and SandboxVars.ConfigurableHunger.FullStatus == 1
        and SandboxVars.ConfigurableHunger.HungerOnlyWhileAsleep == false,
        SandboxVars.ConfigurableHunger and SandboxVars.ConfigurableHunger.HungerRate)
end

local function checkFoodClassification()
    for _, t in ipairs({ "Base.TinnedBeans", "Base.Apple", "Base.Pop", "Base.Whiskey", "Base.Milk",
                         "Base.CannedChili_Box", "Base.Cricket", "Base.BerryBlack" }) do
        check(t .. " is food", isFood(t))
    end
    for _, t in ipairs({ "Base.WaterRationCan", "Base.WaterBottle", "Base.CigaretteSingle", "Base.BarleySeed",
                         "Base.Antibiotics", "Base.Plantain", "Base.Hammer" }) do
        check(t .. " is not food", not isFood(t))
    end
    local all = getScriptManager():getAllItems()
    local food = 0
    for i = 0, all:size() - 1 do
        if FoodSpawns.isFoodScript(all:get(i)) then food = food + 1 end
    end
    check("hundreds of item scripts count as food", food > 500, food)
end

local function checkContainerCleaning()
    setOption("DisableFoodSpawns", true)
    local container = ItemContainer.new()
    container:AddItem("Base.TinnedBeans")
    container:AddItem("Base.Hammer")
    container:AddItem("Base.WaterBottle")
    container:AddItem("Base.Pop")
    local bag = container:AddItem("Base.Bag_Schoolbag")
    bag:getItemContainer():AddItem("Base.Apple")
    bag:getItemContainer():AddItem("Base.Bandage")
    FoodSpawns.onFillContainer("kitchen", "counter", container)
    local left = {}
    local items = container:getItems()
    for i = 0, items:size() - 1 do left[#left + 1] = items:get(i):getFullType() end
    table.sort(left)
    check("container keeps only non-food", table.concat(left, ",") == "Base.Bag_Schoolbag,Base.Hammer,Base.WaterBottle",
        table.concat(left, ","))
    local bagItems = bag:getItemContainer():getItems()
    check("bag in it loses its food", bagItems:size() == 1 and bagItems:get(0):getFullType() == "Base.Bandage",
        bagItems:size())
    setOption("DisableFoodSpawns", false)
end

local function checkForaging()
    local defs = forageSystem and forageSystem.itemDefs
    check("forage tables exist on the server", defs ~= nil)
    if not defs then return end
    local copy, total, food = {}, 0, 0
    for k, v in pairs(defs) do
        copy[k] = v
        total = total + 1
        if isFood(k) then food = food + 1 end
    end
    check("forage tables keep food with the option off", food > 0, food .. " of " .. total)
    setOption("DisableFoodSpawns", true)
    local fake = { itemDefs = copy }
    FoodSpawns.onAddForageDefs(fake)
    local left, leftFood = 0, 0
    for k in pairs(fake.itemDefs) do
        left = left + 1
        if isFood(k) then leftFood = leftFood + 1 end
    end
    check("option on: no food left to forage", leftFood == 0, leftFood)
    check("option on: other finds stay", left == total - food and left > 0, left .. " of " .. total)
    setOption("DisableFoodSpawns", false)
end

-- A real IsoPlayer, so stats, nutrition and the food timer are the game's own float fields.
local function makePlayer()
    local ok, player = pcall(function()
        return IsoPlayer.new(getCell(), SurvivorFactory.CreateSurvivor(), 0, 0, 0)
    end)
    if ok and player then return player end
    print(PREFIX .. "note: could not create a player on the server: " .. tostring(player))
    return nil
end

local function checkPlayer()
    local player = makePlayer()
    check("a player can be created for the stat checks", player ~= nil)
    if not player then return end
    local stats, body, nutrition = player:getStats(), player:getBodyDamage(), player:getNutrition()
    local step = 2 ^ -18

    -- 1%: hunger at 0.5 rises a hundredth as fast, below a float's resolution per tick.
    setOption("HungerRate", 1)
    stats:set(CharacterStat.HUNGER, 0.5)
    Metabolism.updatePlayer(player, true)
    for _ = 1, 2000 do
        stats:add(CharacterStat.HUNGER, step)
        Metabolism.updatePlayer(player, true)
    end
    local hunger = stats:get(CharacterStat.HUNGER)
    check("1%: hunger rises a hundredth as fast", near(hunger, 0.5 + 0.01 * 2000 * step, 1e-7), hunger)
    stats:add(CharacterStat.HUNGER, -0.2)
    Metabolism.updatePlayer(player, true)
    check("1%: eating counts in full", near(stats:get(CharacterStat.HUNGER), hunger - 0.2, 1e-6),
        stats:get(CharacterStat.HUNGER))

    -- 50%: calories and the food timer.
    setOption("HungerRate", 50)
    nutrition:setCalories(1500)
    body:setHealthFromFoodTimer(3000)
    Metabolism.updatePlayer(player, true)
    for _ = 1, 1000 do
        nutrition:setCalories(nutrition:getCalories() - 2 ^ -6)
        body:setHealthFromFoodTimer(body:getHealthFromFoodTimer() - 1)
        Metabolism.updatePlayer(player, true)
    end
    check("50%: calories burn half as fast", near(nutrition:getCalories(), 1500 - 500 * 2 ^ -6, 1e-3),
        nutrition:getCalories())
    check("50%: Full moodle timer runs down half as fast", near(body:getHealthFromFoodTimer(), 2500, 1e-3),
        body:getHealthFromFoodTimer())

    -- Hunger only while sleeping, at 50%, switched by the game's own asleep flag.
    setOption("HungerOnlyWhileAsleep", true)
    nutrition:setProteins(-400)
    player:setAsleep(false)
    Metabolism.updatePlayer(player, true)
    local start = stats:get(CharacterStat.HUNGER)
    for _ = 1, 1000 do
        stats:add(CharacterStat.HUNGER, step)
        Metabolism.updatePlayer(player, true)
    end
    check("only while sleeping, awake: hunger doesn't rise", near(stats:get(CharacterStat.HUNGER), start, 1e-7),
        stats:get(CharacterStat.HUNGER) .. " vs " .. start)
    check("only while sleeping: protein raised to 0", nutrition:getProteins() == 0, nutrition:getProteins())
    player:setAsleep(true)
    check("setAsleep(true) reads back through isAsleep()", player:isAsleep() == true)
    start = stats:get(CharacterStat.HUNGER)
    for _ = 1, 1000 do
        stats:add(CharacterStat.HUNGER, step)
        Metabolism.updatePlayer(player, true)
    end
    check("only while sleeping, asleep: hunger rises at 50%",
        near(stats:get(CharacterStat.HUNGER), start + 0.5 * 1000 * step, 1e-6), stats:get(CharacterStat.HUNGER))
    player:setAsleep(false)
    setOption("HungerOnlyWhileAsleep", false)
    setOption("HungerRate", 100)

    -- Disabled hunger, and each Full Status setting, read back through the game's moodles.
    setOption("DisableHunger", true)
    stats:set(CharacterStat.HUNGER, 0.7)
    nutrition:setCalories(-1500)
    nutrition:setProteins(-400)
    local expectations = { { 1, 2, "Well Fed" }, { 2, 3, "Stuffed" }, { 4, 0, "none" } }
    for _, e in ipairs(expectations) do
        setOption("FullStatus", e[1])
        Metabolism.updatePlayer(player, true)
        player:getMoodles():Update()
        local level = player:getMoodles():getMoodleLevel(MoodleType.FOOD_EATEN)
        check("disabled, Full Status " .. e[1] .. ": moodle level " .. e[2] .. " (" .. e[3] .. ")",
            level == e[2], level)
    end
    check("disabled: hunger 0", stats:get(CharacterStat.HUNGER) == 0, stats:get(CharacterStat.HUNGER))
    local floor = Metabolism.calorieFloor(nutrition:getWeight())
    check("disabled: calories raised to the floor", near(nutrition:getCalories(), floor, 0.01),
        nutrition:getCalories() .. " vs " .. floor .. " at " .. nutrition:getWeight() .. " kg")
    check("disabled: protein raised to 0", nutrition:getProteins() == 0, nutrition:getProteins())
    setOption("FullStatus", 1)
    setOption("DisableHunger", false)
end

local function run()
    print(PREFIX .. "starting; isServer=" .. tostring(isServer()) .. " isClient=" .. tostring(isClient()))
    for _, step in ipairs({ checkApi, checkFoodClassification, checkContainerCleaning, checkForaging, checkPlayer }) do
        local ok, err = pcall(step)
        if not ok then check("step crashed: " .. tostring(err), false) end
    end
    print(PREFIX .. "Config now: " .. Config.describe())
    print(PREFIX .. "DONE " .. passed .. " passed, " .. failed .. " failed")
end

Events.OnServerStarted.Add(run)
