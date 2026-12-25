--- tests/unit/ai/ui/menu/offers/test_owned_runtime_admission.lua

--- ==============================================================================
--- MODULE: Owned Runtime Offer Admission
--- DESCRIPTION:
--- After the helper installed the owned runtime, only the readmitted owner
--- decides whether the install is done (ai/ui/owned_runtime_install.lua): the
--- verdict of each owner state, the polling up to the owner's own deadline,
--- the way back in place or by a reload, and the install's progress session
--- the admission continues. The progress owner and deferred work are real.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.ui.menu.offers_world")

local TAG = "owned_runtime_install"
local LOG_HINT = "\n\nkarabiner.install_progress.log_hint|" .. World.LOG_PATH
local INSTALL_REASONS = { runtime_not_installed = true }

--- Runs a scenario over an install the helper finished.
--- @param scenario function Receives (install, world, Offer). install(options) confirms the offer
---   and answers the journal writes; options = { status, reload, readmit, session }.
local function with_install(scenario)
	World.run({ "ai.ui.owned_runtime_install", "keyboard.engine.runtime.install_progress" }, function(world)
		local Offer = require("ai.ui.owned_runtime_install")
		local Progress = require("keyboard.engine.runtime.install_progress")
		world.progress, world.events = Progress, {}
		Progress.subscribe(function(event) world.events[#world.events + 1] = event end)
		local function install(options)
			local writes = {}
			world.on_alert = function(_, _, first) return first end
			local started = Offer.open({
				install_owned_runtime = function(on_done)
					if options.session then Progress.step(options.session, "activate") end
					world.events = {}
					on_done(true)
					return true
				end,
				owned_runtime_status = options.status,
				readmit_owned_runtime = options.readmit,
				OWNED_INSTALL_REASONS = INSTALL_REASONS,
			}, options.reload, {
				read = function() return nil end,
				write = function(count, outcome) writes[#writes + 1] = count .. ":" .. outcome; return true end,
			})
			world.on_alert = nil
			helpers.assert_eq(started, true)
			return writes
		end
		scenario(install, world, Offer)
	end)
end

--- The recorded progress events, one line each.
--- @param world table
--- @return table lines
local function trail(world)
	local lines = {}
	for _, event in ipairs(world.events) do
		lines[#lines + 1] = event.origin .. " " .. event.kind
			.. (event.note and " " .. event.note .. " " .. event.outcome or "")
			.. (event.reason and " " .. event.reason .. ": " .. event.detail or "")
	end
	return lines
end

helpers.describe("Owned runtime admission: verdict", function()
	helpers.it("reads each owner state", function()
		with_install(function(_, _, Offer)
			for state, verdict in pairs({
				uninitialized = "pending", idle = "pending", starting = "pending", stopping = "pending", stopped = "pending",
				admitted = "admitted", peers_starting = "admitted", ready = "admitted",
			}) do
				-- The state decides alone: a stale reason beside it changes nothing.
				helpers.assert_eq(Offer.admission_verdict({ state = state, reason = "runtime_not_installed" },
					INSTALL_REASONS), verdict, state)
			end
			helpers.assert_eq(Offer.admission_verdict(nil, INSTALL_REASONS), "pending")
			helpers.assert_eq(Offer.admission_verdict({ state = "unavailable", reason = "runtime_not_installed" },
				INSTALL_REASONS), "refused")
			helpers.assert_eq(Offer.admission_verdict({ state = "failed", reason = "capture_app_identity_refused" },
				{ capture_app_identity_refused = true }), "app_refused", "only the app's reinstall helps")
			helpers.assert_eq(Offer.admission_verdict({ state = "unavailable", reason = "virtual_hid_not_active" },
				INSTALL_REASONS), "admitted", "a driver approval follows a real install")
		end)
	end)

	helpers.it("reports the admitted runtime as done, once, after the readmission", function()
		with_install(function(install, world)
			local reloads, state = 0, "starting"
			local writes = install({
				status = function() helpers.assert_eq(reloads, 1, "the owner is readmitted first"); return { state = state } end,
				reload = function() reloads = reloads + 1 end,
			})
			helpers.assert_eq(writes, { "1:running" }, "a pending owner is no outcome")
			helpers.assert_eq(#world.alerts, 1)
			state = "ready"
			helpers.assert_eq(world.fire(), 0.25)
			helpers.assert_eq(writes, { "1:running", "1:installed" })
			helpers.assert_eq(world.fire(), 0)
			helpers.assert_eq(world.alerts[2], { "karabiner.owned_install.done_title", "karabiner.owned_install.done",
				"common.ok" })
			helpers.assert_eq(reloads, 1, "the result dialog does not admit twice")
			helpers.assert_eq(#world.timers, 0)
			helpers.assert_eq(world.take_logs(TAG), {
				"info: Owned runtime install confirmed by the user.",
				"warn: The install's progress session was not running; the admission shows only in the menu.",
				"success: The installed owned runtime is admitted (ready).",
				"info: Showing the owned runtime install result of this run: done.",
			})
		end)
	end)

	helpers.it("reports each refusal with its own sentence and log line", function()
		for _, case in ipairs({
			{ { state = "failed", reason = "capture_app_identity_refused" }, "launcher_identity", "install_launcher_identity",
				"The helper installed the owned runtime, but this copy of the app fails the capture's proof." },
			{ { state = "unavailable", reason = "runtime_not_installed" }, "not_admitted", "install_not_admitted",
				"The helper installed the owned runtime, but the owner still refuses it (unavailable, runtime_not_installed)." },
		}) do
			with_install(function(install, world)
				local writes = install({ status = function() return case[1] end, reload = function() end })
				helpers.assert_eq(writes, { "1:running", "1:failed" })
				helpers.assert_eq(#world.timers, 1, "a verdict ends the polling")
				world.fire()
				helpers.assert_eq(world.alerts[2][1], "karabiner.owned_install.title")
				helpers.assert_eq(world.alerts[2][2],
					"karabiner.owned_install.failed|karabiner.owned_runtime_reason." .. case[2] .. LOG_HINT)
				local logs = world.take_logs(TAG)
				helpers.assert_eq(logs[3], "error: " .. case[4])
				helpers.assert_eq(logs[4], "info: Showing the owned runtime install result of this run: "
					.. require("keyboard.adapters.runtime.install").REASON[case[2]:upper()] .. ".")
				helpers.assert_eq(#logs, 4)
			end)
		end
	end)
end)

helpers.describe("Owned runtime admission: verdict, part 2", function()
	helpers.it("asks every quarter second up to the owner's 30 s deadline, then calls it unconfirmed", function()
		for _, case in ipairs({ { { state = "starting" }, "starting" }, { nil, "no owner" } }) do
			with_install(function(install, world)
				local looks = 0
				local writes = install({ status = function() looks = looks + 1; return case[1] end, reload = function() end })
				for _ = 1, 120 do
					helpers.assert_eq(#writes, 1, "no outcome before the deadline")
					helpers.assert_eq(world.fire(), 0.25)
				end
				helpers.assert_eq(looks, 121)
				helpers.assert_eq(writes, { "1:running", "1:failed" })
				helpers.assert_eq(world.take_logs(TAG)[3],
					"error: The installed owned runtime reached no verdict within 30 s (" .. case[2] .. ").")
				helpers.assert_eq(world.fire(), 0)
				helpers.assert_eq(world.alerts[2][2],
					"karabiner.owned_install.failed|karabiner.owned_runtime_reason.unconfirmed" .. LOG_HINT)
				helpers.assert_eq(#world.timers, 0)
			end)
		end
	end)

	helpers.it("does not wait for ever when the next look cannot be scheduled", function()
		with_install(function(install, world)
			world.timer_committed = false
			local writes = install({ status = function() return { state = "starting" } end, reload = function() end,
				session = "install" })
			helpers.assert_eq(writes, { "1:running", "1:failed" })
			helpers.assert_eq(trail(world)[3], "admission failed install_unconfirmed: "
				.. "the readmitted owner did not admit the installed runtime")
			helpers.assert_eq(world.take_logs(TAG)[2],
				"error: The owned runtime admission check could not be scheduled.")
			helpers.assert_eq(world.take_logs("deferred_work")[1],
				"error: Deferred work 'owned_runtime_install.confirm' did not commit: timer refused.")
		end)
	end)
end)

helpers.describe("Owned runtime admission: way back in", function()
	helpers.it("admits in place through the facade, and reloads the app only when it cannot", function()
		local previous = _G.hs.reload
		for _, case in ipairs({
			{ readmit = function() return true end, reloads = 0 },
			{ readmit = function() return false end, reloads = 1 },
			{ readmit = nil, reloads = 1 },
		}) do
			local ok, failure = pcall(with_install, function(install, world)
				local reloads = 0
				_G.hs.reload = function() reloads = reloads + 1 end
				install({ status = function() return { state = "ready" } end, readmit = case.readmit })
				helpers.assert_eq(reloads, case.reloads)
				local warned = false
				for _, line in ipairs(world.take_logs(TAG)) do
					warned = warned or line == "warn: The owned runtime could not be admitted in place; reloading instead."
				end
				helpers.assert_eq(warned, case.reloads == 1)
			end)
			_G.hs.reload = previous
			if not ok then error(failure, 0) end
		end
	end)

	helpers.it("retries an earlier attempt with the same way back", function()
		with_install(function(_, world, Offer)
			world.on_alert = function(_, _, first) return first end
			local readmitted, given = 0, 0
			local remap = {
				install_owned_runtime = function(on_done) on_done(true); return true end,
				owned_runtime_status = function() return { state = "ready" } end,
				readmit_owned_runtime = function() readmitted = readmitted + 1; return true end,
				OWNED_INSTALL_REASONS = INSTALL_REASONS,
			}
			local journal = { read = function() return nil end, write = function() return true end }
			Offer.open_after_attempt(remap, { count = 1, outcome = "failed" }, nil, journal)
			helpers.assert_eq(readmitted, 1)
			Offer.open_after_attempt(remap, { count = 1, outcome = "failed" }, function() given = given + 1 end, journal)
			helpers.assert_eq({ readmitted, given }, { 1, 1 }, "a caller's own way back replaces the facade's")
		end)
	end)
end)

helpers.describe("Owned runtime admission: progress session", function()
	helpers.it("continues the install's session and ends it with the verdict", function()
		with_install(function(install, world)
			local during
			install({ status = function() return { state = "ready" } end, session = "install",
				reload = function() during = world.progress.current().origin end })
			helpers.assert_eq(during, "admission", "the session is handed over before the owner restarts")
			helpers.assert_eq(trail(world), { "admission note owner_admission running",
				"admission note owner_admission done", "admission done" })
			helpers.assert_nil(world.progress.current())
			helpers.assert_eq(world.take_logs(TAG)[2], "success: The installed owned runtime is admitted (ready).",
				"a handed session is no warning")
			for _, line in ipairs(world.take_logs("remap.install_progress")) do
				helpers.assert_nil(line:find("^debug: "), "nothing is reported after the session ended: " .. line)
			end
		end)
		with_install(function(install, world)
			install({ status = function() return { state = "unavailable", reason = "runtime_not_installed" } end,
				session = "install", reload = function() end })
			helpers.assert_eq(trail(world), { "admission note owner_admission running",
				"admission note owner_admission failed", "admission failed install_not_admitted: "
				.. "the readmitted owner did not admit the installed runtime" })
		end)
	end)

	helpers.it("lets the driver approval take the session over", function()
		with_install(function(install, world)
			install({ status = function() return { state = "ready" } end, session = "install",
				reload = function() helpers.assert_eq(world.progress.step("approval", "approval"), true) end })
			helpers.assert_eq(world.progress.current().origin, "approval", "the verdict leaves the approval's session open")
		end)
	end)

	helpers.it("leaves a session it was not handed alone", function()
		for _, state in ipairs({ "ready", "unavailable" }) do
			with_install(function(install, world)
				install({ status = function() return { state = state, reason = "runtime_not_installed" } end,
					session = "admission", reload = function() end })
				helpers.assert_eq(trail(world), {})
				helpers.assert_eq(world.progress.current().origin, "admission")
			end)
		end
	end)
end)
