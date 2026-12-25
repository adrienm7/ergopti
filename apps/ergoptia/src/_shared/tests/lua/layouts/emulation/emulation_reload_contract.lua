--- _shared/tests/lua/layouts/emulation/emulation_reload_contract.lua

--- ==============================================================================
--- MODULE: Layout Emulation Session Build Contract
--- DESCRIPTION:
--- Drives layouts/engine/emulation/reload.lua over recording doubles of the
--- emulation engine: what each step receives, which status the driver reads,
--- and that a layout that cannot be emulated is reported and leaves the system
--- layout typing.
--- ==============================================================================

local M = {}

local MODULE = "layouts.engine.emulation.reload"
local ENGINE = "layouts.engine.composer.keylayout_emulation"
local SOURCE = "layouts.engine.composer.source_emulation"

local function doubles(env)
	return {
		[ENGINE] = {
			load = function(...) env.loaded = { ... }; return "model" end,
			row_map = function(...) env.mapped = { ... }; return "rows" end,
			new_session = function(...) env.sessioned = { ... }; return "session" end,
			configure = function(session, options)
				if env.broken then error("broken options", 0) end
				env.configured = { session, options }
			end,
		},
		[SOURCE] = {
			compile = function(table_) return "compiled " .. table_ end,
			new_session = function(compiled) return "extras of " .. compiled end,
		},
	}
end

-- The chord letters of the QWERTY choice.
local QWERTY = { KeyA = "a" }

--- Builds once over the doubles and returns (ok, state, env).
local function build(settings, source, hooks, broken)
	local env = { logs = {}, asked = {}, broken = broken }
	local saved = { [MODULE] = package.loaded[MODULE] }
	for name, double in pairs(doubles(env)) do
		saved[name] = package.loaded[name]
		package.loaded[name] = double
	end
	package.loaded[MODULE] = nil
	local logger = {}
	for _, level in ipairs({ "info", "error" }) do
		logger[level] = function(tag, message, ...)
			env.logs[#env.logs + 1] = { level = level, tag = tag, text = string.format(message, ...) }
		end
	end
	local ok, state
	local called, failure = xpcall(function()
		ok, state = require(MODULE).build({
			source = function(id) env.asked[#env.asked + 1] = id; return source, "no copy" end,
			keycodes = function() return "keycodes" end,
			registry = function() return "registry" end,
			shortcut_layouts = function()
				env.chord_reads = (env.chord_reads or 0) + 1
				return { layouts = { qwerty = QWERTY } }
			end,
		}, settings, hooks, logger, "tag")
	end, debug.traceback)
	for _, name in ipairs({ MODULE, ENGINE, SOURCE }) do package.loaded[name] = saved[name] end
	if not called then error(failure, 0) end
	return ok, state, env
end

local SETTINGS = { id = "ergol", base = true, alt_gr = false, layout = { "rows" }, number_row = "digits", edges = true,
	shortcut_layout = "own" }

local function source(extra)
	return { text = "xml", convention = "mac", composer = true, emulation = extra }
end

local function off_cases(helpers)
	helpers.it("reads nothing while no layout or no layer is selected", function()
		for _, settings in ipairs({ { base = true }, { id = "ergol", base = false, alt_gr = false } }) do
			local ok, state, env = build(settings, source())
			helpers.assert_eq(ok, true)
			helpers.assert_eq(state.status.active, false)
			helpers.assert_eq(state.status.id, settings.id)
			helpers.assert_nil(state.status.error)
			helpers.assert_nil(state.session)
			helpers.assert_eq(#env.asked, 0)
			helpers.assert_eq(env.logs[1].level, "info")
		end
	end)

	helpers.it("reports a layout it cannot read and leaves the system layout", function()
		local ok, state, env = build(SETTINGS, nil)
		helpers.assert_eq(ok, false)
		helpers.assert_eq(env.asked[1], "ergol")
		helpers.assert_eq(state.status.active, false)
		helpers.assert_eq(state.status.id, "ergol")
		helpers.assert_eq(state.status.error, "no copy")
		helpers.assert_nil(state.session)
		helpers.assert_eq(env.logs[1].level, "error")
		helpers.assert_eq(env.logs[1].tag, "tag")
	end)

	helpers.it("reports a layout the engine refuses", function()
		local ok, state, env = build(SETTINGS, source(), nil, true)
		helpers.assert_eq(ok, false)
		helpers.assert_eq(state.status.active, false)
		helpers.assert_eq(state.status.id, "ergol")
		helpers.assert_eq(state.status.error, "broken options")
		helpers.assert_nil(state.session)
		helpers.assert_eq(#env.logs, 1)
		helpers.assert_eq(env.logs[1].level, "error")
	end)
end

local function on_cases(helpers)
	helpers.it("builds the session from the source, the key codes and the settings", function()
		local ok, state, env = build(SETTINGS, source("records"))
		helpers.assert_eq(ok, true)
		helpers.assert_eq(state.session, "session")
		helpers.assert_eq(state.extras, "extras of compiled records")
		helpers.assert_eq(state.status.active, true)
		helpers.assert_eq(state.status.id, "ergol")
		helpers.assert_nil(state.status.error)
		helpers.assert_eq(env.loaded[1], "xml")
		helpers.assert_eq(env.loaded[2], "keycodes")
		helpers.assert_eq(env.loaded[3], "mac")
		helpers.assert_eq(env.loaded[4].composer, true)
		helpers.assert_eq(env.sessioned[1], "model")
		helpers.assert_eq(env.sessioned[2], "rows")
		helpers.assert_eq(env.mapped[1], "registry")
		helpers.assert_true(env.mapped[2] == require("core.text.engine.json").is_null)
		local options = env.configured[2]
		helpers.assert_eq(env.configured[1], "session")
		helpers.assert_eq(options.base, true)
		helpers.assert_eq(options.alt_gr, false)
		helpers.assert_true(options.layout == SETTINGS.layout)
		helpers.assert_eq(options.number_row, "digits")
		helpers.assert_eq(options.edges, true)
		helpers.assert_nil(options.shortcut_cells, "the layout keeps its own shortcuts")
		helpers.assert_nil(env.chord_reads, "and no shortcut table is read")
		helpers.assert_eq(env.logs[1].level, "info")
	end)

	helpers.it("passes the shortcut letters of the chosen layout to the session", function()
		local settings = {}
		for name, value in pairs(SETTINGS) do settings[name] = value end
		settings.shortcut_layout = "qwerty"
		local ok, _, env = build(settings, source())
		helpers.assert_eq(ok, true)
		helpers.assert_true(env.configured[2].shortcut_cells == QWERTY)
		helpers.assert_eq(env.chord_reads, 1)
	end)

	helpers.it("lets the driver add options and complete the status", function()
		local given = source()
		local ok, state, env = build(SETTINGS, given, {
			configure = function(options, from) options.extra, options.from = "driver", from end,
			status = function(status, from) status.number_row = from end,
		})
		helpers.assert_eq(ok, true)
		helpers.assert_nil(state.extras)
		helpers.assert_eq(env.configured[2].extra, "driver")
		helpers.assert_true(env.configured[2].from == given)
		helpers.assert_true(state.status.number_row == given)
	end)
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	helpers.describe("layout emulation session build (shared contract)", function()
		off_cases(helpers)
		on_cases(helpers)
	end)
end

return M
