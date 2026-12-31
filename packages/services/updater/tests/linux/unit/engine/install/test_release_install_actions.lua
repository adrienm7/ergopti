--- tests/unit/updater/engine/install/test_release_install_actions.lua

--- ==============================================================================
--- MODULE: Versions Window Failure Actions
--- DESCRIPTION:
--- A failed download offers the managed-network actions of its own operation,
--- and dispatches one only while that operation and its owner are still live.
--- ==============================================================================

local helpers = require("tests.helpers")
local Install = helpers.load_module("updater.engine.release_install")
local World = require("tests.support.updater.install_session")

local ALIVE = { owner_alive = true, retry_available = true }

--- A session whose download failed, offering actions.
local function failed(overrides, outcome)
	overrides = overrides or {}
	local w
	local base = { failure_contract = function() return World.contract(w) end,
		failure_current = function() return true end,
		failure_owner = function() return "owner" end,
		failure_capabilities = function() return { settings = true, log = "yes" } end,
		failure_action = function(id, owner) w.acted = { id, owner }; return true end }
	for name, port in pairs(overrides) do base[name] = port end
	w = World.world(base)
	w.run("v2", nil, outcome or "network", "timed out", World.RECEIPT)
	return w
end

helpers.describe("managed-network failure of an install", function()
	helpers.it("(versions-failure) reports the classified failure with its operation", function()
		local w = failed()
		local message = w.last()
		helpers.assert_eq({ message.managed_failure, message.failure_report }, { true, { cause = "proxy" } })
		helpers.assert_true(message.operation ~= nil and message.failure_epoch ~= nil)
		helpers.assert_eq(w.receipts, { World.RECEIPT })
		helpers.assert_eq(w.capabilities, { owner_alive = true, retry_available = true, settings = true, log = false })
	end)

	helpers.it("(versions-failure) classifies a failure without a receipt as an empty one", function()
		local w
		w = World.world({ failure_contract = function() return World.contract(w) end })
		w.run("v2", nil, "network", "x", 7)
		helpers.assert_eq(w.receipts, { {} })
		helpers.assert_eq(w.capabilities, { owner_alive = false, retry_available = false })
	end)

	helpers.it("(versions-failure) only a download failure is managed", function()
		local w = failed({}, Install.REASON.verify)
		helpers.assert_eq({ w.last().managed_failure, w.last().operation, #w.receipts }, { nil, nil, 0 })
	end)

	helpers.it("(versions-failure) offers no action without the shared policy", function()
		for _, contract in ipairs({ function() return "x" end, function() error("unreadable") end }) do
			local w = failed({ failure_contract = contract })
			helpers.assert_eq({ w.last().managed_failure, w.last().operation }, { true })
			helpers.assert_true(w.said("error tag The canonical managed-network policy is unavailable"))
			helpers.assert_eq(w.session.failure_action(1, 1, "retry"), false)
		end
	end)

	helpers.it("(versions-failure) offers no action when the failure cannot be classified", function()
		local w
		w = failed({ failure_contract = function()
			local contract = World.contract(w)
			contract.classify = function() error("bad receipt") end
			return contract
		end })
		helpers.assert_eq({ w.last().reason_key, w.last().operation }, { Install.REASON.download })
		helpers.assert_true(w.said("error tag Managed-network native capability inspection failed"))
		for operation = 1, 200 do
			for epoch = 1, 200 do
				helpers.assert_eq(w.session.failure_action(operation, epoch, "settings"), false)
			end
		end
	end)

end)

helpers.describe("managed-network failure overtaken by a newer one", function()
	helpers.it("(versions-failure) an older classification that fails leaves the newer failure its actions", function()
		local w, nested
		w = World.world({ failure_current = function() return true end, failure_action = function() return true end,
			failure_contract = function()
			local contract = World.contract(w)
			local classify = contract.classify
			contract.classify = function(receipt, capabilities)
				if nested then return classify(receipt, capabilities) end
				nested, w.done = true, nil
				w.session.install("v3")
				w.done(nil, "network", "x", World.RECEIPT)
				error("bad receipt")
			end
			return contract
		end })
		w.run("v2", nil, "network", "x", World.RECEIPT)
		local message = w.last()
		helpers.assert_eq(message.tag, "v3")
		helpers.assert_eq(w.session.failure_action(message.operation, message.failure_epoch, "settings"), true)
	end)

	helpers.it("(versions-failure) a newer page or install silences the older failure", function()
		local function silenced(overrides, on_log, expected)
			local w
			local w_overrides = overrides(function() return w end)
			w_overrides.failure_owner = function() return "owner" end
			w = World.world(w_overrides)
			if on_log then w.on_log = function(level) on_log(w, level) end end
			w.run("v2", nil, "network", "x", World.RECEIPT)
			helpers.assert_eq({ w.phases(), #w.receipts }, { expected, 0 })
		end
		silenced(function(get)
			return { failure_contract = function()
				get().session.retire()
				return World.contract(get())
			end }
		end, nil, "backing_up downloading")
		silenced(function(get)
			local started
			return { failure_contract = function()
				local w = get()
				if not started then
					started, w.done = true, nil
					w.session.install("v3")
					w.done("/file")
				end
				return World.contract(w)
			end }
		end, nil, "backing_up downloading backing_up downloading installing restarting")
		silenced(function(get) return { failure_contract = function()
			local w = get()
			return { classify = function() w.session.retire(); return {} end }
		end } end, nil, "backing_up downloading")
		silenced(function() return { failure_contract = function() return "x" end } end, function(w, level)
			if level == "error" and w.said("policy is unavailable") then w.session.retire() end
		end, "backing_up downloading")
		silenced(function(get)
			local started
			return { failure_contract = function()
				if not started then started = true; get().done = nil; get().session.install("v3") end
				return nil
			end }
		end, nil, "backing_up downloading backing_up downloading")
	end)
end)

local function ids(w) local m = w.last(); return m.operation, m.failure_epoch end

helpers.describe("failure action", function()
	helpers.it("(versions-action) dispatches an offered action to its own native owner", function()
		local w = failed()
		local operation, epoch = ids(w)
		helpers.assert_eq(w.session.failure_action(operation, epoch, "settings"), true)
		helpers.assert_eq(w.acted, { "settings", "owner" })
		helpers.assert_eq(w.asked[1], "proxy")
		helpers.assert_eq({ w.asked[2].owner_alive, w.asked[2].retry_available }, { true, true })
	end)

	helpers.it("(versions-action) refuses another operation, epoch or action", function()
		local w = failed()
		local operation, epoch = ids(w)
		for _, case in ipairs({ { operation + 1, epoch, "settings" }, { operation, epoch + 1, "settings" },
			{ operation, epoch, "open" }, { operation, epoch, 7 } }) do
			helpers.assert_eq(w.session.failure_action(case[1], case[2], case[3]), false)
		end
		helpers.assert_nil(w.acted)
		for _, port in ipairs({ { failure_action = false }, { failure_action = function() return "yes" end } }) do
			local other = failed(port)
			helpers.assert_eq(other.session.failure_action(ids(other), select(2, ids(other)), "settings"), false)
		end
	end)

	helpers.it("(versions-action) refuses once the page or the owner is gone", function()
		local function refused(w, what)
			local operation, epoch = ids(w)
			helpers.assert_eq(w.session.failure_action(operation, epoch, "settings"), false, what)
			helpers.assert_nil(w.acted, what)
		end
		local w = failed()
		local operation, epoch = ids(w)
		w.session.retire()
		helpers.assert_eq(w.session.failure_action(operation, epoch, "settings"), false)
		refused(failed({ failure_current = false }), "no liveness port")
		refused(failed({ failure_current = function() return "yes" end }), "not live")
		local running = failed()
		operation, epoch = ids(running)
		running.done = nil
		running.session.install("v3")
		helpers.assert_eq(running.session.failure_action(operation, epoch, "settings"), false)
		local closing
		closing = failed({ failure_current = function()
			if closing and closing.close then closing.session.retire() end
			return true
		end })
		closing.close = true
		refused(closing, "retired by the liveness probe")
		local asked
		asked = failed({ failure_capabilities = function()
			if asked and asked.close then asked.session.retire() end
			return "unreadable"
		end })
		asked.close = true
		refused(asked, "retired by the capability probe")
		helpers.assert_eq({ asked.asked[2].owner_alive, asked.asked[2].retry_available }, { false, false })
	end)

	helpers.it("(versions-action) offers no retry to a build that may no longer install", function()
		local w = failed()
		w.ports.blocked = function() return "source_run" end
		local operation, epoch = ids(w)
		w.session.failure_action(operation, epoch, "settings")
		helpers.assert_eq({ w.asked[2].owner_alive, w.asked[2].retry_available }, { false, false })
	end)

end)

helpers.describe("failure action overtaken", function()
	helpers.it("(versions-action) a probe that failed a newer install leaves the older action refused", function()
		local w, nested
		w = failed({ failure_capabilities = function()
			if w and w.probe and not nested then
				nested, w.done = true, nil
				w.session.install("v3")
				w.done(nil, "network", "x", World.RECEIPT)
			end
			return {}
		end })
		local operation, epoch = ids(w)
		w.probe = true
		helpers.assert_eq(w.session.failure_action(operation, epoch, "settings"), false)
		helpers.assert_nil(w.acted)
	end)

	helpers.it("(versions-retry) a retry the host refuses is not offered twice", function()
		local admitted = true
		local w = failed({ acceptance_owner = function() return 1 end,
			acceptance_current = function() return admitted end })
		local operation, epoch = ids(w)
		admitted = false
		helpers.assert_eq(w.session.failure_action(operation, epoch, "retry"), false)
		admitted = true
		helpers.assert_eq(w.session.failure_action(operation, epoch, "retry"), false)
		helpers.assert_eq(w.count("backup"), 1)
	end)

	helpers.it("(versions-retry) retries the same release once", function()
		local w = failed()
		local operation, epoch = ids(w)
		helpers.assert_eq(w.session.failure_action(operation, epoch, "retry"), true)
		helpers.assert_eq({ w.count("backup"), w.last().phase, w.last().tag }, { 2, "downloading", "v2" })
		helpers.assert_nil(w.acted)
		w.done(nil, "network", "x", World.RECEIPT)
		helpers.assert_eq(w.session.failure_action(operation, epoch, "retry"), false)
	end)
end)

helpers.describe("restorable pre-install backup", function()
	helpers.it("(versions-restore) is the newest pre-install backup, or nothing", function()
		helpers.assert_nil(Install.restorable_backup(nil))
		helpers.assert_nil(Install.restorable_backup({ latest = function() return nil end }))
		local kind
		helpers.assert_eq(Install.restorable_backup({ latest = function(asked)
			kind = asked
			return { id = "b1", created_at = 5, tag = "v1", path = "/private" }
		end }), { id = "b1", created_at = 5, tag = "v1" })
		helpers.assert_eq(kind, "pre_install")
	end)
end)

helpers.describe("questions a failed operation still asks", function()
	helpers.it("(versions-failure) numbers the first operation and the first failure of a start 1", function()
		local name = "updater.engine.release_install"
		local restore = helpers.keep_loaded({ name })
		package.loaded[name] = nil
		local Fresh = require(name)
		restore()
		local w
		w = World.world({ failure_contract = function() return World.contract(w) end })
		Fresh.new(w.ports).install("v2", "main")
		w.done(nil, "network", "timed out", World.RECEIPT)
		helpers.assert_eq({ w.last().operation, w.last().failure_epoch }, { 1, 1 })
	end)

	helpers.it("(versions-failure) reads no action for a click that is not its own", function()
		local alive = true
		local w = failed({ failure_current = function() return alive end })
		local operation, epoch = w.last().operation, w.last().failure_epoch
		w.asked = nil
		helpers.assert_eq(w.session.failure_action(operation, epoch + 1, "settings"), false)
		helpers.assert_eq(w.session.failure_action(operation, epoch, 7), false)
		alive = false
		helpers.assert_eq(w.session.failure_action(operation, epoch, "settings"), false)
		helpers.assert_nil(w.asked)
		alive = true
		helpers.assert_eq(w.session.failure_action(operation, epoch, "settings"), true)
	end)

	helpers.it("(versions-failure) asks an operation another failure replaced nothing more", function()
		local w, operations, asked = nil, 0, {}
		w = World.world({
			failure_owner = function() operations = operations + 1; return operations end,
			failure_current = function(owner) asked[#asked + 1] = owner; return true end,
			failure_action = function() w.acted = true; return true end,
			failure_contract = function()
				local contract = World.contract(w)
				contract.actions = function()
					w.run("v3", nil, "network", "timed out", World.RECEIPT)
					asked = {}
					return { { id = "settings" } }
				end
				return contract
			end,
		})
		w.run("v2", nil, "network", "timed out", World.RECEIPT)
		helpers.assert_eq(w.session.failure_action(w.last().operation, w.last().failure_epoch, "settings"), false)
		helpers.assert_eq({ operations, asked, w.acted }, { 2, {} })
	end)
end)
