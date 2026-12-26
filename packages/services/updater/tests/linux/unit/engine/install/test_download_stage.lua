--- tests/unit/updater/engine/install/test_download_stage.lua

--- ==============================================================================
--- MODULE: Stage of an Update Download
--- DESCRIPTION:
--- The caller of an update download is told a failing stage only when it failed.
--- The transfer and the archive are fakes; the manager is the real one.
--- ==============================================================================

local helpers = require("tests.helpers")

local FAKED = { "updater.engine.manager", "updater.engine.archive_transfer", "updater.engine.archive_output",
	"core.logger.engine.monotonic", "core.lifecycle.engine.installation", "updater.engine.installer",
	"core.text.engine.toml_codec.writer", "core.fs.adapters.storage" }

--- Downloads one release whose transfer ends with a given outcome.
--- @param path string|nil The archive, or nil for a failure.
--- @param err string|nil
--- @param stage string|nil
--- @return table answer { path, err, stage }
local function download(path, err, stage)
	local saved, brand, terminal, listener, physical = {}, {}, nil, nil, false
	for _, name in ipairs(FAKED) do saved[name] = package.loaded[name] end
	local answers = {}
	local ran, failure = pcall(function()
		package.loaded["core.fs.adapters.storage"] = { get = function(_, default) return default end,
			set = function() return true end }
		package.loaded["core.logger.engine.monotonic"] = { has_hires = function() return true end,
			backend = function() return "luv.hrtime" end, now_ms = function() return 1 end }
		package.loaded["core.lifecycle.engine.installation"] = { is_source_run = function() return true end }
		package.loaded["core.text.engine.toml_codec.writer"] = { batch_write = function() return true end }
		package.loaded["updater.engine.installer"] = {
			resolve = function()
				return { kind = "standalone", install_root = "/owned/lib", parent = "/owned", wrapper = "/owned/bin" }
			end,
			install_owned = function() error("nothing is installed here") end,
		}
		local refuse = function() error("the archive is only published here") end
		package.loaded["updater.engine.archive_output"] = { native_artifact = function()
			return { retire_artifact = function() return true end, artifact_settled = function() return true end,
				on_artifact_settled = function() return true end, begin_install = refuse, install_current = refuse,
				install_feed = refuse, finish_install = refuse }
		end }
		package.loaded["updater.engine.archive_transfer"] = { new = function()
			return { start = function(_, _, done)
				terminal = done
				return { started = true, is_settled = function() return physical end,
					request_cancel = function() return true end,
					on_settled = function(_, fn) listener = fn; return true end }
			end }
		end }
		package.loaded["updater.engine.manager"] = nil
		local Manager = require("updater.engine.manager")
		Manager.init({ is_paused = function() return false end })
		assert(Manager.download_release({ tag = "v1.2.3", download_url = "https://release/archive",
			checksum_url = "https://release/checksum" }, function(...)
			answers[#answers + 1] = { path = (...), err = select(2, ...), stage = select(3, ...) }
		end))
		terminal(path, err, stage, nil, path and brand or nil)
		physical = true
		listener()
	end)
	for _, name in ipairs(FAKED) do package.loaded[name] = saved[name] end
	if not ran then error(failure, 0) end
	helpers.assert_eq(#answers, 1)
	return answers[1]
end

helpers.describe("update download: the stage its caller is told", function()
	helpers.it("names no failing stage for a verified archive (lua-success-errors)", function()
		helpers.assert_eq(download("/owned/archive", nil, "verify"), { path = "/owned/archive" })
	end)

	helpers.it("names the failing stage of a refused archive (lua-success-errors)", function()
		helpers.assert_eq(download(nil, "checksum mismatch", "verify"), { err = "checksum mismatch", stage = "verify" })
	end)
end)
