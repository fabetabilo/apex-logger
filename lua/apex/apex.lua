-- module LOADING
local APP_CFG    = require("cfg/app")
local helpers    = require("src/utils/helpers")
local carDataMod = require("src/utils/car_data")
local aero       = require("src/utils/aero")
local udpSender  = require("src/utils/udp_sender")
local appUI      = require("src/ui/ui_helpers")
local tabLogging = require("src/ui/tab_logging")
local tabData    = require("src/ui/tab_data")
local tabTools   = require("src/ui/tab_tools")
local tabSettings = require("src/ui/tab_settings")
local tabAbout   = require("src/ui/tab_about")
local statusHud  = require("src/ui/app_hud")

require("src/classes/logger")

-- AC refs
local SIM     = ac.getSim()
local SESSION = ac.getSession(0)
local CPHYS   = ac.getCarPhysics(0)
local CAR     = ac.getCar(0)

local OSpreciseClock = os.preciseClock

-- app STATE
local appMain = {
    name    = APP_CFG.NAME,
    id      = string.lower(APP_CFG.NAME),
    version = APP_CFG.VERSION,
    urlUpdate = APP_CFG.URL_UPDATE,
    urlDocs   = APP_CFG.URL_DOCS,
    cspVersion = (ac.getPatchVersion() or "?") .. " (" .. (ac.getPatchVersionCode() or "?") .. ")",
    
    sessionName = "",
    sessionType = -1,
    trackLayout = "",
    spawnStart  = "",

    car = {
        hasAeromap    = false,
        aeroEncrypted = false,
        wheelBase     = 0,
        cogLocation   = 0,
        tyresAvail    = {},
    },
    detailData = {},
    mathItems  = {},
    
    pyAppLoaded = false,
    pyBuffer = {
        aeroDrag           = 0,
        aeroDownforceFront = 0,
        aeroDownforceRear  = 0,
        damperTravelFL = 0,
        damperTravelFR = 0,
        damperTravelRL = 0,
        damperTravelRR = 0,
        damperTravelHF = 0,
        damperTravelHR = 0,
    },
    
    icons = {
        ok      = "at:assets/icons/info.png",
        warning = "at:assets/icons/warn.png",
    },
    
    settings = {},
    settingsPath = "",
}


-- Settings ===========================================================
local ACDocuments = ac.getFolder(ac.FolderID.ACDocuments)
local driverName = ac.getDriverName(0) or "Player"

local defaultSettings = {
    enable          = false,
    driver          = driverName,
    drivers         = { driverName },
    dataRate        = 50,
    autoLoggingOffRace = false,
    forceRaceMode   = false,
    advancedSettings = false,
    channelGroups = {
        session    = true,
        car_info   = true,
        tires      = true,
        dyn        = true,
        ext_elec   = true,
        aero       = true,
        sim_info   = true,
        input      = true,
        gps        = true,
        tires_dyn  = true,
        gforce     = true,
        susp       = true,
    },
    udpEnable = false,
    udpHost   = '127.0.0.1',
    udpPort   = 9996,
}

-- settings persistence
appMain.settingsPath = ACDocuments .. "/apps/" .. appMain.id .. "/settings.json"

local function loadSettings()
    local path = appMain.settingsPath
    if io.fileExists(path) then
        local data = io.load(path)
        if data and data ~= "" then
            local parsed = JSON.parse(data)
            if parsed then
                local fixed = false
                --- older settings with custom groups keep their selection active
                if parsed.advancedSettings == nil and type(parsed.channelGroups) == "table" then
                    for _, on in pairs(parsed.channelGroups) do
                        if on == false then
                            parsed.advancedSettings = true
                            fixed = true
                            break
                        end
                    end
                end
                -- merge with the defaults preserving new keys
                for k, v in pairs(defaultSettings) do
                    if parsed[k] == nil then
                        parsed[k] = v
                    end
                end
                -- LOG modes are exclusive, older settings could have both enabled
                if parsed.autoLoggingOffRace and parsed.forceRaceMode then
                    parsed.forceRaceMode = false
                    fixed = true
                end
                -- older settings could have a removed data rate, use the nearest supported one
                if not table.contains(APP_CFG.DATA_RATES, parsed.dataRate) then
                    local rate = tonumber(parsed.dataRate) or defaultSettings.dataRate
                    local nearest = APP_CFG.DATA_RATES[1]
                    for _, r in ipairs(APP_CFG.DATA_RATES) do
                        if math.abs(r - rate) < math.abs(nearest - rate) then nearest = r end
                    end
                    parsed.dataRate = nearest
                    fixed = true
                end

                appMain.settings = parsed
                -- persist corrections so the file matches what the app uses
                if fixed then appMain.saveSettings() end
                return
            end
        end
    end
    -- if no valid settings, use defaults copy via JSON round-trip
    appMain.settings = JSON.parse(JSON.stringify(defaultSettings))
end

appMain.saveSettings = function()
    local jsonStr = helpers.jsonPretty(appMain.settings)
    io.saveAsync(appMain.settingsPath, jsonStr)
end


-- Python buffer management =======================================================
local function getPyBuffer()
    if not appMain.pyAppLoaded then return end
    -- from apex.py: "ac.ext_storeLua('apex.pySerialData')"
    local rawData = ac.load(appMain.id .. '.pySerialData')
    if rawData == nil or rawData == '' then return end
    
    local vals = rawData:split(',')
    if #vals < 9 then return end
    
    appMain.pyBuffer.aeroDrag           = tonumber(vals[1]) or 0
    appMain.pyBuffer.aeroDownforceFront = tonumber(vals[2]) or 0
    appMain.pyBuffer.aeroDownforceRear  = tonumber(vals[3]) or 0
    appMain.pyBuffer.damperTravelFL     = tonumber(vals[4]) or 0
    appMain.pyBuffer.damperTravelFR     = tonumber(vals[5]) or 0
    appMain.pyBuffer.damperTravelRL     = tonumber(vals[6]) or 0
    appMain.pyBuffer.damperTravelRR     = tonumber(vals[7]) or 0
    appMain.pyBuffer.damperTravelHF     = tonumber(vals[8]) or 0
    appMain.pyBuffer.damperTravelHR     = tonumber(vals[9]) or 0
end


-- Session management ================================================
appMain.updateSession = function()
    appMain.sessionName = helpers.getSessionType()
    appMain.sessionType = SIM.raceSessionType
    
    local layout = ac.getTrackLayout()
    if layout and layout ~= "" then
        appMain.trackLayout = ac.getTrackID() .. "-" .. layout
    else
        appMain.trackLayout = ac.getTrackID()
    end
end


-- ~ global functions used by logger to avoid circular requires
function getApexApp()     return appMain end
function getApexUI()      return appUI end
function getApexHelpers() return helpers end
function getApexAero()    return aero end
function getApexUDP()     return udpSender end


-- APP initialization =============================================
local appLogger = nil
local currentTab = 1

local tabs = {
    { name = "Logging" },
    { name = "Data" },
    { name = "Tools" },
    { name = "Settings" },
    { name = "About" },
}

local function initApp()
    loadSettings()

    -- always require manual activation at session start
    appMain.settings.enable = false
    appMain.settings.udpEnable = false

    carDataMod.init(helpers)
    appMain.detailData, appMain.mathItems = carDataMod.getDetailData(appMain)
    appMain.car.tyresAvail = helpers.getTyresList()
    
    appMain.updateSession()
    appMain.spawnStart = ac.getSessionSpawnSet(SIM.currentSessionIndex) or ""

    appMain.car.hasAeromap = aero.hasAeromap(appMain.pyBuffer, appMain.car)
    if not appMain.car.aeroEncrypted then
        aero.loadAeroData(appMain.car)
    end
    
    udpSender.configure(appMain.settings)
    
    appLogger = ApexLogger()
    appLogger:initialize()
    
    -- initialize UI tabs with its references
    tabLogging.init(appMain, appUI, appLogger, helpers)
    tabData.init(appMain, appUI)
    tabTools.init(appMain, appUI, carDataMod)
    tabSettings.init(appMain, appUI, appLogger, helpers, APP_CFG)
    tabAbout.init(appMain, appUI)
    statusHud.init(appMain, appLogger)
    
    appMain.pyAppLoaded = ac.isPythonAppActive('apex')
    
    -- auto-off logging for race:
    if appMain.settings.autoLoggingOffRace
        and SIM.raceSessionType == ac.SessionType.Race then
        appMain.settings.enable = false
    end

    -- ensures lap directory exists for lap data files
    local lapsDir = ac.dirname() .. "\\laps"
    if not io.dirExists(lapsDir) then
        io.createDir(lapsDir)
    end
    
    -- ensures tracks directory exists for track exporter
    local tracksDir = ac.dirname() .. "\\tracks"
    if not io.dirExists(tracksDir) then
        io.createDir(tracksDir)
    end
    
    -- clean orphan lap files left by old per-lap format
    helpers.cleanLapsFiles(lapsDir)
    
    appUI.updateUIlog(appMain.name .. " initialized", appUI.colors.MID_GREY)
end

initApp()


-- Extended Controls Bindings ====================================================================
-- ac.ControlButton IDs MUST match the section names declared in ext_app_controls.ini
-- prefixing with the app's name (appMain.name) we ensures IDs are unique across all apps
local _ctrlToggleLog = ac.ControlButton(
    appMain.name .. "_ToggleLog_button",
    ui.ControlButtonControlFlags.NoHoldSwitch,
    { hold = false }
)
_ctrlToggleLog:onPressed(function()
    appMain.settings.enable = not appMain.settings.enable
    if not appMain.settings.enable and appLogger and appLogger.logging then
        -- save if valid, discard if not
        appLogger:stop({ console = true, toast = true })
    end
    appMain.saveSettings()
end)

local _ctrlToggleUdp = ac.ControlButton(
    appMain.name .. "_ToggleUdp_button",
    ui.ControlButtonControlFlags.NoHoldSwitch,
    { hold = false }
)
_ctrlToggleUdp:onPressed(function()
    appMain.settings.udpEnable = not appMain.settings.udpEnable
    udpSender.configure(appMain.settings)  -- apply change immediately
    appMain.saveSettings()
end)


-- ============================================================================
-- AC functions
-- ============================================================================

--- app main UI render function
function script.main(dt)
    local title = appUI.getTitle(appMain, appLogger)
    ac.setWindowTitle('apex', title)
    
    currentTab = appUI.drawTabBar(tabs, currentTab)
    
    if currentTab == 1 then
        tabLogging.draw()
    elseif currentTab == 2 then
        tabData.draw()
    elseif currentTab == 3 then
        tabTools.draw()
    elseif currentTab == 4 then
        tabSettings.draw()
    elseif currentTab == 5 then
        tabAbout.draw()
    end
end

--- physics update function (which must be called at physics tick rate)
function script.update(dt)
    -- physics step logic
    if not appMain.settings.enable and not appMain.settings.udpEnable then return end
    
    getPyBuffer()
    
    if appLogger then
        appLogger:step(dt)
    end

end

--- session reset handler (called on teleport, restart, and others)
function script.reset()
    if appLogger and appLogger.logging then
        if appMain.settings.forceRaceMode then
            -- don't cancel in Race mode
        else
            appLogger:cancelStint()
        end
    end
end

--- Session start handler
-- a new session ends the active stint, saved if valid
ac.onSessionStart(function(sessionType, sessionIndex)
    appMain.updateSession()
    appMain.sessionType = sessionType

    -- auto-off mode for race:
    if appMain.settings.autoLoggingOffRace and sessionType == ac.SessionType.Race then
        appMain.settings.enable = false
    end

    if appLogger then
        appLogger:stop({ console = true, toast = true })
        appLogger:setRates()
    end
end)

--- release handler (app closing)
ac.onRelease(function()
    if appLogger and appLogger.logging then
        appLogger:stop({ console = false, toast = false })
    end
    appMain.saveSettings()
    udpSender.destroy()
end)

function statusHudMain(dt) statusHud.main(dt) end
function statusHudShow() statusHud.on_open() end
function statusHudHide() statusHud.on_close() end