// platform/native/workers/wlan_probe/wlan_probe.h
/**
 * @file wlan_probe.h
 * @brief One Wi-Fi observation read on its own thread.
 *
 * WlanOpenHandle is a round trip to the WLAN service. On the script thread it held
 * every key for as long as the service took: 0.33 to 1.42 s on hosted Windows, where
 * Windows lets a key through after 300 ms. The caller starts a read, returns at once
 * and collects the finished observation later. One read at a time per process.
 */
#ifndef ERGOPTI_WLAN_PROBE_H
#define ERGOPTI_WLAN_PROBE_H

#include <stdint.h>
#include <windows.h>

#if defined(__cplusplus)
extern "C" {
#endif

#define ERGOPTI_WLAN_API __declspec(dllexport)
#define ERGOPTI_WLAN_CALL __cdecl

/* DOT11_SSID holds at most 32 octets. */
#define ERGOPTI_WLAN_SSID_BYTES 32

enum ErgoptiWlan_Result {
	ERGOPTI_WLAN_OK = 1,
	ERGOPTI_WLAN_PENDING = 0,
	ERGOPTI_WLAN_INVALID = -1,
	ERGOPTI_WLAN_NOTHING = -2,
	ERGOPTI_WLAN_THREAD_FAILED = -3
};

/** What a read proved. A failure is no disconnect. */
enum ErgoptiWlan_Status {
	ERGOPTI_WLAN_UNKNOWN = 0,
	ERGOPTI_WLAN_DISCONNECTED = 1,
	ERGOPTI_WLAN_CONNECTED = 2
};

/** 52 bytes, read by offset in core/network/adapters/wifi_probe.ahk. */
typedef struct ErgoptiWlan_Sample {
	uint32_t status;
	uint32_t signal_percent;
	/* Since the read ended; saturates. */
	uint32_t age_ms;
	uint32_t ssid_length;
	uint8_t ssid[ERGOPTI_WLAN_SSID_BYTES];
	uint32_t read_ms;
} ErgoptiWlan_Sample;

/**
 * Starts a read and returns without waiting. An observation nobody collected is
 * dropped.
 * @return ERGOPTI_WLAN_OK, ERGOPTI_WLAN_PENDING while a read is under way, or
 *         ERGOPTI_WLAN_THREAD_FAILED.
 */
ERGOPTI_WLAN_API int32_t ERGOPTI_WLAN_CALL ErgoptiWlan_Begin(void);

/**
 * Hands over the finished observation, once.
 * @return ERGOPTI_WLAN_OK, ERGOPTI_WLAN_PENDING while the read is under way,
 *         ERGOPTI_WLAN_NOTHING when none was started, or ERGOPTI_WLAN_INVALID.
 */
ERGOPTI_WLAN_API int32_t ERGOPTI_WLAN_CALL ErgoptiWlan_Collect(ErgoptiWlan_Sample *out);

/**
 * Reads WLAN_CONNECTION_ATTRIBUTES into Out, which stays unknown unless every field
 * is there and valid.
 */
void ErgoptiWlan_ReadAttributes(const void *data, uint32_t size, ErgoptiWlan_Sample *out);

#if defined(ERGOPTI_NAV_TESTING)
/** What the thread runs (test seam); NULL restores the WLAN service. */
typedef void (*ErgoptiWlan_ReadFn)(ErgoptiWlan_Sample *out);
void ErgoptiWlan_SetReadForTest(ErgoptiWlan_ReadFn read);
#endif

#if defined(__cplusplus)
}
#endif

#endif
