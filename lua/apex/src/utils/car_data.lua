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
local BRAKE_TEMP_FROM = 0
local BRAKE_TEMP_TO   = 1500
local BRAKE_TEMP_STEP = 25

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

local function iniCurve(ini, section, key)
    local v = ini:get(section, key, { nil })
    if v == nil or v[1] == nil then return nil end
    local s = table.concat(v, ","):gsub("^%s+", ""):gsub("%s+$", "")
    return s ~= "" and s or nil
end

--- Parses an inline LUT such as "(|0=0.78|100=0.84|)"
local function parseInlineLut(value)
    local points = {}
    for pair in value:gmatch("[^|()]+") do
        local x, y = pair:match("^%s*(.-)%s*=%s*(.-)%s*$")
        x, y = tonumber(x), tonumber(y)
        if x ~= nil and y ~= nil then
            points[#points + 1] = { x, y }
        end
    end
    if #points == 0 then return nil end
    table.sort(points, function(a, b) return a[1] < b[1] end)
    return points
end

--- Linear between points and clamped at the ends, as AC reads a LUT
local function inlineLutAt(points, x)
    if x <= points[1][1] then return points[1][2] end
    for i = 2, #points do
        local p0, p1 = points[i - 1], points[i]
        if x <= p1[1] then
            local span = p1[1] - p0[1]
            if span <= 0 then return p1[2] end
            return p0[2] + (p1[2] - p0[2]) * (x - p0[1]) / span
        end
    end
    return points[#points][2]
end

--- Samples a LUT over a fixed range. Sampling rather than reading its own points needs only
--- lut:get(), and gives sorted pairs without repeats whatever order the file has them in
---@param value string|nil a .lut file name or an inline LUT
---@return table|nil points {{x, y}, ...}
local function sampleLut(value, from, to, step)
    if value == nil then return nil end

    local points = nil

    --- A missing or unreadable LUT must cost only this curve not the whole export
    try(
        function()
            local get
            if value:sub(1, 1) == "(" then
                local parsed = parseInlineLut(value)
                if parsed == nil then return end
                get = function(x) return inlineLutAt(parsed, x) end
            else
                local lut = ac.DataLUT11.carData(0, value)
                if lut == nil then return end
                get = function(x) return lut:get(x) end
            end

            local sampled = {}
            local peak = 0
            for i = 0, math.floor((to - from) / step + 0.5) do
                local x = from + i * step
                local y = get(x)
                if y == nil or y ~= y then return end -- not a number
                y = round4(y)
                sampled[#sampled + 1] = { x, y }
                if y > peak then peak = y end
            end
            -- A LUT that failed to load reads as zero everywhere
            if peak > 0 then points = sampled end
        end,
        function(err)
            ac.log("[CarExporter] LUT " .. value:sub(1, 80) .. " unreadable: " .. tostring(err))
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
        thermalCurve       = sampleLut(iniCurve(ini, "THERMAL_" .. section, "PERFORMANCE_CURVE"), TEMP_FROM, TEMP_TO, TEMP_STEP),
        fz0                = iniNumber(ini, section, "FZ0"),
        lsExpy             = iniNumber(ini, section, "LS_EXPY"),
        frictionLimitAngle = iniNumber(ini, section, "FRICTION_LIMIT_ANGLE"),
        flexGain           = iniNumber(ini, section, "FLEX_GAIN"),
        dcamber0           = iniNumber(ini, section, "DCAMBER_0"),
        dcamber1           = iniNumber(ini, section, "DCAMBER_1"),
        dcamberCurve       = dcamberCurve(iniCurve(ini, section, "DCAMBER_LUT")),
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

---@param axle string "FRONT" or "REAR"
local function brakeAxle(ini, axle)
    local section = "TEMPS_" .. axle
    local axleData = {
        perfCurve        = sampleLut(iniCurve(ini, section, "PERF_CURVE"), BRAKE_TEMP_FROM, BRAKE_TEMP_TO, BRAKE_TEMP_STEP),
        torqueK          = iniNumber(ini, section, "TORQUE_K"),
        coolTransfer     = iniNumber(ini, section, "COOL_TRANSFER"),
        coolSpeedFactor  = iniNumber(ini, section, "COOL_SPEED_FACTOR"),
        coolSpeedFactor0 = iniNumber(ini, section, "COOL_SPEED_FACTOR_0"),
        coreTransferIn   = iniNumber(ini, section, "CORE_TRANSFER_IN"),
        coreTransferOut  = iniNumber(ini, section, "CORE_TRANSFER_OUT"),
        coreTransferAir  = iniNumber(ini, section, "CORE_TRANSFER_AIR"),
    }
    if next(axleData) == nil then return nil end
    return axleData
end

--- Brake data from brakes.ini, nil when unreadable
carData.getBrakes = function()
    local brakes = nil
    try(
        function()
            local ini = ac.INIConfig.carData(0, "brakes.ini")
            if not ini then return end
            local data = {
                maxTorque  = iniNumber(ini, "DATA", "MAX_TORQUE"),
                frontShare = iniNumber(ini, "DATA", "FRONT_SHARE"),
                front      = brakeAxle(ini, "FRONT"),
                rear       = brakeAxle(ini, "REAR"),
            }
            if next(data) ~= nil then brakes = data end
        end,
        function(err)
            ac.log("[CarExporter] brakes.ini unreadable: " .. tostring(err))
        end
    )
    return brakes
end

-- Thermal windows, for the Data tab ==============================================================

local PEAK_THRESHOLD = 0.999 -- points this close to the peak count as peak (resolution if you want)

--- Temperature range where the curve stays at threshold × its peak or above
---@return table|nil window {min, max, peakMin, peakMax}: peakMin–peakMax is the peak range of the perf curves
carData.thermalWindow = function(curve, threshold)
    if curve == nil or #curve == 0 then return nil end

    local peakIndex = 1
    for i, p in ipairs(curve) do
        if p[2] > curve[peakIndex][2] then peakIndex = i end
    end
    local peak = curve[peakIndex]

    local peakLimit = PEAK_THRESHOLD * peak[2]
    local first, last = peakIndex, peakIndex
    while first > 1 and curve[first - 1][2] >= peakLimit do first = first - 1 end
    while last < #curve and curve[last + 1][2] >= peakLimit do last = last + 1 end

    local limit = threshold * peak[2]
    local function cross(a, b)
        return a[1] + (b[1] - a[1]) * (limit - a[2]) / (b[2] - a[2])
    end

    local minT, maxT = curve[1][1], curve[#curve][1]
    for i = 2, #curve do
        local a, b = curve[i - 1], curve[i]
        if a[2] < limit and b[2] >= limit then minT = cross(a, b) end
        if a[2] >= limit and b[2] < limit then maxT = cross(a, b) end
    end

    return { min = minT, max = maxT, peakMin = curve[first][1], peakMax = curve[last][1] }
end

carData.THERMAL_THRESHOLD = 0.98 -- fraction of the curve's peak

-- the .ini files are read once; the windows are rebuilt only when the compound changes
local thermalSource = nil
local thermalCache = nil

local function buildThermalWindows(tyres, brakes, compoundIndex, threshold)
    local result = { compoundIndex = compoundIndex }

    local compound = nil
    for _, c in ipairs(tyres and tyres.compounds or {}) do
        if c.index == compoundIndex then
            compound = c
            break
        end
    end

    if compound then
        result.compoundName = compound.name or compound.shortName
        result.tyres = {}
        for _, axle in ipairs({ "front", "rear" }) do
            local axleData = compound[axle] or {}
            result.tyres[axle] = {
                window        = carData.thermalWindow(axleData.thermalCurve, threshold),
                optimumTemp   = axleData.optimumTemp, -- only for encrypted tyre data
                pressureIdeal = axleData.pressureIdeal,
            }
        end
    end

    if brakes then
        result.brakes = {
            front = carData.thermalWindow(brakes.front and brakes.front.perfCurve, threshold),
            rear  = carData.thermalWindow(brakes.rear and brakes.rear.perfCurve, threshold),
        }
    end

    return result
end

--- Thermal windows of the fitted tyre compound and of the brakes
carData.getThermalWindows = function()
    if thermalSource == nil then
        thermalSource = { tyres = carData.getTyres(), brakes = carData.getBrakes() }
    end

    local compoundIndex = CAR.compoundIndex
    if thermalCache == nil or thermalCache.compoundIndex ~= compoundIndex then
        thermalCache = buildThermalWindows(thermalSource.tyres, thermalSource.brakes,
            compoundIndex, carData.THERMAL_THRESHOLD)
    end
    return thermalCache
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
