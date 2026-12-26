--- _shared/tests/lua/diagnostics/healthcheck_report/supersede_behaviour_contract.lua

--- ==============================================================================
--- TEST: Diagnostics action runner, superseded at every turn
--- DESCRIPTION:
--- Each action is replayed once per thing it does (a port call, a log line or a
--- translation), and its owner stops being current at that very moment: no port
--- is called after it and no result is reported. The Debug menu's request slot
--- cancels exactly the request that is still running.
--- ==============================================================================

local Share = require("diagnostics.engine.healthcheck.share")

-- Set by the entry point below, before any case is registered.
local helpers, fixture, DOCUMENTS, make_snapshot

--- Runs body with the day log and the translator reporting each call.
local function observed(turn, body)
	local Host = require("diagnostics.engine.healthcheck.day_log")
	local file, translator = Host.file, package.loaded["core.i18n.engine.i18n"]
	Host.file = function() turn("day_log"); return { name = "day.log", text = "lines" } end
	package.loaded["core.i18n.engine.i18n"] = { get = function(key) turn("i18n"); return "t:" .. key end }
	local ok, err = pcall(body)
	Host.file, package.loaded["core.i18n.engine.i18n"] = file, translator
	if not ok then error(err, 0) end
end

--- Replays one action, superseded at its last_turn-th turn (nil: never).
--- @return table events Every turn in order.
--- @return table record The harness record.
local function replay(action, paths, answers, last_turn)
	local events, record = {}, nil
	local function turn(name)
		events[#events + 1] = name
		if #events == last_turn then record.current = false end
	end
	local function port(name, answer)
		return function(...)
			turn(name)
			local given = answers[name]
			if given then return given(...) end
			return answer
		end
	end
	local function launcher(kind)
		return function(_, done)
			turn(kind)
			done({ ok = true, code = 0 })
			return { cancel = function() end }
		end
	end
	local logger = {}
	for _, level in ipairs({ "start", "success", "info", "error" }) do
		logger[level] = function() turn("log_" .. level) end
	end
	record = fixture.harness({ effects = {
		copy = port("copy", true),
		save = function(dir, name) turn("save"); if answers.save then return answers.save(dir, name) end return dir .. "/" .. name end,
		make_dir = port("make_dir", true), exists = port("exists", true),
		reveal = launcher("reveal"), open = launcher("open"), open_url = launcher("open_url"),
	}, ports = { logger = logger } })
	observed(turn, function()
		local snapshot = make_snapshot()
		snapshot.day_log_attachment = { included = true, bytes = 1, lines = 1 }
		local given = {}
		for key, value in pairs(action) do given[key] = value end
		if given.shared then
			local i18n = package.loaded["core.i18n.engine.i18n"]
			package.loaded["core.i18n.engine.i18n"] = { get = function(key) return "t:" .. key end }
			given.text = Share.document(snapshot, DOCUMENTS.schema,
				"t:" .. DOCUMENTS.schema.share_policy.notice_key, given.day_log == true).text
			given.shared, package.loaded["core.i18n.engine.i18n"] = nil, i18n
		end
		record.perform(given, paths, snapshot)
	end)
	return events, record
end

local SCENARIOS = {
	copy = { { action = "copy", shared = true } },
	save = { { action = "save", shared = true, day_log = true } },
	report = { { action = "report", shared = true, day_log = true } },
	["open a folder"] = { { action = "open_path", id = "diagnostics_dir" }, { diagnostics_dir = "/d" } },
	["open a missing file"] = { { action = "open_path", id = "log_file" }, { log_file = "/f" },
		{ exists = function() return false end } },
	["a folder that cannot be made"] = { { action = "open_path", id = "diagnostics_dir" }, { diagnostics_dir = "/d" },
		{ make_dir = function() return false end } },
	["a report that cannot be saved"] = { { action = "save", shared = true }, nil,
		{ save = function() return nil, "full" end } },
	["a clipboard that refuses"] = { { action = "copy", shared = true }, nil,
		{ copy = function() return false end } },
	["a url"] = { { action = "suggest_feature", url = "u" } },
}

--- Registers the replay of every scenario, superseded at each of its turns.
local function describe_every_turn()
	helpers.describe("diagnostics runner: superseded at every turn", function()
		for name, scenario in pairs(SCENARIOS) do
			helpers.it("does nothing further after it is superseded: " .. name, function()
				local full, finished = replay(scenario[1], scenario[2], scenario[3] or {})
				helpers.assert_eq(#finished.results, 1)
				for last = 1, #full do
					local events, record = replay(scenario[1], scenario[2], scenario[3] or {}, last)
					local after = {}
					-- Building the document is pure work: only ports and the log count
					for index = last + 1, #events do
						if events[index] ~= "day_log" and events[index] ~= "i18n" then after[#after + 1] = events[index] end
					end
					helpers.assert_eq(after, {}, "turns after " .. full[last] .. " (" .. last .. ")")
					helpers.assert_eq(record.results, {}, "result after " .. full[last] .. " (" .. last .. ")")
				end
			end)
		end
	end)
end

--- Registers the cases of the stale owner and of the Debug menu's slot.
local function describe_slot()
	helpers.describe("diagnostics runner: an owner that is already stale", function()
		helpers.it("logs nothing and calls no port", function()
			local record = fixture.harness()
			record.current = false
			record.perform({ action = "suggest_feature", url = "u" })
			helpers.assert_eq(record.log, {})
			helpers.assert_eq(record.calls, {})
		end)
	end)

	helpers.describe("diagnostics runner: the Debug menu's slot", function()
		local function counted(record)
			local count = { cancels = 0 }
			count.request = { cancel = function() count.cancels = count.cancels + 1 end }
			return count, record.runner.menu_request
		end

		helpers.it("releases a request that completed while it started", function()
			local count, menu_request = counted(fixture.harness())
			menu_request("report_bug", nil, nil, function(owner)
				owner.complete({ ok = true })
				return count.request
			end)
			helpers.assert_eq(count.cancels, 1)
		end)

		helpers.it("cancels no request that already completed when the next one starts", function()
			local count, menu_request = counted(fixture.harness())
			local owner
			menu_request("suggest_feature", nil, nil, function(given)
				owner = given
				return count.request
			end)
			helpers.assert_eq(count.cancels, 0)
			owner.complete({ ok = true })
			menu_request("suggest_feature", nil, nil, function() return { cancel = function() end } end)
			helpers.assert_eq(count.cancels, 0)
		end)

		helpers.it("leaves the successor alone when a superseded start then raises", function()
			local record = fixture.harness()
			local count, menu_request = counted(record)
			menu_request("field_report", nil, nil, function()
				menu_request("field_report", nil, nil, function() return count.request end)
				error("late", 0)
			end)
			helpers.assert_eq(record.calls, {}, "no failure is notified")
			menu_request("field_report", nil, nil, function() return { cancel = function() end } end)
			helpers.assert_eq(count.cancels, 1, "the successor was still the retained request")
		end)

		helpers.it("forgets the child of an action that ran to its end", function()
			local record = fixture.harness()
			local request = record.perform({ action = "suggest_feature", url = "u" })
			record.launches[1].done({ ok = true })
			request.cancel()
			helpers.assert_eq(record.cancelled, {})
		end)
	end)
end

return function(contract_helpers, contract_fixture)
	helpers, fixture = contract_helpers, contract_fixture
	DOCUMENTS, make_snapshot = fixture.DOCUMENTS, fixture.make_snapshot
	describe_every_turn()
	describe_slot()
end
