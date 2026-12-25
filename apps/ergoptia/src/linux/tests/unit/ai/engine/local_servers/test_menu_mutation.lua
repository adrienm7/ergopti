--- tests/unit/ai/engine/local_servers/test_menu_mutation.lua

--- ==============================================================================
--- MODULE: Local Server Menu And Page Rows
--- DESCRIPTION:
--- Pins every row, field and action of ai.engine.local_servers.menu, live and
--- inert, against literal expectations.
--- ==============================================================================

local helpers = require("tests.helpers")
local Menu = require("ai.engine.local_servers.menu")
local Labels = require("menu.engine.labels")

local UP = { status = "up", base_url = "http://127.0.0.1:1/v1", models = { "m1", "m2" } }
local KEY = { status = "needs_key", base_url = "http://127.0.0.1:2/v1", models = {} }

--- Builds menu options with recorded actions; verdicts by id.
--- @param overrides table|nil
--- @return table options
--- @return table calls
local function options(overrides)
	local calls = {}
	local function record(name)
		return function(...) calls[#calls + 1] = { name, ... }; return name .. "-done" end
	end
	local verdicts = { one = UP, two = KEY }
	local made = {
		order = { "one", "two" }, servers = { one = { label = "One" }, two = { label = "Two" } },
		detected = { "one", "two" }, result = function(id) return verdicts[id] end,
		backend = "api", sweeping = false, inert = false,
		tr = function(key) return "T " .. key end,
		format = function(key, value) return "F " .. key .. " " .. tostring(value) end,
		actions = { select = record("select"), address = record("address"), key = record("key"),
			rescan = record("rescan") },
	}
	for key, value in pairs(overrides or {}) do made[key] = value end
	return made, calls
end

--- Drops functions so rows compare as plain data.
--- @param value any
--- @return any
local function plain(value)
	if type(value) == "function" then return "fn" end
	if type(value) ~= "table" then return value end
	local copy = {}
	for key, nested in pairs(value) do copy[key] = plain(nested) end
	return copy
end

local HEADER = { label = Labels.decorate_section("T menu.llm.local_servers.header"), disabled = true }





-- =====================================
-- =====================================
-- ======= 1/ Small helpers ============
-- =====================================
-- =====================================

helpers.describe("local menu helpers", function()
	helpers.it("reads a pause state only from a boolean reader", function()
		helpers.assert_eq(Menu.pause_state(function() return true end), true)
		helpers.assert_eq(Menu.pause_state(function() return false end), false)
		helpers.assert_eq(Menu.pause_state(function() return "yes" end), nil)
		helpers.assert_eq(Menu.pause_state(function() return nil end), nil)
		helpers.assert_eq(Menu.pause_state(function() error("x") end), nil)
		helpers.assert_eq(Menu.pause_state(true), nil)
		helpers.assert_eq(Menu.pause_state(nil), nil)
	end)

	helpers.it("shows the authority of an address", function()
		helpers.assert_eq(Menu.host_of("http://127.0.0.1:8000/v1"), "127.0.0.1:8000")
		helpers.assert_eq(Menu.host_of("svn+ssh.x-1://host/path"), "host")
		helpers.assert_eq(Menu.host_of("127.0.0.1:8000/v1"), "127.0.0.1:8000/v1")
		helpers.assert_eq(Menu.host_of("1http://h/v1"), "1http://h/v1")
		helpers.assert_eq(Menu.host_of("see http://h/v1"), "see http://h/v1")
		helpers.assert_eq(Menu.host_of(nil), "nil")
	end)

	helpers.it("names the fingerprinted row only when it is known", function()
		local servers = { a = { label = "A" }, b = { label = "B" } }
		helpers.assert_eq(Menu.label_of(servers, "a", { server = "b" }), "B")
		helpers.assert_eq(Menu.label_of(servers, "a", { server = "zz" }), "A")
		helpers.assert_eq(Menu.label_of(servers, "a", { server = 1 }), "A")
		helpers.assert_eq(Menu.label_of(servers, "a", {}), "A")
		helpers.assert_eq(Menu.label_of(servers, "a", nil), "A")
	end)
end)





-- =====================================
-- =====================================
-- ======= 2/ Menu rows ================
-- =====================================
-- =====================================

helpers.describe("local menu rows", function()
	helpers.it("builds the exact live rows", function()
		local rows = Menu.rows((options()))
		helpers.assert_eq(plain(rows), {
			{ separator = true }, HEADER,
			{ label = "One 🖥️ — 127.0.0.1:1", checked = false, items = {
				{ label = "m1", checked = false, action = "fn" },
				{ label = "m2", checked = false, action = "fn" },
				{ separator = true },
				{ label = "F menu.llm.local_servers.address 127.0.0.1:1", action = "fn" },
				{ label = "T menu.llm.local_servers.api_key", action = "fn" },
			} },
			{ label = "F menu.llm.local_servers.needs_key Two 🖥️ — 127.0.0.1:2", checked = false, items = {
				{ label = "T menu.llm.local_servers.api_key", action = "fn" },
				{ separator = true },
				{ label = "F menu.llm.local_servers.address 127.0.0.1:2", action = "fn" },
			} },
			{ label = "T menu.llm.local_servers.rescan", action = "fn" },
			{ label = "T menu.llm.local_servers.other_address", items = {
				{ label = "One", action = "fn" }, { label = "Two", action = "fn" },
			} },
		})
	end)

	helpers.it("routes every action with its server and model", function()
		local made, calls = options()
		local rows = Menu.rows(made)
		local one, two = rows[3].items, rows[4].items
		one[2].action(); one[4].action(); one[5].action(); two[1].action(); two[3].action()
		rows[5].action()
		rows[6].items[2].action()
		helpers.assert_eq(calls, {
			{ "select", "one", "m2" }, { "address", "one" }, { "key", "one" }, { "key", "two" },
			{ "address", "two" }, { "rescan" }, { "address", "two" },
		})
	end)

	helpers.it("greys an inert view and offers no action", function()
		local rows = Menu.rows((options({ inert = true })))
		helpers.assert_eq(plain(rows[3].items), {
			{ label = "m1", checked = false, disabled = true }, { label = "m2", checked = false, disabled = true },
			{ separator = true },
			{ label = "F menu.llm.local_servers.address 127.0.0.1:1", disabled = true },
			{ label = "T menu.llm.local_servers.api_key", disabled = true },
		})
		helpers.assert_eq(plain(rows[4].items[1]), { label = "T menu.llm.local_servers.api_key", disabled = true })
		helpers.assert_eq(plain(rows[5]), { label = "T menu.llm.local_servers.rescan", disabled = true })
		helpers.assert_eq(plain(rows[6].items[1]), { label = "One", disabled = true })
	end)

	helpers.it("says an up server without models has none", function()
		local empty = { status = "up", base_url = "http://h:1/v1", models = {} }
		local rows = Menu.rows((options({ detected = { "one" }, result = function() return empty end })))
		helpers.assert_eq(plain(rows[3].items[1]), { label = "T menu.llm.local_servers.no_models", disabled = true })
		helpers.assert_eq(rows[3].items[2], { separator = true })
		helpers.assert_eq(#rows[3].items, 4)
	end)

	helpers.it("checks the active server and model only on the API backend", function()
		local made = options({ active = { provider = "one", model = "m2" } })
		local rows = Menu.rows(made)
		helpers.assert_eq({ rows[3].checked, rows[4].checked }, { true, false })
		helpers.assert_eq({ rows[3].items[1].checked, rows[3].items[2].checked }, { false, true })
		made.backend = "ollama"
		rows = Menu.rows(made)
		helpers.assert_eq({ rows[3].checked, rows[3].items[2].checked }, { false, false })
		made.backend, made.active = "api", "one"
		helpers.assert_eq(Menu.rows(made)[3].checked, false)
	end)
end)

helpers.describe("local menu selection and sweep status", function()
	helpers.it("matches the captured entry when a source owner supplies it", function()
		local ids = { one = "e1", two = "" }
		local made = options({ entry_id = function(id) return ids[id] end,
			active = { id = "e1", provider = "two", model = "m1" } })
		local rows = Menu.rows(made)
		helpers.assert_eq({ rows[3].checked, rows[4].checked }, { true, false })
		helpers.assert_eq(rows[3].items[1].checked, true)
		made.active = { id = "", provider = "two" }
		helpers.assert_eq(Menu.rows(made)[4].checked, false, "an empty entry id names nothing")
		ids.two = nil
		made.active = { provider = "two" }
		helpers.assert_eq(Menu.rows(made)[4].checked, false, "a missing entry id names nothing")
	end)

	helpers.it("reports a failed probe instead of saying nothing was detected", function()
		local rows = Menu.rows((options({ detected = {},
			result = function(id) return id == "two" and { status = "unavailable" } or nil end })))
		helpers.assert_eq(plain({ rows[3], rows[4] }), {
			{ label = "T healthcheck.status.failed", disabled = true },
			{ label = "T menu.llm.local_servers.rescan", action = "fn" },
		})
		helpers.assert_eq(#rows, 5)
	end)

	helpers.it("says it searches the catalogue names while sweeping", function()
		local rows = Menu.rows((options({ detected = {}, sweeping = true, result = function() return nil end })))
		helpers.assert_eq(rows[3], { label = "F menu.llm.local_servers.searching One, Two", disabled = true })
		helpers.assert_eq(rows[4].label, "T menu.llm.local_servers.rescan")
	end)

	helpers.it("says one sentence after a finished empty sweep", function()
		local rows = Menu.rows((options({ detected = {}, result = function() return { status = "down" } end })))
		helpers.assert_eq(rows[3], { label = "T menu.llm.local_servers.none_detected", disabled = true })
		helpers.assert_eq(rows[4].label, "T menu.llm.local_servers.rescan")
	end)
end)





-- =====================================
-- =====================================
-- ======= 3/ Selector page rows =======
-- =====================================
-- =====================================

helpers.describe("local selector page rows", function()
	local actions = {
		{ id = "set_key", text = "T menu.llm.local_servers.api_key", run = "fn" },
		{ id = "address", text = "F menu.llm.local_servers.address 127.0.0.1:1", run = "fn" },
	}

	helpers.it("builds model rows, a greyed key row and the API tools", function()
		local rows, tools = Menu.page_rows((options()))
		helpers.assert_eq(plain(rows), {
			{ name = "One/m1", runtime_name = "m1", provider = "One", installed = true, actions = actions, run = "fn" },
			{ name = "One/m2", runtime_name = "m2", provider = "One", installed = true, actions = actions, run = "fn" },
			{ name = "Two", provider = "Two", installed = true, available = false,
				hint_key = "model_browser.hint_api_no_key", actions = {
					{ id = "set_key", text = "T menu.llm.local_servers.api_key", run = "fn" },
					{ id = "address", text = "F menu.llm.local_servers.address 127.0.0.1:2", run = "fn" },
				} },
		})
		helpers.assert_eq(plain(tools), {
			{ id = "rescan", text = "T menu.llm.local_servers.rescan", run = "fn" },
			{ id = "address_1", text = "T menu.llm.local_servers.other_address — One", run = "fn" },
			{ id = "address_2", text = "T menu.llm.local_servers.other_address — Two", run = "fn" },
		})
	end)

	helpers.it("runs the driver's own actions", function()
		local made, calls = options()
		local rows, tools = Menu.page_rows(made)
		helpers.assert_eq(rows[2].run(), "select-done")
		helpers.assert_eq(rows[1].actions[1].run(), "key-done")
		helpers.assert_eq(rows[1].actions[2].run(), "address-done")
		tools[1].run()
		helpers.assert_eq(tools[3].run(), "address-done")
		helpers.assert_eq(calls, {
			{ "select", "one", "m2" }, { "key", "one" }, { "address", "one" }, { "rescan" }, { "address", "two" },
		})
	end)

	helpers.it("shows an inert view without any action or tool", function()
		local rows, tools = Menu.page_rows((options({ inert = true })))
		helpers.assert_eq(plain(rows), {
			{ name = "One/m1", runtime_name = "m1", provider = "One", installed = true, actions = {} },
			{ name = "One/m2", runtime_name = "m2", provider = "One", installed = true, actions = {} },
			{ name = "Two", provider = "Two", installed = true, available = false,
				hint_key = "model_browser.hint_api_no_key", actions = {} },
		})
		helpers.assert_eq(tools, {})
	end)
end)
