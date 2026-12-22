--- tests/unit/updater/ui/downloads/test_transfer_progress.lua

--- ==============================================================================
--- MODULE: Download Window Transfer Progress Tests
--- DESCRIPTION:
--- The Linux download window used to draw update(p, null, null, null, null)
--- for every producer: a percentage with no size, speed or time left, and no
--- page at all for an install. A producer now hands the raw byte counts it
--- received and the bridge sends them to the shared page's updateTransfer(),
--- which words them the same way on every OS; an install kind writes its text
--- and its outcome on the lines its layout shows.
--- ==============================================================================

local helpers = require("tests.helpers")

local function with_window(kind, run)
	local names = { "lgi", "core.logger.engine.monotonic", "core.timing.engine.timings", "core.network.engine.managed_http_deadline",
		"core.events.loop", "platform.system.notifier", "core.ui.ui.webkit_host", "core.ui.ui.webview_manager",
		"updater.ui.download_window.bridge", "menu.engine.manifest_reader", "core.logger.engine.shim", "core.i18n.engine.i18n" }
	local saved = {}
	for _, name in ipairs(names) do saved[name] = { value = package.loaded[name] } end
	local document
	local ok, primary = xpcall(function()
		package.loaded["core.logger.engine.shim"] = helpers.make_logger_stub()
		package.loaded["core.i18n.engine.i18n"] = { get = function(key) return key end }
		package.loaded["updater.ui.download_window.bridge"] = nil
		local bridge = require("updater.ui.download_window.bridge")
		document = require("tests.support.document_fixture").new("download_window", bridge, {})
		local codes = {}
		document.on_effect = function(code) codes[#codes + 1] = code end
		local id = assert(bridge.show({ kind = kind, label = "Transfer" }))
		document.handshake()
		run(bridge, id, codes, document)
	end, debug.traceback)
	if document then
		local closed, failure = pcall(document.close)
		if not closed and ok then ok, primary = false, failure end
	end
	for _, name in ipairs(names) do package.loaded[name] = saved[name].value end
	if not ok then error(primary, 0) end
end

local function last(codes) return codes[#codes] or "" end

helpers.describe("download window transfer progress", function()
	helpers.it("(linux-transfer-bytes) a measured transfer reaches the page as raw counts", function()
		with_window("app_update", function(bridge, id, codes)
			helpers.assert_true(bridge.update(id, 25, "downloading", nil, { done = 12500000, total = 50000000 }))
			helpers.assert_true(last(codes):find("updateTransfer(12500000,50000000);", 1, true) ~= nil, last(codes))
			helpers.assert_true(last(codes):find("update(25,null", 1, true) == nil,
				"a measured transfer is not reduced to a bare percentage")
			-- A late frame never takes back the bytes shown; a missing total keeps the announced one.
			helpers.assert_true(bridge.update(id, nil, nil, nil, { done = 10 }))
			helpers.assert_true(last(codes):find("updateTransfer(12500000,50000000);", 1, true) ~= nil, last(codes))
			helpers.assert_eq(bridge.update(id, nil, nil, nil, { done = -1 }), false, "invalid counts are refused")
		end)
	end)

	helpers.it("(linux-transfer-install-kind) an install kind writes its step and its failure", function()
		with_window("python_install", function(bridge, id, codes)
			helpers.assert_true(bridge.update(id, nil, "fetching", nil, { done = 1000, total = 4000 }))
			helpers.assert_true(last(codes):find('setStep("fetching");updateTransfer(1000,4000);', 1, true) ~= nil,
				last(codes))
			helpers.assert_true(bridge.complete(id, false, "the archive failed its check"))
			helpers.assert_true(last(codes):find('setError("the archive failed its check");', 1, true) ~= nil,
				"an install's failure is shown on the line its layout keeps visible")
		end)
	end)

	helpers.it("(linux-transfer-install-window) an install paces its frames and always sends the last", function()
		package.loaded["updater.ui.download_window.install_progress"] = nil
		local ok, err = pcall(with_window, "ollama_model", function(bridge, _, codes, document)
			-- The document fixture holds the clock still and refuses foreign
			-- registry keys: every frame lands in one interval.
			local fixture_timings = package.loaded["core.timing.engine.timings"]
			package.loaded["core.timing.engine.timings"] = { ms = function(section, key)
				if section == "ui" and key == "download_progress_frame_ms" then return 250 end
				return fixture_timings.ms(section, key)
			end }
			local opened = {}
			local show = bridge.show
			bridge.complete(bridge.session_id(), true, "done")
			bridge.show = function(opts) opened[#opened + 1] = opts.kind; return show(opts) end
			local window = require("updater.ui.download_window.install_progress").open("ollama_install", "Ollama 1.0",
				"ollama.install_subtitle")
			bridge.show = show
			helpers.assert_eq(opened, { "ollama_install" })
			document.handshake()
			local before = #codes
			window.transfer(10, 100)
			window.transfer(20, 100)
			window.transfer(100, 100)
			local sent = {}
			for index = before + 1, #codes do sent[#sent + 1] = codes[index]:match("updateTransfer%(%d+,%d+%)") end
			helpers.assert_eq(sent, { "updateTransfer(10,100)", "updateTransfer(100,100)" },
				"a frame inside the interval waits, the completed transfer is always drawn")
		end)
		package.loaded["updater.ui.download_window.install_progress"] = nil
		if not ok then error(err, 0) end
	end)
end)

helpers.describe("download window install failure", function()
	-- Maintainer report 2026-12-18: a failed Ollama install showed the page's
	-- unknown cause, since its curl receipt never reached the bridge.
	for _, case in ipairs({
		{ name = "an unresolved host is offline", receipt = { stage = "connect", backend = "curl",
			failure_provenance = "verified", curl_exit = 6, http_status = 0, proxy_mode = "direct",
			tls_verification = "enforced" }, cause = "unreachable" },
		{ name = "no receipt is the unknown cause", receipt = nil, cause = "unknown" },
	}) do
		helpers.it("(linux-install-receipt) an install failure hands its receipt to the page: " .. case.name, function()
			package.loaded["updater.ui.download_window.install_progress"] = nil
			local ok, err = pcall(with_window, "ollama_model", function(bridge, _, codes, document)
				bridge.complete(bridge.session_id(), true, "done")
				local window = require("updater.ui.download_window.install_progress").open("ollama_install",
					"Ollama 1.0", "ollama.install_subtitle")
				document.handshake()
				window.finished(false, "the download failed", case.receipt)
				local shown = nil
				for index = #codes, 1, -1 do
					shown = codes[index]:match('showNetworkFailure%((%b{})') or shown
					if shown then break end
				end
				helpers.assert_true(shown ~= nil, "the page is told the classified failure")
				helpers.assert_true(shown:find('"cause":"' .. case.cause .. '"', 1, true) ~= nil, shown)
			end)
			package.loaded["updater.ui.download_window.install_progress"] = nil
			if not ok then error(err, 0) end
		end)
	end
end)
