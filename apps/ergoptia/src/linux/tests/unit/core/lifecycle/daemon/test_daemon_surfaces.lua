--- tests/unit/core/lifecycle/daemon/test_daemon_surfaces.lua

--- ==============================================================================
--- MODULE: What Each Keystroke Feeds Beside The Screen
--- DESCRIPTION:
--- The preview bubble, the AI, the dynamic rules, CapsWord and the metrics of
--- the running daemon, key by key.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.daemon_world")
local Optional = require("tests.support.core.daemon_optional")

local STAR = "★"
local DRY = { "--device", "/d", "--config", "/c", "--dry-run" }

local mapping = World.mapping

local function last(world, name)
	local calls = world.called(name)
	return calls[#calls]
end

local function with(names, facts, body)
	facts.prepare = Optional.with(names)
	World.ready(facts, body)
end

local LONG = { mapping("ab", "long one", { auto_expand = false }), mapping("zz" .. STAR, "magic one") }

helpers.describe("the preview bubble", function()
	helpers.it("offers what can still fire, and hides when nothing can", function()
		with({ "preview" }, { mappings = LONG }, function(world)
			world.type("ab")
			local request = last(world, "preview.request")
			helpers.assert_eq(request[1][1].trigger, "ab")
			helpers.assert_eq(request[2], "autocorrect")
			local hides = world.count("preview.hide")
			world.type("qq")
			helpers.assert_eq(world.count("preview.hide"), hides + 2)
		end)
	end)

	helpers.it("calls the offer a star one when the magic key validates it", function()
		local longer = { mapping("ab", "cd"), mapping("ab" .. STAR, "longer") }
		with({ "preview" }, { mappings = longer }, function(world)
			world.type("ab")
			local request = last(world, "preview.request")
			helpers.assert_eq(#request[1], 1, "only what can still take the text back")
			helpers.assert_eq({ request[1][1].replacement, request[2] }, { "longer", "star" })
		end)
		with({ "preview", "dynamic" }, { dynamic_rows = { { trigger = "@p" } } }, function(world)
			world.type(STAR)
			helpers.assert_eq(last(world, "preview.request")[2], "star", "the magic key was just typed")
		end)
	end)

	helpers.it("offers nothing where nothing may fire", function()
		with({ "preview" }, { mappings = LONG, hotstrings_on = false }, function(world)
			world.type("ab")
			helpers.assert_eq(world.count("preview.request"), 0)
			helpers.assert_true(world.count("preview.hide") > 0)
		end)
	end)

	helpers.it("after an expansion offers only what can still take its text back", function()
		with({ "preview" }, { mappings = { mapping("ab", "cd"), mapping("abz", "other") } }, function(world)
			world.type("ab")
			local request = last(world, "preview.request")
			for _, row in ipairs(request and request[1] or {}) do
				helpers.assert_true(row.trigger ~= "ab", "the fired trigger is offered no more")
			end
		end)
	end)

	helpers.it("counts a suggestion once, when it was drawn", function()
		with({ "preview" }, { mappings = LONG }, function(world)
			world.type("ab")
			local drawn = last(world, "preview.request")[3]
			helpers.assert_eq(world.count("keys.record_suggestion"), 0, "a row not drawn was never seen")
			drawn(last(world, "preview.request")[1])
			drawn(last(world, "preview.request")[1])
			helpers.assert_eq(world.count("keys.record_suggestion"), 1)
			local record = world.called("keys.record_suggestion")[1]
			helpers.assert_eq({ record[1], record[2] }, { "Unknown", "hotstring" })
			world.type("q")
			world.type(" ab")
			last(world, "preview.request")[3](last(world, "preview.request")[1])
			helpers.assert_eq(world.count("keys.record_suggestion"), 2, "a hidden offer counts again")
		end)
	end)

	helpers.it("counts no suggestion seen in a field nobody could read", function()
		with({ "preview" }, { mappings = LONG, mode = "window" }, function(world)
			world.type("ab")
			last(world, "preview.request")[3](last(world, "preview.request")[1])
			helpers.assert_eq(world.count("keys.record_suggestion"), 0)
		end)
	end)
end)

helpers.describe("the preview bubble (2)", function()
	helpers.it("puts the dynamic rule's row first, unless something just expanded", function()
		with({ "preview", "dynamic" }, { mappings = LONG, dynamic_rows = { { trigger = "@p" } } }, function(world)
			world.type("ab")
			helpers.assert_eq(last(world, "preview.request")[1][1].trigger, "@p")
		end)
		with({ "preview", "dynamic" }, { mappings = { mapping("ab", "cd") }, dynamic_rows = { { trigger = "@p" } } },
			function(world)
				world.type("a")
				local before = world.count("preview.request")
				world.type("b")
				helpers.assert_eq(world.count("preview.request"), before, "nothing is offered after the expansion")
			end)
		with({ "preview", "dynamic" }, { dynamic_rows = { { trigger = "@p" } }, hotstrings_on = false }, function(world)
			world.type("a")
			helpers.assert_eq(world.count("preview.request"), 0)
		end)
	end)

	helpers.it("keeps typing when the preview fails, and says so", function()
		with({ "preview" }, { mappings = LONG }, function(world)
			package.loaded["core.ui.ui.tooltip.preview"].request = function() error("renderer lost") end
			world.type("ab")
			helpers.assert_true(world.logged("error", "Preview failed"))
		end)
	end)
end)

helpers.describe("the AI reads what was typed", function()
	helpers.it("is given the key, its own context, the application and the proven field", function()
		with({ "prediction" }, {}, function(world)
			world.type("hi")
			local call = last(world, "prediction.on_char")
			helpers.assert_eq({ call[1], call[2], call[3].app_id, call[3].focus, call[3].hotstring_preview_visible },
				{ "i", "hi", "Unknown", "field", false })
		end)
		with({ "prediction", "preview" }, { offered = true }, function(world)
			world.type("h")
			helpers.assert_eq(last(world, "prediction.on_char")[3].hotstring_preview_visible, true)
		end)
	end)

	helpers.it("is given nothing from a field nobody could read", function()
		with({ "prediction" }, { mode = "window" }, function(world)
			world.type("hi")
			helpers.assert_eq(world.count("prediction.on_char"), 0)
		end)
	end)

	helpers.it("records why it refused a key, without stopping the typing", function()
		with({ "prediction" }, { prediction_error = "model gone", mappings = { mapping("btw", "by the way") } },
			function(world)
				world.type("btw")
				helpers.assert_eq(world.screen, "by the way")
				local record = last(world, "typed_input_withheld.record")
				helpers.assert_eq(record[1], "prediction_refused")
				helpers.assert_true(tostring(record[2]):find("model gone", 1, true) ~= nil)
			end)
	end)
end)

local function fire(event)
	return function() return true, event end
end

local EVENT = { trigger = "@i" .. STAR, replacement = "FR76", h_type = "dynamic", backspace_count = 2, is_private = true }

helpers.describe("the dynamic rules", function()
	helpers.it("are asked with the buffer, the key and the field", function()
		with({ "dynamic" }, {}, function(world)
			world.type("@p")
			local call = last(world, "dynamic.on_trigger")
			helpers.assert_eq({ call[1], call[2], call[3] }, { "@p", "p", true })
			helpers.assert_true(call[4] ~= nil)
		end)
	end)

	for name, facts in pairs({ ["in a dry run"] = { args = DRY }, ["in a disabled application"] = { hotstrings_on = false },
		["switched off"] = { dynamic_on = false }, ["when a hotstring fired"] = { mappings = { mapping("p", "q") } } }) do
		helpers.it("are not asked " .. name, function()
			with({ "dynamic" }, facts, function(world)
				world.type("p")
				helpers.assert_eq(world.count("dynamic.on_trigger"), 0)
			end)
		end)
	end

	helpers.it("record an expansion as private when it is, and keep it out of the AI", function()
		with({ "dynamic", "prediction" }, { dynamic_fire = fire(EVENT) }, function(world)
			world.type("@")
			local use = last(world, "keys.record_hotstring")
			helpers.assert_eq({ use[1], use[2], use[3], use[5], use[6], use[7] },
				{ "Unknown", "@i" .. STAR, "FR76", "dynamic", 2, true })
			helpers.assert_eq(world.engine:current_buffer(), "", "the buffer restarts after it")
			helpers.assert_eq(world.engine:ai_context():text():find("FR76", 1, true), nil)
		end)
	end)

	helpers.it("mirror a public expansion into the AI context", function()
		local public = { trigger = "td", replacement = "today", h_type = "dynamic", backspace_count = 1 }
		with({ "dynamic", "prediction" }, { dynamic_fire = fire(public) }, function(world)
			world.type("x")
			helpers.assert_eq(world.engine:ai_context():text(), "today")
		end)
	end)

	for name, event in pairs({ ["nothing"] = false, ["no text"] = { backspace_count = 1 },
		["no erase count"] = { replacement = "x" } }) do
		helpers.it("forget the AI context when they report " .. name, function()
			with({ "dynamic", "prediction" }, { dynamic_fire = fire(event or nil) }, function(world)
				world.type("x")
				helpers.assert_eq(world.engine:current_buffer(), "")
				helpers.assert_eq(world.engine:ai_context():text(), "")
			end)
		end)
	end

	helpers.it("leave the line to a user rule that is still running", function()
		with({ "dynamic" }, { dynamic_fire = fire({ pending_user = true, replacement = "x", backspace_count = 1 }) },
			function(world)
				world.type("x")
				helpers.assert_eq(world.engine:current_buffer(), "x")
				helpers.assert_eq(world.count("keys.record_hotstring"), 0)
			end)
	end)

	helpers.it("record nothing from a field nobody could read", function()
		with({ "dynamic" }, { mode = "window", dynamic_fire = fire(EVENT) }, function(world)
			world.type("x")
			helpers.assert_eq(world.count("keys.record_hotstring"), 0)
		end)
	end)
end)

helpers.describe("the dynamic rules (2)", function()
	helpers.it("are judged by the expansion delay over the keys they erase", function()
		local verdicts = {}
		local function judged(_, _, within)
			verdicts[#verdicts + 1] = within("g", "s", 2)
			verdicts[#verdicts + 1] = within("g", "s", 40)
			return false
		end
		with({ "dynamic" }, { delays = { g = { delay = 1 } }, dynamic_fire = judged }, function(world)
			world.type("a")
			world.key("b", 30, 500)
			verdicts = {}
			world.key("c", 30, 500)
			helpers.assert_eq(verdicts, { true, false }, "a tail longer than the buffer is refused")
			verdicts = {}
			world.key("d", 30, 3000)
			helpers.assert_eq(verdicts[1], false)
		end)
	end)
end)

helpers.describe("CapsWord and the last word typed", function()
	helpers.it("watches the character only while CapsWord runs", function()
		with({ "shortcuts" }, { caps_word = true }, function(world)
			world.type("a")
			helpers.assert_eq(world.called("shortcuts.caps_word_observe_text")[1][1], "a")
		end)
		for _, facts in ipairs({ { caps_word = false }, { caps_word = true, shortcuts_on = false } }) do
			with({ "shortcuts" }, facts, function(world)
				world.type("a")
				helpers.assert_eq(world.count("shortcuts.caps_word_observe_text"), 0)
			end)
		end
	end)

	helpers.it("suppresses metrics for a password application and keeps its word out of memory", function()
		World.ready({ unrecorded = { Unknown = true } }, function(world)
			world.forget()
			world.type("ab")
			helpers.assert_eq(world.count("keys.suppress"), 4, "on the press and on the character")
			helpers.assert_eq(world.count("keys.unsuppress"), 0)
		end)
		World.ready({}, function(world)
			world.forget()
			world.type("a")
			helpers.assert_eq(world.count("keys.suppress"), 0)
			helpers.assert_eq(world.count("keys.unsuppress"), 2)
		end)
	end)

	for name, facts in pairs({ ["a password application"] = { unrecorded = { Unknown = true } },
		["a field nobody could read"] = { mode = "window" }, ["an ordinary field"] = {} }) do
		helpers.it("remembers the last word only from an ordinary field: " .. name, function()
			World.ready(facts, function(world)
				local left = {}
				world.engine:attach_typed_word({ leave = function(_, text) left[#left + 1] = text end,
					find = function() return nil end, backspace = function() end })
				world.type("ab")
				world.engine:reset(false, nil, nil, "elsewhere")
				helpers.assert_eq(left[#left], name == "an ordinary field" and "ab" or "")
			end)
		end)
	end
end)
