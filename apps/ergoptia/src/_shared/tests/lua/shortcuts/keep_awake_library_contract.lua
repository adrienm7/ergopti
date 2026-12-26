--- _shared/tests/lua/shortcuts/keep_awake_library_contract.lua

--- ==============================================================================
--- MODULE: Anti-Sleep Library Contract
--- DESCRIPTION:
--- What the shared library store does with the driver's ports, over an
--- in-memory configuration folder: where the document lives, what a broken one
--- leaves behind, what an edit writes and reports, the run of the auto-clicker
--- and the rows of the menu.
--- ==============================================================================

local M = {}

local Json = require("core.text.engine.json")
local Library = require("shortcuts.engine.keep_awake.library")
local Menu = require("shortcuts.engine.keep_awake.menu")

local INDEX = "/cfg|auto_click|presets.json"

local function assert_refuses(helpers, fn, fragment, label)
	local ok, err = pcall(fn)
	helpers.assert_eq(ok, false, label .. " is refused")
	helpers.assert_true(tostring(err):find(fragment, 1, true) ~= nil,
		label .. " says « " .. fragment .. " », got: " .. tostring(err))
end

--- A library over in-memory ports, with everything it did recorded.
local function world(shared, saved)
	local w = { files = {}, logs = {}, ensured = {}, writes = 0, reads = 0, problems = {}, clicks = 0 }
	w.files[INDEX] = saved
	w.ports = {
		os_name = "linux", separator = "|",
		read_shared = function(relative)
			local handle = assert(io.open(shared(relative), "rb"))
			local text = handle:read("*a")
			handle:close()
			return assert(Json.decode(text))
		end,
		config_dir = function() return "/cfg" end,
		exists = function(path) return w.files[path] ~= nil end,
		read = function(path) w.reads = w.reads + 1; return w.files[path] or nil end,
		ensure_dirs = function(folder, images)
			w.ensured[#w.ensured + 1] = folder .. " " .. images
			return not w.no_dirs
		end,
		write_atomic = function(path, text)
			if w.no_write then return false end
			w.writes, w.files[path] = w.writes + 1, text
			return true
		end,
		encode = Json.encode, decode = Json.decode,
		text = function(key) return "<" .. key .. ">" end,
		log = function(level, message, ...) w.logs[#w.logs + 1] = level .. " " .. string.format(message, ...) end,
		unavailable_reason = function() return w.unavailable end,
		problems = function() return w.problems end,
		clicks = function() return w.clicks end,
	}
	w.library = Library.new(w.ports)
	--- The logs of one level.
	function w.logged(level)
		local out = {}
		for _, line in ipairs(w.logs) do
			if line:sub(1, #level + 1) == level .. " " then out[#out + 1] = line:sub(#level + 2) end
		end
		return table.concat(out, "\n")
	end
	return w
end

local function document(helpers, shared)
	helpers.it("library: it needs every port, and names the missing one", function()
		for _, name in ipairs({ "read_shared", "config_dir", "exists", "read", "ensure_dirs", "write_atomic", "encode",
			"decode", "text", "log", "unavailable_reason", "problems", "clicks" }) do
			local ports = world(shared).ports
			ports[name] = nil
			assert_refuses(helpers, function() Library.new(ports) end, "the anti-sleep library needs the port " .. name, name)
		end
	end)

	helpers.it("library: a shared data file is read where the driver says, or raises", function()
		local asked
		local value = Library.read_shared_json(function(path) asked = path; return "{\"a\":1}" end,
			function(relative) return "/shared/" .. relative end, Json.decode, "data/x.json")
		helpers.assert_eq(value.a .. " " .. asked, "1 /shared/data/x.json", "decoded")
		for label, content in pairs({ missing = false, scalar = "5", broken = "{" }) do
			assert_refuses(helpers, function()
				Library.read_shared_json(function() return content or nil end, function(r) return r end,
					function(raw) local ok, out = pcall(Json.decode, raw); return ok and out or nil end, "data/x.json")
			end, "data/x.json is unreadable", label)
		end
	end)

	helpers.it("library: its folder, images and document sit in the configuration folder", function()
		local library = world(shared).library
		local folder, images, index = library.paths()
		helpers.assert_eq(folder .. " " .. images .. " " .. index,
			"/cfg|auto_click /cfg|auto_click|images " .. INDEX, "the paths")
		helpers.assert_eq(library.defaults().library_folder, "auto_click", "the shared defaults")
		helpers.assert_eq(library.read_shared("shortcuts/data/keep_awake_library.json").export_version, 1,
			"the shared data")
	end)

	helpers.it("library: with no document the starters run, and it is read once", function()
		local w = world(shared)
		helpers.assert_eq(w.library.document().active, "simple", "the starters")
		helpers.assert_eq(w.logged("error"), "", "nothing wrong")
		w.files[INDEX] = "{"
		helpers.assert_eq(w.library.document().active, "simple", "kept in memory")
		helpers.assert_eq(w.reads, 0, "never read")
		local saved = world(shared)
		assert(saved.library.edit("set_active", "vscode"))
		local again = world(shared, saved.files[INDEX])
		helpers.assert_eq(again.library.document().active, "vscode", "a saved document is read")
		again.library.document()
		helpers.assert_eq(again.reads, 1, "once")
		again.library.reset()
		again.files[INDEX] = nil
		helpers.assert_eq(again.library.document().active, "simple", "a reset forgets it")
	end)

	helpers.it("library: a broken document is reported and left on disk", function()
		for label, content in pairs({ syntax = "{", shape = "{\"version\":1,\"presets\":[]}", unreadable = false }) do
			local w = world(shared, content)
			helpers.assert_eq(w.library.document().active, "simple", label .. ": the starters run")
			helpers.assert_eq(w.logged("error"),
				"The presets document is invalid (presets_document_invalid); the starter presets run until it is fixed.",
				label .. ": reported")
			helpers.assert_eq(w.files[INDEX], content, label .. ": untouched")
		end
	end)
end

local function edits(helpers, shared)
	helpers.it("library: an accepted edit is written, logged and announced", function()
		local w = world(shared)
		local told = 0
		w.library.on_change(function() error("synthetic listener") end)
		w.library.on_change(function() told = told + 1 end)
		local ok, reason = w.library.edit("set_active", "vscode")
		helpers.assert_eq(tostring(ok) .. " " .. tostring(reason), "true nil", "saved")
		helpers.assert_eq(w.ensured[1], "/cfg|auto_click /cfg|auto_click|images", "the folders are made")
		helpers.assert_eq(assert(Json.decode(w.files[INDEX])).active, "vscode", "the document is written")
		helpers.assert_true(w.files[INDEX]:find("\"images\":[]", 1, true) ~= nil, "empty lists as arrays")
		helpers.assert_eq(w.logged("info"), "Preset edit set_active saved.", "logged")
		helpers.assert_eq(told, 1, "every listener is told, past one that raises")
		local warned = w.logged("warn")
		helpers.assert_true(warned:find("An anti-sleep listener raised", 1, true) == 1, "and it is said")
		helpers.assert_nil(warned:find("\n", 1, true), "once, for the one that raised")
		helpers.assert_true(warned:find("synthetic listener", 1, true) ~= nil, "with what it raised")
		w.library.reset()
		w.library.changed()
		helpers.assert_eq(told, 1, "a reset forgets the listeners")
	end)

	helpers.it("library: a refused or unwritten edit says why and tells nobody", function()
		local w = world(shared)
		local told = 0
		w.library.on_change(function() told = told + 1 end)
		local ok, reason = w.library.edit("set_active", "nope")
		helpers.assert_eq(tostring(ok) .. " " .. reason, "false preset_unknown", "the store's refusal")
		helpers.assert_eq(w.logged("warn"), "Preset edit set_active refused: reason=preset_unknown.", "warned")
		helpers.assert_eq(w.writes, 0, "nothing written")
		for _, failure in ipairs({ "no_dirs", "no_write" }) do
			w[failure] = true
			ok, reason = w.library.edit("set_active", "vscode")
			helpers.assert_eq(tostring(ok) .. " " .. reason, "false presets_write_failed", failure)
			w[failure] = false
		end
		helpers.assert_eq(w.logged("error"):match("^[^\n]*"), "The presets document could not be written.", "reported")
		helpers.assert_eq(told, 0, "no change announced")
		assert_refuses(helpers, function() w.library.edit("explode") end, "unknown preset edit explode", "no such edit")
	end)

	helpers.it("library: the menu reads and flips the active preset", function()
		local w = world(shared)
		assert(w.library.edit("set_active", "vscode"))
		helpers.assert_eq(w.library.switch_on("auto_click"), true, "VS Code clicks")
		helpers.assert_eq(w.library.toggle_switch("auto_click"), true, "flipped")
		helpers.assert_eq(w.library.switch_on("auto_click"), false, "off")
		assert(w.library.toggle_switch("auto_click"))
		helpers.assert_eq(w.library.switch_on("auto_click"), true, "on again")
		local plan = w.library.active_plan()
		helpers.assert_eq(plan.allowed_apps[1] .. " " .. #plan.text_targets, "code 1", "the plan of this OS")
		assert(w.library.edit("put_target", "vscode", "images", { id = "a", file = "a.png", enabled = true }))
		helpers.assert_eq(w.library.active_plan().templates[1].path, "/cfg|auto_click|images|a.png", "image paths")
		local rows = w.library.preset_rows()
		helpers.assert_eq(rows[1].label, "<keepawake.preset.simple>", "translated")
		rows[1].action()
		helpers.assert_eq(w.library.document().active, "simple", "a click activates")
	end)

	helpers.it("library: the status rows and availability follow the driver", function()
		local w = world(shared)
		helpers.assert_eq(w.library.auto_click_available(), true, "nothing in the way")
		w.unavailable, w.problems, w.clicks = "no_tool", { "ocr_missing" }, 7
		helpers.assert_eq(w.library.auto_click_available(), false, "a reason")
		local rows = w.library.status_rows()
		helpers.assert_eq(#rows, 3, "the counter and two reasons")
		helpers.assert_eq(rows[1].label, "<menu.keep_awake.click_count>", "the counter text")
		helpers.assert_true(rows[2].label:find("<keepawake.reason.no_tool>", 1, true) ~= nil, "why it cannot run")
		helpers.assert_true(rows[3].label:find("<keepawake.reason.ocr_missing>", 1, true) ~= nil, "what is broken")
	end)
end

local function rows(helpers)
	local function text(key)
		return key == "menu.keep_awake.click_count" and "Clicks: {1}" or "<" .. key .. ">"
	end

	helpers.it("menu rows: the presets are one choice, the active one ticked", function()
		local chosen
		local doc = { active = "b", presets = { { id = "a", name = "Alpha" }, { id = "b", name_key = "k.b" } } }
		local out = Menu.preset_rows(doc, { text = text, select = function(id) chosen = id end })
		helpers.assert_eq(#out, 2, "one row a preset")
		helpers.assert_eq(out[1].label .. " " .. out[2].label, "Alpha <k.b>", "own name, then translated")
		helpers.assert_eq(tostring(out[1].checked) .. " " .. tostring(out[2].checked), "false true", "ticked")
		helpers.assert_eq(out[1].radio and out[2].radio, true, "single choice")
		out[1].action()
		helpers.assert_eq(chosen, "a", "its own id")
		out[2].action()
		helpers.assert_eq(chosen, "b", "its own id")
		helpers.assert_eq(Menu.preset_name({ name = "N", name_key = "k" }, text), "N", "the user's name wins")
	end)

	helpers.it("menu rows: the status list counts the clicks, then says each reason in red", function()
		local out = Menu.status_rows({ text = text, clicks = 12, auto_click_reason = "why", problems = { "p1", "p2" } })
		local labels = {}
		for index, row in ipairs(out) do
			labels[index] = row.label
			helpers.assert_eq(row.disabled, true, "row " .. index .. " is not clickable")
		end
		helpers.assert_eq(table.concat(labels, "|"), "Clicks: 12|🔴 <keepawake.reason.why>|🔴 <keepawake.reason.p1>"
			.. "|🔴 <keepawake.reason.p2>", "in order")
		local quiet = Menu.status_rows({ text = text, clicks = 0 })
		helpers.assert_eq(#quiet .. " " .. quiet[1].label, "1 Clicks: 0", "nothing to report")
		helpers.assert_eq(Menu.PROBLEM_DOT, "🔴", "the dot every status row uses")
	end)
end

local function runner(helpers)
	local function setup()
		local r = { ticks = 0, stops = 0, canceled = {}, logs = {} }
		r.runner = Library.runner({
			every = function(seconds, fn) r.seconds, r.fire = seconds, fn; return "handle" end,
			cancel = function(handle) r.canceled[#r.canceled + 1] = handle end,
			log = function(level, message) r.logs[#r.logs + 1] = level .. " " .. message end,
		})
		r.session = { tick = function() r.ticks = r.ticks + 1 end, stop = function() r.stops = r.stops + 1 end }
		return r
	end

	helpers.it("runner: it ticks its session until stopped", function()
		local r = setup()
		helpers.assert_nil(r.runner.session(), "idle")
		helpers.assert_eq(r.runner.stop(), true, "stopping nothing succeeds")
		helpers.assert_eq(#r.logs .. " " .. #r.canceled, "0 0", "and does nothing")
		r.runner.start(r.session, 0.7)
		helpers.assert_eq(r.seconds, 0.7, "the period")
		helpers.assert_eq(r.runner.session(), r.session, "running")
		assert_refuses(helpers, function() r.runner.start(r.session, 1) end, "an auto-click run is already active",
			"a second run")
		r.fire()
		r.fire()
		helpers.assert_eq(r.ticks, 2, "ticked")
		helpers.assert_eq(r.runner.stop(), true, "stopped")
		helpers.assert_eq(r.stops .. " " .. table.concat(r.canceled), "1 handle", "session and timer")
		helpers.assert_eq(r.logs[1], "info Auto-click stopped.", "logged")
		helpers.assert_nil(r.runner.session(), "idle again")
		r.fire()
		helpers.assert_eq(r.ticks, 2, "a late timer does nothing")
		r.runner.start(r.session, 1)
		r.runner.stop()
		helpers.assert_eq(#r.canceled, 2, "it can start again")
	end)

	helpers.it("runner: a driver that gives no timer handle has nothing canceled", function()
		local handles, canceled = { "first" }, 0
		local run = Library.runner({
			every = function() return table.remove(handles) end,
			cancel = function(handle) assert(handle == "first", "canceled a stale handle"); canceled = canceled + 1 end,
			log = function() end,
		})
		local session = { tick = function() end, stop = function() end }
		run.start(session, 1)
		helpers.assert_eq(run.stop(), true, "stopped")
		run.start(session, 1)
		helpers.assert_eq(run.stop(), true, "stopped without a handle")
		helpers.assert_eq(canceled, 1, "only the handle it was given")
	end)

	helpers.it("runner: a check before a tick may end the run", function()
		local r = setup()
		local keep
		r.runner.start(r.session, 1, function() return keep end)
		r.fire()
		keep = true
		r.fire()
		helpers.assert_eq(r.ticks, 2, "nil and true go on")
		keep = false
		r.fire()
		helpers.assert_eq(r.ticks .. " " .. r.stops, "2 1", "false stops without a tick")
		helpers.assert_nil(r.runner.session(), "the run is over")
	end)
end

--- Registers the contract.
--- @param helpers table The suite's test helpers.
--- @param shared function Resolves a path under _shared/.
function M.register(helpers, shared)
	helpers.describe("anti-sleep library: the document", function() document(helpers, shared) end)
	helpers.describe("anti-sleep library: edits", function() edits(helpers, shared) end)
	helpers.describe("anti-sleep library: menu rows", function() rows(helpers) end)
	helpers.describe("anti-sleep library: the auto-click run", function() runner(helpers) end)
end

return M
