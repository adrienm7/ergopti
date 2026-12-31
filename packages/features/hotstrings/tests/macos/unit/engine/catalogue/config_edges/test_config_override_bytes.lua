--- tests/unit/hotstrings/engine/catalogue/config_edges/test_config_override_bytes.lua

--- ==============================================================================
--- MODULE: Hotstrings Config, The Bytes It Refuses Or Keeps
--- DESCRIPTION:
--- Representations of the user's override file a change must leave untouched,
--- and what the configuration holds after it refused to write them.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.worlds.override_config_world")

local eq = helpers.assert_eq
local FILE = "[rolls]\ncolor = \"#000000\"\n"
local REFUSED = "error Override source preparation refused: "

local function color(w) return (w.config.get_user_override("rolls") or {}).color end

--- Rewrites the override file behind the configuration's back.
local function external(w, content)
	if content == nil then
		os.remove(w.path)
		return
	end
	local handle = assert(io.open(w.path, "w"))
	handle:write(content)
	handle:close()
end

helpers.describe("hotstrings config: representations it does not own", function()
	helpers.it("refuses to patch them and leaves the file as it was", function()
		local cases = {
			{ '[rolls]\nColor = "#000000"\n', "override leaf conflicts with an unowned representation" },
			{ 'rolls.color = "#000000"\n', "override leaf conflicts with an unowned representation" },
			{ '[ROLLS]\npriority = 3\n', "override header is not reader-owned" },
			{ 'rolls = 4\n', "override scalar is already a table" },
		}
		for _, case in ipairs(cases) do
			World.with(case[1], function(w)
				eq(w.init(), true)
				eq(w.config.set_override("rolls", nil, "color", "#111111"), false, case[1])
				eq(w.writes, 0, case[1])
				eq(w.bytes(), case[1])
			end)
		end
	end)

	helpers.it("says why, and takes up a file changed since it was read", function()
		World.with('[rolls]\nColor = "#000000"\n', function(w)
			eq(w.init(), true)
			external(w, "[rolls]\ncolor = \"#333333\"\n")
			eq(w.config.set_override("rolls", nil, "color", "#111111"), false)
			eq(w.logged(REFUSED .. "override leaf conflicts with an unowned representation."), 1)
			eq(color(w), "#333333")
		end)
	end)

	helpers.it("writes past a stray line that assigns nothing, and keeps it", function()
		-- Every reader skips a line without an equals sign, whatever bracket it holds.
		World.with('[rolls]\ncolor = "#000000"\nfoo [\n', function(w)
			eq(w.init(), true)
			eq(w.config.set_override("rolls", nil, "color", "#111111"), true)
			eq(w.bytes(), '[rolls]\ncolor = "#111111"\nfoo [\n')
			eq(color(w), "#111111")
		end)
	end)

	helpers.it("writes past a bare value that holds a bracket, and keeps it (bare-value-bracket)", function()
		World.with('[rolls]\ncolor = "#000000"\n[other]\nfoo = 1 [\n', function(w)
			eq(w.init(), true)
			eq(w.config.set_override("rolls", nil, "color", "#111111"), true)
			eq(w.bytes(), '[rolls]\ncolor = "#111111"\n[other]\nfoo = 1 [\n')
		end)
	end)

	helpers.it("names a section spelled like a leaf of its table", function()
		-- A section named `color` is the table rolls.color, which the string leaf already is.
		World.with(FILE, function(w)
			eq(w.init(), true)
			eq(w.config.set_override("rolls", "color", "color", "#111111"), false)
			eq(w.logged(REFUSED .. "override leaf conflicts with an unowned representation."), 1)
			eq(w.writes, 0)
			eq(w.bytes(), FILE)
		end)
	end)

	helpers.it("writes around a quoted table and a quoted key holding an equals sign", function()
		local foreign = '["my notes"]\n"a=b" = 1\n'
		World.with(foreign, function(w)
			eq(w.init(), true)
			eq(w.config.set_override("rolls", nil, "color", "#111111"), true)
			helpers.assert_contains(w.bytes(), foreign)
			eq(color(w), "#111111")
		end)
	end)

	helpers.it("writes a priority given as a float as a whole number", function()
		World.with(nil, function(w)
			eq(w.init(), true)
			eq(w.config.set_override("rolls", nil, "priority", 80.0), true)
			eq(w.bytes(), "[rolls]\npriority = 80")
		end)
	end)
end)

helpers.describe("hotstrings config: a file deleted under a refused change", function()
	helpers.it("is taken up as empty", function()
		World.with('[rolls]\nColor = "#000000"\npriority = 3\n', function(w)
			eq(w.init(), true)
			external(w, nil)
			eq(w.config.set_override("rolls", nil, "color", "#111111"), false)
			eq(w.config.get_user_override("rolls"), nil)
			eq(w.config.scope_snapshot(), { source = { status = "absent" }, overrides = {} })
		end)
	end)
end)

helpers.describe("hotstrings config: a failed write whose release is still owed", function()
	helpers.it("is not retried by the failure itself", function()
		World.with(FILE, function(w)
			local views, published = 0, nil
			eq(w.init(), true)
			local files = require("core.fs.adapters.file_system")
			files.publication_receipt_view = function(_, _, expected, candidate)
				views = views + 1
				return { published = true, source = { status = "ok", content = candidate } }
			end
			w.write = function(path, content)
				published = content
				external(w, content)
				return false, "release refused", { matches_source = function() return true end,
					is_settled = function() return true end }
			end
			eq(w.config.set_override("rolls", nil, "color", "#111111"), false)
			eq(w.config.has_pending_publication(), true)
			eq(w.writes, 1)
			eq(w.bytes(), published)
			eq(w.config.scope_snapshot(), nil)
		end)
	end)
end)

helpers.describe("hotstrings config: a new base expansion delay", function()
	helpers.it("is answered at once, with nothing to migrate", function()
		World.with(nil, function(w)
			local base = 0.5
			eq(w.init({ base_delay = function() return base end }), true)
			eq(w.config.resolve("rolls", "zz").delay, 0.5)
			base = 0.9
			eq(w.config.refresh_delays(), true)
			eq(w.config.resolve("rolls", "zz").delay, 0.9)
		end)
	end)

	helpers.it("answers the migrated delay after the registry resolved during the migration", function()
		World.with("[rolls]\ndelay = 0.3004\n", function(w)
			local resolving = false
			eq(w.init({ base_delay = function() return 0.25 end,
				delay_transaction = function(_, publish)
					if resolving then w.config.resolve("rolls") end
					return publish()
				end }), true)
			-- Applied as it stands until migrated; the stored offset keeps whole milliseconds.
			eq(w.config.resolve("rolls").delay, 0.3004)
			resolving = true
			eq(w.config.refresh_delays(), true)
			helpers.assert_contains(w.bytes(), "delay_offset = ")
			eq(w.config.resolve("rolls").delay, 0.3)
		end)
	end)
end)

helpers.describe("hotstrings config: a newer file the delay owner refuses", function()
	helpers.it("offers no snapshot to restore from", function()
		World.with(FILE, function(w)
			eq(w.init(), true)
			external(w, "[rolls]\ncolor = \"#222222\"\n")
			w.accept_delays = false
			eq(w.config.reload(), false)
			eq(w.config.scope_snapshot(), nil)
		end)
	end)
end)
