--- tests/unit/ai/engine/ollama/test_managed_download_needs_a_click.lua

--- ==============================================================================
--- MODULE: The Managed Ollama Archive Is Downloaded On A Click Only
--- DESCRIPTION:
--- Ergopti's own Ollama is a 157 MB download. These cases drive the real
--- selection router and the real checker with the runtime missing, and watch the
--- one seam every download passes: managed_ollama_bootstrap.prepare().
---
--- FEATURES & RATIONALE:
--- 1. Boot, the start row, an unanswered or declined offer: none reaches the
---    seam. Accepting the offer reaches it once, so the seam is the right one.
--- 2. An install button skips the question because it is the click itself. Its
---    callers are a closed list: a new one must be judged here.
--- 3. The field report a user starts from the menu leaves the steps that install
---    Ollama or a model to the developer's collector.
--- ==============================================================================

local helpers = require("tests.helpers")
package.loaded["tests.support.ai.engine.backends.runtime_selection_install_fixture"] = nil
local Fixture = require("tests.support.ai.engine.backends.runtime_selection_install_fixture")

local SEAM = "ai.adapters.managed_ollama_bootstrap"

-- Every mention that installs without asking: the router's own two, then its callers.
local BUTTON_CALLERS = {
	-- runtime_install_offer.lua, the one place that sets the flag
	["install_consented = true"] = 1,
	-- The unreachable-server dialog's install button (ai/ui/menu/init.lua)
	["install_ollama = true"] = 1,
	["runtime_install_offer.install_ollama"] = 1,
	-- The model page's install button (ai/ui/menu/models/selector_page.lua)
	["Offer.install_ollama("] = 1,
	-- The developer collector's step (diagnostics/adapters/field_run_ports.lua)
	["require(\"ai.ui.menu.runtime_install_offer\").install_ollama("] = 1,
}

--- Runs one case over a Mac without Ergopti's Ollama.
--- @param answer function What the offer's dialog returns, or raises.
--- @param drive function fn(offer, checker, record)
--- @return table record { downloads, dialogs, notices, tasks }
local function run_case(answer, drive)
	local record = { downloads = 0, dialogs = 0, notices = {} }
	Fixture.scoped(function()
		local state = Fixture.new_state()
		record.tasks = state.tasks
		local checker = Fixture.load_ollama_checker(state)
		local original = package.loaded[SEAM]
		package.loaded[SEAM] = {
			prepare = function()
				record.downloads = record.downloads + 1
				return nil, false, nil
			end,
		}
		package.loaded["core.ui.engine.dialog_util"] = {
			block_alert = function()
				record.dialogs = record.dialogs + 1
				return answer()
			end,
		}
		package.loaded["core.ui.engine.notifications"] = {
			notify = function(_, _, _, on_click)
				record.notices[#record.notices + 1] = on_click or false
				return true
			end,
		}
		package.loaded["ai.ui.menu.runtime_install_offer"] = nil
		local offer = helpers.load_with_stubs("ai.ui.menu.runtime_install_offer", {
			fs = Fixture.fake_fs(state), task = Fixture.task_api(state), host = state.host,
		})
		package.loaded["ai.ui.menu.models.manager_ollama"] = state.model_manager
		package.loaded["ai.engine.ollama.deps_checker"] = checker
		package.loaded["core.network.adapters.system_curl"] = { check = function() return true end }
		require("ai.engine.ollama.binary").pinned_version = function() return "0.40.6" end
		local ok, err = xpcall(drive, debug.traceback, offer, checker, record)
		package.loaded[SEAM] = original
		package.loaded["core.network.adapters.system_curl"] = nil
		if not ok then error(err, 0) end
	end)()
	return record
end

local function label(key) return function() return require("core.i18n.engine.i18n").get(key) end end





-- =====================================
-- =====================================
-- ======= 1/ Without A Click ==========
-- =====================================
-- =====================================

helpers.describe("the managed Ollama download needs a click (ollama-download-consent)", function()
	helpers.it("a boot posts a notice and downloads nothing", function()
		local record = run_case(label("ollama.native_offer_install"), function(offer, checker)
			helpers.assert_true(offer.notify_if_missing("ollama"))
			-- What the boot timer runs, and the menu's start row
			helpers.assert_true(checker.check_and_install_deps(nil))
			helpers.assert_true(checker.is_missing())
		end)
		helpers.assert_eq(record.dialogs, 0)
		helpers.assert_eq(#record.notices, 1)
		helpers.assert_eq(record.downloads, 0)
		helpers.assert_eq(#record.tasks, 0)
	end)

	helpers.it("an offer that is declined, closed or fails to open downloads nothing", function()
		for _, answer in ipairs({
			label("ollama.native_offer_keep"),
			function() return nil end,
			function() error("no dialog on this Mac") end,
		}) do
			local record = run_case(answer, function(offer)
				helpers.assert_eq(offer.select("ollama"), false)
			end)
			helpers.assert_eq(record.dialogs, 1, "the offer asks first")
			helpers.assert_eq(record.downloads, 0)
			helpers.assert_eq(#record.tasks, 0)
		end
	end)

	helpers.it("accepting the offer, or its install button, reaches the download once", function()
		local accepted = run_case(label("ollama.native_offer_install"), function(offer) offer.select("ollama") end)
		helpers.assert_eq(accepted.dialogs, 1)
		helpers.assert_eq(accepted.downloads, 1, "the seam watched above is the one a download passes")
		local button = run_case(label("ollama.native_offer_keep"), function(offer) offer.install_ollama() end)
		helpers.assert_eq(button.dialogs, 0)
		helpers.assert_eq(button.downloads, 1)
	end)
end)





-- =====================================
-- =====================================
-- ======= 2/ Who May Skip It ==========
-- =====================================
-- =====================================

--- Counts plain occurrences in code, comments left out.
local function count(text, needle)
	local total = 0
	for line in text:gmatch("[^\n]+") do
		local code = line:gsub("%-%-.*$", "")
		local from = 1
		while true do
			local at = code:find(needle, from, true)
			if not at then break end
			total, from = total + 1, at + #needle
		end
	end
	return total
end

helpers.describe("only install buttons skip the question (ollama-download-consent)", function()
	helpers.it("the callers that install without asking are the declared buttons", function()
		local source = helpers.read_driver_source("install_ollama")
		helpers.assert_not_nil(source)
		for needle, expected in pairs(BUTTON_CALLERS) do
			helpers.assert_eq(count(source, needle), expected, needle .. ": a new caller must be a user's click")
		end
		-- The definition aside, no spelling escapes the list above.
		-- (install_ollama_then_pull is the model manager's own, which only posts the notice.)
		helpers.assert_eq(count(source, ".install_ollama") - count(source, ".install_ollama_then_pull"), 5,
			"three callers, the definition and the option read in ai/ui/menu/init.lua")
	end)

	helpers.it("the download seam has one caller", function()
		local source = helpers.read_driver_source("managed_ollama_bootstrap")
		helpers.assert_not_nil(source)
		helpers.assert_eq(count(source, "require(\"" .. SEAM .. "\").prepare("), 1)
		helpers.assert_eq(count(source, "require(\"" .. SEAM .. "\")"), 1)
	end)

	helpers.it("the menu's field report leaves every AI install step out", function()
		local path = helpers.driver_root() .. "diagnostics/data/field_run.json"
		local file = assert(io.open(path, "rb"))
		local declaration = require("core.text.engine.json").decode(file:read("*a"))
		file:close()
		local ai = 0
		for _, step in ipairs(declaration.steps) do if step.kind == "ai" then ai = ai + 1 end end
		helpers.assert_true(ai > 0, "the declaration names AI install steps")
		local run, not_run = require("diagnostics.engine.field_run.in_app").select(declaration.steps)
		for _, step in ipairs(run) do helpers.assert_true(step.kind ~= "ai", tostring(step.id)) end
		local left_out = {}
		for _, row in ipairs(not_run) do left_out[row.step] = row.reason end
		helpers.assert_eq(left_out.ollama_runtime, "needs_collector")
		helpers.assert_eq(left_out.ollama_model, "needs_collector")
	end)
end)
