--- tests/unit/diagnostics/ui/test_metrics_apps_page_stages.lua

--- ==============================================================================
--- MODULE: Metrics Apps Page Probe Stage Controls
--- DESCRIPTION:
--- What the MetricsApps page probe asks of the page at each step, the stage it
--- names when it stops, and the retirement it requires before its one receipt.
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

local function said(receipt) return table.concat(receipt.errors, "\n") end

local function refused(reason, faults)
	local receipt, world = outcome(faults)
	helpers.assert_not_nil(receipt, "no receipt for " .. reason)
	helpers.assert_eq(receipt.status, "error", "reported as success: " .. reason)
	helpers.assert_true(said(receipt):find(reason, 1, true) ~= nil, "expected " .. reason .. ", said " .. said(receipt))
	return receipt, world
end

local function has(script, text)
	helpers.assert_true(script:find(text, 1, true) ~= nil, "the page was not asked for " .. text)
end

--- The values the probe handed to the page, by their opaque argument text.
local function argument(world, token) return world.sealed[tonumber(token:match("%d+"))] end

local function manifest(editor, browser)
	return { ["2026-10-20"] = {
		Editor = { app_time_ms = editor, chars = 10, category = "Productivity",
			hourly = { ["12"] = { c = 10, time_ms = 60000 } } },
		Browser = { app_time_ms = browser, chars = 20, category = "Utilities",
			hourly = { ["13"] = { c = 20, time_ms = 120000 } } } } }
end

local ORIGINAL = { Editor = { type = "constructor", score = 0 }, Browser = { type = "toString", score = 0 } }
local RENAMED = { Editor = { type = "Mon équipe", score = 1 }, Browser = { type = "toString", score = 0 } }

--- Runs a healthy probe and indexes the twelve operation scripts by step.
local function operations()
	local _, world = outcome()
	local scripts = {}
	for index, name in ipairs(STEPS) do scripts[name] = world.scripts[index + 2] end
	return scripts, world
end

helpers.describe("metrics apps page probe page requests", function()
	helpers.it("publishes the two manifests and the empty stale ones", function()
		local scripts, world = operations()
		for name, wanted in pairs({ initial = manifest(60000, 120000), newer_manifest = manifest(120000, 240000),
			stale = {}, newer_categories = {} }) do
			local data, categories = scripts[name]:match(
				"const applied=window%.publishMetricsAppsData%((json%-%d+),(json%-%d+),{}, {manifest_revision:%d+,"
				.. "categories_revision:%d+}%);")
			helpers.assert_not_nil(data, name)
			helpers.assert_eq(argument(world, categories), ORIGINAL)
			helpers.assert_eq(argument(world, data), wanted, name)
		end
	end)

	helpers.it("edits, renames and restores the categories", function()
		local scripts, world = operations()
		for name, wanted in pairs({ category_edit = RENAMED, rename_selected = RENAMED, restore_categories = ORIGINAL }) do
			local token = scripts[name]:match("const applied=window%.publishMetricsAppsCategories%((json%-%d+),%d+%);")
			helpers.assert_eq(argument(world, token), wanted, name)
		end
	end)

	helpers.it("clicks the intended filter button and fails the step when it is missing", function()
		local scripts = operations()
		for name, case in pairs({
			filter = { "toString", "Initial filter unavailable", "button[data-cat]" },
			filter_reset = { "toString", "Initial filter reset unavailable", "button[data-cat]" },
			select_before_rename = { "toString", "Filter before rename unavailable",
				"#category-filter-buttons button[data-cat]" },
			include_renamed = { "Mon équipe", "Renamed filter unavailable", "#category-filter-buttons button[data-cat]" },
			include_remaining = { "toString", "Remaining filter unavailable",
				"#category-filter-buttons button[data-cat]" },
		}) do
			local script = scripts[name]
			has(script, "const button=[...document.querySelectorAll(")
			has(script, case[3])
			has(script, "b.getAttribute('data-cat')==='" .. case[1] .. "'")
			has(script, "if(!button)throw new Error('" .. case[2] .. "');button.click();const applied=true;")
		end
	end)

	helpers.it("takes one snapshot of the drawn page after each operation", function()
		local scripts = operations()
		for _, name in ipairs(STEPS) do
			local script = scripts[name]
			helpers.assert_eq(script:sub(1, 6), "(()=>{", name)
			helpers.assert_eq(script:sub(-4), "})()", name)
			has(script, "page.show('days');")
			has(script, "page.show('apps');")
			has(script, "script_errors: window.__ergoptiMetricsPageObservation.errors.length")
			has(script, "return JSON.stringify({applied, snapshot});")
		end
	end)

	helpers.it("probes readiness, observes page errors and clicks the Editor category", function()
		local _, world = outcome()
		local readiness, observer, click = world.scripts[1], world.scripts[2], world.scripts[#world.scripts]
		has(readiness, "return JSON.stringify({data:typeof window.publishMetricsAppsData,"
			.. "categories:typeof window.publishMetricsAppsCategories,ready_state:document.readyState,")
		has(readiness, "private_owner_exposed:Object.prototype.hasOwnProperty.call(window,'metricsAppsPublications')")
		has(observer, "window.__ergoptiMetricsPageObservation={errors,data:window.publishMetricsAppsData,")
		has(observer, "window.addEventListener('error',")
		has(observer, "window.addEventListener('unhandledrejection',")
		has(click, "textContent.trim()==='Editor'")
		has(click, "row.querySelector('.app-cat-cell').click()")
		helpers.assert_true(world.options.title ~= "")
		helpers.assert_true(world.policy_path:find(World.ROOT .. "/_shared/", 1, true) == 1)
		helpers.assert_true(world.state.finished)
	end)

	helpers.it("records an answer that is no text as the runtime describes it", function()
		local _, world = outcome({ evaluation = function(_, step) if step == "observer" then return { value = 7 } end end })
		helpers.assert_eq(world.evaluations[2].result, "inspected number")
		helpers.assert_eq(world.evaluations[2].result_type, "number")
		helpers.assert_eq(world.evaluations[1].result:sub(1, 5), "json-")
	end)
end)

helpers.describe("metrics apps page probe stages", function()
	helpers.it("names the operation it stopped at", function()
		for index, name in ipairs(STEPS) do
			local receipt = refused("native JavaScript completion refused", { evaluation = function(_, step, operation)
				if step == "operation" and operation == index then return { failure = { code = 4 } } end
			end })
			helpers.assert_eq(receipt.phase, name)
		end
	end)

	helpers.it("names the message stage, and the evaluation still pending", function()
		local receipt = refused("native deadline exceeded", { message = function() return false end })
		helpers.assert_eq(receipt.phase, "native_message")
		helpers.assert_eq(receipt.cleanup.evaluation_pending, false)
		local silent = refused("native deadline exceeded", { evaluation = function(_, step)
			if step == "click" then return { silent = true } end end })
		helpers.assert_eq(silent.cleanup.evaluation_pending, true)
	end)

	helpers.it("asks the page nothing once it failed to load", function()
		local receipt, world = refused("didFailNavigation",
			{ navigation = function() return { "didFailNavigation", "didFinishNavigation" } end })
		helpers.assert_eq(receipt.phase, "opening")
		helpers.assert_eq(#world.scripts, 0)
	end)

	helpers.it("waits for its own window to finish loading", function()
		for _, faults in ipairs({
			{ navigation = function() return { "didCommitNavigation" } end },
			{ navigation = function() return {} end, shown = function(world, options)
				world.env.hs.timer.doAfter(0.02, function() options.on_navigation("didFinishNavigation", {}) end)
			end },
		}) do
			local receipt, world = refused("native deadline exceeded", faults)
			helpers.assert_eq(receipt.navigation_completed, false)
			helpers.assert_eq(#world.scripts, 0)
		end
	end)

	helpers.it("keeps a refused page message even when a good one follows it", function()
		refused("native page identity differs", { message = function(world, message)
			world.callback({ name = "other", webView = message.webView })
		end })
	end)

	helpers.it("reports a page failure raised while it retires the window", function()
		refused("didFailNavigation", { hide = function(world)
			world.options.on_navigation("didFailNavigation", world.view)
		end })
	end)

	helpers.it("refuses a window consumed before the next step", function()
		refused("evaluation owner unavailable", { evaluation = function(world, step)
			if step ~= "observer" then return end
			world.env.hs.timer.doAfter(0.005, function() debug.setmetatable(world.view, nil) end)
		end })
	end)

	helpers.it("cleans only what it had created", function()
		local receipt = refused("assertion failed", { timer = function(_, delay) return delay == 40 end })
		-- Nothing but the refusal and the wait for a window that never existed.
		helpers.assert_eq(#receipt.errors, 2, said(receipt))
		helpers.assert_true(receipt.errors[2]:find("retirement incomplete", 1, true) ~= nil)
		helpers.assert_eq(receipt.cleanup.callback_detached, false)
		helpers.assert_eq(receipt.cleanup.window_consumed, false)
		local gone = refused("evaluation owner unavailable", { evaluation = function(world, step)
			if step ~= "observer" then return end
			world.env.hs.timer.doAfter(0.005, function() debug.setmetatable(world.view, nil) end)
		end })
		helpers.assert_eq(#gone.errors, 1, said(gone))
	end)
end)

--- Lets the window be consumed only a moment after it was asked to close.
local function late_consumption(extra)
	return { delete = function(world)
		world.env.hs.timer.doAfter(0.2, function() debug.setmetatable(world.view, nil) end)
		if extra then extra(world) end
		return true
	end }
end

helpers.describe("metrics apps page probe retirement", function()
	helpers.it("retires once although a late answer arrives while it waits", function()
		local faults = late_consumption(function(world)
			world.env.hs.timer.doAfter(0.02, function() world.completions[1]() end)
		end)
		local receipt, world = refused("duplicate native evaluation completion", faults)
		helpers.assert_eq(world.hides, 1)
		helpers.assert_eq(world.detaches, 1)
		helpers.assert_eq(receipt.cleanup.window_consumed, true)
	end)

	helpers.it("publishes once when the publication fails inside the wait", function()
		local calls = 0
		local faults = late_consumption()
		faults.done = function() return function() calls = calls + 1; error("publication refused") end end
		local world = World.start(faults)
		pcall(World.drain, world)
		helpers.assert_eq(calls, 1)
	end)

	helpers.it("still publishes when a wait step fails while retiring", function()
		local faults = late_consumption()
		faults.running = function(world) return world.hides ~= nil end
		local receipt = refused("probe delivery did not retire its exact timer", faults)
		helpers.assert_eq(receipt.phase, "complete")
	end)

	helpers.it("retires the window when a step fails before retirement", function()
		local receipt = refused("probe delivery did not retire its exact timer",
			{ running = function(world, entry) return world.hides == nil and entry.delay == 0.05 end })
		helpers.assert_eq(receipt.cleanup.window_consumed, true)
	end)

	helpers.it("counts a timer it could not stop, and stops it on the second try", function()
		local function once()
			local tried = false
			return { stop = function(_, entry)
				if entry.delay ~= 40 or tried then return nil end
				tried = true
				return false
			end }
		end
		local receipt = refused("probe timer retirement refused", once())
		helpers.assert_eq(receipt.cleanup.probe_timers_final, 0)
		local held = refused("probe timer retirement refused",
			{ stop = function(_, entry) if entry.delay == 40 then return false end end })
		helpers.assert_eq(held.cleanup.probe_timers_final, 1)
	end)

end)

helpers.describe("metrics apps page probe timers and clocks", function()
	helpers.it("holds its pending timers while it runs", function()
		for _, steps in ipairs({ 1, 2, 3, 4, 6, 9 }) do
			local world = World.start()
			World.drain(world, steps)
			local pending, held, probes = {}, 0, 0
			for _, entry in ipairs(world.queue) do
				if not entry.stopped then
					pending[entry.handle] = true
					if entry.delay == 0.05 or entry.delay == 40 then probes = probes + 1 end
				end
			end
			for timer in pairs(world.state.timers) do
				held = held + 1
				helpers.assert_true(pending[timer] == true, "a fired timer is still held")
			end
			helpers.assert_eq(held, probes, "a pending probe timer is not held")
		end
	end)

	helpers.it("gives the window exactly 5 s on the monotonic clock", function()
		local closing, asked = false, 0
		local receipt = outcome({
			delete = function() closing = true; return true end,
			time = function()
				if not closing then return 3e9 end
				asked = asked + 1
				return asked == 1 and 3e9 or 8e9
			end,
		})
		helpers.assert_not_nil(receipt, "the wait did not end at 5 s")
		helpers.assert_true(said(receipt):find("retirement incomplete", 1, true) ~= nil)
	end)

	helpers.it("counts 40 s from its start, to the nanosecond", function()
		local function at(elapsed)
			return { swallow = function(_, delay) return delay == 40 end, time = function(world)
				if not world.view then return 7e9 end
				-- Exactly `elapsed` while the steps run, then on, so the retirement wait can end.
				if not world.detaches then return 7e9 + elapsed end
				return 7e9 + elapsed + math.floor(world.clock * 1e9)
			end }
		end
		helpers.assert_eq((outcome(at(40e9 - 1000))).status, "ok")
		refused("native deadline exceeded", at(40e9))
	end)
end)
