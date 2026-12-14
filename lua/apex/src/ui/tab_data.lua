local CAR  = ac.getCar(0)
local CPHYS = ac.getCarPhysics(0)
local SIM   = ac.getSim()

local tabData = {}

local appState, appUI, carData

--- Initialize with app references
---@param state table appMain
---@param ui table UI helpers module
---@param carDataRef table car data module
tabData.init = function(state, ui, carDataRef)
    appState = state
    appUI    = ui
    carData  = carDataRef
end

--- Draws a label, value and unit row; a nil value reads "Not available"
local function drawRow(label, value, unit, tooltip)
    ui.pushStyleColor(ui.StyleColor.Text, appUI.colors.GREY)
    ui.text(label)
    ui.popStyleColor()

    ui.sameLine(175)

    if value == nil then
        ui.pushStyleColor(ui.StyleColor.Text, appUI.colors.MID_GREY)
        ui.text("Not available")
        ui.popStyleColor()
        return
    end

    ui.text(value)
    if tooltip then appUI.tooltip(tooltip) end

    if unit then
        ui.sameLine(275)
        ui.pushStyleColor(ui.StyleColor.Text, appUI.colors.MID_GREY)
        ui.text(unit)
        ui.popStyleColor()
    end
end

local function round(v) return math.floor(v + 0.5) end

--- Encrypted tyre data only knows the optimum, not the window
---@param best string "grip" or "braking"
local function drawWindowRow(axleLabel, best, window, optimumTemp)
    if window then
        drawRow("Window   " .. axleLabel, string.format("%d – %d", round(window.min), round(window.max)),
            "°C", string.format("Best %s at %d °C", best, round(window.optimum)))
    elseif optimumTemp then
        drawRow("Optimum  " .. axleLabel, string.format("%d", round(optimumTemp)),
            "°C", "Encrypted tyre data: only the optimum temperature is known")
    else
        drawRow("Window   " .. axleLabel, nil)
    end
end

-- ===============================================================
-- Data Tab Draw
-- ===============================================================

tabData.draw = function()

    ui.offsetCursorY(5)
    ui.text("CSP Data")
    ui.offsetCursorY(5)
    
    ui.pushStyleColor(ui.StyleColor.Text, appUI.colors.GREY)
    ui.text("CSP Aeromap")
    ui.popStyleColor()
    
    ui.sameLine(175)

    if appState.car.hasAeromap then
        ui.pushStyleColor(ui.StyleColor.Text, appUI.colors.GREEN)
        ui.text("Detected")
    else
        ui.pushStyleColor(ui.StyleColor.Text, appUI.colors.MID_GREY)
        ui.text("Not available")
    end
    ui.popStyleColor()

    ui.pushStyleColor(ui.StyleColor.Text, appUI.colors.GREY)
    ui.text("Encrypted aero")
    ui.popStyleColor()
    
    ui.sameLine(175)
    
    ui.text(appState.car.aeroEncrypted and "Yes" or "No")

     -- PYTHON buffer information
    ui.offsetCursorY(15)
    ui.text("Python Buffer")
    ui.offsetCursorY(5)
    
    ui.pushStyleColor(ui.StyleColor.Text, appUI.colors.GREY)
    ui.text("Status")
    ui.popStyleColor()

    ui.sameLine(175)
    
    if appState.pyAppLoaded then
        ui.pushStyleColor(ui.StyleColor.Text, appUI.colors.GREEN)
        ui.text("active")
        ui.popStyleColor()
        appUI.tooltip("Python app is active")
    else
        ui.pushStyleColor(ui.StyleColor.Text, appUI.colors.ORANGE)
        ui.text("inactive")
        ui.popStyleColor()
        appUI.tooltip("Python app is inactive")
    end
    

    ui.offsetCursorY(15)
    ui.text("Track Information")
    ui.offsetCursorY(5)

    ui.pushStyleColor(ui.StyleColor.Text, appUI.colors.GREY)
    ui.text("Track ID")
    ui.popStyleColor()
    
    ui.sameLine(175)
    
    ui.text(appState.trackLayout or ac.getTrackID())

    ui.pushStyleColor(ui.StyleColor.Text, appUI.colors.GREY)
    ui.text("Layout")
    ui.popStyleColor()
    
    ui.sameLine(175)
    
    local trackLayout = ac.getTrackLayout()
    ui.text((trackLayout and trackLayout ~= "") and trackLayout or "-")

    ui.pushStyleColor(ui.StyleColor.Text, appUI.colors.GREY)
    ui.text("Length")
    ui.popStyleColor()
    
    ui.sameLine(175)
    
    local trackLength = SIM and SIM.trackLengthM or 0
    if trackLength > 0 then
        ui.text(string.format("%d", math.floor(trackLength + 0.5))) --rounded
        ui.sameLine(275)
        ui.pushStyleColor(ui.StyleColor.Text, appUI.colors.MID_GREY)
        ui.text("m")
        ui.popStyleColor()
    else
        ui.text("-")
    end

    local windows = carData.getThermalWindows()
    local tyres   = windows.tyres or {}
    local front   = tyres.front or {}
    local rear    = tyres.rear or {}
    local brakes  = windows.brakes or {}

    ui.offsetCursorY(15)
    ui.text("Tyre Information")
    ui.offsetCursorY(5)

    drawRow("Compound", windows.compoundName)
    drawWindowRow("FL · FR", "grip", front.window, front.optimumTemp)
    drawWindowRow("RL · RR", "grip", rear.window, rear.optimumTemp)
    drawRow("Pressure FL · FR", front.pressureIdeal and string.format("%.1f", front.pressureIdeal), "psi", "Ideal pressure")
    drawRow("Pressure RL · RR", rear.pressureIdeal and string.format("%.1f", rear.pressureIdeal), "psi", "Ideal pressure")

    ui.offsetCursorY(15)
    ui.text("Brakes")
    ui.offsetCursorY(5)

    drawWindowRow("FL · FR", "braking", brakes.front)
    drawWindowRow("RL · RR", "braking", brakes.rear)

    ui.offsetCursorY(15)
    ui.text("Car Data")
    ui.offsetCursorY(5)
    
    -- Car data
    if appState.detailData then
        for _, item in ipairs(appState.detailData) do
            ui.pushStyleColor(ui.StyleColor.Text, appUI.colors.GREY)
            ui.text(item.id)
            ui.popStyleColor()
            
            ui.sameLine(175)

            local displayValue
            if item.type == "Numeric" then
                local dps = tonumber(item.dps) or 2
                displayValue = string.format("%." .. dps .. "f", item.value)
            else
                displayValue = tostring(item.value)
            end
            ui.text(displayValue)
            
            ui.sameLine(275)

            ui.pushStyleColor(ui.StyleColor.Text, appUI.colors.MID_GREY)
            ui.text(item.unit or "")
            ui.popStyleColor()
        end
    end

    -- Math items (computed values):
    if appState.mathItems then
        for _, item in ipairs(appState.mathItems) do
            ui.pushStyleColor(ui.StyleColor.Text, appUI.colors.GREY)
            ui.text(item.name)
            ui.popStyleColor()
            
            ui.sameLine(175)
            
            ui.text(tostring(item.value))
            
            ui.sameLine(275)
            
            ui.pushStyleColor(ui.StyleColor.Text, appUI.colors.MID_GREY)
            ui.text(item.unit or "")
            ui.popStyleColor()
        end
    end
    
    ui.offsetCursorY(5)
    
end

return tabData
