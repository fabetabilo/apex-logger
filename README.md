<p align="center">
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/logo.png">
  <source media="(prefers-color-scheme: light)" srcset="docs/images/logo-d.png">
  <img width="400" alt="Apex-logger" src="docs/images/logo-d.png">
</picture>
</p>

---

<p align="center">
Apex Datalogger is an offline-first telemetry tool, capturing over 180 channels of data per lap with precise timestamping for post-session analysis while also offering built-in live telemetry streaming over UDP, running independently or alongside local logging.
</p>

<h4 align="center"><strong>
<a href="#installation">Installation</a> - <a href="#features">Features</a>
</br>
<a href="#logging">Logging</a> - <a href="#live-telemetry">Live Telemetry</a> - <a href="https://fabetabilo.github.io/apex-docs/datalogger/getting-started/">Usage Guide</a>
</strong></h4>

<div align="center">
  <a href="/CHANGELOG.md">
    <img src="https://img.shields.io/badge/CHANGELOG-v0.5-0097A7?style=flat-square&logo=gitbook&logoColor=white&labelColor=0969DA" alt="Changelog">
  </a>
</div>

<h4 align="center">for</h4>
<p align="center">
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/ac.png">
  <source media="(prefers-color-scheme: light)" srcset="docs/images/ac-d.png">
  <img width="140" alt="Assetto Corsa" src="docs/images/ac-d.png">
</picture>
</p>

## Installation

#### Requirements
- Content Manager
- CSP v0.2.8 or higher (always recommended to use latest stable version)

#### Installation

- Download the [latest release](https://github.com/fabetabilo/apex-logger/releases/latest/download/Apex.zip) and extract the ZIP file.
- Copy `apps` folder to the AC root folder `..\steamapps\common\assettocorsa` manually.

If everything went well, two apps should be accesible in the session sidebar:

<p align="center">
<img src="docs/vid/sidebar.gif" alt="sidebar" width="300">
</p>

> Note: In case you are having issues with the app installation, check the extended [installation guide](https://fabetabilo.github.io/apex-docs/datalogger/installation/)

<p align="center">
<img src="docs/vid/usage0.gif" alt="sidebar" width="800">
</p>
<p align="center">
  <sub><i>Apex Hud & Apex Settings apps</i></sub>
</p>

## Logging

Logging is simple: hit the **LOG** mode checkbox and all channel groups are recorded. To choose groups and sampling rate, enable **Advanced settings** in the Settings tab. The logger stores each stint in the `apps/lua/apex/laps/` folder. 

https://github.com/user-attachments/assets/200624fc-1d2c-4988-9f78-9cbbd2cfce6f
<p align="center">
  <sub><i>LOG mode feature</i></sub>
</p>

## Live Telemetry

The video demonstrates **TX** mode, streaming the car telemetry over UDP in real time to a live dashboard.

https://github.com/user-attachments/assets/42b2eb4e-1ad2-4351-ae76-0a0f5527965e
<p align="center">
  <sub><i>Note: TX mode feature used on testing dashboard</i></sub>
</p>


## Features

Apex Datalogger logs data the same way a real datalogger in motorsports would, but instead of writing to an SD card, the sim telemetry is saved stint by stint to a dedicated laps folder inside the app directory `apps/lua/apex/laps/`.

- **Fully automatic**: install once and let it run in the background, no need to keep the app window open. Keeping the HUD active is recommended just to check the logger mode status.
- **Stint-based logging**: each stint is saved as a single CSV file, with automatic detection of invalid stints. Data is written to disk every second, so a game crash loses at most the last second.
- **Local logging & UDP streaming**: capture telemetry locally, stream it live over UDP, or run both at the same time, each mode works independently.
- **LOG mode**: for saving laps locally.
- **TX mode**: for transmitting telemetry over UDP to a specific IP and port.
- **Single-logic channel selection**: with **Advanced settings** enabled, choose which channel groups to log or stream. When disabled, all groups are logged and sent. Note that the same selection drives both the local log and the UDP stream, so both modes always carry the same data.
- **Performance by design**: unselected channel groups are never read, keeping overhead low no matter how many channels are available.
- **180+ channels across 12 groups**: For more channel information check the [channel](./docs/CHANNELS.md) docs.
- **Extended Control app integration**: map buttons to toggle LOG and TX modes on and off.
- **Stint exports**: stints are exported with a customizable driver name and timestamps.
- **Stint CSV export**: every sample carries its time in seconds from the stint start, and a JSON log per stint stores the session details, lap times and lap markers.
- **Built-in console**: shows live datalogger status and a running log of completed laps, including lap time, outlap flag, and invalid-lap flag.
- **Session mode support**: Hotlap, Practice, and Race are supported; other modes are untested.
- **Track export:** extract circuit centerline, inner/outer track borders, per-point surface elevation, lap splits, and bounding box to a JSON format.
- **Car export:** extract the car's tyre compounds, their ideal pressures, temperature curves and grip physics parameters, plus its steering ratio, to a JSON format.
- **Two in-game modules**:
    - **Apex Settings** — configure channel groups, modes, and export options.
    - **Apex HUD** — a simple, at-a-glance display of what the app is doing, with two indicators showing the current LOG and TX status.



---

<p align="center">
</br>
All names, logos, external apps and brands are the property of their respective owners. Use of these names does not imply endorsement.
</p>
