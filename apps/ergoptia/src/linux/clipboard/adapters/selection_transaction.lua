--- clipboard/adapters/selection_transaction.lua

--- ==============================================================================
--- MODULE: Native Selection Transaction (Linux)
--- DESCRIPTION:
--- Captures an opaque selected-range receipt through an owned cold helper and
--- revalidates its native field, offsets and text before physical replacement.
--- No selected text is stored in the resident privacy worker or clipboard.
--- ==============================================================================

local M = {}
local Atspi = require("platform.focus.atspi_focus")
local Timings = require("core.timing.engine.timings")
local Clock = require("core.logger.engine.monotonic")
local Logger = require("core.logger.engine.shim")
local Utf8 = require("core.lifecycle.engine.compat.utf8")

--- Whether a helper's answer holds text of the field, which only a still current
--- destination may receive.
--- @param answer table|nil { snapshot, reason, around }
--- @return boolean
local function carries_text(answer)
	return answer ~= nil and (answer.snapshot ~= nil or answer.around ~= nil)
end

--- A protected call's answer when it is a plain table, which no metatable reads
--- through; otherwise an empty one, whose every field refuses.
--- @param ok boolean The call returned.
--- @param value any What it returned.
--- @return table
local function plain(ok, value)
	return ok and type(value) == "table" and getmetatable(value) == nil and value or {}
end

--- Whether a second look at the field found one text at one place.
--- @param observed table|nil
--- @param original table The observation the write began from.
--- @param last number Offset after the text.
--- @param text string
--- @return boolean
local function still_holds(observed, original, last, text)
	return observed ~= nil and observed.bus == original.bus and observed.path == original.path and observed.role == original.role
		and observed.first == original.first and observed.last == last and observed.text == text
end

--- Creates one explicit-action selection owner without loading native libraries.
--- @param options table Live focus, privacy and capture_text_owner callbacks.
--- @return table owner
function M.new(options)
	assert(type(options) == "table" and type(options.focus_id) == "function"
		and type(options.privacy_guard) == "function", "selection admission callbacks required")
	local owner, active, writing, stopped = {}, nil, nil, false
	local capture_text_owner = options.capture_text_owner
	local receipts = setmetatable({}, { __mode = "k" })
	local native_owner = "selection:" .. tostring(owner)

	-- Whether the action still may, in the field it was asked for. Its answer
	-- comes first and again last, after calls that can end it.
	local function admitted(focus, authorized)
		local ok, allowed = pcall(function()
			return authorized() == true and options.privacy_guard() == false and focus ~= ""
				and options.focus_id() == focus and authorized() == true
		end)
		return ok and allowed and not stopped
	end

	local function settled(request)
		local ok, done = pcall(function() return request.operation:is_settled() end)
		return ok and done == true
	end

	local function retire(request)
		request.revoked, request.answer = true, nil
		pcall(function() request.operation:cancel() end)
		return not request.inconclusive and settled(request)
	end

	local function capture(focus, authorized, callback, write, span, context_chars)
		if active or (writing and writing ~= write) or stopped then callback(nil); return false end
		local request = { revoked = false, dispatching = true }
		active = request
		local function authorized_request()
			if active ~= request then return false end
			local checked, allowed = pcall(authorized)
			return checked and allowed == true and not request.revoked
		end
		if not admitted(focus, authorized) or request.revoked then active = nil; callback(nil); return false end
		local field = Atspi.cached_snapshot()
		if not field or type(field.native_bus_name) ~= "string" or type(field.native_object_path) ~= "string"
			or "atspi:" .. field.native_bus_name .. ":" .. field.native_object_path ~= focus then
			active = nil; callback(nil); return false
		end
		local deadline = write and write.deadline or Clock.now_ms() + Timings.ms("privacy", "atspi_probe_timeout_ms")
		if Clock.now_ms() >= deadline then active = nil; callback(nil); return false end
		local function complete()
			if request.dispatching or request.inconclusive or request.completed or not settled(request) then return end
			request.completed = true
			local current = not request.revoked and Clock.now_ms() <= deadline
			local answer = current and request.answer or nil
			request.answer = nil
			if carries_text(answer) and (not admitted(focus, authorized) or not authorized_request()) then answer = nil end
			active = nil
			answer = answer or {}
			callback(answer.snapshot, answer.reason, answer.around)
		end
		local ok, operation = pcall(Atspi.start_selection_capture, {
			bus = field.native_bus_name, path = field.native_object_path, role = field.role,
		}, { owner = native_owner, authorized = authorized_request, span = span, context_chars = context_chars,
			timeout_ms = deadline - Clock.now_ms() }, function(snapshot, reason, around)
			if authorized_request() then request.answer = { snapshot = snapshot, reason = reason, around = around } end
		end)
		if not ok then
			request.inconclusive, request.revoked, request.answer = true, true, nil
			Logger.error("clipboard.adapters.selection_transaction", "Selection dispatch threw; native ownership remains inconclusive.")
			return false
		end
		if operation == nil then active = nil; callback(nil); return false end
		request.operation = operation
		if type(operation) ~= "table" or type(operation.on_settled) ~= "function" or type(operation.cancel) ~= "function"
			or type(operation.is_settled) ~= "function" then
			request.inconclusive = true
			retire(request)
			return false
		end
		local registered, accepted = pcall(operation.on_settled, operation, complete)
		if not registered or accepted ~= true then
			request.inconclusive = true
			retire(request)
			return false
		end
		request.dispatching = false
		if request.revoked then retire(request) end
		complete()
		return true
	end

	--- Replaces through staged preparation, range verification and caret verification.
	--- @param receipt table Original opaque read receipt, consumed at dispatch.
	--- @param text string Private replacement bytes.
	--- @param authorized function Original action authority.
	--- @param construct function Pure constructor for the pinned selected output.
	--- @param callback function Receives boolean commit and private physical receipt.
	--- @param on_payload function|nil Invalidates document caches before the next await.
	--- @return boolean accepted
	function owner.replace_staged(receipt, text, authorized, construct, callback, on_payload)
		assert(type(callback) == "function", "selection replacement callback required")
		local held = receipts[receipt]
		local length = type(text) == "string" and Utf8.len(text)
		if not held or active or writing or stopped or not length or length == 0 or type(construct) ~= "function"
			or (on_payload ~= nil and type(on_payload) ~= "function") then callback(false); return false end
		local write = { revoked = false, keys_clean = true,
			deadline = Clock.now_ms() + Timings.ms("privacy", "atspi_probe_timeout_ms") }
		writing = write
		-- A cancel or a stop revokes the write itself.
		local function retained() return not write.revoked and Clock.now_ms() < write.deadline end
		local function abandon()
			writing = nil
			callback(false)
		end
		if not admitted(held.focus, authorized) or not retained() then abandon(); return false end
		local place = plain(pcall(capture_text_owner, held.focus))
		local current, cached = place.current, place.cached
		if type(current) ~= "function" or type(cached) ~= "function" or not retained() then abandon(); return false end
		local checking = false
		local function check(use_cached)
			if checking or not retained() then return false end
			checking = true
			local ok, allowed = pcall(function()
				return authorized() == true and (use_cached and cached or current)() == true
					and authorized() == true and cached() == true
			end)
			checking = false
			return ok and allowed and retained()
		end
		local publication = { current = function() return check(false) end, cached = function() return check(true) end }
		if not check(false) then abandon(); return false end
		receipts[receipt] = nil
		local stage = plain(pcall(construct, text, publication))
		for _, name in ipairs({ "prepare", "payload", "reselect", "close" }) do
			if type(stage[name]) ~= "function" then
				write.revoked = true
				Logger.error("clipboard.adapters.selection_transaction", "Selected output construction has inconclusive cleanup.")
				return false
			end
		end
		write.close = stage.close
		local payload_written = false
		local function finish(committed, result)
			local ok, closed = pcall(stage.close)
			local allowed = committed and check(false)
			write.revoked, write.finished = true, true
			local cleaned = ok and closed == true and write.keys_clean
			if cleaned then writing = nil end
			local receipt_result = { ok = allowed and cleaned, cleanup_ok = cleaned, payload_written = payload_written,
				failed_phase = result and result.failed_phase or "selection observation" }
			if payload_written and not receipt_result.ok then
				Logger.warn("clipboard.adapters.selection_transaction", "Selected payload may have been written; final selection could not be committed.")
			end
			callback(receipt_result.ok, receipt_result)
		end
		if not check(false) then finish(false); return true end
		local ok, ready = pcall(stage.prepare)
		if not ok or ready ~= true or not check(false) then finish(false); return true end
		local original = held.snapshot
		capture(held.focus, publication.current, function(observed)
			if not still_holds(observed, original, original.last, original.text) or not check(false) then finish(false); return end
			local result = plain(pcall(stage.payload))
			payload_written = result.payload_written == true
			write.keys_clean = result.native_cleanup_ok == true
			local notified = true
			if payload_written and on_payload then notified = pcall(on_payload) end
			if not notified or not write.keys_clean or result.ok ~= true or not check(false) then finish(false, result); return end
			local span = { first = original.first, last = original.first + length }
			capture(held.focus, publication.current, function(inserted)
				if not still_holds(inserted, original, span.last, text) or not check(false) then finish(false); return end
				local final = plain(pcall(stage.reselect))
				write.keys_clean = final.native_cleanup_ok == true
				finish(write.keys_clean and final.ok == true, final)
			end, write, span)
		end, write)
		return true
	end

	--- Starts a read; accepted dispatch is not a completed native observation.
	--- @param focus string Exact admitted native field token.
	--- @param authorized function Originating action remains current.
	--- @param callback function Receives success, text, reason, opaque receipt and, when
	---   nothing is selected and `context_chars` asks for it, the text at the caret.
	--- @param context_chars number|nil How much text to read on each side of the caret.
	--- @return boolean accepted Workflow accepted; completion requires callback.
	function owner.read(focus, authorized, callback, context_chars)
		assert(type(callback) == "function", "selection read callback required")
		return capture(focus, authorized, function(snapshot, reason, around)
			if not snapshot then callback(false, "", reason or "selection_unavailable", nil, around); return end
			local receipt = {}
			receipts[receipt] = { focus = focus, snapshot = snapshot }
			callback(true, snapshot.text, nil, receipt)
		end, nil, nil, context_chars)
	end

	--- Revokes range and write authority while retaining physical cleanup ownership.
	--- @return boolean settled
	function owner.cancel()
		-- An idle read is an immutable observation, not action authority. A new
		-- translation may revalidate it after cancelling a superseded tone step.
		if writing then
			writing.revoked = true
			local ok, cleaned = pcall(function() return writing.close() end)
			-- A cleanup ACK may arrive after the admission deadline. It retires
			-- only an unwound frame with known wire cleanup, never an active await.
			if ok and cleaned == true and writing.finished and writing.keys_clean then writing = nil end
		end
		local native_settled = not active or retire(active)
		return not writing and native_settled
	end

	--- Reports whether this owner retains any native operation or dispatch frame.
	--- @return boolean settled
	function owner.is_settled() return active == nil and writing == nil end

	--- Revokes all range authority and acknowledges only physical settlement.
	--- @return boolean settled
	function owner.stop()
		stopped = true
		receipts = setmetatable({}, { __mode = "k" })
		return owner.cancel()
	end

	return owner
end

return M
