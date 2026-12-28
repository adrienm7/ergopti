--- tests/unit/hotstrings/engine/dynamic/test_dynamic_magic_key_space.lua

--- ==============================================================================
--- MODULE: The Space After A Date Or An @-Tag (macOS)
--- DESCRIPTION:
--- What the date rules and the personal @-tags hand to the keymap when a space
--- follows a magic-key expansion (hotstrings.magic_key_space_enabled): the text
--- with its space after a date and after one field, never after several, which are
--- typed in several places.
--- ==============================================================================

local helpers = require("tests.helpers")

local MAGIC = utf8.char(0x2605)
local MODULES = { "hotstrings.engine.dynamic.core", "hotstrings.engine.dynamic.rules_engine",
	"hotstrings.engine.dynamic.personal_info" }

local function key_event(char)
	return {
		getFlags = function() return { cmd = false, ctrl = false, alt = false, shift = false } end,
		getCharacters = function() return char end,
		getKeyCode = function() return 0 end,
	}
end

--- A keymap that records what it is asked to inject.
--- @param space string What the rule answers: a space, or nothing.
local function keymap(space)
	local world = { noted = 0 }
	world.port = {
		is_group_enabled = function() return true end,
		is_section_enabled = function() return true end,
		register_lua_group = function() end,
		set_post_load_hook = function() end,
		register_interceptor = function(fn) world.interceptor = fn end,
		register_preview_provider = function() end,
		registry_transaction = function(_, mutation) return mutation() == true end,
		invalidate_hotstring_preview = function() return true end,
		owns_visible_magic_action = function() return false end,
		dynamic_rule_within_delay = function() return true end,
		classify_trigger = function() return false, false, false end,
		magic_key_space_after = function(text)
			world.asked = text
			return space
		end,
		note_magic_key_space = function() world.noted = world.noted + 1 end,
		inject_dynamic = function(deletes, text, emit)
			world.injected = { deletes = deletes, text = text }
			local _, echo = emit()
			world.injected.typed = echo
			return true
		end,
	}
	return world
end

--- Runs a case and forgets the modules it loaded.
local function run(module, space, body)
	for _, name in ipairs(MODULES) do package.loaded[name] = nil end
	local engine = helpers.load_with_stubs(module)
	local world = keymap(space)
	local ok, err = xpcall(body, debug.traceback, engine, world)
	pcall(engine.stop)
	for _, name in ipairs(MODULES) do package.loaded[name] = nil end
	if not ok then error(err, 0) end
end

--- Types a text key by key into the interceptor.
local function type_text(world, text)
	local buffer = ""
	for char in text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
		world.interceptor(key_event(char), buffer, { chars = char, keyCode = 0, elapsed = 0,
			flags = { cmd = false, ctrl = false, alt = false }, start_is_word_boundary = true })
		buffer = buffer .. char
	end
end

helpers.describe("the space after a dynamic hotstring (macOS)", function()
	for _, case in ipairs({ { " ", "2026-12-27 ", 1 }, { "", "2026-12-27", 0 } }) do
		helpers.it("ends a date with « " .. case[1] .. " »", function()
			run("hotstrings.engine.dynamic.rules_engine", case[1], function(engine, world)
				helpers.assert_true(engine.start(world.port))
				helpers.assert_true(engine.add_rule("qzd", "date", function() return "2026-12-27" end))
				type_text(world, "qzd" .. MAGIC)
				helpers.assert_eq(world.asked, "2026-12-27", "the rule reads the text without the space")
				helpers.assert_eq(world.injected.text, case[2])
				helpers.assert_eq(world.injected.typed, case[2])
				helpers.assert_eq(world.noted, case[3])
			end)
		end)
	end

	--- What a tag types from a personal file of two fields.
	local function tag(letters)
		local typed
		run("hotstrings.engine.dynamic.personal_info", " ", function(engine, world)
			local path = os.tmpname()
			local file = assert(io.open(path, "w"))
			file:write('[info]\nfirst_name = "Ada"\nlast_name = "Byron"\n[letters]\np = "first_name"\nn = "last_name"\n')
			file:close()
			engine.start("", world.port, path, function(_, publish) return publish() end)
			engine.enable()
			os.remove(path)
			type_text(world, "@" .. letters .. MAGIC)
			typed = { world.injected.text, world.injected.typed, world.noted }
		end)
		return typed
	end

	helpers.it("ends one personal field, never several", function()
		helpers.assert_eq(tag("p"), { "Ada ", "Ada ", 1 })
		helpers.assert_eq(tag("np"), { "ByronAda", "Byron\tAda", 0 })
	end)
end)
