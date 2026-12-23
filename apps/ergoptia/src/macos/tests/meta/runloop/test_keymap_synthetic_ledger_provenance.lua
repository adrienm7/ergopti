--- tests/meta/runloop/test_keymap_synthetic_ledger_provenance.lua

--- ==============================================================================
--- MODULE: Keymap synthetic ledger provenance (meta)
--- DESCRIPTION:
--- The keymap classifies once and filters owned synthetic events by immutable tag before any physical-input work.
--- Source-scan guard split out of the audit-named regression file it came from.
--- ==============================================================================

local helpers = require("tests.helpers")

--- Reads the single production unit that owns an ordering invariant.
--- @param selector string
--- @return string source
local function read_unit(selector)
	local src, err = helpers.read_driver_unit(selector)
	helpers.assert_not_nil(src, err)
	return src
end


--- Removes line comments so explanatory prose cannot satisfy a code invariant.
--- @param source string
--- @return string code
local function strip_line_comments(source)
	return (source:gsub("%-%-[^\n]*", ""))
end


--- Counts literal occurrences without depending on Lua-pattern escaping.
--- @param source string
--- @param needle string
--- @return integer count
local function count_literal(source, needle)
	local count, cursor = 0, 1
	while true do
		local found = source:find(needle, cursor, true)
		if not found then return count end
		count = count + 1
		cursor = found + #needle
	end
end


--- Isolates the raw key handler and its eventtap wrapper from one source unit.
--- @param source string
--- @return string raw
--- @return string wrapper
local function keydown_slices(source)
	local raw_pos = source:find("local function onKeyDownRaw%(")
	local raw_end = raw_pos and source:find("\nlocal function merge_returned_events", raw_pos, true)
	local wrapper_pos = source:find("local function onKeyDown%(e%)")
	local wrapper_end = wrapper_pos and source:find(
		"\ntap = EventTapGate.new({ eventtap.event.types.keyDown }, onKeyDown)", wrapper_pos, true)
	helpers.assert_not_nil(raw_pos, "the raw keyDown handler must remain locatable")
	helpers.assert_not_nil(raw_end, "the raw keyDown handler must remain independently bounded")
	helpers.assert_not_nil(wrapper_pos, "the production keyDown wrapper must remain locatable")
	helpers.assert_not_nil(wrapper_end,
		"the production keyDown wrapper must end at its eventtap binding")
	return source:sub(raw_pos, raw_end - 1), source:sub(wrapper_pos, wrapper_end - 1)
end


--- Checks every raw-handler route and classifier, not one hand-picked call site.
--- @param raw string
--- @param wrapper string
--- @return boolean valid
local function wrapper_has_single_fenced_route(raw, wrapper)
	local raw_code = strip_line_comments(raw)
	local wrapper_code = strip_line_comments(wrapper)
	if count_literal(raw_code .. wrapper_code, "EventProvenance.classify") ~= 1 then
		return false
	end
	if count_literal(wrapper_code, "EventProvenance.classify_with_fence") ~= 1 then
		return false
	end
	if count_literal(wrapper_code, "onKeyDownRaw") ~= 1 then return false end
	local classify_at = wrapper_code:find(
		'pcall%s*%(%s*EventProvenance%.classify_with_fence%s*,%s*e%s*,%s*"keymap"%s*%)')
	local route_at = wrapper_code:find(
		'pcall%s*%(%s*onKeyDownRaw%s*,%s*e%s*,%s*provenance%s*,%s*provenance_status%s*%)')
	return classify_at ~= nil and route_at ~= nil and classify_at < route_at
end


local PROTECTED_PHYSICAL_ROUTES = {
	"e:getKeyCode()",
	"e:getFlags()",
	"e:getCharacters(false)",
	"LLMBridge.handle_llm_keys",
	"pcall(interceptor",
	"CoreState.buffer = CoreState.buffer .. chars",
}


--- Checks that every ordinary owned/unreadable path exits before physical work.
--- A live internal loopback is the deliberate exception: it reaches key decoding
--- so the exact tagged F16 edge can be routed to the LLM.
--- @param raw string
--- @return boolean valid
local function raw_provenance_gates_precede_physical_work(raw)
	local code = strip_line_comments(raw)
	if count_literal(code, "SyntheticInput.current_action_epoch()") ~= 1 then return false end
	if count_literal(code, "observe_action_epoch(action_epoch)") ~= 1 then return false end
	if count_literal(code,
		"if provenance and provenance.stale_loopback then return true end") ~= 1
	then
		return false
	end
	if count_literal(code,
		"if provenance_status == EventProvenance.STATUS_UNREADABLE then") ~= 1
	then
		return false
	end
	if count_literal(code,
		"if provenance and not internal_loopback then return false end") ~= 1
	then
		return false
	end
	local epoch_at = code:find("SyntheticInput.current_action_epoch()", 1, true)
	local observe_at = code:find("observe_action_epoch(action_epoch)", 1, true)
	local stale_at = code:find(
		"if provenance and provenance.stale_loopback then return true end", 1, true)
	local unreadable_at = code:find(
		"if provenance_status == EventProvenance.STATUS_UNREADABLE then", 1, true)
	local ordinary_owned_at = code:find(
		"if provenance and not internal_loopback then return false end", 1, true)
	local admission_at = code:find("SyntheticInput.admission_open()", 1, true)
	local paused_at = code:find("CoreState.processing_paused == true", 1, true)
	local decode_at = code:find("e:getKeyCode()", 1, true)
	local live_loopback_at = decode_at and code:find("if internal_loopback then", decode_at, true)
	if not (epoch_at and observe_at and stale_at and unreadable_at and ordinary_owned_at
		and admission_at and paused_at and decode_at and live_loopback_at) then
		return false
	end
	-- HS-012 moved pause/admission ahead of epoch observation so a pass-through
	-- paused key cannot mutate context. Owned echoes may leave even earlier, while
	-- unreadable active input still invalidates context after observing the epoch.
	-- These are independent gates; neither needs an artificial relative order to
	-- the other, but every one must precede all human-input work below.
	if not (ordinary_owned_at < admission_at and admission_at < epoch_at
		and paused_at < epoch_at and epoch_at < observe_at
		and observe_at < unreadable_at and decode_at < live_loopback_at) then
		return false
	end
	for _, route in ipairs(PROTECTED_PHYSICAL_ROUTES) do
		local route_at = code:find(route, 1, true)
		if route_at == nil or route_at <= observe_at or route_at <= stale_at
			or route_at <= unreadable_at or route_at <= ordinary_owned_at
		then
			return false
		end
	end
	return true
end


local FORBIDDEN_SYNTHETIC_HEURISTICS = {
	"dt < 0.02",
	"eventSourceUnixProcessID",
	"hs.processInfo.processID",
	"SOURCE_PID_PROPERTY",
	"CURRENT_PROCESS_ID",
	"source_pid",
	"pid_matches",
	"event_is_ours",
	"expected_synthetic_",
}


--- @param source string
--- @return boolean valid
local function has_no_synthetic_heuristic(source)
	local code = strip_line_comments(source)
	for _, marker in ipairs(FORBIDDEN_SYNTHETIC_HEURISTICS) do
		if code:find(marker, 1, true) then return false end
	end
	return true
end

--- Checks that every read of the selftest class in production is a keymap tap
--- site that consumes the key unless the selftest gate admits it.
--- @param production string Comment-stripped production source.
--- @param keymap string Comment-stripped keymap source.
--- @return boolean valid
local function selftest_sites_fail_closed(production, keymap)
	-- A retired keyDown callback (a refused native stop left the tap installed)
	-- consumes every selftest key without consulting the gate.
	local retired_site = "local consume = (provenance and (provenance.loopback or provenance.stale_loopback"
		.. " or provenance.selftest == true))"
	local retired = count_literal(keymap, retired_site)
	if retired ~= 1 or count_literal(keymap, "return consume == true, fence_events") ~= 1 then return false end
	local reads = count_literal(production, "provenance.selftest == true") - retired
	if reads ~= 3 or count_literal(keymap, "provenance.selftest == true") - retired ~= reads then return false end
	if count_literal(keymap, "SelftestGate.admits(provenance)") ~= reads then return false end
	local consumed = count_literal(keymap, "if not SelftestGate.admits(provenance) then return true, fence_events end")
		+ count_literal(keymap, "if not SelftestGate.admits(provenance) then\n\t\t\tHotPath.log_if_slow(\"keydown\", t0_hot)\n\t\t\treturn true\n")
	return consumed == reads
end

helpers.describe("hotstrings/engine/expander/init.lua: synthetic ledger is provenance-gated (audit-v5)", function()

	-- The selftest class (SyntheticInput.emit_selftest_key_stroke) is the one
	-- owned event the keymap may decode as typing. Each of its three tap sites
	-- (keyDown, keyUp, flagsChanged) must consume it unless the gate admits it,
	-- and no other production code may read the class.
	helpers.it("decodes the selftest class only behind the fail-closed gate", function()
		local production = strip_line_comments(helpers.read_driver_source())
		local keymap = strip_line_comments(read_unit("local function invalidate_observed_context"))
		helpers.assert_true(selftest_sites_fail_closed(production, keymap),
			"every selftest read must be a keymap tap site that consumes a refused key")
		local passing_mutant = keymap:gsub("SelftestGate%.admits%(provenance%) then return true, fence_events end",
			"SelftestGate.admits(provenance) then return false, fence_events end", 1)
		helpers.assert_true(not selftest_sites_fail_closed(production, passing_mutant),
			"the guard must fail if a refused selftest key passes to the application")
		helpers.assert_true(not selftest_sites_fail_closed(production .. "\nif provenance.selftest == true then end", keymap),
			"the guard must fail if another module reads the selftest class")
	end)

	helpers.it("classifies exactly once with the physical fence before every raw route", function()
		local src = read_unit("local function invalidate_observed_context")
		local raw, wrapper = keydown_slices(src)
		helpers.assert_true(wrapper_has_single_fenced_route(raw, wrapper),
			"the wrapper must call classify_with_fence(e, keymap) exactly once, then pass "
				.. "that metadata and status to its only onKeyDownRaw route")

		local classifier_mutant, replacements = wrapper:gsub(
			"EventProvenance%.classify_with_fence", "EventProvenance.classify", 1)
		helpers.assert_eq(replacements, 1,
			"the sensitivity mutation must replace the one real fenced classifier")
		helpers.assert_true(not wrapper_has_single_fenced_route(raw, classifier_mutant),
			"the guard must fail if classification loses the physical-ordering fence")

		local sibling_route_mutant = wrapper .. "\nlocal _ = onKeyDownRaw(e)"
		helpers.assert_true(not wrapper_has_single_fenced_route(raw, sibling_route_mutant),
			"the guard must fail if a sibling raw route bypasses the classified metadata")

		local duplicate_classifier_mutant = raw
			.. '\nlocal _ = EventProvenance.classify(e, "keymap")'
		helpers.assert_true(
			not wrapper_has_single_fenced_route(duplicate_classifier_mutant, wrapper),
			"the guard must fail if the raw handler classifies the event a second time")
	end)

	helpers.it("reconciles the epoch, then filters stale/unreadable/ordinary owned events", function()
		local src = read_unit("local function invalidate_observed_context")
		local raw = keydown_slices(src)
		helpers.assert_true(raw_provenance_gates_precede_physical_work(raw),
			"epoch observation and all non-loopback provenance gates must precede key decode, "
				.. "LLM routing, interceptors, and buffer mutation")

		local gate = "if provenance and not internal_loopback then return false end"
		local gate_at = raw:find(gate, 1, true)
		local gate_end = gate_at and (gate_at + #gate - 1)
		helpers.assert_not_nil(gate_at,
			"the ordinary-owned sensitivity mutation needs the real gate")
		local without_gate = raw:sub(1, gate_at - 1) .. raw:sub(gate_end + 1)
		-- The one native key decode; it reuses the code the wrapper already read
		-- for the key pairing counters, so each key-down is decoded once.
		local decode = "local keyCode = _key_down_context.keycode or e:getKeyCode()"
		local decode_at = without_gate:find(decode, 1, true)
		helpers.assert_not_nil(decode_at, "the key decode must remain locatable")
		local late_gate_mutant = without_gate:sub(1, decode_at + #decode - 1)
			.. "\n\t" .. gate .. without_gate:sub(decode_at + #decode)
		helpers.assert_true(not raw_provenance_gates_precede_physical_work(late_gate_mutant),
			"the guard must fail if ordinary owned echoes reach native key decoding")

		local unreadable_gate =
			"if provenance_status == EventProvenance.STATUS_UNREADABLE then"
		local unreadable_at = raw:find(unreadable_gate, 1, true)
		helpers.assert_not_nil(unreadable_at,
			"the unreadable sensitivity mutations need the real gate")
		for _, route in ipairs(PROTECTED_PHYSICAL_ROUTES) do
			local mutant = raw:sub(1, unreadable_at - 1)
				.. route .. "\n" .. raw:sub(unreadable_at)
			helpers.assert_true(not raw_provenance_gates_precede_physical_work(mutant),
				"the guard must fail when unreadable input reaches a protected route: " .. route)
		end

		local duplicate_epoch_mutant = raw .. "\nSyntheticInput.current_action_epoch()"
		helpers.assert_true(
			not raw_provenance_gates_precede_physical_work(duplicate_epoch_mutant),
			"the guard must fail if the raw route observes the action epoch twice")
	end)

	-- The purge used to be pinned to its position after an `elseif dt < 0.02`
	-- tolerance window, which made the WINDOW part of the protected contract. The
	-- window was itself a defect: it classified any keystroke arriving within
	-- 20 ms of the previous one as our own echo and dropped it from the buffer,
	-- so a fast typist's real characters stayed on screen but stopped being
	-- tracked — and the next expansion sized its backspaces against a buffer
	-- shorter than the line, erasing text the user had typed. The invariant worth
	-- protecting was never "a 20 ms window exists"; it is "ledger mutation is
	-- allowed only after provenance is proven". The behavioral interleaving tests
	-- additionally prove that foreign exact/mismatch events traverse the human path.
	helpers.it("timing, PID, and character-ledger heuristics cannot regain ownership", function()
		local src = read_unit("local function invalidate_observed_context")
		helpers.assert_true(has_no_synthetic_heuristic(src),
			"keymap synthetic identity must not use timing, source PID, character equality, "
				.. "or the removed expected_synthetic ledger")
		for _, marker in ipairs(FORBIDDEN_SYNTHETIC_HEURISTICS) do
			local mutant = src .. "\n" .. marker
			helpers.assert_true(not has_no_synthetic_heuristic(mutant),
				"the heuristic class guard must be sensitive to: " .. marker)
		end
	end)

end)
