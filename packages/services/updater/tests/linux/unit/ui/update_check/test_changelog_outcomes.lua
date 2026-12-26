--- tests/unit/updater/ui/update_check/test_changelog_outcomes.lua

--- ==============================================================================
--- MODULE: Outcomes of the Changelog Bridge
--- DESCRIPTION:
--- The release request and the opening of a link carry an error only when they
--- failed, and the failed request keeps its native receipt.
--- ==============================================================================

local helpers = require("tests.helpers")
local Bridge = require("updater.ui.changelog.bridge")

--- Requests the releases over an HTTP adapter with a fixed result.
--- @param result table
--- @return table answer { status, body, err, receipt }
local function request(result)
	local name = "core.network.adapters.http_client"
	local saved = package.loaded[name]
	package.loaded[name] = { get = function(_, _, _, callback) callback(result); return true end }
	local answer
	local ran, err = pcall(Bridge._http_get, "https://example.invalid/releases", {}, 1000, function(...)
		answer = { status = (...), body = select(2, ...), err = select(3, ...), receipt = select(4, ...) }
	end)
	package.loaded[name] = saved
	if not ran then error(err, 0) end
	return answer
end

--- Opens this repository's page over a shell with a fixed answer.
--- @param accepted boolean
--- @return table response
local function open_url(accepted)
	local Shell = require("core.process.adapters.shell_runner")
	local manager = "core.ui.ui.webview_manager"
	local saved_has, saved_run, saved_manager = Shell.has_command, Shell.run, package.loaded[manager]
	local document = {}
	package.loaded[manager] = { current_epoch = function() return 1 end, is_visible = function() return true end,
		document_owner_current = function(owner) return owner == document end }
	Shell.has_command = function() return true end
	Shell.run = function() return accepted end
	local ran, response = pcall(helpers.with_available_programs, { ["xdg-open"] = true }, function()
		return Bridge.on_message({ action = "open_url", url = "https://github.com/adrienm7/ergopti/releases" }, {},
			{ app_name = "changelog", epoch = 1, document_owner = document })
	end)
	Shell.has_command, Shell.run, package.loaded[manager] = saved_has, saved_run, saved_manager
	Bridge._reset()
	if not ran then error(response, 0) end
	return response
end

helpers.describe("changelog bridge: an error comes with a failure only", function()
	helpers.it("answers a release list without an error (lua-success-errors)", function()
		helpers.assert_eq(request({ ok = true, status = 200, body = "[]", error = "retried once",
			failure_receipt = { stage = "connect" } }), { status = 200, body = "[]" })
	end)

	helpers.it("answers a failed request with its error and receipt (lua-success-errors)", function()
		helpers.assert_eq(request({ ok = false, error = "offline", failure_receipt = { stage = "connect" } }),
			{ err = "offline", receipt = { stage = "connect" } })
	end)

	helpers.it("answers an opened link without an error (lua-success-errors)", function()
		helpers.assert_eq(open_url(true), { action = "open_url", opened = true })
	end)

	helpers.it("answers a link that did not open with an error (lua-success-errors)", function()
		helpers.assert_eq(open_url(false),
			{ action = "open_url", opened = false, error = "Release URL could not be opened." })
	end)
end)
