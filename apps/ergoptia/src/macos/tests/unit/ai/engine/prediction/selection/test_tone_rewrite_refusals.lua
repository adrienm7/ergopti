--- tests/unit/ai/engine/prediction/selection/test_tone_rewrite_refusals.lua

--- ==============================================================================
--- MODULE: Tone Rewrite Refusals and Ownership (macOS)
--- DESCRIPTION:
--- Runs ai/engine/prediction/tone_rewrite.lua with the real tone ladder and the
--- real publication receipt over faked ports (prediction engine, text actions,
--- focused window, native destination, tooltip), and drives each reason a step
--- does nothing: which call is made with which argument, what is left of the
--- step in flight and what the log says.
--- ==============================================================================

local helpers = require("tests.helpers")
local LogFixture = require("tests.support.ai.agt_log_fixture")
local Ports = require("tests.support.ai.agt_selection_ports_fixture")
local Tone = require("ai.engine.prediction.tone")
local logged = Ports.logged

local MODULES = {
	"ai.engine.prediction.tone_rewrite", "ai.engine.prediction.selection_publication",
	"ai.engine.prediction.engine", "shortcuts.engine.actions.text", "platform.focus.window_info",
	"hotstrings.engine.expander.utils", "core.ui.ui.tooltip", "core.logger.engine.logger",
}

--- Installs the prediction engine's rewrite admission.
local function engine_port(world)
	world.engine = {
		admit_answer_request = function(label)
			world.labels[#world.labels + 1] = label
			return world.admitted
		end,
		current_request_revision = function() return world.revision end,
		get_llm_enabled = function() return world.enabled end,
		request_selection_rewrite = function(profile_id, source, on_raw, on_fail, check)
			world.requests[#world.requests + 1] = {
				profile_id = profile_id, source = source, on_raw = on_raw, on_fail = on_fail, check = check,
			}
			return true
		end,
	}
	package.loaded["ai.engine.prediction.engine"] = world.engine
end

--- Loads the module over fakes.
--- @param scenario function Receives (Rewrite, world).
local function with_tone(scenario)
	helpers.with_fresh_modules(MODULES, function()
		local world = { revision = 4, enabled = true, admitted = true, requests = {}, labels = {} }
		Ports.notices(world)
		Ports.selection(world)
		engine_port(world)
		world.tone = require("ai.engine.prediction.tone_rewrite")
		scenario(world.tone, world)
	end)
end

--- Starts a step and delivers the copied selection.
local function selected(world, selection, direction, cycle)
	helpers.assert_eq(world.tone.step(direction or Tone.MORE_FORMAL, cycle == true, "tap_3"), true)
	world.reads[#world.reads].on_selection(selection or "merci")
end

helpers.describe("tone rewrite argument and admission refusals", function()
	helpers.it("refuses a direction off the ladder and a cycle flag that is no boolean", function()
		with_tone(function(Rewrite, world)
			local ok, err = pcall(Rewrite.step, 0, false)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(err):find("direction must be", 1, true) ~= nil)
			ok, err = pcall(Rewrite.step, Tone.MORE_FORMAL, "yes")
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(err):find("cycle must be a boolean", 1, true) ~= nil)
			helpers.assert_eq(#world.labels, 0)
		end)
	end)

	helpers.it("asks the engine's admission under its own name and copies nothing when refused", function()
		with_tone(function(Rewrite, world)
			world.admitted = false
			helpers.assert_eq(Rewrite.step(Tone.MORE_FAMILIAR, false), false)
			helpers.assert_eq(world.labels[1], "Tone rewrite")
			helpers.assert_eq(#world.reads, 0)
		end)
	end)

	helpers.it("names the missing function when a collaborator does not offer it", function()
		for _, case in ipairs({
			{ module = "engine", method = "admit_answer_request", name = "ai.engine.prediction.engine" },
			{ module = "text", method = "read_copied_selection", name = "shortcuts.engine.actions.text" },
		}) do
			with_tone(function(Rewrite, world)
				world[case.module][case.method] = nil
				helpers.assert_eq(Rewrite.step(Tone.MORE_FORMAL, false), false)
				helpers.assert_eq(#world.reads, 0)
				logged(world, "error", "'" .. case.name .. "." .. case.method .. "' is unavailable")
			end)
		end
	end)
end)

helpers.describe("tone rewrite destination and step ownership", function()
	helpers.it("refuses a window it cannot identify before anything is copied", function()
		with_tone(function(Rewrite, world)
			world.focus = nil
			helpers.assert_eq(Rewrite.step(Tone.MORE_FORMAL, false), false)
			helpers.assert_eq(#world.reads, 0)
			logged(world, "info", "focused window cannot be identified")
		end)
	end)

	helpers.it("refuses an unclassified destination and keeps the step in flight", function()
		with_tone(function(Rewrite, world)
			selected(world)
			world.destination = false
			helpers.assert_eq(Rewrite.step(Tone.MORE_FORMAL, false), false)
			helpers.assert_eq(#world.reads, 1)
			logged(world, "info", "destination is not classified")
			world.destination = true
			helpers.assert_true(world.requests[1].check(), "the earlier request still owns the selection")
		end)
	end)

	helpers.it("keeps the step in flight when the selection cannot be read now", function()
		with_tone(function(Rewrite, world)
			selected(world)
			world.read_started = false
			helpers.assert_eq(Rewrite.step(Tone.MORE_FORMAL, false), false)
			helpers.assert_eq(#world.reads, 2)
			logged(world, "info", "selection cannot be read now")
			helpers.assert_true(world.requests[1].check(), "the earlier request still owns the selection")
		end)
	end)

	helpers.it("hands the action parent and the receipt to the copy, and supersedes the step before", function()
		with_tone(function(Rewrite, world)
			selected(world)
			helpers.assert_eq(world.reads[1].parent, "tap_3")
			helpers.assert_nil(world.reads[1].on_empty)
			helpers.assert_true(world.reads[1].check.current())
			logged(world, "debug", "Tone step 1 started (direction 1, cycle: false).")
			helpers.assert_eq(Rewrite.step(Tone.MORE_FAMILIAR, true), true)
			helpers.assert_eq(world.reads[1].check.current(), false)
			helpers.assert_eq(world.requests[1].check(), false)
			helpers.assert_true(world.reads[2].check.current())
		end)
	end)

	helpers.it("revokes the receipt when another request starts or the AI is switched off", function()
		with_tone(function(_, world)
			selected(world)
			helpers.assert_true(world.requests[1].check())
			world.revision = 5
			helpers.assert_eq(world.requests[1].check(), false)
			world.revision = 4
			world.enabled = false
			helpers.assert_eq(world.requests[1].check(), false)
		end)
	end)
end)

helpers.describe("tone rewrite of a delivered selection", function()
	helpers.it("requests the next register of the original text", function()
		with_tone(function(_, world)
			selected(world, "merci", Tone.MORE_FAMILIAR)
			helpers.assert_eq(#world.requests, 1)
			helpers.assert_eq(world.requests[1].profile_id, "tone_familiar")
			helpers.assert_eq(world.requests[1].source, "merci")
		end)
	end)

	helpers.it("drops a selection copied for a revoked step", function()
		with_tone(function(Rewrite, world)
			helpers.assert_true(Rewrite.step(Tone.MORE_FORMAL, false))
			Rewrite.reset()
			world.reads[1].on_selection("merci")
			helpers.assert_eq(#world.requests, 0)
			helpers.assert_eq(#world.notices, 0)
			logged(world, "info", "Tone step dropped")
			logged(world, "debug", "Tone memory cleared")
		end)
	end)

	helpers.it("requests nothing for a selection holding no text", function()
		with_tone(function(_, world)
			selected(world, "  \n ")
			helpers.assert_eq(#world.requests, 0)
			helpers.assert_eq(#world.notices, 0)
			logged(world, "info", "holds no text (empty_selection)")
		end)
	end)

	helpers.it("says which end of the ladder was reached", function()
		for _, case in ipairs({
			{ direction = Tone.MORE_FORMAL, key = "llm.tone.most_formal" },
			{ direction = Tone.MORE_FAMILIAR, key = "llm.tone.most_familiar" },
		}) do
			with_tone(function(Rewrite, world)
				local text = "merci"
				for _ = 1, 4 do
					selected(world, text, case.direction)
					if #world.notices > 0 then break end
					world.requests[#world.requests].on_raw("REWRITE: " .. text .. "!")
					world.replaces[#world.replaces].on_checked(true)
					text = text .. "!"
				end
				helpers.assert_true(Rewrite.get_memory() ~= nil)
				helpers.assert_eq(#world.notices, 1)
				helpers.assert_eq(world.notices[1].content, require("core.i18n.engine.i18n").get(case.key))
				helpers.assert_eq(world.notices[1].flags[1], true)
				helpers.assert_eq(world.notices[1].flags[2], true)
				logged(world, "info", "already at the end of the ladder")
				helpers.assert_eq(LogFixture.count(world.logs, "warn"), 0)
			end)
		end
	end)

	helpers.it("warns when the end-of-ladder notice could not be shown", function()
		for _, breakage in ipairs({
			function(world) world.tooltip_result = false end,
			function(world) world.tooltip.show = function() error("no canvas") end end,
			function(world) world.tooltip.show = nil end,
		}) do
			with_tone(function(_, world)
				breakage(world)
				selected(world, "salut", Tone.MORE_FAMILIAR)
				world.requests[1].on_raw("REWRITE: yo")
				world.replaces[1].on_checked(true)
				selected(world, "yo", Tone.MORE_FAMILIAR)
				logged(world, "warn", "Tone notice 'llm.tone.most_familiar' was not shown")
			end)
		end
	end)
end)

helpers.describe("tone rewrite of the model's answer", function()
	helpers.it("replaces the copied selection and remembers the rewrite as the paste starts", function()
		with_tone(function(Rewrite, world)
			selected(world, "merci")
			world.requests[1].on_raw("REWRITE: Je vous remercie.")
			local replace = world.replaces[1]
			helpers.assert_eq(replace.expected, "merci")
			helpers.assert_eq(replace.text, "Je vous remercie.")
			helpers.assert_eq(replace.parent, "tap_3")
			helpers.assert_true(replace.check == world.reads[1].check, "the same receipt guards the paste")
			helpers.assert_nil(Rewrite.get_memory(), "nothing is remembered before the selection matched")
			replace.on_checked(true)
			helpers.assert_eq(Rewrite.get_memory().output, "Je vous remercie.")
			helpers.assert_eq(Rewrite.get_memory().source, "merci")
			logged(world, "info", "Tone replacement admitted for 'tone_formal' (17 byte(s)).")
			helpers.assert_eq(LogFixture.count(world.logs, "warn"), 0)
		end)
	end)

	helpers.it("remembers nothing when the selection changed", function()
		with_tone(function(Rewrite, world)
			selected(world)
			world.requests[1].on_raw("REWRITE: Merci bien.")
			world.replaces[1].on_checked(false)
			helpers.assert_nil(Rewrite.get_memory())
			logged(world, "info", "selection changed while the model answered")
		end)
	end)

	helpers.it("warns when another text action owns the clipboard", function()
		with_tone(function(_, world)
			selected(world)
			world.replace_started = false
			world.requests[1].on_raw("REWRITE: Merci bien.")
			logged(world, "warn", "another text action still owns the clipboard")
		end)
	end)

	helpers.it("quotes the start of an answer that holds no rewrite", function()
		with_tone(function(_, world)
			selected(world)
			world.requests[1].on_raw(string.rep("a", 120) .. "TAILEND")
			helpers.assert_eq(#world.replaces, 0)
			local line = logged(world, "warn", "holds no rewrite ('" .. string.rep("a", 120) .. "')")
			helpers.assert_nil(line.text:find("TAILEND", 1, true))
		end)
	end)

	helpers.it("quotes no half of an accented letter", function()
		with_tone(function(_, world)
			selected(world)
			world.requests[1].on_raw("x" .. string.rep("é", 100))
			local line = logged(world, "warn", "holds no rewrite ('x" .. string.rep("é", 59) .. "')")
			helpers.assert_not_nil(utf8.len(line.text))
		end)
	end)
end)

helpers.describe("tone rewrite answers that must not be typed", function()
	helpers.it("types nothing into another or an unidentified window", function()
		for _, other in ipairs({ "8:202", false }) do
			with_tone(function(_, world)
				selected(world)
				-- The receipt re-reads the focus too: change it only after its check
				local reads = 0
				package.loaded["platform.focus.window_info"].focused_identity = function()
					reads = reads + 1
					if reads == 1 then return "7:101" end
					return other or nil
				end
				world.requests[1].on_raw("REWRITE: Merci bien.")
				helpers.assert_eq(#world.replaces, 0)
				logged(world, "info", "focus moved to another window (7:101 → " .. tostring(other or nil) .. ")")
			end)
		end
	end)

	helpers.it("types nothing for a revoked step", function()
		with_tone(function(Rewrite, world)
			selected(world)
			Rewrite.reset()
			world.requests[1].on_raw("REWRITE: Merci bien.")
			helpers.assert_eq(#world.replaces, 0)
			logged(world, "info", "Tone answer ignored: its selection owner was revoked.")
		end)
	end)

	helpers.it("stops at a missing replacement function", function()
		with_tone(function(_, world)
			selected(world)
			world.text.replace_copied_selection = nil
			world.requests[1].on_raw("REWRITE: Merci bien.")
			logged(world, "error", "replace_copied_selection' is unavailable")
		end)
	end)

	helpers.it("reports a model that gave no answer, unless the step was revoked", function()
		with_tone(function(Rewrite, world)
			selected(world)
			world.requests[1].on_fail()
			logged(world, "warn", "Tone rewrite to 'tone_formal' failed")
			Rewrite.reset()
			local before = LogFixture.count(world.logs, "warn")
			world.requests[1].on_fail()
			helpers.assert_eq(LogFixture.count(world.logs, "warn"), before)
		end)
	end)
end)
