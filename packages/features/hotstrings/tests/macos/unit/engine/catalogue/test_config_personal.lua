--- tests/unit/hotstrings/engine/catalogue/test_config_personal.lua

--- ==============================================================================
--- MODULE: Hotstrings Config, Additional Personal Files
--- DESCRIPTION:
--- What a personal file resolves to, under which override name its settings are
--- still read, and the source edit a held settings change prepares.
--- ==============================================================================

local helpers = require("tests.helpers")
local Files = require("hotstrings.engine.catalogue.personal_files")

local NAME = "hotstrings.engine.catalogue.config"
local ID = Files.describe({ "mine.toml" }).id
local DEFAULT = Files.additional_default_delay_seconds
local CONTENT = '[_meta]\nsections_order = ["a"]\n\n[[a]]\n"x" = { output = "y" }\n\n[[b]]\n"z" = { output = "w" }\n'

local function with_config(world, callback)
	world.path = os.tmpname()
	if world.overrides then
		local handle = assert(io.open(world.path, "w"))
		handle:write(world.overrides)
		handle:close()
	else
		os.remove(world.path)
	end
	local record = { owner = ID, admitted = true, legacy_name = "personal_ext_mine", content = CONTENT }
	for key, value in pairs(world.record or {}) do record[key] = value end
	world.current, world.inventory = true, nil
	local ok, detail = pcall(helpers.with_fresh_modules, { NAME, "core.text.engine.toml.reader",
		"core.fs.adapters.file_system", "core.logger.engine.logger", "hotstrings.engine.expander",
		"hotstrings.engine.catalogue.personal_hotstrings" }, function()
		package.loaded["core.logger.engine.logger"] = setmetatable({},
			{ __index = function() return function() end end })
		local real = require("core.text.engine.toml.reader")
		package.loaded["core.text.engine.toml.reader"] = setmetatable({ parse = function(path, ...)
			if path == "/mine" then return world.file, true end
			return real.parse(path, ...)
		end }, { __index = real })
		package.loaded["core.fs.adapters.file_system"] = require("tests.support.file_system_write_stub")
		package.loaded["hotstrings.engine.catalogue.personal_hotstrings"] = {
			adoption = function(name) if name == ID and not world.unknown then return record end end,
			adoption_current = function() return world.current end,
		}
		package.loaded["hotstrings.engine.expander"] = {
			hotstring_delay_inventory = function() return world.inventory end,
		}
		local Config = require(NAME)
		helpers.assert_eq(Config.init({ override_path = world.path, toml_resolver = function() return "/mine" end }),
			true)
		callback(Config, world, record)
	end)
	os.remove(world.path)
	if not ok then error(detail, 0) end
end

local function source(meta) return { meta = meta or {}, sections = {}, sections_order = {} } end

local LEGACY = '[personal_ext_mine]\ncolor = "#111111"\n[personal_ext_mine.a]\npriority = 5\n'

helpers.describe("personal file: what it resolves to", function()
	helpers.it("waits its own default delay and reads its sections' delay lists", function()
		with_config({ file = source({ section_delays = { a = 2, b = 3 }, sections = { b = { color = "#222222" },
			c = { delay = 4 } } }) }, function(Config)
			helpers.assert_eq(Config.resolve(ID).delay, DEFAULT)
			helpers.assert_eq(Config.resolve(ID, "a").delay, 2)
			local b = Config.resolve(ID, "b")
			helpers.assert_eq({ b.delay, b.color }, { 3, "#222222" })
			helpers.assert_eq(Config.resolve(ID, "c").delay, 4)
			helpers.assert_eq(Config.get_toml_defaults(ID, "a").delay, 2)
			helpers.assert_eq(Config.get_toml_defaults(ID).delay, DEFAULT)
		end)
		with_config({ file = source({ section_delays = { a = 2 }, sections = { a = { delay = 6 } } }) },
			function(Config)
				helpers.assert_eq(Config.resolve(ID, "a").delay, 6)
			end)
	end)

	helpers.it("accepts any section name, but only a text one", function()
		with_config({ file = source({ sections = { ["my words"] = { delay = 2 } } }) }, function(Config)
			helpers.assert_eq(Config.resolve(ID, "my words").delay, 2)
			helpers.assert_eq(Config.resolve(ID, 4).delay, 0.75)
			helpers.assert_eq(Config.get_toml_defaults(ID, 4), { delay = 0.75 })
			helpers.assert_nil(Config.get_user_override(ID, 4))
		end)
	end)

	helpers.it("keeps the settings saved under its historical name until it has its own", function()
		with_config({ file = source(), overrides = LEGACY }, function(Config)
			helpers.assert_eq(Config.resolve(ID).color, "#111111")
			helpers.assert_eq(Config.resolve(ID, "a").priority, 5)
			helpers.assert_eq(Config.get_user_override(ID), { color = "#111111" })
			helpers.assert_eq(Config.get_user_override(ID, "a"), { priority = 5 })
			local resolve = Config.delay_projection({ personal_ext_mine = { delay_offset = 1 } }, 0.75)
			helpers.assert_eq(resolve(ID, "a", {}), 1.75)
			helpers.assert_eq(Config.delay_projection({})(ID, "a", { section_delays = { a = 2 } }), 2)
			helpers.assert_eq(Config.delay_projection({})(ID, "z", {}), DEFAULT)
		end)
	end)

	helpers.it("does not read a historical name it does not own", function()
		for _, record in ipairs({ { admitted = false }, { legacy_name = false } }) do
			with_config({ file = source(), overrides = LEGACY, record = record }, function(Config)
				helpers.assert_eq(Config.resolve(ID).color, "#1e88e5")
			end)
		end
		with_config({ file = source(), overrides = LEGACY, record = { admitted = false } }, function(Config)
			helpers.assert_nil(Config.get_user_override(ID))
		end)
		with_config({ file = source(), overrides = LEGACY, unknown = true }, function(Config)
			helpers.assert_eq(Config.resolve(ID).color, "#1e88e5")
			helpers.assert_nil(Config.get_user_override(ID))
		end)
	end)
end)

local function held(world, callback)
	with_config(world, function(Config, state, record)
		local owner = {}
		helpers.assert_eq(Config.acquire(owner), true)
		callback(Config, owner, record, state)
	end)
end

helpers.describe("personal file: a held settings change", function()
	helpers.it("edits the source and takes the legacy value it masks out of the override file", function()
		held({ file = source(), overrides = LEGACY }, function(Config, owner,
			record, world)
			local plan = Config.prepare_personal_metadata(owner, record, nil, "color", "#333333")
			helpers.assert_contains(plan.content, 'color = "#333333"')
			helpers.assert_eq(plan.override_path, world.path)
			helpers.assert_eq(plan.override_source.status, "ok")
			helpers.assert_eq(plan.override_source.content, LEGACY)
			helpers.assert_eq(plan.override_target.status, "ok")
			helpers.assert_true(not plan.override_target.content:find("#111111", 1, true))
			helpers.assert_contains(plan.override_target.content, "priority = 5")
			helpers.assert_eq(plan.priority_reader(nil), nil)
			helpers.assert_eq(plan.priority_reader("a"), 5)
			helpers.assert_eq(plan.priority_reader("b"), nil)
			helpers.assert_eq(plan.delay_resolver(ID, "a", {}), DEFAULT)
			helpers.assert_eq(Config.get_user_override(ID), { color = "#111111" }, "nothing is applied yet")
		end)
	end)

	helpers.it("moves an inherited file value into the source when a section changes", function()
		held({ file = source(), overrides = '[personal_ext_mine]\npriority = 9\ndelay_offset = 0.250\n'
			.. '[personal_ext_mine.a]\npriority = 5\n' }, function(Config, owner, record)
			local plan = Config.prepare_personal_metadata(owner, record, "a", "priority", 2)
			helpers.assert_contains(plan.content, "[_meta]")
			helpers.assert_contains(plan.content, "priority = 9")
			helpers.assert_contains(plan.content, "priority = 2")
			helpers.assert_true(not plan.override_target.content:find("priority", 1, true))
			helpers.assert_contains(plan.override_target.content, "delay_offset = 0.250")
			helpers.assert_nil(plan.priority_reader("a"))
		end)
		held({ file = source(), overrides = "[personal_ext_mine]\ndelay_offset = 0.250\n" },
			function(Config, owner, record)
				local plan = Config.prepare_personal_metadata(owner, record, "a", "delay", 2)
				helpers.assert_contains(plan.content, "delay = 1")
				helpers.assert_eq(plan.override_target.content:find("delay_offset", 1, true), nil)
			end)
	end)

	helpers.it("leaves an absent override file absent", function()
		held({ file = source() }, function(Config, owner, record)
			local plan = Config.prepare_personal_metadata(owner, record, "a", "priority", 2)
			helpers.assert_eq(plan.override_source, { status = "absent" })
			helpers.assert_eq(plan.override_target, { status = "absent" })
			helpers.assert_contains(plan.content, "priority = 2")
			helpers.assert_nil(plan.priority_reader("a"))
		end)
	end)

	helpers.it("prepares nothing without the held, admitted and unchanged file", function()
		held({ file = source() }, function(Config, owner, record, world)
			local function plan(who, which, field, value)
				return Config.prepare_personal_metadata(who, which, "a", field or "priority", value or 2)
			end
			helpers.assert_nil(plan({}, record))
			helpers.assert_nil(plan(owner, "record"))
			helpers.assert_nil(plan(owner, { owner = ID, admitted = false, content = CONTENT }))
			helpers.assert_nil(plan(owner, { owner = "rolls", admitted = true, content = CONTENT }))
			helpers.assert_nil(plan(owner, record, "priority", 500))
			world.current = false
			helpers.assert_nil(plan(owner, record))
			world.current = "yes"
			helpers.assert_nil(plan(owner, record))
			world.current = true
			helpers.assert_true(plan(owner, record) ~= nil)
		end)
		held({ file = source(), overrides = "[Personal_Ext_Mine]\npriority = 1\n",
			record = { legacy_name = "personal_ext_mine" } }, function(Config, owner, record)
			helpers.assert_nil(Config.prepare_personal_metadata(owner, record, nil, "priority", 2),
				"a legacy table spelled otherwise cannot be edited")
		end)
	end)
end)

helpers.describe("personal file: a held settings change, part 2", function()
	helpers.it("answers the staged effective values of the registered file", function()
		local inventory = { [ID] = { metadata = { delay = 2, color = "#222222", priority = 9, show_tooltip = false,
			section_delays = { a = 3 } } } }
		held({ file = source(), overrides = '[personal_ext_mine.a]\ncolor = "#333333"\n' },
			function(Config, owner, record, world)
				helpers.assert_nil(Config.personal_catalogue_effective(record, nil))
				world.inventory = {}
				helpers.assert_nil(Config.personal_catalogue_effective(record, nil))
				world.inventory = { [ID] = {} }
				helpers.assert_nil(Config.personal_catalogue_effective(record, nil))
				world.inventory = inventory
				local file = Config.personal_catalogue_effective(record, nil)
				helpers.assert_eq({ file.delay, file.color, file.priority, file.show_tooltip },
					{ 2, "#222222", 9, false })
				local section = Config.personal_catalogue_effective(record, "a")
				helpers.assert_eq({ section.delay, section.color }, { 3, "#333333" })
				world.current = false
				helpers.assert_nil(Config.personal_catalogue_effective(record, nil))
				world.current = true
				helpers.assert_nil(Config.personal_catalogue_effective({ owner = ID, admitted = false }, nil))
				helpers.assert_nil(Config.personal_catalogue_effective("x", nil))
				Config.release(owner)
				helpers.assert_nil(Config.personal_catalogue_effective(record, nil))
			end)
	end)

	helpers.it("defaults a registered file without metadata to the personal values", function()
		held({ file = source() }, function(Config, _, record, world)
			world.inventory = { [ID] = { metadata = {} } }
			local answer = Config.personal_catalogue_effective(record, nil)
			helpers.assert_eq({ answer.delay, answer.color, answer.priority },
				{ DEFAULT, "#1e88e5", require("hotstrings.engine.priority").source_priority(ID) })
		end)
	end)

	helpers.it("reads the candidate being adopted before it is memory", function()
		held({ file = source() }, function(Config, owner, record, world)
			world.inventory = { [ID] = { metadata = {} } }
			local during
			helpers.assert_eq(Config.adopt_scope_source(owner,
				{ status = "ok", content = '[personal_ext_mine]\ncolor = "#444444"\n' }, function()
					during = Config.personal_catalogue_effective(record, nil).color
					return false
				end), false)
			helpers.assert_eq(during, "#444444")
			helpers.assert_eq(Config.personal_catalogue_effective(record, nil).color, "#1e88e5")
		end)
	end)
end)
