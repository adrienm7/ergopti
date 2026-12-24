; core/lifecycle/engine/bundle_receipt.ahk

; ==============================================================================
; MODULE: Receipt Of A Verified Bundle
; DESCRIPTION:
; Lets a compiled boot trust the files it extracted without reading them again.
;
; FEATURES & RATIONALE:
; 1. Reading and hashing the 800 files (52 MB) of the bundle took place at every
;    launch, before the first key was served. A complete verification now leaves
;    the size and write time of each file beside them, and a boot that finds the
;    same ones reads the folders only. A file deleted, truncated or written since
;    has another answer, and the boot verifies and repairs as before.
; 2. Only the declared types are trusted that way. Whatever Windows runs (a program, a
;    library, a script) and any type nobody declared is read in full by each boot,
;    before its first use. The pages and their JavaScript are among the trusted types by
;    choice: they run inside our own windows, and their 17 MB would cost each boot more
;    than all the rest.
; 3. The bytes of the trusted files are still all read once per launch, a few at a time once the
;    driver serves the keys: a file altered under the same size and write time is
;    reported then, and the next launch repairs the bundle.
; 4. A write within the clock's own second would go unseen, so a tree written that
;    recently gets no receipt: the next launch verifies it in full.
; ==============================================================================

#Requires AutoHotkey v2.0

; A write time is known to the second.
global BUNDLE_RECEIPT_SETTLED_S := 2
; What Windows does not run: data, and the pages; the last two are whole names.
; test-bundle-trusted-types.cjs judges each type shipped.
global BUNDLE_TRUSTED_TYPES := "i)(?:\.(?:js|html|json|toml|txt|md|css|keylayout|woff2|otf|ttf|bmp|ico|png)|/(?:license|notice))$"

_Bundle_ReceiptPath(BundleDir) {
	return BundleDir . "\.bundle-verified"
}

/**
 * What the folders say of every shipped file: its size and write time, under the
 * build they belong to.
 * @param {String} BundleDir The live tree.
 * @param {Array} Inventory The shipped files: path, size and digest.
 * @returns {String} "" when a file is missing, has another size or was just written.
 */
_Bundle_DescribeTree(BundleDir, Inventory) {
	global BUNDLE_RECEIPT_SETTLED_S
	Sizes := Map(), Times := Map(), Latest := ""
	loop files BundleDir . "\*", "FR" {
		; Not A_LoopFileFullPath: it spells the folder in full where BundleDir may
		; hold a short name (C:\Users\RUNNER~1), and no file was recognised.
		Key := StrLower(StrReplace(SubStr(A_LoopFilePath, StrLen(BundleDir) + 2), "\", "/"))
		Sizes[Key] := A_LoopFileSize, Times[Key] := A_LoopFileTimeModified
	}
	Text := _Bundle_BuildMarker()
	for Row in Inventory {
		Key := StrLower(Row[1])
		if Sizes.Get(Key, -1) != Row[2]
			return ""
		if StrCompare(Times[Key], Latest) > 0
			Latest := Times[Key]
		Text .= "`n" . Key . "`t" . Row[2] . "`t" . Times[Key]
	}
	if Latest == "" || DateDiff(A_Now, Latest, "Seconds") < BUNDLE_RECEIPT_SETTLED_S
		return ""
	return Text
}

/**
 * Whether the tree is still the one a complete verification accepted.
 * @param {String} BundleDir The live tree.
 * @param {Array} Inventory The shipped files.
 * @returns {Boolean}
 */
_Bundle_ReceiptHolds(BundleDir, Inventory) {
	try Kept := FSReadStrict(_Bundle_ReceiptPath(BundleDir))
	catch
		return false
	Found := _Bundle_DescribeTree(BundleDir, Inventory)
	return Found != "" && Kept == Found
}

/**
 * Keeps the receipt of a tree whose bytes were all just verified. Without one the
 * next launch verifies them again, so a refusal is only slower.
 * @param {String} BundleDir The live tree.
 * @param {Array} Inventory The shipped files.
 */
_Bundle_WriteReceipt(BundleDir, Inventory) {
	Text := _Bundle_DescribeTree(BundleDir, Inventory)
	if Text == "" || !FSWriteDurable(_Bundle_ReceiptPath(BundleDir), Text)
		OutputDebug("[bundle] No receipt was kept: the next launch verifies the files again.")
}

/**
 * Whether every file of the tree that is not trusted on its receipt holds its shipped bytes.
 * @param {String} BundleDir The live tree.
 * @param {Array} Inventory The shipped files.
 * @returns {Boolean}
 */
_Bundle_RunnablesAreShipped(BundleDir, Inventory) {
	global BUNDLE_TRUSTED_TYPES
	for Row in Inventory {
		if !RegExMatch(Row[1], BUNDLE_TRUSTED_TYPES) && !_Bundle_AssetIsShipped(BundleDir, Row)
			return false
	}
	return true
}

; The tree this boot trusted on its receipt, whose bytes are still to be read.
global _BundleUnread := 0
; How this boot accepted its files, logged once the logger can write.
global _BundleAdmission := 0

/**
 * Accepts the live tree on its receipt, or by reading every file.
 * @param {String} BundleDir The live tree, whose marker names this build.
 * @param {Array} Inventory The shipped files.
 * @returns {Boolean} False when it must be installed again.
 */
_Bundle_Admit(BundleDir, Inventory) {
	global _BundleUnread, _BundleAdmission
	Started := A_TickCount
	Trusted := _Bundle_ReceiptHolds(BundleDir, Inventory)
	FoldersMs := A_TickCount - Started
	if Trusted {
		if !_Bundle_RunnablesAreShipped(BundleDir, Inventory)
			return false
		_BundleUnread := { Dir: BundleDir, Inventory: Inventory, Next: 1 }
	} else if !_Bundle_VerifyStaging(BundleDir, Inventory)
		return false
	else
		_Bundle_WriteReceipt(BundleDir, Inventory)
	_BundleAdmission := { Trusted: Trusted, FoldersMs: FoldersMs, TotalMs: A_TickCount - Started }
	return true
}

/**
 * Arms the reading of the files this boot trusted, once the driver is at rest.
 * Nothing to arm when the boot read them itself, or in a worker.
 */
Bundle_ArmDeferredCheck() {
	global _BundleUnread, _BundleAdmission
	if IsObject(_BundleAdmission)
		try LoggerInfo("Bundle", "The files of this build were accepted in {1} ms ({2}; {3} ms for the folders).",
			_BundleAdmission.TotalMs, _BundleAdmission.Trusted ? "on their receipt" : "each one read", _BundleAdmission.FoldersMs)
	if IsObject(_BundleUnread)
		_Bundle_ArmCheck(TimingsGet("ui", "bundle_deferred_check_ms"))
}

_Bundle_ArmCheck(DelayMs) {
	if !TimerArmOneShotMs(_Bundle_CheckSlice, DelayMs)
		try LoggerWarn("Bundle", "The files of this build could not be checked after the boot; the next launch does it.")
}

/**
 * Reads the next files for a few milliseconds, then lets the driver serve the keys.
 * A file that is not the shipped one voids the receipt, so the next launch repairs
 * the bundle: the running driver maps files of this one.
 */
_Bundle_CheckSlice() {
	global _BundleUnread
	if !IsObject(_BundleUnread)
		return
	Tree := _BundleUnread, Started := A_TickCount
	while Tree.Next <= Tree.Inventory.Length {
		Row := Tree.Inventory[Tree.Next]
		if !_Bundle_AssetIsShipped(Tree.Dir, Row) {
			_BundleUnread := 0
			; Another build may have taken the folder meanwhile: its own boot verified it.
			if _Bundle_ReadMarker(Tree.Dir) != _Bundle_BuildMarker()
				return
			Voided := FSDelete(_Bundle_ReceiptPath(Tree.Dir))
			try LoggerError("Bundle", "The file '{1}' of this build was altered; the next launch installs it again (receipt voided: {2}).",
				Row[1], Voided ? "yes" : "no")
			return
		}
		Tree.Next += 1
		if TickExpired(Started, TimingsGet("ui", "bundle_check_slice_ms"))
			break
	}
	if Tree.Next <= Tree.Inventory.Length {
		_Bundle_ArmCheck(TimingsGet("ui", "bundle_check_pause_ms"))
		return
	}
	_BundleUnread := 0
	try LoggerInfo("Bundle", "The {1} files of this build are the shipped ones.", Tree.Inventory.Length)
}
