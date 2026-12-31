--- tests/support/core/sqlite_flush_fake.lua

--- Logical SQLite transaction double: records the same raw/derived intent through
--- a test's explicit writer overrides. Native process/rollback tests use SQLite.
local M = {}
local unpack_values = table.unpack or unpack

function M.attach(writer)
	-- ROI is admitted through start_flush, not a standalone insertion API.
	-- Keep its logical transaction receipts in the test-only namespace.
	local test = rawget(writer, "test")
	if test == nil then test = setmetatable({}, { __index = writer.test }); writer.test = test end
	test.roi_events = rawget(test, "roi_events") or {}
	--- What records one family: the test's own function on the writer, or its double's.
	local function sink(name) return writer[name] or test[name] end
	-- Logical flush ports own no native file descriptors. Do not let a broad
	-- unknown-method metatable fabricate private cleanup debt, and preserve an
	-- explicitly supplied debt port when a test models that refusal itself.
	if rawget(writer, "has_private_file_debt") == nil then
		writer.has_private_file_debt = function() return false end
	end
	writer.flush_transport_available = function() return true end
	writer.release_flush_transport = function() return true end
	writer.start_flush = function(device, payload)
		local ok = true
		local raw_methods = { typing = "insert_typing_events", hotstrings = "insert_hotstring_events",
			shortcuts = "insert_shortcut_events", switches = "insert_app_switch_events",
			llm = "insert_llm_events", windows = "insert_window_switch_events",
			sessions = "insert_session_events", system = "insert_system_events", network = "insert_network_events",
			clipboard = "insert_clipboard_events",
			window_topo = "insert_window_topo_events", av = "insert_av_events" }
		for family, method in pairs(raw_methods) do
			if #(payload.raw[family] or {}) > 0 and sink(method)(device, payload.raw[family]) == false then ok = false end
		end
		for _, row in ipairs(payload.raw.roi or {}) do
			test.roi_events[#test.roi_events + 1] = { device_id = device, row = row }
		end
		if #(payload.raw.media or {}) > 0
			and sink("insert_media_events")(device, payload.raw.media, payload.media_threshold_ms) == false then
			ok = false
		end
		for _, entry in ipairs(payload.upserts) do
			local args = { device }
			for _, value in ipairs(entry.args) do args[#args + 1] = value end
			if sink("upsert_" .. entry.kind)(unpack_values(args)) == false then ok = false end
		end
		if ok and sink("bump_rev") then sink("bump_rev")() end
		local operation = { result = { committed = ok } }
		function operation:is_settled() return true end
		function operation:pump() return true end
		function operation:phase() return "done" end
		function operation:is_read_safe() return true end
		function operation:is_retryable() return false end
		function operation:cancel() return true end
		return operation
	end
	return writer
end
return M
