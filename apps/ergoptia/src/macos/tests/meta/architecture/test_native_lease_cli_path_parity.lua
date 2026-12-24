--- tests/meta/architecture/test_native_lease_cli_path_parity.lua

--- ==============================================================================
--- MODULE: Native Lease CLI Path Parity Guard
--- DESCRIPTION:
--- Keeps Lua's one Karabiner CLI endpoint, the tool of Ergopti's own runtime,
--- inside the signed Swift guardian's strict executable allowlist. A drift would
--- leave every generated rule inert or, if broadened, could admit a process
--- family of the user's own Karabiner. The launcher's second endpoint, the
--- official application's tool, is only for the record a guardian of an older
--- build left behind; Lua never names it.
--- ==============================================================================

local helpers = require("tests.helpers")





-- ==========================================
-- ==========================================
-- ======= 1/ Cross-Language Contract =======
-- ==========================================
-- ==========================================

helpers.describe("native Karabiner lease uses the canonical CLI only", function()
	helpers.it("admits the owned runtime's tool byte-for-byte and nothing else of that runtime", function()
		package.loaded["keyboard.adapters.karabiner.ke_paths"] = nil
		local paths = require("keyboard.adapters.karabiner.ke_paths")
		local file = assert(io.open(helpers.driver_root()
			.. "/launcher/Sources/ErgoptiPlus/RemapLeaseWorker.swift", "r"))
		local source = file:read("*a")
		file:close()

		helpers.assert_eq(paths.CLI, paths.OWNED.CLI)
		-- Swift spells the runtime's system folder through its constant (LauncherConstants.swift, the application's
		-- name, as AppDirs' macos_system_folder_name); everything else of the path is byte-for-byte the Lua one.
		local folder = "/Library/Application Support/"
			.. require("core.fs.engine.app_dirs").owned_runtime.macos_system_folder_name .. "/"
		helpers.assert_eq(paths.OWNED.CLI:sub(1, #folder), folder)
		local swift_cli = "/Library/Application Support/\\(kOwnedRuntimeSystemFolderName)/" .. paths.OWNED.CLI:sub(#folder + 1)
		helpers.assert_true(source:find('"' .. swift_cli .. '"', 1, true) ~= nil,
			"Swift must accept the exact owned CLI the Lua owner selects")
		-- The lease's only child executable is a command line tool: the runtime's
		-- Core and Console must never be named by the Swift allowlist.
		helpers.assert_true(source:find(paths.OWNED.CORE_SERVICE, 1, true) == nil)
		helpers.assert_true(source:find(paths.OWNED.CONSOLE, 1, true) == nil)
		local endpoints = 0
		for literal in source:gmatch('kOwnedKarabinerCLIPath%s*=%s*"([^"]+)"') do
			endpoints = endpoints + 1
			helpers.assert_eq(literal, swift_cli)
		end
		helpers.assert_eq(endpoints, 1, "the owned endpoint is declared exactly once in Swift")
	end)

	helpers.it("passes the endpoint through the one launcher argument, from the path owner alone", function()
		package.loaded["keyboard.adapters.karabiner.ke_paths"] = nil
		local paths = require("keyboard.adapters.karabiner.ke_paths")
		local controller = assert(helpers.read_module_source("keyboard.adapters.karabiner.lease_controller"))
		-- Both spawn sites pass the path owner's tool and add no endpoint of
		-- their own, so the Swift allowlist is the only second spelling.
		local _, spawns = controller:gsub("KePaths%.CLI", "")
		helpers.assert_eq(spawns, 2, "the worker and the revoker are the only lease CLI consumers")
		helpers.assert_true(controller:find("ergoptia_remap_cli", 1, true) == nil)
		helpers.assert_eq(paths.CLI, paths.OWNED.CLI)
		package.loaded["keyboard.adapters.karabiner.ke_paths"] = nil
	end)

	helpers.it("does not confuse the CLI with any shared process family", function()
		local cli = require("keyboard.adapters.karabiner.ke_paths").CLI:lower()
		local basename = cli:match("([^/]+)$")
		helpers.assert_eq(basename, "ergoptia_remap_cli",
			"the only child executable must be the owned runtime's command line tool")
		for _, forbidden in ipairs({
			"karabiner-elements",
			"core-service",
			"console_user_server",
			"karabiner_grabber",
			"session_monitor",
			"observer",
			"virtualhid",
		}) do
			helpers.assert_true(basename:find(forbidden, 1, true) == nil,
				"the CLI endpoint must not name shared family " .. forbidden)
		end
	end)
end)
