--- tests/unit/ai/engine/ollama/deps/test_deps_checker_own_path.lua

--- ==============================================================================
--- MODULE: Ollama Dependency Checker's Own Path
--- DESCRIPTION:
--- The checker finds the project from the path Lua gives its own file, and
--- refuses a path outside a project instead of guessing one.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.ai.ollama.ollama_deps_fixture")

local MODULE = "ai.engine.ollama.deps_checker"
-- The file of that module under the driver folder.
local MODULE_FILE = MODULE:gsub("%.", "/") .. ".lua"

--- Runs one check of the checker loaded from its real file, Lua naming that
--- file `named` meanwhile.
--- @param named string|nil Source name, nil for the real one.
--- @param body function Receives (state, accepted, checker).
local function checked(named, body)
	F.run({ keep_root = true }, function(state)
		local checker = assert(loadfile(helpers.driver_root() .. MODULE_FILE))()
		local getinfo = debug.getinfo
		if named then
			debug.getinfo = function(level, what)
				if level == 1 and what == "S" then return { source = named } end
				return getinfo(level, what)
			end
		end
		local ok, accepted = pcall(checker.check_and_install_deps, nil)
		debug.getinfo = getinfo
		if not ok then error(accepted, 0) end
		body(state, accepted, checker)
	end)
end

helpers.describe("Ollama checker's own path", function()
	helpers.it("names the project that holds the driver", function()
		checked(nil, function(state, accepted)
			helpers.assert_eq(accepted, true)
			local root = helpers.driver_root():sub(1, -#F.DRIVER_REL - 2)
			helpers.assert_eq(state.stats[1], { root, "mode" })
			helpers.assert_eq(state.tasks[1].args[4]:sub(1, #root + 1), root .. "/")
		end)
	end)

	helpers.it("is read with or without the file marker", function()
		for _, marker in ipairs({ "@", "" }) do
			checked(marker .. "/clone" .. F.DRIVER_REL .. "/" .. MODULE_FILE, function(state, accepted)
				helpers.assert_eq(accepted, true)
				helpers.assert_eq(state.stats[1], { "/clone", "mode" })
			end)
		end
	end)

	helpers.it("refuses a path outside a project, and one without a project folder", function()
		for _, named in ipairs({ "@/elsewhere/deps_checker.lua", "@" .. F.DRIVER_REL .. "/" .. MODULE_FILE }) do
			checked(named, function(state, accepted, checker)
				helpers.assert_eq(accepted, false)
				helpers.assert_eq(checker.get_failure_message(), "Project root introuvable.")
				helpers.assert_eq(#state.tasks, 0)
			end)
		end
	end)
end)
