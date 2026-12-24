--- tests/unit/core/ui/adapters/test_system_accessibility_gio.lua

--- ==============================================================================
--- MODULE: Reading the Desktop's Accessibility Settings through GIO (Linux)
--- DESCRIPTION:
--- GIO aborts the whole daemon on an unknown schema or key, and a read inside a
--- draw holds the keyboard. These cases drive the adapter's own reader over a
--- GIO double that records every call the real library would abort on, and hold
--- the loop's queue themselves: what is looked up, when it is read again, what
--- is reported and how often.
--- ==============================================================================

local h = require("tests.helpers")

local MODULE = "core.ui.adapters.system_accessibility"
local LOOP = "core.events.loop"
local LOGGER = "core.logger.engine.shim"
local restore_loaded = h.keep_loaded({ MODULE, LOOP, LOGGER, "lgi" })

local READER = "org.gnome.desktop.a11y.applications"
local CONTRAST = "org.gnome.desktop.a11y.interface"
local INTERFACE = "org.gnome.desktop.interface"
local REFRESH_S = require("core.timing.engine.timings").sec("tooltip", "accessibility_settings_refresh_ms")

--- The four settings of a desktop where each differs from the unread answer.
--- @return table schemas { [schema] = { [key] = value } }
local function everything_on()
	return {
		[READER] = { ["screen-reader-enabled"] = true },
		[CONTRAST] = { ["high-contrast"] = true },
		[INTERFACE] = { ["enable-animations"] = false, ["text-scaling-factor"] = 1.25 },
	}
end

--- Installs a GIO double answering from `schemas`.
--- @param schemas table|nil Nil for a machine with no schema at all.
--- @return table gio { opened, aborts }: schemas opened, and calls GIO aborts on.
local function install_gio(schemas)
	local gio = { opened = {}, aborts = {} }
	local source = { lookup = function(_, id, recursive)
		-- Not recursive, only the first directory of XDG_DATA_DIRS is searched.
		if not recursive or not schemas[id] then return nil end
		return { id = id, has_key = function(_, key) return schemas[id][key] ~= nil end }
	end }
	package.loaded["lgi"] = { require = function(name)
		assert(name == "Gio", "unexpected namespace " .. tostring(name))
		return {
			SettingsSchemaSource = { get_default = function() return schemas and source or nil end },
			Settings = { new_full = function(schema)
				if not schema then gio.aborts[#gio.aborts + 1] = "settings without a schema"; error("abort") end
				gio.opened[#gio.opened + 1] = schema.id
				return { get_value = function(_, key)
					if schemas[schema.id][key] == nil then gio.aborts[#gio.aborts + 1] = key; error("abort") end
					return { value = schemas[schema.id][key] }
				end }
			end },
		}
	end }
	return gio
end

--- Loads the adapter over a loop the test turns and a recording logger.
--- @return table module, table log { queue, reports, turn }
local function load_settings()
	local log = { queue = {}, reports = {} }
	function log.turn()
		local queue = log.queue
		log.queue = {}
		for _, callback in ipairs(queue) do callback() end
	end
	package.loaded[LOOP] = { defer = function(callback)
		assert(type(callback) == "function", "defer needs a function")
		log.queue[#log.queue + 1] = callback
		return true
	end }
	local logger = h.make_logger_stub()
	for _, level in ipairs({ "debug", "info", "warn", "error" }) do
		logger[level] = function(source, message, ...)
			h.assert_eq(source, MODULE, "the log names its module")
			log.reports[#log.reports + 1] = { level = level, text = message:format(...) }
		end
	end
	package.loaded[LOGGER] = logger
	package.loaded[MODULE] = nil
	return require(MODULE), log
end

--- The reports of one level, and the last of them.
--- @return number count, string|nil text
local function reported(log, level)
	local count, text = 0, nil
	for _, report in ipairs(log.reports) do
		if report.level == level then count, text = count + 1, report.text end
	end
	return count, text
end

local UNREAD = { screen_reader = false, high_contrast = false, reduce_motion = false, text_scale = 1 }

h.describe("the desktop's accessibility settings through GIO", function()
	h.it("(a11y-settings-in-process) reads the four settings, each schema opened once", function()
		local schemas = everything_on()
		local gio = install_gio(schemas)
		local module, log = load_settings()
		h.assert_eq(module.start(100), true)
		h.assert_eq(module.settings(100), UNREAD, "nothing is read inside the start")
		h.assert_eq(#log.queue, 1, "the first read waits for the loop's next turn")
		log.turn()
		h.assert_eq(module.settings(100), { screen_reader = true, high_contrast = true, reduce_motion = true, text_scale = 1.25 })
		h.assert_eq((reported(log, "debug")), 5, "the start and each setting that is on are noted")
		local before = #log.reports
		schemas[CONTRAST]["high-contrast"] = false
		module.settings(100 + REFRESH_S)
		log.turn()
		h.assert_eq(module.settings(100 + REFRESH_S).high_contrast, false)
		h.assert_eq(gio.opened, { READER, CONTRAST, INTERFACE }, "a refresh reuses the opened settings")
		h.assert_eq(#log.reports - before, 1, "a refresh tells what changed and nothing else")
		h.assert_eq({ (reported(log, "info")), #gio.aborts }, { 0, 0 })
	end)

	h.it("(a11y-settings-in-process) never asks GIO for a schema or a key it does not have", function()
		local schemas = everything_on()
		schemas[CONTRAST] = nil
		schemas[INTERFACE]["text-scaling-factor"] = nil
		local gio = install_gio(schemas)
		local module, log = load_settings()
		module.start(100)
		log.turn()
		h.assert_eq(module.settings(100), { screen_reader = true, high_contrast = false, reduce_motion = true, text_scale = 1 })
		h.assert_eq(gio.aborts, {}, "GIO aborts the daemon on either")
		local count, text = reported(log, "info")
		h.assert_eq(count, 1, "two unread settings are reported once")
		h.assert_true(text:find(CONTRAST .. " high-contrast", 1, true) ~= nil, "the report names the setting: " .. text)
	end)

	h.it("(a11y-settings-in-process) a setting that stops answering keeps its last value", function()
		local schemas = everything_on()
		install_gio(schemas)
		local module, log = load_settings()
		module.start(100)
		log.turn()
		schemas[INTERFACE] = {}
		-- What a failed read raises is no answer, even when it looks like one.
		schemas[READER] = setmetatable({}, { __index = function() error(false) end })
		module.settings(200)
		log.turn()
		h.assert_eq(module.settings(200), { screen_reader = true, high_contrast = true, reduce_motion = true, text_scale = 1.25 })
	end)

	h.it("(a11y-settings-in-process) without GIO or its schemas, says why once and queues nothing", function()
		local cases = {
			{ name = "no schema", install = function() install_gio(nil) end, why = "no GSettings schema" },
			{ name = "no lgi", why = "no lgi here", install = function()
				package.loaded["lgi"] = { require = function() error("no lgi here") end }
			end },
		}
		for _, case in ipairs(cases) do
			case.install()
			local module, log = load_settings()
			h.assert_eq(module.start(100), true, case.name)
			h.assert_eq(module.settings(200), UNREAD, case.name)
			h.assert_eq(#log.queue, 0, case.name .. ": there is nothing to read later")
			local count, text = reported(log, "info")
			h.assert_eq(count, 1, case.name)
			h.assert_true(text:find(case.why, 1, true) ~= nil, case.name .. ": " .. text)
		end
	end)
end)

h.describe("the refresh of the desktop's accessibility settings", function()
	h.it("(a11y-refresh-off-the-draw) an answer is fresh until its period ends, by the given clock or the system's", function()
		install_gio(everything_on())
		local module, log = load_settings()
		h.assert_eq(module.ensure_started(1000), true)
		log.turn()
		module.settings(1000 + REFRESH_S - 0.001)
		h.assert_eq(#log.queue, 0, "just before the period")
		module.settings(1000 + REFRESH_S)
		module.settings(1000 + 3 * REFRESH_S)
		h.assert_eq(#log.queue, 1, "at the period, one read however many draws ask")
		log.turn()

		local os_time = os.time
		os.time = function() return 1000 + 3 * REFRESH_S + 1 end
		local ok, err = pcall(function()
			module.settings()
			h.assert_eq(#log.queue, 0, "still fresh by the system's clock")
			os.time = function() return 1000 + 4 * REFRESH_S end
			module.settings()
			h.assert_eq(#log.queue, 1, "stale by the system's clock")
		end)
		os.time = os_time
		if not ok then error(err, 0) end
	end)

	h.it("(a11y-linux-settings) one start only, and a second one asked for by name is a warning", function()
		install_gio(everything_on())
		local module, log = load_settings()
		h.assert_eq(module.start(100), true)
		h.assert_eq(module.ensure_started(200), false)
		h.assert_eq((reported(log, "warn")), 0, "a second surface is no mistake")
		h.assert_eq(module.start(200), false)
		h.assert_eq((reported(log, "warn")), 1)
		h.assert_eq(#log.queue, 1, "neither reads anything")
	end)

	h.it("(a11y-linux-text-scale) takes the whole range the schema accepts, and no more", function()
		local module = load_settings()
		local scale = module.KEYS[4]
		for _, case in ipairs({ { 0.49, nil }, { 0.5, 0.5 }, { 3, 3 }, { 3.01, nil } }) do
			h.assert_eq({ got = module.interpret(scale, case[1]) }, { got = case[2] }, "scale " .. case[1])
		end
	end)
end)

h.describe("naming a drawn window for AT-SPI", function()
	--- A window whose accessible records what it is told.
	--- @return table window, table told
	local function window_double()
		local told = {}
		return { get_accessible = function()
			return {
				set_role = function(_, role) told.role = role or "none" end,
				set_name = function(_, name) told.name = name end,
			}
		end }, told
	end

	h.it("(a11y-linux-drawn) sets the name, and the role only when one is given", function()
		local module, log = load_settings()
		local atk = { Role = { NOTIFICATION = "notification" } }
		local window, told = window_double()
		h.assert_eq(module.name_window(window, atk, "NOTIFICATION", "72 WPM"), true)
		h.assert_eq(told, { role = "notification", name = "72 WPM" })
		window, told = window_double()
		-- lgi hands a namespace over as a userdata on some versions.
		h.assert_eq(module.name_window(window, newproxy(), nil, "80 WPM"), true)
		h.assert_eq(told, { name = "80 WPM" }, "the window keeps its own role")
		h.assert_eq(#log.reports, 0)
	end)

	h.it("(a11y-linux-drawn) says that a window is left unnamed", function()
		local module, log = load_settings()
		local window, told = window_double()
		for _, atk in ipairs({ false, "Atk" }) do
			h.assert_eq(module.name_window(window, atk or nil, nil, "72 WPM"), false)
		end
		h.assert_eq(told, {})
		h.assert_eq(#log.reports, 0, "a machine without Atk is no failure")
		h.assert_eq(module.name_window({}, {}, nil, "72 WPM"), false)
		h.assert_eq((reported(log, "debug")), 1, "a window that refuses is noted")
	end)
end)

restore_loaded()
