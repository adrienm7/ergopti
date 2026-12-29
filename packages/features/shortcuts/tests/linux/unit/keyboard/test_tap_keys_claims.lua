--- tests/unit/shortcuts/keyboard/test_tap_keys_claims.lua

--- ==============================================================================
--- MODULE: Number-Row Tap Keys, Claims And Labels (Linux)
--- DESCRIPTION:
--- The keys a tap owner reports as taken, so no other owner claims them, how
--- long that report stays true, and the name of a key in the menu.
--- ==============================================================================

local helpers = require("tests.helpers")
local claim_swaps = require("tests.support.shortcuts.claim_swaps_fixture")
local Fixture = require("tests.support.shortcuts.tap_keys_fixture")
local Sandbox = require("tests.lua.settings.unused_keys_contract").sandbox
local Writer = require("core.text.engine.toml_codec.writer")


local CLAIM_LEFT = { kind = "chord", binding = "tap_key__number_row_left", code = 41, mods = {} }
local with_keys = Fixture.with_keys
local CAPTURE_LEFT = Fixture.CAPTURE_LEFT

--- A wired module over the given file.
local function with_wired(content, body)
	with_keys(content, function(TapKeys, seen)
		TapKeys.init(seen.ports)
		body(TapKeys, seen)
	end)
end

helpers.describe("tap keys: claimed keys", function()
	helpers.it("tap-claims: only an assigned key that may act now is claimed", function()
		with_wired(CAPTURE_LEFT, function(TapKeys, seen)
			local frame = TapKeys.capture_collision_inventory()
			helpers.assert_eq(frame.claims, { CLAIM_LEFT })
			helpers.assert_eq(frame.path, seen.path)
			helpers.assert_eq(frame.content, CAPTURE_LEFT)
			helpers.assert_eq(frame.status, "ok")
			helpers.assert_eq(frame.current(), true)
			helpers.assert_eq(frame.sealed(), true)
			seen.blocked.screen_capture = true
			helpers.assert_eq(TapKeys.capture_collision_inventory().claims, {}, "a blocked action claims nothing")
			seen.blocked, seen.active = {}, false
			helpers.assert_eq(TapKeys.capture_collision_inventory().claims, {}, "a paused driver claims nothing")
		end)
		with_wired(nil, function(TapKeys)
			local frame = TapKeys.capture_collision_inventory()
			helpers.assert_eq(frame.claims, {}, "unassigned keys stay native")
			helpers.assert_eq(frame.status, "absent")
			helpers.assert_eq(frame.current(), true)
		end)
	end)

	helpers.it("tap-claims: no frame from an unreadable, stale or owned configuration", function()
		with_wired(CAPTURE_LEFT, function(TapKeys, seen)
			TapKeys.get_action("number_row_left")
			local read = Writer.read_classified
			Writer.read_classified = function() return nil, "error", "EACCES" end
			helpers.assert_eq(TapKeys.capture_collision_inventory(), nil, "unreadable")
			Writer.read_classified = read
			Sandbox.write_bytes(seen.path, '[shortcuts.tap_keys]\nnumber_row_left = "send_text"\n')
			helpers.assert_eq(TapKeys.capture_collision_inventory(), nil, "the file and the dispatch disagree")
			Sandbox.write_bytes(seen.path, CAPTURE_LEFT)
			local owner = {}
			TapKeys.acquire_configuration(owner)
			helpers.assert_eq(TapKeys.capture_collision_inventory(), nil, "owned")
		end)
	end)
end)

helpers.describe("tap keys: how long a claim lasts", function()
	helpers.it("tap-claims: a frame expires with anything it was read from", function()
		local changes = {
			["file content"] = function(_, seen) Sandbox.write_bytes(seen.path, CAPTURE_LEFT .. "\n") end,
			["configuration route"] = function(_, seen) seen.route = seen.path .. ".other" end,
			["activity"] = function(_, seen) seen.active = false end,
			["admission of one action"] = function(_, seen) seen.blocked.screen_capture = true end,
			["a new assignment"] = function(TapKeys) TapKeys.set_action("number_row_left", "send_text") end,
			["a new owner"] = function(TapKeys) TapKeys.acquire_configuration({}) end,
			["rewiring"] = function(TapKeys, seen)
				TapKeys.init({ is_active = function() return true end, defer = seen.ports.defer })
			end,
			["another key list"] = function(TapKeys) TapKeys._reset() end,
			["a rewritten key"] = function(TapKeys) TapKeys.keys()[1].linux = 2 end,
			["a renamed key"] = function(TapKeys) TapKeys.keys()[1].id = "other" end,
			["a replaced key row"] = function(TapKeys)
				TapKeys.keys()[1] = { id = "number_row_left", linux = 41 }
			end,
			["a longer key list"] = function(TapKeys)
				local keys = TapKeys.keys()
				keys[#keys + 1] = { id = "extra", linux = 2 }
			end,
		}
		for name, change in pairs(claim_swaps("shortcuts.engine.tap_keys")) do changes[name] = change end
		for name, change in pairs(changes) do
			with_wired(CAPTURE_LEFT, function(TapKeys, seen)
				local frame = TapKeys.capture_collision_inventory()
				helpers.assert_eq(frame.current(), true, name)
				change(TapKeys, seen)
				helpers.assert_eq(frame.current(), false, name)
			end)
		end
	end)

	helpers.it("tap-claims: a change during the capture's own reads yields no frame", function()
		for _, at in ipairs({ 2, 3 }) do
			with_wired(CAPTURE_LEFT, function(TapKeys, seen)
				TapKeys.get_action("number_row_left")
				local read, count = Writer.read_classified, 0
				Writer.read_classified = function(path, ...)
					if path == seen.path then
						count = count + 1
						if count == at then Sandbox.write_bytes(seen.path, CAPTURE_LEFT .. "\n") end
					end
					return read(path, ...)
				end
				helpers.assert_eq(TapKeys.capture_collision_inventory(), nil, "read " .. at)
			end)
		end
	end)
end)

helpers.describe("tap keys: claims cost and admission", function()
	--- Counts the reads of the configuration while body runs.
	local function reads_of(seen, body)
		local read, count = Writer.read_classified, 0
		Writer.read_classified = function(path, ...)
			if path == seen.path then count = count + 1 end
			return read(path, ...)
		end
		local result = body()
		Writer.read_classified = read
		return count, result
	end

	helpers.it("tap-claims: the driver going idle alone expires a frame", function()
		with_wired(CAPTURE_LEFT, function(TapKeys, seen)
			local frame = TapKeys.capture_collision_inventory()
			seen.idle = true
			helpers.assert_eq(frame.current(), false)
		end)
	end)

	helpers.it("tap-claims: an owned configuration and an expired frame read nothing", function()
		with_wired(CAPTURE_LEFT, function(TapKeys, seen)
			TapKeys.get_action("number_row_left")
			local frame = TapKeys.capture_collision_inventory()
			local changes = {
				function() seen.route = seen.path .. ".moved" return function() seen.route = seen.path end end,
				function() seen.blocked.screen_capture = true return function() seen.blocked = {} end end,
				function() TapKeys.acquire_configuration({}) return function() end end,
			}
			for index, change in ipairs(changes) do
				local undo = change()
				-- current() captured its own reader: a swapped one expires it, so count through the frame's.
				helpers.assert_eq(frame.current(), false, index)
				undo()
			end
			local count, answered = reads_of(seen, function() return TapKeys.capture_collision_inventory() end)
			helpers.assert_eq(answered, nil)
			helpers.assert_eq(count, 0, "an owned configuration is not read")
		end)
	end)

	helpers.it("tap-claims: no frame from an unreadable file, even with no key assigned", function()
		with_wired(nil, function(TapKeys)
			TapKeys.get_action("number_row_left")
			local read = Writer.read_classified
			Writer.read_classified = function() return nil, "error", "EACCES" end
			local frame = TapKeys.capture_collision_inventory()
			Writer.read_classified = read
			helpers.assert_eq(frame, nil)
		end)
	end)

	helpers.it("tap-claims: a shorter key list expires a frame", function()
		with_wired(CAPTURE_LEFT, function(TapKeys)
			local frame = TapKeys.capture_collision_inventory()
			local keys = TapKeys.keys()
			keys[#keys] = nil
			helpers.assert_eq(frame.current(), false)
		end)
	end)
end)

helpers.describe("tap keys: menu names", function()
	local i18n = { get = function(key)
		if key == "menu.shortcuts.tap_keys.dead_key" then return "Dead {1} key" end
		return "<" .. key .. ">"
	end }
	local function layout(symbol)
		return { base_symbol = function(code) return code == 41 and symbol or nil end }
	end

	helpers.it("tap-claims: the typed symbol names the key, a dead one inside the hint", function()
		with_keys(nil, function(TapKeys)
			helpers.assert_eq(TapKeys.display_name("number_row_left", layout({ text = "²" }), i18n), "²")
			helpers.assert_eq(TapKeys.display_name("number_row_left", layout({ text = "^", dead = true }), i18n),
				"Dead ^ key")
			local plain = { get = function() return "no placeholder" end }
			helpers.assert_eq(TapKeys.display_name("number_row_left", layout({ text = "^", dead = true }), plain), "^")
		end)
	end)

	helpers.it("tap-claims: without a symbol the position names the key", function()
		with_keys(nil, function(TapKeys)
			local position = "<menu.shortcuts.tap_keys.number_row_left>"
			for name, given in pairs({ none = layout(nil), empty = layout({ text = "" }), untyped = layout({ text = 3 }),
				["no reader"] = {}, ["not a symbol"] = layout("x") }) do
				helpers.assert_eq(TapKeys.display_name("number_row_left", given, i18n), position, name)
			end
			helpers.assert_eq(TapKeys.display_name("number_row_left", nil, i18n), position, "no layout")
			helpers.assert_eq(TapKeys.display_name("number_row_top", layout({ text = "²" }), i18n),
				"<menu.shortcuts.tap_keys.number_row_top>", "no such key")
		end)
	end)
end)
