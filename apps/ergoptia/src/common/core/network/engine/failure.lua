--- common/core/network/engine/failure.lua

--- ==============================================================================
--- MODULE: Managed Network Failure Contract
--- DESCRIPTION:
--- Interprets the canonical managed_network.json policy over structured native
--- receipts. It never infers a network cause from stderr, a URL or an origin's
--- refusal. Drivers own receipts, native settings and the live action owner.
--- ==============================================================================

local M = {}

local function contains(values, expected)
	for _, value in ipairs(values) do
		if type(value) == type(expected) and value == expected then return true end
	end
	return false
end

local function scalar(value, definition)
	if definition.type == "integer" then
		if type(value) ~= "number" or value ~= value or value == math.huge or value == -math.huge
			or value ~= math.floor(value) then return false end
	elseif definition.type == "string" then
		if type(value) ~= "string" then return false end
	else
		return false
	end
	return definition.values == nil or contains(definition.values, value)
end

local function nonempty_array(value)
	if type(value) ~= "table" or #value == 0 then return false end
	local count = 0
	for key in pairs(value) do
		if type(key) ~= "number" or key < 1 or key > #value or key ~= math.floor(key) then return false end
		count = count + 1
	end
	return count == #value
end

local function validate(policy)
	assert(type(policy) == "table" and policy.schema_version == 1, "unsupported managed network policy")
	assert(type(policy.fields) == "table" and type(policy.causes) == "table"
		and type(policy.actions) == "table" and nonempty_array(policy.rules)
		and nonempty_array(policy.capabilities), "incomplete managed network policy")
	assert(type(policy.default_cause) == "string" and policy.causes[policy.default_cause], "invalid default cause")
	local capabilities, rule_ids = {}, {}
	for _, name in ipairs(policy.capabilities) do
		assert(type(name) == "string" and name ~= "" and not capabilities[name], "invalid capability")
		capabilities[name] = true
	end
	for name, field in pairs(policy.fields) do
		assert(type(name) == "string" and type(field) == "table"
			and (field.type == "string" or field.type == "integer"), "invalid receipt field")
		if field.values ~= nil then
			assert(nonempty_array(field.values), "receipt enum must not be empty")
			for _, value in ipairs(field.values) do
				assert(scalar(value, { type = field.type }), "invalid receipt enum value")
			end
		end
	end
	for id, action in pairs(policy.actions) do
		assert(type(id) == "string" and type(action) == "table" and type(action.label_key) == "string"
			and action.label_key ~= "" and nonempty_array(action.requires), "invalid managed network action")
		for _, capability in ipairs(action.requires) do
			assert(capabilities[capability], "action needs an undeclared capability")
		end
	end
	assert(nonempty_array(policy.kinds), "managed network policy needs its presentation kinds")
	for _, kind in ipairs(policy.kinds) do assert(type(kind) == "string" and kind ~= "", "invalid failure kind") end
	for id, cause in pairs(policy.causes) do
		assert(type(id) == "string" and type(cause) == "table" and type(cause.message_key) == "string"
			and cause.message_key ~= "" and nonempty_array(cause.actions)
			and contains(policy.kinds, cause.kind), "invalid managed network cause")
		for _, action in ipairs(cause.actions) do assert(policy.actions[action], "cause has an undeclared action") end
	end
	for _, rule in ipairs(policy.rules) do
		assert(type(rule) == "table" and type(rule.id) == "string" and rule.id ~= "" and not rule_ids[rule.id]
			and policy.causes[rule.cause] and type(rule.when) == "table" and next(rule.when), "invalid failure rule")
		rule_ids[rule.id] = true
		for field, values in pairs(rule.when) do
			assert(policy.fields[field] and nonempty_array(values), "rule has an undeclared receipt field")
			for _, value in ipairs(values) do assert(scalar(value, policy.fields[field]), "invalid rule receipt value") end
		end
	end
end

--- Builds a pure contract from the decoded canonical policy.
--- @param policy table Parsed common/core/network/data/managed_network.json.
--- @return table contract The classify and actions functions. No I/O or logging.
function M.new(policy)
	validate(policy)
	local contract = {}

	--- Lists only the actions whose real host capabilities are available now.
	--- Recompute at dispatch; a row's retained capabilities do not admit a click.
	--- @param cause string Previously classified cause.
	--- @param capabilities table Fresh native owner and action capabilities.
	--- @return table actions Ordered id and label_key records, without paths.
	function contract.actions(cause, capabilities)
		assert(type(capabilities) == "table" and policy.causes[cause], "invalid failure action context")
		local actions = {}
		for _, id in ipairs(policy.causes[cause].actions) do
			local definition, available = policy.actions[id], true
			for _, capability in ipairs(definition.requires) do
				if capabilities[capability] ~= true then available = false end
			end
			if available then actions[#actions + 1] = { id = id, label_key = definition.label_key } end
		end
		return actions
	end

	--- The presentation kind of a cause: "offline" (the network or route is
	--- missing, a calm notice), "unavailable" (the server is late or refusing,
	--- try later) or "error" (the existing error path). Callers that show a
	--- failure pick their surface from it, never from the cause name.
	--- @param cause string A cause of the policy.
	--- @return string kind
	function contract.kind(cause)
		assert(type(cause) == "string" and policy.causes[cause], "unknown managed network cause")
		return policy.causes[cause].kind
	end

	--- Classifies typed native evidence without guessing from generic failures.
	--- Unknown metadata is discarded; malformed declared metadata fails closed.
	--- @param receipt table Native receipt. No stderr interpretation or secrets.
	--- @param capabilities table Fresh host capabilities, not UI input.
	--- @return table report Cause, message_key, kind, evidence rule id and actions.
	function contract.classify(receipt, capabilities)
		assert(type(receipt) == "table", "managed network receipt must be a table")
		local cause, evidence, valid = policy.default_cause, "insufficient_evidence", true
		for field, definition in pairs(policy.fields) do
			if receipt[field] ~= nil and not scalar(receipt[field], definition) then valid = false end
		end
		if valid then
			for _, rule in ipairs(policy.rules) do
				local matches = true
				for field, values in pairs(rule.when) do
					if not contains(values, receipt[field]) then matches = false end
				end
				if matches then cause, evidence = rule.cause, rule.id; break end
			end
		else
			evidence = "invalid_receipt"
		end
		return { cause = cause, message_key = policy.causes[cause].message_key, kind = policy.causes[cause].kind,
			evidence = evidence, actions = contract.actions(cause, capabilities) }
	end

	return contract
end

--- A loader of the canonical failure contract, read once from the shared
--- managed network policy (core/network/data/managed_network.json).
--- @param resolve function resolve(rel) -> absolute path of a shared file.
--- @param read function read(path) -> string|nil
--- @return function contract() -> the M.new contract; raises when the policy is unreadable.
function M.canonical_loader(resolve, read)
	local contract = nil
	return function()
		if contract then return contract end
		local path = resolve("core/network/data/managed_network.json")
		local raw = type(path) == "string" and read(path) or nil
		assert(type(raw) == "string", "the canonical managed network policy is unreadable")
		contract = M.new(require("core.text.engine.json").decode(raw))
		return contract
	end
end

--- The managed-network report of one failed transfer's native receipt. A
--- transfer without a receipt proves no cause, and a receipt the contract
--- refuses is logged and proves none either: the caller then keeps its own
--- error path. The receipt stays private; only its report leaves.
--- @param contract function A canonical_loader() result.
--- @param receipt any The transport's failure receipt.
--- @param logger table The driver's logger.
--- @param tag string The caller's log tag.
--- @param owner string Whose receipt it is, as the log names it (« registry »).
--- @return table|nil report { cause, message_key, kind, evidence, actions }
function M.report(contract, receipt, logger, tag, owner)
	if type(receipt) ~= "table" or next(receipt) == nil then return nil end
	local ok, report = pcall(function() return contract().classify(receipt, {}) end)
	if not ok then
		logger.error(tag, "The %s failure receipt could not be classified: %s.", owner, tostring(report))
		return nil
	end
	return report
end

--- Whether a transfer failed because this computer has no network, which no user error and no repair of ours explains.
--- The arguments are those of report().
--- @return boolean
function M.is_offline(contract, receipt, logger, tag, owner)
	local report = M.report(contract, receipt, logger, tag, owner)
	return report ~= nil and report.kind == "offline"
end

return M
