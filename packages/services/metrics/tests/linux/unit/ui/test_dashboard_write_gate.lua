--- tests/unit/metrics/ui/test_dashboard_write_gate.lua

--- ==============================================================================
--- MODULE: Dashboard Requests Around A Database Write (Linux)
--- DESCRIPTION:
--- When a dashboard page gets an answer while the statistics are being written:
--- what is refused, what waits, what a newer or closed page cancels, and what
--- reaches the page.
--- ==============================================================================

local H = require("tests.helpers")
local World = require("tests.support.metrics.module_world")

--- Statistics whose write state is one table a test edits.
local function statistics()
	local state = { phase = "idle", pending = false, has_debt = false, read_safe = true, committed = true,
		stopping = false, generation = 0 }
	local subscribers = {}
	local keystats = {
		get_flush_status = function()
			local out = {}
			for key, value in pairs(state) do out[key] = value end
			return out
		end,
		is_flush_pending = function() return state.pending end,
		has_flush_debt = function() return state.has_debt end,
		when_flush_settled = function(callback) subscribers[#subscribers + 1] = callback; return true end,
	}
	local function write() state.pending, state.read_safe = true, false end
	local function settle()
		state.pending, state.read_safe = false, true
		local due = subscribers
		subscribers = {}
		for _, callback in ipairs(due) do callback() end
	end
	return keystats, state, { write = write, settle = settle, subscribers = subscribers,
		count = function() return #subscribers end }
end

local function with_flush(body)
	World.with({}, { "metrics.ui.flush_bridge" }, function(lines)
		body(require("metrics.ui.flush_bridge"), lines)
	end)
end

--- A controller whose pushes are recorded.
local function controller(Flush, commit)
	local pushed = {}
	return Flush.new("app", function(result) pushed[#pushed + 1] = result; return true end, commit), pushed
end

local function answer(name) return function() return { name = name } end end

H.describe("dashboard write state", function()
	H.it("accepts a complete and coherent state (gate-status)", function()
		with_flush(function(Flush)
			local keystats = statistics()
			H.assert_eq(Flush.status(keystats).generation, 0)
			H.assert_nil(Flush.status(nil))
			H.assert_nil(Flush.status("statistics"))
		end)
	end)

	H.it("refuses a state with a missing method or a malformed field (gate-refused)", function()
		with_flush(function(Flush)
			for _, name in ipairs({ "get_flush_status", "is_flush_pending", "has_flush_debt", "when_flush_settled" }) do
				local keystats = statistics()
				keystats[name] = nil
				H.assert_nil(Flush.status(keystats), name)
			end
			local bad = { phase = 1, generation = "1" }
			for _, field in ipairs({ "pending", "has_debt", "read_safe", "committed", "stopping" }) do bad[field] = 0 end
			for field, value in pairs(bad) do
				local keystats, state = statistics()
				state[field] = value
				if field == "pending" then keystats.is_flush_pending = function() return value end end
				if field == "has_debt" then keystats.has_flush_debt = function() return value end end
				H.assert_nil(Flush.status(keystats), field)
			end
			for _, generation in ipairs({ -1, 0.5 }) do
				local keystats, state = statistics()
				state.generation = generation
				H.assert_nil(Flush.status(keystats), tostring(generation))
			end
			local keystats = statistics()
			keystats.get_flush_status = function() return 5 end
			H.assert_nil(Flush.status(keystats))
		end)
	end)

	H.it("refuses a state its own probes contradict or cannot answer (gate-incoherent)", function()
		with_flush(function(Flush)
			for _, name in ipairs({ "is_flush_pending", "has_flush_debt" }) do
				for _, probe in ipairs({ function() return true end, function() error("x") end }) do
					local keystats = statistics()
					keystats[name] = probe
					H.assert_nil(Flush.status(keystats), name)
				end
			end
			local keystats, state = statistics()
			state.pending = true
			H.assert_nil(Flush.status(keystats), "a write in progress is never readable")
		end)
	end)
end)

H.describe("dashboard page channel", function()
	local function page(Flush, options)
		local scripts, epoch = {}, 1
		local manager = {
			page_current = options.page_current or function(_, asked) return asked == epoch end,
			eval_js = function(app, script)
				scripts[#scripts + 1] = { app = app, script = script }
				if options.answer ~= nil then return options.answer end
				return true
			end,
		}
		return { webview_manager = manager }, scripts, function(value) epoch = value end
	end

	H.it("sends a reply and calls a function only into the asking page (gate-push)", function()
		with_flush(function(Flush)
			local state, scripts = page(Flush, {})
			local context = { app_name = "app", epoch = 1 }
			H.assert_eq(Flush.push("app", "b", { n = 1 }, state, context), true)
			H.assert_contains(scripts[1].script, "__hostBridgeResponse('b',true,'")
			H.assert_eq(Flush.call("app", "go_1", { 2 }, state, context), true)
			H.assert_eq(scripts[2].script, "if(typeof window.go_1==='function')window.go_1.apply(null,[2])")
			for _, other in ipairs({ { app_name = "other", epoch = 1 }, { app_name = "app", epoch = "1" },
				{ app_name = "app", epoch = 2 }, { app_name = "app" } }) do
				H.assert_eq(Flush.push("app", "b", {}, state, other), false)
				H.assert_eq(Flush.call("app", "go", {}, state, other), false)
			end
			H.assert_eq(Flush.push("app", "b", {}, state, nil), false)
			H.assert_eq(Flush.call("app", "go", {}, state, nil), false)
			H.assert_eq(#scripts, 2)
		end)
	end)

	H.it("a page that raises, hesitates or refuses the script is not answered (gate-page)", function()
		with_flush(function(Flush)
			local context = { app_name = "app", epoch = 1 }
			for _, current in ipairs({ function() error("gone") end, function() return "yes" end }) do
				local state, scripts = page(Flush, { page_current = current })
				H.assert_eq(Flush.push("app", "b", {}, state, context), false)
				H.assert_eq(#scripts, 0)
			end
			local state = page(Flush, { answer = "queued" })
			H.assert_eq(Flush.push("app", "b", {}, state, context), false)
			H.assert_eq(Flush.call("app", "go", {}, state, context), false)
		end)
	end)

	H.it("a page replaced while the reply is encoded gets nothing (gate-replaced)", function()
		with_flush(function(Flush)
			local asked = 0
			local state, scripts = page(Flush, { page_current = function() asked = asked + 1; return asked == 1 end })
			H.assert_eq(Flush.push("app", "b", {}, state, { app_name = "app", epoch = 1 }), false)
			H.assert_eq(#scripts, 0)
		end)
	end)

	H.it("uses the daemon's window manager when none is handed over (gate-manager)", function()
		local sent = 0
		World.with({ ["core.ui.ui.webview_manager"] = { page_current = function() return true end,
			eval_js = function() sent = sent + 1; return true end } }, {}, function()
			with_flush(function(Flush)
				H.assert_eq(Flush.push("app", "b", {}, {}, { app_name = "app", epoch = 1 }), true)
				H.assert_eq(sent, 1)
			end)
		end)
	end)

	H.it("only a plain name is a page function (gate-name)", function()
		with_flush(function(Flush)
			for _, name in ipairs({ "a.b", "1a", "", "a()", false }) do
				local ok, why = pcall(Flush.call, "app", name or nil, {}, {}, nil)
				H.assert_eq(ok, false, tostring(name))
				H.assert_contains(tostring(why), "plain name")
			end
		end)
	end)
end)

H.describe("dashboard requests", function()
	H.it("answers at once and keeps the answer only when asked to (gate-run)", function()
		with_flush(function(Flush)
			local commits = {}
			local requests, pushed = controller(Flush, function(result, cache, keystats, generation)
				commits[#commits + 1] = { result.name, cache, keystats ~= nil, generation }
			end)
			local keystats = statistics()
			local result = requests.run({ keystats = keystats }, nil, function() return { name = "a" }, "keep" end)
			H.assert_eq(result.name, "a")
			H.assert_eq(commits, { { "a", "keep", true, 0 } })
			H.assert_eq(#pushed, 0, "the caller sends it")
			requests.run({ keystats = keystats }, nil, answer("b"), false, true)
			H.assert_eq(pushed[1].name, "b")
			H.assert_eq(requests.run({}, nil, answer("c")).name, "c", "no statistics, nothing to wait for")
		end)
	end)

	H.it("refuses a malformed page context (gate-context)", function()
		with_flush(function(Flush)
			local requests = controller(Flush)
			local ran = 0
			local function run() ran = ran + 1; return {} end
			for _, context in ipairs({ "page", { epoch = "1" } }) do
				H.assert_nil(requests.run({}, context, run))
			end
			H.assert_eq(ran, 0)
			H.assert_true(requests.run({}, {}, run) ~= nil)
		end)
	end)

	H.it("refuses statistics that stop or cannot be read, and says which (gate-unreadable)", function()
		with_flush(function(Flush, lines)
			local requests = controller(Flush)
			local ran = 0
			local function run() ran = ran + 1; return {} end
			local keystats, state = statistics()
			state.stopping = true
			H.assert_nil(requests.run({ keystats = keystats }, nil, run))
			H.assert_eq(World.said(lines, "error"), "", "stopping is no fault")
			state.stopping, state.read_safe = false, false
			H.assert_nil(requests.run({ keystats = keystats }, nil, run))
			H.assert_contains(World.said(lines, "error"), "no readable flush owner")
			H.assert_nil(requests.run({ keystats = {} }, nil, run))
			H.assert_eq(ran, 0)
		end)
	end)

	H.it("a failed or empty action answers nothing (gate-failed)", function()
		with_flush(function(Flush, lines)
			local requests, pushed = controller(Flush, function() error("must not keep it") end)
			H.assert_nil(requests.run({}, nil, function() error("private name") end, false, true))
			H.assert_contains(World.said(lines, "error"), "error type: string")
			H.assert_nil(World.said(lines, "error"):find("private name", 1, true))
			H.assert_nil(requests.run({}, nil, function() return "text" end, false, true))
			H.assert_eq(#pushed, 0)
		end)
	end)

	H.it("an answer whose keeping closed the page is not sent (gate-commit-close)", function()
		with_flush(function(Flush)
			local requests, pushed
			requests, pushed = controller(Flush, function() requests.reset() end)
			H.assert_nil(requests.run({}, nil, answer("a"), false, true))
			H.assert_eq(#pushed, 0)
		end)
	end)
end)

H.describe("dashboard requests, continued", function()
	H.it("a write during the action voids the answer (gate-generation)", function()
		with_flush(function(Flush)
			for _, change in ipairs({ { "generation", 1 }, { "read_safe", false }, { "stopping", true } }) do
				local requests, pushed = controller(Flush)
				local keystats, state = statistics()
				H.assert_nil(requests.run({ keystats = keystats }, nil, function()
					state[change[1]] = change[2]
					return {}
				end, false, true), change[1])
				H.assert_eq(#pushed, 0)
			end
		end)
	end)

	H.it("statistics swapped or rebound during the action void the answer (gate-owner)", function()
		with_flush(function(Flush)
			local requests = controller(Flush)
			local keystats = statistics()
			local state = { keystats = keystats }
			H.assert_nil(requests.run(state, nil, function() state.keystats = statistics(); return {} end))
			state.keystats = keystats
			H.assert_nil(requests.run(state, nil, function()
				local previous = keystats.has_flush_debt
				keystats.has_flush_debt = function() return previous() end
				return {}
			end))
		end)
	end)

	H.it("a newer read supersedes an older one, a change does not (gate-newer)", function()
		with_flush(function(Flush)
			local requests = controller(Flush)
			local function nested(mutation)
				return requests.run({}, nil, function()
					requests.run({}, nil, answer("inner"))
					return { name = "outer" }
				end, mutation)
			end
			H.assert_nil(nested(false))
			H.assert_eq(nested(true).name, "outer")
			H.assert_eq(requests.run({}, nil, function()
				requests.run({}, nil, answer("inner"), true)
				return { name = "outer" }
			end).name, "outer", "a change does not cancel the read in progress")
		end)
	end)

	H.it("the request says whether its page is still the one that asked (gate-owned)", function()
		with_flush(function(Flush)
			local requests = controller(Flush)
			local keystats, state = statistics()
			local kept
			local epoch = 1
			local host = { keystats = keystats, webview_manager = { page_current = function(_, asked)
				return asked == epoch
			end } }
			requests.run(host, { app_name = "app", epoch = 1 }, function(request) kept = request; return {} end)
			state.generation = 7
			H.assert_true(kept.owned(), "a later write does not orphan a pending dialog")
			H.assert_eq(kept.valid(), false)
			epoch = 2
			H.assert_eq(kept.owned(), false)
		end)
	end)
end)

H.describe("dashboard requests, continued (2)", function()
	H.it("a closed page, and every older one, gets nothing more (gate-close)", function()
		with_flush(function(Flush)
			local requests = controller(Flush)
			local host = { webview_manager = { page_current = function() return true end } }
			local function ask(epoch)
				return requests.run(host, { app_name = "app", epoch = epoch }, answer("a"))
			end
			requests.close(3)
			requests.close(1)
			requests.close("9")
			H.assert_nil(ask(2))
			H.assert_nil(ask(3))
			H.assert_eq(ask(4).name, "a")
		end)
	end)
end)
