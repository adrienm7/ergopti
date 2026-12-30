--- tests/unit/diagnostics/adapters/field_probe_ports/test_field_probe_ports_checks_behaviour.lua

--- ==============================================================================
--- MODULE: Field Run Probe Ports Check Environments
--- DESCRIPTION:
--- The boot, FIFO, local server and layout rows environments of the field probe
--- ports.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.diagnostics.field_probe_ports_world")

local with_ports = World.with_ports





-- =====================================
-- =====================================
-- ======= 1/ Check environments =======
-- =====================================
-- =====================================

helpers.describe("field probe ports: check environments", function()
	helpers.it("reports the boot with its three slowest stages", function()
		with_ports({ modules = { ["core.logger.engine.boot_profiler"] = {
			boot_complete_ms = function() return 900 end,
			boot_cpu_ms = function() return 300 end,
			slowest_stages = function(count) return { count } end,
		} } }, function(ports)
			helpers.assert_eq(ports.boot_facts(), { complete_ms = 900, cpu_ms = 300, slowest = { 3 } })
		end)
	end)

	helpers.it("places the FIFO folder under TMPDIR and forwards each file call", function()
		for _, case in ipairs({ { "/var/t//", "/var/t" }, { false, "/tmp" } }) do
			local calls = {}
			local followed = function() end
			local exists = function() end
			with_ports({ env = { TMPDIR = case[1] }, modules = { ["core.fs.adapters.file_system"] = {
				followed_mode = followed,
				exists = exists,
				append_reporting = function(path, content) calls[#calls + 1] = { "append", path, content }; return 1 end,
				write_reporting = function(path, content) calls[#calls + 1] = { "write", path, content }; return 2 end,
			} } }, function(ports)
				local fifo = ports.fifo()
				helpers.assert_eq(fifo.dir, case[2] .. "/" .. World.brand:lower() .. "-field-fifo-4321")
				helpers.assert_true(fifo.mode == followed)
				helpers.assert_true(fifo.exists == exists)
				helpers.assert_eq(fifo.append("p", "a"), 1)
				helpers.assert_eq(fifo.write("q", "b"), 2)
			end)
			helpers.assert_eq(calls, { { "append", "p", "a" }, { "write", "q", "b" } })
		end
	end)

	helpers.it("reports the local server catalogue the driver loaded", function()
		with_ports({ modules = { ["ai.engine.local_servers.local_servers"] = {
			ORDER = { "a" }, DISCOVERY = { a = 1 }, config_catalogue_published = function() return true end,
		} } }, function(ports)
			helpers.assert_eq(ports.local_server_catalogue(),
				{ order = { "a" }, discovery = { a = 1 }, published = true })
		end)
	end)

	helpers.it("answers one detection sweep exactly once", function()
		local cases = {
			{ started = true, calls = 2, expected = { { "views" } } },
			{ started = false, calls = 0, expected = { {} } },
			{ started = "yes", calls = 0, expected = { {} } },
			{ started = false, calls = 1, expected = { { "views" } } },
	
		}
		for _, case in ipairs(cases) do
			local answers = {}
			with_ports({ modules = { ["ai.engine.api.remote"] = {
				detect_local_servers = function(done)
					for _ = 1, case.calls do done() end
					return case.started
				end,
				local_server_views = function() return "views" end,
			} } }, function(ports)
				ports.local_servers_detect(function(views) answers[#answers + 1] = { views } end)
			end)
			helpers.assert_eq(answers, case.expected)
		end
	end)

	helpers.it("ignores a sweep that reports after it was refused", function()
		local late
		local answers = {}
		with_ports({ modules = { ["ai.engine.api.remote"] = {
			detect_local_servers = function(done) late = done; return false end,
			local_server_views = function() return "views" end,
		} } }, function(ports)
			ports.local_servers_detect(function(views) answers[#answers + 1] = { views } end)
			late()
		end)
		helpers.assert_eq(answers, { {} })
	end)
end)

--- The owners of the layout rows environment.
local function rows_world(script)
	local calls = {}
	local deps = { keycodes_table = script.keycodes, exists = function() end }
	return { modules = {
		["layouts.engine.registry.rows_build"] = {
			default_deps = function(options) calls.options = options; return deps end,
			replace = function(...) calls.replace = { ... }; return "replaced" end,
			retire_all = function(...) calls.retire = { ... }; return "retired" end,
		},
		["layouts.engine.input_sources"] = {
			read_sources_state_async = function() end,
			set_input_source_async = function(name, id, done)
				calls.select = { name, id }
				done(true, "ignored", "why")
				return "pending"
			end,
		},
		["layouts.engine.registry.registry"] = { shipped_layout = function(id)
			calls.shipped = id
			if script.missing then return nil, "not shipped" end
			return { text = "TEXT", entry = { keycode_convention = "iso" } }
		end },
		["settings.engine.paths"] = { get_config_dir = function() return "/cfg/" end },
	} }, calls, deps
end

helpers.describe("field probe ports: layout rows environment", function()
	helpers.it("builds from the shipped Ergo-L layout through its own names and record", function()
		local world, calls, deps = rows_world({ keycodes = {} })
		with_ports(world, function(ports)
			local env, err = ports.layout_rows_env()
			helpers.assert_nil(err)
			local name = World.brand .. " Field Rows"
			helpers.assert_eq(env.source, { id = "ergol", keyboard_name = name, text = "TEXT", convention = "iso" })
			helpers.assert_true(env.exists == deps.exists)
			helpers.assert_true(env.sources_state
				== package.loaded["layouts.engine.input_sources"].read_sources_state_async)
			local done = function() end
			helpers.assert_eq(env.replace("s", "r", done), "replaced")
			helpers.assert_eq(env.retire_all(done), "retired")
			helpers.assert_true(calls.replace[1] == "s" and calls.replace[2] == "r" and calls.replace[3] == done
				and calls.replace[4] == deps)
			helpers.assert_true(calls.retire[1] == done and calls.retire[2] == deps)
			local selected
			helpers.assert_eq(env.select_id("src", function(...) selected = { ... } end), "pending")
			helpers.assert_eq(selected, { true, "why" })
		end)
		helpers.assert_eq(calls.shipped, "ergol")
		helpers.assert_eq(calls.options,
			{ file_prefix = World.brand .. "FieldRows-", record_path = "/cfg/layouts/field_rows_builds.json" })
		helpers.assert_eq(calls.select[2], "src")
		helpers.assert_nil(calls.select[1])
	end)

	helpers.it("answers why it cannot build", function()
		with_ports((rows_world({ missing = true })), function(ports)
			helpers.assert_eq({ ports.layout_rows_env() }, { nil, "not shipped" })
		end)
		with_ports((rows_world({})), function(ports)
			helpers.assert_eq({ ports.layout_rows_env() }, { nil, "the keycode table is unreadable" })
		end)
	end)
end)
