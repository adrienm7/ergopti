--- tests/unit/hotstrings/engine/catalogue/config_edges/test_config_resolution_edges.lua

--- ==============================================================================
--- MODULE: Hotstrings Config, Resolution And Metadata Edges
--- DESCRIPTION:
--- Which override a personal file takes, what an uncommitted category or a
--- malformed identifier answers, and what the metadata prewarm announces.
--- ==============================================================================

local helpers = require("tests.helpers")
local Doubles = require("tests.support.hotstrings.config_reader_doubles")
local Files = require("hotstrings.engine.catalogue.personal_files")

local eq = helpers.assert_eq
local NAME = "hotstrings.engine.catalogue.config"
local ID = Files.describe({ "mine.toml" }).id

--- Runs `body(config, world)` over an initialized configuration whose category
--- files are answered from `world.files`.
local function with_config(overrides, body)
	local path = os.tmpname()
	local handle = assert(io.open(path, "w"))
	handle:write(overrides or "")
	handle:close()
	local world = { files = {}, reads = {}, lines = {}, scheduled = {} }
	local ok, detail = pcall(helpers.with_fresh_modules, { NAME, "core.text.engine.toml.reader",
		"core.fs.adapters.file_system", "core.logger.engine.logger", "core.timing.engine.deferred_work",
		"hotstrings.engine.catalogue.personal_hotstrings" }, function()
		local logger = helpers.make_logger_stub()
		for _, level in ipairs({ "error", "start", "success" }) do
			logger[level] = function(_, message, ...)
				world.lines[#world.lines + 1] = level .. " " .. string.format(message, ...)
			end
		end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.text.engine.toml.reader"] = nil
		package.loaded["core.text.engine.toml.reader"] = Doubles.toml_reader(world)
		package.loaded["core.fs.adapters.file_system"] = require("tests.support.file_system_write_stub")
		package.loaded["core.timing.engine.deferred_work"] = { after = function(_, step, label)
			world.scheduled[#world.scheduled + 1] = { step = step, label = label }
			return true
		end }
		package.loaded["hotstrings.engine.catalogue.personal_hotstrings"] = {
			adoption = function(name)
				if name == ID then return { owner = ID, admitted = true, legacy_name = "personal_ext_mine" } end
			end,
			adoption_current = function() return true end,
		}
		local config = require(NAME)
		eq(config.init({ override_path = path, base_delay = function() return 0.75 end,
			toml_resolver = function(category) return "/cat/" .. category end }), true)
		body(config, world)
	end)
	os.remove(path)
	if not ok then error(detail, 0) end
end

local function count(world, fragment)
	local found = 0
	for _, line in ipairs(world.lines) do
		if line:find(fragment, 1, true) then found = found + 1 end
	end
	return found
end

local function category(meta, sections, order)
	return { meta = meta or {}, sections = sections or {}, sections_order = order or {} }
end

helpers.describe("hotstrings config: whose override a personal file takes", function()
	helpers.it("takes its own entry over the historical one", function()
		with_config(nil, function(config)
			local resolve = config.delay_projection({ [ID] = { delay_offset = 1 },
				personal_ext_mine = { delay_offset = 2 } }, 0.75)
			eq(resolve(ID, "a", {}), 1.75)
		end)
	end)

	helpers.it("keeps a historical file setting when a section setting is cleared", function()
		with_config("[personal_ext_mine]\npriority = 9\n", function(config)
			local owner = {}
			eq(config.acquire(owner), true)
			local content = '[_meta]\nsections_order = ["a"]\n\n[_meta.sections.a]\npriority = 2\n\n'
				.. '[[a]]\n"x" = { output = "y" }\n'
			local plan = config.prepare_personal_metadata(owner, { owner = ID, admitted = true, content = content },
				"a", "priority", nil)
			helpers.assert_contains(plan.override_target.content, "priority = 9")
		end)
	end)

	helpers.it("reads a section delay list beside a section table without a delay", function()
		with_config(nil, function(config)
			local meta = { sections = { a = { color = "#111111" } }, section_delays = { a = 3 } }
			eq(config.delay_projection({})(ID, "a", meta), 3)
		end)
	end)
end)

helpers.describe("hotstrings config: category files", function()
	helpers.it("answers the defaults for a category file that did not commit", function()
		with_config(nil, function(config, world)
			world.files["/cat/rolls"] = "uncommitted"
			eq(config.resolve("rolls", "zz").delay, 0.75)
			eq(config.get_toml_defaults("rolls").delay, 0.75)
		end)
	end)

	helpers.it("keeps the section delay list to personal files", function()
		with_config(nil, function(config, world)
			world.files["/cat/rolls"] = category({ section_delays = { zz = 9 } })
			eq(config.get_toml_defaults("rolls", "zz").delay, 0.75)
		end)
	end)

	helpers.it("never lists a separator, even one a file declares as a section", function()
		with_config(nil, function(config, world)
			world.files["/cat/rolls"] = category({}, { ["-"] = {}, a = {} }, { "-", "a" })
			eq(config.get_sections("rolls"), { { name = "a", description = "a" } })
		end)
	end)

	helpers.it("reads a category file again after a scope adopted new bytes", function()
		with_config(nil, function(config, world)
			world.files["/cat/rolls"] = category({ color = "#111111" })
			eq(config.resolve("rolls").color, "#111111")
			world.files["/cat/rolls"] = category({ color = "#222222" })
			local owner = {}
			eq(config.acquire(owner), true)
			eq(config.adopt_scope_source(owner, { status = "absent" }, function() return true end), true)
			eq(config.resolve("rolls").color, "#222222")
		end)
	end)
end)

helpers.describe("hotstrings config: refused identifiers and arguments", function()
	helpers.it("answers nothing for a section name no override can hold", function()
		with_config('[rolls]\ncolor = "#111111"\n', function(config)
			eq(config.get_user_override("rolls", "bad name"), nil)
			eq(config.get_user_override("rolls"), { color = "#111111" })
		end)
	end)

	helpers.it("answers nothing for a personal section that is not text", function()
		with_config('[personal_ext_mine]\ncolor = "#111111"\n', function(config)
			eq(config.get_user_override(ID, false), nil)
			eq(config.get_user_override(ID), { color = "#111111" })
		end)
	end)

	helpers.it("prepares nothing without a record", function()
		with_config(nil, function(config)
			local owner = {}
			eq(config.acquire(owner), true)
			eq(config.prepare_personal_metadata(owner, nil, nil, "priority", 2), nil)
		end)
	end)

	helpers.it("says so when an extension identifier is refused", function()
		with_config(nil, function(config, world)
			config.resolve_ext("bad pack", "/cat/pack", nil)
			eq(count(world, "error resolve_ext(): extension and section must be supported bare identifiers."), 1)
		end)
	end)

	helpers.it("names what a projection or a parse was refused for", function()
		with_config(nil, function(config)
			local ok, err = pcall(config.parse_override_content, 4)
			eq(ok, false)
			helpers.assert_contains(tostring(err), "override content must be a string")
			ok, err = pcall(config.delay_projection, "rolls")
			eq(ok, false)
			helpers.assert_contains(tostring(err), "delay projection needs an override tree")
			ok, err = pcall(config.delay_projection({}), "ext:my pack:words", "a", {})
			eq(ok, false)
			helpers.assert_contains(tostring(err), "extension has no supported override owner")
		end)
	end)
end)

helpers.describe("hotstrings config: the metadata prewarm", function()
	helpers.it("opens what it closes and names its deferred turns", function()
		with_config(nil, function(config, world)
			eq(config.prewarm_meta({}), true)
			eq(world.scheduled[1].label, "hotstrings_config.prewarm_meta")
			eq(count(world, "start Prewarming the metadata of 0 hotstring category(ies)…"), 1)
			world.scheduled[1].step()
			eq(count(world, "success Category metadata prewarmed: 0 file(s) read for 0 category(ies)."), 1)
			eq(config.prewarm_meta({ "rolls" }), true)
			world.scheduled[2].step()
			eq(world.scheduled[3].label, "hotstrings_config.prewarm_meta")
		end)
	end)
end)
