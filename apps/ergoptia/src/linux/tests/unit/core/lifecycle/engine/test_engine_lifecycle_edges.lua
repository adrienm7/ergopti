-- tests/unit/core/lifecycle/engine/test_engine_lifecycle_edges.lua

--- ==============================================================================
--- MODULE: Lifecycle Edge Contract
--- DESCRIPTION:
--- A Quit after an admitted wait, the range a UTF-8 reader stays inside, the
--- line an ill-formed text is blamed on and the exact refusal of a developer
--- clone path.
--- ==============================================================================

local helpers = require("tests.helpers")
local QuitAdmission = require("core.lifecycle.engine.shutdown.quit_admission")
local Utf8 = require("core.lifecycle.engine.compat.utf8")
local DevSourceRoot = require("core.lifecycle.engine.dev_source_root")

helpers.describe("Quit after an admitted wait (engine-lifecycle-edges)", function()
	helpers.it("takes the next Quit once the deferred one has been admitted", function()
		local Quit = QuitAdmission.single_wait()
		local writer_active, polls, admitted, refused = true, {}, 0, {}
		local ports = {
			facts = function()
				return { owner_available = true, exit_pending = false, reload_pending = false,
					writer_active = writer_active, publication_pending = false }
			end,
			schedule = function(_, callback) polls[#polls + 1] = callback; return true end,
			now = function() return 0 end,
			timeout = 5, poll = 1,
			on_admitted = function() admitted = admitted + 1 end,
			on_refused = function(decision) refused[#refused + 1] = decision end,
			warn = function() end,
		}
		helpers.assert_eq(Quit(ports), "waiting")
		writer_active = false
		polls[1]()
		helpers.assert_eq(admitted, 1)
		helpers.assert_eq(Quit(ports), "admitted")
		helpers.assert_eq(admitted, 2)
		helpers.assert_eq(refused, {})
	end)
end)

helpers.describe("UTF-8 reader bounds (engine-lifecycle-edges)", function()
	helpers.it("answers a range without reading the ill-formed bytes after it", function()
		helpers.assert_eq({ Utf8.codepoint("a\255", 1) }, { 97 })
		helpers.assert_eq({ Utf8.codepoint("ab\255", 1, 2) }, { 97, 98 })
	end)

	helpers.it("blames an ill-formed text on the line of the loop that read it", function()
		local line
		local ok, err = pcall(function()
			line = debug.getinfo(1, "l").currentline + 1
			for _ in Utf8.codes("a\255") do end
		end)
		helpers.assert_eq(ok, false)
		helpers.assert_true(tostring(err):find(":" .. line .. ": invalid UTF-8 code", 1, true) ~= nil, tostring(err))
	end)
end)

helpers.describe("developer clone refusals (engine-lifecycle-edges)", function()
	local function refusal(root, driver_dir)
		local ok, err = pcall(DevSourceRoot.resolve, function() return root end, driver_dir, "/driver")
		helpers.assert_eq(ok, false)
		return err
	end

	helpers.it("reports the bare sentence, without a source position", function()
		helpers.assert_eq(refusal("relative/clone", "/x"),
			DevSourceRoot.ENVIRONMENT .. " is not a plain absolute clone path")
		helpers.assert_eq(refusal("/clone", "/elsewhere/driver"),
			DevSourceRoot.ENVIRONMENT .. " names the clone /clone, but this driver runs from /elsewhere/driver")
	end)
end)
