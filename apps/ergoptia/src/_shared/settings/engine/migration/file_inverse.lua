--- _shared/settings/engine/migration/file_inverse.lua

--- ==============================================================================
--- MODULE: Exact Configuration File Inverse
--- DESCRIPTION:
--- Retains conditional publication effects and native cleanup before restoring
--- an owner's exact source. Retries settle the original receipt before another
--- write, and never replace a source another writer changed in the meantime.
--- ==============================================================================

--- Restores the file a save wrote before this one, once, and tells its owner.
local function restore_companion(restore, file, files)
	local companion = file.companion
	if restore(companion, files) ~= true then return false end
	file.companion = nil
	if companion.on_restored ~= nil then
		companion.on_restored({ status = "ok", content = companion.candidate }, companion.source)
	end
	return true
end

--- Whether a file whose writer raised already holds its source: its publication
--- then had no effect, and there is nothing to restore.
local function never_changed(Writer, file, files)
	if file.effect_unproven ~= true then return false end
	local current, status = Writer.read_classified(file.path, files)
	return status == file.source.status and (status ~= "ok" or current == file.source.content)
end

--- Aims the inverse of a file edited since at its present bytes, so that only
--- the receipt's own rows go back.
--- @return boolean|nil settled The inverse's answer when nothing is left to write.
local function keep_later_edits(Writer, file, files)
	if file.inverse_rows == nil then return nil end
	local current, status = Writer.read_classified(file.path, files)
	if status == "absent" then return true end
	if status ~= "ok" then return false end
	if current == file.candidate then return nil end
	local prepared, _, content = Writer.prepare_batch(file.path, file.inverse_rows, files,
		{ status = "ok", content = current })
	if prepared ~= true then return false end
	file.source, file.candidate = { status = "ok", content = content }, current
	return nil
end

--- The adapter that removes a created file: the owner's own removal stands in
--- for a native adapter without a conditional one.
local function removal_adapter(Writer, file, files)
	if type(file.remove) ~= "function"
		or (type(files) == "table" and type(files.remove_if_unchanged) == "function") then return files end
	return { read_with_status = function(path) return Writer.read_classified(path, files) end,
		remove_exact = file.remove }
end

-- One algorithm serves both the original module API and each explicit wizard
-- cohort. The factory binds only the actual current shared writer constructor.
local function bind_writer(Writer)
	local M = {}

	--- Settles the forward publication's native receipt before runtime compensation.
	--- A proven no-effect refusal owes no source mutation, even if a successor exists.
	--- @param file table Private path, source, candidate and publication receipt.
	--- @return boolean settled
	function M.settle_publication(file)
		if file.publication_cleanup == nil then return true end
		local settled, _, published = Writer.retry_publication_cleanup(file)
		if settled ~= true then return false end
		if published == false then file.restored = true end
		return true
	end

	--- Restores a private exact source while retaining all refused native effects.
	--- Its `companion`, the file the same save wrote first, goes back too; a file with
	--- `inverse_rows` keeps what others saved since: only those rows go back.
	--- @param file table Private source/candidate, effect state and optional verify_absence policy.
	--- @param files table Classified native adapter.
	--- @return boolean restored
	function M.restore(file, files)
		if file.companion ~= nil and restore_companion(M.restore, file, files) ~= true then return false end
		if M.settle_publication(file) ~= true then return false end
		if file.restored == true then return true end
		if file.inverse_receipt ~= nil then
			local settled, _, published = Writer.retry_publication_cleanup(file.inverse_receipt)
			if settled ~= true then return false end
			if published == true then
				-- The inverse already wrote. Verify its target; repeating it would
				-- replace a later source or lose the exact terminal receipt.
				local current, status = Writer.read_classified(file.path, files)
				local verified = status == file.source.status
					and (status ~= "ok" or current == file.source.content)
				if verified then file.inverse_receipt = nil end
				return verified
			end
			file.inverse_receipt = nil
		end
		if file.removal_effect == true then
			local _, status = Writer.read_classified(file.path, files)
			return status == "absent"
		end
		if file.removal_cleanup ~= nil then
			local call_ok, settled, _, removed = pcall(file.removal_cleanup)
			if not call_ok or settled ~= true or type(removed) ~= "boolean" then return false end
			file.removal_cleanup = nil
			if removed == true then
				if file.verify_absence ~= true then return true end
				file.removal_effect = true
				local _, status = Writer.read_classified(file.path, files)
				return status == "absent"
			end
			local _, status = Writer.read_classified(file.path, files)
			if status == "absent" then return true end
		end
		if never_changed(Writer, file, files) then return true end
		local settled = keep_later_edits(Writer, file, files)
		if settled ~= nil then return settled end
		local expected = { status = "ok", content = file.candidate }
		if file.source.status == "absent" then
			local removed, _, retry_cleanup = Writer.remove_if_unchanged(file.path,
				removal_adapter(Writer, file, files), expected)
			if type(retry_cleanup) == "function" then file.removal_cleanup = retry_cleanup end
			if removed == true and file.verify_absence == true then
				file.removal_effect = true
				local _, status = Writer.read_classified(file.path, files)
				return status == "absent"
			end
			return removed == true
		end
		local restored, _, retry_cleanup = Writer.publish_if_unchanged(file.path, file.source.content, files, expected)
		if type(retry_cleanup) == "function" then
			file.inverse_receipt = { publication_cleanup = retry_cleanup }
		end
		return restored == true
	end

	return M
end

local M = bind_writer(require("core.text.engine.toml_codec.writer"))

--- Constructs the unchanged inverse against its genuine current writer cohort.
--- @return table inverse Exact settlement and inverse callbacks.
--- @return table writer Actual current shared writer used by those callbacks.
function M.for_current_writer()
	local Writer = require("core.text.engine.toml_codec.writer")
	return bind_writer(Writer), Writer
end

return M
