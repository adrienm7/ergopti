--- tests/unit/ai/engine/ollama/test_archive_installer_lifetime_mutation.lua

--- ==============================================================================
--- MODULE: Archive Installer Lifetime
--- DESCRIPTION:
--- The native owners the installer accepts, who hears its outcome and what a
--- source withdrawn or a reentrant caller leaves behind.
--- ==============================================================================

local helpers = require("tests.helpers")

local World = require("tests.support.ai.ollama_installer_world")
local fixture, world = World.fixture, World.world





-- =================================
-- =================================
-- ======= 1/ Capabilities =========
-- =================================
-- =================================

--- @param capability any What the process port answers.
--- @return table f
local function dispatching(capability)
	return world(function(w) w.ports.process.start = function() return capability end end)
end

--- @return table capability A well-formed native owner that never retires.
local function live()
	return { started = true, cancels = 0, cancel = function(self) self.cancels = self.cancels + 1 end,
		is_settled = function() return false end, on_settled = function() return true end }
end

helpers.describe("archive installer capabilities", function()
	for _, name in ipairs({ "cancel", "is_settled", "on_settled" }) do
		helpers.it("retains the debt of an owner without " .. name, function()
			local capability = live()
			capability[name] = nil
			local f = dispatching(capability)
			helpers.assert_eq(f.operation.result.error, "install_capability_malformed")
			helpers.assert_eq(f.operation.cleanup_error, "install_malformed_capability_debt")
			helpers.assert_eq(f.operation:is_settled(), false)
		end)
	end

	for label, listener in pairs({ refused = function() return false end, raising = function() error("x") end }) do
		helpers.it("cancels an owner whose settlement listener is " .. label, function()
			local capability = live()
			capability.on_settled = listener
			local f = dispatching(capability)
			helpers.assert_eq(f.operation.result.error, "install_settlement_listener_refused")
			helpers.assert_eq(f.operation.cleanup_error, "install_settlement_listener_refused")
			helpers.assert_eq(capability.cancels > 0, true)
		end)
	end

	helpers.it("waits for the running owner after a cancellation and cancels it again on demand", function()
		local capability = live()
		local f = dispatching(capability)
		helpers.assert_eq(f.operation:cancel(), false)
		local once = capability.cancels
		helpers.assert_eq(once > 0, true)
		helpers.assert_eq(f.operation:cancel(), false)
		helpers.assert_eq(capability.cancels, once + 1)
		helpers.assert_eq(f.operation.result.error, "cancelled")
		capability.is_settled = function() return true end
		helpers.assert_eq(f.operation:cancel(), true)
	end)

	helpers.it("keeps the unknown debt of a raising dispatch", function()
		local f = world(function(w) w.ports.process.start = function() error("x") end end)
		helpers.assert_eq(f.operation.result.error, "install_dispatch_exception")
		helpers.assert_eq(f.operation.cleanup_error, "install_unknown_dispatch_debt")
		helpers.assert_eq(f.operation:is_settled(), false)
	end)

	helpers.it("completes once when every step answers inside its own dispatch", function()
		local f = fixture()
		local programs = {}
		local outputs = { "--zero", "GNU tar", "--zstd --no-same-owner --no-same-permissions",
			"--no-clobber --no-target-directory", "Zstandard CLI" }
		local function answer(program, done)
			programs[#programs + 1] = program
			done({ ok = true, exit_code = 0, status = 200, stdout = outputs[#programs] or "" })
			return { started = true, cancel = function() end, is_settled = function() return true end,
				on_settled = function(_, listener) listener() return true end }
		end
		f.ports.process.start = function(program, _, _, done) return answer(program, done) end
		f.ports.http.get_owned = function(_, _, _, done) return answer("HTTP", done) end
		local operation = f.start()
		helpers.assert_eq(operation.result.ok, true)
		helpers.assert_eq(operation:is_settled(), true)
		helpers.assert_eq(#programs, 9)
		helpers.assert_eq(#f.completions, 1)
		helpers.assert_eq(f.cleanup_count, 1)
	end)
end)





-- ==============================
-- ==============================
-- ======= 2/ Who Hears =========
-- ==============================
-- ==============================

helpers.describe("archive installer listeners", function()
	helpers.it("tells each listener once, at settlement or at once afterwards", function()
		local f = world()
		local heard = {}
		helpers.assert_eq(f.operation:on_settled("x"), false)
		helpers.assert_eq(f.operation:on_settled(function() heard[#heard + 1] = "early" end), true)
		helpers.assert_eq(#heard, 0)
		f.through(9)
		helpers.assert_eq(heard, { "early" })
		helpers.assert_eq(f.operation:on_settled(function() heard[#heard + 1] = "late" end), true)
		helpers.assert_eq(heard, { "early", "late" })
		helpers.assert_eq(f.operation:cancel(), true)
		helpers.assert_eq(heard, { "early", "late" })
		helpers.assert_eq(#f.completions, 1)
		helpers.assert_eq(f.cleanup_count, 1)
	end)

	helpers.it("frees the directory only once it settled", function()
		local f = world()
		f.through(9)
		local again = f.start()
		helpers.assert_eq(again.started, true)
		again:cancel()
		f.calls[#f.calls].retire()
	end)

	helpers.it("clears the cleanup debt once the files are retired", function()
		local f = world(function(w) w.cleanup_ok = false end)
		f.through(9)
		helpers.assert_eq(f.operation.cleanup_error, "install_file_cleanup_refused")
		f.cleanup_ok = true
		helpers.assert_eq(f.operation:cancel(), true)
		helpers.assert_eq(f.operation.cleanup_error, nil)
	end)

	helpers.it("retains a transaction whose publication state cannot be read", function()
		local f = world(function(w)
			w.files.published = nil
			setmetatable(w.files, { __index = function(_, key)
				if key == "published" then error("x") end
			end })
			w.files.admit_publication = function() return true end
		end)
		f.through(9)
		helpers.assert_eq(f.operation.cleanup_error, "install_unknown_retirement_debt")
	end)

	helpers.it("survives a listener that asks to cancel while it is told", function()
		local f = world()
		local answers = {}
		f.operation:on_settled(function() answers[#answers + 1] = f.operation:cancel() end)
		f.through(9)
		helpers.assert_eq(answers, { true })
		helpers.assert_eq(f.cleanup_count, 1)
	end)

	helpers.it("feeds the progress observer only numbers, and raises its failure", function()
		local f = world(function(w) w.options.on_progress = "x" end)
		f.through(5)
		-- An observer that is no function is never called
		f.calls[6].options.on_progress(7)
		f.operation:cancel()
		f.calls[6].retire()
		local told = {}
		local g = world(function(w)
			w.options.on_progress = function(bytes)
				told[#told + 1] = bytes
				error("window closed")
			end
		end)
		g.through(5)
		g.calls[6].options.on_progress("x")
		helpers.assert_eq(#told, 0)
		local ok, reason = pcall(g.calls[6].options.on_progress, 7)
		helpers.assert_eq(ok, false)
		helpers.assert_eq(reason:match("install progress observer raised: .*window closed") ~= nil, true)
		g.operation:cancel()
		g.calls[6].retire()
	end)
end)





-- ================================
-- ================================
-- ======= 3/ Withdrawals =========
-- ================================
-- ================================

helpers.describe("archive installer withdrawals", function()
	for allowed = 1, 2 do
		helpers.it("dispatches nothing once the source answered " .. allowed .. " times only", function()
			local asked = 0
			local f = world(function(w)
				w.options.authorized = function()
					asked = asked + 1
					return asked <= allowed
				end
			end)
			helpers.assert_eq(f.operation.result.error, "install_source_stale")
			helpers.assert_eq(f.operation.started, true)
			helpers.assert_eq(f.operation:is_settled(), true)
			helpers.assert_eq(#f.calls, 0)
		end)
	end

	helpers.it("admits no receipt for a withdrawn source", function()
		local f = world()
		f.through(5)
		f.current = false
		f.calls[6].deliver()
		f.calls[6].retire()
		helpers.assert_eq(f.last_size_asset, nil)
	end)

	helpers.it("stops asking the source once the transaction ended", function()
		local asked = 0
		local f = world(function(w)
			w.options.authorized = function() asked = asked + 1 return true end
		end)
		local authorized = f.calls[1].options.authorized
		f.calls[1].deliver({ ok = false })
		f.calls[1].retire()
		local before = asked
		helpers.assert_eq(authorized(), false)
		helpers.assert_eq(asked, before)
	end)

	helpers.it("keeps its first reason when canceled after it failed", function()
		local f = world(function(w) w.cleanup_ok = false end)
		f.through(5)
		f.calls[6].deliver({ ok = false })
		f.calls[6].retire()
		f.cleanup_ok = true
		helpers.assert_eq(f.operation:cancel(), true)
		helpers.assert_eq(f.operation.result.error, "archive_download_failed")
	end)

	helpers.it("leaves the reservation of the running transaction to it", function()
		local f = world()
		helpers.assert_eq(f.start().result.error, "install_owner_busy")
		helpers.assert_eq(f.start().result.error, "install_owner_busy")
		f.operation:cancel()
		f.calls[1].retire()
	end)
end)

helpers.describe("archive installer reentry", function()
	helpers.it("retires once when the files ask to cancel while retiring", function()
		local f = world(function(w) w.cleanup_ok = false end)
		f.through(9)
		local cleanups = 0
		f.files.cleanup = function()
			cleanups = cleanups + 1
			if cleanups == 1 then f.operation:cancel() end
			return false
		end
		f.operation:cancel()
		helpers.assert_eq(cleanups, 1)
	end)

	helpers.it("continues on a receipt delivered after its owner retired", function()
		local f = world()
		local first = f.calls[1]
		first.retired = true
		first.deliver()
		helpers.assert_eq(#f.calls, 2)
		f.operation:cancel()
		f.calls[2].retire()
	end)

	helpers.it("keeps the debt of a transfer that answers no owner", function()
		local f = world(function(w) w.ports.http.get_owned = function() return nil end end)
		f.through(5)
		helpers.assert_eq(f.operation.result.error, "install_capability_malformed")
		helpers.assert_eq(f.operation:is_settled(), false)
	end)

	helpers.it("runs one pass of the steps when every owner is settled as it is observed", function()
		local f = fixture()
		f.cleanup_ok = false
		local outputs = { "--zero", "GNU tar", "--zstd --no-same-owner --no-same-permissions",
			"--no-clobber --no-target-directory", "Zstandard CLI" }
		local dispatched = 0
		local function answer(done)
			dispatched = dispatched + 1
			done({ ok = true, exit_code = 0, status = 200, stdout = outputs[dispatched] or "" })
			return { started = true, cancel = function() end, is_settled = function() return true end,
				on_settled = function(_, listener) listener() return true end }
		end
		f.ports.process.start = function(_, _, _, done) return answer(done) end
		f.ports.http.get_owned = function(_, _, _, done) return answer(done) end
		f.start()
		helpers.assert_eq(dispatched, 9)
		-- The end of the steps retires, then the loop retries the refused cleanup once
		helpers.assert_eq(f.cleanup_count, 2)
	end)

	helpers.it("stops on one withdrawn answer at a step's retirement", function()
		local withdraw = false
		local f = world(function(w)
			w.options.authorized = function()
				if not withdraw then return true end
				withdraw = false
				return false
			end
		end)
		f.calls[1].deliver()
		withdraw = true
		f.calls[1].retire()
		helpers.assert_eq(f.operation.result.error, "install_source_stale")
		helpers.assert_eq(#f.calls, 1)
	end)

	helpers.it("keeps the cancellation as its reason when the canceling step then refuses", function()
		local f = world()
		f.files.publish_command = function()
			f.operation:cancel()
			return nil, "no_room"
		end
		f.through(8)
		helpers.assert_eq(f.operation.result.error, "cancelled")
	end)
end)

helpers.describe("archive installer brief withdrawals", function()
	--- @param refused integer Which answer of the source is the only refusal.
	local function refusing_once(refused, change)
		local asked = 0
		return world(function(w)
			w.options.authorized = function()
				asked = asked + 1
				return asked ~= refused
			end
			if change then change(w) end
		end)
	end

	helpers.it("ends on one refusal just before a dispatch, instead of skipping that step", function()
		local f = refusing_once(3)
		helpers.assert_eq(f.operation.result.error, "install_source_stale")
		helpers.assert_eq(f.operation:is_settled(), true)
		helpers.assert_eq(#f.calls, 0)
	end)

	helpers.it("tries a refused cleanup again when the source is withdrawn before a step", function()
		local cleanups = 0
		local f = refusing_once(2, function(w)
			w.files.cleanup = function()
				cleanups = cleanups + 1
				return cleanups > 1
			end
		end)
		helpers.assert_eq(f.operation.result.error, "install_source_stale")
		helpers.assert_eq(f.operation:is_settled(), true)
		helpers.assert_eq(f.operation.cleanup_error, nil)
	end)
end)
