--- tests/unit/updater/ui/downloads/test_download_window_page.lua

--- ==============================================================================
--- MODULE: Download Window Page Call Tests
--- DESCRIPTION:
--- The exact calls the Linux bridge makes on the shared progress page: the first
--- drawing, each progress frame, the outcome, and which values are clamped or
--- refused on the way.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local World = require("tests.unit.updater.ui.downloads.download_window_world")

local HIDE_RETRY = "var retry=document.getElementById('btn-retry');if(retry)retry.style.display='none';"

local function has(code, part) return code:find(part, 1, true) ~= nil end

local function drawing(kind, id, label, text, progress, tail)
	return "if(window.clearNetworkFailure)window.clearNetworkFailure();if(window.resetUI){resetUI();"
		.. 'setKind("' .. kind .. '",null,null,' .. id .. ");"
		.. "setModel(" .. Json.encode(label) .. ");"
		.. "var terminalButton=document.getElementById('btn-term');"
		.. "if(terminalButton)terminalButton.style.display='none';"
		.. text .. progress .. (tail or "") .. "}"
end

helpers.describe("download window first drawing", function()
	helpers.it("draws the kind, label, starting line and an empty bar", function()
		World.with(function(world)
			world.open({ label = 'qwen "small"' })
			local answer = world.ready()
			helpers.assert_eq(answer.pushed, true)
			helpers.assert_eq(answer.session_id, 1)
			helpers.assert_eq(answer.failure_epoch, 0)
			helpers.assert_eq(world.last(), drawing("ollama_model", 1, 'qwen "small"',
				'setDetail("download_window.starting");', "update(0,null,null,null,null);"))
			helpers.assert_eq(world.evals[#world.evals].app, "download_window")
			helpers.assert_eq(world.evals[#world.evals].owner, world.owner)
		end)
	end)

	helpers.it("an install kind writes its step line, from the translation", function()
		for _, kind in ipairs({ "ollama_install", "python_install" }) do
			World.with(function(world)
				world.texts["download_window.starting"] = "Starting"
				world.open({ kind = kind })
				world.ready()
				helpers.assert_eq(world.last(), drawing(kind, 1, "Model", 'setStep("Starting");',
					"update(0,null,null,null,null);"))
			end)
		end
	end)

	helpers.it("falls back to the key when the translator cannot answer", function()
		for _, stub in ipairs({ {}, { get = "text" }, { get = function() return nil end },
			{ get = function() return false end } }) do
			World.with(function(world)
				package.loaded["core.i18n.engine.i18n"] = stub
				world.open({ kind = "app_update" })
				world.ready()
				helpers.assert_true(has(world.last(), 'setDetail("download_window.starting");'), world.last())
			end)
		end
	end)

	helpers.it("sends a text the page cannot carry as null", function()
		World.with(function(world)
			world.texts["download_window.starting"] = function() end
			world.open()
			world.ready()
			helpers.assert_true(has(world.last(), "setDetail(null);"), world.last())
		end)
	end)

	helpers.it("answers that the page refused its drawing", function()
		for _, refusal in ipairs({ function() return false end, function() return 1 end,
			function() error("page gone") end }) do
			World.with(function(world)
				world.open()
				world.on_eval = refusal
				helpers.assert_eq(world.ready().pushed, false)
			end)
		end
	end)

	helpers.it("a page replaced while it was drawn is not reported drawn", function()
		World.with(function(world)
			world.open()
			world.on_eval = function() world.owner.current = false; return true end
			helpers.assert_eq(world.ready().pushed, false)
		end)
	end)
end)

helpers.describe("download window progress", function()
	helpers.it("clamps the percentage between 0 and 99 and floors it", function()
		World.with(function(world)
			world.open()
			world.ready()
			for _, case in ipairs({ { -5, 0 }, { 45.7, 45 }, { 99, 99 }, { 150, 99 }, { 1, 1 } }) do
				helpers.assert_true(world.bridge.update(1, case[1]))
				helpers.assert_eq(world.last(), 'setDetail("download_window.starting");update('
					.. case[2] .. ",null,null,null,null);")
			end
			helpers.assert_true(world.bridge.update(1, "80"))
			helpers.assert_true(has(world.last(), "update(1,"), "a text percentage is ignored")
		end)
	end)

	helpers.it("replaces the detail only with a non-empty text and logs only real lines", function()
		World.with(function(world)
			world.open()
			world.ready()
			helpers.assert_true(world.bridge.update(1, 10, "pulling", "line one"))
			helpers.assert_eq(world.last(), 'setDetail("pulling");update(10,null,null,null,null);addLog("line one");')
			for _, silent in ipairs({ "", 5 }) do
				helpers.assert_true(world.bridge.update(1, nil, silent, silent))
				helpers.assert_eq(world.last(), 'setDetail("pulling");update(10,null,null,null,null);')
			end
		end)
	end)

	helpers.it("keeps frames for a page that is not ready and draws them then", function()
		World.with(function(world)
			world.open()
			helpers.assert_true(world.bridge.update(1, 30, "half", "ignored", { done = 3, total = 9 }))
			helpers.assert_eq(#world.codes, 0)
			world.ready()
			helpers.assert_true(has(world.last(), 'setDetail("half");updateTransfer(3,9);'), world.last())
		end)
	end)

	helpers.it("refuses another session, a finished one and a retired one", function()
		World.with(function(world)
			helpers.assert_eq(world.bridge.update(1, 5), false)
			world.open()
			helpers.assert_eq(world.bridge.update(2, 5), false)
			helpers.assert_true(world.bridge.complete(1, true))
			helpers.assert_eq(world.bridge.update(1, 5), false)
			helpers.assert_true(world.bridge.retire(1))
			helpers.assert_eq(world.bridge.update(1, 5), false)
		end)
	end)

	helpers.it("refuses counts that are not whole, finite and coherent", function()
		World.with(function(world)
			world.open()
			world.ready()
			local drawn = #world.codes
			for _, transfer in ipairs({ "12", { total = 4 }, { done = "1" }, { done = -1 }, { done = 1.5 },
				{ done = 2 ^ 53 }, { done = 1, total = 0 }, { done = 1, total = -4 }, { done = 1, total = 2.5 },
				{ done = 1, total = "9" }, { done = 1, total = 2 ^ 53 }, 5, true }) do
				helpers.assert_eq(world.bridge.update(1, 5, "x", nil, transfer), false)
			end
			helpers.assert_eq(#world.codes, drawn)
			helpers.assert_eq(world.logged("warn", "invalid transfer").text,
				"Refused invalid transfer counts for the download window.")
		end)
	end)

	helpers.it("accepts the smallest and largest exact counts, with or without a total", function()
		World.with(function(world)
			world.open()
			world.ready()
			helpers.assert_true(world.bridge.update(1, nil, nil, nil, { done = 0 }))
			helpers.assert_true(has(world.last(), "updateTransfer(0,null);"), world.last())
			local most = 2 ^ 53 - 1
			helpers.assert_true(world.bridge.update(1, nil, nil, nil, { done = most, total = most }))
			helpers.assert_true(has(world.last(), "updateTransfer(9007199254740991,9007199254740991);"), world.last())
		end)
	end)
end)

helpers.describe("download window progress, part 2", function()
	helpers.it("a later total replaces the earlier one", function()
		World.with(function(world)
			world.open()
			world.ready()
			helpers.assert_true(world.bridge.update(1, nil, nil, nil, { done = 5, total = 10 }))
			helpers.assert_true(world.bridge.update(1, nil, nil, nil, { done = 6, total = 20 }))
			helpers.assert_true(has(world.last(), "updateTransfer(6,20);"), world.last())
		end)
	end)
end)

--- The failure report the page was asked to draw.
local function report_of(code)
	local text, session, epoch = code:match("showNetworkFailure%((%b{}),(%d+),(%d+)%)!==true%)")
	assert(text, code)
	return Json.decode(text), tonumber(session), tonumber(epoch)
end

helpers.describe("download window outcome", function()
	helpers.it("shows the outcome once, with the default sentence when none is given", function()
		for _, case in ipairs({ { true, nil, "download_window.done_success", "true" },
			{ false, nil, "download_window.done_failed", "false" }, { true, 7, "download_window.done_success", "true" },
			{ true, "all there", "all there", "true" }, { "yes", "odd", "odd", "false" } }) do
			World.with(function(world)
				world.open({ classify_failure = function() return false end })
				world.ready()
				helpers.assert_true(world.bridge.complete(1, case[1], case[2]))
				local tail = case[4] == "true" and "" or HIDE_RETRY
				helpers.assert_eq(world.last(), "done(" .. case[4] .. ',"' .. case[3] .. '",null);' .. tail)
				helpers.assert_eq(world.bridge.complete(1, true), false)
			end)
		end
	end)

	helpers.it("an install writes its success on its bar and step line", function()
		World.with(function(world)
			world.open({ kind = "python_install" })
			world.ready()
			helpers.assert_true(world.bridge.complete(1, true, "Installed"))
			helpers.assert_eq(world.last(), 'done(true,"Installed",null);setProgress(100);setStep("Installed");')
		end)
	end)

	helpers.it("an install writes its failure on its error line", function()
		World.with(function(world)
			world.open({ kind = "python_install", classify_failure = function() return false end })
			world.ready()
			helpers.assert_true(world.bridge.complete(1, false, "Refused"))
			helpers.assert_eq(world.last(), 'done(false,"Refused",null);setError("Refused");' .. HIDE_RETRY)
		end)
	end)

	helpers.it("classifies the native receipt and binds the report to its session and epoch", function()
		World.with(function(world)
			world.open({ on_retry = function() return true end })
			world.ready()
			helpers.assert_true(world.bridge.complete(1, false, "no", World.certificate()))
			local report, session, epoch = report_of(world.last())
			helpers.assert_eq(session, 1)
			helpers.assert_eq(epoch, 1)
			helpers.assert_eq(report.cause, "certificate")
			helpers.assert_eq(report.actions[1].id, "retry")
			helpers.assert_eq(#report.actions, 1)
			helpers.assert_true(has(world.last(), 'done(false,"no",null);if(!window.showNetworkFailure||'), world.last())
			helpers.assert_true(has(world.last(), ",1,1)!==true){" .. HIDE_RETRY
				.. "console.error('Managed download failure rendering refused');}"), world.last())
		end)
	end)

	helpers.it("a failure without a receipt is reported as unknown", function()
		for _, receipt in ipairs({ false, "tls" }) do
			World.with(function(world)
				world.open()
				world.ready()
				helpers.assert_true(world.bridge.complete(1, false, "no", receipt or nil))
				local report = report_of(world.last())
				helpers.assert_eq(report.cause, "unknown")
				helpers.assert_eq(report.evidence, "insufficient_evidence")
				helpers.assert_eq(#report.actions, 0)
			end)
		end
	end)
end)

helpers.describe("download window outcome, part 2", function()
	helpers.it("classifies when the caller says so, and not for a success", function()
		World.with(function(world)
			world.open({ classify_failure = function() return true end })
			world.ready()
			world.bridge.complete(1, false, "no")
			helpers.assert_true(has(world.last(), "showNetworkFailure"), world.last())
		end)
		for _, admits in ipairs({ function() return "yes" end, function() error("gone") end, "yes" }) do
			World.with(function(world)
				world.open({ classify_failure = admits })
				world.ready()
				world.bridge.complete(1, false, "no")
				helpers.assert_eq(world.last(), 'done(false,"no",null);' .. HIDE_RETRY)
			end)
		end
		World.with(function(world)
			world.open()
			world.ready()
			world.bridge.complete(1, true, "fine", World.certificate())
			helpers.assert_eq(world.last(), 'done(true,"fine",null);')
		end)
	end)

	helpers.it("keeps the outcome for a page that is not ready yet", function()
		World.with(function(world)
			world.open({ classify_failure = function() return false end })
			helpers.assert_true(world.bridge.complete(1, false, "no"))
			helpers.assert_eq(#world.codes, 0)
			world.ready()
			helpers.assert_eq(world.last(), drawing("ollama_model", 1, "Model",
				'setDetail("download_window.starting");', "update(0,null,null,null,null);",
				'done(false,"no",null);' .. HIDE_RETRY))
		end)
	end)

	helpers.it("a replayed failure gets a fresh epoch", function()
		World.with(function(world)
			world.open()
			world.bridge.complete(1, false, "no", World.certificate())
			local first = world.ready()
			helpers.assert_eq(first.failure_epoch, 2)
			local report, _, epoch = report_of(world.last())
			helpers.assert_eq(epoch, 2)
			helpers.assert_eq(report.cause, "certificate")
			helpers.assert_eq(world.ready().failure_epoch, 3)
		end)
	end)

	helpers.it("a session retired while its failure is classified is not drawn", function()
		World.with(function(world)
			world.open({ can_open_diagnostics = function() world.bridge.retire(1); return true end,
				on_diagnostics = function() return true end })
			world.ready()
			local drawn = #world.codes
			helpers.assert_eq(world.bridge.complete(1, false, "no"), false)
			for index = drawn + 1, #world.codes do
				helpers.assert_true(not has(world.codes[index], "done("), world.codes[index])
			end
		end)
	end)

	helpers.it("retiring clears the failure and ends the session", function()
		World.with(function(world)
			helpers.assert_eq(world.bridge.retire(1), false)
			world.open()
			world.ready()
			helpers.assert_eq(world.bridge.retire(2), false)
			helpers.assert_true(world.bridge.retire(1))
			helpers.assert_eq(world.last(), "if(window.clearNetworkFailure)window.clearNetworkFailure();")
			helpers.assert_eq(world.bridge.complete(1, true), false)
			helpers.assert_nil(world.ready())
			helpers.assert_eq(world.bridge.focus(1), false)
		end)
	end)
end)

helpers.describe("download window outcome, part 3", function()
	helpers.it("a retired session can be replaced at once", function()
		World.with(function(world)
			world.open()
			world.bridge.retire(1)
			helpers.assert_eq(world.open(), 2)
		end)
	end)
end)
