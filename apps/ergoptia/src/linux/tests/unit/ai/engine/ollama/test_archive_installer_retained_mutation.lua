--- tests/unit/ai/engine/ollama/test_archive_installer_retained_mutation.lua

--- ==============================================================================
--- MODULE: Retained Archive Installer Refusals
--- DESCRIPTION:
--- Each failure of the retained installation path: what it reports, whether the
--- transaction settles, which native debt it keeps and what the ports are given.
--- ==============================================================================

local helpers = require("tests.helpers")

helpers.load_module("ai.engine.ollama.archive_installer")
local fixture = helpers.load_module("tests.support.ai.ollama_retained_fixture")

local STAGE = "/controlled/private-stage"

--- @param change function|nil change(f) before the transaction starts.
--- @return table f A started retained transaction.
local function world(change)
	local f = fixture()
	if change then change(f) end
	f.start()
	return f
end

--- @return table f A transaction run up to the step at `index`, not yet answered.
local function at(index, change)
	local f = world(change)
	if index > 1 then f.through(index - 1) end
	return f
end

local function settle(f, index)
	local call = f.calls[index or #f.calls]
	call.deliver()
	call.retire()
end

--- Asserts the reason, the settlement and the debt of a finished transaction.
local function ended(f, reason, debt)
	helpers.assert_eq(f.operation.result.error, reason)
	helpers.assert_eq(f.operation.cleanup_error, debt)
	helpers.assert_eq(f.operation:is_settled(), debt == nil)
end





-- ================================
-- ================================
-- ======= 1/ Admission ===========
-- ================================
-- ================================

helpers.describe("retained installer admission", function()
	local rows = {
		{ "a factory that is no table", function(f) f.ports.archive_factory = "x" end },
		{ "a factory without the artifact", function(f) f.ports.archive_factory = {} end },
		{ "no master budget", function(f) f.options.budget = "x" end },
		{ "a budget without a deadline", function(f) f.options.budget.deadline_ms = 5 end },
		{ "a raising factory", function(f) f.ports.archive_factory.native_ollama_artifact = function() error("x") end end },
		{ "an artifact that is no table", function(f)
			f.ports.archive_factory.native_ollama_artifact = function() return "x" end
		end },
	}
	for _, name in ipairs({ "reserve_ollama", "seal_and_adopt", "cancel_transfer", "retire_artifact", "artifact_settled",
		"on_artifact_settled", "begin_ollama_install", "install_current", "install_feed", "finish_install" }) do
		rows[#rows + 1] = { "an artifact without " .. name, function(f) f.registry[name] = nil end }
	end
	for _, row in ipairs(rows) do
		helpers.it("refuses " .. row[1], function()
			local f = world(row[2])
			ended(f, "install_retained_port_unavailable", nil)
			helpers.assert_eq(f.operation.started, false)
			helpers.assert_eq(#f.calls, 0)
		end)
	end

	helpers.it("needs the owned download port", function()
		local f = world(function(w) w.ports.http.download_output_owned = nil end)
		ended(f, "install_port_unavailable", nil)
	end)

	helpers.it("needs no owned request and no legacy file method", function()
		local f = world(function(w)
			w.ports.http.get_owned, w.files.prepare = nil, nil
		end)
		helpers.assert_eq(f.operation.started, true)
		f.operation:cancel()
		settle(f, 1)
		ended(f, "cancelled", nil)
	end)
end)





-- ================================
-- ================================
-- ======= 2/ Download ============
-- ================================
-- ================================

helpers.describe("retained download", function()
	--- @return table f A transaction about to prepare its download.
	local function download(change)
		local f = at(4, change)
		settle(f, 4)
		return f
	end

	local refusals = {
		{ "a refused stage", "no_room", function(f) f.files.prepare_retained = function() return nil, "no_room" end end },
		{ "a source withdrawn while staging", "install_source_stale", function(f)
			f.files.prepare_retained = function() f.source = false return { stage = STAGE } end
		end },
		{ "no reserved brand", "install_retained_output_unavailable", function(f)
			f.registry.reserve_ollama = function() return nil end
		end },
		{ "a brand without an output", "install_retained_output_unavailable", function(f) f.refuse_target = true end },
		{ "a spent deadline", "install_budget_exhausted", function(f) f.deadline = "x" end },
		{ "an unreadable deadline", "install_budget_exhausted", function(f)
			f.options.budget.deadline_ms = function() error("x") end
		end },
		{ "a source withdrawn while the deadline is read", "install_budget_exhausted", function(f)
			f.options.budget.deadline_ms = function() f.source = false return 700 end
		end },
	}
	for _, row in ipairs(refusals) do
		helpers.it("downloads nothing after " .. row[1], function()
			local f = download(row[3])
			helpers.assert_eq(#f.calls, 4)
			helpers.assert_eq(f.operation:is_settled(), true)
			helpers.assert_eq(f.operation.result.ok, false)
			ended(f, row[2], nil)
			helpers.assert_eq(f.operation.result.installed, false)
		end)
	end

	local debts = {
		{ "an allocation that is no brand", function(f) f.registry.reserve_ollama = function() return "x" end end },
		{ "a raising allocation", function(f) f.registry.reserve_ollama = function() error("x") end end },
		{ "a refused settlement subscription", function(f) f.registry.on_artifact_settled = function() return false end end },
		{ "a raising settlement subscription", function(f) f.registry.on_artifact_settled = function() error("x") end end },
	}
	for _, row in ipairs(debts) do
		helpers.it("keeps the native debt of " .. row[1], function()
			local f = download(function(w)
				-- An artifact that would agree to anything, so only the installer holds back
				w.registry.on_artifact_settled = function() return true end
				w.registry.retire_artifact = function() return true end
				w.registry.artifact_settled = function() return true end
				row[2](w)
			end)
			helpers.assert_eq(f.operation.result.error, "install_dispatch_exception")
			helpers.assert_eq(f.operation:is_settled(), false)
			helpers.assert_eq(f.operation.cleanup_error ~= nil, true)
			helpers.assert_eq(f.cleanup, 0)
			helpers.assert_eq(#f.calls, 4)
		end)
	end

	helpers.it("asks for an owned TLS download and caps the progress it reports", function()
		local told = {}
		local f = download(function(w) w.options.on_progress = function(done, total) told[#told + 1] = { done, total } end end)
		local options = f.calls[5].options
		helpers.assert_eq(options.follow_redirects, true)
		helpers.assert_eq(options.https_only, true)
		helpers.assert_eq(options.timeout_ms, 600)
		options.on_progress(9)
		helpers.assert_eq(told, { { 3, 3 } })
		f.operation:cancel()
		settle(f, 5)
	end)

	helpers.it("passes no progress port without an observer", function()
		local f = download()
		helpers.assert_eq(f.calls[5].options.on_progress, nil)
		f.operation:cancel()
		settle(f, 5)
	end)

	local failures = {
		{ "a failed transfer", { ok = false, status = 200 } },
		{ "another status", { ok = true, status = 206 } },
		{ "no result table", "x" },
	}
	for _, row in ipairs(failures) do
		helpers.it("stops the transfer after " .. row[1], function()
			local f = download()
			f.calls[5].deliver(row[2], f.completion)
			f.calls[5].retire()
			ended(f, "archive_download_failed", nil)
			helpers.assert_eq(f.artifact_signalled, true)
		end)
	end

	helpers.it("settles once a late artifact retirement is announced", function()
		local f = download(function(w) w.registry.artifact_settled = function() return w.released == true end end)
		f.calls[5].deliver({ ok = false })
		f.calls[5].retire()
		ended(f, "archive_download_failed", "install_artifact_cleanup_pending")
		f.released = true
		f.artifact_listener()
		ended(f, "archive_download_failed", nil)
	end)

	for label, answer in pairs({ refuses = function() return false end, raises = function() error("x") end }) do
		helpers.it("waits while the artifact " .. label .. " its retirement", function()
			local f = download(function(w)
				w.registry.retire_artifact = answer
				w.registry.artifact_settled = function() return true end
			end)
			f.calls[5].deliver({ ok = false })
			f.calls[5].retire()
			ended(f, "archive_download_failed", "install_artifact_cleanup_pending")
			helpers.assert_eq(f.cleanup, 0)
		end)
		helpers.it("waits while the artifact " .. label .. " to report itself settled", function()
			local f = download(function(w) w.registry.artifact_settled = answer end)
			f.calls[5].deliver({ ok = false })
			f.calls[5].retire()
			ended(f, "archive_download_failed", "install_artifact_cleanup_pending")
			helpers.assert_eq(f.cleanup, 0)
		end)
	end

	helpers.it("signals no transfer on success and admits no work once cancelled", function()
		local f = download()
		local authorized = f.calls[5].options.authorized
		helpers.assert_eq(f.artifact_signalled, nil)
		helpers.assert_eq(authorized(), true)
		f.operation:cancel()
		helpers.assert_eq(authorized(), false)
		settle(f, 5)
	end)
end)





-- =====================================
-- =====================================
-- ======= 3/ Seal And Extract =========
-- =====================================
-- =====================================

helpers.describe("retained seal and extraction", function()
	--- @return table f A transaction about to seal its downloaded archive.
	local function seal(change)
		local f = at(5, change)
		settle(f, 5)
		return f
	end

	--- @return table f A transaction about to extract.
	local function extract(change)
		local f = seal(change)
		settle(f, 6)
		return f
	end

	helpers.it("needs a deadline to seal", function()
		for _, spoil in ipairs({
			function(f) f.deadline = "x" end,
			function(f) f.options.budget.deadline_ms = function() error("x") end end,
		}) do
			local f = at(5)
			spoil(f)
			settle(f, 5)
			ended(f, "install_budget_exhausted", nil)
			helpers.assert_eq(#f.calls, 5)
		end
	end)

	local digests = {
		{ "an empty path", "" },
		{ "a path that is no text", 5 },
		{ "a reason beside the path", "/a", "mismatch" },
		{ "a receipt beside the path", "/a", nil, {} },
	}
	for _, row in ipairs(digests) do
		helpers.it("refuses a sealed archive answering " .. row[1], function()
			local f = seal(function(w)
				w.registry.seal_and_adopt = function(_, _, _, _, done)
					done(row[2], row[3], row[4])
					return { started = true, cancel = function() end, is_settled = function() return true end,
						on_settled = function() return true end }
				end
			end)
			ended(f, "archive_checksum_mismatch", nil)
		end)
	end

	--- @return function change Replaces the stage check once the install token exists.
	local function after_begin(stage_check)
		return function(f)
			local begin = f.registry.begin_ollama_install
			f.registry.begin_ollama_install = function(...)
				local token = begin(...)
				f.files.retained_stage = stage_check
				return token
			end
		end
	end

	local refusals = {
		{ "an install that is not verified", "archive_not_verified", function(f)
			f.registry.begin_ollama_install = function() return nil end
		end },
		{ "a stage refused", "no_stage", after_begin(function() return nil, "no_stage" end) },
		{ "another stage", "install_stage_changed", after_begin(function() return "/other" end) },
		{ "no extraction child", "archive_extraction_refused", function(f)
			f.registry.install_feed = function() return nil end
		end },
	}
	for _, row in ipairs(refusals) do
		helpers.it("extracts nothing from " .. row[1], function()
			local f = extract(row[3])
			helpers.assert_eq(f.operation.result.error, row[2])
			helpers.assert_eq(#f.calls, f.installing and 7 or 6)
		end)
	end

	local function child()
		return { cancel = function() end, is_settled = function() return true end, on_settled = function() return true end }
	end
	for _, name in ipairs({ "cancel", "is_settled", "on_settled" }) do
		helpers.it("keeps the debt of an extraction child without " .. name, function()
			local f = extract(function(w)
				w.registry.install_feed = function()
					local partial = child()
					partial[name] = nil
					return partial
				end
			end)
			helpers.assert_eq(f.operation.result.error, "install_dispatch_exception")
			helpers.assert_eq(f.operation:is_settled(), false)
		end)
	end

	helpers.it("keeps the debt of an extraction child that is no table", function()
		local f = extract(function(w) w.registry.install_feed = function() return "x" end end)
		helpers.assert_eq(f.operation.result.error, "install_dispatch_exception")
	end)

	helpers.it("cancels the extraction child itself", function()
		local f = extract()
		f.operation:cancel()
		helpers.assert_eq(f.calls[7].signals > 0, true)
	end)

	helpers.it("admits extraction only while the stage and the authority hold", function()
		local phases = {}
		local f = seal(function(w)
			local begin = w.registry.begin_ollama_install
			w.registry.begin_ollama_install = function(brand, transaction, admission, execution)
				phases.admission = admission
				return begin(brand, transaction, admission, execution)
			end
		end)
		settle(f, 6)
		helpers.assert_eq(phases.admission(), true)
		f.files.retained_stage = function() return "/other" end
		helpers.assert_eq(phases.admission(), false)
		local asked = 0
		f.files.retained_stage = function() asked = asked + 1 return STAGE end
		f.source = false
		helpers.assert_eq(phases.admission(), false)
		helpers.assert_eq(asked, 0)
	end)

	helpers.it("needs both the install token and the source to admit the extracted tree", function()
		local seen = {}
		local f = extract(function(w)
			w.files.admit_retained_extraction = function(_, current)
				w.current = false
				seen.stale = current()
				return false, "archive_extraction_refused"
			end
		end)
		f.calls[7].deliver({ ok = false, stderr = "disk full" })
		f.calls[7].retire()
		helpers.assert_eq(seen.stale, false)
		helpers.assert_eq(f.operation.result.error, "archive_extraction_refused")
		helpers.assert_eq(f.operation.result.detail, "disk full")
	end)
end)





-- =====================================
-- =====================================
-- ======= 4/ Artifact Retirement ======
-- =====================================
-- =====================================

helpers.describe("retained artifact retirement", function()
	--- @return table f A transaction that reaches the end of its installation.
	local function finishing(finish)
		local f = at(8, function(w)
			w.finishes = 0
			w.registry.finish_install = function(...)
				w.finishes = w.finishes + 1
				w.artifact_closed = true
				return finish(w, ...)
			end
		end)
		settle(f, 8)
		return f
	end

	local function receipt(change)
		local r = { is_settled = function() return true end, on_settled = function() return true end }
		change(r)
		return function() return r end
	end

	local debts = {
		{ "no receipt", function() return nil end },
		{ "a raising call", function() error("x") end },
		{ "a receipt without is_settled", receipt(function(r) r.is_settled = nil end) },
		{ "a receipt without on_settled", receipt(function(r) r.on_settled = nil end) },
		{ "a refused listener", receipt(function(r) r.on_settled = function() return false end end) },
		{ "a raising listener", receipt(function(r) r.on_settled = function() error("x") end end) },
	}
	for _, row in ipairs(debts) do
		helpers.it("keeps the debt of " .. row[1] .. " and never asks twice", function()
			local f = finishing(row[2])
			helpers.assert_eq(f.operation.cleanup_error, "install_artifact_cleanup_debt")
			helpers.assert_eq(f.operation:cancel(), false)
			helpers.assert_eq(f.operation.cleanup_error, "install_artifact_cleanup_debt")
			helpers.assert_eq(f.finishes, 1)
			helpers.assert_eq(f.cleanup, 0)
		end)
	end

	for label, answer in pairs({ open = function() return false end, unreadable = function() error("x") end }) do
		helpers.it("waits while the finished artifact is " .. label, function()
			local f = finishing(receipt(function(r) r.is_settled = answer end))
			helpers.assert_eq(f.operation.cleanup_error, "install_artifact_cleanup_pending")
			helpers.assert_eq(f.cleanup, 0)
		end)
	end

	helpers.it("asks once although finishing asks to cancel", function()
		local f = finishing(function(w)
			w.operation:cancel()
			return { is_settled = function() return true end, on_settled = function() return true end }
		end)
		helpers.assert_eq(f.finishes, 1)
	end)
end)





-- ====================================
-- ====================================
-- ======= 5/ Owners Without One ======
-- ====================================
-- ====================================

helpers.describe("retained dispatch without an owner", function()
	helpers.it("keeps the debt of a download that answers no owner", function()
		local f = at(4, function(w) w.ports.http.download_output_owned = function() return nil end end)
		settle(f, 4)
		helpers.assert_eq(f.operation.result.error, "install_capability_malformed")
		helpers.assert_eq(f.operation:is_settled(), false)
	end)

	helpers.it("keeps the debt of a seal that answers no owner", function()
		local f = at(5, function(w) w.registry.seal_and_adopt = function() return nil end end)
		settle(f, 5)
		helpers.assert_eq(f.operation.result.error, "install_capability_malformed")
		helpers.assert_eq(f.operation:is_settled(), false)
	end)

	helpers.it("asks the stage check with both the token and the source", function()
		local seen
		local f = at(5, function(w)
			local begin = w.registry.begin_ollama_install
			w.registry.begin_ollama_install = function(...)
				local token = begin(...)
				w.files.retained_stage = function(current)
					w.current = false
					seen = current()
					return STAGE
				end
				return token
			end
		end)
		settle(f, 5)
		settle(f, 6)
		helpers.assert_eq(seen, false)
	end)
end)
