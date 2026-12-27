--- tests/unit/updater/ui/downloads/test_download_window_consent.lua

--- ==============================================================================
--- MODULE: Download Window Consent Tests
--- DESCRIPTION:
--- Which failure actions the page is offered and which messages may run them:
--- each capability needs the live operation, its original page, an unpaused
--- updater and the producer's own consent.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local World = require("tests.unit.updater.ui.downloads.download_window_world")

local PROXY = { backend = "curl", stage = "proxy_resolve", curl_exit = 5, failure_provenance = "verified" }
local DISK = { stage = "file_write", failure_provenance = "verified", native_errno_domain = "posix",
	native_errno = "ENOSPC" }

--- Producer callbacks that count their runs and consent through world.allow.
local function producer(world, extra)
	world.runs, world.allow = {}, {}
	local function effect(name)
		return function()
			world.runs[name] = (world.runs[name] or 0) + 1
			if world["on_" .. name] then return world["on_" .. name]() end
			return true
		end
	end
	local function consent(name)
		return function()
			if world.allow[name] ~= nil then return world.allow[name] end
			return true
		end
	end
	local opts = { on_retry = effect("retry"), can_retry = consent("retry"),
		on_proxy_settings = effect("proxy_settings"), can_open_proxy_settings = consent("proxy_settings"),
		on_download_folder = effect("download_folder"), can_open_download_folder = consent("download_folder"),
		download_folder_owned = consent("owned"), on_diagnostics = effect("diagnostics"),
		can_open_diagnostics = consent("diagnostics"), is_current = consent("current") }
	for key, value in pairs(extra or {}) do opts[key] = value end
	return opts
end

--- The action ids of the report on the last page call, as one string.
local function offered(world)
	local text = world.last():match("showNetworkFailure%((%b{}),")
	if not text then return "none" end
	local ids = {}
	for _, action in ipairs(Json.decode(text).actions) do ids[#ids + 1] = action.id end
	return table.concat(ids, " ")
end

--- Opens a ready session, applies the setup, fails it with the receipt.
local function failed(receipt, body, setup, extra)
	World.with(function(world)
		world.open(producer(world, extra))
		world.ready()
		if setup then setup(world) end
		world.bridge.complete(1, false, "no", receipt)
		body(world)
	end)
end

local function action(world, id, epoch)
	return { action = "failure_action", session = 1, epoch = epoch or 1, id = id }
end

helpers.describe("download window offered actions", function()
	helpers.it("offers the actions of the cause the producer can run", function()
		for _, case in ipairs({ { PROXY, "retry proxy_settings diagnostics" },
			{ DISK, "retry download_folder diagnostics" }, { World.certificate(), "retry diagnostics" } }) do
			failed(case[1], function(world) helpers.assert_eq(offered(world), case[2]) end)
		end
	end)

	helpers.it("drops an action whose own consent is not exactly true", function()
		for _, case in ipairs({ { PROXY, "retry", "proxy_settings diagnostics" },
			{ PROXY, "proxy_settings", "retry diagnostics" }, { PROXY, "diagnostics", "retry proxy_settings" },
			{ DISK, "download_folder", "retry diagnostics" }, { DISK, "owned", "retry diagnostics" } }) do
			for _, refusal in ipairs({ false, "yes" }) do
				failed(case[1], function(world) helpers.assert_eq(offered(world), case[3]) end,
					function(world) world.allow[case[2]] = refusal end)
			end
		end
	end)

	helpers.it("needs each producer callback to be a function", function()
		for _, case in ipairs({ { "on_retry", "proxy_settings diagnostics" },
			{ "on_proxy_settings", "retry diagnostics" }, { "on_diagnostics", "retry proxy_settings" } }) do
			failed(PROXY, function(world) helpers.assert_eq(offered(world), case[2]) end, nil,
				{ [case[1]] = "run" })
		end
		failed(DISK, function(world) helpers.assert_eq(offered(world), "retry diagnostics") end, nil,
			{ on_download_folder = "open" })
	end)

	helpers.it("asks no retry consent from a producer that declares none", function()
		World.with(function(world)
			world.open({ on_retry = function() return true end })
			world.ready()
			world.bridge.complete(1, false, "no")
			helpers.assert_eq(offered(world), "retry")
		end)
	end)

	helpers.it("offers nothing without the live operation", function()
		local setups = {
			function(world) world.allow.current = false end,
			function(world) world.allow.current = "yes" end,
			function(world) world.paused = true end,
			function(world) world.paused = nil end,
			function(world) world.on_paused = function() error("gone") end end,
			function(world) world.owner.retained = false end,
			function(world) world.owner.retained = "yes" end,
			function(world) world.host.document_owner_retained = nil end,
			function(world) world.owner.current = false end,
			function(world) world.state.is_paused = function() return false end end,
			function(world) world.state.is_paused = nil end,
			function(world) world.on_current = function() error("gone") end end,
			function(world) world.on_current = function() return "yes" end end,
			function(world) package.loaded["core.ui.ui.webview_manager"] = {} end,
		}
		for _, setup in ipairs(setups) do
			failed(PROXY, function(world)
				world.on_current, world.on_eval = nil, nil
				helpers.assert_true(offered(world) == "none" or offered(world) == "", offered(world))
			end, setup)
		end
	end)
end)

helpers.describe("download window offered actions, part 2", function()
	helpers.it("offers nothing when the operation changes while it is checked", function()
		local changes = {
			function(world) world.paused = true end,
			function(world) world.owner.current = false end,
			function(world) world.state.is_paused = function() return false end end,
		}
		for _, change in ipairs(changes) do
			World.with(function(world)
				world.open(producer(world, { is_current = function() change(world); return true end }))
				world.ready()
				world.bridge.complete(1, false, "no", PROXY)
				world.paused, world.owner.current = false, true
				helpers.assert_true(offered(world) == "none" or offered(world) == "", offered(world))
			end)
		end
	end)
end)

helpers.describe("download window failure actions", function()
	helpers.it("runs each offered action of the current report and says if it was accepted", function()
		failed(PROXY, function(world)
			for _, id in ipairs({ "proxy_settings", "diagnostics" }) do
				helpers.assert_eq(world.send(action(world, id)).accepted, true)
				helpers.assert_eq(world.runs[id], 1)
				for _, refusal in ipairs({ function() return false end, function() return 1 end,
					function() error("gone") end }) do
					world["on_" .. id] = refusal
					helpers.assert_eq(world.send(action(world, id)).accepted, false)
				end
			end
		end)
		failed(DISK, function(world)
			helpers.assert_eq(world.send(action(world, "download_folder")).accepted, true)
			helpers.assert_eq(world.runs.download_folder, 1)
		end)
	end)

	helpers.it("refuses an action the report does not offer, another epoch or a success", function()
		failed(PROXY, function(world)
			for _, message in ipairs({ action(world, "download_folder"), action(world, "uninstall"),
				action(world, "diagnostics", 2) }) do
				local answer = world.send(message)
				helpers.assert_eq(answer.accepted, false)
				helpers.assert_eq(answer.retried, false)
			end
			helpers.assert_nil(next(world.runs))
		end)
		World.with(function(world)
			world.open(producer(world))
			world.ready()
			helpers.assert_eq(world.send(action(world, "diagnostics", 0)).accepted, false)
			world.bridge.complete(1, true)
			helpers.assert_eq(world.send(action(world, "diagnostics", 0)).accepted, false)
			helpers.assert_nil(next(world.runs))
		end)
	end)

	helpers.it("asks the consent again at the click", function()
		local changes = {
			function(world) world.allow.diagnostics = false end,
			function(world) world.allow.current = false end,
			function(world) world.paused = true end,
			function(world) world.owner.retained = false end,
		}
		for _, change in ipairs(changes) do
			failed(PROXY, function(world)
				change(world)
				helpers.assert_eq(world.send(action(world, "diagnostics")).accepted, false)
				helpers.assert_nil(next(world.runs))
			end)
		end
	end)
end)

helpers.describe("download window failure actions, part 2", function()
	helpers.it("refuses when the operation or the report changes during the check", function()
		for _, change in ipairs({ function(world) world.allow.current = false end,
			function(world) world.bridge.retire(1) end }) do
			failed(PROXY, function(world)
				world.on_check = function() change(world) end
				helpers.assert_eq(world.send(action(world, "diagnostics")).accepted, false)
				helpers.assert_nil(next(world.runs))
			end, nil, { can_open_diagnostics = false })
		end
		World.with(function(world)
			local checks = 0
			local opts = producer(world)
			opts.can_open_diagnostics = function()
				checks = checks + 1
				if world.during then world.during() end
				return true
			end
			world.open(opts)
			world.ready()
			world.bridge.complete(1, false, "no", PROXY)
			world.during = function()
				world.during = nil
				world.ready()
			end
			helpers.assert_eq(world.send(action(world, "diagnostics")).accepted, false)
			helpers.assert_nil(world.runs.diagnostics)
		end)
	end)

	helpers.it("belongs to the page that started the operation", function()
		failed(PROXY, function(world)
			world.owner.current = false
			local fresh, state = world.document(), world.new_state()
			local epoch = world.ready(fresh, state).failure_epoch
			local answer = world.send(action(world, "diagnostics", epoch), fresh, state)
			helpers.assert_eq(answer.accepted, false)
			helpers.assert_eq(answer.retried, false)
			helpers.assert_eq(answer.cancelled, false)
			helpers.assert_nil(next(world.runs))
		end)
		failed(PROXY, function(world)
			local probes = 0
			world.on_current = function() probes = probes + 1; return probes < 3 end
			local answer = world.send(action(world, "diagnostics"))
			helpers.assert_eq(answer.accepted, false)
			helpers.assert_eq(answer.cancelled, false)
			helpers.assert_nil(next(world.runs))
		end)
	end)
end)

helpers.describe("download window retry", function()
	helpers.it("redraws a fresh bar before it runs the producer's retry", function()
		failed(PROXY, function(world)
			world.bridge.update(1, 50)
			local seen
			world.on_retry = function() seen = world.last(); return true end
			local answer = world.send(action(world, "retry"))
			helpers.assert_eq(answer.accepted, true)
			helpers.assert_eq(answer.retried, true)
			helpers.assert_eq(world.runs.retry, 1)
			helpers.assert_true(seen:find('setDetail("download_window.starting");update(0,null,null,null,null);}',
				1, true) ~= nil, seen)
			helpers.assert_true(seen:find("done(", 1, true) == nil, seen)
			helpers.assert_true(world.bridge.update(1, 7), "the session runs again")
			helpers.assert_true(world.bridge.complete(1, true))
		end, function(world) world.bridge.update(1, 40, "halfway") end)
	end)

	helpers.it("shows the failure again when the producer refuses the retry", function()
		for _, refusal in ipairs({ function() return false end, function() return "yes" end,
			function() error("busy") end }) do
			failed(PROXY, function(world)
				world.on_retry = refusal
				local answer = world.send(action(world, "retry"))
				helpers.assert_eq(answer.accepted, false)
				helpers.assert_eq(answer.retried, false)
				helpers.assert_true(world.last():find('done(false,"no",null);', 1, true) ~= nil, world.last())
				helpers.assert_eq(offered(world), "retry proxy_settings diagnostics")
				helpers.assert_eq(world.bridge.update(1, 7), false)
			end)
		end
	end)

	helpers.it("keeps the outcome a refusing retry published itself", function()
		failed(PROXY, function(world)
			world.on_retry = function()
				world.bridge.complete(1, false, "the disk is full")
				return false
			end
			helpers.assert_eq(world.send(action(world, "retry")).retried, false)
			helpers.assert_true(world.last():find('done(false,"the disk is full",null);', 1, true) ~= nil,
				world.last())
		end)
	end)
end)

helpers.describe("download window page messages", function()
	helpers.it("answers nothing without a session, a document or a capable host", function()
		World.with(function(world)
			helpers.assert_nil(world.ready())
			world.open()
			helpers.assert_nil(world.bridge.on_message("ready", world.state, nil))
			helpers.assert_nil(world.bridge.on_message("ready", world.state, "context"))
			helpers.assert_nil(world.bridge.on_message("ready", world.state, {}))
			world.owner.current = false
			helpers.assert_nil(world.ready())
			world.owner.current = true
			local host = package.loaded["core.ui.ui.webview_manager"]
			package.loaded["core.ui.ui.webview_manager"] = { document_owner_current = function() return true end }
			helpers.assert_nil(world.ready())
			package.loaded["core.ui.ui.webview_manager"] = host
			host.document_owner_current = nil
			helpers.assert_nil(world.ready())
			helpers.assert_nil(world.send({ action = "cancel", session = 1 }))
		end)
	end)

	helpers.it("needs a pause probe to draw a page", function()
		World.with(function(world)
			world.open()
			for _, state in ipairs({ {}, { is_paused = false } }) do
				helpers.assert_nil(world.ready(world.owner, state))
			end
			helpers.assert_nil(world.bridge.on_message("ready", nil, { document_owner = world.owner }))
			helpers.assert_eq(#world.codes, 0)
		end)
	end)

	helpers.it("redraws the same page only for the same pause owner and probe", function()
		World.with(function(world)
			world.open()
			helpers.assert_true(world.ready().pushed)
			helpers.assert_true(world.ready().pushed)
			helpers.assert_nil(world.ready(world.owner, world.new_state()))
			world.state.is_paused = function() return false end
			helpers.assert_nil(world.ready())
		end)
	end)

	helpers.it("takes a second page only once the first is gone", function()
		World.with(function(world)
			world.open()
			world.ready()
			local fresh = world.document()
			helpers.assert_nil(world.ready(fresh))
			world.on_current = function(owner)
				if owner == world.owner then error("unknown") end
				return true
			end
			helpers.assert_nil(world.ready(fresh))
			world.on_current = function(owner) return owner == world.owner and "gone" or true end
			helpers.assert_nil(world.ready(fresh))
			world.on_current = nil
			world.owner.current = false
			helpers.assert_true(world.ready(fresh).pushed)
		end)
	end)
end)

helpers.describe("download window page messages, part 2", function()
	helpers.it("answers the other messages of the current page only", function()
		World.with(function(world)
			world.open()
			helpers.assert_nil(world.send({ action = "expand", session = 1 }), "not ready yet")
			world.ready()
			helpers.assert_eq(world.send({ action = "expand", session = 1 }).expanded, true)
			helpers.assert_nil(world.send({ action = "expand", session = 1 }, world.document()))
			for _, payload in ipairs({ "expand", { action = "expand" }, { action = "expand", session = 2 } }) do
				local answer = world.send(payload)
				helpers.assert_eq(answer.cancelled, false)
				helpers.assert_eq(answer.retried, false)
				helpers.assert_eq(answer.accepted, false)
				helpers.assert_nil(answer.expanded)
			end
			helpers.assert_nil(world.send({ action = "open_url", session = 1 }))
			helpers.assert_eq(world.logged("debug", "Unknown download action refused.").tag,
				"bridge.download_window")
		end)
	end)
end)
