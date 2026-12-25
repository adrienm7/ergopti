; tests/unit/ai/ui_mutation/transactions.ahk

; ==============================================================================
; MODULE: AI Window Mutation Tests: transactions
; DESCRIPTION:
; Includes the behavioural tests that the mutation campaign asks of
; the menu transactions, enable admission, backend lifecycle, auxiliary ownership and build coordinator.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include transactions/transactions_support.ahk
#Include transactions/transactions_helpers.ahk
#Include transactions/transactions_commit.ahk
#Include transactions/transactions_api.ahk
#Include transactions/transactions_retained.ahk
#Include transactions/lifecycle_fixture.ahk
#Include transactions/lifecycle_build_coordinator.ahk
#Include transactions/lifecycle_aux_ownership.ahk
#Include transactions/lifecycle_backend_lifecycle.ahk
#Include transactions/lifecycle_enable_admission.ahk
#Include transactions/lifecycle_coordinator_contract.ahk
