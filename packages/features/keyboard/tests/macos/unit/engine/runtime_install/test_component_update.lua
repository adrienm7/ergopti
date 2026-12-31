--- tests/unit/keyboard/engine/runtime_install/test_component_update.lua

--- ==============================================================================
--- MODULE: Keyboard Component Update Offer
--- DESCRIPTION:
--- An update of the app can leave a keyboard component (the owned remap
--- runtime) that no longer fits. Drives the owner's real state observer and the
--- real dialog from what each earlier version leaves on a Mac: the 1.2.0
--- component in a former folder (.7), the one of the 1.2.1 prereleases (.9),
--- the pinned one (.11) and none.
--- ==============================================================================

local helpers = require("tests.helpers")

local ENGINE = "keyboard.engine"
local STUBBED = {
	"core.timing.engine.deferred_work", "core.ui.engine.dialog_util", "core.fs.adapters.storage",
	"core.fs.adapters.file_system", "core.lifecycle.engine.dev_source",
	"onboarding.adapters.accessibility_permission", "keyboard.engine.runtime.component_update",
	"diagnostics.adapters.runtime_owner_ports", "ai.ui.owned_runtime_install", ENGINE,
}

local RUNTIME = require("core.fs._generated.app_dirs").owned_runtime

-- What a start finds, and the block its owner then reports.
local MACS = {
	former = { folder = RUNTIME.macos_former_system_folder_names[2], state = "unavailable", reason = "runtime_not_installed" },
	outdated = { folder = RUNTIME.macos_system_folder_name, state = "failed", reason = "capture_identity_refused" },
	current = { folder = RUNTIME.macos_system_folder_name, state = "ready" },
	none = { state = "unavailable", reason = "runtime_not_installed" },
}

--- Runs `body` on a Mac whose storage outlives its starts.
--- @param mac table One of MACS.
--- @param body function fn(world).
local function on_mac(mac, body)
	local saved = {}
	for _, name in ipairs(STUBBED) do saved[name] = package.loaded[name] or false; package.loaded[name] = nil end
	local i18n = require("core.i18n.engine.i18n")
	local world = { stored = {}, alerts = {}, notices = {}, installs = 0, trusted = true, answer = "common.later" }
	package.loaded["core.timing.engine.deferred_work"] = {
		after = function(_, fn) world.pending[#world.pending + 1] = fn; return true end,
	}
	package.loaded["core.ui.engine.dialog_util"] = {
		block_alert = function(title, message)
			world.alerts[#world.alerts + 1] = { title = title, body = message }
			return i18n.get(world.answer)
		end,
	}
	package.loaded["core.fs.adapters.storage"] = {
		get = function(key) return world.stored[key] end,
		set = function(key, value) world.stored[key] = value; return true end,
	}
	package.loaded["core.fs.adapters.file_system"] = setmetatable({
		exists = function(path) return mac.folder ~= nil
			and path:find("/Library/Application Support/" .. mac.folder .. "/", 1, true) ~= nil
			or path == "/Library/Application Support/" .. tostring(mac.folder) end,
		expand_path = function(path) return path end,
		delete = function() return true end,
	}, { __index = function() return function() return true end end })
	package.loaded["core.lifecycle.engine.dev_source"] = { is_active = function() return false end }
	package.loaded["onboarding.adapters.accessibility_permission"] = { is_trusted = function() return world.trusted end }
	package.loaded[ENGINE] = {
		OWNED_INSTALL_REASONS = { runtime_not_installed = true, capture_identity_refused = true },
		owned_runtime_status = function() return { state = mac.state, reason = mac.reason } end,
		readmit_owned_runtime = function() return true end,
		install_owned_runtime = function(on_done) world.installs, world.finish = world.installs + 1, on_done; return true end,
	}
	--- One start of the app: the owner reports its block, then the main loop runs.
	function world.start()
		world.pending = {}
		package.loaded["diagnostics.adapters.runtime_owner_ports"] = nil
		local Ports = require("diagnostics.adapters.runtime_owner_ports")
		local observe = Ports.automatic_observer(function(text) world.notices[#world.notices + 1] = text end)
		observe("starting")
		observe(mac.state, mac.reason)
		observe(mac.state, mac.reason)
		helpers.assert_eq(#world.alerts, world.seen or 0, "no modal dialog opens inside the owner's callback")
		for _, fn in ipairs(world.pending) do fn() end
		world.seen = #world.alerts
	end
	local ok, failure = pcall(body, world, i18n)
	for name, value in pairs(saved) do package.loaded[name] = value or nil end
	assert(ok, failure)
end

helpers.describe("keyboard component update at start (component-update-offer)", function()
	for _, name in ipairs({ "former", "outdated" }) do
		helpers.it("tells at once, and once per start, that the " .. name .. " component must be updated", function()
			on_mac(MACS[name], function(world, i18n)
				world.start()
				helpers.assert_eq(#world.alerts, 1)
				helpers.assert_eq(world.alerts[1].title, i18n.get("karabiner.owned_update.title"))
				helpers.assert_eq(world.alerts[1].body, i18n.get("karabiner.owned_update.body"))
				helpers.assert_eq(#world.notices, 0, "one message, not a notice beside it")
				helpers.assert_eq(world.installs, 0, "nothing asks for a password before the click")
			end)
		end)

		helpers.it("remembers « Later » for the " .. name .. " component", function()
			on_mac(MACS[name], function(world)
				world.start()
				world.start()
				helpers.assert_eq(#world.alerts, 1, "the next start does not ask again")
				helpers.assert_eq(#world.notices, 0)
			end)
		end)

		helpers.it("offers the " .. name .. " update again after a canceled prompt or a failed install", function()
			for _, reason in ipairs({ "install_cancelled", "install_failed" }) do
				on_mac(MACS[name], function(world)
					world.answer = "karabiner.owned_update.confirm"
					world.start()
					helpers.assert_eq(world.installs, 1, "one button runs the update")
					world.finish(false, reason)
					world.start()
					helpers.assert_eq(#world.alerts, 2, reason)
					helpers.assert_eq(world.installs, 2, reason)
				end)
			end
		end)
	end

	helpers.it("announces the Accessibility request in the same message when it is due", function()
		on_mac(MACS.former, function(world, i18n)
			world.trusted = false
			world.start()
			helpers.assert_eq(#world.alerts, 1)
			helpers.assert_contains(world.alerts[1].body, i18n.get("karabiner.owned_update.body"))
			helpers.assert_contains(world.alerts[1].body, i18n.get("karabiner.owned_update.permission"))
		end)
	end)

	helpers.it("says nothing on a Mac with the pinned component, or one that never had any", function()
		for _, name in ipairs({ "current", "none" }) do
			on_mac(MACS[name], function(world)
				world.start()
				helpers.assert_eq(#world.alerts, 0, name)
				helpers.assert_eq(#world.notices, 0, name)
			end)
		end
	end)

	helpers.it("asks again when a later version pins another component", function()
		on_mac(MACS.outdated, function(world)
			world.start()
			for key in pairs(world.stored) do world.stored[key] = "16.3.0-earlier.1" end
			world.start()
			helpers.assert_eq(#world.alerts, 2)
		end)
	end)

	helpers.it("withdraws the admission a refused component had, so no rule is generated for it", function()
		-- keyboard.engine regenerates only while the owner is admitted (test_runtime_dormant).
		local Fixture = require("tests.support.keyboard.runtime_owner_fixture")
		local owner, world = Fixture.admitted(function(w)
			w.ports.artifact.fetch = function(callback) callback(true, "/payload") end
			w.ports.artifact.installed_matches = function(_, callback) callback(false) end
		end)
		helpers.assert_eq(owner.admitted(), true)
		Fixture.start_peers(owner)
		world.lost_callback("bridge exited")
		helpers.assert_eq(owner.status().reason, "capture_identity_refused")
		helpers.assert_eq(owner.admitted(), false)
	end)
end)
