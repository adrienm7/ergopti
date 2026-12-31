--- tests/unit/layouts/engine/registry/test_system_install_outcomes.lua

--- ==============================================================================
--- MODULE: Layout Install For All Users, Declared Map And Outcomes (Linux)
--- DESCRIPTION:
--- test_system_install.lua replays the install through the registry. These
--- cases ask the module itself: which variant and form each registry id gives
--- the root script, how the child is bounded, and the exact detail each failure
--- hands the page, which is all a user has to understand a refused install.
--- ==============================================================================

local helpers = require("tests.helpers")
local SystemInstall = require("layouts.engine.registry.system_install")

local SCRIPT = "/pkg/xkb_system/xkb_installation/install.sh"
local PYTHON = "/data/python3"
local CODES = { python = "code_python", pkexec_missing = "code_pkexec", auth_cancelled = "code_auth",
	system_install = "code_install" }
local CLEAN = { exit_code = 0, stdout = "METHOD=clean\n", stderr = "" }
local OK_RUN = { exit_code = 0, stdout = "", stderr = "" }

--- Runs one install over scripted children.
--- @param answers table The result of each child, in order.
--- @param python function|nil The Python collaborator; an installed one by default.
--- @return table outcome The arguments of the single done call.
--- @return table runs The options of each child started.
local function outcome_of(answers, python)
	local runs, outcomes, answered = {}, {}, 0
	SystemInstall.run({
		system_installer = SCRIPT,
		python = python or function(callback) callback(true, PYTHON) end,
		run = function(_, _, options, callback)
			runs[#runs + 1] = options
			answered = answered + 1
			callback(assert(answers[answered], "unexpected child"))
			return true
		end,
	}, SystemInstall.LAYOUTS.ergopti, CODES, function(...) outcomes[#outcomes + 1] = { ... } end)
	helpers.assert_eq(#outcomes, 1, "the outcome is delivered exactly once")
	return outcomes[1], runs
end

local function declared_layouts()
	helpers.it("asks install.sh for the variant and the form each layout names", function()
		-- Sorted: the base layout, its ANSI form, the plus layout, its ANSI form.
		local base, base_ansi, plus, plus_ansi = (table.unpack or unpack)(SystemInstall.ids())
		helpers.assert_eq({ base_ansi, plus_ansi }, { base .. "_ansi", plus .. "_ansi" })
		for _, case in ipairs({
			{ base, { "--variant", base, "--python", PYTHON, "--activate-only" } },
			{ base_ansi, { "--variant", base, "--ansi", "--python", PYTHON, "--activate-only" } },
			{ plus, { "--variant", plus, "--python", PYTHON, "--activate-only" } },
			{ plus_ansi, { "--variant", plus, "--ansi", "--python", PYTHON, "--activate-only" } },
		}) do
			local args = SystemInstall.script_args(SCRIPT, SystemInstall.LAYOUTS[case[1]], "clean", PYTHON, "--activate-only")
			local asked = {}
			for index = 8, #args do asked[#asked + 1] = args[index] end
			helpers.assert_eq(asked, case[2], case[1])
		end
	end)

	helpers.it("finds the packaged script before the checkout's, and none when neither exists", function()
		local packaged = "/root/xkb_system/xkb_installation/install.sh"
		local checkout = nil
		helpers.assert_eq(SystemInstall.script_path("/root", function() return true end), packaged)
		helpers.assert_nil(SystemInstall.script_path("/root", function() return false end))
		checkout = SystemInstall.script_path("/root", function(path) return path ~= packaged end)
		helpers.assert_true(checkout ~= packaged, "a missing packaged script is not returned")
		helpers.assert_contains(checkout, "/xkb_installation/install.sh")
	end)

	helpers.it("names a paths manifest that lost one of its two folders", function()
		local RepoPaths = require("core.text._generated.repo_paths")
		for _, lost in ipairs({ "ergoptia.linux", "ergopti.linux.xkb_installation" }) do
			local ids = {}
			for id, path in pairs(RepoPaths.ids) do ids[id] = path end
			ids[lost] = nil
			package.loaded["core.text._generated.repo_paths"] = { ids = ids }
			local loaded, problem = pcall(helpers.fresh_module, "layouts.engine.registry.system_install")
			package.loaded["core.text._generated.repo_paths"] = RepoPaths
			helpers.assert_eq(loaded, false, lost)
			helpers.assert_contains(tostring(problem), "paths manifest", lost)
		end
	end)
end

local function outcomes()
	helpers.it("bounds the root child in time and output", function()
		local outcome, runs = outcome_of({ CLEAN, OK_RUN, OK_RUN })
		helpers.assert_eq(outcome, { true, { method = "clean", version = SystemInstall.VERSION } })
		helpers.assert_eq(#runs, 3)
		for index = 2, 3 do
			helpers.assert_eq(runs[index], { timeout_ms = 600000, max_output_bytes = 262144 })
		end
	end)

	helpers.it("reports a refused Python and starts nothing", function()
		local outcome, runs = outcome_of({}, function(callback) callback(false, "python_declined", "not accepted") end)
		helpers.assert_eq(outcome, { false, "code_python", "python_declined: not accepted" })
		helpers.assert_eq(#runs, 0)
	end)

	helpers.it("hands the page the cause of each failure", function()
		local long = string.rep("a", 10) .. string.rep("b", 600)
		for name, case in pairs({
			undetected = { { { exit_code = 2, stdout = "no session\n", stderr = " \n" } },
				{ false, "code_install", "the installation method could not be detected: no session" } },
			silent = { { { exit_code = 2 } },
				{ false, "code_install", "the installation method could not be detected: " } },
			vanished = { { CLEAN, { exit_code = -1, not_found = true } },
				{ false, "code_pkexec", "pkexec is not installed" } },
			dismissed = { { CLEAN, { exit_code = 126 } },
				{ false, "code_auth", "pkexec exited with code 126: the administrator authorization was dismissed or refused" } },
			failed = { { CLEAN, { exit_code = 4, error = "exit 4", stderr = "bad types\n\n", stdout = "progress" } },
				{ false, "code_install", "exit 4: bad types" } },
			-- Only the end of a long output is kept: that is where the script says why.
			long_output = { { CLEAN, { exit_code = 4, error = "exit 4", stderr = long } },
				{ false, "code_install", "exit 4: " .. string.rep("b", 600) } },
			-- One character more than the bound loses exactly that one.
			bounded_output = { { CLEAN, { exit_code = 4, error = "exit 4", stderr = "a" .. string.rep("b", 600) } },
				{ false, "code_install", "exit 4: " .. string.rep("b", 600) } },
			inactive = { { CLEAN, OK_RUN, { exit_code = 1, error = "exit 1", stderr = "refused" } },
				{ false, "code_install", "installed for all users, not activated in this session: exit 1: refused" } },
		}) do
			helpers.assert_eq(outcome_of(case[1]), case[2], name)
		end
	end)

	helpers.it("takes a child for successful only when it ran, exited 0 and met no error", function()
		for name, answer in pairs({
			exit = { exit_code = 1 },
			error = { exit_code = 0, error = "output bound exceeded" },
			absent = { exit_code = 0, not_found = true },
		}) do
			local outcome = outcome_of({ CLEAN, OK_RUN, answer })
			helpers.assert_eq({ outcome[1], outcome[2] }, { false, "code_install" }, name)
		end
	end)
end

helpers.describe("layout install for all users: declared layouts", declared_layouts)
helpers.describe("layout install for all users: outcomes", outcomes)
