// static/ergopti_plus/windows/platform/native/tray_icon_worker_test.c
/**
 * @file tray_icon_worker_test.c
 * @brief The notification icon worker against a deliberately slow Explorer.
 *
 * The notify port sleeps or blocks like an Explorer that does not answer: the
 * caller's Show and Hide must return at once, intermediate frames must be
 * dropped (each icon released exactly once), and the newest frame must be the
 * one published. Fake icon handles never reach the real shell.
 */
#include "tray_icon_worker.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>

#define ICON_COUNT 64
#define SLOW_NOTIFY_MS 300

static volatile LONG g_destroyed[ICON_COUNT + 1];
static volatile LONG g_calls;
static volatile LONG g_adds;
static volatile LONG g_modifies;
static volatile LONG g_deletes;
static volatile LONG g_hidden_state;
static volatile LONG_PTR g_last_icon;
static wchar_t g_last_tip[128];
static DWORD g_notify_sleep_ms;
static HANDLE g_notify_gate;
static BOOL g_notify_result = TRUE;

static HICON FakeIcon(int index)
{
	return (HICON)(LONG_PTR)index;
}

static BOOL WINAPI FakeNotify(DWORD message, PNOTIFYICONDATAW data)
{
	assert(data->cbSize == sizeof(*data) && data->uID == 0x4550);
	if (g_notify_gate != NULL) WaitForSingleObject(g_notify_gate, INFINITE);
	if (g_notify_sleep_ms) Sleep(g_notify_sleep_ms);
	InterlockedIncrement(&g_calls);
	if (message == NIM_ADD) InterlockedIncrement(&g_adds);
	if (message == NIM_MODIFY) InterlockedIncrement(&g_modifies);
	if (message == NIM_DELETE) InterlockedIncrement(&g_deletes);
	if (!g_notify_result) {
		SetLastError(ERROR_TIMEOUT);
		return FALSE;
	}
	if (data->uFlags & NIF_ICON) {
		InterlockedExchangePointer((PVOID volatile *)&g_last_icon, (PVOID)data->hIcon);
		wcsncpy_s(g_last_tip, ARRAYSIZE(g_last_tip), data->szTip, _TRUNCATE);
	}
	if (data->uFlags & NIF_STATE) InterlockedExchange(&g_hidden_state, (LONG)(data->dwState & NIS_HIDDEN));
	return TRUE;
}

static BOOL WINAPI FakeDestroy(HICON icon)
{
	LONG_PTR index = (LONG_PTR)icon;
	assert(index >= 1 && index <= ICON_COUNT);
	InterlockedIncrement(&g_destroyed[index]);
	return TRUE;
}

static void Reset(void)
{
	memset((void *)g_destroyed, 0, sizeof(g_destroyed));
	g_calls = g_adds = g_modifies = g_deletes = 0;
	g_hidden_state = 0;
	g_last_icon = 0;
	g_last_tip[0] = L'\0';
	g_notify_sleep_ms = 0;
	g_notify_gate = NULL;
	g_notify_result = TRUE;
	ErgoptiTrayIcon_SetPortsForTest(FakeNotify, FakeDestroy);
}

static HWND FakeWindow(void)
{
	return (HWND)(LONG_PTR)0x1234;
}

/** Waits until the worker has settled Expected requests (published, superseded or failed). */
static void WaitSettled(uint32_t expected)
{
	ErgoptiTray_Stats stats;
	DWORD started = GetTickCount();
	for (;;) {
		assert(ErgoptiTrayIcon_GetStats(&stats) == ERGOPTI_TRAY_OK);
		if (stats.published + stats.superseded + stats.failures >= expected) return;
		assert(GetTickCount() - started < 10000);
		Sleep(5);
	}
}

static double ElapsedMs(LARGE_INTEGER from, LARGE_INTEGER to)
{
	LARGE_INTEGER frequency;
	QueryPerformanceFrequency(&frequency);
	return (double)(to.QuadPart - from.QuadPart) * 1000.0 / (double)frequency.QuadPart;
}

static void TestLifecycleRefusals(void)
{
	Reset();
	assert(ErgoptiTrayIcon_Show(FakeIcon(1), L"x") == ERGOPTI_TRAY_NOT_STARTED);
	assert(g_destroyed[1] == 0);
	assert(ErgoptiTrayIcon_Hide() == ERGOPTI_TRAY_NOT_STARTED);
	assert(ErgoptiTrayIcon_Stop(10) == ERGOPTI_TRAY_NOT_STARTED);
	assert(ErgoptiTrayIcon_Start(NULL, 0x4550) == ERGOPTI_TRAY_INVALID);
	assert(ErgoptiTrayIcon_Start(FakeWindow(), 0x4550) == ERGOPTI_TRAY_OK);
	assert(ErgoptiTrayIcon_Start(FakeWindow(), 0x4550) == ERGOPTI_TRAY_ALREADY_STARTED);
	assert(ErgoptiTrayIcon_Show(NULL, L"x") == ERGOPTI_TRAY_INVALID);
	assert(ErgoptiTrayIcon_GetStats(NULL) == ERGOPTI_TRAY_INVALID);
	/* Hiding an icon never added asks nothing of Explorer. */
	assert(ErgoptiTrayIcon_Hide() == ERGOPTI_TRAY_OK);
	assert(ErgoptiTrayIcon_Stop(5000) == ERGOPTI_TRAY_OK);
	assert(g_calls == 0);
}

static void TestAddThenModifyThenDelete(void)
{
	Reset();
	assert(ErgoptiTrayIcon_Start(FakeWindow(), 0x4550) == ERGOPTI_TRAY_OK);
	assert(ErgoptiTrayIcon_Show(FakeIcon(1), L"41 WPM") == ERGOPTI_TRAY_OK);
	WaitSettled(1);
	assert(g_adds == 1 && g_modifies == 0 && g_last_icon == 1 && g_hidden_state == 0);
	assert(wcscmp(g_last_tip, L"41 WPM") == 0);
	assert(ErgoptiTrayIcon_Show(FakeIcon(2), L"42 WPM") == ERGOPTI_TRAY_OK);
	WaitSettled(2);
	/* The shell copied icon 2: icon 1 is released, icon 2 is kept until replaced. */
	assert(g_adds == 1 && g_modifies == 1 && g_destroyed[1] == 1 && g_destroyed[2] == 0);
	assert(ErgoptiTrayIcon_Hide() == ERGOPTI_TRAY_OK);
	WaitSettled(3);
	assert(g_hidden_state == NIS_HIDDEN && g_destroyed[2] == 0);
	/* Explorer restarted: the next show adds again. */
	assert(ErgoptiTrayIcon_Reset() == ERGOPTI_TRAY_OK);
	assert(ErgoptiTrayIcon_Show(FakeIcon(3), L"43 WPM") == ERGOPTI_TRAY_OK);
	WaitSettled(4);
	assert(g_adds == 2 && g_destroyed[2] == 1 && g_hidden_state == 0);
	assert(ErgoptiTrayIcon_Stop(5000) == ERGOPTI_TRAY_OK);
	assert(g_deletes == 1 && g_destroyed[3] == 1);
	assert(ErgoptiTrayIcon_Show(FakeIcon(4), L"x") == ERGOPTI_TRAY_NOT_STARTED);
}

/** A slow Explorer: callers never wait, intermediate frames are dropped. */
static void TestSlowExplorerNeverBlocksTheCaller(void)
{
	LARGE_INTEGER before, after;
	double slowest = 0.0;
	ErgoptiTray_Stats stats;
	int index;
	Reset();
	g_notify_sleep_ms = SLOW_NOTIFY_MS;
	assert(ErgoptiTrayIcon_Start(FakeWindow(), 0x4550) == ERGOPTI_TRAY_OK);
	for (index = 1; index <= ICON_COUNT; ++index) {
		wchar_t tip[16];
		swprintf_s(tip, ARRAYSIZE(tip), L"%d WPM", index);
		QueryPerformanceCounter(&before);
		assert(ErgoptiTrayIcon_Show(FakeIcon(index), tip) == ERGOPTI_TRAY_OK);
		QueryPerformanceCounter(&after);
		if (ElapsedMs(before, after) > slowest) slowest = ElapsedMs(before, after);
		Sleep(10);
	}
	/* 64 frames in ~640 ms against a 300 ms Explorer: no call waited for it. */
	printf("[tray] slowest Show against a %d ms Explorer: %.3f ms\n", SLOW_NOTIFY_MS, slowest);
	assert(slowest < 50.0);
	WaitSettled(ICON_COUNT);
	assert(ErgoptiTrayIcon_GetStats(&stats) == ERGOPTI_TRAY_OK);
	assert(stats.published + stats.superseded == ICON_COUNT && stats.failures == 0);
	assert(stats.superseded >= ICON_COUNT / 2);
	/* The newest frame is the one Explorer shows. */
	assert(g_last_icon == ICON_COUNT && wcscmp(g_last_tip, L"64 WPM") == 0);
	for (index = 1; index < ICON_COUNT; ++index) assert(g_destroyed[index] == 1);
	assert(g_destroyed[ICON_COUNT] == 0);
	assert(ErgoptiTrayIcon_Stop(5000) == ERGOPTI_TRAY_OK);
	assert(g_destroyed[ICON_COUNT] == 1);
}

/** Explorer hangs: Stop gives up after its timeout and a later Stop completes. */
static void TestStopTimeoutStaysPending(void)
{
	Reset();
	g_notify_gate = CreateEventW(NULL, TRUE, FALSE, NULL);
	assert(g_notify_gate != NULL);
	assert(ErgoptiTrayIcon_Start(FakeWindow(), 0x4550) == ERGOPTI_TRAY_OK);
	assert(ErgoptiTrayIcon_Show(FakeIcon(1), L"1") == ERGOPTI_TRAY_OK);
	Sleep(50);
	assert(ErgoptiTrayIcon_Show(FakeIcon(2), L"2") == ERGOPTI_TRAY_OK);
	assert(ErgoptiTrayIcon_Stop(50) == ERGOPTI_TRAY_STOP_TIMEOUT);
	/* The frame queued behind the hung call was dropped by the stop. */
	assert(g_destroyed[2] == 1);
	assert(ErgoptiTrayIcon_Show(FakeIcon(3), L"3") == ERGOPTI_TRAY_NOT_STARTED);
	assert(ErgoptiTrayIcon_Start(FakeWindow(), 0x4550) == ERGOPTI_TRAY_ALREADY_STARTED);
	SetEvent(g_notify_gate);
	assert(ErgoptiTrayIcon_Stop(5000) == ERGOPTI_TRAY_OK);
	assert(g_destroyed[1] == 1 && g_deletes == 1);
	CloseHandle(g_notify_gate);
	g_notify_gate = NULL;
}

/** A refused call is counted so the caller republishes, and frees its icon. */
static void TestRefusalIsCounted(void)
{
	ErgoptiTray_Stats stats;
	Reset();
	g_notify_result = FALSE;
	assert(ErgoptiTrayIcon_Start(FakeWindow(), 0x4550) == ERGOPTI_TRAY_OK);
	assert(ErgoptiTrayIcon_Show(FakeIcon(1), L"1") == ERGOPTI_TRAY_OK);
	WaitSettled(1);
	assert(ErgoptiTrayIcon_GetStats(&stats) == ERGOPTI_TRAY_OK);
	assert(stats.failures == 1 && stats.last_os_error == ERROR_TIMEOUT && g_destroyed[1] == 1);
	/* The refused add left the icon unadded: the next show adds again. */
	g_notify_result = TRUE;
	assert(ErgoptiTrayIcon_Show(FakeIcon(2), L"2") == ERGOPTI_TRAY_OK);
	WaitSettled(2);
	assert(g_adds == 2);
	assert(ErgoptiTrayIcon_Stop(5000) == ERGOPTI_TRAY_OK);
}

int main(void)
{
	TestLifecycleRefusals();
	TestAddThenModifyThenDelete();
	TestSlowExplorerNeverBlocksTheCaller();
	TestStopTimeoutStaysPending();
	TestRefusalIsCounted();
	ErgoptiTrayIcon_SetPortsForTest(NULL, NULL);
	puts("tray_icon_worker_test: all checks passed");
	return 0;
}
