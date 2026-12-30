--- tests/unit/hotstrings/engine/catalogue/test_override_caches_and_owners.lua

--- ==============================================================================
--- MODULE: Override Caches, Migration And Scope Owners
--- DESCRIPTION:
--- Every committed change is answered at once, earlier absolute delays become
--- offsets the first time the base is known, one scope holds the file at a
--- time, and a call made too early names itself.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.worlds.override_config_world")

local eq = helpers.assert_eq
local FILE = "[rolls]\ncolor = \"#000000\"\n"

local function base() return 0.5 end

helpers.describe("override calls before initialization", function()
	helpers.it("name the call that was refused", function()
		World.with(nil, function(w)
			local config = w.config
			config.set_override("rolls", nil, "color", "#111111")
			config.clear_override("rolls")
			config.reload()
			config.prewarm_meta({})
			config.forget_categories({})
			config.acquire({})
			config.release({})
			config.capture_scope_owner({})
			config.scope_snapshot()
			config.get_sections("rolls")
			config.get_user_override("rolls")
			config.resolve("rolls")
			config.resolve_ext("pack", "/none", nil)
			config.prepare_personal_metadata({}, {}, nil, "delay", 1)
			config.personal_catalogue_effective({}, nil)
			config.adopt_scope_source({}, {}, function() end)
			for _, name in ipairs({ "set_override", "clear_override", "reload", "prewarm_meta",
				"forget_categories", "acquire", "release", "capture_scope_owner", "scope_snapshot",
				"get_sections", "get_user_override", "resolve", "resolve_ext", "prepare_personal_metadata",
				"personal_catalogue_effective", "adopt_scope_source" }) do
				eq(w.logged("error '" .. name .. "' called before M.init() — shared state not initialized."), 1, name)
			end
		end)
	end)
end)

helpers.describe("override changes are answered at once", function()
	helpers.it("after a set, a clear and a forgotten category", function()
		World.with(FILE, function(w)
			eq(w.init(), true)
			local config = w.config
			eq(config.resolve("rolls").color, "#000000")
			eq(config.set_override("rolls", nil, "color", "#111111"), true)
			eq(config.resolve("rolls").color, "#111111")
			eq(config.clear_override("rolls", nil, "color"), true)
			helpers.assert_true(config.resolve("rolls").color ~= "#111111")
			local before = config.resolve("rolls")
			helpers.assert_true(config.resolve("rolls") == before, "the answer is memorized")
			eq(config.forget_categories({ "rolls" }), true)
			helpers.assert_true(config.resolve("rolls") ~= before, "a forgotten category is read again")
		end)
	end)

	helpers.it("clears every field of a rung at once", function()
		World.with("[rolls]\ncolor = \"#000000\"\nshow_tooltip = false\npriority = 3\ndelay_offset = 1.000\n",
			function(w)
				eq(w.init(), true)
				eq(w.config.clear_override("rolls"), true)
				eq(w.config.get_user_override("rolls"), nil)
				helpers.assert_eq(w.bytes():find("=", 1, true), nil, w.bytes())
			end)
	end)

	helpers.it("keeps a category's other section when one is set", function()
		World.with("[rolls.a]\ncolor = \"#000000\"\n", function(w)
			eq(w.init(), true)
			eq(w.config.set_override("rolls", "b", "color", "#222222"), true)
			eq(w.config.get_user_override("rolls", "a").color, "#000000")
			eq(w.config.get_user_override("rolls", "b").color, "#222222")
		end)
	end)
end)

helpers.describe("earlier absolute delays", function()
	helpers.it("become offsets of the base once, and answer the same", function()
		World.with("[rolls]\ndelay = 2\n", function(w)
			eq(w.init({ base_delay = base }), true)
			eq(w.config.resolve("rolls").delay, 2)
			eq(w.config.refresh_delays(), true)
			eq(w.logged("info Delay overrides migrated to offsets of the base expansion delay."), 1)
			eq(w.config.resolve("rolls").delay, 2)
			helpers.assert_contains(w.bytes(), "delay_offset = 1.500")
			local written = w.writes
			eq(w.config.refresh_delays(), true)
			eq(w.writes, written)
			eq(w.config.set_override("rolls", nil, "color", "#111111"), true)
		end)
	end)

	helpers.it("apply as written while their rewrite is refused", function()
		World.with("[rolls]\ndelay = 2\n", function(w)
			eq(w.init({ base_delay = base }), true)
			w.write = function() return false end
			w.config.refresh_delays()
			eq(w.logged("error The delay overrides could not be rewritten"), 1)
			eq(w.config.resolve("rolls").delay, 2)
		end)
	end)

	helpers.it("drop a Windows default delay and say so", function()
		World.with("[_global]\ndelay = 1.5\n[rolls]\ncolor = \"#000000\"\n", function(w)
			eq(w.init({ base_delay = base }), true)
			w.config.refresh_delays()
			eq(w.logged("warn The override file holds a Windows default delay (1.500 s)"), 1)
		end)
	end)

	helpers.it("are left alone when the delay owner refuses the new base", function()
		World.with("[rolls]\ndelay = 2\n", function(w)
			eq(w.init({ base_delay = base }), true)
			w.accept_delays = false
			eq(w.config.refresh_delays(), false)
			eq(w.logged("error The registry refused the delays projected from the new base expansion delay."), 1)
			eq(w.writes, 0)
		end)
	end)
end)

helpers.describe("one owner of the override file", function()
	helpers.it("refuses ordinary changes until the owner lets go", function()
		World.with(FILE, function(w)
			eq(w.init(), true)
			local config, owner = w.config, {}
			eq(config.acquire(owner), true)
			eq(config.acquire({}), false)
			eq(config.set_override("rolls", nil, "color", "#111111"), false)
			eq(w.logged("error 'set_override' refused: a hotstrings scope holds the override file."), 1)
			eq(config.release({}), false)
			eq(config.release(owner), true)
			eq(config.release(owner), false)
			eq(config.set_override("rolls", nil, "color", "#111111"), true)
		end)
	end)

	helpers.it("loses its capture once the file is released or changed", function()
		World.with(FILE, function(w)
			eq(w.init(), true)
			local config, owner = w.config, {}
			eq(config.capture_scope_owner(owner), nil)
			config.acquire(owner)
			local current = config.capture_scope_owner(owner)
			eq(current(), true)
			config.release(owner)
			config.acquire(owner)
			eq(current(), false, "a later hold is another capture")
		end)
	end)

	helpers.it("is refused while controlled termination holds publication", function()
		World.with(FILE, function(w)
			eq(w.init(), true)
			local token = w.config.capture_terminal_admission()
			eq(w.config.set_override("rolls", nil, "color", "#111111"), false)
			eq(w.logged("error 'set_override' refused: controlled termination holds"), 1)
			eq(token.current(), true)
			eq(token.abort(), true)
			eq(w.config.set_override("rolls", nil, "color", "#111111"), true)
		end)
	end)

	helpers.it("adopts a scope's bytes and answers from them", function()
		World.with(FILE, function(w)
			eq(w.init(), true)
			local config, owner = w.config, {}
			config.acquire(owner)
			eq(config.resolve("rolls").color, "#000000")
			local newer = "[rolls]\ncolor = \"#444444\"\n"
			eq(config.adopt_scope_source(owner, { status = "ok", content = newer }, function() return true end), true)
			eq(config.resolve("rolls").color, "#444444")
			eq(config.scope_snapshot().source, { status = "ok", content = newer })
			eq(w.logged("debug Scope override source adopted (ok)."), 1)
			eq(config.adopt_scope_source(owner, { status = "absent" }, function() return true end), true)
			eq(config.scope_snapshot(), { source = { status = "absent" }, overrides = {} })
		end)
	end)

	helpers.it("keeps its values when a scope's publication does not commit", function()
		World.with(FILE, function(w)
			eq(w.init(), true)
			local config, owner = w.config, {}
			config.acquire(owner)
			eq(config.adopt_scope_source(owner, { status = "absent" }, function() return false end), false)
			eq(w.logged("error Scope override adoption did not commit: false."), 1)
			eq(config.scope_snapshot().source.content, FILE)
			eq(config.publication_pending(), true)
			eq(config.adopt_scope_source(owner, { status = "ok", content = "[rolls\n" }, function() return true end),
				false)
			eq(w.logged("error Scope override source is not valid TOML: "), 1)
			local ok, err = pcall(config.adopt_scope_source, owner, { status = "ok" }, function() return true end)
			eq(ok, false)
			helpers.assert_contains(tostring(err), "scope override source is not classified")
			ok, err = pcall(config.adopt_scope_source, owner, { status = "absent" })
			eq(ok, false)
			helpers.assert_contains(tostring(err), "scope override adoption needs its publication")
		end)
	end)
end)
