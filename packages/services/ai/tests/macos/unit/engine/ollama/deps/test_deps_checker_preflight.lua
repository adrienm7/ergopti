--- tests/unit/ai/engine/ollama/deps/test_deps_checker_preflight.lua

--- ==============================================================================
--- MODULE: Ollama Dependency Checker Preflight
--- DESCRIPTION:
--- What a check decides before it starts any process: where the project root
--- is, which script must exist, and how a check that cannot go further settles
--- its state and its callers.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.ai.ollama.ollama_deps_fixture")

-- Where the module sits below its project tree, from its name.
local TAIL = F.DRIVER_REL .. "/" .. ("ai.engine.ollama.deps_checker"):gsub("%.", "/") .. ".lua"

--- Compiles the checker under a chosen chunk name, as if it lived there.
--- @param chunkname string
--- @return table checker
local function checker_at(chunkname)
	local path = assert(package.searchpath("ai.engine.ollama.deps_checker", package.path))
	local file = assert(io.open(path, "rb"))
	local source = file:read("*a")
	file:close()
	return assert(load(source, chunkname))()
end

helpers.describe("Ollama checker project root", function()
	helpers.it("runs the script found under the root that holds the module", function()
		F.run({}, function(state)
			local checker = checker_at("@/clone/dir" .. TAIL)
			helpers.assert_true(checker.check_and_install_deps(nil))
			helpers.assert_eq(state.stats, {
				{ "/clone/dir", "mode" },
				{ "/clone/dir" .. F.DRIVER_REL .. "/ai/engine/ensure-ollama-deps.sh", "mode" },
			})
			helpers.assert_eq(state.tasks[1].args[4],
				"/clone/dir" .. F.DRIVER_REL .. "/ai/engine/ensure-ollama-deps.sh")
		end)
	end)

	helpers.it("reads a chunk name that carries no file marker as it is", function()
		F.run({}, function(state)
			local checker = checker_at("/clone/dir" .. TAIL)
			helpers.assert_true(checker.check_and_install_deps(nil))
			helpers.assert_eq(state.stats[1], { "/clone/dir", "mode" })
		end)
	end)

	local unusable = {
		{ name = "the module lies outside a project tree", chunk = "@/elsewhere/deps_checker.lua" },
		{ name = "the root would be the empty string", chunk = "@" .. TAIL },
		{ name = "the root is absent from disk", chunk = "@/gone" .. TAIL, missing = { ["/gone"] = true } },
	}
	for _, case in ipairs(unusable) do
		helpers.it("fails the check when " .. case.name, function()
			F.run({ missing_files = case.missing or {} }, function(state)
				local checker = checker_at(case.chunk)
				local done, verdicts = F.completion()
				helpers.assert_eq(checker.check_and_install_deps(done), false)
				helpers.assert_eq(verdicts, { false })
				helpers.assert_eq(checker.get_state(), "failed")
				helpers.assert_eq(checker.get_failure_message(), "Project root introuvable.")
				helpers.assert_true(F.logged(state, "error", "Cannot locate the project root"))
				helpers.assert_eq(#state.tasks, 0)
			end)
		end)
	end
end)

local SCRIPT = F.DRIVER .. "/ai/engine/ensure-ollama-deps.sh"

helpers.describe("Ollama checker script preflight", function()
	helpers.it("fails without starting anything when the script is absent", function()
		F.run({ missing_files = { [SCRIPT] = true } }, function(state, checker)
			local done, verdicts = F.completion()
			helpers.assert_eq(checker.check_and_install_deps(done), false)
			helpers.assert_eq(verdicts, { false })
			helpers.assert_eq(checker.get_state(), "failed")
			helpers.assert_eq(checker.get_failure_message(), "Script ensure-ollama-deps.sh introuvable.")
			helpers.assert_true(F.logged(state, "error", SCRIPT))
			helpers.assert_eq(#state.tasks, 0)
		end)
	end)

	helpers.it("lets a later check run after a refused one", function()
		F.run({ missing_files = { [SCRIPT] = true } }, function(state, checker)
			helpers.assert_eq(checker.check_and_install_deps(nil), false)
			state.missing_files = {}
			helpers.assert_true(checker.check_and_install_deps(nil))
			helpers.assert_eq(#state.tasks, 1)
		end)
	end)

	helpers.it("delivers each refused caller once, not again on the next check", function()
		F.run({ missing_files = { [SCRIPT] = true } }, function(_, checker)
			local done, verdicts = F.completion()
			checker.check_and_install_deps(done)
			checker.check_and_install_deps(nil)
			helpers.assert_eq(verdicts, { false })
		end)
	end)

	helpers.it("publishes nothing when a pause supersedes the preflight, and stays usable", function()
		F.run({ missing_files = { [SCRIPT] = true } }, function(state, checker)
			local stat = hs.fs.attributes
			hs.fs.attributes = function(path, attribute)
				if path == SCRIPT then
					state.paused = true
					state.owner.pause()
				end
				return stat(path, attribute)
			end
			local done, verdicts = F.completion()
			helpers.assert_eq(checker.check_and_install_deps(done), false)
			helpers.assert_eq(verdicts, { false })
			helpers.assert_eq(checker.get_state(), "pending")
			helpers.assert_eq(checker.get_failure_message(), nil)
			state.paused = false
			hs.fs.attributes = stat
			state.missing_files = {}
			helpers.assert_true(checker.check_and_install_deps(nil))
		end)
	end)
end)

helpers.describe("Ollama checker preflight admission", function()
	helpers.it("starts nothing when a pause arrives during the runtime lookup", function()
		F.run(nil, function(state, checker)
			local binary = package.loaded["ai.engine.ollama.binary"]
			local resolve = binary.resolve
			binary.resolve = function()
				state.paused = true
				return resolve()
			end
			local done, verdicts = F.completion()
			helpers.assert_eq(checker.check_and_install_deps(done), false)
			helpers.assert_eq(verdicts, { false })
			helpers.assert_eq(state.wrapper_label, nil)
			helpers.assert_eq(#state.tasks, 0)
			helpers.assert_eq(checker.get_state(), "pending")
			state.paused, binary.resolve = false, resolve
			helpers.assert_true(checker.check_and_install_deps(nil))
		end)
	end)

	helpers.it("refuses every check and queues no caller while paused", function()
		F.run({}, function(state, checker)
			state.paused = true
			local done, verdicts = F.completion()
			helpers.assert_eq(checker.check_and_install_deps(done), false)
			helpers.assert_eq(verdicts, {})
			helpers.assert_eq(checker.get_state(), "pending")
			helpers.assert_eq(#state.tasks, 0)
			helpers.assert_true(F.logged(state, "debug", "rejected by pause admission"))
		end)
	end)

	helpers.it("refuses a check while the initial one still holds the intent", function()
		F.run({}, function(state, checker)
			helpers.assert_true(checker.schedule_initial_check())
			local done, verdicts = F.completion()
			helpers.assert_eq(checker.check_and_install_deps(done), false)
			helpers.assert_eq(verdicts, {})
			helpers.assert_eq(#state.tasks, 0)
			helpers.assert_true(F.logged(state, "debug", "intent acquisition refused"))
		end)
	end)
end)

helpers.describe("Ollama checker without an installed runtime", function()
	local absent = { nil, "no runtime", nil }

	helpers.it("settles missing, downloads nothing and tells its caller", function()
		F.run({ resolve = absent }, function(state, checker)
			local done, verdicts = F.completion()
			helpers.assert_eq(checker.check_and_install_deps(done), true)
			helpers.assert_eq(verdicts, { false })
			helpers.assert_eq(checker.get_state(), "missing")
			helpers.assert_true(checker.is_missing())
			helpers.assert_eq(checker.is_ready(), false)
			helpers.assert_eq(checker.is_pending(), false)
			helpers.assert_eq(checker.has_failed(), false)
			helpers.assert_eq(checker.get_failure_message(), "ollama.runtime_missing_body")
			helpers.assert_eq(#state.tasks, 0)
			helpers.assert_eq(F.writes(state), "")
			helpers.assert_true(F.logged(state, "warn", "no runtime"))
			helpers.assert_true(F.logged(state, "success", "without an install"))
		end)
	end)

	helpers.it("accepts a second check after a missing verdict", function()
		F.run({ resolve = absent }, function(state, checker)
			helpers.assert_true(checker.check_and_install_deps(nil))
			state.resolve = { F.RESOLVED_BIN, nil, "native_managed" }
			helpers.assert_true(checker.check_and_install_deps(nil))
			helpers.assert_eq(#state.tasks, 1)
		end)
	end)

	helpers.it("leaves the state alone when a pause supersedes the lookup", function()
		F.run({ resolve = absent }, function(state, checker)
			package.loaded["ai.engine.ollama.binary"].resolve = function()
				state.paused = true
				state.owner.pause()
				return nil, "no runtime"
			end
			local done, verdicts = F.completion()
			helpers.assert_eq(checker.check_and_install_deps(done), true)
			helpers.assert_eq(verdicts, { false })
			helpers.assert_eq(checker.get_state(), "pending")
			helpers.assert_eq(checker.get_failure_message(), nil)
			state.paused = false
			helpers.assert_true(checker.schedule_initial_check())
			helpers.assert_true(F.live_timer(state, 0) ~= nil)
		end)
	end)
end)
