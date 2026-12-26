--- tests/unit/core/lifecycle/daemon/test_daemon_loop_typing.lua

--- ==============================================================================
--- MODULE: What An Expansion Leaves Behind In The Running Daemon
--- DESCRIPTION:
--- An expansion on a terminal's Enter, what its log counts, what an undo gives
--- back and when there is none, and text typed over a selection.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.daemon_world")
local Optional = require("tests.support.core.daemon_optional")

local mapping = World.mapping

helpers.describe("an expansion fired by a terminal's Enter", function()
	helpers.it("keeps what was already on the line", function()
		World.ready({ mappings = { { trigger = "ya", replacement = "yes" } }, foreground = { appId = "kitty" },
			prepare = Optional.with({ "lifecycle" }) }, function(world)
			world.type("x ya\n")
			helpers.assert_eq(#world.injected, 1)
			helpers.assert_eq(world.engine:current_buffer(), "x yes\n")
		end)
	end)
end)

helpers.describe("the line a fired match logs", function()
	helpers.it("counts characters, not bytes", function()
		World.ready({ mappings = { mapping("éé", "à la carte") } }, function(world)
			world.type("éé")
			helpers.assert_true(world.logged("debug", "trigger 2 char(s), replacement 10 char(s), bc=2"))
		end)
	end)

	helpers.it("counts the bytes of a text that is not valid UTF-8", function()
		World.ready({ mappings = { mapping("ab", "x\255") } }, function(world)
			world.type("ab")
			helpers.assert_true(world.logged("debug", "trigger 2 char(s), replacement 2 char(s), bc=2"))
		end)
	end)
end)

helpers.describe("the line an undo gives back", function()
	helpers.it("holds the trigger alone when nothing preceded it", function()
		World.ready({ mappings = { mapping("btw", "by the way") } }, function(world)
			world.type("btw")
			world.backspace()
			helpers.assert_eq(world.screen, "btw")
			helpers.assert_eq(world.engine:current_buffer(), "btw")
		end)
	end)
end)

helpers.describe("a suggestion offered again after a pause", function()
	helpers.it("counts as a new one", function()
		World.ready({ mappings = { mapping("z", "zed", { auto_expand = false }) },
			prepare = Optional.with({ "preview" }) }, function(world)
			local function draw(gap)
				world.type("z", gap)
				local calls = world.called("preview.request")
				calls[#calls][3](calls[#calls][1])
			end
			draw()
			draw(600000)
			helpers.assert_eq(world.count("keys.record_suggestion"), 2)
		end)
	end)
end)

helpers.describe("an entry that runs an action", function()
	helpers.it("leaves no expansion for a Backspace to undo", function()
		local ran = {}
		World.ready({ mappings = { mapping("go", "gone", { action = "copy" }) }, prepare = function()
			package.loaded["hotstrings.engine.expander.action_runner"] = { run = function(result)
				ran[#ran + 1] = result.action
			end }
			package.loaded["hotstrings.engine.expander.commit_followup"] = nil
		end }, function(world)
			world.type("go")
			helpers.assert_eq(ran, { "copy" })
			world.backspace()
			helpers.assert_eq(#world.injected, 1, "nothing is typed back")
		end)
	end)
end)

--- Boots with a word typed, then has the wrap owner type over a selection.
--- @param answer table|nil What the output answers instead of typing.
--- @param body function Receives the world and the wrap owner's ports.
local function wrapping(answer, body)
	World.ready({ mappings = { mapping("btw", "by the way"), mapping("ab", "word", { is_word = true }) } },
		function(world)
			local injector = package.loaded["hotstrings.engine.injector"]
			local inject = injector.inject
			local function answering()
				injector.inject = function()
					if answer.raises then error(answer.raises, 0) end
					return answer.result
				end
			end
			local owner = { current = function() return true end, cached = function() return true end }
			body(world, function(before)
				if before then before() end
				if answer then answering() end
				local results = { pcall(world.wrap.type_text, "(x)", owner) }
				injector.inject = inject
				return unpack(results, 1, 3)
			end)
		end)
end

helpers.describe("text typed over a selection", function()
	helpers.it("forgets the word once it landed, even unannounced", function()
		wrapping({ result = { ok = true } }, function(world, wrap)
			world.type("zz")
			helpers.assert_eq({ wrap() }, { true, true, false })
			helpers.assert_eq(world.engine:current_buffer(), "")
			world.type("ab")
			helpers.assert_eq(#world.injected, 0, "the caret is at an unknown place: no word starts")
		end)
	end)

	helpers.it("leaves no expansion to undo", function()
		wrapping(nil, function(world, wrap)
			world.type("btw")
			wrap()
			world.forget()
			world.backspace()
			helpers.assert_eq(#world.injected, 0)
		end)
	end)

	helpers.it("answers a refusal for an output that gave no receipt", function()
		wrapping({}, function(_, wrap)
			helpers.assert_eq({ wrap() }, { true, false, false })
		end)
	end)

	helpers.it("raises the output's own error", function()
		wrapping({ raises = "device gone" }, function(_, wrap)
			local ok, reason = wrap()
			helpers.assert_eq({ ok, reason }, { false, "device gone" })
		end)
	end)
end)
