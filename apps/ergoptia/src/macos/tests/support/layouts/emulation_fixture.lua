--- tests/support/layouts/emulation_fixture.lua

--- ==============================================================================
--- MODULE: Layout Emulation Fixture (macOS)
--- DESCRIPTION:
--- A fresh layouts/engine/registry/emulation.lua over the source corpus' layout
--- and emulation table, with collaborators that record what they were asked:
--- the outputs posted, the flags and key code written on each event.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Scope = require("tests.support.layouts.registry_engine_scope")

local M = {}

M.MODULE = "layouts.engine.registry.emulation"
local CORPUS = "tests/corpus/layouts/source/"

local function shared_text(rel)
	local handle = assert(io.open(helpers.shared(rel), "rb"))
	local text = handle:read("*a")
	handle:close()
	return text
end

M.KEYCODES = Json.decode(shared_text("layouts/data/mac_keycodes.json"))
M.REGISTRY = Json.decode_lossless(shared_text("layouts/data/keycodes/physical_keys.json"))

--- The macOS emulation table of one corpus file, a new copy each time.
--- @param name string "emulation" or "neo2_emulation".
function M.emulation_table(name) return Json.decode(shared_text(CORPUS .. "_generated/" .. name .. ".json")).macos end

-- The shipped Ergopti layout: its Q key types z on a chord, which the corpus' one does not.
local ERGOPTI = require("core.text.engine.repo_root").id_from_tree("layouts.registry") .. "/ergopti/ergopti.keylayout"

--- A key event that records what is written on it.
--- @param flags table|nil
--- @param chars string|nil What the system layout types for it.
function M.event(flags, chars)
	local e = { flags = flags or {}, flag_writes = 0 }
	function e:getFlags() return self.flags end
	function e:setFlags(value) self.flags, self.flag_writes = value, self.flag_writes + 1; return self end
	function e:getCharacters(clean)
		self.clean = clean
		return chars or ""
	end
	function e:setUnicodeString(text) self.unicode = text; return self end
	function e:setKeyCode(code) self.keycode = code; return self end
	return e
end

--- The collaborators of M.init over a mutable record.
--- @param record table { layout, table, keys, before, front, paused, ergopti, ergopti_text, now, posts }
function M.deps(record)
	return {
		read_config = function() return { layout = record.layout } end,
		default_for = require("menu.engine.manifest_reader").default_for,
		source = function(id)
			if id ~= "composed" then return nil, "no such layout" end
			return { id = id, text = shared_text(record.ergopti_text and ERGOPTI or CORPUS .. "source.keylayout"), convention = "iso", composer = true,
				emulation = record.table }
		end,
		keycodes = function() return M.KEYCODES end,
		registry = function() return record.registry or M.REGISTRY end,
		keyboard_type = function() return record.keyboard_type or 40 end,
		physical_code = record.physical_code or function(entry) return entry.hs end,
		keycode_for_char = function(char) return record.keys[char] end,
		is_active = function() return not record.paused end,
		autorepeat = function(e) return e.autorepeat == true end,
		now_ms = function() return record.now end,
		option_sides = function(e) return { left = e.left == true, right = e.right == true } end,
		typed_text = function() return record.before end,
		frontmost_app = function() record.front_reads = record.front_reads + 1; return record.front end,
		ergopti_source_selected = function() return record.ergopti == true end,
		post = function(outputs) record.posts[#record.posts + 1] = outputs; return true end,
	}
end

--- Runs a case over a fresh emulation of the composed fixture layout.
--- @param options table Initial record fields; `off` emulates no layout, `unloaded` skips the reload.
--- @param body function body(emulation, record, lines)
function M.run(options, body)
	Scope.run(M.MODULE, {}, function(emulation, lines)
		local record = { layout = options.off and {} or { emulated_layout = "composed" }, keys = {}, before = "",
			now = 0, posts = {}, front_reads = 0 }
		for name, value in pairs(options) do record[name] = value end
		emulation.init(M.deps(record))
		if not options.unloaded then helpers.assert_eq(emulation.reload(), true, "the fixture loads") end
		body(emulation, record, lines)
	end)
end

--- Presses a key and returns whether it was deleted, and its event.
function M.press(emulation, key_code, flags, chars, extra)
	local e = M.event(flags, chars)
	for name, value in pairs(extra or {}) do e[name] = value end
	return emulation.key_down(e, key_code), e
end

--- Releases a key and returns whether it was deleted, and its event.
function M.release(emulation, key_code, flags)
	local e = M.event(flags)
	return emulation.key_up(e, key_code), e
end

return M
