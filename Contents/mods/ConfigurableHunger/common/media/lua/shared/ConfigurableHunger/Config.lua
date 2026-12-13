-- Sandbox settings, read fresh every time so changes from the Admin Panel apply right away.

local Config = {}

Config.LOG_PREFIX = "[ConfigurableHunger] "

-- Values of the FullStatus dropdown, in the order the sandbox screen lists them.
Config.FULL_STATUS = {
    ALWAYS_HIDDEN = 1, -- always Well Fed: the game doesn't draw the moodle at that level
    ALWAYS_SHOWN = 2,  -- always Stuffed: drawn, and (as in vanilla) too full to eat
    FROM_EATING = 3,   -- vanilla: only after eating while full
    NEVER = 4,         -- never, and no healing bonus from food
}

Config.DEFAULTS = {
    HungerRate = 100,
    HungerOnlyWhileAsleep = false,
    DisableHunger = false,
    FullStatus = Config.FULL_STATUS.ALWAYS_HIDDEN,
    DisableFoodSpawns = false,
}

Config.MIN_RATE_PERCENT = 1
Config.MAX_RATE_PERCENT = 1000

local function clamp(value, low, high)
    if value < low then return low end
    if value > high then return high end
    return value
end

function Config.get(name)
    local vars = SandboxVars and SandboxVars.ConfigurableHunger
    local value = vars and vars[name]
    if value == nil then
        return Config.DEFAULTS[name]
    end
    return value
end

-- How fast hunger rises, as a factor of vanilla (1.0 = vanilla, 0.5 = half as fast).
function Config.hungerRate()
    local percent = tonumber(Config.get("HungerRate")) or Config.DEFAULTS.HungerRate
    return clamp(percent, Config.MIN_RATE_PERCENT, Config.MAX_RATE_PERCENT) / 100
end

-- Hunger only rises while the player sleeps (at the hunger rate), never while awake.
function Config.hungerOnlyWhileAsleep()
    return Config.get("HungerOnlyWhileAsleep") == true
end

function Config.hungerDisabled()
    return Config.get("DisableHunger") == true
end

function Config.fullStatus()
    local value = tonumber(Config.get("FullStatus"))
    for _, known in pairs(Config.FULL_STATUS) do
        if value == known then return value end
    end
    return Config.DEFAULTS.FullStatus
end

function Config.foodSpawnsDisabled()
    return Config.get("DisableFoodSpawns") == true
end

-- The game's own Nutrition sandbox option. When it's off, calories and weight never change.
function Config.nutritionEnabled()
    return not (SandboxVars and SandboxVars.Nutrition == false)
end

function Config.describe()
    local parts = {}
    if Config.hungerDisabled() then
        local names = { "always full (hidden)", "always full (shown)", "full only after eating", "never full" }
        parts[#parts + 1] = "hunger disabled, " .. names[Config.fullStatus()]
    else
        parts[#parts + 1] = string.format("hunger rate %g%%", Config.hungerRate() * 100)
        if Config.hungerOnlyWhileAsleep() then
            parts[#parts + 1] = "only while sleeping"
        end
    end
    parts[#parts + 1] = Config.foodSpawnsDisabled() and "food spawns disabled" or "food spawns normal"
    return table.concat(parts, ", ")
end

return Config
