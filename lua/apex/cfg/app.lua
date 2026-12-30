--[[
    App configuration; change the app VERSION here and in manifest.ini
        - DATA_RATES: Supported sampling rates for fast groups (Hz). Real samples are capped by the game FPS
        - TX_PROTOCOL: UDP packet protocol version
        - LOG_FORMAT: stint log format version (JSON + CSV)
]]

local APP = {
    NAME    = "Apex",
    VERSION = "0.5.2",
    DATA_RATES = {30, 50, 60, 100, 120},
    TX_PROTOCOL = 2,
    LOG_FORMAT  = 2,
    URL_UPDATE = "https://github.com/fabetabilo/apex-logger/releases",
    URL_DOCS   = "https://github.com/fabetabilo/apex-logger",
}

return APP