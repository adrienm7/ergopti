--- tests/hardware/core/run_accessibility_settings.lua

--- ==============================================================================
--- MODULE: Accessibility Settings Read In Process (real GIO)
--- DESCRIPTION:
--- core/ui/adapters/system_accessibility.lua reads four GNOME settings through
--- GIO instead of starting gsettings. The unit tests replace GIO, so only this
--- script proves that the binding answers what gsettings answers.
---
--- WHAT IT PINS:
--- 1. A change another program makes is in the next reading, without a GLib
---    main loop: the daemon runs libuv's.
--- 2. An unknown schema or key is no answer. GIO itself aborts the process.
--- 3. A reading of the four settings stays below READ_BUDGET_MS, a fifth of
---    what starting one child costs.
---
--- HOW TO RUN IT (run_desktop_actions_live.sh does it in CI), with a private bus and home so no real setting changes:
---   HOME=$(mktemp -d) LUA_PATH="./?.lua;./?/init.lua;../_shared/?.lua;../_shared/?/init.lua;;" \
---     dbus-run-session -- luajit tests/hardware/core/run_accessibility_settings.lua
--- Exit 0 = every assertion held. 1 = a failure. 2 = no lgi, gsettings or bus.
--- ==============================================================================

local luv = require("luv")
-- This process owns the trusted command resolver (no test helpers here).
require("tests.support.core.system_commands_init")
local Shell = require("core.process.adapters.shell_runner")

local READ_BUDGET_MS = 1
local READS = 50

if not os.getenv("DBUS_SESSION_BUS_ADDRESS") or not pcall(require, "lgi")
	or not Shell.has_command("gsettings")
	or not Shell.run("gsettings list-keys org.gnome.desktop.a11y.interface > /dev/null 2>&1") then
	io.stderr:write("ENVIRONMENT: lgi, gsettings with GNOME's schemas and a session bus are needed\n")
	os.exit(2)
end

local EventLoop = require("core.events.loop")
local Settings = require("core.ui.adapters.system_accessibility")

--- Changes one setting as the desktop's own panel would.
local function set(schema, key, value)
	assert(Shell.run("gsettings set " .. schema .. " " .. key .. " " .. value), "gsettings refused " .. key)
end

local now = 0
--- The settings after a refresh.
local function read()
	now = now + 1000
	Settings.settings(now)
	EventLoop._run_idle_tick()
	return Settings.settings(now)
end

set("org.gnome.desktop.a11y.interface", "high-contrast", "false")
table.insert(Settings.KEYS, { schema = "org.example.missing", key = "nothing", field = "missing_schema", on = true })
table.insert(Settings.KEYS, { schema = "org.gnome.desktop.interface", key = "nothing", field = "missing_key", on = true })
assert(Settings.start(now))
local first = read()
assert(first.high_contrast == false and first.reduce_motion == false and first.text_scale == 1, "the desktop's defaults")
assert(first.missing_schema == nil and first.missing_key == nil, "an unknown setting is no answer")

set("org.gnome.desktop.a11y.interface", "high-contrast", "true")
set("org.gnome.desktop.a11y.applications", "screen-reader-enabled", "true")
set("org.gnome.desktop.interface", "enable-animations", "false")
set("org.gnome.desktop.interface", "text-scaling-factor", "1.5")
local changed = read()
assert(changed.high_contrast == true and changed.screen_reader == true and changed.reduce_motion == true
	and changed.text_scale == 1.5, "a change made by another program is in the next reading")

local started = luv.hrtime()
for _ = 1, READS do read() end
local mean_ms = (luv.hrtime() - started) / 1e6 / READS
print(string.format("accessibility settings: %.3f ms per reading (budget %.1f)", mean_ms, READ_BUDGET_MS))
assert(mean_ms < READ_BUDGET_MS, "a reading is over its budget")
