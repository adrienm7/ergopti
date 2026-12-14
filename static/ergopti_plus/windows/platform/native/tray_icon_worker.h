// static/ergopti_plus/windows/platform/native/tray_icon_worker.h
/**
 * @file tray_icon_worker.h
 * @brief One notification-area icon published from its own thread.
 *
 * Shell_NotifyIconW is a synchronous round trip to Explorer: on the script
 * thread a slow Explorer held every keyboard hotkey criterion behind it (the
 * WPM readout once took 1277 ms, named by a keyboard hook stall). The caller
 * hands this worker the latest icon and tip and returns at once; the worker
 * publishes only the newest request, so a slow Explorer drops intermediate
 * frames instead of queuing them. One icon per process.
 */
#ifndef ERGOPTI_TRAY_ICON_WORKER_H
#define ERGOPTI_TRAY_ICON_WORKER_H

#include <stdint.h>
#include <windows.h>
#include <shellapi.h>

#if defined(__cplusplus)
extern "C" {
#endif

#define ERGOPTI_TRAY_API __declspec(dllexport)
#define ERGOPTI_TRAY_CALL __cdecl

enum ErgoptiTray_Status {
	ERGOPTI_TRAY_OK = 1,
	ERGOPTI_TRAY_INVALID = -1,
	ERGOPTI_TRAY_NOT_STARTED = -2,
	ERGOPTI_TRAY_ALREADY_STARTED = -3,
	ERGOPTI_TRAY_THREAD_FAILED = -4,
	ERGOPTI_TRAY_STOP_TIMEOUT = -5
};

/** Counters the caller reads to report what the worker could not do. */
typedef struct ErgoptiTray_Stats {
	uint32_t published;
	uint32_t superseded;
	uint32_t failures;
	uint32_t last_os_error;
} ErgoptiTray_Stats;

/**
 * Starts the worker for icon Id of window Hwnd.
 * @return ERGOPTI_TRAY_OK, or a negative ErgoptiTray_Status.
 */
ERGOPTI_TRAY_API int32_t ERGOPTI_TRAY_CALL ErgoptiTrayIcon_Start(HWND hwnd, uint32_t id);

/**
 * Hands the worker the icon to show and its tip; returns without waiting.
 * On ERGOPTI_TRAY_OK the worker owns Icon and destroys it once replaced,
 * superseded or refused; on any other status the caller still owns it. Tip is
 * copied (at most 127 characters are shown).
 */
ERGOPTI_TRAY_API int32_t ERGOPTI_TRAY_CALL ErgoptiTrayIcon_Show(HICON icon, const wchar_t *tip);

/** Asks the worker to hide the icon; returns without waiting. */
ERGOPTI_TRAY_API int32_t ERGOPTI_TRAY_CALL ErgoptiTrayIcon_Hide(void);

/**
 * Explorer restarted (TaskbarCreated): the next Show adds the icon again.
 * Failures are counted in ErgoptiTray_Stats; the caller republishes on them.
 */
ERGOPTI_TRAY_API int32_t ERGOPTI_TRAY_CALL ErgoptiTrayIcon_Reset(void);

/**
 * Deletes the icon and ends the worker, waiting at most TimeoutMs for it.
 * @return ERGOPTI_TRAY_OK, ERGOPTI_TRAY_NOT_STARTED, or ERGOPTI_TRAY_STOP_TIMEOUT
 *         (the worker still finishes and frees itself).
 */
ERGOPTI_TRAY_API int32_t ERGOPTI_TRAY_CALL ErgoptiTrayIcon_Stop(uint32_t timeout_ms);

/** Copies the worker's counters into Out. */
ERGOPTI_TRAY_API int32_t ERGOPTI_TRAY_CALL ErgoptiTrayIcon_GetStats(ErgoptiTray_Stats *out);

/** The Explorer call and the icon release the worker uses (test seams). */
typedef BOOL (WINAPI *ErgoptiTray_NotifyFn)(DWORD message, PNOTIFYICONDATAW data);
typedef BOOL (WINAPI *ErgoptiTray_DestroyFn)(HICON icon);

#if defined(ERGOPTI_NAV_TESTING)
/** Replaces the ports; NULL restores Shell_NotifyIconW or DestroyIcon. */
void ErgoptiTrayIcon_SetPortsForTest(ErgoptiTray_NotifyFn notify, ErgoptiTray_DestroyFn destroy);
#endif

#if defined(__cplusplus)
}
#endif

#endif
