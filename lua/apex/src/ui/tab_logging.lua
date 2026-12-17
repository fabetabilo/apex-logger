local SIM = ac.getSim()
local CAR = ac.getCar(0)

local tabLogging = {}

local appState, appUI, appLogger, helpers

--- Initialize with app references
---@param state table appMain
---@param ui table UI helpers module
---@param logger table ApexLogger instance
---@param helpersRef table helpers module
tabLogging.init = function(state, ui, logger, helpersRef)
    appState  = state
    appUI     = ui
    appLogger = logger
    helpers   = helpersRef
end

--- Draw a thin status bar and leave the cursor on the same line for the next item
---@param color rgbm bar color
---@param tip string tooltip text
local function drawStatusBar(color, tip)
    local p = ui.getCursor()
    ui.dummy(vec2(6, 22)) -- hover area, checkbox height
    ui.drawRectFilled(p, p + vec2(3, 22), color, 1)
    appUI.tooltip(tip)
    ui.sameLine(0, 4) -- gap to the checkbox
end


-- ============================================================================
-- Logging Tab draw
-- ============================================================================

tabLogging.draw = function()
    
    ui.offsetCursorY(5)
    ui.pushStyleVar(ui.StyleVar.IndentSpacing, 12)
    ui.text("Mode")
    ui.offsetCursorY(5)
    
    local stateColor, stateText = appUI.getStatusColorAndText(appState, appLogger)
    drawStatusBar(stateColor, "LOG status: " .. stateText)

    -- LOG local logging enable
    local logColor = appState.settings.enable and appUI.colors.WHITE
    ui.pushStyleColor(ui.StyleColor.FrameBg, appUI.colors.FRAME_BG)
    ui.pushStyleColor(ui.StyleColor.CheckMark, logColor)

    if ui.checkbox("LOG", appState.settings.enable) then
        appState.settings.enable = not appState.settings.enable
        if not appState.settings.enable and appLogger and appLogger.logging then
            -- save if valid, discard if not
            appLogger:stop({ console = true, toast = true })
        end
        appState.saveSettings()
    end
    ui.popStyleColor(2)
    appUI.tooltip("Enable local logging")
    
    local txOn = appState.settings.udpEnable
    drawStatusBar(txOn and appUI.colors.GREEN or appUI.colors.FRAME_BG, "TX status: " .. (txOn and "Active" or "Inactive"))

    -- TX live telemetry enable
    local txColor = appState.settings.udpEnable and appUI.colors.WHITE
    ui.pushStyleColor(ui.StyleColor.FrameBg, appUI.colors.FRAME_BG)
    ui.pushStyleColor(ui.StyleColor.CheckMark, txColor)

    if ui.checkbox("TX", appState.settings.udpEnable) then
        appState.settings.udpEnable = not appState.settings.udpEnable
        appState.saveSettings()
        if appLogger and appLogger.udpSender then
            appLogger.udpSender.configure(appState.settings)
        end
    end
    ui.popStyleColor(2)
    appUI.tooltip("Enable live UDP telemetry")

    ui.offsetCursorY(15)
    ui.text("Logger Folder")
    ui.offsetCursorY(5)
    if ui.button("Open stints folder##openLaps", vec2(ui.availableSpaceX(), 22)) then
        os.openInExplorer(ac.dirname() .. "\\stints")
    end
    if ui.itemHovered() then
        ui.setMouseCursor(ui.MouseCursor.Hand)
        appUI.tooltip("Open logged stints folder")
    end

    ui.offsetCursorY(15)

    if not appState.pyAppLoaded then
        ui.pushStyleColor(ui.StyleColor.Text, appUI.colors.ORANGE)
        ui.text(ui.Icons.Warning .. " Python buffer not loaded")
        ui.popStyleColor()
        appUI.tooltip("Requires session restart")
    else
        ui.pushStyleColor(ui.StyleColor.Text, appUI.colors.MID_GREY)
        ui.text(appState.sessionName .. " at " .. (appState.trackLayout or ac.getTrackID()))
        ui.popStyleColor()
    end
    
    ui.sameLine(ui.windowWidth() - 115)
    if ui.button("Clear Console##clearLog") then
        appUI.resetUIlog()
    end
    appUI.tooltip("Clear UI console log")

    ui.separator()

    appUI.drawUIlog(ui.availableSpaceY() - 4)
    ui.popStyleVar()
end

return tabLogging
