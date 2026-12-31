--- tests/unit/hotstrings/engine/catalogue/test_override_admission.lua

--- ==============================================================================
--- MODULE: Override Admission And Its Refusals
--- DESCRIPTION:
--- When the configuration refuses to initialize, to reload or to write: it says
--- which call was refused and why, keeps the last committed values, and admits
--- the next change only once the file is proven again.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.worlds.override_config_world")

local eq = helpers.assert_eq
local FILE = "[rolls]\ncolor = \"#000000\"\n"

local function external(w, content)
	local handle = assert(io.open(w.path, "w"))
	handle:write(content)
	handle:close()
end

local function color(w) return (w.config.get_user_override("rolls") or {}).color end

helpers.describe("override initialization", function()
	helpers.it("says it started, then that it succeeded on the file", function()
		World.with(FILE, function(w)
			eq(w.init(), true)
			eq(w.logged("start Initializing…"), 1)
			eq(w.logged("success Initialized (override file: '" .. w.path .. "')."), 1)
			eq(w.config.common_autocorrection_admitted(), true)
		end)
	end)

	helpers.it("blocks writes on a file it cannot read, and says so", function()
		World.with("[rolls\n", function(w)
			eq(w.init(), false)
			eq(w.logged("error Initialization degraded: override source is unreadable and writes are blocked."), 1)
			eq(w.logged("error Override source is not valid TOML: "), 1)
			eq(w.config.set_override("rolls", nil, "color", "#111111"), false)
			eq(w.logged("error Override save refused because the source read did not commit."), 1)
			eq(w.config.clear_override("rolls"), false)
			eq(w.logged("error Override clear refused because the source read did not commit."), 1)
			eq(w.config.scope_snapshot(), nil)
			eq(w.config.common_autocorrection_admitted(), false)
			eq(w.writes, 0)
		end)
	end)

	helpers.it("says why the file could not be read", function()
		World.with(FILE, function(w)
			w.read = function() return nil, "error", "permission denied" end
			eq(w.init(), false)
			eq(w.logged("error Override source read did not commit: permission denied."), 1)
		end)
		World.with("[autocorrection.caps]\n= 1\n", function(w)
			eq(w.init(), false)
			eq(w.logged("error Override source read did not commit: the override source is not valid TOML."), 1)
		end)
	end)

	helpers.it("refuses a delay owner that does not take the file", function()
		World.with(FILE, function(w)
			w.accept_delays = false
			eq(w.init(), false)
			eq(w.logged("error Override delay owner initialization was refused."), 1)
			eq(w.config.set_override("rolls", nil, "color", "#111111"), false)
			eq(w.writes, 0)
		end)
	end)

	helpers.it("treats a missing file as empty and admitted", function()
		World.with(nil, function(w)
			eq(w.init(), true)
			eq(w.config.common_autocorrection_admitted(), true)
			eq(w.config.scope_snapshot(), { source = { status = "absent" }, overrides = {} })
		end)
	end)
end)

helpers.describe("override reload", function()
	helpers.it("adopts a newer file and answers from it at once", function()
		World.with(FILE, function(w)
			eq(w.init(), true)
			eq(w.config.resolve("rolls").color, "#000000")
			external(w, "[rolls]\ncolor = \"#222222\"\n")
			eq(w.config.reload(), true)
			eq(w.config.resolve("rolls").color, "#222222")
			eq(w.logged("debug Overrides reloaded from disk."), 1)
		end)
	end)

	helpers.it("keeps its values and blocks writes when the newer file is unreadable", function()
		World.with(FILE, function(w)
			eq(w.init(), true)
			external(w, "[rolls\n")
			eq(w.config.reload(), false)
			eq(w.logged("error Override reload failed; prior memory retained and writes blocked."), 1)
			eq(color(w), "#000000")
			eq(w.config.common_autocorrection_admitted(), false)
			eq(w.config.set_override("rolls", nil, "color", "#111111"), false)
			eq(w.writes, 0)
		end)
	end)

	helpers.it("keeps its values when the delay owner refuses the newer file", function()
		World.with(FILE, function(w)
			eq(w.init(), true)
			external(w, "[rolls]\ncolor = \"#222222\"\n")
			w.accept_delays = false
			eq(w.config.reload(), false)
			eq(w.logged("error Override source adoption refused by the delay owner."), 1)
			eq(color(w), "#000000")
			eq(w.config.common_autocorrection_admitted(), false)
			eq(w.config.set_override("rolls", nil, "color", "#111111"), false)
			eq(w.writes, 0)
		end)
	end)
end)

helpers.describe("a write lost to a newer file", function()
	--- Makes the next publication find the file changed under it.
	local function race(w, newer)
		w.write = function()
			external(w, newer)
			return false
		end
	end

	helpers.it("adopts the newer values and admits the next change", function()
		World.with(FILE, function(w)
			eq(w.init(), true)
			eq(w.config.resolve("rolls").color, "#000000")
			race(w, "[rolls]\ncolor = \"#333333\"\n")
			eq(w.config.set_override("rolls", nil, "color", "#111111"), false)
			eq(w.logged("warn Override publication lost a source race; newer external bytes were adopted."), 1)
			eq(color(w), "#333333")
			eq(w.config.resolve("rolls").color, "#333333")
			eq(w.config.common_autocorrection_admitted(), true)
			w.write = nil
			eq(w.config.set_override("rolls", nil, "color", "#111111"), true)
			eq(color(w), "#111111")
		end)
	end)

	helpers.it("admits the next change when nothing changed on disk", function()
		World.with(FILE, function(w)
			eq(w.init(), true)
			w.write = function() return false end
			eq(w.config.set_override("rolls", nil, "color", "#111111"), false)
			eq(w.logged("warn Override publication lost a source race"), 0)
			eq(w.config.common_autocorrection_admitted(), true)
			w.write = nil
			eq(w.config.set_override("rolls", nil, "color", "#111111"), true)
		end)
	end)

	helpers.it("blocks writes when the newer file is unreadable", function()
		World.with(FILE, function(w)
			eq(w.init(), true)
			race(w, "[rolls\n")
			eq(w.config.set_override("rolls", nil, "color", "#111111"), false)
			eq(w.logged("error Override publication failed and source revalidation did not commit; writes blocked."), 1)
			eq(w.config.common_autocorrection_admitted(), false)
			eq(w.config.scope_snapshot(), nil)
		end)
	end)

	helpers.it("blocks writes when the delay owner refuses the newer file", function()
		World.with(FILE, function(w)
			eq(w.init(), true)
			w.write = function()
				external(w, "[rolls]\ncolor = \"#333333\"\n")
				w.accept_delays = false
				return false
			end
			eq(w.config.set_override("rolls", nil, "color", "#111111"), false)
			eq(w.logged("error Override source adoption refused by the delay owner."), 1)
			eq(color(w), "#000000")
			eq(w.config.common_autocorrection_admitted(), false)
			eq(w.config.scope_snapshot(), nil)
		end)
	end)
end)
