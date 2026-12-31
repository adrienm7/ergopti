// apps/ergoptia/src/macos/launcher/Tests/CPOSIXCompatibilityTests/lifecycle_contract_test.c
/*
 * MODULE: Lifecycle Descriptor Tests
 * DESCRIPTION:
 * A program the launcher starts inherits its lifecycle lock under one fixed
 * descriptor number, and other processes look for the lock under that number.
 * The Swift side asks a function for it, the C++ side reads the header: both
 * must name the same one, and a child must be able to hold it.
 */
#include "OwnedRuntimeLifecycleContract.h"
#include "c_cases.h"
#include <unistd.h>

/* What launchd lets a program open unless told otherwise. */
enum { DESCRIPTORS_BY_DEFAULT = 256 };

static void one_number_for_both_sides(void)
{
	int32_t descriptor = ergopti_owned_runtime_lifecycle_child_descriptor();
	CHECK(descriptor == ERGOPTI_OWNED_RUNTIME_LIFECYCLE_CHILD_DESCRIPTOR);
	/* It replaces no standard stream. */
	CHECK(descriptor > STDERR_FILENO && descriptor < DESCRIPTORS_BY_DEFAULT);
}

static const CCase tests[] = {
		{"one number for both sides", one_number_for_both_sides},
	};
RUN_CASES(tests)
