local CAR   = ac.getCar(0)
local CPHYS = ac.getCarPhysics(0)

local Mabs = math.abs

local carData = {}

local helpers

local MAX_COMPOUNDS = 16
local TEMP_FROM = -20
local TEMP_TO   = 200
local TEMP_STEP = 5
local CAMBER_FROM = -10
local CAMBER_TO   = 10
local CAMBER_STEP = 0.25

local round4 = function(v) return math.floor(v * 10000 + 0.5) / 10000 end
local round2 = function(v) return math.floor(v * 100 + 0.5) / 100 end

---@param helpersRef table
carData.init = function(helpersRef)
    helpers = helpersRef
end

--- Collects static car data from .ini files
---@param appState table main app state (appMain)
---@return table detailData, table mathItems
carData.getDetailData = function(appState)
    local fromCarData = {}
    local lookFor = {
        suspensions = {
            { channelName = 'carwheelbase',   section = "BASIC", key = "WHEELBASE" },
            { channelName = 'carcogloc',      section = "BASIC", key = "CG_LOCATION" },
        },
        engine = {
            { channelName = 'maxTurboBoost', section = "TURBO_0",     key = "MAX_BOOST" },
            { channelName = 'maxRPM',        section = "ENGINE_DATA", key = "LIMITER" },
        },
        ers = {
            { channelName = 'maxErsPerLap', section = "KINETIC", key = "MAX_KJ_PER_LAP" },
        }
    }

    local iniFile
    for ini, data in pairs(lookFor) do
        iniFile = ac.INIConfig.carData(0, ini .. '.ini')
        for _, value in pairs(data) do
            if not fromCarData[value.channelName] then fromCarData[value.channelName] = {} end
            local v = iniFile:get(value.section, value.key, nil)
            if v ~= nil then
                fromCarData[value.channelName] = tonumber(v[1])
            else
                -- encrypted .ini; use -1
                fromCarData[value.channelName] = -1
            end
        end
    end

    fromCarData['maxErsPerLap']   = fromCarData['maxErsPerLap'] > 0 and fromCarData['maxErsPerLap'] or 0
    fromCarData['maxTurboBoost']  = fromCarData['maxTurboBoost'] > 0 and fromCarData['maxTurboBoost'] or 0

    appState.car.wheelBase    = fromCarData['carwheelbase']
    appState.car.cogLocation  = fromCarData['carcogloc']

    -- Fallback for encrypted cars: computes wheelbase from wheel positions
    if appState.car.wheelBase == -1 then
        local posFL = CAR.wheels[ac.Wheel.FrontLeft].position
        local posFR = CAR.wheels[ac.Wheel.FrontRight].position
        local posF  = vec3((posFL.x + posFR.x) / 2, (posFL.y + posFR.y) / 2, (posFL.z + posFR.z) / 2)
        local posRL = CAR.wheels[ac.Wheel.RearLeft].position
        local posRR = CAR.wheels[ac.Wheel.RearRight].position
        local posR  = vec3((posRL.x + posRR.x) / 2, (posRL.y + posRR.y) / 2, (posRL.z + posRR.z) / 2)
        appState.car.wheelBase = Mabs(tonumber(string.format("%.3f", helpers.distance3d(posF, posR))))
    end

    -- Fallback for encrypted cars: approximates COG from wheel loads
    if appState.car.cogLocation == -1 then
        local loadF = CAR.wheels[ac.Wheel.FrontLeft].load + CAR.wheels[ac.Wheel.FrontRight].load
        local loadR = CAR.wheels[ac.Wheel.RearLeft].load + CAR.wheels[ac.Wheel.RearRight].load
        appState.car.cogLocation = Mabs(tonumber(string.format("%.3f", loadF / (loadF + loadR))))
    end
    
    -- detail data array (car values):
    local detailData = {
        { type = "Numeric", id = "Vehicle Wheelbase",   value = appState.car.wheelBase,   unit = "m",  dps = "3" },
        { type = "Numeric", id = "Vehicle COG",         value = appState.car.cogLocation, unit = "%",  dps = "3" },
        { type = "Numeric", id = "Fuel Tank Capacity",  value = CAR.maxFuel,              unit = "l",  dps = "2" },
        { type = "Numeric", id = "Vehicle Weight",      value = CAR.mass,                 unit = "kg", dps = "2" },
    }
    
    local mathItems = {
        { name = "Max rpm",         value = fromCarData['maxRPM'] ~= -1 and fromCarData['maxRPM'] or CAR.rpmLimiter, unit = "rpm" },
        { name = "Max Turbo Boost", value = fromCarData['maxTurboBoost'], unit = "KJ" },
    }

    -- gear ratios:
    local gDecay = 0
    for i = 0, #CPHYS.gearRatios - 1 do
        if CPHYS.gearRatios[i] > 0 then
            table.insert(detailData, {
                type = "Numeric",
                id   = "Gear " .. tostring(i - gDecay + 1),
                value = CPHYS.gearRatios[i],
                unit = "",
                dps  = "2"
            })
        else
            gDecay = gDecay + 1
        end
    end
    table.insert(detailData, {
        type = "Numeric",
        id   = "Diff Ratio",
        value = CPHYS.finalRatio,
        unit = "",
        dps  = "2"
    })

    return detailData, mathItems
end


-- Tyre data, for the Car Exporter in the Tools tab ===============================================

local function iniValue(ini, section, key)
    return ini:get(section, key, { nil })[1]
end

local function iniNumber(ini, section, key)
    local v = iniValue(ini, section, key)
    return v ~= nil and tonumber(v) or nil
end

local function iniText(ini, section, key)
    local v = iniValue(ini, section, key)
    if v == nil then return nil end
    local s = tostring(v):gsub("^%s+", ""):gsub("%s+$", "")
    return s ~= "" and s:sub(1, 80) or nil
end

--- Samples a LUT over a fixed range. Sampling rather than reading its own points needs only
--- lut:get(), and gives sorted pairs without repeats whatever order the file has them in
---@param fileName string|nil
---@return table|nil points {{x, y}, ...}
local function sampleLut(fileName, from, to, step)
    if fileName == nil then return nil end

    local points = nil

    --- A missing or unreadable LUT must cost only this curve not the whole export
    try(
        function()
            local lut = ac.DataLUT11.carData(0, fileName)
            if lut == nil then return end

            local sampled = {}
            local peak = 0
            for i = 0, math.floor((to - from) / step + 0.5) do
                local x = from + i * step
                local y = lut:get(x)
                if y == nil or y ~= y then return end -- not a number
                y = round4(y)
                sampled[#sampled + 1] = { x, y }
                if y > peak then peak = y end
            end
            -- A LUT that failed to load reads as zero everywhere
            if peak > 0 then points = sampled end
        end,
        function(err)
            ac.log("[CarExporter] LUT " .. fileName .. " unreadable: " .. tostring(err))
        end
    )

    return points
end

local NO_LUT = { ["no"] = true, ["none"] = true, ["empty.lut"] = true }

local function dcamberCurve(fileName)
    if fileName == nil or NO_LUT[fileName:lower()] then return nil end
    return sampleLut(fileName, CAMBER_FROM, CAMBER_TO, CAMBER_STEP)
end

---@param suffix string "" for the first compound, "_1" for the second...
---@param axle string "FRONT" or "REAR"
local function axleFromData(ini, suffix, axle)
    local section = axle .. suffix
    return {
        pressureIdeal      = iniNumber(ini, section, "PRESSURE_IDEAL"),
        pressureStatic     = iniNumber(ini, section, "PRESSURE_STATIC"),
        width              = iniNumber(ini, section, "WIDTH"),
        radius             = iniNumber(ini, section, "RADIUS"),
        thermalCurve       = sampleLut(iniText(ini, "THERMAL_" .. section, "PERFORMANCE_CURVE"), TEMP_FROM, TEMP_TO, TEMP_STEP),
        fz0                = iniNumber(ini, section, "FZ0"),
        lsExpy             = iniNumber(ini, section, "LS_EXPY"),
        frictionLimitAngle = iniNumber(ini, section, "FRICTION_LIMIT_ANGLE"),
        flexGain           = iniNumber(ini, section, "FLEX_GAIN"),
        dcamber0           = iniNumber(ini, section, "DCAMBER_0"),
        dcamber1           = iniNumber(ini, section, "DCAMBER_1"),
        dcamberCurve       = dcamberCurve(iniText(ini, section, "DCAMBER_LUT")),
        dy0                = iniNumber(ini, section, "DY0"),
    }
end

--- For compound n is [FRONT_n] + [THERMAL_FRONT_n], the first one without suffix: the order CAR.compoundIndex counts in
---@return table|nil compounds
local function compoundsFromData(ini)
    local compounds = {}

    for index = 0, MAX_COMPOUNDS - 1 do
        local suffix = index == 0 and "" or ("_" .. index)
        local name   = iniText(ini, "FRONT" .. suffix, "NAME")
        local radius = iniNumber(ini, "FRONT" .. suffix, "RADIUS")
        if name == nil and radius == nil then break end

        compounds[#compounds + 1] = {
            index     = index,
            name      = name,
            shortName = iniText(ini, "FRONT" .. suffix, "SHORT_NAME"),
            front     = axleFromData(ini, suffix, "FRONT"),
            rear      = axleFromData(ini, suffix, "REAR"),
        }
    end

    return #compounds > 0 and compounds or nil
end

--- Fallback for a car whose data cannot be read
---@return table compounds
local function compoundsFromState()
    local names = helpers and helpers.getTyresList() or {}
    if #names == 0 then names = { ac.getTyresName(0, -1) } end

    local fitted = CAR.compoundIndex
    local compounds = {}
    for i, name in ipairs(names) do
        local index = i - 1
        local entry = { index = index, name = tostring(name):sub(1, 80) }
        if index == fitted then
            --- older CSP builds may not expose the optimum temperature
            try(
                function()
                    entry.front = { optimumTemp = round2(CAR.wheels[ac.Wheel.FrontLeft].tyreOptimumTemperature) }
                    entry.rear  = { optimumTemp = round2(CAR.wheels[ac.Wheel.RearLeft].tyreOptimumTemperature) }
                end,
                function(err)
                    ac.log("[CarExporter] no optimum temperature: " .. tostring(err))
                end
            )
        end
        compounds[#compounds + 1] = entry
    end
    
    return compounds
end

--- Tyre data of the current car for the export
---@return table data `source` says whether it came from tyres.ini ("data") or CSP ("state")
carData.getTyres = function()
    local result = { source = "state", compounds = {} }

    try(
        function()
            local ini = ac.INIConfig.carData(0, "tyres.ini")
            local compounds = ini and compoundsFromData(ini) or nil
            if compounds then
                result.source          = "data"
                result.compounds       = compounds
                result.defaultCompound = iniNumber(ini, "COMPOUND_DEFAULT", "INDEX") or 0
                result.blanketsTemp    = iniNumber(ini, "ADDITIONAL1", "BLANKETS_TEMP")
            end
        end,
        function(err)
            ac.log("[CarExporter] tyres.ini unreadable: " .. tostring(err))
        end
    )

    --- for encrypted car data or a car without tyres.ini
    if result.source == "state" then
        result.compounds = compoundsFromState()
        result.defaultCompound = 0
    end
    
    result.fittedCompound = CAR.compoundIndex
    return result
end

--- Steering data from car.ini, nil when unreadable
---@return table|nil controls
carData.getControls = function()
    local controls = nil
    try(
        function()
            local ini = ac.INIConfig.carData(0, "car.ini")
            if not ini then return end
            local steerRatio = iniNumber(ini, "CONTROLS", "STEER_RATIO")
            local steerLock  = iniNumber(ini, "CONTROLS", "STEER_LOCK")
            if steerRatio or steerLock then
                controls = { steerRatio = steerRatio, steerLock = steerLock }
            end
        end,
        function(err)
            ac.log("[CarExporter] car.ini unreadable: " .. tostring(err))
        end
    )
    return controls
end

return carData
