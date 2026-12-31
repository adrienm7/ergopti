// apps/ergoptia/src/windows/tests/unit/platform/native/nav_edges_fixture.h

/*
 * MODULE: Navigation Owner Under Test
 * DESCRIPTION:
 * The shipped navigation owner, read whole into the test that includes this, with
 * the calls it makes to Windows answered from here and written down in order.
 *
 * FEATURES & RATIONALE:
 * 1. The source is compiled as the release compiles it, without its test seams:
 *    a case speaks to the functions the hook runs.
 * 2. The lock is counted. Windows can call the hook back while it sends a key or
 *    passes one on, so no such call may be made with the lock held.
 */
#ifndef ERGOPTI_NAV_EDGES_FIXTURE_H
#define ERGOPTI_NAV_EDGES_FIXTURE_H

#include "c_cases.h"
#include <windows.h>
#include <stdbool.h>

/* The portable header leaves it out: no portable test sends text. */
#define KEYEVENTF_UNICODE 4u
#define COUNT(table) (sizeof(table) / sizeof(table[0]))
#define WITH(base, ...) ({ __auto_type s = base; __VA_ARGS__; s; })

/* ==================================== */
/* ======= 1/ What Windows Sees ======= */
/* ==================================== */

typedef enum Door { PASSED = 1, SENT, POSTED, SIGNALED, CLOSED, ARMED, UNTHREADED, LOCK_MADE } Door;
typedef struct Said {
	Door door;
	uintptr_t first, second, third, fourth;
} Said;
static Said g_said[16];
static unsigned g_said_count, g_said_read;
static int g_depth;

static void say(Door door, uintptr_t first, uintptr_t second, uintptr_t third, uintptr_t fourth)
{
	CHECK(g_said_count < COUNT(g_said));
	g_said[g_said_count++] = (Said){door, first, second, third, fourth};
}
/* The next call Windows received, in full. */
static void heard(Door door, uintptr_t first, uintptr_t second, uintptr_t third, uintptr_t fourth)
{
	CHECK(g_said_read < g_said_count);
	Said next = g_said[g_said_read++];
	CHECK(next.door == door);
	CHECK(next.first == first && next.second == second && next.third == third && next.fourth == fourth);
}
/* Windows received nothing else, and the lock is free. */
static void silence(void)
{
	CHECK(g_said_read == g_said_count);
	CHECK(g_depth == 0);
	g_said_read = g_said_count = 0;
}

static void lock_entered(CRITICAL_SECTION *lock) { CHECK(++g_depth == 1); }
static void lock_left(CRITICAL_SECTION *lock) { CHECK(--g_depth == 0); }
static BOOL g_no_lock;
static BOOL lock_made(CRITICAL_SECTION *lock, DWORD spins, DWORD flags)
{
	say(LOCK_MADE, (uintptr_t)lock, spins, flags, 0);
	if (g_no_lock) SetLastError(ERROR_NOT_ENOUGH_MEMORY);
	return !g_no_lock;
}

enum { NEXT_HOOK_ANSWER = 0x5A5A };
static LRESULT passed_on(HHOOK hook, int code, WPARAM message, LPARAM data)
{
	CHECK(g_depth == 0);
	say(PASSED, (uintptr_t)hook, (uintptr_t)code, message, (uintptr_t)data);
	return NEXT_HOOK_ANSWER;
}
static BOOL posted(HWND window, UINT message, WPARAM first, LPARAM second)
{
	CHECK(g_depth == 0);
	say(POSTED, (uintptr_t)window, message, first, (uintptr_t)second);
	return TRUE;
}
static DWORD g_signal_error;
static BOOL signaled(HANDLE event)
{
	CHECK(g_depth == 0);
	say(SIGNALED, (uintptr_t)event, 0, 0, 0);
	if (g_signal_error == ERROR_SUCCESS) return TRUE;
	SetLastError(g_signal_error);
	return FALSE;
}
static BOOL closed(HANDLE handle)
{
	say(CLOSED, (uintptr_t)handle, 0, 0, 0);
	return TRUE;
}
static BOOL unthreaded(HINSTANCE module)
{
	say(UNTHREADED, (uintptr_t)module, 0, 0, 0);
	return TRUE;
}
static DWORD g_timer_error;
static BOOL armed(HANDLE timer, const LARGE_INTEGER *due, LONG period, void *routine, void *with, BOOL resume)
{
	CHECK(routine == NULL && with == NULL);
	say(ARMED, (uintptr_t)timer, (uintptr_t)due->QuadPart, (uintptr_t)period, (uintptr_t)resume);
	if (g_timer_error == ERROR_SUCCESS) return TRUE;
	SetLastError(g_timer_error);
	return FALSE;
}

/* What SendInput was given last, how many it takes, and what happens meanwhile. */
static INPUT g_sent[2];
static UINT g_taken = 2;
static DWORD g_send_error;
static void (*g_while_sending)(void);
static UINT sent_keys(UINT count, INPUT *inputs, int size)
{
	CHECK(g_depth == 0);
	say(SENT, count, (uintptr_t)size, 0, 0);
	CHECK(count == COUNT(g_sent));
	memcpy(g_sent, inputs, sizeof(g_sent));
	if (g_while_sending) g_while_sending();
	if (g_send_error != ERROR_SUCCESS) SetLastError(g_send_error);
	return g_taken;
}

/* The keys Windows says are down, as GetAsyncKeyState answers. */
static SHORT g_keys[256];
static unsigned g_keys_asked;
static SHORT key_state(int vk)
{
	CHECK(vk >= 0 && vk < 256);
	++g_keys_asked;
	return g_keys[vk];
}
enum { HELD = -0x8000 };

static int g_editor_busy;
static int editor_busy(void) { return g_editor_busy; }

#undef CallNextHookEx
#undef PostMessageW
#undef SetEvent
#undef DisableThreadLibraryCalls
#undef SetWaitableTimer
#undef SendInput
#undef GetAsyncKeyState
#define EnterCriticalSection lock_entered
#define LeaveCriticalSection lock_left
#define InitializeCriticalSectionEx lock_made
#define CallNextHookEx passed_on
#define PostMessageW posted
#define SetEvent signaled
#define CloseHandle closed
#define DisableThreadLibraryCalls unthreaded
#define SetWaitableTimer armed
#define SendInput sent_keys
#define GetAsyncKeyState key_state
#define ErgoptiEditor_IsBusy editor_busy
#include "nav_event_owner.c"

/* ================================ */
/* ======= 2/ A Sound Owner ======= */
/* ================================ */

#define S (&g_nav_state)
enum { NAV_TOKEN = 0xA1, NAV_EPOCH = 0xE1, NAV_PLAN = 71, PROFILE_TOKEN = 0xB1, PROFILE_EPOCH = 0xE2, PROFILE_PLAN = 72 };
enum { CONTROL = 1, ALT = 2, SHIFT = 4, WIN = 8 };
enum { LCTRL = 0x01, RCTRL = 0x02, LALT = 0x04, RALT = 0x08, LSHIFT = 0x10, RSHIFT = 0x20, LWIN = 0x40, RWIN = 0x80 };
enum { PASS = 0, SUPPRESS = 1, NO_ROUTE = 0xFF, DOWN = 1, UP = 2, INPUT_LEVEL = 2 };
/* The stamp of AutoHotkey's Send at level zero; level N stamps N less. */
#define AHK_MARKER 0xFFC3D44Dull
#define REPLAY_MARKER 0x4552475054524D31ull

/* Two passed arrows, then Alt+1 to Alt+0 for the ten slots. */
static void nav_plan(ErgoptiNav_Binding plan[12])
{
	memset(plan, 0, 12 * sizeof(*plan));
	plan[0] = (ErgoptiNav_Binding){.axis = 1, .action = 1, .pass_through = 1, .code = VK_UP, .delta = -1, .input_level = INPUT_LEVEL};
	plan[1] = (ErgoptiNav_Binding){.axis = 1, .action = 1, .pass_through = 1, .code = VK_DOWN, .delta = 1, .input_level = INPUT_LEVEL};
	for (int target = 1; target <= 10; ++target)
		plan[target + 1] = (ErgoptiNav_Binding){.axis = 1, .action = 2, .modifiers = ALT, .code = (uint16_t)('0' + target % 10),
			.target = (uint8_t)target, .input_level = INPUT_LEVEL};
}
/* Ctrl+1 to Ctrl+9, by the scan codes of the digit row. */
static void profile_plan(ErgoptiNav_Binding plan[9])
{
	memset(plan, 0, 9 * sizeof(*plan));
	for (int target = 1; target <= 9; ++target)
		plan[target - 1] = (ErgoptiNav_Binding){.axis = 2, .action = 3, .modifiers = CONTROL, .code = (uint16_t)(target + 1),
			.target = (uint8_t)target, .input_level = INPUT_LEVEL};
}

/* A suggestion of three lines, the second one chosen, and five profiles. */
static void begin(void)
{
	memset(S, 0, sizeof(*S));
	nav_plan(S->active_plan);
	profile_plan(S->profile_plan);
	S->active_plan_valid = S->profile_plan_valid = 1;
	S->active_plan_generation = NAV_PLAN;
	S->profile_plan_generation = PROFILE_PLAN;
	S->active_owner = (ErgoptiNav_Owner){.token = NAV_TOKEN, .epoch = NAV_EPOCH, .slot_count = 3, .active_index = 2};
	S->profile_owner = (ErgoptiNav_ProfileOwner){.token = PROFILE_TOKEN, .epoch = PROFILE_EPOCH, .profile_count = 5};
	S->next_receipt_sequence = 40;
}

/* What stands just after a table is not a row of it. */
#define PAST(table) ((void *)((table) + COUNT(table)))

static NavState g_before;
static void remember(void) { memcpy(&g_before, S, sizeof(g_before)); }
static bool unchanged(void) { return memcmp(&g_before, S, sizeof(g_before)) == 0; }

/* What an unset local would hold: a value nobody chose, never a lucky zero. */
static void __attribute__((noinline)) soil(void)
{
	uint8_t junk[8192];
	memset(junk, 0xA5, sizeof(junk));
	__asm__ volatile("" : : "r"(junk) : "memory");
}

/* A key named by its virtual key and scan code; digits keep their own row. */
static ErgoptiNav_TestEvent key(uint16_t vk, uint8_t modifiers, uint8_t kind)
{
	ErgoptiNav_TestEvent event = {.vk = vk, .modifiers = modifiers, .kind = kind};
	if (vk > '0' && vk <= '9') event.sc = (uint16_t)(vk - '0' + 1);
	return event;
}
static bool same_result(const ErgoptiNav_DispatchResult *result, uint8_t disposition, uint8_t created, uint8_t route, uint64_t sequence)
{
	return result->disposition == disposition && result->receipt_created == created && result->route_index == route
		&& result->reserved == 0 && result->receipt_sequence == sequence;
}

#endif
