local tabTools = {}
local appState, appUI, carData, aero
local trackExport = { status = nil, file = "", error = nil }
local carExport = { status = nil, file = "", error = nil }

--- Initialize with app references
---@param state table appMain
---@param ui table UI helpers module
---@param carDataRef table car data module
tabTools.init = function(state, ui, carDataRef, aeroRef)
    appState = state
    appUI    = ui
    carData  = carDataRef
    aero     = aeroRef
end

--- Folder of a tool inside the app, created on first use
---@return string path with a trailing backslash
local function toolFolder(name)
    local folder = ac.dirname() .. "\\" .. name .. "\\"
    if not io.dirExists(folder) then
        io.createDir(folder)
    end
    return folder
end

--- Writes a table as JSON
---@return boolean saved
local function saveJson(fullPath, data)
    local json = JSON.stringify(data)
    local saved = false
    if io.save then
        saved = io.save(fullPath, json)
    end
    if saved == false then
        local f = io.open(fullPath, "w")
        if f then
            f:write(json)
            f:close()
            saved = true
        end
    end
    return saved ~= false
end

--- Reports a failed export on the tab and in the UI log
---@param result table trackExport or carExport
local function fail(result, tool, message)
    result.status = "error"
    result.error  = message
    if appUI and appUI.updateUIlog then
        appUI.updateUIlog(tool .. ": " .. message, appUI.colors.ORANGE)
    end
end


-- Track Exporter =========================================================================================

--- Export current track borders, centerline, sectors to JSON
local function exportTrack()
    trackExport.status = nil
    trackExport.file   = ""
    trackExport.error  = nil

    if not ac.hasTrackSpline() then
        return fail(trackExport, "Track exporter", "No AI spline found for this track")
    end

    local sim = ac.getSim()
    local length = sim.trackLengthM

    if length <= 0 or length > 80000 then
        return fail(trackExport, "Track exporter", "Invalid track length: " .. tostring(length))
    end

    local trackId = ac.getTrackID()
    local layout  = ac.getTrackLayout()

    -- Sample step: balance precision vs file size
    local step = 2
    if length > 15000 then
        step = 3
    elseif length < 3000 then
        step = 1
    end

    local center = {}
    local left   = {}
    local right  = {}
    --- surface height AC world Y metres, for each point of the arrays above
    local centerY = {}
    local leftY   = {}
    local rightY  = {}

    for i = 0, math.floor(length), step do
        local progress = i / length

        local c = ac.trackProgressToWorldCoordinate(progress)
        center[#center + 1] = {
            math.floor(c.x * 100 + 0.5) / 100,
            math.floor(c.z * 100 + 0.5) / 100
        }
        centerY[#centerY + 1] = math.floor(c.y * 100 + 0.5) / 100

        local l = ac.trackCoordinateToWorld(vec3(-1, 0, progress))
        left[#left + 1] = {
            math.floor(l.x * 100 + 0.5) / 100,
            math.floor(l.z * 100 + 0.5) / 100
        }
        leftY[#leftY + 1] = math.floor(l.y * 100 + 0.5) / 100

        local r = ac.trackCoordinateToWorld(vec3(1, 0, progress))
        right[#right + 1] = {
            math.floor(r.x * 100 + 0.5) / 100,
            math.floor(r.z * 100 + 0.5) / 100
        }
        rightY[#rightY + 1] = math.floor(r.y * 100 + 0.5) / 100
    end

    -- Sector positions (normalized 0-1)
    local sectors = {}
    local splits = sim.lapSplits
    if splits and splits[0] ~= nil then
        for i = 0, #splits - 1 do
            sectors[#sectors + 1] = math.floor(splits[i] * 10000 + 0.5) / 10000
        end
    end

    -- Bounding box from all border points
    local minX, maxX = math.huge, -math.huge
    local minZ, maxZ = math.huge, -math.huge
    local minY, maxY = math.huge, -math.huge
    for i = 1, #left do
        minX = math.min(minX, left[i][1], right[i][1])
        maxX = math.max(maxX, left[i][1], right[i][1])
        minZ = math.min(minZ, left[i][2], right[i][2])
        maxZ = math.max(maxZ, left[i][2], right[i][2])
        minY = math.min(minY, leftY[i], rightY[i], centerY[i])
        maxY = math.max(maxY, leftY[i], rightY[i], centerY[i])
    end

    -- Start/finish direction for auto-rotation hint
    local p0 = ac.trackProgressToWorldCoordinate(0)
    local p1 = ac.trackProgressToWorldCoordinate(math.min(100, length) / length)
    local startAngle = math.deg(math.atan2(p1.z - p0.z, p1.x - p0.x))

    local data = {
        trackId = trackId,
        layout = layout,
        lengthM = math.floor(length + 0.5),
        sampleStepM = step,
        pointCount = #center,
        startAngleDeg = math.floor(startAngle * 10 + 0.5) / 10,
        bounds = {
            minX = math.floor(minX * 100 + 0.5) / 100,
            maxX = math.floor(maxX * 100 + 0.5) / 100,
            minZ = math.floor(minZ * 100 + 0.5) / 100,
            maxZ = math.floor(maxZ * 100 + 0.5) / 100,
            minY = math.floor(minY * 100 + 0.5) / 100,
            maxY = math.floor(maxY * 100 + 0.5) / 100
        },
        sectors = sectors,
        center = center,
        left = left,
        right = right,
        centerY = centerY,
        leftY = leftY,
        rightY = rightY
    }

    local layoutSuffix = (layout ~= nil and layout ~= "") and ("-" .. layout) or ""
    local fileName = string.format("%s%s.json", trackId, layoutSuffix)

    if not saveJson(toolFolder("tracks") .. fileName, data) then
        return fail(trackExport, "Track exporter", "failed writing " .. fileName)
    end

    trackExport.file   = fileName
    trackExport.status = "success"
    local elevationM = math.floor(maxY - minY + 0.5)
    ac.log("[TrackExporter] OK: " .. fileName .. " (" .. #center .. " points, " .. elevationM .. "m elevation)")
    if appUI and appUI.updateUIlog then
        appUI.updateUIlog("Track exporter: exported " .. fileName, appUI.colors.GREEN)
    end
end


-- Car Exporter =========================================================================================

local function aeroSummary(aeroData)
    if aeroData == nil then return "aero not found" end
    local withForce = 0
    for _, wing in ipairs(aeroData.wings) do
        if wing.role == "aero" then withForce = withForce + 1 end
    end
    local maps = aeroData.aeromap and #aeroData.aeromap.maps or 0
    return string.format("aero %d wings (%d with force), aeromaps %d", #aeroData.wings, withForce, maps)
end

--- Export the current car's tyre data to JSON
local function exportCar()
    carExport.status = nil
    carExport.file   = ""
    carExport.error  = nil

    local carId = ac.getCarID(0)
    if carId == nil or carId == "" then
        return fail(carExport, "Car exporter", "No car id for this car")
    end

    local tyres = carData.getTyres()
    if #tyres.compounds == 0 then
        return fail(carExport, "Car exporter", "No tyre data found for this car")
    end

    local brakes = carData.getBrakes()
    local aeroData = aero and aero.getExportData(appState.car) or nil

    local data = {
        formatVersion = 4,
        carId      = carId,
        exportedAt = os.date("%Y-%m-%dT%H:%M:%S"),
        controls   = carData.getControls(),
        tyres      = tyres,
        brakes     = brakes,
        aero       = aeroData,
    }

    local fileName = carId .. ".json"

    if not saveJson(toolFolder("cars") .. fileName, data) then
        return fail(carExport, "Car exporter", "failed writing " .. fileName)
    end

    carExport.file   = fileName
    carExport.status = "success"
    ac.log("[CarExporter] OK: " .. fileName .. " (" .. #tyres.compounds .. " compounds, from " .. tyres.source .. ", brakes " .. (brakes and "found" or "not found") .. ", " .. aeroSummary(aeroData) .. ")")
    if appUI and appUI.updateUIlog then
        appUI.updateUIlog("Car exporter: exported " .. fileName, appUI.colors.GREEN)
    end
end


-- ===================================================================
-- Tools Tab Draw
-- ==================================================================

--- Draws the result line of a tool, if it ran
local function drawResult(result)
    if result.status == "success" then
        ui.offsetCursorY(8)
        ui.pushStyleColor(ui.StyleColor.Text, appUI.colors.GREEN)
        ui.text("Exported: " .. result.file)
        ui.popStyleColor()
    elseif result.status == "error" then
        ui.offsetCursorY(8)
        ui.pushStyleColor(ui.StyleColor.Text, appUI.colors.ORANGE)
        ui.text("✗ " .. (result.error or "Unknown error"))
        ui.popStyleColor()
    end
end

--- Draws a tool's id row: grey label on the left, value on the right
local function drawIdRow(label, value)
    ui.pushStyleColor(ui.StyleColor.Text, appUI.colors.GREY)
    ui.text(label)
    ui.popStyleColor()
    ui.sameLine(175)
    ui.text(value)
end

tabTools.draw = function()
    ui.offsetCursorY(5)
    ui.text("Track Exporter")
    ui.offsetCursorY(5)

    drawIdRow("Track ID", appState.trackLayout or ac.getTrackID())

    ui.offsetCursorY(15)

    if ui.button("Export track data##exportTrack", vec2(ui.availableSpaceX(), 22)) then
        exportTrack()
    end
    if ui.itemHovered() then
        ui.setMouseCursor(ui.MouseCursor.Hand)
        appUI.tooltip("Generates a JSON file with track borders and\nelevation for use in external dashboards.")
    end

    if ui.button("Open track data folder##openTracksFolder", vec2(ui.availableSpaceX(), 22)) then
        os.openInExplorer(toolFolder("tracks"))
    end
    if ui.itemHovered() then
        ui.setMouseCursor(ui.MouseCursor.Hand)
        appUI.tooltip("Open track data folder")
    end

    drawResult(trackExport)

    ui.offsetCursorY(25)

    ui.text("Car Exporter")
    ui.offsetCursorY(5)

    drawIdRow("Car ID", ac.getCarID(0) or "-")

    ui.offsetCursorY(15)

    if ui.button("Export car data##exportCar", vec2(ui.availableSpaceX(), 22)) then
        exportCar()
    end
    if ui.itemHovered() then
        ui.setMouseCursor(ui.MouseCursor.Hand)
        appUI.tooltip("Generates a JSON file with the tyre compounds, their\nideal pressures and temperature curves, the brake\ntemperature curves and the aero model (wings and\naeromap), for use in external dashboards.")
    end

    if ui.button("Open car data folder##openCarsFolder", vec2(ui.availableSpaceX(), 22)) then
        os.openInExplorer(toolFolder("cars"))
    end
    if ui.itemHovered() then
        ui.setMouseCursor(ui.MouseCursor.Hand)
        appUI.tooltip("Open car data folder")
    end

    drawResult(carExport)

    ui.offsetCursorY(5)
end

return tabTools
