--- tests/unit/ai/ui/test_backend_rows_withdrawn_outcomes.lua

--- ==============================================================================
--- MODULE: AI Backend Rows Withdrawn Outcomes
--- DESCRIPTION:
--- Drives ai/ui/menu/backend_rows.lua while the page closes, the selection moves
--- on or the entry store fails between two of its checks, and reads what each
--- refusal leaves in the log.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.ui.backend_rows_world")
local entry = World.entry
local with_world = World.with_world
local logged = World.logged

--- The run of a page's tested entry, as the page holds it.
local function tested(w)
	local cloud = entry("a", "cloud")
	w.entries, w.active = { cloud }, cloud
	w.page()
	w.act("cloud/c-def", "test")
	return w.tests[1].done
end

helpers.describe("backend rows: a page closed while an entry is added", function()
	helpers.it("switches no backend once the provider was asked what it serves", function()
		with_world(function(w)
			local open, serves = true, w.remote.serves
			w.backend = "ollama"
			w.page_current = function() return open end
			w.on_prompt = function() w.remote.serves = function(...) open = false; return serves(...) end end
			w.answers = { "k", "m" }
			helpers.assert_eq(w.add("cloud"), false)
			helpers.assert_eq(w.backends, {})
			helpers.assert_eq(#w.adds, 0)
		end)
	end)

	helpers.it("begins no selection once the backend was switched", function()
		with_world(function(w)
			local open = true
			w.backend = "ollama"
			w.page_current = function() return open end
			w.on_backend = function() open = false end
			w.answers = { "k", "m" }
			helpers.assert_eq(w.add("cloud"), false)
			helpers.assert_eq(w.backends, { "api" })
			helpers.assert_nil(w.ticket)
			helpers.assert_eq(#w.adds, 0)
		end)
	end)

	helpers.it("ends without an error whichever check finds it closed", function()
		local refused = 0
		for at = 1, 12 do
			with_world(function(w)
				local checks = 0
				w.page_current = function() checks = checks + 1; return checks ~= at end
				w.answers = { "k", "" }
				local added = w.add("jev")
				helpers.assert_nil(logged(w, "error: "), "check " .. at)
				if #w.adds == 0 then
					refused = refused + 1
					helpers.assert_eq(added, false, "check " .. at)
				end
			end)
		end
		helpers.assert_true(refused > 3, "several checks stop the addition")
	end)
end)

helpers.describe("backend rows: a selection that moves on", function()
	helpers.it("tests no entry whose selection was replaced by the refresh", function()
		with_world(function(w)
			local list = w.api.list
			w.on_changed = function()
				w.stale_selection = true
				w.api.list = function() w.stale_selection = false; return list() end
			end
			w.answers = { "k", "m" }
			helpers.assert_eq(w.add("cloud"), false)
			helpers.assert_eq(#w.adds, 1, "the entry itself stays saved")
			helpers.assert_eq(#w.tests, 0)
		end)
	end)

	helpers.it("tests no entry saved under a selection refused for one check", function()
		with_world(function(w)
			local current, refused = w.llm.api_selection_is_current, 0
			w.llm.api_selection_is_current = function(ticket, source_current)
				if #w.adds == 1 and source_current == nil and refused == 0 then refused = 1; return false end
				return current(ticket, source_current)
			end
			w.answers = { "k", "m" }
			helpers.assert_eq(w.add("cloud"), false)
			helpers.assert_eq(refused, 1)
			helpers.assert_eq(#w.adds, 1, "the entry itself stays saved")
			helpers.assert_eq(#w.tests, 0)
		end)
	end)

	helpers.it("lets a store that cannot be read stop the test of the active entry", function()
		with_world(function(w)
			local cloud = entry("a", "cloud")
			w.entries, w.active = { cloud }, cloud
			w.page()
			w.api.active = function() error("store unreadable", 0) end
			local ok, failure = pcall(w.act, "cloud/c-def", "test")
			helpers.assert_eq({ ok, failure }, { false, "store unreadable" })
			helpers.assert_eq(#w.tests, 0)
		end)
	end)
end)

helpers.describe("backend rows: what its log says", function()
	helpers.it("names the cause of a test that found no network", function()
		with_world(function(w)
			local done = tested(w)
			local Failure = require("core.network.engine.failure")
			local held = Failure.report
			Failure.report = function() return { kind = "offline", cause = "dns", message_key = "net.offline" } end
			local ok, failure = pcall(done, false, "no route", 0, {})
			Failure.report = held
			helpers.assert_true(ok, tostring(failure))
			local line = "info: API test of 'cloud/c-def' found no network (cause dns): no route."
			helpers.assert_eq(logged(w, "found no network"), line)
		end)
	end)

	helpers.it("names itself and the test whose failure it cannot explain without the network policy", function()
		with_world(function(w)
			local Files = require("core.fs.adapters.file_system")
			local read = Files.read
			local done = tested(w)
			local lines = {}
			package.loaded["core.logger.engine.shim"].error = function(tag, format, ...)
				lines[#lines + 1] = tag .. ": " .. format:format(...)
			end
			Files.read = function() return nil end
			local ok, failure = pcall(done, false, "no route", 0, { unknown = true })
			Files.read = read
			helpers.assert_true(ok, tostring(failure))
			helpers.assert_eq(#lines, 1)
			local expected = "ai.ui.menu.backend_rows: The API test failure receipt could not be classified: "
			helpers.assert_eq(lines[1]:sub(1, #expected), expected)
		end)
	end)

	helpers.it("names the optional address value that cannot fill the address", function()
		with_world(function(w)
			w.answers = { "not an address" }
			w.add("dedicated")
			helpers.assert_eq(logged(w, "error: "),
				"error: API entry address refused: the 'workspace' value cannot fill it.")
		end)
	end)

	for _, name in ipairs({ "ai.engine.api.api_remote", "ai.engine.settings.api_entries" }) do
		helpers.it("says that the page lists nothing without " .. name, function()
			with_world(function(w)
				local preload = package.preload[name]
				package.loaded[name] = nil
				package.preload[name] = function() error("absent in this case") end
				local ok, targets = pcall(w.module.listing_targets)
				local drawn, page = pcall(w.page)
				package.preload[name] = preload
				helpers.assert_eq({ ok, targets }, { true, {} })
				helpers.assert_eq({ drawn, page }, { true, { rows = {}, providers = {}, tools = {} } })
				helpers.assert_eq(w.logs, {
					"error: Remote API modules unavailable — the page lists no provider model.",
					"error: Remote API modules unavailable — the page lists no API entry.",
				})
			end)
		end)
	end
end)
