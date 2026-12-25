--- tests/unit/layouts/engine/registry/test_emulation_lifecycle.lua

--- ==============================================================================
--- MODULE: Layout Emulation: Lifecycle and Reads (macOS)
--- DESCRIPTION:
--- Who may start the emulation and with what, what each reader answers while it
--- is off, which key an event names on ANSI and ISO keyboards, and when the
--- Karabiner relay of Caps Lock is told to change its rules.
--- ==============================================================================

local helpers = require("tests.helpers")
local Scope = require("tests.support.layouts.registry_engine_scope")
local Fixture = require("tests.support.layouts.emulation_fixture")

local REQUIRED = { "read_config", "default_for", "source", "keycodes", "registry", "keyboard_type", "physical_code",
	"keycode_for_char", "is_active", "autorepeat", "now_ms", "post", "option_sides", "typed_text", "frontmost_app",
	"ergopti_source_selected" }

local function start_cases()
	helpers.it("starts once, with every collaborator", function()
		Scope.run(Fixture.MODULE, {}, function(emulation, lines)
			local record = { layout = {}, keys = {}, posts = {}, now = 0, front_reads = 0 }
			Scope.refuses_caller(function() emulation.init(nil) end, "needs its collaborators")
			for _, name in ipairs(REQUIRED) do
				local deps = Fixture.deps(record)
				deps[name] = nil
				Scope.refuses_caller(function() emulation.init(deps) end, "needs " .. name)
			end
			for _, registry in ipairs({ "text", { keys = "text" } }) do
				local deps = Fixture.deps(record)
				deps.registry = function() return registry end
				Scope.refuses_caller(function() emulation.init(deps) end, "physical-key registry")
			end
			helpers.assert_nil(emulation.reload_if_started(), "a refused start starts nothing")
			local before = #lines
			emulation.init(Fixture.deps(record))
			helpers.assert_eq({ #lines - before, lines[#lines][1], lines[#lines][2] }, { 1, "info", "keymap.layout_emulation" })
			Scope.refuses_caller(function() emulation.init(Fixture.deps(record)) end, "already initialized")
			helpers.assert_eq(emulation.reload_if_started(), true)
			record.layout = { emulated_layout = "missing" }
			helpers.assert_eq(emulation.reload_if_started(), false, "the reload's own answer")
		end)
	end)

	helpers.it("answers nothing before it starts", function()
		Scope.run(Fixture.MODULE, {}, function(emulation)
			local e = Fixture.event()
			Scope.refuses_caller(function() emulation.reload() end, "needs M.init first")
			helpers.assert_eq({ emulation.code_of(e, 0), emulation.keycode_of("KeyA"), emulation.levels(),
				emulation.legend("KeyA") }, {})
			helpers.assert_eq(emulation.status(), { active = false, number_row = false })
			helpers.assert_eq({ emulation.key_down(e, 0), emulation.key_up(e, 0), emulation.flags_changed(e, 61),
				emulation.drop_pending_dead_key(), emulation.caps_lock_level(), emulation.holds_modifier_key("CapsLock") },
				{ false, false, false, false, false, false })
			emulation.reset()
		end)
	end)

	helpers.it("reports the layout it runs and why another one cannot run", function()
		Fixture.run({}, function(emulation, record)
			helpers.assert_eq(emulation.status(), { active = true, id = "composed", number_row = true })
			helpers.assert_eq(emulation.legend("KeyA"), "a")
			helpers.assert_nil(emulation.legend("F1"), "a key left to the system layout")
			helpers.assert_eq(emulation.levels().shift.KeyA, "A")
			record.layout = { emulated_layout = "missing" }
			helpers.assert_eq(emulation.reload(), false)
			helpers.assert_eq(emulation.status(), { active = false, id = "missing", error = "no such layout", number_row = false })
			helpers.assert_eq({ emulation.legend("KeyA"), emulation.levels() }, {})
		end)
	end)

	helpers.it("holds no modifier after a reload that raised", function()
		Fixture.run({ table = Fixture.emulation_table("neo2_emulation") }, function(emulation, record)
			helpers.assert_eq(emulation.caps_lock_level(), true)
			record.table = setmetatable({}, { __index = function() error("the table cannot be read") end })
			helpers.assert_eq(emulation.reload(), false)
			helpers.assert_eq({ emulation.caps_lock_level(), emulation.status().active }, { false, false })
		end)
	end)

	helpers.it("forgets everything for the next owner", function()
		Fixture.run({ table = Fixture.emulation_table("neo2_emulation") }, function(emulation, record)
			emulation.set_caps_lock_relay({ relayed = function() return true end, changed = function() end })
			emulation._reset_for_test()
			helpers.assert_eq({ emulation.reload_if_started(), emulation.keycode_of("KeyA") }, {})
			helpers.assert_eq({ emulation.status().active, emulation.caps_lock_level() }, { false, false })
			emulation.init(Fixture.deps(record))
			emulation.set_caps_lock_relay({ relayed = function() return true end, changed = function() end })
		end)
	end)
end

local function key_name_cases()
	local ISO = { kind = "key", hs = 50, macos_iso = { hs = 10 } }
	local PAIRED = { kind = "key", hs = 10, macos_iso = { hs = 50 } }
	local registry = { keys = { Backquote = ISO, IntlBackslash = PAIRED, KeyA = { kind = "key", hs = 0 },
		KeyB = { kind = "key", hs = 11, macos_iso = { hs = 11 } }, Fn = { kind = "modifier", hs = 63 },
		Lang1 = { kind = "key" }, Broken = "text" } }

	helpers.it("names the key of an event, the ISO pair by the keyboard's own geometry", function()
		local asked
		Fixture.run({ unloaded = true, registry = registry, keyboard_type = 41, physical_code = function(entry, keyboard_type)
			asked = keyboard_type
			if entry.hs == nil then return nil end
			return keyboard_type == 41 and entry.macos_iso.hs or entry.hs
		end }, function(emulation, record)
			local e = Fixture.event()
			helpers.assert_eq({ emulation.code_of(e, 0), emulation.code_of(e, 11) }, { "KeyA", "KeyB" })
			helpers.assert_nil(asked, "a key with one code needs no geometry")
			helpers.assert_eq({ emulation.code_of(e, 10), emulation.code_of(e, 50) }, { "Backquote", "IntlBackslash" })
			record.keyboard_type = 40
			helpers.assert_eq({ emulation.code_of(e, 10), emulation.code_of(e, 50) }, { "IntlBackslash", "Backquote" })
			helpers.assert_nil(emulation.code_of(e, 63), "a modifier is no key")
			helpers.assert_nil(emulation.code_of(e, 99))
		end)
		Fixture.run({ unloaded = true, registry = registry, physical_code = function() return nil end }, function(emulation)
			helpers.assert_nil(emulation.code_of(Fixture.event(), 10), "a geometry that places neither key there")
		end)
	end)

	helpers.it("gives a key's ANSI key code", function()
		Fixture.run({ unloaded = true, registry = registry }, function(emulation)
			helpers.assert_eq({ emulation.keycode_of("Backquote"), emulation.keycode_of("KeyA") }, { 50, 0 })
			for _, code in ipairs({ "Lang1", "Broken", "KeyZ" }) do helpers.assert_nil(emulation.keycode_of(code), code) end
		end)
	end)

	helpers.it("finds the US key of a letter, a digit and the usual marks alone", function()
		Fixture.run({ off = true }, function(emulation)
			local expected = { e = 14, E = 14, ["1"] = 18, [","] = 43, ["."] = 47, ["/"] = 44, [";"] = 41 }
			for char, key_code in pairs(expected) do helpers.assert_eq(emulation.us_keycode(char, Fixture.KEYCODES), key_code, char) end
			for _, char in ipairs({ "é", "ab", "12", "", "-" }) do
				helpers.assert_nil(emulation.us_keycode(char, Fixture.KEYCODES), char)
			end
			helpers.assert_eq(emulation.us_keycode("e", { keys = { { code = "KeyE", mac = { iso = 1 } }, { code = "KeyE", mac = 14 } } }), 14)
			helpers.assert_nil(emulation.us_keycode("e", { keys = {} }))
		end)
	end)
end

local function relay_cases()
	helpers.it("takes one complete relay", function()
		Fixture.run({}, function(emulation)
			local function fn() end
			for _, relay in ipairs({ "text", { relayed = fn }, { changed = fn } }) do
				Scope.refuses_caller(function() emulation.set_caps_lock_relay(relay) end, "relayed and changed")
			end
			emulation.set_caps_lock_relay({ relayed = fn, changed = fn })
			Scope.refuses_caller(function() emulation.set_caps_lock_relay({ relayed = fn, changed = fn }) end, "already registered")
		end)
	end)

	helpers.it("asks for new rules only when a reload changes the Caps Lock level", function()
		Fixture.run({}, function(emulation, record, lines)
			local changes, changed_as = {}, {}
			emulation.reload()
			local before = #lines
			emulation.set_caps_lock_relay({ relayed = function() return true end,
				changed = function(holds) 
					changes[#changes + 1] = holds
					changed_as[#changed_as + 1] = lines[#lines][4]
				end })
			helpers.assert_eq(#lines, before + 1, "the registration is logged")
			for _, name in ipairs({ "emulation", "neo2_emulation", "neo2_emulation", "emulation", "emulation" }) do
				record.table = Fixture.emulation_table(name)
				emulation.reload()
			end
			helpers.assert_eq(changes, { true, false })
			record.table = Fixture.emulation_table("neo2_emulation")
			emulation.reload()
			record.layout = {}
			emulation.reload()
			helpers.assert_eq(changes, { true, false, true, false }, "no emulation holds nothing")
			helpers.assert_true(changed_as[1] ~= changed_as[2] and changed_as[1] == changed_as[3],
				"each change is logged with its own direction")
		end)
	end)
end

helpers.describe("layout emulation (macOS): starting and reading it", start_cases)
helpers.describe("layout emulation (macOS): naming keys", key_name_cases)
helpers.describe("layout emulation (macOS): the Caps Lock relay's owner", relay_cases)
