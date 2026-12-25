--- tests/unit/ai/engine/prediction/engine_output/test_engine_b_tooltip_keys.lua

--- ==============================================================================
--- MODULE: Engine Offers, The Tooltip's Keys
--- DESCRIPTION:
--- Which keys the offer on screen owns, and the inventory of the keys it may
--- claim.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.output.offers_world")
local Core = require("tests.support.ai.engine.output.engine_core")
local EvdevCodes = require("platform.input.evdev_codes")
local ENGINE = "ai.engine.prediction.engine"
local with_engine, WORDS, accept, NAVIGATION = World.with_engine, World.WORDS, World.accept, World.NAVIGATION
local settled_owner = Core.settled_owner

helpers.describe("engine offers: selecting and reading the offer", function()
	helpers.it("selects only an offered candidate, through the tooltip when it can", function()
		with_engine(nil, function(world)
			local selected = {}
			world.overlay.select = function(index) selected[#selected + 1] = index; return world.select_result end
			helpers.assert_eq(world.engine.select(1), false)
			world.offer(2)
			world.select_result = true
			helpers.assert_eq(world.engine.select("2"), true)
			helpers.assert_eq(selected[1], 2)
			world.select_result = false
			helpers.assert_eq(world.engine.select(1), false)
			helpers.assert_eq(world.engine.select(3), false)
			helpers.assert_eq(#selected, 2)
			world.overlay.select = nil
			helpers.assert_eq(world.engine.select(1), true)
		end)
		with_engine({ init = { overlay = false } }, function(world)
			world.offer(1)
			helpers.assert_eq(world.engine.select(1), true)
			helpers.assert_eq(world.engine.select(2), false)
		end)
	end)

	helpers.it("hands out a copy of the suggestions", function()
		with_engine(nil, function(world)
			helpers.assert_eq(world.engine.has_suggestions(), false)
			world.offer(2)
			helpers.assert_eq(world.engine.has_suggestions(), true)
			world.engine.get_suggestions()[1] = nil
			helpers.assert_eq(world.offered(), WORDS[1] .. "|" .. WORDS[2])
		end)
	end)
end)

helpers.describe("engine offers: the keys of the tooltip", function()
	helpers.it("arrows with the navigation chord move among several predictions", function()
		with_engine(nil, function(world)
			world.offer(2)
			for code, delta in pairs({ [EvdevCodes.KEY_UP] = -1, [EvdevCodes.KEY_LEFT] = -1,
				[EvdevCodes.KEY_DOWN] = 1, [EvdevCodes.KEY_RIGHT] = 1 }) do
				helpers.assert_eq(world.engine.handle_shortcut({ code = code, mods = { alt = true } }), true)
				helpers.assert_eq(world.moves[#world.moves], delta)
			end
			helpers.assert_eq(#world.moves, 4)
			helpers.assert_eq(world.engine.handle_shortcut({ code = EvdevCodes.KEY_UP, mods = { ctrl = true } }), false)
			world.overlay.move = nil
			helpers.assert_eq(world.engine.handle_shortcut({ code = EvdevCodes.KEY_UP, mods = { alt = true } }), false)
			helpers.assert_eq(world.engine.handle_shortcut({ code = EvdevCodes.KEY_TAB, mods = { shift = true },
				shift_side = "left" }), false)
			helpers.assert_eq(#world.moves, 4)
		end)
		with_engine(nil, function(world)
			world.offer(1)
			helpers.assert_eq(world.engine.handle_shortcut({ code = EvdevCodes.KEY_UP, mods = { alt = true } }), false)
			helpers.assert_eq(world.engine.handle_shortcut({ code = EvdevCodes.KEY_TAB, mods = { shift = true },
				shift_side = "left" }), false)
			helpers.assert_eq(#world.moves, 0)
		end)
		with_engine({ init = { overlay = false } }, function(world)
			world.offer(2)
			helpers.assert_eq(world.engine.handle_shortcut({ code = EvdevCodes.KEY_UP, mods = { alt = true } }), false)
			helpers.assert_eq(world.engine.handle_shortcut({ code = EvdevCodes.KEY_TAB, mods = { shift = true },
				shift_side = "left" }), false)
			helpers.assert_eq(world.engine.handle_shortcut({ code = 3, mods = { ctrl = true } }), true,
				"a digit needs no tooltip")
			helpers.assert_eq(world.applied[1].candidate.to_type, WORDS[2])
		end)
	end)

	helpers.it("Shift+Tab moves by the side of its Shift, without any other modifier", function()
		with_engine(nil, function(world)
			world.offer(2)
			local tab = EvdevCodes.KEY_TAB
			helpers.assert_eq(world.engine.handle_shortcut({ code = tab, mods = { shift = true, alt = false }, shift_side = "left" }), true)
			helpers.assert_eq(world.moves[1], -1)
			helpers.assert_eq(world.engine.handle_shortcut({ code = tab, mods = { shift = true }, shift_side = "right" }), true)
			helpers.assert_eq(world.moves[2], 1)
			for _, detail in ipairs({
				{ code = tab, mods = { shift = true, alt = true }, shift_side = "left" },
				{ code = tab, mods = { shift = true } }, { code = tab, mods = {}, shift_side = "left" },
				{ code = tab, shift_side = "left" }, { code = 99, mods = { shift = true }, shift_side = "left" },
			}) do
				helpers.assert_eq(world.engine.handle_shortcut(detail), false)
			end
			helpers.assert_eq(#world.moves, 2)
		end)
	end)

	helpers.it("a digit with the validation chord inserts its prediction", function()
		local cases = {
			{ { code = 2 }, 1 }, { { code = 4 }, 3 }, { { key = "2" }, 2 }, { { char = "3" }, 3 },
			{ { key = "KP1" }, 1 }, { { key = "kp_2" }, 2 }, { { key = "4" } }, { { code = 5 } },
			{ { key = "12" } }, { { key = "a" } }, { {} }, { { code = 2, mods = { alt = true } } }, { { key = "kp-1" } },
		}
		for index, case in ipairs(cases) do
			with_engine(nil, function(world)
				world.offer(3)
				case[1].mods = case[1].mods or { ctrl = true }
				helpers.assert_eq(world.engine.handle_shortcut(case[1]), case[2] ~= nil, "case " .. index)
				helpers.assert_eq(#world.applied, case[2] and 1 or 0, "case " .. index)
				if case[2] then helpers.assert_eq(world.applied[1].candidate.to_type, WORDS[case[2]]) end
			end)
		end
	end)
end)

helpers.describe("engine offers: the keys of the tooltip, part 2", function()
	helpers.it("the digit 0 is slot 10", function()
		for _, detail in ipairs({ { key = "0" }, { code = 11 } }) do
			with_engine(nil, function(world)
				world.offer(1)
				local list = {}
				for index = 1, 10 do list[index] = { to_type = "n" .. index, deletes = 0 } end
				-- Ten shown candidates: the overlay holds the engine's own list
				local shown = world.shown.candidates
				for index = 1, 10 do shown[index] = list[index] end
				detail.mods = { ctrl = true }
				helpers.assert_eq(world.engine.handle_shortcut(detail), true)
				helpers.assert_eq(world.applied[1].candidate.to_type, "n10")
			end)
		end
	end)

	helpers.it("a digit whose insertion fails is swallowed all the same", function()
		with_engine(nil, function(world)
			world.offer(1)
			world.on_apply = function() return false end
			helpers.assert_eq(world.engine.handle_shortcut({ code = 2, mods = { ctrl = true } }), true)
			helpers.assert_true(world.logged("warn: Prediction 1 could not be inserted"))
		end)
		with_engine(nil, function(world)
			world.offer(1)
			world.engine.handle_shortcut({ code = 2, mods = { ctrl = true } })
			helpers.assert_eq(world.logged("could not be inserted"), false)
		end)
	end)

	helpers.it("a loading rewrite leaves Tab to the application", function()
		with_engine(nil, function(world)
			world.engine.predict("Bonjour ", nil, { num_predictions = 1, live = true })
			helpers.assert_eq(world.shown.meta.loading, true)
			helpers.assert_eq(world.engine.handle_shortcut({ code = EvdevCodes.KEY_TAB, mods = {} }), false)
		end)
	end)

	helpers.it("nothing is claimed without an offer on screen or a key", function()
		with_engine(nil, function(world)
			local digit = { code = 2, mods = { ctrl = true } }
			helpers.assert_eq(world.engine.handle_shortcut(digit), false)
			world.offer(1)
			helpers.assert_eq(world.engine.handle_shortcut("x"), false)
			world.shown = nil
			helpers.assert_eq(world.engine.handle_shortcut(digit), false, "a hidden tooltip owns no key")
			world.overlay.is_showing = nil
			helpers.assert_eq(world.engine.handle_shortcut(digit), true, "a tooltip that cannot tell is on screen")
		end)
	end)

	helpers.it("a bare Tab takes live mode's rewrite, and only that", function()
		with_engine(nil, function(world)
			world.offer(2)
			helpers.assert_eq(world.engine.handle_shortcut({ code = EvdevCodes.KEY_TAB, mods = {} }), false,
				"an ordinary prediction leaves Tab to the application")
			world.engine.dismiss()
			world.active = 2
			world.offer(2, true)
			helpers.assert_eq(world.engine.handle_shortcut({ code = EvdevCodes.KEY_TAB, mods = { alt = true } }), false)
			helpers.assert_eq(world.engine.handle_shortcut({ code = EvdevCodes.KEY_TAB, mods = { alt = false } }), true)
			helpers.assert_eq(world.applied[1].candidate.to_type, WORDS[1], "the first rewrite")
			world.offer(1, true)
			world.on_apply = function() return false end
			helpers.assert_eq(world.engine.handle_shortcut({ code = EvdevCodes.KEY_TAB }), true)
			helpers.assert_true(world.logged("warn: The offer could not be accepted"))
		end)
		with_engine(nil, function(world)
			world.offer(1, true)
			world.engine.handle_shortcut({ code = EvdevCodes.KEY_TAB })
			helpers.assert_eq(world.logged("The offer could not be accepted"), false)
		end)
	end)
end)

--- One claim written as text.
--- @param claim table
--- @return string
local function claim_text(claim)
	local mods = {}
	for name, held in pairs(claim.mods) do mods[#mods + 1] = name .. "=" .. tostring(held) end
	table.sort(mods)
	return table.concat({ claim.kind, claim.binding, tostring(claim.code or claim.key), table.concat(mods, "+") }, " ")
end

--- The claims of an inventory as sorted text.
--- @param inventory table
--- @return string
local function claims_text(inventory)
	local lines = {}
	for index, claim in ipairs(inventory.claims) do lines[index] = claim_text(claim) end
	table.sort(lines)
	return table.concat(lines, "\n")
end

helpers.describe("engine offers: the inventory of the tooltip's keys", function()
	helpers.it("lists every configured chord, with its modifiers", function()
		with_engine(nil, function(world)
			world.chord = { validation = { "ctrl", "shift" }, navigation = { "cmd" } }
			local inventory = world.engine.capture_collision_inventory()
			local expected = {}
			for _, code in ipairs({ EvdevCodes.KEY_UP, EvdevCodes.KEY_DOWN, EvdevCodes.KEY_LEFT, EvdevCodes.KEY_RIGHT }) do
				expected[#expected + 1] = "chord prediction__navigation " .. code .. " super=true"
			end
			expected[#expected + 1] = "chord prediction__shift_tab 15 shift=true"
			expected[#expected + 1] = "chord prediction__live_agent_tab 15 "
			for slot = 1, 10 do
				expected[#expected + 1] = "chord prediction__digit_" .. slot .. " " .. (slot + 1) .. " ctrl=true+shift=true"
			end
			for digit = 0, 9 do
				for _, prefix in ipairs({ "", "kp", "kp_" }) do
					expected[#expected + 1] = "logical prediction__logical_digit_" .. digit .. " " .. prefix .. digit
						.. " ctrl=true+shift=true"
				end
			end
			table.sort(expected)
			helpers.assert_eq(claims_text(inventory), table.concat(expected, "\n"))
			helpers.assert_eq(inventory.path, "/config.toml")
			helpers.assert_eq(inventory.content, "text")
			helpers.assert_eq(inventory.status, "ok")
			helpers.assert_eq(inventory.current(), true)
			helpers.assert_eq(inventory.sealed(), true)
		end)
	end)

	helpers.it("a tooltip that cannot move claims no navigation key", function()
		for _, overlay in ipairs({ false, { show = function() return true end, hide = function() return true end } }) do
			with_engine({ init = { overlay = overlay } }, function(world)
				local text = claims_text(world.engine.capture_collision_inventory())
				helpers.assert_eq(text:find("navigation", 1, true), nil)
				helpers.assert_eq(text:find("shift_tab", 1, true), nil)
				helpers.assert_contains(text, "prediction__digit_1 2 ctrl=true")
				helpers.assert_contains(text, "prediction__live_agent_tab")
			end)
		end
	end)
end)

helpers.describe("engine offers: the inventory of the tooltip's keys, part 2", function()
	helpers.it("nothing can be captured from a disabled, reconfiguring or unreadable engine", function()
		with_engine({ enabled = false }, function(world)
			helpers.assert_nil(world.engine.capture_collision_inventory())
		end)
		with_engine(nil, function(world)
			world.engine.acquire_configuration(settled_owner())
			helpers.assert_nil(world.engine.capture_collision_inventory())
		end)
		local function frame(change)
			local result = { validation = {}, navigation = {}, enabled = true, current = function() return true end,
				sealed = function() return true end }
			change(result)
			return result
		end
		for index, broken in ipairs({
			false, "x", frame(function(result) result.current = nil end), frame(function(result) result.sealed = nil end),
			frame(function(result) result.current = function() return false end end),
			frame(function(result) result.enabled = false end),
			frame(function(result) result.sealed = function() return false end end),
			frame(function(result)
				local reads = 0
				result.current = function() reads = reads + 1; return reads < 2 end
			end),
			frame(function(result)
				local reads = 0
				result.current = function() reads = reads + 1; return reads < 3 end
			end),
		}) do
			with_engine(nil, function(world)
				world.frame = broken
				helpers.assert_nil(world.engine.capture_collision_inventory(), "case " .. index)
			end)
		end
		with_engine(nil, function(world)
			world.frame_fails = true
			helpers.assert_nil(world.engine.capture_collision_inventory())
		end)
		with_engine({ init = { overlay = setmetatable({ show = function() end, hide = function() return true end }, {}) } },
			function(world)
				helpers.assert_nil(world.engine.capture_collision_inventory(), "an overlay with hidden behaviour")
			end)
	end)

	helpers.it("a closed engine has an inventory without a claim", function()
		with_engine({ enabled = true }, function(world)
			world.engine.shutdown_runtime()
			local inventory = world.engine.capture_collision_inventory()
			helpers.assert_eq(#inventory.claims, 0)
			helpers.assert_eq(inventory.current(), true)
		end)
		with_engine({ enabled = false }, function(world)
			world.engine.shutdown_runtime()
			helpers.assert_eq(#world.engine.capture_collision_inventory().claims, 0)
		end)
	end)
end)

helpers.describe("engine offers: the inventory of the tooltip's keys, part 3", function()
	helpers.it("every later change of the engine, its tooltip, its keys or its settings makes it stale", function()
		local codes = package.loaded["platform.input.evdev_codes"]
		local changes = {
			reconfigured = function(world) world.engine.acquire_configuration(settled_owner()) end,
			closed = function(world) world.engine.shutdown_runtime() end,
			requested = function(world) world.engine.dismiss() end,
			revised = function(world) world.engine.cancel() end,
			stopped = function(world) world.engine.stop_runtime() end,
			disabled = function(world) world.engine.disable() end,
			reinitialised = function(world) world.engine.init(world.options) end,
			unloaded = function() package.loaded[ENGINE] = {} end,
			wrapped = function(world) setmetatable(world.engine, {}) end,
			init = function(world) world.engine.init = function() end end,
			keys = function(world) world.engine.handle_shortcut = function() end end,
			accept = function(world) world.engine.accept = function() end end,
			capture = function(world) world.engine.capture_collision_inventory = function() end end,
			settings = function() package.loaded[NAVIGATION] = {} end,
			reader = function() package.loaded[NAVIGATION].capture_collision_configuration = function() end end,
			sealed = function(world) world.nav_sealed = false end,
			overlay = function(world) setmetatable(world.overlay, {}) end,
			move = function(world) world.overlay.move = nil end,
			showing = function(world) world.overlay.is_showing = nil end,
			active = function(world) world.overlay.active_index = nil end,
			codes = function() package.loaded["platform.input.evdev_codes"] = {} end,
			tab = function() codes.KEY_TAB = 16 end,
			table = function() codes.DIGIT_ROW_SLOT = {} end,
			digits = function() setmetatable(codes.DIGIT_ROW_SLOT, {}) end,
			slot = function() codes.DIGIT_ROW_SLOT[2] = 3 end,
			extra = function() codes.DIGIT_ROW_SLOT[99] = 3 end,
			missing = function() codes.DIGIT_ROW_SLOT[2] = nil end,
		}
		local tab, row = codes.KEY_TAB, codes.DIGIT_ROW_SLOT
		local slots = {}
		for code, slot in pairs(row) do slots[code] = slot end
		for name, change in pairs(changes) do
			with_engine(nil, function(world)
				local inventory = world.engine.capture_collision_inventory()
				helpers.assert_eq(inventory.sealed(), true, name)
				local ok, err = pcall(change, world)
				local sealed, current = inventory.sealed(), inventory.current()
				package.loaded["platform.input.evdev_codes"] = codes
				codes.KEY_TAB, codes.DIGIT_ROW_SLOT = tab, row
				setmetatable(row, nil)
				row[99] = nil
				for code, slot in pairs(slots) do row[code] = slot end
				if not ok then error(err, 0) end
				helpers.assert_eq(sealed, false, name)
				helpers.assert_eq(current, false, name)
			end)
		end
		with_engine(nil, function(world)
			local inventory = world.engine.capture_collision_inventory()
			world.nav_current = false
			helpers.assert_eq(inventory.current(), false, "a rewritten configuration")
			helpers.assert_eq(inventory.sealed(), true)
		end)
	end)
end)
