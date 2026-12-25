--- tests/unit/layouts/ui/test_change_picker_ergotype_edges.lua

--- ==============================================================================
--- MODULE: Layout Change, Picker And Trainer Edges (Linux)
--- DESCRIPTION:
--- What layouts/ui/layout_manager/change.lua reloads and answers, which page
--- messages reach layouts/ui/emulation_picker.lua, and how layouts/ui/ergotype.lua
--- treats a page, a registry or a manager that does not behave.
--- ==============================================================================

local helpers = require("tests.helpers")

local CHANGE = "layouts.ui.layout_manager.change"

--- A daemon state recording what a change asks of it.
--- @param settings table|nil { reload = function|false, rebuild_raises = boolean }
--- @return table state
--- @return table record
local function daemon(settings)
	settings = settings or {}
	local record = { reloads = 0, rebuilds = 0, emulation = 0, errors = 0 }
	local state = {
		on_config_changed = function()
			record.rebuilds = record.rebuilds + 1
			if settings.rebuild_raises then error("tray gone") end
		end,
	}
	if settings.reload ~= false then
		state.reload_layout_extensions = function()
			record.reloads = record.reloads + 1
			return (settings.reload or function() return true end)()
		end
	end
	return state, record
end

--- An emulation double whose status names one layout.
--- @param record table
--- @param status function
--- @return table
local function emulation(record, status)
	return { status = status, reload_if_started = function() record.emulation = record.emulation + 1 end }
end

--- Applies a change with the shim's errors counted.
--- @param record table
--- @param ... any apply's arguments.
--- @return boolean applied
local function apply(record, ...)
	local Logger = require("core.logger.engine.shim")
	local real = Logger.error
	Logger.error = function() record.errors = record.errors + 1 end
	local ok, applied = pcall(helpers.load_module(CHANGE).apply, ...)
	Logger.error = real
	assert(ok, applied)
	return applied
end

helpers.describe("layout change in place", function()
	helpers.it("needs the daemon state and a layout id", function()
		local Change = helpers.load_module(CHANGE)
		for _, case in ipairs({ { nil, "a" }, { "state", "a" }, { {}, "" }, { {}, 3 }, { {} } }) do
			helpers.assert_eq(pcall(Change.apply, case[1], nil, case[2], false), false)
		end
	end)

	helpers.it("reloads and rebuilds only for the emulated layout or its extension", function()
		local cases = {
			{ label = "emulated", status = function() return { id = "a" } end, emulation = 1, rebuilds = 1 },
			{ label = "another", status = function() return { id = "b" } end, emulation = 0, rebuilds = 0 },
			{ label = "no status table", status = function() return "a" end, emulation = 0, rebuilds = 0 },
			{ label = "raising", status = function() error("broken") end, emulation = 0, rebuilds = 0 },
		}
		for _, case in ipairs(cases) do
			local state, record = daemon()
			helpers.assert_eq(apply(record, state, emulation(record, case.status), "a", false), true, case.label)
			helpers.assert_eq({ record.emulation, record.rebuilds, record.reloads }, { case.emulation, case.rebuilds, 0 },
				case.label)
		end
		for _, port in ipairs({ false, {}, { status = "a" } }) do
			local state, record = daemon()
			helpers.assert_eq(apply(record, state, port or nil, "a", false), true)
			helpers.assert_eq(record.rebuilds, 0)
		end
	end)

	helpers.it("answers false when the extension packs were not reloaded, and still rebuilds", function()
		local cases = {
			{ label = "reloaded", reload = function() return true end, applied = true, errors = 0 },
			{ label = "refused", reload = function() return false end, applied = false, errors = 1 },
			{ label = "vague", reload = function() return "yes" end, applied = false, errors = 1 },
			{ label = "raising", reload = function() error("bad pack") end, applied = false, errors = 1 },
			{ label = "no operation", reload = false, applied = false, errors = 1 },
		}
		for _, case in ipairs(cases) do
			local state, record = daemon({ reload = case.reload })
			helpers.assert_eq(apply(record, state, nil, "a", true), case.applied, case.label)
			helpers.assert_eq({ record.errors, record.rebuilds }, { case.errors, 1 }, case.label)
			helpers.assert_eq(record.reloads, case.reload and 1 or 0, case.label)
		end
	end)

	helpers.it("keeps its answer when the tray cannot be rebuilt or has no rebuild", function()
		local state, record = daemon({ rebuild_raises = true })
		helpers.assert_eq(apply(record, state, nil, "a", true), true)
		helpers.assert_eq(record.errors, 1)
		state, record = daemon()
		state.on_config_changed = nil
		helpers.assert_eq(apply(record, state, nil, "a", true), true)
		helpers.assert_eq(record.errors, 0)
	end)
end)

--- Loads the picker bridge over a manager whose page epoch the test sets.
--- @param body function Receives the bridge, the manager record and a context.
local function with_picker(body)
	local name = "core.ui.ui.webview_manager"
	local saved = { manager = package.loaded[name], window = package.loaded["core.ui.ui.session_window"] }
	local record = { epoch = nil, scripts = {}, shows = 0 }
	package.loaded[name] = {
		show = function()
			record.shows = record.shows + 1
			record.epoch = record.epoch or 4
			return record.refuse ~= true
		end,
		current_epoch = function() return record.epoch end,
		eval_js = function(_, script) record.scripts[#record.scripts + 1] = script; return true end,
	}
	package.loaded["core.ui.ui.session_window"] = nil
	local Bridge = helpers.load_module("layouts.ui.emulation_picker")
	local ok, err = pcall(body, Bridge, record, { epoch = 4 })
	package.loaded[name], package.loaded["core.ui.ui.session_window"] = saved.manager, saved.window
	package.loaded["layouts.ui.emulation_picker"] = nil
	assert(ok, err)
end

local OPTIONS = { choices = function() return { { id = "bepo", label = "bepo" } } end,
	choose = function() return true end }

helpers.describe("emulation picker bridge", function()
	helpers.it("opens one page, answers it, and forgets it once that page closes", function()
		with_picker(function(Bridge, record, context)
			helpers.assert_eq(Bridge.open(OPTIONS), true)
			helpers.assert_nil(Bridge.on_message("ready", nil, context))
			helpers.assert_eq(#record.scripts, 1)
			Bridge.on_window_closed(3)
			Bridge.on_message("ready", nil, context)
			helpers.assert_eq(#record.scripts, 2, "another page's closing changes nothing")
			Bridge.on_window_closed(4)
			Bridge.on_message("ready", nil, context)
			helpers.assert_eq(#record.scripts, 2)
		end)
	end)

	helpers.it("answers nothing after a reset, and reports a refused window", function()
		with_picker(function(Bridge, record, context)
			Bridge.open(OPTIONS)
			Bridge._reset()
			Bridge.on_message("ready", nil, context)
			helpers.assert_eq(#record.scripts, 0)
			record.refuse = true
			helpers.assert_eq(Bridge.open(OPTIONS), false)
		end)
	end)
end)

--- The trainer bridge over a scripted manager, emulation and registry.
--- @param settings table|nil
--- @return table bridge
--- @return table state
--- @return table record
local function trainer(settings)
	settings = settings or {}
	local record = { scripts = {} }
	local state = {
		webview_manager = {
			page_current = settings.page_current or function() return true end,
			eval_js = function(_, script)
				record.scripts[#record.scripts + 1] = script
				if settings.eval_raises then error("page gone") end
				return settings.eval_answer == nil or settings.eval_answer
			end,
		},
		layout_emulation = { status = function() return settings.status end },
		layout_registry = settings.registry or {},
	}
	return helpers.load_module("layouts.ui.ergotype"), state, record
end

local CONTEXT = { app_name = "ergotype", epoch = 1 }

helpers.describe("typing trainer bridge: a page or a port that misbehaves", function()
	helpers.it("names the emulated layout only from an active status with a text id", function()
		for _, status in ipairs({ { active = "yes", id = "a" }, { active = true, id = 3 }, "a", false }) do
			local Bridge, state, record = trainer({ status = status })
			helpers.assert_eq(Bridge.on_message("ready", state, CONTEXT), { handled = true })
			helpers.assert_contains(record.scripts[1], '"layout":""')
		end
	end)

	helpers.it("answers nothing for a page it cannot prove current", function()
		for index, page_current in ipairs({ function() return false end, function() return "yes" end,
			function() error("unknown window") end }) do
			local Bridge, state, record = trainer({ page_current = page_current })
			helpers.assert_nil(Bridge.on_message("ready", state, CONTEXT), "case " .. index)
			helpers.assert_eq(record.scripts, {})
		end
		local Bridge, state = trainer()
		helpers.assert_nil(Bridge.on_message("ready", state, { app_name = "ergotype", epoch = "1" }))
		helpers.assert_nil(Bridge.on_message("ready", state, "context"))
	end)

	helpers.it("reports a push the page did not take", function()
		for _, settings in ipairs({ { eval_answer = false }, { eval_answer = "ok" }, { eval_raises = true } }) do
			local Bridge, state = trainer(settings)
			helpers.assert_eq(Bridge.on_message("ready", state, CONTEXT), { handled = false })
		end
	end)

	helpers.it("answers a failure when the page refuses a corpus script", function()
		local Bridge, state, record = trainer({ eval_answer = false, registry = {
			studio_corpus = function(_, done) done(true, "TABLES", "corpus_failed") end,
		} })
		Bridge.on_message({ action = "studio_corpus", request = 1, id = "fr" }, state, CONTEXT)
		helpers.assert_eq(record.scripts[1], "TABLES")
		helpers.assert_contains(record.scripts[2], '"ok":false')
	end)

	helpers.it("fails loudly when the registry lacks a corpus operation", function()
		local Bridge, state = trainer()
		for _, action in ipairs({ "studio_corpus", "studio_corpus_text" }) do
			local ok, err = pcall(Bridge.on_message, { action = action, request = 1 }, state, CONTEXT)
			helpers.assert_eq(ok, false, action)
			helpers.assert_contains(tostring(err), action .. " operation")
		end
	end)

	helpers.it("shows its window unless the manager refuses or is missing", function()
		local Bridge = trainer()
		local asked = {}
		local function manager(answer)
			return { show = function(name) asked[#asked + 1] = name; return answer end }
		end
		helpers.assert_eq(Bridge.open(manager(nil)), true)
		helpers.assert_eq(Bridge.open(manager(false)), false)
		helpers.assert_eq(Bridge.open(nil), false)
		helpers.assert_eq(Bridge.open({}), false)
		helpers.assert_eq(asked, { "ergotype", "ergotype" })
		helpers.assert_eq(Bridge.APP_NAME, "ergotype")
	end)
end)

--- Runs a body with the shim lines of one level counted.
--- @param level string
--- @param body function
--- @return number lines
local function lines_of(level, body)
	local Logger = require("core.logger.engine.shim")
	local real, lines = Logger[level], 0
	Logger[level] = function() lines = lines + 1 end
	local ok, err = pcall(body)
	Logger[level] = real
	assert(ok, err)
	return lines
end

helpers.describe("typing trainer bridge: the daemon's own ports", function()
	helpers.it("uses the daemon's modules when the state injects none", function()
		local record = { scripts = {} }
		local stubs = {
			["core.ui.ui.webview_manager"] = { page_current = function() return true end,
				eval_js = function(_, script) record.scripts[#record.scripts + 1] = script; return true end },
			["layouts.engine.registry.emulation"] = { status = function() return { active = true, id = "live" } end },
			["layouts.engine.registry.registry"] = {
				studio_corpus = function(_, done) done(true, "TABLES") end,
				studio_corpus_text = function(_, done) done(true, "foo") end,
			},
		}
		local saved = {}
		for name, stub in pairs(stubs) do saved[name], package.loaded[name] = package.loaded[name], stub end
		local ok, err = pcall(function()
			local Bridge = helpers.load_module("layouts.ui.ergotype")
			Bridge.on_message("ready", nil, CONTEXT)
			Bridge.on_message({ action = "studio_corpus", request = 1, id = "fr" }, nil, CONTEXT)
			Bridge.on_message({ action = "studio_corpus_text", request = 2, path = "p", sha256 = "s", bytes = 3 },
				nil, CONTEXT)
		end)
		for name in pairs(stubs) do package.loaded[name] = saved[name] end
		assert(ok, err)
		helpers.assert_eq(#record.scripts, 4)
		helpers.assert_true(record.scripts[1]:match('^if%(window%.initData%) window%.initData%(%{.*"layout":"live".*%}%)$')
			~= nil, record.scripts[1])
		helpers.assert_eq(record.scripts[2], "TABLES")
	end)

	helpers.it("refuses a push for a page that closed while it was being prepared", function()
		local live = true
		local Bridge, state, record = trainer({ page_current = function() return live end })
		state.layout_emulation.status = function() live = false; return {} end
		helpers.assert_eq(Bridge.on_message("ready", state, CONTEXT), { handled = false })
		helpers.assert_eq(record.scripts, {})
	end)

	helpers.it("drops a late corpus for a closed page without calling it refused", function()
		local live, done = true, nil
		local Bridge, state, record = trainer({ page_current = function() return live end,
			registry = { studio_corpus = function(_, callback) done = callback end } })
		Bridge.on_message({ action = "studio_corpus", request = 1, id = "fr" }, state, CONTEXT)
		live = false
		helpers.assert_eq(lines_of("error", function() done(true, "TABLES") end), 0)
		helpers.assert_eq(record.scripts, {})
	end)

	helpers.it("names the missing registry operation exactly", function()
		for _, action in ipairs({ "studio_corpus", "studio_corpus_text" }) do
			local Bridge, state = trainer()
			local _, err = pcall(Bridge.on_message, { action = action, request = 1 }, state, CONTEXT)
			helpers.assert_eq(err, "the layout registry exposes no " .. action .. " operation")
		end
	end)

	helpers.it("warns once for each refused message", function()
		local Bridge, state = trainer({ registry = { studio_corpus = function() end } })
		for index, call in ipairs({
			function() Bridge.on_message("ready", state, nil) end,
			function() Bridge.on_message({ action = "studio_save" }, state, CONTEXT) end,
			function() Bridge.on_message({ action = "studio_corpus" }, state, CONTEXT) end,
		}) do
			helpers.assert_eq(lines_of("warn", call), 1, "case " .. index)
		end
		helpers.assert_eq(lines_of("error", function() Bridge.open(nil) end), 1)
	end)
end)

helpers.describe("typing trainer bridge: an answer that cannot be prepared", function()
	--- Asks for ready with an encoder that fails; `page_gone` closes the page meanwhile.
	--- @return table outcome { handled, errors, scripts }
	local function ready_with(encode, page_gone)
		local Json = require("core.text.engine.json")
		local live, real, handled = true, Json.encode, nil
		local Bridge, state, record = trainer({ page_current = function() return live end })
		state.layout_emulation.status = function() live = not page_gone; return {} end
		Json.encode = encode
		local ok, errors = pcall(lines_of, "error", function() handled = Bridge.on_message("ready", state, CONTEXT).handled end)
		Json.encode = real
		assert(ok, errors)
		return { handled, errors, #record.scripts }
	end

	helpers.it("reports a payload the encoder refuses, unless its page closed first", function()
		for label, encode in pairs({ raises = function() error("not JSON") end, empty = function() return nil end }) do
			helpers.assert_eq(ready_with(encode, false), { false, 1, 0 }, label)
			helpers.assert_eq(ready_with(encode, true), { false, 0, 0 }, label .. ", page gone")
		end
	end)

	helpers.it("runs no corpus in a page that closes as the corpus arrives", function()
		local asked, done = 0, nil
		local Bridge, state, record = trainer({
			-- The page answers the message and the arrival, then it is gone.
			page_current = function() asked = asked + 1; return asked <= 2 end,
			registry = { studio_corpus = function(_, callback) done = callback end },
		})
		Bridge.on_message({ action = "studio_corpus", request = 1, id = "fr" }, state, CONTEXT)
		helpers.assert_eq(lines_of("error", function() done(true, "TABLES") end), 1, "the tables were not run")
		helpers.assert_eq(record.scripts, {})
	end)
end)

helpers.describe("layout change log lines", function()
	helpers.it("opens and closes the extension reload", function()
		local state = daemon()
		local started, succeeded = 0, 0
		started = lines_of("start", function()
			succeeded = lines_of("success", function() helpers.load_module(CHANGE).apply(state, nil, "a", true) end)
		end)
		helpers.assert_eq({ started, succeeded }, { 1, 1 })
	end)
end)

return true
