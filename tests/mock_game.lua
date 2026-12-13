-- Minimal stand-ins for the Project Zomboid Lua API the mod uses, so its logic can be tested with
-- a plain Lua 5.1 interpreter. Not shipped with the mod.

local Mock = {}

local MOD_LUA = "Contents/mods/ConfigurableHunger/common/media/lua/"
package.path = MOD_LUA .. "shared/?.lua;" .. package.path

-- Rounds to the nearest 32-bit float, the way the game stores stats and nutrition.
function Mock.f32(x)
    if x == 0 then return 0 end
    local m, e = math.frexp(x)
    m = math.floor(m * 2 ^ 24 + 0.5) / 2 ^ 24
    return math.ldexp(m, e)
end
local f32 = Mock.f32

local function clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

function Mock.ArrayList(values)
    local list = { values = values or {} }
    function list:size() return #self.values end
    function list:get(i) return self.values[i + 1] end
    return list
end

-- A player with real-looking float storage. `sets` counts writes per value.
function Mock.Player(opts)
    opts = opts or {}
    local p = {
        class = "IsoPlayer",
        dead = false,
        asleep = opts.asleep or false,
        hunger = f32(opts.hunger or 0),
        foodTimer = f32(opts.foodTimer or 0),
        calories = f32(opts.calories or 800),
        carbohydrates = f32(opts.carbohydrates or 0),
        lipids = f32(opts.lipids or 0),
        proteins = f32(opts.proteins or 0),
        weight = opts.weight or 80,
        sets = {},
    }
    local function count(name) p.sets[name] = (p.sets[name] or 0) + 1 end
    local stats = {
        get = function(_, stat) assert(stat == CharacterStat.HUNGER); return p.hunger end,
        set = function(_, stat, v)
            assert(stat == CharacterStat.HUNGER)
            count("hunger")
            p.hunger = f32(clamp(v, 0, 1))
            return true
        end,
    }
    local body = {
        getHealthFromFoodTimer = function() return p.foodTimer end,
        setHealthFromFoodTimer = function(_, v) count("foodTimer"); p.foodTimer = f32(v) end,
        getStandardHealthFromFoodTime = function() return 1600 end,
    }
    local nutrition = {
        getCalories = function() return p.calories end,
        setCalories = function(_, v) count("calories"); p.calories = f32(clamp(v, -2200, 3700)) end,
        getCarbohydrates = function() return p.carbohydrates end,
        setCarbohydrates = function(_, v) count("carbohydrates"); p.carbohydrates = f32(clamp(v, -500, 1000)) end,
        getLipids = function() return p.lipids end,
        setLipids = function(_, v) count("lipids"); p.lipids = f32(clamp(v, -500, 1000)) end,
        getProteins = function() return p.proteins end,
        setProteins = function(_, v) count("proteins"); p.proteins = f32(clamp(v, -500, 1000)) end,
        getWeight = function() return p.weight end,
    }
    function p:getStats() return stats end
    function p:getBodyDamage() return body end
    function p:getNutrition() return nutrition end
    function p:isDead() return self.dead end
    function p:isAsleep() return self.asleep end

    -- The game's own changes, stored as floats like Java's Stats.add / setters.
    function p:gameAddHunger(d) self.hunger = f32(clamp(self.hunger + f32(d), 0, 1)) end
    function p:gameAddCalories(d) self.calories = f32(clamp(self.calories + d, -2200, 3700)) end
    function p:gameAddFoodTimer(d) self.foodTimer = f32(self.foodTimer + d) end
    function p:gameBurnMacros(carbs, lipids, proteins)
        self.carbohydrates = f32(clamp(self.carbohydrates - carbs, -500, 1000))
        self.lipids = f32(clamp(self.lipids - lipids, -500, 1000))
        self.proteins = f32(clamp(self.proteins - proteins, -500, 1000))
    end
    return p
end

-- Item definition (zombie.scripting.objects.Item)
function Mock.ScriptItem(fullName, displayCategory)
    local s = { fullName = fullName, displayCategory = displayCategory }
    function s:getFullName() return self.fullName end
    function s:getDisplayCategory() return self.displayCategory end
    Mock.scriptItems[fullName] = s
    return s
end

-- An item container (zombie.inventory.ItemContainer)
function Mock.Container(items)
    local c = { class = "ItemContainer", items = items or {} }
    function c:getItems() return Mock.ArrayList(self.items) end
    function c:Remove(item)
        for i, it in ipairs(self.items) do
            if it == item then table.remove(self.items, i); return end
        end
        error("item not in container")
    end
    return c
end

-- An item (zombie.inventory.InventoryItem); `contents` makes it a bag.
function Mock.Item(fullName, contents)
    local script = Mock.scriptItems[fullName]
    assert(script, "no script item " .. fullName)
    local it = { class = contents and "InventoryContainer" or "InventoryItem", script = script }
    function it:getScriptItem() return self.script end
    function it:getFullType() return self.script.fullName end
    if contents then
        it.container = Mock.Container(contents)
        function it:getItemContainer() return self.container end
    end
    return it
end

function Mock.types(container)
    local names = {}
    for _, it in ipairs(container.items) do names[#names + 1] = it:getFullType() end
    table.sort(names)
    return table.concat(names, ",")
end

-- A square with items on the ground and furniture with containers.
function Mock.Square(groundItems, furnitureContainers)
    local sq = { ground = {}, objects = {} }
    for _, item in ipairs(groundItems or {}) do
        sq.ground[#sq.ground + 1] = { item = item, getItem = function(self) return self.item end }
    end
    for _, container in ipairs(furnitureContainers or {}) do
        sq.objects[#sq.objects + 1] = {
            container = container,
            getContainerCount = function() return 1 end,
            getContainerByIndex = function(self, i) assert(i == 0); return self.container end,
        }
    end
    function sq:getWorldObjects() return Mock.ArrayList(self.ground) end
    function sq:getObjects() return Mock.ArrayList(self.objects) end
    function sq:removeWorldObject(worldItem)
        for i, w in ipairs(self.ground) do
            if w == worldItem then table.remove(self.ground, i); return end
        end
        error("world item not on square")
    end
    function sq:groundTypes()
        local names = {}
        for _, w in ipairs(self.ground) do names[#names + 1] = w.item:getFullType() end
        table.sort(names)
        return table.concat(names, ",")
    end
    return sq
end

-- An 8x8 chunk with levels 0..1; `squares` maps "x,y,z" to a square.
function Mock.Chunk(isNew, squares)
    local ch = { new = isNew, squares = squares or {} }
    function ch:isNewChunk() return self.new end
    function ch:getMinLevel() return 0 end
    function ch:getMaxLevel() return 1 end
    function ch:getGridSquare(x, y, z)
        assert(x >= 0 and x < 8 and y >= 0 and y < 8, "outside chunk")
        return self.squares[x .. "," .. y .. "," .. z]
    end
    return ch
end

function Mock.install()
    Mock.players = {}
    Mock.handlers = {}
    Mock.scriptItems = {}
    Mock.client, Mock.server = false, false
    Mock.printed = {}

    SandboxVars = { ConfigurableHunger = {} }
    CharacterStat = { HUNGER = "HUNGER" }

    function instanceof(obj, className) return type(obj) == "table" and obj.class == className end
    function isClient() return Mock.client end
    function isServer() return Mock.server end
    function getNumActivePlayers() return #Mock.players end
    function getSpecificPlayer(i) return Mock.players[i + 1] end
    function getOnlinePlayers() return Mock.ArrayList(Mock.players) end
    function getScriptManager()
        return { getItem = function(_, fullType) return Mock.scriptItems[fullType] end }
    end
    print = function(...)
        local parts = {}
        for i = 1, select("#", ...) do parts[#parts + 1] = tostring(select(i, ...)) end
        Mock.printed[#Mock.printed + 1] = table.concat(parts, " ")
    end

    Events = setmetatable({}, {
        __index = function(t, name)
            local event = {
                Add = function(fn)
                    Mock.handlers[name] = Mock.handlers[name] or {}
                    table.insert(Mock.handlers[name], fn)
                end,
            }
            rawset(t, name, event)
            return event
        end,
    })

    -- Fresh copies of the mod's modules for every test.
    for name in pairs(package.loaded) do
        if name:find("^ConfigurableHunger") then package.loaded[name] = nil end
    end
end

function Mock.fire(eventName, ...)
    for _, fn in ipairs(Mock.handlers[eventName] or {}) do fn(...) end
end

return Mock
