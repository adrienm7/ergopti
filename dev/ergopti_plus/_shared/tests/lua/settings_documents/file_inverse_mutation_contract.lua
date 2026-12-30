--- _shared/tests/lua/settings_documents/file_inverse_mutation_contract.lua

--- ==============================================================================
--- MODULE: Exact Configuration File Inverse Contract
--- DESCRIPTION:
--- Walks every state of the exact inverse against a recording writer: which
--- native effect is settled first, which one is verified instead of repeated,
--- which adapter removes a created file, and what a refusal leaves for the
--- next retry.
--- ==============================================================================

local helpers, RealWriter

local MODULE = "settings.engine.migration.file_inverse"
local WRITER = "core.text.engine.toml_codec.writer"
local PATH = "/cfg/config.toml"

--- A writer recording every native request. The receipt settlement is the
--- genuine one: it is pure, and the inverse depends on its exact flags.
--- @param answers table Scripted `read`, `remove` and `publish` results.
--- @return table writer
--- @return table calls
local function recording_writer(answers)
	local calls = {}
	return {
		retry_publication_cleanup = RealWriter.retry_publication_cleanup,
		read_classified = function(path, files, on_error)
			calls[#calls + 1] = { "read", path, files, on_error }
			local answer = assert(answers.read, "unexpected read")
			return answer[1], answer[2]
		end,
		remove_if_unchanged = function(path, files, expected, policy)
			calls[#calls + 1] = { "remove", path, files, expected, policy }
			local answer = assert(answers.remove, "unexpected removal")
			return answer[1], answer[2], answer[3]
		end,
		publish_if_unchanged = function(path, content, files, expected, on_error, admission)
			calls[#calls + 1] = { "publish", path, content, files, expected, on_error, admission }
			local answer = assert(answers.publish, "unexpected publication")
			return answer[1], answer[2], answer[3]
		end,
	}, calls
end

--- Runs a body with one writer as the current shared writer.
--- @param writer table
--- @param body function
local function with_writer(writer, body)
	local original = package.loaded[WRITER]
	package.loaded[WRITER] = writer
	local ok, detail = pcall(body)
	package.loaded[WRITER] = original
	if not ok then error(detail, 0) end
end

--- The inverse bound to a recording writer.
--- @param answers table
--- @return table inverse
--- @return table calls
local function bound(answers)
	local writer, calls = recording_writer(answers)
	local inverse
	with_writer(writer, function()
		local current
		inverse, current = require(MODULE).for_current_writer()
		helpers.assert_true(rawequal(current, writer), "the cohort's actual writer is returned")
	end)
	return inverse, calls
end

local function edited(extra)
	local file = { path = PATH, source = { status = "ok", content = "before" }, candidate = "after" }
	for key, value in pairs(extra or {}) do file[key] = value end
	return file
end
local function created(extra)
	local file = { path = PATH, source = { status = "absent", content = "" }, candidate = "after" }
	for key, value in pairs(extra or {}) do file[key] = value end
	return file
end
local function settling(...)
	local answer, count = { ... }, select("#", ...)
	return function() return (table.unpack or unpack)(answer, 1, count) end
end

local AFTER = { status = "ok", content = "after" }

local function binding_cases()
	helpers.it("binds the module's own API to the writer in place when it loads", function()
		local writer, calls = recording_writer({ publish = { true } })
		local original = package.loaded[MODULE]
		with_writer(writer, function()
			package.loaded[MODULE] = nil
			local ok, fresh = pcall(require, MODULE)
			package.loaded[MODULE] = original
			assert(ok, fresh)
			helpers.assert_eq(fresh.restore(edited(), nil), true)
			helpers.assert_eq(fresh.settle_publication({}), true)
		end)
		helpers.assert_eq(calls, { { "publish", PATH, "before", nil, AFTER } })
	end)
end

local function forward_receipt_cases()
	helpers.it("owes nothing without a receipt", function()
		local inverse, calls = bound({})
		local file = edited()
		helpers.assert_eq(inverse.settle_publication(file), true)
		helpers.assert_eq(file, edited())
		helpers.assert_eq(calls, {})
		local writer = recording_writer({})
		writer.retry_publication_cleanup = function() error("nothing is owed to the writer") end
		with_writer(writer, function()
			helpers.assert_eq(require(MODULE).for_current_writer().settle_publication(file), true)
		end)
	end)

	helpers.it("keeps a pending receipt and touches no file", function()
		local inverse, calls = bound({})
		local file = edited({ publication_cleanup = settling(false, "locked") })
		local cleanup = file.publication_cleanup
		helpers.assert_eq(inverse.settle_publication(file), false)
		helpers.assert_eq(inverse.restore(file, nil), false)
		helpers.assert_true(rawequal(file.publication_cleanup, cleanup), "the refused receipt stays owed")
		helpers.assert_nil(file.restored)
		helpers.assert_eq(calls, {})
	end)

	helpers.it("restores nothing when the publication is proven to have had no effect", function()
		local inverse, calls = bound({})
		local file = edited({ publication_cleanup = settling(true, nil, false) })
		helpers.assert_eq(inverse.restore(file, nil), true)
		helpers.assert_eq(file.restored, true)
		helpers.assert_eq(calls, {}, "a successor's bytes are never replaced")
	end)

	helpers.it("restores the source once a publication that had its effect is settled", function()
		local inverse, calls = bound({ publish = { true } })
		local file = edited({ publication_cleanup = settling(true, nil, true) })
		local files = { name = "adapter" }
		helpers.assert_eq(inverse.settle_publication(file), true)
		helpers.assert_nil(file.restored, "an effective publication still owes its inverse")
		helpers.assert_eq(inverse.restore(file, files), true)
		helpers.assert_eq(calls, { { "publish", PATH, "before", files, AFTER } })
		helpers.assert_true(rawequal(calls[1][4], files))
	end)
end

local function edited_file_cases()
	helpers.it("reports a refused write without a receipt and can try again", function()
		local answers = { publish = { false, "source changed" } }
		local inverse, calls = bound(answers)
		local file = edited()
		helpers.assert_eq(inverse.restore(file, nil), false)
		helpers.assert_nil(file.inverse_receipt)
		answers.publish = { true }
		helpers.assert_eq(inverse.restore(file, nil), true)
		helpers.assert_eq(#calls, 2)
	end)

	helpers.it("only a literal success restores, and only a callable cleanup is a receipt", function()
		local inverse = bound({ publish = { "yes", nil, { opaque = true } } })
		local file = edited()
		helpers.assert_eq(inverse.restore(file, nil), false)
		helpers.assert_nil(file.inverse_receipt)
	end)

	helpers.it("keeps the inverse's own pending cleanup and never writes twice over it", function()
		local pending = settling(false, "locked")
		local inverse, calls = bound({ publish = { false, "cleanup pending", pending } })
		local file = edited()
		helpers.assert_eq(inverse.restore(file, nil), false)
		helpers.assert_eq(file.inverse_receipt, { publication_cleanup = pending })
		helpers.assert_eq(inverse.restore(file, nil), false)
		helpers.assert_eq(file.inverse_receipt, { publication_cleanup = pending })
		helpers.assert_eq(#calls, 1, "a pending inverse is settled, never repeated")
	end)

	helpers.it("verifies an inverse that already wrote instead of repeating it", function()
		local answers = { read = { "later", "ok" } }
		local inverse, calls = bound(answers)
		local file = edited({ inverse_receipt = { publication_cleanup = settling(true, nil, true) } })
		local files = { name = "adapter" }
		helpers.assert_eq(inverse.restore(file, files), false, "a later source is not the restored one")
		helpers.assert_eq(file.inverse_receipt, { publication_effect = true }, "the receipt waits for its target")
		answers.read = { nil, "error" }
		helpers.assert_eq(inverse.restore(file, files), false)
		answers.read = { nil, "absent" }
		helpers.assert_eq(inverse.restore(file, files), false)
		answers.read = { "before", "ok" }
		helpers.assert_eq(inverse.restore(file, files), true)
		helpers.assert_nil(file.inverse_receipt)
		helpers.assert_eq(calls, { { "read", PATH, files }, { "read", PATH, files }, { "read", PATH, files },
			{ "read", PATH, files } })
	end)

	helpers.it("verifies a restored absence by its status alone", function()
		local inverse = bound({ read = { nil, "absent" } })
		local file = created({ inverse_receipt = { publication_cleanup = settling(true, nil, true) } })
		helpers.assert_eq(inverse.restore(file, nil), true)
		helpers.assert_nil(file.inverse_receipt)
	end)

	helpers.it("writes again when the settled inverse proves it had no effect", function()
		local inverse, calls = bound({ publish = { true } })
		local file = edited({ inverse_receipt = { publication_cleanup = settling(true, nil, false) } })
		helpers.assert_eq(inverse.restore(file, nil), true)
		helpers.assert_nil(file.inverse_receipt)
		helpers.assert_eq(calls, { { "publish", PATH, "before", nil, AFTER } })
	end)
end

local function removal_cases()
	helpers.it("removes only the published candidate, through the given adapter", function()
		local inverse, calls = bound({ remove = { true } })
		local file, files = created(), { remove_if_unchanged = function() end }
		file.remove = function() error("the conditional adapter owns the removal") end
		helpers.assert_eq(inverse.restore(file, files), true)
		helpers.assert_eq(#calls, 1)
		helpers.assert_eq(calls[1][1], "remove")
		helpers.assert_eq(calls[1][2], PATH)
		helpers.assert_true(rawequal(calls[1][3], files))
		helpers.assert_eq(calls[1][4], AFTER)
		helpers.assert_nil(file.removal_effect, "no verification was asked for")
	end)

	helpers.it("wraps the owner's exact remover when the adapter has no conditional removal", function()
		for _, files in ipairs({ { name = "plain" }, { remove_if_unchanged = "not callable" }, false }) do
			local inverse, calls = bound({ remove = { true }, read = { "after", "ok" } })
			local remover = function() end
			helpers.assert_eq(inverse.restore(created({ remove = remover }), files or nil), true)
			local adapter = calls[1][3]
			helpers.assert_true(rawequal(adapter.remove_exact, remover))
			local content, status = adapter.read_with_status("/cfg/other.toml")
			helpers.assert_eq({ content, status }, { "after", "ok" })
			helpers.assert_eq(calls[2], { "read", "/cfg/other.toml", files or nil })
			helpers.assert_eq(#calls, 2)
		end
	end)

	helpers.it("keeps the given adapter when the owner has no callable remover", function()
		for _, remover in ipairs({ false, "rm" }) do
			local inverse, calls = bound({ remove = { true } })
			local files = { name = "plain" }
			helpers.assert_eq(inverse.restore(created({ remove = remover or nil }), files), true)
			helpers.assert_true(rawequal(calls[1][3], files))
		end
	end)

	helpers.it("reports a refused removal, keeping only a callable cleanup", function()
		local inverse = bound({ remove = { false, "changed", { opaque = true } } })
		local file = created()
		helpers.assert_eq(inverse.restore(file, nil), false)
		helpers.assert_nil(file.removal_cleanup)
		local pending = settling(false)
		inverse = bound({ remove = { "yes", "pending", pending } })
		file.verify_absence = true
		helpers.assert_eq(inverse.restore(file, nil), false, "only a literal success removes")
		helpers.assert_true(rawequal(file.removal_cleanup, pending))
		helpers.assert_nil(file.removal_effect)
	end)
end

local function removal_verification_cases()
	helpers.it("verifies the absence when asked, and never removes a successor afterwards", function()
		local answers = { remove = { true }, read = { "successor", "ok" } }
		local inverse, calls = bound(answers)
		local file, files = created({ verify_absence = true }), { name = "adapter" }
		helpers.assert_eq(inverse.restore(file, files), false)
		helpers.assert_eq(file.removal_effect, true)
		helpers.assert_eq(inverse.restore(file, files), false)
		answers.read = { nil, "absent" }
		helpers.assert_eq(inverse.restore(file, files), true)
		helpers.assert_eq(calls, { { "remove", PATH, files, AFTER }, { "read", PATH, files },
			{ "read", PATH, files }, { "read", PATH, files } })
		answers.remove, answers.read = { true }, { nil, "absent" }
		helpers.assert_eq(inverse.restore(created({ verify_absence = true }), files), true)
	end)

	helpers.it("keeps a removal cleanup that raises, refuses or answers no effect flag", function()
		for _, cleanup in ipairs({ function() error("native failure") end, settling(false, nil, true),
			settling("yes", nil, true), settling(true, nil, nil), settling(true, nil, "removed") }) do
			local inverse, calls = bound({ read = { nil, "absent" } })
			local file = created({ removal_cleanup = cleanup })
			helpers.assert_eq(inverse.restore(file, nil), false)
			helpers.assert_true(rawequal(file.removal_cleanup, cleanup))
			helpers.assert_eq(calls, {})
		end
	end)

	helpers.it("accepts a settled removal, verifying it only when asked", function()
		local inverse, calls = bound({})
		local file = created({ removal_cleanup = settling(true, nil, true) })
		helpers.assert_eq(inverse.restore(file, nil), true)
		helpers.assert_nil(file.removal_cleanup)
		helpers.assert_nil(file.removal_effect)
		helpers.assert_eq(calls, {})
		local files = { name = "adapter" }
		for status, restored in pairs({ absent = true, ok = false }) do
			inverse, calls = bound({ read = { nil, status } })
			file = created({ verify_absence = true, removal_cleanup = settling(true, nil, true) })
			helpers.assert_eq(inverse.restore(file, files), restored, status)
			helpers.assert_eq(file.removal_effect, true)
			helpers.assert_nil(file.removal_cleanup)
			helpers.assert_eq(calls, { { "read", PATH, files } })
		end
	end)

	helpers.it("after a settled removal without effect, accepts an absence or removes again", function()
		local files = { name = "adapter" }
		local inverse, calls = bound({ read = { nil, "absent" } })
		local file = created({ removal_cleanup = settling(true, nil, false) })
		helpers.assert_eq(inverse.restore(file, files), true)
		helpers.assert_nil(file.removal_cleanup)
		helpers.assert_eq(calls, { { "read", PATH, files } })
		inverse, calls = bound({ read = { "after", "ok" }, remove = { true } })
		helpers.assert_eq(inverse.restore(created({ removal_cleanup = settling(true, nil, false) }), files), true)
		helpers.assert_eq(calls, { { "read", PATH, files }, { "remove", PATH, files, AFTER } })
	end)
end

return function(shared_helpers)
	helpers = shared_helpers
	RealWriter = require(WRITER)
	helpers.describe("exact file inverse: writer binding", binding_cases)
	helpers.describe("exact file inverse: forward publication receipt", forward_receipt_cases)
	helpers.describe("exact file inverse: restoring an edited file", edited_file_cases)
	helpers.describe("exact file inverse: removing a created file", function()
		removal_cases()
		removal_verification_cases()
	end)
end
