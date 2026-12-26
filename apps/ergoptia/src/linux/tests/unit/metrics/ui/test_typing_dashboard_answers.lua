--- tests/unit/metrics/ui/test_typing_dashboard_answers.lua

--- ==============================================================================
--- MODULE: Typing Dashboard Answers (Linux)
--- DESCRIPTION:
--- What the typing dashboard page receives when it opens, polls, asks a date
--- range or resets, and what the user's log says when the history is partial.
--- ==============================================================================

local H = require("tests.helpers")
local World = require("tests.support.metrics.module_world")
local Dashboard = require("tests.support.metrics.dashboard_world")

local function typing(keystats, body)
	Dashboard.with({ app = "metrics_typing", keystats = keystats }, body)
end

H.describe("typing dashboard opening and polling", function()
	H.it("the first opening reads the whole history and is kept (typing-ready)", function()
		typing(nil, function(W, _, lines)
			local first = W.ask("ready")
			H.assert_eq(W.reads, { true })
			H.assert_eq(World.said(lines, "info"), "", "nothing was ever incomplete")
			H.assert_eq(first._prefetch_data.historical.n, 1)
			local second = W.ask({ action = "ready" })
			H.assert_eq(second._prefetch_data.historical.n, 1, "answered at once from the kept payload")
			H.assert_contains(World.said(lines, "debug"), "first payload of this session")
			H.assert_contains(World.said(lines, "debug"), "answering from the cached payload")
			H.assert_eq(#W.reads, 1)
			H.assert_eq(W.deferred[1].delay, 250)
			W.turn()
			H.assert_eq(#W.reads, 2)
			local page = W.page()
			H.assert_eq(page[1].bridge, "metrics_typing_bridge")
			H.assert_eq(page[1].reply._prefetch_data.historical.n, 2)
			H.assert_eq(W.ask("ready")._prefetch_data.historical.n, 2, "the refreshed payload is kept")
		end)
	end)

	H.it("only the latest opening refreshes the page (typing-superseded)", function()
		typing(nil, function(W, _, lines)
			W.ask("ready")
			W.ask("ready")
			W.ask("ready")
			W.turn()
			H.assert_contains(World.said(lines, "debug"), "superseded dashboard refresh")
			H.assert_eq(#W.reads, 1, "the older refresh is dropped")
			W.turn()
			H.assert_eq(#W.reads, 2)
		end)
	end)

	H.it("a payload kept for other statistics or an older write is not answered (typing-stale)", function()
		typing(nil, function(W)
			W.ask("ready")
			W.generation = 2
			W.ask("ready")
			H.assert_eq(#W.reads, 2)
			H.assert_eq(#W.deferred, 0)
			local other = {}
			for name, value in pairs(W.state.keystats) do other[name] = value end
			W.state.keystats = other
			W.ask("ready")
			H.assert_eq(#W.reads, 3)
		end)
	end)
end)

H.describe("typing dashboard opening and polling, continued", function()
	for _, case in ipairs({
		{ "a partial manifest", { metrics_manifest_incomplete = true, _prefetch_data = {} } },
		{ "a partial history", { _prefetch_data = { incomplete = true } } },
	}) do
		H.it(case[1] .. " is answered, warned once and not kept (typing-partial)", function()
			local complete = false
			typing({ get_dashboard_payload = function()
				if complete then return { metrics_manifest = {} } end
				local out = {}
				for key, value in pairs(case[2]) do out[key] = value end
				return out
			end }, function(W, _, lines)
				H.assert_true(W.ask("ready") ~= nil)
				H.assert_true(W.ask("ready") ~= nil)
				H.assert_eq(#W.deferred, 0, "read again, not served from a kept copy")
				local _, warnings = World.said(lines, "warn"):gsub("history read incomplete", "")
				H.assert_eq(warnings, 1)
				H.assert_eq(World.said(lines, "info"), "")
				complete = true
				W.ask("ready")
				H.assert_contains(World.said(lines, "info"), "complete again")
				W.ask("ready")
				H.assert_eq(#W.deferred, 1, "a complete read is kept")
				W.turn()
				local _, restored = World.said(lines, "info"):gsub("complete again", "")
				H.assert_eq(restored, 1)
			end)
		end)
	end

	H.it("no payload at all is not kept (typing-none)", function()
		typing({ get_dashboard_payload = function() return nil end }, function(W)
			H.assert_nil(W.ask("ready"))
			H.assert_nil(W.ask("ready"))
			H.assert_eq(#W.deferred, 0)
		end)
	end)

	H.it("a poll carries the manifest and today's counts, not the history (typing-refresh)", function()
		typing(nil, function(W, _, lines)
			local reply = W.ask("refresh")
			H.assert_contains(World.said(lines, "debug"), "requested refresh")
			H.assert_eq(W.reads, { false })
			H.assert_eq(reply._prefetch_data, { today = { n = 1 } })
			H.assert_eq(W.ask({ action = "refresh" })._prefetch_data.today.n, 1)
		end)
	end)

	H.it("a poll without today's counts says so and keeps the manifest (typing-today)", function()
		typing({ get_today_payload = false }, function(W, _, lines)
			local reply = W.ask("refresh")
			H.assert_eq(reply.metrics_manifest.reads, 1)
			H.assert_contains(World.said(lines, "error"), "no get_today_payload")
		end)
		typing({ get_today_payload = function() return nil, "locked" end }, function(W, _, lines)
			local reply = W.ask("refresh")
			H.assert_eq(reply.metrics_manifest.reads, 1)
			H.assert_nil(reply._prefetch_data)
			H.assert_contains(World.said(lines, "warn"), "(locked)")
		end)
		typing({ get_dashboard_payload = function() return nil end }, function(W, _, lines)
			H.assert_nil(W.ask("refresh"))
			H.assert_eq(World.said(lines, "error"), "")
		end)
	end)
end)

H.describe("typing dashboard opening and polling, continued (2)", function()
	H.it("a partial poll is named in the log (typing-partial-poll)", function()
		typing({ get_dashboard_payload = function() return { metrics_manifest_incomplete = true } end },
			function(W, _, lines)
				W.ask("refresh")
				H.assert_contains(World.said(lines, "warn"), "history read incomplete")
			end)
	end)

	H.it("an unknown message does not cancel the answer the page waits for (typing-unknown-waits)", function()
		typing(nil, function(W)
			W.writing = true
			W.ask("ready")
			W.ask("delete_all")
			W.settle()
			H.assert_eq(#W.scripts, 1)
		end)
	end)

	H.it("without statistics the page still gets an empty dashboard (typing-absent)", function()
		typing(false, function(W)
			local reply = W.ask("ready")
			H.assert_eq(reply.driver_meta.os, "linux")
			H.assert_eq(W.ask("refresh").driver_meta.os, "linux")
		end)
	end)

	H.it("each answer names the keys as the running layout types them (typing-legends)", function()
		typing(nil, function(W, bridge)
			bridge._legend = function(code)
				if code == 1 then return "a" end
				if code == 88 then return "z" end
				if code == 2 then return "" end
				if code == 3 then return 7 end
				if code == 0 or code == 89 then return "out" end
			end
			H.assert_eq(W.ask("ready").keycode_layout, { ["1"] = "a", ["88"] = "z" })
		end)
	end)

	H.it("the legend is the emulation's, else the keymap's (typing-default-legend)", function()
		local emulation = { legend_for_evdev = function(code) return code == 16 and "é" or nil end }
		local keymap = { base_symbol = function(code) return code == 17 and { text = "w" } or nil end }
		World.with({ ["layouts.engine.registry.emulation"] = emulation,
			["layouts.adapters.keyboard_layout"] = keymap }, {}, function()
			typing(nil, function(W, bridge)
				bridge._reset()
				H.assert_eq(W.ask("ready").keycode_layout, { ["16"] = "é", ["17"] = "w" })
			end)
		end)
	end)

	H.it("other messages get no answer (typing-unknown)", function()
		typing(nil, function(W)
			H.assert_nil(W.ask("delete_all"))
			H.assert_nil(W.ask({ action = "export" }))
			H.assert_nil(W.ask(12))
			H.assert_eq(#W.reads, 0)
		end)
	end)
end)

H.describe("typing dashboard refresh scheduling", function()
	H.it("the refresh is queued on the daemon loop, and a refusal is logged (typing-defer)", function()
		for _, case in ipairs({ { accept = true }, { accept = false }, {} }) do
			local queued = {}
			local loop = case.accept ~= nil and { defer = function(run, delay)
				queued[#queued + 1] = { run = run, delay = delay }
				return case.accept
			end } or {}
			World.with({ ["core.events.loop"] = loop }, {}, function()
				typing(nil, function(W, bridge, lines)
					bridge._reset()
					bridge._legend = function() return nil end
					W.ask("ready")
					H.assert_true(W.ask("ready") ~= nil, "the kept payload is answered either way")
					H.assert_eq(#queued, case.accept == nil and 0 or 1)
					local said = World.said(lines, "error")
					if case.accept then
						H.assert_eq(queued[1].delay, 250)
						H.assert_eq(said, "")
					else
						H.assert_contains(said, "could not be scheduled")
					end
					if case.accept == nil then H.assert_contains(said, "no defer()") end
				end)
			end)
		end
	end)
end)

H.describe("typing dashboard as the daemon loads it", function()
	H.it("names the keys and queues its refresh through the daemon's own services (typing-shipped)", function()
		local queued = {}
		World.with({
			["layouts.engine.registry.emulation"] = { legend_for_evdev = function(code)
				return code == 16 and "a" or nil
			end },
			["layouts.adapters.keyboard_layout"] = { base_symbol = function() return nil end },
			["core.events.loop"] = { defer = function(run, delay) queued[#queued + 1] = delay; return true end },
		}, {}, function()
			Dashboard.with({ app = "metrics_typing", shipped = true }, function(W)
				H.assert_eq(W.ask("ready").keycode_layout, { ["16"] = "a" })
				W.ask("ready")
				H.assert_eq(queued, { 250 })
			end)
		end)
	end)

	H.it("a poll while the statistics are written replaces the queued refresh (typing-refresh-poll)", function()
		typing(nil, function(W)
			W.ask("ready")
			W.ask("ready")
			W.writing = true
			W.turn()
			W.ask("refresh")
			W.settle()
			H.assert_eq(#W.scripts, 1)
		end)
	end)

	H.it("of two rankings asked during a write only the latest is counted (typing-usage-latest)", function()
		local opened = {}
		typing({ purge_generation = function() return 0 end, open_hotstring_usage = function(from)
			opened[#opened + 1] = from
			return { step = function() return false end, usage = function() return { from = from } end }
		end }, function(W)
			W.writing = true
			W.ask({ action = "hotstring_usage", request_id = 1, start_date = "old" })
			W.ask({ action = "hotstring_usage", request_id = 2, start_date = "new" })
			W.settle()
			H.assert_eq(opened, { "new" })
			H.assert_eq(#W.scripts, 1)
		end)
	end)

	H.it("a failed read after a partial one does not claim it is complete (typing-partial-none)", function()
		local reads = 0
		typing({ get_dashboard_payload = function()
			reads = reads + 1
			if reads == 1 then return { metrics_manifest_incomplete = true } end
		end }, function(W, _, lines)
			W.ask("ready")
			H.assert_nil(W.ask("ready"))
			H.assert_eq(World.said(lines, "info"), "")
		end)
	end)

	H.it("a failed first read says nothing about completeness (typing-first-none)", function()
		typing({ get_dashboard_payload = function() return nil end }, function(W, _, lines)
			W.ask("ready")
			H.assert_eq(World.said(lines, "info"), "")
		end)
	end)
end)
