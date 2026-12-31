--- tests/unit/hotstrings/engine/matcher/test_magic_key_space_steps.lua

--- ==============================================================================
--- MODULE: Magic Key Space, Step by Step (macOS)
--- DESCRIPTION:
--- Calls each step of the space after a magic-key expansion on its own, with the
--- shipped rule: the setting, the plan an expansion gets, the key that follows the
--- space and what it asks the expander's replacement, and the Backspace that
--- removes it. Typography, the front application and the logger are doubles, so
--- each case reads what the module decides and records.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "hotstrings.engine.matcher.magic_key_space"
local MAGIC = utf8.char(0x2605)
local NNBSP = utf8.char(0x202F)
local KEYCODE_RETURN = 36
local KEYCODE_A = 0

local DOUBLES = {
	"core.logger.engine.logger",
	"hotstrings.engine.dynamic.typography.layer",
	"platform.input.text_sender",
	"hotstrings.engine.expander.utils",
	"hotstrings.engine.dynamic.typography.typography_settings",
	"core.fs.adapters.file_system",
}

--- Loads the module over its doubles and runs a case.
--- @param options table { typography = function(chars, context) -> edit|nil, read = file_system.read }
--- @param body function(module, world)
local function with_module(options, body)
	local names = { MODULE }
	for _, name in ipairs(DOUBLES) do names[#names + 1] = name end
	helpers.with_fresh_modules(names, function()
		local world = { logs = {}, typography = {}, emitted = {} }
		local logger = helpers.make_logger_stub()
		for _, level in ipairs({ "debug", "error" }) do
			logger[level] = function(name, message, ...)
				world.logs[#world.logs + 1] = { level = level, name = name, text = string.format(message, ...) }
			end
		end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["hotstrings.engine.dynamic.typography.layer"] = {
			typed = function(chars, context)
				world.typography[#world.typography + 1] = {
					chars = chars, before = context.before(), before_is_empty = context.before_is_empty,
					start_known = context.start_known,
				}
				if options.typography then return options.typography(chars, context) end
				return nil
			end,
		}
		package.loaded["platform.input.text_sender"] = {
			focusedAppIdentity = function() return "com.example.notes", "Notes" end,
		}
		package.loaded["hotstrings.engine.expander.utils"] = {
			window_mode_admits = function() return false end,
			emit_text = function(text)
				world.emitted[#world.emitted + 1] = text
				return utf8.len(text), text, text, 0
			end,
		}
		package.loaded["hotstrings.engine.dynamic.typography.typography_settings"] = {
			current = function() return { language = "fr" } end,
		}
		local real_fs = require("core.fs.adapters.file_system")
		package.loaded["core.fs.adapters.file_system"] = nil
		package.loaded["core.fs.adapters.file_system"] = {
			read = function(path)
				world.reads = (world.reads or 0) + 1
				if options.read then return options.read(path) end
				return real_fs.read(path)
			end,
		}
		local module = require(MODULE)
		body(module, world)
	end)
end

--- The logs of one level, as "name text".
local function logged(world, level)
	local out = {}
	for _, entry in ipairs(world.logs) do
		if entry.level == level then out[#out + 1] = entry.name .. " " .. entry.text end
	end
	return out
end

--- A replacement double that runs the emit and the commit callbacks as the
--- expander does, and records what it was asked.
--- @param answer any What it returns, true for a replacement made.
local function replacement(answer)
	local calls = {}
	local function replace(deletes, emit, commit, ...)
		local call = { deletes = deletes, args = table.pack(...) }
		call.emitted = table.pack(emit())
		commit()
		calls[#calls + 1] = call
		return answer
	end
	return replace, calls
end

local function state_after_space(buffer, fields)
	local state = { magic_key_space_enabled = true, magic_key = MAGIC, buffer = buffer,
		start_is_word_boundary = true }
	for key, value in pairs(fields or {}) do state[key] = value end
	return state
end

helpers.describe("magic key space steps: the setting", function()
	helpers.it("refuses a value that is no boolean, keeps the state and logs the refusal", function()
		with_module({}, function(module, world)
			local keymap, state = {}, {}
			module.install(keymap, state)
			helpers.assert_eq(keymap.set_magic_key_space_enabled("yes"), false)
			helpers.assert_eq(state.magic_key_space_enabled, nil)
			helpers.assert_eq(keymap.is_magic_key_space_enabled(), false)
			helpers.assert_eq(table.concat(logged(world, "error"), "|"),
				"keymap.magic_key_space Magic key space refused: 'yes' is not a boolean.")
		end)
	end)

	helpers.it("stores a boolean and logs the new value", function()
		with_module({}, function(module, world)
			local keymap, state = {}, {}
			module.install(keymap, state)
			helpers.assert_eq(keymap.set_magic_key_space_enabled(true), true)
			helpers.assert_eq(state.magic_key_space_enabled, true)
			helpers.assert_eq(table.concat(logged(world, "debug"), "|"),
				"keymap.magic_key_space Space after a magic-key expansion: true.")
		end)
	end)

	helpers.it("answers the space a dynamic text gets through the keymap", function()
		with_module({}, function(module)
			local keymap, state = {}, { magic_key_space_enabled = true }
			module.install(keymap, state)
			helpers.assert_eq(keymap.magic_key_space_after("Facebook"), " ")
			helpers.assert_eq(keymap.magic_key_space_after("("), "")
		end)
	end)

	helpers.it("records through the keymap that the driver's space is before the caret", function()
		with_module({}, function(module)
			local keymap, state = {}, {}
			module.install(keymap, state)
			keymap.note_magic_key_space()
			helpers.assert_eq(state.undoable, { space_only = true, magic_key_space = true })
		end)
	end)

	helpers.it("names the shared file that is not JSON", function()
		with_module({ read = function() return "{ not json" end }, function(module)
			local ok, err = pcall(module.after, { magic_key_space_enabled = true }, "Facebook")
			helpers.assert_eq(ok, false)
			helpers.assert_eq(tostring(err):match(" is not JSON$") ~= nil, true, tostring(err))
		end)
	end)

	helpers.it("reads the characters again once the tests reset them", function()
		with_module({}, function(module, world)
			local state = { magic_key_space_enabled = true }
			module.after(state, "Facebook")
			local first = world.reads
			helpers.assert_eq(first > 0, true, "the first space reads the shared files")
			module.after(state, "Facebook")
			helpers.assert_eq(world.reads, first, "the characters are read once")
			module._reset_for_tests()
			module.after(state, "Facebook")
			helpers.assert_eq(world.reads, 2 * first)
		end)
	end)
end)

helpers.describe("magic key space steps: the plan of an expansion", function()
	local function extended(state, mapping, fired_by, tail)
		local plan = { text = "Facebook", buffer_suffix = "Facebook", tail = tail }
		local space
		with_module({}, function(module) space = module.extend(state, plan, mapping, fired_by) end)
		return space, plan
	end
	local PLAIN = { repl = "Facebook", plain_repl = "Facebook" }

	helpers.it("ends a plain text the magic key fired with the space", function()
		local space, plan = extended(state_after_space(""), PLAIN, "fb" .. MAGIC)
		helpers.assert_eq(space, " ")
		helpers.assert_eq(plan.text, "Facebook ")
		helpers.assert_eq(plan.buffer_suffix, "Facebook ")
	end)

	helpers.it("adds nothing after an action, a pressed key or a magic key kept on screen", function()
		local cases = {
			{ { action = "open", repl = "Facebook", plain_repl = "Facebook" } },
			{ { repl = "Facebook" .. MAGIC, plain_repl = "Facebook" } },
			{ PLAIN, "{Left}" },
		}
		for index, case in ipairs(cases) do
			local space, plan = extended(state_after_space(""), case[1], "fb" .. MAGIC, case[2])
			helpers.assert_eq(space, "", "case " .. index)
			helpers.assert_eq(plan.text, "Facebook", "case " .. index)
		end
	end)

	helpers.it("adds nothing after a hotstring another key fired", function()
		local space, plan = extended(state_after_space(""), PLAIN, "yt!")
		helpers.assert_eq(space, "")
		helpers.assert_eq(plan.text, "Facebook")
	end)

	helpers.it("follows the capital of a letter magic key", function()
		local state = state_after_space("", { magic_key = "ê" })
		local space, plan = extended(state, PLAIN, "fbÊ")
		helpers.assert_eq(space, " ")
		helpers.assert_eq(plan.text, "Facebook ")
	end)
end)

helpers.describe("magic key space steps: the key after the space", function()
	helpers.it("lies right before the key unless Return carries a modifier", function()
		with_module({}, function(module)
			local undo = { magic_key_space = true }
			helpers.assert_eq(module.precedes(undo, KEYCODE_RETURN, { shift = true }), false)
			helpers.assert_eq(module.precedes(undo, KEYCODE_RETURN, { alt = true }), false)
			helpers.assert_eq(module.precedes(undo, KEYCODE_RETURN, {}), true)
			helpers.assert_eq(module.precedes(undo, KEYCODE_A, { shift = true }), true)
			helpers.assert_eq(module.precedes(nil, KEYCODE_A, {}), false)
		end)
	end)

	helpers.it("lets Space stand for the space typed, in the buffer and the AI context", function()
		with_module({}, function(module, world)
			local replace, calls = replacement(true)
			local state = state_after_space("Facebook  ", { llm_context_text = "Facebook  " })
			helpers.assert_eq(module.typed(state, replace, " "), true)
			helpers.assert_eq(#calls, 0, "nothing is erased")
			helpers.assert_eq(state.buffer, "Facebook ")
			helpers.assert_eq(state.llm_context_text, "Facebook ")
			helpers.assert_eq(table.concat(logged(world, "debug"), "|"),
				"keymap.magic_key_space The space after the magic key stands for the one typed.")
			local quiet = state_after_space("Facebook  ")
			helpers.assert_eq(module.typed(quiet, replace, " "), true)
			helpers.assert_eq(quiet.llm_context_text, nil, "no AI context is made up")
		end)
	end)

	helpers.it("takes the space back before a sign of the word", function()
		with_module({}, function(module, world)
			local replace, calls = replacement(true)
			local state = state_after_space("Facebook ,", { llm_context_text = "Facebook ," })
			helpers.assert_eq(module.typed(state, replace, ","), true)
			helpers.assert_eq(#calls, 1)
			local call = calls[1]
			helpers.assert_eq(call.deletes, 1)
			helpers.assert_eq(call.args.n, 6)
			for index, expected in ipairs({ false, false, "hotstring", "magic_key_space", false }) do
				helpers.assert_eq(call.args[index], expected, "argument " .. index)
			end
			helpers.assert_eq(call.args[6], nil, "no key is replayed")
			helpers.assert_eq(table.concat(world.emitted, "|"), ",")
			helpers.assert_eq(state.buffer, "Facebook,")
			helpers.assert_eq(state.llm_context_text, "Facebook,")
			helpers.assert_eq(table.concat(logged(world, "debug"), "|"),
				"keymap.magic_key_space The space after the magic key was taken back.")
			local quiet = state_after_space("Facebook ,")
			helpers.assert_eq(module.typed(quiet, replace, ","), true)
			helpers.assert_eq(quiet.llm_context_text, nil, "no AI context is made up")
		end)
	end)
end)

helpers.describe("magic key space steps: what the key after the space rewrites", function()
	helpers.it("keeps an empty line before the space when the buffer lost it", function()
		with_module({}, function(module, world)
			local replace = replacement(true)
			local state = state_after_space(",", { start_is_word_boundary = false })
			helpers.assert_eq(module.typed(state, replace, ","), true)
			helpers.assert_eq(state.buffer, ",")
			local seen = world.typography[1]
			helpers.assert_eq(seen.before, "")
			helpers.assert_eq(seen.before_is_empty, true)
			helpers.assert_eq(seen.start_known, false)
		end)
	end)

	helpers.it("gives typography the line before the space and erases what it rewrites", function()
		local function typography(chars) return { erase = "k" .. chars, insert = "k" .. NNBSP .. chars } end
		with_module({ typography = typography }, function(module, world)
			local replace, calls = replacement(true)
			local state = state_after_space("Facebook ,", { llm_context_text = "Facebook ," })
			helpers.assert_eq(module.typed(state, replace, ","), true)
			local seen = world.typography[1]
			helpers.assert_eq(seen.chars, ",")
			helpers.assert_eq(seen.before, "Facebook")
			helpers.assert_eq(seen.before_is_empty, false)
			helpers.assert_eq(seen.start_known, true)
			helpers.assert_eq(calls[1].deletes, 2, "the k and the space")
			helpers.assert_eq(table.concat(world.emitted, "|"), "k" .. NNBSP .. ",")
			helpers.assert_eq(state.buffer, "Facebook" .. NNBSP .. ",")
			helpers.assert_eq(state.llm_context_text, "Facebook" .. NNBSP .. ",")
		end)
	end)

	helpers.it("erases the space before Return and the keypad's Enter, then replays the key", function()
		for _, enter in ipairs({ "\r", "\n" }) do
			with_module({}, function(module, world)
				local replace, calls = replacement(true)
				local state = state_after_space("Facebook " .. enter)
				helpers.assert_eq(module.typed(state, replace, enter), true)
				helpers.assert_eq(#calls, 1)
				local call = calls[1]
				helpers.assert_eq(call.deletes, 1)
				helpers.assert_eq(call.emitted.n, 4)
				for index, expected in ipairs({ 0, "", "", 0 }) do
					helpers.assert_eq(call.emitted[index], expected, "emitted value " .. index)
				end
				helpers.assert_eq(type(call.args[6]), "table", "the key is replayed")
				helpers.assert_eq(#world.typography, 0, "typography never sees a line end")
				helpers.assert_eq(#world.emitted, 0)
				helpers.assert_eq(state.buffer, "Facebook" .. enter)
			end)
		end
	end)

	helpers.it("answers that the key goes through when the replacement is refused", function()
		with_module({}, function(module, world)
			local replace, calls = replacement(false)
			local state = state_after_space("Facebook ,")
			helpers.assert_eq(module.typed(state, replace, ","), false)
			helpers.assert_eq(#calls, 1)
			helpers.assert_eq(#logged(world, "debug"), 0)
		end)
	end)
end)

helpers.describe("magic key space steps: Backspace", function()
	helpers.it("gives back the undo of the expansion once its space is gone", function()
		with_module({}, function(module)
			local undo = { magic_key_space = true, typed = "Facebook ", buffer_after = "xFacebook ",
				committed_ms = 1 }
			local next_undo = module.backspaced(undo, 500)
			helpers.assert_eq(next_undo, undo)
			helpers.assert_eq(undo.typed, "Facebook")
			helpers.assert_eq(undo.buffer_after, "xFacebook")
			helpers.assert_eq(undo.committed_ms, 500)
			helpers.assert_eq(undo.magic_key_space, nil)
		end)
	end)

	helpers.it("leaves nothing to undo after a space no expansion record kept", function()
		with_module({}, function(module)
			local state = {}
			module.note(state)
			helpers.assert_eq(state.undoable.space_only, true)
			helpers.assert_eq(state.undoable.magic_key_space, true)
			helpers.assert_eq(module.backspaced(state.undoable, 500), nil)
			local kept = { typed = "Facebook " }
			state.undoable = kept
			module.note(state)
			helpers.assert_eq(state.undoable, kept)
			helpers.assert_eq(kept.magic_key_space, true)
		end)
	end)
end)
