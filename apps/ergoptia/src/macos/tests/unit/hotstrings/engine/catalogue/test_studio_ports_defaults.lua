--- tests/unit/hotstrings/engine/catalogue/test_studio_ports_defaults.lua

--- ==============================================================================
--- MODULE: Studio Hotstrings Ports, the Driver's Own Modules
--- DESCRIPTION:
--- What the Studio page reads when no port is replaced: the expander's gates,
--- terminators and cascade bound, the personal files that exist and were adopted,
--- and the shared read's answer handed to the caller.
--- ==============================================================================

local helpers = require("tests.helpers")

local NAME = "hotstrings.engine.catalogue.studio_ports"

local function with_ports(callback)
	local world = { group = true, section = true, main = "/u/personal.toml", status = "present", adopted = {} }
	helpers.with_fresh_modules({ NAME, "hotstrings.engine.expander",
		"hotstrings.engine.catalogue.personal_hotstrings", "settings.engine.paths", "core.text.engine.toml.reader",
		"core.fs.adapters.file_system", "hotstrings.engine.studio_hotstrings" }, function()
		package.loaded["hotstrings.engine.expander"] = {
			PERSONAL_GROUP_NAME = "mine",
			is_group_enabled = function(group) world.asked_group = group; return world.group end,
			is_section_enabled = function(group, section) world.asked = { group, section }; return world.section end,
			get_terminator_defs = function() return "defs" end,
			is_terminator_enabled = function(key) return "enabled:" .. key end,
			is_terminator_consume = function(key) return "consume:" .. key end,
			get_cascade_max_arrows = function() return 7 end,
		}
		package.loaded["hotstrings.engine.catalogue.personal_hotstrings"] = {
			adoptions = function() return world.adopted end,
		}
		package.loaded["settings.engine.paths"] = {
			get = function(name) helpers.assert_eq(name, "PersonalTomlPath"); return world.main end,
		}
		package.loaded["core.text.engine.toml.reader"] = {
			parse = function(path) return "parsed:" .. path, true end,
		}
		package.loaded["core.fs.adapters.file_system"] = {
			path_status = function(path) world.probed = path; return world.status end,
		}
		package.loaded["hotstrings.engine.studio_hotstrings"] = {
			read = function(sections, ports) return true, { sections = sections, ports = ports } end,
		}
		callback(require(NAME), world)
	end)
end

helpers.describe("Studio ports over the driver's modules", function()
	helpers.it("counts a section only when both its group and itself are on", function()
		with_ports(function(Ports, world)
			local enabled = Ports.ports().section_enabled
			helpers.assert_eq(enabled("g", "s"), true)
			helpers.assert_eq(world.asked_group, "g")
			helpers.assert_eq(world.asked, { "g", "s" })
			world.section = false
			helpers.assert_eq(enabled("g", "s"), false)
			world.section, world.group = true, false
			helpers.assert_eq(enabled("g", "s"), false)
			world.group, world.section = "yes", true
			helpers.assert_eq(enabled("g", "s"), false)
			world.group, world.section = true, "yes"
			helpers.assert_eq(enabled("g", "s"), false)
		end)
	end)

	helpers.it("lists the main personal file when it exists, then the adopted ones", function()
		with_ports(function(Ports, world)
			world.adopted = { { owner = "o1", path = "/u/a.toml" }, { owner = "o2" }, { path = "/u/b.toml" },
				{ owner = "o3", path = "/u/c.toml" } }
			helpers.assert_eq(Ports.ports().personal_sources(), {
				{ group = "mine", path = "/u/personal.toml" }, { group = "o1", path = "/u/a.toml" },
				{ group = "o3", path = "/u/c.toml" },
			})
			helpers.assert_eq(world.probed, "/u/personal.toml")
			world.status, world.adopted = "absent", {}
			helpers.assert_eq(Ports.ports().personal_sources(), {})
			world.status = "unknown"
			helpers.assert_eq(#Ports.ports().personal_sources(), 1)
			world.status, world.main = "present", nil
			helpers.assert_eq(Ports.ports().personal_sources(), {})
		end)
	end)

	helpers.it("hands over the reader, the end characters and the cascade bound", function()
		with_ports(function(Ports)
			local ports = Ports.ports()
			helpers.assert_eq(ports.parse("/x"), "parsed:/x")
			helpers.assert_eq(ports.terminators.defs(), "defs")
			helpers.assert_eq(ports.terminators.enabled("a"), "enabled:a")
			helpers.assert_eq(ports.terminators.consume("b"), "consume:b")
			helpers.assert_eq(ports.cascade_max_arrows(), 7)
		end)
	end)

	helpers.it("answers the caller with the shared read's result", function()
		with_ports(function(Ports)
			local got
			Ports.read({ "a" }, function(ok, answer) got = { ok = ok, answer = answer } end)
			helpers.assert_eq(got.ok, true)
			helpers.assert_eq(got.answer.sections, { "a" })
			helpers.assert_eq(got.answer.ports.cascade_max_arrows(), 7)
		end)
	end)
end)
