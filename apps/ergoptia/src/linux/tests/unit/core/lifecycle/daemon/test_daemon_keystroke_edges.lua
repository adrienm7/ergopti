--- tests/unit/core/lifecycle/daemon/test_daemon_keystroke_edges.lua

--- ==============================================================================
--- MODULE: Edges Of The Running Daemon's Keystroke Path
--- DESCRIPTION:
--- The narrow cases of one typed key: what a failed or replayed output leaves,
--- what the layers under the hotstrings are asked, and what the preview shows.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.daemon_world")
local Optional = require("tests.support.core.daemon_optional")

local STAR = "★"
local DRY = { "--device", "/d", "--config", "/c", "--dry-run" }
local mapping = World.mapping

local function with(names, facts, body)
	facts.prepare = Optional.with(names)
	World.ready(facts, body)
end

local function last(world, name)
	local calls = world.called(name)
	return calls[#calls]
end

--- What the last-word memory is told about the caret.
local function remember(world)
	local moves = {}
	world.engine:attach_typed_word({ find = function() return nil end, backspace = function() end,
		restored = function() end, leave = function(_, text, _, caret) moves[#moves + 1] = { text, caret } end })
	return moves
end

local WORD_START = mapping("ab", "word", { is_word = true })

helpers.describe("what one key hands the other owners", function()
	helpers.it("lets the metrics ask whether a word is a trigger", function()
		for _, typed in ipairs({ "a", "\t" }) do
			World.ready({ mappings = { mapping("btw", "by the way") } }, function(world)
				world.type(typed)
				local known = last(world, "keys.record_roi_text")[3]
				helpers.assert_eq({ known("btw"), known("zzz") }, { true, false })
			end)
		end
	end)

	helpers.it("keeps the word metrics only for an admitted field", function()
		World.ready({}, function(world)
			world.forget()
			world.type("ab")
			helpers.assert_eq(world.count("keys.discard_roi"), 0)
		end)
		World.ready({ admitted = false }, function(world)
			world.forget()
			world.cb.onChar("a", 30)
			helpers.assert_eq(world.count("keys.discard_roi"), 1)
		end)
	end)

	helpers.it("retains the field from this key's own proof, without waiting", function()
		World.ready({}, function(world)
			world.forget()
			world.type("a")
			helpers.assert_eq(world.called("guard.capture")[1], { [2] = true })
		end)
	end)

	helpers.it("tells the dictionary when a preview row is on offer", function()
		with({ "preview" }, { offered = true, dictionary_ready = true }, function(world)
			world.type("teh ")
			helpers.assert_eq(world.called("dictionary.correction")[1][1].preview_showing, true)
			helpers.assert_eq(last(world, "dictionary.key")[1].preview_showing, true)
		end)
		with({ "preview" }, { dictionary_ready = true }, function(world)
			world.type("teh ")
			helpers.assert_eq(world.called("dictionary.correction")[1][1].preview_showing, false)
			helpers.assert_eq(last(world, "dictionary.key")[1].preview_showing, false)
		end)
	end)

	helpers.it("answers a blocked key as the capture gate does", function()
		World.ready({ prepare = function(world)
			local new = require("platform.input.capture_gate").new
			package.loaded["platform.input.capture_gate"] = { new = function(options)
				world.gate = new(options); return world.gate
			end }
		end }, function(world)
			world.gate.acquire("window", 1)
			helpers.assert_eq({ world.cb.onChar("a", 30) }, { nil, "input capture blocked" })
			world.forget()
			world.cb.onPhysical(30, "a", "a", 0)
			world.gate.release("window", 1)
			world.cb.onHold(30, 100)
			helpers.assert_eq(world.count("keys.record_hold"), 1, "a release under it owns no hold")
		end)
	end)

	helpers.it("counts a press and a repeat as activity, and owes a restore only to a press", function()
		World.ready({}, function(world)
			world.forget()
			world.cb.onPhysical(30, "a", "a", 1)
			helpers.assert_eq(world.count("owed_restore.before_press"), 1)
			world.cb.onPhysical(30, "a", "a", 2)
			world.cb.onPhysical(30, "a", "a", 0)
			helpers.assert_eq(world.count("input_activity.note_press"), 2)
			helpers.assert_eq(world.count("owed_restore.before_press"), 1)
		end)
	end)
end)

helpers.describe("the expansion delay and the repeat, at their edges", function()
	helpers.it("expands without a delay resolver", function()
		World.ready({ mappings = { mapping("btw", "by the way") }, prepare = function()
			package.loaded["hotstrings.engine.catalogue.config"].resolve = false
		end }, function(world)
			world.type("btw")
			helpers.assert_eq(world.screen, "by the way")
		end)
	end)

	helpers.it("says how long a refused trigger waited, in seconds", function()
		World.ready({ mappings = { mapping("btw", "by the way") }, delay = 1 }, function(world)
			world.type("bt")
			world.key("w", 30, 2006)
			helpers.assert_true(world.logged("debug", "waited 2.01s for its expander"))
		end)
	end)

	helpers.it("lets a hotstring ending in the magic key win over the repeat", function()
		World.ready({ repeat_enabled = true, mappings = { mapping("o" .. STAR, "x") } }, function(world)
			world.type("po" .. STAR)
			helpers.assert_eq(world.screen, "px")
			helpers.assert_eq(#world.injected, 1)
		end)
	end)

	helpers.it("corrects a word a dynamic rule does not claim", function()
		local correction = { trigger = "teh", typed_trigger = "teh", replacement = "the ", backspace_count = 4 }
		with({ "dynamic" }, { dictionary_ready = true, correction = correction }, function(world)
			world.type("teh ")
			helpers.assert_eq(world.screen, "the ")
		end)
	end)

	helpers.it("logs the characters of a trigger, not its bytes", function()
		World.ready({ mappings = { mapping("é" .. STAR, "été") } }, function(world)
			world.type("é" .. STAR)
			helpers.assert_true(world.logged("debug", "trigger 2 char(s), replacement 3 char(s)"))
		end)
	end)

	helpers.it("empties the line at Enter in a terminal, unless Enter expanded", function()
		local terminal = { appId = "gnome-terminal", windowTitle = "sh" }
		with({ "lifecycle" }, { foreground = terminal }, function(world)
			world.type("ab\n")
			helpers.assert_eq(world.engine:current_buffer(), "")
		end)
		with({ "lifecycle" }, { foreground = terminal, mappings = { { trigger = "ab", replacement = "cd" } } },
			function(world)
				world.type("ab\n")
				helpers.assert_eq(world.screen, "cd\n")
				world.backspace()
				helpers.assert_eq(world.screen, "ab\n", "the expansion on Enter is still undone")
			end)
	end)

	helpers.it("keeps a dry run's matcher as a real run would", function()
		World.ready({ args = DRY, mappings = { mapping("btw", "by the way") } }, function(world)
			world.type("btw")
			helpers.assert_eq(world.engine:current_buffer(), "by the way")
		end)
	end)
end)

local TEMPLATE = mapping("sig", "{name}", { template = true })

local function template(outcome, body)
	local facts = { mappings = { TEMPLATE, mapping("ok", "okay"), WORD_START } }
	World.ready(facts, function(world)
		world.template_outcome = function(context) return outcome(world, context) end
		body(world)
	end)
end

helpers.describe("a template and a failed output, at their edges", function()
	helpers.it("holds the keys typed while it runs, and replays them", function()
		template(function(world)
			world.cb.onChar("o", 24)
			world.cb.onChar("k", 37)
			return { ok = true }
		end, function(world)
			world.type("sig")
			helpers.assert_eq(world.count("output.queued"), 2)
			helpers.assert_eq(world.injected[1].text, "okay")
			helpers.assert_eq(world.logged("error", "template expansion raised"), false)
			helpers.assert_eq(world.logged("error", "replaying a queued character"), false)
		end)
	end)

	helpers.it("lends the runner the palette and the caret, and hears a late landing", function()
		local context
		template(function(_, given) context = given; return { ok = true } end, function(world)
			package.loaded["hotstrings.ui.hotstring_palette"] = "palette"
			package.loaded["core.ui.ui.tooltip.placement"] = { at_caret = function(size) return "at " .. size end }
			world.type("sig")
			helpers.assert_eq({ context.palette(), context.place("small") }, { "palette", "at small" })
			world.type("zz")
			local moves = remember(world)
			context.landed()
			helpers.assert_eq(world.engine:current_buffer(), "")
			helpers.assert_eq(moves[#moves], { "", "unsure" })
			world.type("ab")
			helpers.assert_eq(#world.injected, 0, "the line is unknown: no word starts")
		end)
	end)

	for name, outcome in pairs({ template = function() return { ok = false } end }) do
		helpers.it("leaves an unknown line after a failed " .. name, function()
			template(outcome, function(world)
				local moves = remember(world)
				world.type("sig")
				helpers.assert_eq(moves[#moves], { "", "unsure" })
				world.type("ab")
				helpers.assert_eq(#world.injected, 0)
			end)
		end)
	end

	helpers.it("leaves an unknown line after a failed output", function()
		World.ready({ mappings = { mapping("btw", "x"), WORD_START }, injection_result = { ok = false } },
			function(world)
				local moves = remember(world)
				world.type("btw")
				helpers.assert_eq(moves[#moves], { "", "unsure" })
				world.injection_result = nil
				world.type("ab")
				helpers.assert_eq(#world.injected, 1, "no word starts on an unknown line")
			end)
	end)
end)

helpers.describe("a template and a failed output, at their edges (2)", function()
	helpers.it("says when a replayed key fails", function()
		World.ready({ mappings = { mapping("btw", "x") }, during_injection = { "q" } }, function(world)
			local metrics = package.loaded["metrics.engine.keystats"]
			metrics.on_keydown = function(ch) if ch == "q" then error("metrics broke") end end
			world.type("btw")
			helpers.assert_true(world.logged("error", "Error replaying a queued character"))
		end)
		World.ready({ mappings = { mapping("btw", "x") }, during_injection = { "q" } }, function(world)
			world.type("btw")
			helpers.assert_eq(world.logged("error", "Error replaying a queued character"), false)
		end)
	end)

	helpers.it("keeps no undo of an entry that runs an action", function()
		local action = mapping("sel", "", { action = "select_all" })
		World.ready({ mappings = { action }, prepare = function(world)
			package.loaded["hotstrings.engine.expander.action_runner"] = { run = function() world.ran = true end }
		end }, function(world)
			world.type("sel")
			helpers.assert_eq(world.ran, true)
			local injected = #world.injected
			world.backspace()
			helpers.assert_eq(#world.injected, injected)
		end)
	end)

	helpers.it("forgets the last word when a dynamic rule reports no text", function()
		with({ "dynamic" }, { dynamic_fire = function() return true end }, function(world)
			local moves = remember(world)
			world.type("x")
			helpers.assert_eq(moves[#moves], { "", "unsure" })
		end)
	end)

	helpers.it("names a refused dynamic rule by its section", function()
		with({ "dynamic" }, { delays = { g = { delay = 1 } }, dynamic_fire = function(_, _, within)
			within("g", "s", 2)
			return false
		end }, function(world)
			world.type("a")
			world.key("b", 30, 3000)
			helpers.assert_true(world.logged("debug", "trigger of 9 byte(s) waited 3.00s"))
		end)
	end)
end)

local AFTER = { mapping("ab", "cd"), mapping("cd", "one", { auto_expand = false }),
	mapping("d", "two", { auto_expand = false }) }

helpers.it("offers none of the expanded text's own entries", function()
	with({ "preview" }, { mappings = AFTER }, function(world)
		world.forget()
		world.type("ab")
		local request = last(world, "preview.request")
		helpers.assert_eq(request and #request[1] or 0, 0)
		helpers.assert_eq(world.logged("error", "Preview failed"), false)
	end)
end)

helpers.describe("the preview rows, at their edges", function()
	helpers.it("calls a longer offer without the magic key an autocorrection", function()
		local rows = { mapping("ab", "cd"), mapping("xab", "longer", { auto_expand = false }) }
		with({ "preview" }, { mappings = rows }, function(world)
			world.type("xab")
			local request = last(world, "preview.request")
			helpers.assert_eq({ request[1][1].replacement, request[2] }, { "longer", "autocorrect" })
		end)
	end)

	helpers.it("puts the dynamic rows first, in their own order", function()
		with({ "preview", "dynamic" }, { mappings = { mapping("ab", "long", { auto_expand = false }) },
			dynamic_rows = { { trigger = "one" }, { trigger = "two" } } }, function(world)
			world.type("ab")
			local rows = last(world, "preview.request")[1]
			helpers.assert_eq({ rows[1].trigger, rows[2].trigger, rows[3].trigger }, { "one", "two", "ab" })
		end)
	end)

	helpers.it("counts each distinct top row once, whatever names it", function()
		with({ "preview" }, { mappings = { mapping("ab", "long", { auto_expand = false }) } }, function(world)
			world.type("ab")
			local drawn = last(world, "preview.request")[3]
			for _, rows in ipairs({ { { trigger = "t", key = "1" } }, { { trigger = "t", key = "2" }, { trigger = "u" } },
				{ { key = "k" } }, { { key = "k" } }, { { key = "m" } }, { { label = "l" } }, { { label = "l" } },
				{ { label = "n" } }, { "s" }, { "s" }, { "w" } }) do
				drawn(rows)
			end
			helpers.assert_eq(world.count("keys.record_suggestion"), 7)
		end)
	end)

	helpers.it("counts the same offer again after a pause", function()
		with({ "preview" }, { mappings = { mapping("ab", "long", { auto_expand = false }) } }, function(world)
			world.type("ab")
			last(world, "preview.request")[3]({ { trigger = "ab" } })
			world.key("a", 30, 3600000)
			world.type("b")
			last(world, "preview.request")[3]({ { trigger = "ab" } })
			helpers.assert_eq(world.count("keys.record_suggestion"), 2)
		end)
	end)

	helpers.it("says nothing failed when there is no preview or the AI took the key", function()
		with({ "prediction" }, { mappings = AFTER }, function(world)
			world.type("ab")
			helpers.assert_eq(world.logged("error", "Preview failed"), false)
			helpers.assert_eq(world.count("typed_input_withheld.record"), 0)
		end)
	end)
end)

local function programmable(facts, body)
	facts.prepare = Optional.with({ "dynamic" }, function(world)
		package.loaded["hotstrings.engine.user_hotstring_runtime"] = { new = function(options)
			world.native_options = options
			return { observe_input = function() world.observed = (world.observed or 0) + 1 end }
		end }
	end)
	World.ready(facts, body)
end

helpers.describe("the programmable hotstrings beside the keys", function()
	helpers.it("hear of every character, press, control key and pause", function()
		programmable({}, function(world)
			for _, deliver in ipairs({ function() world.cb.onChar("a", 30) end,
				function() world.cb.onPhysical(30, "a", "a", 1) end, function() world.cb.onKey("left") end,
				function() world.script.toggle_pause() end }) do
				local before = world.observed or 0
				deliver()
				helpers.assert_eq(world.observed, before + 1)
			end
		end)
	end)

	helpers.it("type through the daemon's own owners and replay what was queued", function()
		programmable({}, function(world)
			local options = world.native_options
			helpers.assert_true(options.engine == world.engine)
			helpers.assert_eq(options.paused(), false)
			helpers.assert_eq(options.replay_input({ { char = "a", scancode = 30 }, "b" }), true)
			helpers.assert_eq(world.engine:current_buffer(), "ab")
			local metrics = package.loaded["metrics.engine.keystats"]
			metrics.on_keydown = function() error("metrics broke") end
			helpers.assert_eq(options.replay_input({ "c" }), false)
			helpers.assert_true(world.logged("error", "queued input replay failed"))
		end)
	end)

	for name, spoil in pairs({ generation = "start_user_code", interval = "set_user_code_time_activation" }) do
		helpers.it("refuse a start whose " .. name .. " did not commit", function()
			World.run({ prepare = Optional.with({ "dynamic" }, function()
				package.loaded["hotstrings.engine.dynamic.manager"][spoil] = function() return false end
			end) }, function(world)
				helpers.assert_eq(world.exit, 1)
				helpers.assert_eq(world.count("hook.start"), 0)
			end)
		end)
	end

	helpers.it("stay closed, loudly, when the source is refused", function()
		World.ready({ prepare = Optional.with({ "dynamic" }, function()
			package.loaded["hotstrings.engine.dynamic.manager"].set_user_code_enabled = function() return false end
		end) }, function(world)
			helpers.assert_true(world.logged("error", "Programmable hotstrings remain closed"))
		end)
	end)

	helpers.it("are stopped before the daemon exits", function()
		World.run({ prepare = Optional.with({ "dynamic" }, function()
			package.loaded["hotstrings.engine.dynamic.manager"].stop_user_code = function() return false end
		end) }, function(world)
			local resumed = coroutine.resume(world.thread)
			helpers.assert_eq(resumed, false, "user code still running is a failed exit")
		end)
	end)
end)

helpers.describe("an accepted suggestion's retained field", function()
	helpers.it("is current only while both the offer and the field are", function()
		local authorized = true
		with({ "prediction" }, { prepare = nil }, function(world)
			local port = world.called("prediction.init")[1][1]
			port.apply_prediction({ deletes = 0, to_type = "x" }, { focus = "f" }, function() return authorized end)
			local publication = world.injected[1].destination
			for _, case in ipairs({ { true, true, true, true, true }, { true, false, true, false, true },
				{ true, true, false, true, false }, { false, true, true, false, false } }) do
				authorized, world.owner_current, world.owner_cached = case[1], case[2], case[3]
				helpers.assert_eq({ publication.current() and true or false, publication.cached() and true or false },
					{ case[4], case[5] })
			end
		end)
	end)
end)

helpers.describe("the abbreviation box of the hotstring editor", function()
	helpers.it("shows exactly what is typed, then the hotstring fires again elsewhere", function()
		local gate
		local function kept()
			local new = require("platform.input.capture_gate").new
			package.loaded["platform.input.capture_gate"] = { new = function(options)
				gate = new(options); return gate
			end }
		end
		World.ready({ mappings = { mapping("pex" .. STAR, "par exemple") }, prepare = kept }, function(world)
			gate.acquire("hotstring_editor", 1)
			world.type("pex" .. STAR)
			helpers.assert_eq(world.screen, "pex" .. STAR)
			helpers.assert_eq(world.injected, {})
			gate.release("hotstring_editor", 1)
			world.screen = ""
			world.type("pex" .. STAR)
			helpers.assert_eq(world.screen, "par exemple")
		end)
	end)
end)
