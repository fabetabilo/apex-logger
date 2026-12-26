local CAR   = ac.getCar(0)
local CPHYS = ac.getCarPhysics(0)

local OSpreciseClock = os.preciseClock

local aero = {
    lastUpdt = 0,
    aeromap  = -1,
    refWings = {},
    data     = {},
    wheelbase = 0,
    cogPos   = 0,
}

--- Checks if the current car has CSP aeromap
---@param pyBuffer table Python companion buffer data
---@param carState table appMain.car state
---@return boolean
aero.hasAeromap = function(pyBuffer, carState)
    local aeroINI = ac.INIConfig.carData(0, "aero.ini", ac.INIFormat)
    local header = aeroINI:get("HEADER", 'VERSION', {nil})[1]
    if not header then
        -- encrypted car: check if python buffer app provides any data
        if tonumber(pyBuffer.aeroDownforceFront) > 0 and tonumber(pyBuffer.aeroDownforceRear) > 0 then
            return true
        else
            carState.aeroEncrypted = true
            return false
        end
    end

    local map = aeroINI:get("MAP_0", 'NAME', {nil})[1]
    if map then return true end
    return false
end

--- Loads wing reference data from aero.ini
--- Only reference wings are stored. No aeromap LUT loading (the python app handles that)
---@param carState table appMain.car state
aero.loadAeroData = function(carState)
    aero.wheelbase = carState.wheelBase
    aero.cogPos    = carState.cogLocation
    try(
        function()
            aero.aeromap = false
            
            local aeroINI = ac.INIConfig.carData(0, "aero.ini")
            
            -- wing positions:
            local lastW = 0
            for idx, wing in aeroINI:iterate("WING") do
                local pos = tonumber(aeroINI:get(wing, 'POSITION', {0,0,0})[3])
                if not pos then pos = 0 end
                aero.refWings[wing] = {
                    name  = aeroINI:get(wing, 'NAME', {''})[1],
                    pos   = pos,
                    idx   = idx - 1,
                    isFin = false,
                }
                lastW = idx
            end
            
            -- Fin wings:
            for idx, wing in aeroINI:iterate("FIN") do
                local pos = aeroINI:get(wing, 'POSITION', {0,0,0})
                aero.refWings['WING_' .. idx + lastW - 1] = {
                    name  = aeroINI:get(wing, 'NAME', {''})[1],
                    pos   = tonumber(pos[3]),
                    idx   = idx + lastW - 1,
                    isFin = true,
                }
            end
        end,
        function(err)
            print('aero.loadAeroData ERROR', err)
            aero.aeromap = false
        end
    )
    return aero
end

--- Calculate aerodynamic forces per update tick.
--- handles multiple sources: python buffer, encrypted cars, and standard (no CSP) wings
---@param appState table main app state (for pyBuffer, car state, pyAppLoaded)
aero.stepWings = function(appState)
    if OSpreciseClock() - aero.lastUpdt < 0.05 then return end
    
    -- encrypted aero with python: assume 45% front / 55% rear balance
    if appState.car.aeroEncrypted and appState.pyAppLoaded then
        aero.data = {}
        local downforce = appState.pyBuffer.aeroDownforceRear
        aero.data.downforceFront = downforce * 0.45
        aero.data.downforceRear  = downforce * 0.55
        aero.data.drag = appState.pyBuffer.aeroDrag
        aero.lastUpdt = OSpreciseClock()
        return
    end

    -- for no python companion or no wings:
    if not appState.pyAppLoaded or #CPHYS.wings == 0 then
        aero.data = { drag = 0, downforceFront = 0, downforceRear = 0 }
        aero.lastUpdt = OSpreciseClock()
        return
    end

    -- CSP aeromap car: use python data directly
    if appState.car.hasAeromap then
        aero.data = {
            drag = appState.pyBuffer.aeroDrag,
            downforceFront = appState.pyBuffer.aeroDownforceFront,
            downforceRear  = appState.pyBuffer.aeroDownforceRear,
        }
        aero.lastUpdt = OSpreciseClock()
        return
    end

    -- for standard Kunos aero: calculate from wing coefficients
    aero.data = {
        speedCf = 0.5 * CPHYS.airDensity * CAR.speedMs ^ 2,
        CL = 0, CD = 0,
        Mo_CL = 0, Mo_CD = 0,
        bal = 0
    }

    local wing
    for i = 0, #CPHYS.wings - 1 do
        wing = aero.refWings['WING_' .. i]
        wing.cl = CPHYS.wings[i].cl
        wing.cd = CPHYS.wings[i].cd
        wing.gh = CPHYS.wings[i].groundHeight / 1000

        aero.data.CD    = aero.data.CD + wing.cd
        aero.data.Mo_CD = aero.data.Mo_CD + (wing.cd * (wing.gh - CAR.cgHeight))

        if not wing.isFin then
            aero.data.CL    = aero.data.CL + wing.cl
            aero.data.Mo_CL = aero.data.Mo_CL + (wing.cl * wing.pos)
        end
    end

    -- include drag moment in aero balance
    aero.data.CLf = (aero.data.CL * aero.cogPos) + (aero.data.Mo_CL / aero.wheelbase) - (aero.data.Mo_CD / aero.wheelbase)
    aero.data.CLr = aero.data.CL - aero.data.CLf

    aero.data.downforceFront = aero.data.CLf * aero.data.speedCf
    aero.data.downforceRear  = aero.data.CLr * aero.data.speedCf
    aero.data.drag           = aero.data.CD  * aero.data.speedCf

    aero.lastUpdt = OSpreciseClock()
end

local EXPORT_MAX_LUT_POINTS = 1024
local NO_LUT = { [""] = true, ["no"] = true, ["none"] = true }
local MAP_AXES = { "YAW", "ROLL", "STEER", "SPEED" }
local MAP_OUTPUTS = { { "cl", "CL" }, { "cd", "CD" }, { "balance", "BALANCE" } }

local function num(v)
    v = tonumber(v)
    if v == nil or v ~= v or v == math.huge or v == -math.huge then return nil end
    return v
end

local function sig(v)
    v = num(v)
    if v == nil then return nil end
    return tonumber(string.format("%.7g", v))
end

local function trim(s)
    return (tostring(s):gsub("^%s+", ""):gsub("%s+$", ""))
end

local function iniRaw(ini, section, key)
    local v = ini:get(section, key, { "" })
    if v == nil or v[1] == nil then return "" end
    return trim(table.concat(v, ","))
end

local function iniNumber(ini, section, key)
    return num(ini:get(section, key, { "" })[1])
end

local function iniText(ini, section, key, maxLen)
    local s = iniRaw(ini, section, key)
    return s ~= "" and s:sub(1, maxLen or 80) or nil
end

local function loadLut11(value)
    if value:sub(1, 1) == "(" then return ac.DataLUT11.parse(value) end
    return ac.DataLUT11.carData(0, value)
end

local function lutPoints(value)
    value = value and trim(value) or ""
    if NO_LUT[value:lower()] then return nil end

    local result = { file = value:sub(1, 1) == "(" and "inline" or value:sub(1, 80) }

    try(
        function()
            local lut = loadLut11(value)
            if not lut then return end
            local points, last = {}, nil
            for i = 0, EXPORT_MAX_LUT_POINTS - 1 do
                local x, y = sig(lut:getPointInput(i)), sig(lut:getPointOutput(i))
                if x == nil or y == nil then break end
                if not last or last[1] ~= x or last[2] ~= y then
                    last = { x, y }
                    points[#points + 1] = last
                end
            end
            if #points > 0 then result.points = points end
        end,
        function(err)
            ac.log("[CarExporter] LUT " .. value:sub(1, 80) .. " unreadable: " .. tostring(err))
        end
    )

    return result
end

local function sortedKeys(set)
    local list = {}
    for k in pairs(set) do list[#list + 1] = k end
    table.sort(list)
    return list
end

local function rhGrid(fileName)
    fileName = fileName and trim(fileName) or ""
    if NO_LUT[fileName:lower()] then return nil end

    local result = nil

    try(
        function()
            local lut = ac.DataLUT21.carData(0, fileName)
            if not lut then return end

            local cells, fronts, rears = {}, {}, {}
            for pair in lut:serialize():gmatch("[^|()]+") do
                local x, y, v = pair:match("^%s*(.-)%s*,%s*(.-)%s*=%s*(.-)%s*$")
                x, y, v = sig(x), sig(y), sig(v)
                if x ~= nil and y ~= nil and v ~= nil then
                    fronts[x], rears[y] = true, true
                    cells[#cells + 1] = { x, y, v }
                end
            end
            if #cells == 0 then
                ac.log("[CarExporter] 2D LUT " .. fileName:sub(1, 80) .. " unreadable: no points")
                return
            end

            local front, rear = sortedKeys(fronts), sortedKeys(rears)
            local frontIndex, rearIndex = {}, {}
            for i, f in ipairs(front) do frontIndex[f] = i end
            for i, r in ipairs(rear) do rearIndex[r] = i end

            local values, filled = {}, 0
            for i = 1, #rear do values[i] = {} end
            for _, c in ipairs(cells) do
                local row, col = values[rearIndex[c[2]]], frontIndex[c[1]]
                if row[col] == nil then filled = filled + 1 end
                row[col] = c[3]
            end

            if filled == #front * #rear then
                result = { file = fileName:sub(1, 80), front = front, rear = rear, values = values }
            else
                result = { file = fileName:sub(1, 80), points = cells }
            end
        end,
        function(err)
            ac.log("[CarExporter] 2D LUT " .. fileName:sub(1, 80) .. " unreadable: " .. tostring(err))
        end
    )

    return result
end

local function lutOutput(lut, ifMissing)
    if lut == nil then return ifMissing end
    if lut.points == nil then return nil end
    for _, p in ipairs(lut.points) do
        if p[2] ~= 0 then return true end
    end
    return false
end

local function axisForce(gain, aoaLut, ghLut)
    if gain == 0 then return false end
    local aoa, gh = lutOutput(aoaLut, false), lutOutput(ghLut, true)
    if aoa == false or gh == false then return false end
    if gain == nil or aoa == nil or gh == nil then return nil end
    return true
end

local function controllersByWing(aeroINI)
    local result = {}
    for _, section in aeroINI:iterate("DYNAMIC_CONTROLLER") do
        local wing = iniNumber(aeroINI, section, "WING")
        if wing then
            result[wing] = result[wing] or {}
            table.insert(result[wing], {
                section    = section,
                input      = iniText(aeroINI, section, "INPUT"),
                combinator = iniText(aeroINI, section, "COMBINATOR"),
                lut        = iniText(aeroINI, section, "LUT"),
            })
        end
    end
    return result
end

local function animatedWings()
    local result = {}
    try(
        function()
            local ini = ac.INIConfig.carData(0, "wing_animations.ini")
            if not ini then return end
            for _, section in ini:iterate("ANIMATION") do
                local wing = iniNumber(ini, section, "WING")
                if wing then result[wing] = true end
            end
        end,
        function(err)
            ac.log("[CarExporter] wing_animations.ini unreadable: " .. tostring(err))
        end
    )
    return result
end

local function setupItem(setupINI, section)
    if not setupINI or not setupINI.sections[section] then return nil end
    return {
        name = iniText(setupINI, section, "NAME"),
        tab  = iniText(setupINI, section, "TAB"),
        min  = iniNumber(setupINI, section, "MIN"),
        max  = iniNumber(setupINI, section, "MAX"),
        step = iniNumber(setupINI, section, "STEP"),
        help = iniText(setupINI, section, "HELP", 200),
    }
end

local function wingRole(wing)
    if wing.force == true then return "aero" end
    if wing.force == nil then return nil end
    if wing.controllers then return "controller" end
    if wing.animated then return "animation" end
    if wing.clGain == 0 and wing.cdGain == 0 then return "sensor" end
    return "inactive"
end

local function buildWing(aeroINI, section, index, isFin, ctx)
    local position = aeroINI:get(section, "POSITION", { 0, 0, 0 })
    local luts = {
        aoaCL = lutPoints(iniRaw(aeroINI, section, "LUT_AOA_CL")),
        ghCL  = lutPoints(iniRaw(aeroINI, section, "LUT_GH_CL")),
        aoaCD = lutPoints(iniRaw(aeroINI, section, "LUT_AOA_CD")),
        ghCD  = lutPoints(iniRaw(aeroINI, section, "LUT_GH_CD")),
    }

    local wing = {
        index        = index,
        section      = section,
        name         = iniText(aeroINI, section, "NAME"),
        isFin        = isFin,
        position     = { num(position[1]) or 0, num(position[2]) or 0, num(position[3]) or 0 },
        chord        = iniNumber(aeroINI, section, "CHORD"),
        span         = iniNumber(aeroINI, section, "SPAN"),
        angleDefault = iniNumber(aeroINI, section, "ANGLE"),
        clGain       = iniNumber(aeroINI, section, "CL_GAIN"),
        cdGain       = iniNumber(aeroINI, section, "CD_GAIN"),
        yawClGain    = iniNumber(aeroINI, section, "YAW_CL_GAIN"),
        luts         = luts,
        controllers  = ctx.controllers[index],
        animated     = ctx.animated[index] or nil,
        setup        = setupItem(ctx.setupINI, section),
    }

    local cl = axisForce(wing.clGain, luts.aoaCL, luts.ghCL)
    local cd = axisForce(wing.cdGain, luts.aoaCD, luts.ghCD)
    if cl == true or cd == true then
        wing.force = true
    elseif cl == false and cd == false then
        wing.force = false
    end
    wing.role = wingRole(wing)

    return wing
end

local function wingsFromData(aeroINI, ctx)
    local wings = {}
    local lastW = 0
    for idx, section in aeroINI:iterate("WING") do
        wings[#wings + 1] = buildWing(aeroINI, section, idx - 1, false, ctx)
        lastW = idx
    end
    for idx, section in aeroINI:iterate("FIN") do
        wings[#wings + 1] = buildWing(aeroINI, section, idx + lastW - 1, true, ctx)
    end
    return wings
end

local function mapLuts(aeroINI, section, axis)
    local result = {}
    for _, out in ipairs(MAP_OUTPUTS) do
        result[out[1]] = lutPoints(iniRaw(aeroINI, section, "MAP_" .. axis .. "_" .. out[2]))
    end
    return next(result) and result or nil
end

local function buildMap(aeroINI, section)
    if iniRaw(aeroINI, section, "MAP_CL_RH") == "" then return nil end

    local rh = {}
    for _, out in ipairs(MAP_OUTPUTS) do
        rh[out[1]] = rhGrid(iniRaw(aeroINI, section, "MAP_" .. out[2] .. "_RH"))
    end

    local dragOffset = aeroINI:get(section, "DRAG_OFFSET", { "0", "0" })
    local map = {
        section         = section,
        name            = iniText(aeroINI, section, "NAME"),
        interpolation   = iniText(aeroINI, section, "INTERPOLATION") or "LINEAR",
        clMult          = iniNumber(aeroINI, section, "CL_MULT") or 1,
        cdMult          = iniNumber(aeroINI, section, "CD_MULT") or 1,
        balanceOffset   = iniNumber(aeroINI, section, "BALANCE_OFFSET") or 0,
        frontRhOffset   = iniNumber(aeroINI, section, "FRONT_RH_OFFSET") or 0,
        rearRhOffset    = iniNumber(aeroINI, section, "REAR_RH_OFFSET") or 0,
        dragOffset      = { num(dragOffset[1]) or 0, num(dragOffset[2]) or 0 },
        frontForceDelay = iniNumber(aeroINI, section, "FRONT_FORCE_DELAY"),
        rearForceDelay  = iniNumber(aeroINI, section, "REAR_FORCE_DELAY"),
        dragForceDelay  = iniNumber(aeroINI, section, "DRAG_FORCE_DELAY"),
        rh              = next(rh) and rh or nil,
    }
    for _, axis in ipairs(MAP_AXES) do
        map[axis:lower()] = mapLuts(aeroINI, section, axis)
    end
    return map
end

local function aeromapSelector(setupINI)
    local selector = setupItem(setupINI, "AEROMAP")
    if selector == nil then return nil end
    selector.section = "AEROMAP"
    if selector.name == nil then return selector end

    local match = nil
    for section in pairs(setupINI.sections) do
        if section ~= "AEROMAP" and iniText(setupINI, section, "NAME") == selector.name then
            if match then return selector end
            match = section
        end
    end
    if match == nil then return selector end

    local item = setupItem(setupINI, match)
    item.section = match
    return item
end

local function exportGeometry(carState)
    local wheelbase = num(carState.wheelBase)
    local cog = num(carState.cogLocation)
    if wheelbase and wheelbase <= 0 then wheelbase = nil end
    if cog and (cog <= 0 or cog >= 1) then cog = nil end

    local result = { wheelbase = wheelbase, cogLocation = cog }
    if wheelbase and cog then
        result.cogToFront = sig(wheelbase * (1 - cog))
        result.cogToRear  = sig(wheelbase * (1 - cog) - wheelbase)
    end

    try(
        function()
            local carINI = ac.INIConfig.carData(0, "car.ini")
            if not carINI then return end
            result.pickupFront = iniNumber(carINI, "RIDE", "PICKUP_FRONT_HEIGHT")
            result.pickupRear  = iniNumber(carINI, "RIDE", "PICKUP_REAR_HEIGHT")
        end,
        function(err)
            ac.log("[CarExporter] car.ini unreadable: " .. tostring(err))
        end
    )

    return result
end

aero.getExportData = function(carState)
    local result = nil

    try(
        function()
            local aeroINI = ac.INIConfig.carData(0, "aero.ini")
            if not aeroINI then return end

            local setupINI = ac.INIConfig.carData(0, "setup.ini")
            local ctx = {
                controllers = controllersByWing(aeroINI),
                animated    = animatedWings(),
                setupINI    = setupINI,
            }
            local wings = wingsFromData(aeroINI, ctx)

            local maps = {}
            for _, section in aeroINI:iterate("MAP") do
                maps[#maps + 1] = buildMap(aeroINI, section)
            end

            if #wings == 0 and #maps == 0 then return end

            result = {
                geometry = exportGeometry(carState),
                wings    = wings,
                aeromap  = #maps > 0 and { selector = aeromapSelector(setupINI), maps = maps } or nil,
            }
        end,
        function(err)
            ac.log("[CarExporter] aero.ini unreadable: " .. tostring(err))
        end
    )

    return result
end

return aero
