--- tests/unit/ai/engine/bootstrap/test_refusal_log_identity.lua

--- ==============================================================================
--- MODULE: Bootstrap Refusal Log Identity
--- DESCRIPTION:
--- A field report is read by module tag and by the operation a line names. These
--- cases drive each bootstrap module into its log lines and check that both are
--- there, and that the native task port receives the label it logs with.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.bootstrap_unit_fixture")

--- Asserts that every record carries one tag.
local function assert_tagged(records, tag)
	helpers.assert_true(#records > 0, "the scenario logged nothing")
	for _, record in ipairs(records) do helpers.assert_eq(record.tag, tag, record.text) end
end

helpers.describe("MLX boot cleanup log identity", function()
	helpers.it("logs a child without output as an empty result, under its own tag", function()
		Fixture.with_module("ai.engine.bootstrap.boot_cleanup", {
			["ai.engine.api.mlx"] = {},
			["core.process.adapters.shell_runner"] = { spawn = function(_, _, done)
				return { start = function() done(0, nil, nil); done(1, nil, nil); return true end }
			end },
		}, function(cleanup, records)
			cleanup.run_selective_cleanup(function() end)
			assert_tagged(records, "llm.boot_cleanup")
			helpers.assert_eq(Fixture.texts(records, "info"), { "[BOOT-NUKE] mlx_lm selective cleanup completed: " })
			helpers.assert_eq(Fixture.texts(records, "error"), { "[BOOT-NUKE] mlx_lm selective cleanup failed (exit=1):  | " })
		end)
	end)
end)

helpers.describe("managed PyObjC task identity", function()
	local LINK = "/link/python3"

	--- Runs one install of the default owner over an injected task adapter.
	local function install(native, callback)
		local labels = {}
		Fixture.with_module("ai.engine.bootstrap.managed_pyobjc", {
			["core.fs.adapters.file_system"] = {
				expand_path = function() return LINK end, exists = function() return true end,
			},
			["core.timing.engine.timings"] = { ms = function() return 1000 end },
			["ai.adapters.native_bootstrap_pty"] = { prepare = function()
				local function yes() return true end
				return { executable = "/guardian", arguments = {}, rollback = yes, bind_input = yes,
					mark_start_attempted = yes, settle = yes }, true
			end },
			["core.process.adapters.task_lifecycle"] = {
				native = function(label, _, on_done) labels[#labels + 1] = label; return native(on_done) end,
				start = function(_, label) labels[#labels + 1] = label; return true end,
			},
		}, function(Owner, records)
			local results = {}
			Owner.default().install(function(...) results[#results + 1] = table.pack(...) end)
			callback(results, records, labels, Owner)
		end)
	end

	helpers.it("announces the install and names its task to both task ports", function()
		local finish
		install(function(on_done) finish = on_done; return {} end, function(results, records, labels)
			helpers.assert_eq(#Fixture.texts(records, "start"), 1)
			helpers.assert_eq(labels, { "Managed PyObjC install", "Managed PyObjC install" })
			finish(0, "PYOBJC_READY\t" .. LINK, "")
			helpers.assert_eq(results, { { n = 2, true, LINK } })
			helpers.assert_eq(#Fixture.texts(records, "success"), 1, "a started install must close its log pair")
			assert_tagged(records, "llm.managed_pyobjc")
		end)
	end)

	helpers.it("settles once when the task ends before its construction returns", function()
		install(function(on_done) on_done(1, "", ""); return {} end, function(results)
			helpers.assert_eq(results, { { n = 2, false, "pyobjc_install_failed" } })
		end)
	end)
end)

helpers.describe("PTY wrapper log identity", function()
	--- Creates and removes one wrapper while a native call refuses, and returns the errors.
	local function errors_when(refusal, scenario)
		local open, tmpname, remove = io.open, os.tmpname, os.remove
		local errors
		local ok, failure = xpcall(function()
			Fixture.with_module("ai.engine.bootstrap.pty_process_group", {}, function(module, records)
				local function answer(name) if refusal[name] then return nil, "refused" end return true end
				os.tmpname = function() return "/tmp/wrapper" end
				os.remove = function() return answer("remove") end
				io.open = function()
					if refusal.open then return nil, "refused" end
					return { write = function() return answer("write") end, close = function() return answer("close") end }
				end
				module.create("Installer")
				if scenario then scenario(module) end
				assert_tagged(records, "llm.pty_process_group")
				errors = Fixture.texts(records, "error")
			end)
		end, debug.traceback)
		io.open, os.tmpname, os.remove = open, tmpname, remove
		if not ok then error(failure, 0) end
		return errors
	end

	helpers.it("names the wrapper and the step of each refused native call", function()
		local rollback = "Installer wrapper rollback removal failed for /tmp/wrapper: refused."
		helpers.assert_eq(errors_when({ open = true, remove = true })[1], rollback)
		helpers.assert_eq(errors_when({ write = true, remove = true })[1], rollback)
		helpers.assert_eq(errors_when({ write = true, close = true })[1],
			"Installer wrapper rollback close failed for /tmp/wrapper: refused.")
		helpers.assert_eq(errors_when({ close = true })[1],
			"Installer wrapper publication close failed for /tmp/wrapper: refused.")
	end)

	helpers.it("tells a removal from its later retry", function()
		helpers.assert_eq(errors_when({ remove = true }, function(module)
			module.remove("/tmp/wrapper")
			module.retry_cleanup()
		end), {
			"Wrapper removal failed for /tmp/wrapper: refused.",
			"Wrapper cleanup retry removal failed for /tmp/wrapper: refused.",
		})
	end)
end)
