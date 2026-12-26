--- tests/unit/keyboard/engine/enable_transaction/test_owned_runtime_requests.lua

--- ==============================================================================
--- MODULE: Requests About Ergopti's Own Karabiner Runtime
--- DESCRIPTION:
--- The install, the service repair and the driver update each run only for the
--- block they resolve, on a boot that runs Ergopti's own runtime. Any other
--- state refuses them by name, starts nothing and answers no callback.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.keyboard.enabled_state_world")

local PORTS = "diagnostics.adapters.runtime_owner_ports"
local PORT_MODULES = { PORTS, "keyboard.adapters.runtime.activation" }

--- Loads a bridge with doubles of the runtime's native ports.
--- @param owned boolean Whether this boot selected Ergopti's own runtime.
--- @param body function Receives the world, the started native requests and the
---   mutable runtime { status, marker, reconciled }.
local function with_runtime(owned, body)
	helpers.with_stub_scope(PORT_MODULES, function()
		local started = {}
		local runtime = { marker = true, reconciled = 0, reconcile_result = true }
		local function native(name)
			return function(on_done) started[#started + 1] = { name = name, on_done = on_done } end
		end
		package.loaded[PORTS] = {
			virtual_hid_version = function() return "6.4.0" end,
			update_virtual_hid = native("update"),
			install_runtime = native("install"),
			repair_runtime = native("repair"),
			install_journal = function() return "journal" end,
			marker = function() return { get = function() return runtime.marker end } end,
		}
		World.with_world({}, function(world)
			local slot = world.remap._owned
			if owned then
				slot.selected = function() return true end
				slot.owner = { status = function() return { state = "failed", reason = runtime.reason } end }
			end
			slot.reconcile = function()
				runtime.reconciled = runtime.reconciled + 1
				return runtime.reconcile_result
			end
			body(world, started, runtime)
		end)
	end)
end

local REQUESTS = {
	{ call = "install_owned_runtime", native = "install", refusal = "Owned runtime install refused",
		reasons = { "runtime_not_installed", "virtual_hid_absent", "capture_identity_refused" } },
	{ call = "repair_owned_runtime", native = "repair", refusal = "Owned runtime service repair refused",
		reasons = { "runtime_job_not_loaded" } },
	{ call = "update_virtual_hid_driver", native = "update", refusal = "VirtualHIDDevice update refused",
		reasons = { "virtual_hid_incompatible" } },
}

helpers.describe("a request about Ergopti's own Karabiner runtime", function()
	helpers.it("runs its native step for exactly the blocks it resolves", function()
		with_runtime(true, function(world, started, runtime)
			for _, request in ipairs(REQUESTS) do
				for _, reason in ipairs(request.reasons) do
					runtime.reason = reason
					local on_done, answers = World.recorder()
					helpers.assert_eq(world.remap[request.call](on_done), true, reason)
					helpers.assert_eq(started[#started].name, request.native)
					helpers.assert_true(rawequal(started[#started].on_done, on_done))
					helpers.assert_eq(answers, {}, "the native step answers")
				end
			end
			helpers.assert_eq(#started, 5)
			helpers.assert_eq(world.logged("error", "refused"), 0)
		end)
	end)

	helpers.it("is refused by name for another block, and starts nothing", function()
		with_runtime(true, function(world, started, runtime)
			for _, request in ipairs(REQUESTS) do
				runtime.reason = "other_karabiner_running"
				local on_done, answers = World.recorder()
				helpers.assert_eq(world.remap[request.call](on_done), false, request.call)
				helpers.assert_eq(world.logged("error", request.refusal), 1)
				helpers.assert_eq(answers, {})
			end
			world.remap._owned.owner = nil
			for _, request in ipairs(REQUESTS) do
				helpers.assert_eq(world.remap[request.call](World.recorder()), false, request.call)
			end
			helpers.assert_eq(started, {})
		end)
	end)

	helpers.it("is refused on a boot that uses the shared runtime", function()
		with_runtime(false, function(world, started, runtime)
			world.remap._owned.owner = { status = function() return { state = "failed", reason = runtime.reason } end }
			for _, request in ipairs(REQUESTS) do
				runtime.reason = request.reasons[1]
				helpers.assert_eq(world.remap[request.call](World.recorder()), false, request.call)
			end
			helpers.assert_eq(started, {})
		end)
	end)

	helpers.it("needs a completion callback", function()
		with_runtime(true, function(world, started)
			for _, request in ipairs(REQUESTS) do
				local ok, err = pcall(world.remap[request.call])
				helpers.assert_eq(ok, false)
				helpers.assert_contains(tostring(err), request.call .. "(): a completion callback is required")
			end
			helpers.assert_eq(started, {})
		end)
	end)
end)

helpers.describe("what the menu reads about Ergopti's own Karabiner runtime", function()
	helpers.it("the pinned driver, the install journal and the closed Karabiner", function()
		with_runtime(true, function(world, _, runtime)
			helpers.assert_eq(world.remap.owned_runtime_selected(), true)
			helpers.assert_eq(world.remap.owned_virtual_hid_version(), "6.4.0")
			helpers.assert_eq(world.remap.owned_install_journal(), "journal")
			helpers.assert_eq(world.remap.user_karabiner_closed(), true)
			runtime.marker = "unreadable"
			helpers.assert_eq(world.remap.user_karabiner_closed(), false)
		end)
		with_runtime(false, function(world)
			helpers.assert_eq(world.remap.owned_runtime_selected(), false)
			helpers.assert_eq(world.remap.user_karabiner_closed(), false, "a shared boot closes no Karabiner")
		end)
	end)

	helpers.it("only a block the user can lift is a user block", function()
		World.with_world({}, function(world)
			local cases = {
				{ "owned-runtime-virtual_hid_incompatible", true },
				{ "owned-runtime-runtime_not_installed", true },
				{ "owned-runtime-capture_lost", false },
				{ "virtual_hid_incompatible", false },
				{ "owned-runtime-", false },
				{ nil, false },
				{ 12, false },
			}
			for index = 1, 7 do
				helpers.assert_eq(world.remap._owned_user_block(cases[index][1]), cases[index][2], "case " .. index)
			end
		end)
	end)
end)

helpers.describe("Ergopti's own runtime follows what the user changed", function()
	helpers.it("is admitted again in place after its install", function()
		with_runtime(true, function(world, _, runtime)
			helpers.assert_eq(world.remap.readmit_owned_runtime(), true)
			runtime.reconcile_result = false
			helpers.assert_eq(world.remap.readmit_owned_runtime(), false)
			helpers.assert_eq(runtime.reconciled, 2)
		end)
		with_runtime(false, function(world, _, runtime)
			helpers.assert_eq(world.remap.readmit_owned_runtime(), false)
			helpers.assert_eq(runtime.reconciled, 0)
			helpers.assert_eq(world.logged("error", "readmission refused"), 1)
		end)
	end)

	helpers.it("applies the consent to close another Karabiner once it is saved", function()
		with_runtime(true, function(world, _, runtime)
			helpers.assert_eq(world.remap.set_close_other_instances(true), true)
			helpers.assert_eq(runtime.reconciled, 1)
			helpers.assert_eq(world.logged("error", "could not follow the close option"), 0)
			runtime.reconcile_result = false
			helpers.assert_eq(world.remap.set_close_other_instances(false), true, "the choice stays saved")
			helpers.assert_eq(world.logged("error", "could not follow the close option"), 1)
			world.calls.set_save_succeeds(false)
			helpers.assert_eq(world.remap.set_close_other_instances(true), false)
			helpers.assert_eq(runtime.reconciled, 2, "a refused save applies nothing")
		end)
		with_runtime(false, function(world, _, runtime)
			helpers.assert_eq(world.remap.set_close_other_instances(true), true)
			helpers.assert_eq(runtime.reconciled, 0)
		end)
	end)
end)
