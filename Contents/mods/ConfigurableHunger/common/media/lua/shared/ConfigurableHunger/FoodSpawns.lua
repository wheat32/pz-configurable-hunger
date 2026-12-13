-- Disable Food Spawns (sandbox option, off by default).
--
-- "Food" is everything in the inventory's Food category (canned and fresh food, snacks, soda, juice,
-- milk, beer, wine and spirits), except water ration cans. Items the game files under the food item
-- type for other reasons (cigarettes, seeds, medicinal herbs, bait, animal parts) aren't food here.
--
-- Loot is removed right after the game generates it, from three places:
--   * OnFillContainer: building furniture, fridges, vending machines, zombies, vehicles, and bags
--     spawned inside any of those.
--   * LoadChunk, for chunks generated for the first time: items that world stories place straight
--     on the ground or into furniture (picnics, campsites, kitchens), which fire no fill event.
--   * onAddForageDefs: food is taken out of the foraging tables before the game builds them.
-- Only the side that generates loot does this: single-player, or the server in multiplayer.
-- Food that has already spawned is left alone, and so is food players grow, catch, butcher or cook.

local Config = require "ConfigurableHunger/Config"

local FoodSpawns = {}

FoodSpawns.KEEP = {
    ["Base.WaterRationCan"] = true,
    ["Base.WaterRationCan_Box"] = true,
}

local MAX_DEPTH = 4 -- bags in bags

local isFoodByType = {}
local removedCounts = { container = 0, ground = 0, forage = 0 }

function FoodSpawns.isFoodScript(scriptItem)
    if scriptItem == nil then return false end
    local fullType = scriptItem:getFullName()
    local food = isFoodByType[fullType]
    if food == nil then
        food = scriptItem:getDisplayCategory() == "Food" and not FoodSpawns.KEEP[fullType]
        isFoodByType[fullType] = food
    end
    return food
end

function FoodSpawns.isFood(item)
    return item ~= nil and FoodSpawns.isFoodScript(item:getScriptItem())
end

local function active()
    return not isClient() and Config.foodSpawnsDisabled()
end

-- Removes food from a container and from the bags in it. Returns how many items went.
function FoodSpawns.cleanContainer(container, depth)
    depth = depth or 0
    if container == nil or not instanceof(container, "ItemContainer") then return 0 end
    local items = container:getItems()
    local removed = 0
    for i = items:size() - 1, 0, -1 do
        local item = items:get(i)
        if FoodSpawns.isFood(item) then
            container:Remove(item)
            removed = removed + 1
        elseif depth < MAX_DEPTH and instanceof(item, "InventoryContainer") then
            removed = removed + FoodSpawns.cleanContainer(item:getItemContainer(), depth + 1)
        end
    end
    return removed
end

-- OnFillContainer(roomOrVehicleName, containerType, container). A few of the game's calls pass
-- something other than an ItemContainer last; cleanContainer skips those, and the bag they belong
-- to is cleaned with the container it spawned in.
function FoodSpawns.onFillContainer(_, _, container)
    if not active() then return end
    removedCounts.container = removedCounts.container + FoodSpawns.cleanContainer(container)
end

local CHUNK_SIZE = 8

function FoodSpawns.cleanSquare(square)
    local removed = 0
    local worldItems = square:getWorldObjects()
    for i = worldItems:size() - 1, 0, -1 do
        local worldItem = worldItems:get(i)
        local item = worldItem:getItem()
        if FoodSpawns.isFood(item) then
            square:removeWorldObject(worldItem)
            removed = removed + 1
        elseif item ~= nil and instanceof(item, "InventoryContainer") then
            removed = removed + FoodSpawns.cleanContainer(item:getItemContainer(), 1)
        end
    end
    local objects = square:getObjects()
    for i = 0, objects:size() - 1 do
        local object = objects:get(i)
        for c = 0, object:getContainerCount() - 1 do
            removed = removed + FoodSpawns.cleanContainer(object:getContainerByIndex(c))
        end
    end
    return removed
end

-- LoadChunk fires once a chunk has finished loading, after world stories have run.
function FoodSpawns.onLoadChunk(chunk)
    if not active() or chunk == nil or not chunk:isNewChunk() then return end
    local removed = 0
    for z = chunk:getMinLevel(), chunk:getMaxLevel() do
        for x = 0, CHUNK_SIZE - 1 do
            for y = 0, CHUNK_SIZE - 1 do
                local square = chunk:getGridSquare(x, y, z)
                if square then
                    removed = removed + FoodSpawns.cleanSquare(square)
                end
            end
        end
    end
    removedCounts.ground = removedCounts.ground + removed
end

-- Runs on every side, because multiplayer clients build their own foraging tables.
function FoodSpawns.onAddForageDefs(forageSystem)
    if not Config.foodSpawnsDisabled() or forageSystem == nil or forageSystem.itemDefs == nil then return end
    local scripts = getScriptManager()
    local foodTypes = {}
    for itemType, _ in pairs(forageSystem.itemDefs) do
        if FoodSpawns.isFoodScript(scripts:getItem(itemType)) then
            foodTypes[#foodTypes + 1] = itemType
        end
    end
    for _, itemType in ipairs(foodTypes) do
        forageSystem.itemDefs[itemType] = nil
    end
    local removed = #foodTypes
    removedCounts.forage = removedCounts.forage + removed
    print(Config.LOG_PREFIX .. "Disable Food Spawns: took " .. removed .. " food items out of foraging.")
end

-- Returns and resets the counts since the last call: { container =, ground =, forage = }.
function FoodSpawns.takeCounts()
    local counts = removedCounts
    removedCounts = { container = 0, ground = 0, forage = 0 }
    return counts
end

function FoodSpawns.resetCache()
    isFoodByType = {}
end

return FoodSpawns
