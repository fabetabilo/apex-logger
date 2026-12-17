# Changelog

## [0.5.2] - 2026-12-14

### Added
- New LOG and TX status bars in the Logging tab with a status tooltip.
- Car Exporter: the JSON now carries a `brakes` block from `brakes.ini`: max torque, front share and, per axle, the brake temperature performance curve plus its thermal model parameters.
- New tyre information and brakes in the Data tab: the fitted tyre compound, the ideal temperature window of tyres and brakes, and ideal pressures.

### Changed
- Stint files are now saved to `apps/lua/apex/stints/`.

## [0.5] - 2026-11-30

### Added
- **Advanced settings:** new checkbox in the Settings tab, disabled by default and locked while logging. When disabled, all channel groups are logged and sent, and the group and sampling rate selectors are locked (the saved rate is kept). Existing settings with deselected groups start with it enabled.
- **Car Exporter tyre physics:** each compound now carries its grip parameters (`FZ0`, `LS_EXPY`, `FRICTION_LIMIT_ANGLE`, `FLEX_GAIN`, `DCAMBER_0/1`, `DCAMBER_LUT` curve, `DY0`), plus the car's steering ratio and lock, for external tyre-grip analysis. JSON `formatVersion` is now `2`.
- **Car Exporter tool:** new section in the Tools tab that extracts the current car's tyre data to `cars/<carId>.json`, for external visualizers.
- **Track Exporter tool with elevation:** the exported JSON now carries a surface height per outline form AI spline for external visualizers.

## [0.3] - 2026-11-02

### Added
- **Track Exporter tool:** new Tools tab in Settings window to extract track information (centerline, left and right borders, lap sectors, bounding box, and start/finish angle) to a standardized JSON file using CSP AI spline (for external telemetry visualizers).

## [0.2.6] - 2026-10-26

### Added

- **TX protocol version and sequence number:** every UDP packet carries a sequence number.
- **Selectable rate for fast groups:** `input`, `gps`, `tires_dyn`, `gforce` and `susp`.
- **Crash safety:** stint log data is written to disk every second. If the game crashes, the stint CSV is kept so its data can be recovered.
- **Settings locked while logging:** channel groups and sampling rates settings are now locked while logging.

### Changed

- **One CSV per stint:** each stint is recorded to a single `log_<...>.csv` file instead of one CSV per lap.
- **TX packet format:** new format `APEX|<protocol>|<seq>|<group>|<rate>|<clock>|<sessionTimeLeft>|<values>` (with protocol number).
- **Stint logged files:** log values are written with 9 significant digits. This keeps every float32 value from CSP exact and makes log files about 27% smaller.
- **File names:** stint log CSV and log JSON names include the track id and car id, and use a full date-time tag.

### Fixed

- **Pause and replay:** channels are no longer sampled while the game is paused or a replay is active.


## [0.2] - 2026-08-13

### Added

- Lap logging to CSV files (per lap), with a JSON log per stint.
- Live telemetry streaming over UDP.
- 180+ channels in 12 groups, with group selection shared by LOG and TX.
- Apex HUD window with LOG and TX status, and blink states.
- Extended Controls buttons to toggle LOG and TX.
- Python buffer app for damper data.
- Car data and aeromap detection.
- Persistent settings.

[0.5.2]: https://github.com/fabetabilo/apex-logger/releases/tag/v0.6
[0.5]: https://github.com/fabetabilo/apex-logger/releases/tag/v0.5
[0.3]: https://github.com/fabetabilo/apex-logger/releases/tag/v0.3
[0.2.6]: https://github.com/fabetabilo/apex-logger/releases/tag/v0.2.6
[0.2]: https://github.com/fabetabilo/apex-logger/releases/tag/v0.2
