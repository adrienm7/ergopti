--- tests/unit/diagnostics/ui/test_program_provider_fixtures.lua

--- ==============================================================================
--- MODULE: Native Program Provider Fixture Refusal Controls
--- DESCRIPTION:
--- Runs both program provider fixtures whole against controlled ports. A healthy
--- world publishes every case passed and exits 0; each broken answer must fail
--- its own case at its own check, exit 1, and never count as passed.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.diagnostics.program_provider_world")
local Run = require("tests.support.diagnostics.program_provider_runs")
local outcome, exit_code, fails = Run.outcome, Run.exit_code, Run.fails
local input, nth = Run.input, Run.nth

local CASES = {
	"actual_native_runtime", "exact_source_pins_before", "inventory_independent_choices",
	"literal_v1_independent_argv", "real_interpreter_symlink", "interpreter_link_retarget_is_stale",
	"replaced_script_is_stale", "proven_missing_root_is_neutral", "script_root_symlink_is_refused",
	"native_bounded_directory_loop", "native_directory_close_observation", "native_listing_failure_is_private",
	"invalid_utf8_native_name_fails_closed", "configured_route_change_is_stale",
	"no_private_diagnostics_or_execution", "exact_source_pins_after",
}
local SHIM_CASES = {
	"actual_native_runtime", "exact_source_pins_before", "real_system_shim_present",
	"fixed_system_python_shim_is_not_installed_provider", "exact_source_pins_after",
}

for _, script in ipairs({ { "fixture", CASES }, { "fixture_shim", SHIM_CASES } }) do
	helpers.describe("program provider " .. script[1] .. " healthy run", function()
		helpers.it("publishes every case passed once, in order, and exits 0", function()
			local receipt, facts, world = outcome(script[1])
			local names = {}
			for index, entry in ipairs(receipt.cases) do
				names[index] = entry.id
				helpers.assert_eq(entry.status, "passed", entry.id)
				helpers.assert_eq(facts.case_facts[index].kind, "none")
				helpers.assert_eq(facts.case_facts[index].ordinal, 0)
				helpers.assert_eq(facts.case_facts[index].case, entry.id)
			end
			helpers.assert_eq(names, script[2])
			helpers.assert_eq(receipt.counts, { passed = #script[2], failed = 0, skipped = 0 })
			helpers.assert_eq(receipt.schema, 1)
			helpers.assert_eq(receipt.contract, "macos-native-hs-program-providers")
			helpers.assert_eq(receipt.source_sha, "sha-1")
			helpers.assert_eq(receipt.nonce, "nonce-1")
			helpers.assert_eq(receipt.pid, 77)
			helpers.assert_eq(receipt.scenario, "full")
			helpers.assert_eq(receipt.source_hashes, world.input.source_hashes)
			helpers.assert_eq(receipt.scope, { inventory = true, program_execution = false,
				effective_acl_verified = false, closedir_errno_observed = false, atomic_execution_lease = false })
			helpers.assert_eq(facts.schema, 1)
			helpers.assert_eq(facts.contract, "macos-native-hs-program-provider-diagnostic-facts")
			helpers.assert_eq(facts.source_sha, "sha-1")
			helpers.assert_eq(facts.nonce, "nonce-1")
			helpers.assert_eq(facts.pid, 77)
			helpers.assert_eq(facts.scenario, "full")
			helpers.assert_eq(facts.source_hashes, world.input.diagnostic_source_hashes)
			helpers.assert_eq(facts.expected_path_equal, true)
			helpers.assert_eq(world.bound, { "limits", "program_catalogue_bytes" })
			helpers.assert_eq(exit_code(world), 0)
			helpers.assert_nil(world.files["/own/receipt.json.partial"])
			helpers.assert_nil(world.files["/own/facts.json.partial"])
			local source = "/frozen/" .. require("core.text._generated.repo_paths").ids["ergoptia.macos"]:match("^(.*/)")
			helpers.assert_eq(world.env.package.path, source .. "macos/?.lua;" .. source .. "macos/?/init.lua;"
				.. source .. "common/?.lua;" .. source .. "common/?/init.lua;kept")
			helpers.assert_eq(world.env.package.loaded["core.fs.engine.paths"].shared("a.json"),
				source .. "common/a.json")
			helpers.assert_eq(world.env.package.loaded["settings.engine.paths"].get_config_dir(), "/own/config")
		end)
	end)

	helpers.describe("program provider " .. script[1] .. " source pins and publication", function()
		for _, id in ipairs({ "exact_source_pins_before", "exact_source_pins_after" }) do
			helpers.it("refuses a changed, unreadable or unclosed source in " .. id, function()
				fails(script[1], id, 2, { input = function(_, input) input.source_hashes["one.lua"] = "other" end })
				fails(script[1], id, 1, { close = function(_, path) return path == "/frozen/one.lua" end })
				fails(script[1], id, 0, { open = function(_, path) return path == "/frozen/one.lua" end })
				fails(script[1], id, 0, { read = function(_, path) return path == "/frozen/one.lua" end })
			end)
		end

		helpers.it("keeps the receipt when only the diagnostic facts cannot be written", function()
			for _, fault in ipairs({ "open", "write", "close" }) do
				local receipt, facts = outcome(script[1], { [fault] = function(_, path)
					return path == "/own/facts.json.partial"
				end })
				helpers.assert_eq(receipt.counts.failed, 0)
				helpers.assert_nil(facts)
			end
			local receipt, facts = outcome(script[1], { rename = function(_, from)
				if from == "/own/facts.json.partial" then return false end
			end })
			helpers.assert_eq(receipt.counts.failed, 0)
			helpers.assert_nil(facts)
		end)

		helpers.it("publishes no receipt and schedules no exit when the receipt cannot be saved", function()
			local faults = {}
			for _, name in ipairs({ "open", "write", "close" }) do
				faults[#faults + 1] = { [name] = function(_, path) return path == "/own/receipt.json.partial" end }
			end
			faults[#faults + 1] = { rename = function(_, from)
				if from == "/own/receipt.json.partial" then return false end
			end }
			for _, fault in ipairs(faults) do
				local world
				local ok, detail = pcall(World.run, script[1], setmetatable({ environment = function(owner)
					world = owner
				end }, { __index = fault }))
				helpers.assert_eq(ok, false)
				if not fault.open then helpers.assert_eq(detail, "case_refused") end
				helpers.assert_nil(world.files["/own/receipt.json"])
				helpers.assert_nil(world.later)
			end
		end)
	end)
end

--- Alters one discovery answer, counted from the start of the run.
local function discovery(number, value)
	local seen = 0
	return { discover = function()
		seen = seen + 1
		if seen == number then return value end
	end }
end

--- Builds a discovery answer with one choice changed.
local function inventory(change)
	local list = {}
	for index, pair in ipairs({ { "literal été.sh", "shell" }, { "literal.bash", "bash" }, { "literal.py", "python" },
		{ "literal-tool", "executable" } }) do
		list[index] = { label = pair[1], provider = pair[2], key = "key:" .. pair[1] }
	end
	local packet = { choices = list, truncated = false }
	change(list, packet)
	return discovery(1, packet)
end

--- Changes the resolved argument vector.
local function scalar(change) return { scalar = function(_, value) change(value) end } end

local CASE_FAULTS = {
	{ "inventory_independent_choices", 6, inventory(function(list)
		list[5] = { label = "extra", provider = "shell" } end) },
	{ "inventory_independent_choices", 5, inventory(function(_, packet) packet.truncated = true end) },
	{ "inventory_independent_choices", 4, inventory(function(list) list[4].label = list[3].label end) },
	{ "inventory_independent_choices", 6, inventory(function(list) list[1].provider = "bash" end) },
	{ "inventory_independent_choices", 7, inventory(function(list) list[2].provider = "shell" end) },
	{ "inventory_independent_choices", 8, inventory(function(list) list[3].provider = "shell" end) },
	{ "inventory_independent_choices", 9, inventory(function(list) list[4].provider = "shell" end) },
	{ "literal_v1_independent_argv", 5, scalar(function(v) v.version = 2 end) },
	{ "literal_v1_independent_argv", 5, scalar(function(v) v.executable = "/bin/bash" end) },
	{ "literal_v1_independent_argv", 5, scalar(function(v) v.extra = true end) },
	{ "literal_v1_independent_argv", 6, scalar(function(v) v.arguments[9] = "more" end) },
	{ "literal_v1_independent_argv", 6, scalar(function(v) v.arguments[1] = "/elsewhere" end) },
	{ "literal_v1_independent_argv", 7, scalar(function(v) v.arguments[2] = "changed" end) },
	{ "literal_v1_independent_argv", 13, scalar(function(v) v.arguments[8] = "line next" end) },
	{ "literal_v1_independent_argv", 14, { raw = function(_, path)
		if path == "/own/config/INTERPOLATION" then return { { mode = "file" } } end end } },
	{ "real_interpreter_symlink", 0, { resolve = function(_, key) if key:find("literal.py", 1, true) then return false end end } },
	{ "interpreter_link_retarget_is_stale", 5, { rename = function(_, from)
		if from == "/own/retarget" then return false end end } },
	{ "interpreter_link_retarget_is_stale", 6, { rename = function(w, from)
		if from == "/own/retarget" then w.state.ignored = true return true end end } },
	{ "interpreter_link_retarget_is_stale", 7, { rename = function(w, from)
		if from == "/own/restore" then w.state.python = "expected" return false end end } },
	{ "interpreter_link_retarget_is_stale", 8, { invalidate = function(w)
		w.n = (w.n or 0) + 1; if w.n == 1 then return false end end } },
	{ "replaced_script_is_stale", 5, { rename = function(_, from)
		if from == "/own/replacement" then return false end end } },
	{ "replaced_script_is_stale", 6, { rename = function(_, from)
		if from == "/own/replacement" then return true end end } },
	{ "replaced_script_is_stale", 7, { invalidate = function(w)
		w.n = (w.n or 0) + 1; if w.n == 2 then return false end end } },
	{ "proven_missing_root_is_neutral", 1, { rename = function(_, _, to)
		if to == "/own/absent" then return false end end } },
	{ "proven_missing_root_is_neutral", 2, { discover = function(w)
		if w.state.scripts == "absent" then return { choices = { {} }, truncated = false } end end } },
	{ "proven_missing_root_is_neutral", 2, { discover = function(w)
		if w.state.scripts == "absent" then return { choices = {}, truncated = true } end end } },
	{ "proven_missing_root_is_neutral", 3, { rename = function(w, from)
		if from == "/own/absent" then w.state.scripts = "real" return false end end } },
	{ "proven_missing_root_is_neutral", 4, { invalidate = function(w)
		w.n = (w.n or 0) + 1; if w.n == 3 then return false end end } },
	{ "script_root_symlink_is_refused", 1, { rename = function(_, _, to)
		if to == "/own/hidden" then return false end end } },
	{ "script_root_symlink_is_refused", 2, { rename = function(w, from)
		if from == "/own/rootlink" then w.state.scripts = "link" return false end end } },
	{ "script_root_symlink_is_refused", 3, { discover = function(w)
		if w.state.scripts == "link" then return { choices = {} } end end } },
	{ "script_root_symlink_is_refused", 4, { remove = function() return false end } },
	{ "script_root_symlink_is_refused", 5, { rename = function(w, from)
		if from == "/own/hidden" then w.state.scripts = "real" return false end end } },
	{ "script_root_symlink_is_refused", 6, { invalidate = function(w)
		w.n = (w.n or 0) + 1; if w.n == 4 then return false end end } },
	{ "native_bounded_directory_loop", 1, { listing = function(_, path, limit, listing)
		if limit == 256 and path == "/own/bounded" then listing.names[256] = nil end end } },
	{ "native_bounded_directory_loop", 1, { listing = function(_, path, limit, listing)
		if limit == 256 and path == "/own/bounded" then listing.truncated = false end end } },
	{ "native_directory_close_observation", 1, { listing = function(_, _, limit, listing)
		if limit == 2 then listing.names[2] = nil end end } },
	{ "native_directory_close_observation", 1, { listing = function(_, _, limit, listing)
		if limit == 2 then listing.truncated = false end end } },
	{ "native_directory_close_observation", 65, { descriptors = function(w, names)
		w.n = (w.n or 0) + 1; if w.n > 1 then names[#names + 1] = "9" end end } },
	{ "native_listing_failure_is_private", 1, { listing = function(_, path)
		if path == "/own/none" then return { { names = {} } } end end } },
	{ "native_listing_failure_is_private", 1, { listing = function(_, path)
		if path == "/own/none" then return { nil, "/own/none: denied" } end end } },
	{ "invalid_utf8_native_name_fails_closed", 1, { discover = function(_, dir)
		if dir == "/own/invalid" then return { choices = {} } end end } },
	{ "invalid_utf8_native_name_fails_closed", 2, { invalidate = function(w)
		w.n = (w.n or 0) + 1; if w.n == 5 then return false end end } },
	{ "configured_route_change_is_stale", 1, { resolve = function(w, key)
		if w.discovered == "/own/config" and w.env.package.loaded["settings.engine.paths"].get_config_dir()
			== "/own/other" then
			-- One stale choice is enough, here the first of the list.
			if key:find(w.input.shell_name, 1, true) then return "packet-1" end
		end end } },
	{ "configured_route_change_is_stale", 2, { invalidate = function(w)
		w.n = (w.n or 0) + 1; if w.n == 6 then return false end end } },
	{ "real_interpreter_symlink", 5, { resolve = function(w, key)
		if key:find("literal.py", 1, true) and w.state.python == "expected" then
			w.sealed[#w.sealed + 1] = { executable = "/other", arguments = { "/own/config/scripts/literal.py" } }
			return "packet-" .. #w.sealed
		end end } },
	{ "real_interpreter_symlink", 5, { resolve = function(w, key)
		if key:find("literal.py", 1, true) and w.state.python == "expected" then
			w.sealed[#w.sealed + 1] = { executable = "/own/bin/python3",
				arguments = { "/own/config/scripts/literal.py", "--more" } }
			return "packet-" .. #w.sealed
		end end } },
	{ "native_directory_close_observation", 0, { listing = function(w, _, limit)
		if limit == 256 then
			w.n = (w.n or 0) + 1
			if w.n == 2 then return { nil, "listing_refused" } end
		end end } },
	{ "no_private_diagnostics_or_execution", 1, { create = function(_, logger) logger.warn("private path") end } },
	{ "no_private_diagnostics_or_execution", 1, { descriptors = function(w) w.env.hs.fs = {} end } },
	{ "no_private_diagnostics_or_execution", 2, { raw = function(w, path)
		if path ~= "/own/config/INTERPOLATION" then return nil end
		w.n = (w.n or 0) + 1; if w.n == 2 then return { { mode = "file" } } end end } },
}

helpers.describe("program provider fixture cases refuse a wrong answer", function()
	for index, case in ipairs(CASE_FAULTS) do
		helpers.it(index .. " " .. case[1] .. " check " .. case[2], function()
			fails("fixture", case[1], case[2], case[3])
		end)
	end

	helpers.it("accepts an invalid name the file system itself rejected only with an empty list", function()
		local rejected = input(function(i) i.invalid_native_name_rejected = true end)
		helpers.assert_eq(outcome("fixture", rejected).counts.failed, 0)
		rejected.discover = function(_, dir)
			if dir == "/own/invalid" then return { choices = { {} } } end
		end
		fails("fixture", "invalid_utf8_native_name_fails_closed", 1, rejected)
	end)

	helpers.it("tells which interpreter facts were observed", function()
		local _, facts = outcome("fixture")
		helpers.assert_eq(facts.interpreter, { resolved_scalar_observed = true, interpreter_equal = true,
			argv_count_equal = true, script_argument_equal = true })
		local function resolved(value)
			return { resolve = function(world, key)
				if key:find("literal.py", 1, true) and world.state.python == "expected" then
					world.sealed[#world.sealed + 1] = value
					return "packet-" .. #world.sealed
				end
			end }
		end
		local _, wrong = fails("fixture", "real_interpreter_symlink", 5,
			resolved({ executable = "/other", arguments = { "/x", "/y" } }))
		helpers.assert_eq(wrong.interpreter, { resolved_scalar_observed = true, interpreter_equal = false,
			argv_count_equal = false, script_argument_equal = false })
		local _, flat = fails("fixture", "real_interpreter_symlink", 0,
			resolved({ executable = "/own/bin/python3", arguments = 7 }))
		helpers.assert_eq(flat.interpreter.argv_count_equal, false)
		helpers.assert_eq(flat.interpreter.script_argument_equal, false)
		fails("fixture", "real_interpreter_symlink", 6,
			resolved({ executable = "/own/bin/python3", arguments = { "/other/literal.py" } }))
		local _, number = fails("fixture", "real_interpreter_symlink", 0, { resolve = function(world, key)
			if key:find("literal.py", 1, true) and world.state.python == "expected" then return 7 end
		end })
		helpers.assert_eq(number.interpreter.resolved_scalar_observed, false)
	end)

	helpers.it("resolves with arguments a shell would rewrite", function()
		local seen
		outcome("fixture", { scalar = function(_, value) seen = seen or value.arguments end })
		helpers.assert_eq({ table.unpack(seen, 2) }, { "", "日本", "e\204\129", "%PATH%", "'\"`",
			"$(touch INTERPOLATION)", "line\nnext" })
	end)

	helpers.it("claims no interpreter fact when the resolution never answered", function()
		local _, facts = fails("fixture", "real_interpreter_symlink", 0, { resolve = function(_, key)
			if key:find("literal.py", 1, true) then error("native resolution refused") end
		end })
		helpers.assert_eq(facts.interpreter, { resolved_scalar_observed = false, interpreter_equal = false,
			argv_count_equal = false, script_argument_equal = false })
	end)

	helpers.it("records a changed search path without failing a case", function()
		local receipt, facts = outcome("fixture", { path = function() return "/elsewhere" end })
		helpers.assert_eq(receipt.counts.failed, 0)
		helpers.assert_eq(facts.expected_path_equal, false)
	end)
end)

local SHIM_FAULTS = {
	{ "actual_native_runtime", 1, { environment = function(w) w.env._VERSION = "Lua 5.3" end } },
	{ "actual_native_runtime", 1, { environment = function(w)
		local inner = w.env.hs.fs.attributes; w.env.hs.fs.attributes = function(p) return inner(p) end end } },
	{ "actual_native_runtime", 2, { screen = function() return true end } },
	{ "actual_native_runtime", 2, { environment = function(w) w.env.io = { open = w.env.io.open }
		setmetatable(w.env.io, { __index = function() return nil end }) end,
		screen = function(w) w.env.io.open = function() end return false end } },
	{ "real_system_shim_present", 1, { attributes = function(_, path)
		if path == "/usr/bin/python3" then return { mode = "link", permissions = "rwx" } end end } },
	{ "real_system_shim_present", 1, { attributes = function(_, path)
		if path == "/usr/bin/python3" then return { mode = "file", permissions = "rw-" } end end } },
	{ "real_system_shim_present", 0, { attributes = function(_, path)
		if path == "/usr/bin/python3" then return false end end } },
	{ "real_system_shim_present", 2, { path = function() return "/own/bin" end } },
	{ "fixed_system_python_shim_is_not_installed_provider", 1, discovery(1, { choices = {},
		providers = { { id = "python", available = true } } }) },
	{ "fixed_system_python_shim_is_not_installed_provider", 1, discovery(1, { choices = { {}, {}, {} },
		providers = {} }) },
	{ "fixed_system_python_shim_is_not_installed_provider", 2, discovery(1, { choices = { {} },
		providers = { { id = "python", available = false } } }) },
	{ "fixed_system_python_shim_is_not_installed_provider", 6, discovery(1, { choices = {
		{ label = "a" }, { label = "b" }, { label = "literal.py" } },
		providers = { { id = "python", available = false } } }) },
	{ "fixed_system_python_shim_is_not_installed_provider", 6, {
		create = function(_, logger) logger.warn("private path") end } },
	{ "fixed_system_python_shim_is_not_installed_provider", 7, { invalidate = function() return false end } },
}

helpers.describe("program provider shim fixture refuses a wrong answer", function()
	helpers.it("accepts a system shim whose only permission listed is execution", function()
		local receipt = outcome("fixture_shim", { attributes = function(_, path)
			if path == "/usr/bin/python3" then return { mode = "file", permissions = "x--------" } end end })
		helpers.assert_eq(receipt.counts.failed, 0)
	end)

	helpers.it("claims no interpreter it never resolved", function()
		local _, facts = outcome("fixture_shim")
		helpers.assert_eq(facts.interpreter, { resolved_scalar_observed = false, interpreter_equal = false,
			argv_count_equal = false, script_argument_equal = false })
	end)

	for index, case in ipairs(SHIM_FAULTS) do
		helpers.it(index .. " " .. case[1] .. " check " .. case[2], function()
			fails("fixture_shim", case[1], case[2], case[3])
		end)
	end
end)
