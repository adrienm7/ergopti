--- _shared/tests/lua/diagnostics/control_driver_control_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Driver Control Policy Behaviour
--- DESCRIPTION:
--- Every refusal of the declaration, the request, result and resolution rules
--- of the shared local reload policy that the replayed vectors leave open, with
--- the exact messages and the boundaries of each limit.
--- ==============================================================================

local TOKEN = string.rep("a1", 32)
local OTHER = string.rep("a1", 31) .. "a2"

--- A decoder answering a fixed value whatever the text.
local function answering(value)
	return function() return value end
end

--- The result fields of a pending request, each replaced or (false) removed.
local function fields(over)
	local result = { request_id = "r", state = "requested", driver_pid = 5, successor_pid = 6 }
	for key, value in pairs(over or {}) do
		result[key] = value
		if value == false then result[key] = nil end
	end
	return result
end

--- The shipped declaration and every change it refuses.
local function declaration_cases(helpers, Policy, SPEC, raises, changed, declaration)
	helpers.describe("driver control: declaration", function()
		helpers.it("returns the same table with its state and reason sets", function()
			helpers.assert_eq(SPEC.state_set,
				{ requested = true, claimed = true, refused = true, completed = true, timeout = true })
			helpers.assert_true(SPEC.reason_set.deadline and SPEC.reason_set.busy)
		end)

		helpers.it("refuses a non-object, an unknown key and another schema", function()
			raises("the declaration is not an object", function() Policy.validate("x") end)
			changed("unknown declaration key extra", function(s) s.extra = 1 end)
			changed("unsupported declaration schema", function(s) s.schema = 2 end)
		end)

		helpers.it("bounds the request size, token length and identifier pattern", function()
			changed(nil, function(s) s.max_request_bytes = 128 end)
			for _, bad in ipairs({ 127, 128.5, "4096", math.huge * 0 }) do
				changed("max_request_bytes must be an integer of at least 128", function(s) s.max_request_bytes = bad end)
			end
			changed("token_hex_length must be 64", function(s) s.token_hex_length = 63 end)
			changed("request_id_pattern differs from the policy this module enforces",
				function(s) s.request_id_pattern = ".*" end)
		end)

		helpers.it("needs three plain file names", function()
			for _, key in ipairs({ "session", "request", "result" }) do
				for _, bad in ipairs({ "a/b", "", 3 }) do
					changed("files." .. key .. " must be a plain file name", function(s) s.files[key] = bad end)
				end
			end
			changed("files.session must be a plain file name", function(s) s.files = nil end)
		end)

		helpers.it("needs a base and segments for each platform folder", function()
			for _, platform in ipairs({ "windows", "macos", "linux" }) do
				local message = "folders." .. platform .. " needs a base and segments"
				changed(message, function(s) s.folders[platform] = nil end)
				changed(message, function(s) s.folders[platform].base = "" end)
				changed(message, function(s) s.folders[platform].base = 1 end)
				changed(message, function(s) s.folders[platform].segments = {} end)
				changed(message, function(s) s.folders[platform].segments = "a" end)
			end
			changed("folders.windows needs a base and segments", function(s) s.folders = nil end)
		end)

		helpers.it("needs the window message and clean state and reason lists", function()
			changed("windows_message must be named", function(s) s.windows_message = "" end)
			changed("windows_message must be named", function(s) s.windows_message = nil end)
			for _, key in ipairs({ "states", "reasons" }) do
				changed(key .. " must be a nonempty list", function(s) s[key] = {} end)
				changed(key .. " must be a nonempty list", function(s) s[key] = "x" end)
				for _, bad in ipairs({ "", 1 }) do
					changed(key .. " holds an invalid or duplicate name", function(s) s[key][#s[key] + 1] = bad end)
				end
				changed(key .. " holds an invalid or duplicate name", function(s) s[key][#s[key] + 1] = s[key][1] end)
			end
			for index, state in ipairs(declaration().states) do
				changed("state " .. state .. " is not declared", function(s) table.remove(s.states, index) end)
			end
		end)

		helpers.it("bounds the pending lifetime and needs a declared timeout reason", function()
			changed(nil, function(s) s.pending_ttl_seconds = 10 end)
			changed(nil, function(s) s.pending_ttl_seconds = 3600 end)
			for _, bad in ipairs({ 9, 3601, 10.5, "60" }) do
				changed("pending_ttl_seconds must be an integer from 10 to 3600", function(s) s.pending_ttl_seconds = bad end)
			end
			changed("timeout_reason must be a declared reason", function(s) s.timeout_reason = "late" end)
			changed("timeout_reason must be a declared reason", function(s) s.timeout_reason = nil end)
		end)
	end)
end

--- The control folder, the tokens and the request parser.
local function request_cases(helpers, Policy, SPEC, raises, Json)
	helpers.describe("driver control: folder, tokens and requests", function()
		helpers.it("joins the trimmed base and the segments, the application one replaced", function()
			local asked
			local folder = Policy.folder(SPEC, "linux", function(name) asked = name; return "/run//" end, "app", "/")
			helpers.assert_eq(folder, "/run/app/control")
			helpers.assert_eq(asked, "XDG_RUNTIME_DIR")
		end)

		helpers.it("has no folder for an empty base and refuses an unknown platform", function()
			local folder, reason = Policy.folder(SPEC, "macos", function() return "" end, "app", "/")
			helpers.assert_nil(folder)
			helpers.assert_eq(reason, "HOME is not set")
			raises("no folder for beos", function() Policy.folder(SPEC, "beos", function() return "/x" end, "app", "/") end)
		end)

		helpers.it("admits only 64 lowercase hexadecimal characters as a token", function()
			helpers.assert_eq(Policy.is_token(SPEC, TOKEN), true)
			for _, bad in ipairs({ TOKEN:sub(1, 63), TOKEN .. "a", TOKEN:sub(1, 63) .. "g", TOKEN:sub(1, 63) .. "A", 5 }) do
				helpers.assert_eq(Policy.is_token(SPEC, bad), false, tostring(bad))
			end
		end)

		helpers.it("compares whole tokens", function()
			helpers.assert_eq(Policy.same_token(TOKEN, TOKEN), true)
			helpers.assert_eq(Policy.same_token(TOKEN, OTHER), false)
			helpers.assert_eq(Policy.same_token("xa", "ya"), false, "a first character that differs counts")
			helpers.assert_eq(Policy.same_token("a", "ab"), false)
			helpers.assert_eq(Policy.same_token("ab", "a"), false)
			helpers.assert_eq(Policy.same_token(1, 1), false)
			helpers.assert_eq(Policy.same_token("a", nil), false)
		end)

		local function request_text(id, token)
			return '{"schema":1,"token":"' .. (token or TOKEN) .. '","request_id":"' .. id .. '"}'
		end
		local function parse(text, decode)
			return { Policy.parse_request(SPEC, text, TOKEN, decode or Json.decode) }
		end

		helpers.it("admits a request up to the size limit and not one byte more", function()
			local text = request_text("a")
			local padded = text .. string.rep(" ", SPEC.max_request_bytes - #text)
			helpers.assert_eq(parse(padded), { "a" })
			helpers.assert_eq(parse(padded .. " "), { nil, "malformed" })
			helpers.assert_eq(parse(7), { nil, "malformed" })
		end)

		helpers.it("echoes an identifier of 1 to 64 safe characters", function()
			local longest = string.rep("x", 64)
			helpers.assert_eq(parse(request_text(longest)), { longest })
			helpers.assert_eq(parse(request_text(longest .. "x")), { nil, "malformed" })
			helpers.assert_eq(parse(request_text("")), { nil, "malformed" })
			helpers.assert_eq(parse(request_text("a.b")), { nil, "malformed" })
		end)

		helpers.it("refuses what the decoder cannot turn into an object", function()
			helpers.assert_eq(parse("x", function() error("bad") end), { nil, "malformed" })
			helpers.assert_eq(parse("x", answering(5)), { nil, "malformed" })
		end)

		helpers.it("needs the schema spelled as the integer and read as the schema", function()
			local decoded = { schema = 1, token = TOKEN, request_id = "a" }
			helpers.assert_eq(parse('{"schema" : 1 }', answering(decoded)), { "a" })
			helpers.assert_eq(parse('{"schema":10}', answering(decoded)), { nil, "malformed", "a" })
			helpers.assert_eq(parse('{"schema":1}', answering({ schema = 2, token = TOKEN, request_id = "a" })),
				{ nil, "malformed", "a" })
			helpers.assert_eq(parse('{"schema":1}', answering({ schema = 1, token = 5, request_id = "a" })),
				{ nil, "malformed", "a" })
			helpers.assert_eq(parse('{"schema":1}', answering({ schema = 1, token = OTHER, request_id = "a" })),
				{ nil, "unauthenticated", "a" })
		end)

		helpers.it("stops on a malformed session token", function()
			raises("the session token is malformed", function() Policy.parse_request(SPEC, "{}", "abc", Json.decode) end)
		end)
	end)
end

--- The session text and each result state.
local function session_cases(helpers, Policy, SPEC, raises)
	helpers.describe("driver control: session and results", function()
		helpers.it("needs a declared driver, a positive process id and a token in the session", function()
			raises("unknown driver beos", function() Policy.session_text(SPEC, "beos", 1, TOKEN) end)
			for _, pid in ipairs({ 0, -1, 1.5 }) do
				raises("the session needs a process id", function() Policy.session_text(SPEC, "linux", pid, TOKEN) end)
			end
			raises("the session token is malformed", function() Policy.session_text(SPEC, "linux", 1, "no") end)
			helpers.assert_eq(Policy.session_text(SPEC, "macos", 1, TOKEN),
				'{"schema":1,"driver":"macos","pid":1,"token":"' .. TOKEN .. '"}\n')
		end)

		helpers.it("writes each state byte for byte", function()
			local head = '{"schema":1,"request_id":"r","state":"'
			local cases = {
				{ {}, head .. 'requested","driver_pid":5,"successor_pid":6}\n' },
				{ { successor_pid = false, deadline = 1 },
					head .. 'requested","driver_pid":5,"successor_pid":null,"deadline":1}\n' },
				{ { state = "claimed", successor_pid = 5, deadline = 9 },
					head .. 'claimed","driver_pid":5,"successor_pid":5,"deadline":9}\n' },
				{ { state = "completed", successor_pid = 5 }, head .. 'completed","driver_pid":5,"successor_pid":5}\n' },
				{ { state = "refused", successor_pid = false, reason = "busy" },
					head .. 'refused","driver_pid":5,"reason":"busy"}\n' },
				{ { state = "timeout", successor_pid = false, reason = "deadline" },
					head .. 'timeout","driver_pid":5,"reason":"deadline"}\n' },
				{ { state = "refused", successor_pid = false, reason = "busy", request_id = false },
					'{"schema":1,"request_id":null,"state":"refused","driver_pid":5,"reason":"busy"}\n' },
			}
			for _, case in ipairs(cases) do helpers.assert_eq(Policy.result_text(SPEC, fields(case[1])), case[2]) end
		end)
	end)
end

--- The inconsistent results and the writer.
local function report_cases(helpers, Policy, SPEC, raises)
	helpers.describe("driver control: result refusals and reports", function()
		helpers.it("refuses each inconsistent result by name", function()
			local cases = {
				{ { state = "done" }, "unknown result state done" },
				{ { request_id = "a b" }, "invalid result request id" },
				{ { request_id = false }, "only a refusal may lack its request id" },
				{ { driver_pid = 0 }, "the result needs the writing driver's process id" },
				{ { driver_pid = 1.5 }, "the result needs the writing driver's process id" },
				{ { driver_pid = false }, "the result needs the writing driver's process id" },
				{ { deadline = 0 }, "the deadline must be a positive integer" },
				{ { deadline = 1.5 }, "the deadline must be a positive integer" },
				{ { state = "refused", reason = "busy" }, "a refused names no successor" },
				{ { state = "timeout", reason = "deadline" }, "a timeout names no successor" },
				{ { state = "refused", successor_pid = false, reason = "busy", deadline = 2 }, "a refused carries no deadline" },
				{ { state = "refused", successor_pid = false, reason = "bored" }, "unknown refusal reason bored" },
				{ { state = "refused", successor_pid = false, reason = "deadline" }, "reason deadline does not fit a refused" },
				{ { state = "timeout", successor_pid = false, reason = "busy" }, "reason busy does not fit a timeout" },
				{ { reason = "busy" }, "only a refusal carries a reason" },
				{ { successor_pid = false }, "a pending request carries its deadline" },
				{ { successor_pid = 0 }, "a requested result names its successor" },
				{ { state = "completed", successor_pid = false }, "a completed result names its successor" },
				{ { state = "claimed", successor_pid = 5 }, "a claim keeps the deadline" },
				{ { deadline = 3 }, "a requested result carries no deadline" },
				{ { state = "completed", successor_pid = 5, deadline = 3 }, "a completed result carries no deadline" },
				{ { state = "completed" }, "completed is written by the successor itself" },
				{ { state = "claimed", deadline = 3 }, "claimed is written by the successor itself" },
			}
			for _, case in ipairs(cases) do
				raises("driver control: " .. case[2], function() Policy.result_text(SPEC, fields(case[1])) end)
			end
		end)

		helpers.it("reports through the writer, stamping its own process id", function()
			local written, errors = {}, {}
			local logger = { error = function(tag, fmt, detail) errors[#errors + 1] = tag .. "|" .. fmt:format(detail) end }
			local input = fields({ driver_pid = false })
			helpers.assert_eq(Policy.report(SPEC, 42, input, function(text) written[#written + 1] = text end, logger, "t"), true)
			helpers.assert_eq(input.driver_pid, 42)
			helpers.assert_eq(written,
				{ '{"schema":1,"request_id":"r","state":"requested","driver_pid":42,"successor_pid":6}\n' })
			helpers.assert_eq(errors, {})
			helpers.assert_eq(Policy.report(SPEC, 42, fields(), function() error("disk full", 0) end, logger, "t"), false)
			helpers.assert_eq(errors, { "t|The reload result could not be written: disk full." })
			helpers.assert_eq(Policy.report(SPEC, 42, fields({ state = "nope" }), function(text) written[#written + 1] = text end,
				logger, "t"), false)
			helpers.assert_eq(#written, 1, "an inconsistent result writes nothing")
			helpers.assert_contains(errors[2], "unknown result state nope")
		end)
	end)
end

-- The completed text of the successor every record below names.
local DONE = '{"schema":1,"request_id":"r","state":"completed","driver_pid":7,"successor_pid":7}\n'

--- A pending record that names process 7, each field replaced or ("absent") removed.
local function record(over)
	local result = { schema = 1, request_id = "r", state = "requested", driver_pid = 3, successor_pid = 7 }
	for key, value in pairs(over or {}) do
		result[key] = value
		if value == "absent" then result[key] = nil end
	end
	return result
end

--- The bounds of a claim the process wrote itself.
local function claim_cases(helpers, Policy, SPEC)
	helpers.describe("driver control: an own claim", function()
		helpers.it("reads its own claim under the same bounds as a new record", function()
			-- Only this branch answers without going through completion(), which bounds the text too.
			local claim = answering(record({ state = "claimed", driver_pid = 7, deadline = 10 }))
			local longest = string.rep(" ", SPEC.max_request_bytes)
			helpers.assert_eq({ Policy.resolve(SPEC, longest, 7, 10, claim) }, { "completed", DONE })
			for name, text in pairs({ oversized = longest .. " ", empty = "", ["not a text"] = 7 }) do
				helpers.assert_nil(Policy.resolve(SPEC, text, 7, 10, claim), name)
			end
			helpers.assert_nil(Policy.resolve(SPEC, nil, 7, 10, claim), "absent")
		end)
	end)
end

--- What a successor does with a pending record.
local function completion_cases(helpers, Policy, SPEC, Json)
	helpers.describe("driver control: completion and resolution", function()
		helpers.it("completes only a well-formed pending record naming this process", function()
			helpers.assert_eq(Policy.completion(SPEC, "x", 7, answering(record())), DONE)
			for _, over in ipairs({ { extra = 1 }, { schema = 2 }, { state = "claimed" }, { request_id = "a b" },
				{ request_id = "absent" }, { successor_pid = "7" }, { successor_pid = 8 }, { successor_pid = "absent" } }) do
				helpers.assert_nil(Policy.completion(SPEC, "x", 7, answering(record(over))), Json.encode(over))
			end
			helpers.assert_nil(Policy.completion(SPEC, "x", 7.5, answering(record({ successor_pid = 7.5 }))))
		end)

		helpers.it("ignores a missing, oversized or undecodable record", function()
			local longest = string.rep(" ", SPEC.max_request_bytes)
			helpers.assert_eq(Policy.completion(SPEC, longest, 7, answering(record())), DONE)
			for _, operation in ipairs({
				function(text, decode) return Policy.completion(SPEC, text, 7, decode) end,
				function(text, decode) return Policy.resolve(SPEC, text, 7, 1, decode) end,
			}) do
				helpers.assert_nil(operation(longest .. " ", answering(record())))
				helpers.assert_nil(operation("", answering(record())))
				helpers.assert_nil(operation(nil, answering(record())))
				helpers.assert_nil(operation("x", function() error("bad") end))
				helpers.assert_nil(operation("x", answering("text")))
			end
			helpers.assert_eq(Policy.resolve(SPEC, longest, 7, 1, answering(record())), "completed")
		end)

		local NULL_TEXT = '{"successor_pid" : null}'
		local function resolve(over, now, text)
			return { Policy.resolve(SPEC, text or NULL_TEXT, 7, now or 10, answering(record(over))) }
		end
		local pending = { successor_pid = "absent", deadline = 100 }

		helpers.it("claims a pending record up to its deadline and times it out after", function()
			local claimed = '{"schema":1,"request_id":"r","state":"claimed","driver_pid":7,"successor_pid":7,"deadline":100}\n'
			helpers.assert_eq(resolve(pending, 100), { "claimed", claimed })
			helpers.assert_eq(resolve({ successor_pid = {}, deadline = 100 }, 99), { "claimed", claimed })
			helpers.assert_eq(resolve(pending, 101),
				{ "timeout", '{"schema":1,"request_id":"r","state":"timeout","driver_pid":7,"reason":"deadline"}\n' })
		end)

		helpers.it("leaves a pending record without an explicit null or a usable deadline", function()
			helpers.assert_eq(resolve(pending, 10, '{}'), {})
			for _, deadline in ipairs({ 0, -5, 1.5, "9", "absent" }) do
				helpers.assert_eq(resolve({ successor_pid = "absent", deadline = deadline }), {}, tostring(deadline))
			end
			helpers.assert_eq(resolve({ successor_pid = "absent", deadline = 100, schema = 2 }), {})
			helpers.assert_eq(resolve({ successor_pid = "absent", deadline = 100, extra = true }), {})
			helpers.assert_eq(resolve({ successor_pid = "absent", deadline = 100, request_id = "a b" }), {})
		end)

		helpers.it("completes its own claim up to the deadline and times it out after", function()
			local claim = { state = "claimed", successor_pid = 7, driver_pid = 7, deadline = 100 }
			helpers.assert_eq(resolve(claim, 100), { "completed", DONE })
			helpers.assert_eq(resolve(claim, 101)[1], "timeout")
			for _, over in ipairs({ { successor_pid = 8 }, { driver_pid = 8 }, { deadline = "100" }, { deadline = 1.5 } }) do
				local other = { state = "claimed", successor_pid = 7, driver_pid = 7, deadline = 100 }
				for key, value in pairs(over) do other[key] = value end
				helpers.assert_eq(resolve(other, 50), {})
			end
		end)

		helpers.it("falls through to the named successor completion", function()
			helpers.assert_eq(resolve({}, 10), { "completed", DONE })
			helpers.assert_eq(resolve({ successor_pid = 8 }, 10), {})
		end)
	end)
end

return function(helpers, shared_root)
	local Json = require("core.text.engine.json")
	local Policy = require("diagnostics.engine.control_driver_control")

	local handle = assert(io.open(shared_root .. "/diagnostics/data/control/driver_control.json", "rb"))
	local DECLARATION = handle:read("*a")
	handle:close()

	local function declaration() return assert(Json.decode(DECLARATION)) end
	local SPEC = Policy.validate(declaration())

	local function raises(fragment, fn)
		helpers.assert_contains(tostring(helpers.assert_throws(fn)), fragment)
	end

	--- Validates the shipped declaration after one change; nil message means admitted.
	local function changed(message, mutate)
		local spec = declaration()
		mutate(spec)
		if message == nil then
			helpers.assert_true(rawequal(Policy.validate(spec), spec))
		else
			raises(message, function() Policy.validate(spec) end)
		end
	end

	declaration_cases(helpers, Policy, SPEC, raises, changed, declaration)
	request_cases(helpers, Policy, SPEC, raises, Json)
	session_cases(helpers, Policy, SPEC, raises)
	report_cases(helpers, Policy, SPEC, raises)
	completion_cases(helpers, Policy, SPEC, Json)
	claim_cases(helpers, Policy, SPEC)
end
