--- tests/unit/diagnostics/ui/test_metrics_apps_page_probe.lua

--- ==============================================================================
--- MODULE: Metrics Apps Page Probe Refusal Controls
--- DESCRIPTION:
--- Runs the native MetricsApps page probe against controlled ports. It reports
--- "ok" only after every page step answered, the page posted its one category
--- edit and the window was retired; every other answer is an error.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.diagnostics.metrics_apps_page_world")

local STEPS = { "initial", "filter", "filter_reset", "category_edit", "newer_manifest", "stale",
	"newer_categories", "select_before_rename", "rename_selected", "include_renamed", "include_remaining",
	"restore_categories" }

local function outcome(faults)
	local world = World.start(faults)
	World.drain(world)
	return world.receipt, world
end

local function refused(reason, faults)
	local receipt, world = outcome(faults)
	helpers.assert_not_nil(receipt, "no receipt for " .. reason)
	helpers.assert_eq(receipt.status, "error", "reported as success: " .. reason)
	local said = table.concat(receipt.errors, "\n")
	helpers.assert_true(said:find(reason, 1, true) ~= nil, "expected " .. reason .. ", said " .. said)
	return receipt, world
end

--- Changes the answer of one step.
local function answers(step, reply)
	return { evaluation = function(_, asked) if asked == step then return reply end end }
end

local function altered(change) return { message = function(_, message) change(message) end } end

helpers.describe("metrics apps page probe healthy run", function()
	helpers.it("publishes one receipt with every step and the page's category edit", function()
		local receipt, world = outcome()
		local steps = receipt.steps
		receipt.steps = nil
		helpers.assert_eq(receipt, {
			schema_version = 1, contract = "native.metrics-apps-page",
			scope = "actual UiBuilder and MetricsApps page; Host.show, SQLite and native choosers unmeasured",
			native_input = "not attempted; JavaScript DOM click only", ucc_userdata_gc = "unmeasured",
			nonce = "nonce-1", source_revision = "rev-1", source_manifest_digest = "digest-1",
			pid = 55, version = "1.2.3", arch = "arm64", status = "ok", errors = {}, phase = "complete",
			navigation_completed = true, native_apis_unmodified = true,
			readiness = { data = "function", categories = "function" },
			native_message = { name = "metrics_apps_bridge", webview_type = "userdata", webview_exact = true,
				main_frame = true, body = { action = "edit", app = "Editor", cat = "constructor", score = 0 } },
			cleanup = { callback_detached = true, window_consumed = true, product_timer_baseline = 0,
				product_timer_final = 0, probe_timers_final = 0, evaluation_pending = false },
			filter_scope = "category rename and DOM filter with non-null selection; Host.show and persistence unmeasured",
		})
		for _, name in ipairs(STEPS) do helpers.assert_eq(type(steps[name]), "string", name) end
		local names = {}
		for _, entry in ipairs(world.evaluations) do
			names[#names + 1] = entry.name
			helpers.assert_eq(entry.result_type, "string")
			helpers.assert_eq(entry.error_observation, "inspected table")
		end
		local wanted = { "readiness", "observer" }
		for _, name in ipairs(STEPS) do wanted[#wanted + 1] = name end
		wanted[#wanted + 1] = "click"
		helpers.assert_eq(names, wanted)
		helpers.assert_eq(world.raw_message, "inspected table")
		helpers.assert_eq(world.callback_bound, false)
		helpers.assert_nil(getmetatable(world.view))
		helpers.assert_eq(world.visible, false)
	end)

	helpers.it("opens the frozen page unfocused, in French, inside the screen", function()
		local _, world = outcome()
		local options = world.options
		helpers.assert_eq(options.assets_dir, World.ROOT .. "/_shared/ui/metrics_apps/")
		helpers.assert_eq(options.focus, false)
		helpers.assert_eq(options.delete_on_close, false)
		helpers.assert_true(options.usercontent == world.controller)
		helpers.assert_eq(options.frame, { x = 50, y = 60, w = 1100, h = 800 })
		helpers.assert_eq(world.locales, { "fr" })
		helpers.assert_eq(world.translated, true)
		helpers.assert_eq(world.privacy, { "redaction policy" })
		local root = World.ROOT
		helpers.assert_eq(world.env.package.path, root .. "/macos/?.lua;" .. root .. "/macos/?/init.lua;"
			.. root .. "/_shared/?.lua;" .. root .. "/_shared/?/init.lua;kept")
		local _, small = outcome({ frame = function() return { x = 0, y = 0, w = 600, h = 500 } end })
		helpers.assert_eq(small.options.frame, { x = 40, y = 40, w = 520, h = 420 })
	end)

	helpers.it("publishes older revisions for the stale step and newer ones after", function()
		local _, world = outcome()
		local revisions = {}
		for _, script in ipairs(world.scripts) do
			local manifest, categories = script:match("manifest_revision:(%d+),categories_revision:(%d+)")
			local edit = script:match("publishMetricsAppsCategories%(json%-%d+,(%d+)%)")
			if manifest then revisions[#revisions + 1] = manifest .. "/" .. categories end
			if edit then revisions[#revisions + 1] = edit end
		end
		helpers.assert_eq(revisions, { "1/1", "2", "2/1", "1/1", "1/3", "4", "5" })
	end)

end)

helpers.describe("metrics apps page probe healthy waits", function()
	helpers.it("waits for a late page, navigation and message", function()
		for _, signal in ipairs({ "navigation", "readiness", "observer", "operation", "click", "message" }) do
			local receipt = outcome({ delay = function(_, asked) if asked == signal then return 1 end end })
			helpers.assert_eq(receipt.status, "ok", signal)
		end
		local asked = 0
		local receipt = outcome({ evaluation = function(_, step)
			if step ~= "readiness" then return end
			asked = asked + 1
			if asked == 1 then return { decoded = { data = "undefined", categories = "function" } } end
			if asked == 2 then return { decoded = { data = "function", categories = "undefined" } } end
		end })
		helpers.assert_eq(receipt.status, "ok")
		helpers.assert_eq(asked, 3)
	end)
end)

local START = {
	["a configuration that is no table"] = { config = function() return "config" end },
	["a completion that is no function"] = { done = function() return "done" end },
	["no production root"] = { config = function(_, c) c.production_root = nil end },
	["another runtime"] = { config = function(_, c) c.expected_version = "9" end },
	["another readiness query"] = { config = function(_, c) c.readiness_query = "true" end },
	["an unreadable privacy policy"] = { policy_open = function() return true end },
	["a short privacy policy"] = { policy_read = function() return true end },
	["a privacy policy that cannot close"] = { policy_close = function() return true end },
	["a substituted WebView module"] = { webview_module = function() return {} end },
	["no screen"] = { screen = function() return true end },
	["a Lua window constructor"] = { prepare = function(_, env) env.hs.webview.new = function() end end },
	["a Lua controller constructor"] = { prepare = function(_, env) env.hs.webview.usercontent.new = function() end end },
	["a foreign factory"] = { source = function() return "/foreign.lua" end },
	["a missing window method"] = { prepare = function(w) w.view_methods.hide = nil end },
}

helpers.describe("metrics apps page probe refuses to start", function()
	for label, faults in pairs(START) do
		helpers.it(label, function()
			helpers.assert_eq(pcall(World.start, faults), false, "the probe started despite " .. label)
		end)
	end
end)

local FAULTS = {
	{ "actual factory view unavailable", { created = function() return true end } },
	{ "native policy differs", { delete_on_close = function() return true end } },
	{ "native policy differs", { new_windows = function() return true end } },
	{ "owned page closed unexpectedly", { shown = function(_, options) options.on_close() end } },
	{ "didFailNavigation", { navigation = function() return { "didFailNavigation" } end } },
	{ "didFailProvisionalNavigation", { navigation = function() return { "didFailProvisionalNavigation" } end } },
	{ "native JavaScript completion refused", answers("readiness", { failure = { code = 4 } }) },
	{ "native JavaScript completion refused", answers("observer", { value = 7 }) },
	{ "native JSON result unavailable", answers("observer", { value = "not json" }) },
	{ "native JavaScript submission not acknowledged", answers("observer", { ack = true, silent = true }) },
	{ "assertion failed", answers("observer", { decoded = { installed = 1 } }) },
	{ "assertion failed", answers("operation", { decoded = { applied = "yes", snapshot = {} } }) },
	{ "assertion failed", answers("operation", { decoded = { applied = true, snapshot = "none" } }) },
	{ "assertion failed", answers("click", { decoded = { clicked = 1 } }) },
	{ "unexpected native page message", { message = function() return "edit" end } },
	{ "native page identity differs", altered(function(m) m.name = "other" end) },
	{ "native page identity differs", altered(function(m) m.webView = {} end) },
	{ "native main frame missing", altered(function(m) m.frameInfo = nil end) },
	{ "native main frame missing", altered(function(m) m.frameInfo.mainFrame = 1 end) },
	{ "native category message differs", altered(function(m) m.body = "edit" end) },
	{ "native category message differs", altered(function(m) m.body.action = "open" end) },
	{ "native category message differs", altered(function(m) m.body.app = "Browser" end) },
	{ "native category message differs", altered(function(m) m.body.cat = "toString" end) },
	{ "native category message differs", altered(function(m) m.body.score = 1 end) },
	{ "native deadline exceeded", { message = function() return false end } },
	{ "native deadline exceeded", { navigation = function() return {} end } },
	{ "native deadline exceeded", answers("click", { silent = true }) },
	{ "probe delivery did not retire its exact timer",
		{ running = function(_, entry) return entry.delay == 0.05 end } },
	{ "probe timer retirement refused", { stop = function(_, entry) if entry.delay == 40 then return false end end } },
	{ "probe timer retirement refused", { running = function(_, entry) return entry.delay == 40 end } },
	{ "native callback detach refused", { set_callback = function(_, callback) if not callback then return false end end } },
	{ "owned native hide refused", { hide = function() return false end } },
	{ "owned native hide refused", { hide = function(world) return world.view end } },
	{ "native window or product timer retirement incomplete", { delete = function() return true end } },
	{ "native window or product timer retirement incomplete",
		{ count = function(world) if world.options then return 1 end return 0 end } },
}

helpers.describe("metrics apps page probe refusals", function()
	for index, case in ipairs(FAULTS) do
		helpers.it(index .. " " .. case[1], function() refused(case[1], case[2]) end)
	end

	helpers.it("refuses a second message from the page", function()
		refused("unexpected native page message", { delay = function() return 0.01 end,
			message = function(world, message)
				if world.sent then return end
				world.sent = true
				world.callback(message)
			end })
	end)

	helpers.it("refuses a replaced native method", function()
		for _, name in ipairs({ "evaluateJavaScript", "delete", "hide", "windowCallback", "deleteOnClose",
			"allowNewWindows" }) do
			local receipt = outcome({ shown = function(world)
				local inner = world.view_methods[name]
				world.view_methods[name] = function(...) return inner(...) end
			end })
			helpers.assert_eq(receipt.native_apis_unmodified, false, name)
		end
		for _, change in ipairs({
			function(w) w.env.hs.webview.new = function() end end,
			function(w) w.env.hs.webview.usercontent.new = function() end end,
			function(w)
				local inner = w.controller_methods.setCallback
				w.controller_methods.setCallback = function(...) return inner(...) end
			end,
		}) do
			helpers.assert_eq(outcome({ shown = change }).native_apis_unmodified, false)
		end
	end)
end)

helpers.describe("metrics apps page probe deadlines", function()
	helpers.it("gives up 40 s after it started on the monotonic clock", function()
		local function at(elapsed)
			local calls = 0
			return { time = function(world)
				calls = calls + 1
				if calls == 1 then return 0 end
				-- Past the deadline the clock runs on, so the retirement wait can end.
				return elapsed >= 40e9 and elapsed + math.floor(world.clock * 1e9) or elapsed
			end }
		end
		helpers.assert_eq((outcome(at(40e9 - 1000))).status, "ok")
		refused("native deadline exceeded", at(40e9))
	end)

	helpers.it("gives up from its own timer when no step ever runs", function()
		local _, world = refused("native deadline exceeded",
			{ swallow = function(_, delay) return delay == 0.01 end })
		helpers.assert_true(world.clock >= 40)
	end)

	helpers.it("waits 5 s for the window to retire before it reports it", function()
		local published, receipt
		outcome({ delete = function() return true end, done = function(world)
			return function(value) published, receipt = world.clock, value end
		end })
		helpers.assert_true(published >= 5 and published < 7, tostring(published))
		helpers.assert_eq(receipt.cleanup.window_consumed, false)
	end)

	helpers.it("ignores a page answer that arrives after the verdict", function()
		local receipt, world = outcome()
		for _, complete in ipairs(world.completions) do complete() end
		helpers.assert_eq(receipt.errors, {})
	end)

	helpers.it("refuses one completion delivered twice", function()
		refused("duplicate native evaluation completion", { evaluation = function(world, step)
			if step == "observer" and not world.twice then
				world.twice = true
				world.env.hs.timer.doAfter(0.02, function() world.completions[#world.completions]() end)
			end
		end })
	end)

	helpers.it("publishes once even when its own publication fails", function()
		local calls = 0
		local world = World.start({ done = function()
			return function() calls = calls + 1; error("publication refused") end
		end })
		pcall(World.drain, world)
		helpers.assert_eq(calls, 1)
	end)
end)
