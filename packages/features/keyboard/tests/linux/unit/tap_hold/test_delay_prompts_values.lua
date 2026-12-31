--- tests/unit/keyboard/tap_hold/test_delay_prompts_values.lua

--- ==============================================================================
--- MODULE: Tap-Hold Delay Prompts (Linux), what a typed delay writes
--- DESCRIPTION:
--- A key's own delay, the global one and the one-shot delay: what the prompt
--- proposes, what reaches the writer in its unit, what a blank, canceled or
--- refused answer does, and that a retired edit writes nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keyboard.tap_hold_menu_fixture")
local T = Fixture.text

local SETTERS = { key = "set_threshold", global = "set_global_threshold", one_shot = "set_one_shot_timeout_ms" }

--- Runs body over prompts wired to a recording edit guard.
--- world: prompts, dialogs, lines, writes, outcomes, guard (live, absent, result).
local function with_prompts(body)
	local logger, lines = Fixture.logger()
	local world = { dialogs = Fixture.dialogs(), lines = lines, writes = {}, outcomes = {},
		live = true, result = true }
	Fixture.replacing({ ["core.logger.engine.shim"] = logger, ["menu.ui.builder.dialogs"] = world.dialogs }, function()
		local function edit_guard(name)
			if world.absent then return nil end
			return function() return world.live end, function(...)
				world.writes[#world.writes + 1] = { name, ... }
				if world.raises then error("disk full") end
				return world.result
			end
		end
		world.prompts = require("tap_hold.ui.delay_prompts").new(edit_guard,
			function(committed) world.outcomes[#world.outcomes + 1] = committed end)
		body(world)
	end)
end

--- Opens one of the three prompts.
local function open(world, which)
	if which == "key" then return world.prompts.key("tab", 250, 200) end
	if which == "global" then return world.prompts.global(250) end
	return world.prompts.one_shot(1500)
end

--- Answers the last prompt with `text`.
local function answer(world, text) return world.dialogs.prompts[#world.dialogs.prompts].answer(text) end

helpers.describe("tap_hold (linux): the delay prompts", function()
	helpers.it("proposes the value in force and names the delay it falls back to", function()
		with_prompts(function(world)
			helpers.assert_eq(open(world, "key"), true)
			helpers.assert_eq(open(world, "global"), true)
			helpers.assert_eq(open(world, "one_shot"), true)
			local asked = {}
			for _, prompt in ipairs(world.dialogs.prompts) do
				asked[#asked + 1] = { prompt.title, prompt.message, prompt.default }
			end
			local default_ms = math.floor(require("tap_hold.engine.loader").GLOBAL_DEFAULT_SECONDS * 1000 + 0.5)
			helpers.assert_eq(asked, {
				{ T("menu.tapholds.key_tap_delay_dialog_title"), T("menu.tapholds.key_tap_delay_dialog_prompt", 200), "250" },
				{ T("menu.tapholds.tap_hold_dialog_title"), T("menu.tapholds.tap_hold_dialog_prompt", default_ms), "250" },
				{ T("menu.tapholds.sticky_dialog_title"), T("menu.tapholds.sticky_dialog_prompt"), "1500" },
			})
		end)
	end)

	helpers.it("says when the prompt could not open", function()
		for which in pairs(SETTERS) do
			with_prompts(function(world)
				world.dialogs.opened = false
				helpers.assert_eq(open(world, which), false, which)
			end)
		end
	end)

	helpers.it("opens nothing when no edit may start, and refreshes as unchanged", function()
		for which in pairs(SETTERS) do
			with_prompts(function(world)
				world.absent = true
				helpers.assert_eq(open(world, which), false, which)
				helpers.assert_eq(#world.dialogs.prompts, 0, which)
				helpers.assert_eq(world.outcomes, { false }, which)
			end)
		end
	end)

	helpers.it("writes a key's delay and the global one in seconds, the one-shot's in milliseconds", function()
		with_prompts(function(world)
			open(world, "key")
			helpers.assert_eq(answer(world, "350"), true)
			open(world, "global")
			helpers.assert_eq(answer(world, "300"), true)
			open(world, "one_shot")
			helpers.assert_eq(answer(world, "900"), true)
			local written = {}
			for _, write in ipairs(world.writes) do
				written[#written + 1] = write[1] == "set_threshold" and { write[1], write[2], write[3] }
					or { write[1], write[2] }
				helpers.assert_eq(type(write[#write]), "function", "the writer gets the guard")
			end
			helpers.assert_eq(written, { { "set_threshold", "tab", 0.35 }, { "set_global_threshold", 0.3 },
				{ "set_one_shot_timeout_ms", 900 } })
			helpers.assert_eq(world.outcomes, { true, true, true })
			helpers.assert_eq(#world.dialogs.errors, 0)
		end)
	end)

	helpers.it("removes a key's delay, and resets the others, on a blank answer", function()
		with_prompts(function(world)
			open(world, "key")
			helpers.assert_eq(answer(world, "  "), true)
			helpers.assert_eq(world.writes[1][2], "tab")
			helpers.assert_nil(world.writes[1][3], "nil removes the key's own delay")
			open(world, "global")
			answer(world, "")
			helpers.assert_eq(world.writes[2][2], require("tap_hold.engine.loader").GLOBAL_DEFAULT_SECONDS)
			open(world, "one_shot")
			answer(world, "")
			helpers.assert_eq(world.writes[3][2], require("menu.engine.manifest_reader")
				.default_for(require("settings._generated.keys").KEY.TAP_HOLDS_STICKY_TIMEOUT_MS))
		end)
	end)
end)

helpers.describe("tap_hold (linux): the delay prompts that write nothing", function()
	helpers.it("writes nothing on a canceled prompt", function()
		for which in pairs(SETTERS) do
			with_prompts(function(world)
				open(world, which)
				helpers.assert_nil(answer(world, nil), which)
				helpers.assert_eq({ #world.writes, #world.outcomes, #world.dialogs.errors }, { 0, 0, 0 }, which)
			end)
		end
	end)

	helpers.it("refuses a value out of range, says why and logs it", function()
		for which in pairs(SETTERS) do
			with_prompts(function(world)
				open(world, which)
				helpers.assert_eq(answer(world, "-5"), false, which)
				helpers.assert_eq(#world.writes, 0, which)
				helpers.assert_eq(#world.outcomes, 0, which)
				helpers.assert_eq(#world.dialogs.errors, 1, which)
				helpers.assert_eq(world.dialogs.errors[1].title, T("dialog.value_check.title"))
				helpers.assert_true(#world.dialogs.errors[1].message > 0)
				local warned
				for _, line in ipairs(world.lines) do
					if line.level == "warn" then warned = line end
				end
				helpers.assert_eq(warned.tag, "tap_hold.ui.delay_prompts")
				helpers.assert_true(warned.text:find("'-5'", 1, true) ~= nil, warned.text)
			end)
		end
	end)

	helpers.it("writes nothing when the configuration moved while the prompt was open", function()
		for which in pairs(SETTERS) do
			with_prompts(function(world)
				open(world, which)
				world.live = false
				helpers.assert_eq(answer(world, "400"), false, which)
				helpers.assert_eq(#world.writes, 0, which)
				helpers.assert_eq(world.outcomes, { false }, which)
			end)
		end
	end)

	helpers.it("reports a refused or failed write as unchanged", function()
		for _, failing in ipairs({ { result = false }, { raises = true } }) do
			with_prompts(function(world)
				world.result, world.raises = failing.result, failing.raises
				open(world, "key")
				helpers.assert_eq(answer(world, "400"), false)
				helpers.assert_eq(world.outcomes, { false })
			end)
		end
	end)
end)
