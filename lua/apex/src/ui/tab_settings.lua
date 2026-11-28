local SIM = ac.getSim()
local CAR = ac.getCar(0)

local tabSettings = {}

local appState, appUI, appLogger, helpers, APP_CFG

--- Initialize with app references
---@param state table appMain
---@param ui table UI helpers module
---@param logger table ApexLogger instance
---@param helpersRef table helpers module
---@param appCfg table APP config constants
tabSettings.init = function(state, ui, logger, helpersRef, appCfg)
    appState  = state
    appUI     = ui
    appLogger = logger
    helpers   = helpersRef
    APP_CFG   = appCfg
end

-- LOG modes are mutually exclusive: Standard (none), Auto off logging or Race Mode
local LOG_MODES = {
    { label = "Standard",         autoOff = false, race = false, tip = "Logging stops in pit and starts a new stint on every pit exit" },
    { label = "Auto off logging", autoOff = true,  race = false, tip = "Automatically disable logging when entering a race session" },
    { label = "Race Mode",        autoOff = false, race = true,  tip = "Forcing race mode will always log, no auto-stop in pit, no restart. Stays recording until session end or disabled." },
}

-- Stint settings are locked while logging
local function drawLockedHint(locked)
    if not locked then return end
    ui.sameLine()
    ui.pushStyleColor(ui.StyleColor.Text, appUI.colors.MID_GREY)
    ui.text("(locked while logging)")
    ui.popStyleColor()
end

-- Without advanced settings all groups show checked
local function drawGroupCheckbox(cg, adv, label, key, tip)
    if ui.checkbox(label .. "##cg_" .. key, not adv or cg[key] ~= false) then
        cg[key] = cg[key] == false
        appState.saveSettings()
    end
    appUI.tooltip(tip)
end

-- Data rate sampling management ===============================================
local function drawRateCombo(label, currentRate, callback)
    ui.setNextItemWidth(70)
    ui.combo(label, tostring(currentRate) .. " Hz", function()
        for _, rate in ipairs(APP_CFG.DATA_RATES) do
            if ui.selectable(tostring(rate) .. " Hz", rate == currentRate) then
                callback(rate)
                appState.saveSettings()
            end
        end
    end)
end

-- Driver management =========================================================
local function drawDriverCombo()
    -- calculate width for combo so it stretches while leaving room for buttons
    local buttonSpace = 110
    ui.setNextItemWidth(ui.availableSpaceX() - buttonSpace)
    
    ui.combo("##driverSel", appState.settings.driver, function()
        for i, name in ipairs(appState.settings.drivers) do
            if ui.selectable(name, name == appState.settings.driver) then
                appState.settings.driver = name
                appState.saveSettings()
            end
        end
    end)
    appUI.tooltip("Select active driver")

    -- add driver button:
    ui.sameLine()
    if ui.button("Add##addDriver") then
        ui.modalPrompt('Add Driver', 'Enter driver name:', '', function(name)
            if not name or name == "" then return end
            local sanitized = helpers.validateDriverName(name)
            if sanitized ~= "" and not table.contains(appState.settings.drivers, sanitized) then
                table.insert(appState.settings.drivers, sanitized)
                appState.settings.driver = sanitized
                appState.saveSettings()
            end
        end)
    end
    appUI.tooltip("Add a new driver")

    -- delete driver button:
    ui.sameLine()
    if ui.button("Delete##delDriver") then
        if #appState.settings.drivers > 1 then
            ui.modalPopup('Delete Driver', 'Delete driver: ' .. appState.settings.driver .. '?', function(okPressed)
                if okPressed then
                    local idx = table.indexOf(appState.settings.drivers, appState.settings.driver)
                    if idx then table.remove(appState.settings.drivers, idx) end
                    appState.settings.driver = appState.settings.drivers[1] or "Driver"
                    appState.saveSettings()
                end
            end)
        end
    end
    appUI.tooltip("Delete current driver")
end


-- ============================================================================
-- Settings tab draw
-- ============================================================================

tabSettings.draw = function()
    
    ui.offsetCursorY(5)
    ui.pushStyleVar(ui.StyleVar.IndentSpacing, 12)

    local locked = appLogger and appLogger.logging

    -- Driver information
    ui.text("Driver Information")
    drawLockedHint(locked)
    ui.offsetCursorY(5)

    if locked then ui.pushDisabled() end
    drawDriverCombo()
    if locked then ui.popDisabled() end

    -- MODE options
    ui.offsetCursorY(15)
    ui.text("LOG Mode")
    drawLockedHint(locked)
    ui.offsetCursorY(5)
    ui.indent(12)
    if locked then ui.pushDisabled() end
    for _, mode in ipairs(LOG_MODES) do
        local active = (appState.settings.autoLoggingOffRace == mode.autoOff) and (appState.settings.forceRaceMode == mode.race)
        if ui.radioButton(mode.label, active) and not active then
            appState.settings.autoLoggingOffRace = mode.autoOff
            appState.settings.forceRaceMode = mode.race
            appState.saveSettings()
            appUI.updateUIlog("LOG mode: " .. mode.label, appUI.colors.GREY)
        end
        appUI.tooltip(mode.tip)
    end
    if locked then ui.popDisabled() end
    ui.unindent(12)

    ui.offsetCursorY(15)
    ui.text("TX Mode")
    ui.offsetCursorY(5)
    ui.indent(12)

    local LABEL_COLUMN = 120
    local BUTTON_WIDTH = 140
    ui.pushStyleVar(ui.StyleVar.ButtonTextAlign, vec2(0, 0.5))

    ui.text("IP Address")
    ui.sameLine(LABEL_COLUMN)
    if ui.button(appState.settings.udpHost .. "##udpHostBtn", vec2(BUTTON_WIDTH, 0)) then
        ui.modalPrompt('IP Address', 'Enter target IP address:', appState.settings.udpHost, function(value)
            if not value or value == "" then return end
            appState.settings.udpHost = value
            appState.saveSettings()
            if appLogger and appLogger.udpSender then
                appLogger.udpSender.configure(appState.settings)
            end
        end)
    end
    appUI.tooltip("Change IP Address")

    ui.text("Port")
    ui.sameLine(LABEL_COLUMN)
    if ui.button(tostring(appState.settings.udpPort) .. "##udpPortBtn", vec2(BUTTON_WIDTH, 0)) then
        ui.modalPrompt('Port', 'Enter target port:', tostring(appState.settings.udpPort), function(value)
            if not value or value == "" then return end
            local port = tonumber(value)
            if port then
                appState.settings.udpPort = port
                appState.saveSettings()
                if appLogger and appLogger.udpSender then
                    appLogger.udpSender.configure(appState.settings)
                end
            end
        end)
    end
    appUI.tooltip("Change Port")

    ui.unindent(12)
    ui.popStyleVar()

    --- channels: advanced settings unlock group and rate selection
    ui.offsetCursorY(15)
    ui.text("Channels")
    drawLockedHint(locked)
    ui.offsetCursorY(5)
    ui.indent(12)
    if locked then ui.pushDisabled() end
    if ui.checkbox("Advanced settings##advSettings", appState.settings.advancedSettings == true) then
        appState.settings.advancedSettings = not appState.settings.advancedSettings
        appState.saveSettings()
    end
    appUI.tooltip("Choose channel groups and sampling rate. When disabled, all groups are logged and sent")
    if locked then ui.popDisabled() end
    ui.unindent(12)

    local adv = appState.settings.advancedSettings == true
    local channelsLocked = locked or not adv

    -- Channel group selection
    ui.offsetCursorY(15)
    ui.text("Channel Groups")
    drawLockedHint(locked)
    ui.offsetCursorY(5)

    local cg = appState.settings.channelGroups
    if channelsLocked then ui.pushDisabled() end
    if cg then
        -- ── LEFT COLUMN: 1 Hz & 10 Hz ─────────────────────────────────────
        ui.beginGroup()
        ui.pushStyleColor(ui.StyleColor.Text, appUI.colors.MID_GREY)
        ui.text("1 Hz")
        ui.offsetCursorY(5)
        ui.popStyleColor()
        ui.indent(12)
        drawGroupCheckbox(cg, adv, "Session", "session", "Ambient conditions: air, road temp, grip, wind, weather and session flags")
        drawGroupCheckbox(cg, adv, "Car Info", "car_info", "Fuel, ABS, TC modes, tire wear, damage, engine, gearbox health, temps")
        ui.unindent(12)

        ui.offsetCursorY(3)
        ui.pushStyleColor(ui.StyleColor.Text, appUI.colors.MID_GREY)
        ui.text("10 Hz")
        ui.offsetCursorY(5)
        ui.popStyleColor()
        ui.indent(12)
        drawGroupCheckbox(cg, adv, "Tires & Brakes", "tires", "Tire temps, pressures, grain, blisters and brake temps")
        drawGroupCheckbox(cg, adv, "Car Dynamics", "dyn", "Drivetrain info: torque, power and speed")
        drawGroupCheckbox(cg, adv, "Ext. Electronics", "ext_elec", "Extended Electronics: DRS, ERS/KERS deploy, charge and input info")
        drawGroupCheckbox(cg, adv, "Aerodynamic", "aero", "Aero drag, front and rear downforce")
        drawGroupCheckbox(cg, adv, "Sim Info", "sim_info", "Sim health info: FFB, FPS, physics late, CPU time")
        ui.unindent(12)
        ui.endGroup()

        -- ── RIGHT COLUMN: fast groups at user customizable Hz ─────────────
        ui.sameLine(0, 16)
        ui.beginGroup()
        ui.pushStyleColor(ui.StyleColor.Text, appUI.colors.MID_GREY)
        ui.text(tostring(appState.settings.dataRate) .. " Hz")
        ui.offsetCursorY(5)
        ui.popStyleColor()
        ui.indent(12)
        drawGroupCheckbox(cg, adv, "Inputs", "input", "Throttle, brake, steer, clutch, gear, rpm, speed, track live pos, lap live data, brake torques, turbo")
        drawGroupCheckbox(cg, adv, "GPS", "gps", "World position, local velocity, pitch, roll, yaw rates and angles, and car heading")
        drawGroupCheckbox(cg, adv, "Tire Dynamics", "tires_dyn", "Wheel angular speeds, tire loads, loaded radius, tire slip angle & ratio, lateral & longitudinal forces")
        drawGroupCheckbox(cg, adv, "G-Force", "gforce", "CG accelerations: lateral, longitudinal, vertical")
        drawGroupCheckbox(cg, adv, "Suspension", "susp", "Ride heights (front and rear), CG height, suspension travel, aligning torques, dampers, caster, camber and toe")
        ui.unindent(12)
        ui.endGroup()
    end
    if channelsLocked then ui.popDisabled() end

    -- Fast groups sampling rate, real samples are capped by the game FPS
    ui.offsetCursorY(15)
    ui.text("Sampling Rate")
    drawLockedHint(locked)
    ui.offsetCursorY(5)

    if channelsLocked then ui.pushDisabled() end
    drawRateCombo("##rateMain", appState.settings.dataRate, function(rate)
        appState.settings.dataRate = rate
        if appLogger then appLogger:setRates() end
    end)
    ui.sameLine()
    ui.text("Fast Groups")
    appUI.tooltip("Sampling rate for Inputs, GPS, Tire Dynamics, G-Force and Suspension")
    if channelsLocked then ui.popDisabled() end

    local fps = math.floor(SIM.fps + 0.5)
    ui.sameLine()
    ui.pushStyleColor(ui.StyleColor.Text, appUI.colors.MID_GREY)
    ui.text("(" .. fps .. " FPS)")
    ui.popStyleColor()
    appUI.tooltip("Car data updates once per rendered frame, so real samples per second are capped by the FPS")
    -- 5% margin so the warning doesn't flicker when FPS hovers around the selected rate
    if fps > 0 and appState.settings.dataRate > fps * 1.05 then
        ui.pushStyleColor(ui.StyleColor.Text, appUI.colors.ORANGE)
        ui.textWrapped("Rate above current FPS, real samples are capped at " .. fps .. " Hz")
        ui.popStyleColor()
    end
    ui.offsetCursorY(5)

    -- Shortcut buttons
    ui.offsetCursorY(15)
    ui.text("Settings Folder")
    ui.offsetCursorY(5)
    if ui.button("Open settings file##openSettings", vec2(ui.availableSpaceX(), 22)) then
        os.openInExplorer(appState.settingsPath)
    end
    if ui.itemHovered() then
        ui.setMouseCursor(ui.MouseCursor.Hand)
        appUI.tooltip("Open JSON settings file")
    end

    ui.popStyleVar()
end

return tabSettings
