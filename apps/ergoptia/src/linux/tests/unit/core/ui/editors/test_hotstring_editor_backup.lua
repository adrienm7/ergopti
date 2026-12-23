--- tests/unit/core/ui/editors/test_hotstring_editor_backup.lua

--- ==============================================================================
--- MODULE: Hotstring Editor Statistics Copy
--- DESCRIPTION:
--- The host action `metrics.backup_now`: no payload, and the page receives
--- { ok, folder, copied, reason } through window.metricsBackupResult once the
--- copy is over, `copied` staying a JSON array when nothing was copied.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

--- What the page is sent for one result of the copy.
local function sent_for(result)
	local saved_manager = package.loaded["core.ui.ui.webview_manager"]
	local saved_host = package.loaded["metrics.engine.transfer.host"]
	local pushed, answer = {}, nil
	package.loaded["core.ui.ui.webview_manager"] = {
		current_epoch = function() return 7 end, page_current = function() return true end,
		eval_js = function(_, code) pushed[#pushed + 1] = code return true end,
	}
	package.loaded["metrics.engine.transfer.host"] = { service = function()
		return { backup = { now = function(on_done) answer = on_done end } }
	end }
	local ok, err = pcall(function()
		local bridge = helpers.load_module("hotstrings.ui.hotstring_editor.bridge")
		bridge.on_message({ action = "metrics.backup_now" }, {}, { app_name = "hotstring_editor", epoch = 7 })
		helpers.assert_eq(#pushed, 0, "nothing is answered before the copy is over")
		answer(result)
	end)
	package.loaded["core.ui.ui.webview_manager"] = saved_manager
	package.loaded["metrics.engine.transfer.host"] = saved_host
	package.loaded["hotstrings.ui.hotstring_editor.bridge"] = nil
	if not ok then error(err, 0) end
	helpers.assert_eq(#pushed, 1)
	return assert(pushed[1]:match("^if%(window%.metricsBackupResult%)metricsBackupResult%((.*)%)$"), pushed[1])
end

helpers.describe("hotstring editor statistics copy (metrics-backup)", function()
	helpers.it("(metrics-backup) hands the page the result once the copy is over", function()
		local sent = Json.decode(sent_for({ ok = true, folder = "/cloud", copied = { "metrics/vault.key" } }))
		helpers.assert_eq(sent, { ok = true, folder = "/cloud", copied = { "metrics/vault.key" } })
	end)

	helpers.it("(metrics-backup) names a refusal, with an empty array of copies", function()
		local sent = sent_for({ ok = false, copied = {}, reason = "no-backup-folder" })
		helpers.assert_true(sent:find('"copied":[]', 1, true) ~= nil, sent)
		helpers.assert_true(sent:find('"reason":"no-backup-folder"', 1, true) ~= nil, sent)
	end)
end)
