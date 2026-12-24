// platform/native/workers/wlan_probe/wlan_probe_test.c
/**
 * @file wlan_probe_test.c
 * @brief The Wi-Fi read against a WLAN service that does not answer.
 *
 * The read waits on an event: starting and collecting must return at once meanwhile,
 * and a second start must not add a thread. No real network is read.
 */
#include "wlan_probe.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <wlanapi.h>

/* The offsets the AutoHotkey adapter reads the sample at. */
C_ASSERT(sizeof(ErgoptiWlan_Sample) == 52);
C_ASSERT(FIELD_OFFSET(ErgoptiWlan_Sample, ssid) == 16);
C_ASSERT(FIELD_OFFSET(ErgoptiWlan_Sample, read_ms) == 48);

/* A caller that waits for the service waits this long at least. */
#define SLOW_READ_MS 400
#define AT_ONCE_MS 100
#define SETTLE_MS 5000

static HANDLE g_answer;
static volatile LONG g_reads;

static void Require(int condition, const char *message)
{
	if (condition) return;
	fprintf(stderr, "wlan_probe_test: %s\n", message);
	exit(1);
}

static void SlowRead(ErgoptiWlan_Sample *out)
{
	WaitForSingleObject(g_answer, INFINITE);
	InterlockedIncrement(&g_reads);
	out->status = ERGOPTI_WLAN_CONNECTED;
	out->signal_percent = 70;
	out->ssid_length = 2;
	out->ssid[0] = 0xC3;
	out->ssid[1] = 0x28;
}

static int32_t CollectSettled(ErgoptiWlan_Sample *out)
{
	ULONGLONG started = GetTickCount64();
	int32_t result;
	do {
		result = ErgoptiWlan_Collect(out);
		if (result == ERGOPTI_WLAN_PENDING) Sleep(5);
	} while (result == ERGOPTI_WLAN_PENDING && GetTickCount64() - started < SETTLE_MS);
	return result;
}

static void TestCallerNeverWaits(void)
{
	ErgoptiWlan_Sample sample;
	ULONGLONG started;
	g_answer = CreateEventW(NULL, TRUE, FALSE, NULL);
	Require(g_answer != NULL, "the gate must exist");
	ErgoptiWlan_SetReadForTest(SlowRead);
	Require(ErgoptiWlan_Collect(&sample) == ERGOPTI_WLAN_NOTHING, "nothing was started yet");
	Require(ErgoptiWlan_Collect(NULL) == ERGOPTI_WLAN_INVALID, "a sample needs a place");
	started = GetTickCount64();
	Require(ErgoptiWlan_Begin() == ERGOPTI_WLAN_OK, "the read starts");
	Require(ErgoptiWlan_Collect(&sample) == ERGOPTI_WLAN_PENDING, "the service has not answered");
	Require(ErgoptiWlan_Begin() == ERGOPTI_WLAN_PENDING, "a hung service costs one thread");
	Require(GetTickCount64() - started < AT_ONCE_MS, "no call may wait for the service");
	Sleep(SLOW_READ_MS);
	SetEvent(g_answer);
	memset(&sample, 0xFF, sizeof(sample));
	Require(CollectSettled(&sample) == ERGOPTI_WLAN_OK, "the answer is collected");
	Require(sample.status == ERGOPTI_WLAN_CONNECTED && sample.signal_percent == 70 && sample.ssid_length == 2
		&& sample.ssid[0] == 0xC3 && sample.ssid[1] == 0x28, "the raw octets are kept");
	Require(sample.read_ms >= SLOW_READ_MS / 2, "the sample says how long the service took");
	Require(ErgoptiWlan_Collect(&sample) == ERGOPTI_WLAN_NOTHING, "an observation is handed over once");
	Require(g_reads == 1, "the refused start read nothing");
	Require(ErgoptiWlan_Begin() == ERGOPTI_WLAN_OK, "the slot is free again");
	Require(CollectSettled(&sample) == ERGOPTI_WLAN_OK && g_reads == 2, "and serves the next read");
	CloseHandle(g_answer);
}

static void TestUncollectedIsDropped(void)
{
	ErgoptiWlan_Sample sample;
	g_answer = CreateEventW(NULL, TRUE, TRUE, NULL);
	Require(ErgoptiWlan_Begin() == ERGOPTI_WLAN_OK, "a first read");
	Sleep(SLOW_READ_MS);
	Require(ErgoptiWlan_Begin() == ERGOPTI_WLAN_OK, "replaces what nobody collected");
	Require(CollectSettled(&sample) == ERGOPTI_WLAN_OK && sample.age_ms < SLOW_READ_MS, "the newest one is served");
	Require(ErgoptiWlan_Begin() == ERGOPTI_WLAN_OK, "a last read");
	Sleep(SLOW_READ_MS);
	Require(CollectSettled(&sample) == ERGOPTI_WLAN_OK && sample.age_ms >= SLOW_READ_MS / 2, "an old one says its age");
	CloseHandle(g_answer);
}

static void TestAttributes(void)
{
	WLAN_CONNECTION_ATTRIBUTES attributes;
	ErgoptiWlan_Sample sample;
	memset(&attributes, 0, sizeof(attributes));
	attributes.wlanAssociationAttributes.dot11Ssid.uSSIDLength = 3;
	memcpy(attributes.wlanAssociationAttributes.dot11Ssid.ucSSID, "abc", 3);
	attributes.wlanAssociationAttributes.wlanSignalQuality = 140;
	ErgoptiWlan_ReadAttributes(&attributes, sizeof(attributes), &sample);
	Require(sample.status == ERGOPTI_WLAN_CONNECTED && sample.ssid_length == 3 && memcmp(sample.ssid, "abc", 3) == 0, "a full answer");
	Require(sample.signal_percent == 100, "a signal is a percentage");
	ErgoptiWlan_ReadAttributes(&attributes, sizeof(attributes) - 1, &sample);
	Require(sample.status == ERGOPTI_WLAN_UNKNOWN && sample.ssid_length == 0, "a short answer proves nothing");
	ErgoptiWlan_ReadAttributes(NULL, sizeof(attributes), &sample);
	Require(sample.status == ERGOPTI_WLAN_UNKNOWN, "nor does none");
	attributes.wlanAssociationAttributes.dot11Ssid.uSSIDLength = ERGOPTI_WLAN_SSID_BYTES + 1;
	ErgoptiWlan_ReadAttributes(&attributes, sizeof(attributes), &sample);
	Require(sample.status == ERGOPTI_WLAN_UNKNOWN && sample.ssid_length == 0, "nor does a name too long");
	attributes.wlanAssociationAttributes.dot11Ssid.uSSIDLength = 0;
	ErgoptiWlan_ReadAttributes(&attributes, sizeof(attributes), &sample);
	Require(sample.status == ERGOPTI_WLAN_UNKNOWN, "nor does a hidden one");
}

static void TestRealService(void)
{
	ErgoptiWlan_Sample sample;
	ErgoptiWlan_SetReadForTest(NULL);
	Require(ErgoptiWlan_Begin() == ERGOPTI_WLAN_OK, "the real read starts");
	Require(CollectSettled(&sample) == ERGOPTI_WLAN_OK, "and ends, with or without a WLAN service");
	Require(sample.status <= ERGOPTI_WLAN_CONNECTED && sample.ssid_length <= ERGOPTI_WLAN_SSID_BYTES, "with a valid observation");
	/* The network's name stays out of the log. */
	printf("wlan_probe_test: the real read took %u ms (status %u)\n", (unsigned)sample.read_ms, (unsigned)sample.status);
}

/** The driver quits and reloads without joining the thread: a hung service costs nothing. */
static void LeaveAReadUnderWay(void)
{
	ErgoptiWlan_Sample sample;
	g_answer = CreateEventW(NULL, TRUE, FALSE, NULL);
	Require(g_answer != NULL, "the last gate must exist");
	ErgoptiWlan_SetReadForTest(SlowRead);
	Require(ErgoptiWlan_Begin() == ERGOPTI_WLAN_OK, "a read that never ends starts");
	Sleep(AT_ONCE_MS);
	Require(ErgoptiWlan_Collect(&sample) == ERGOPTI_WLAN_PENDING, "and is under way");
}

int main(void)
{
	TestCallerNeverWaits();
	TestUncollectedIsDropped();
	TestAttributes();
	TestRealService();
	/* Last: nothing answers this read, and the process must end all the same. */
	LeaveAReadUnderWay();
	puts("wlan_probe_test: all checks passed");
	return 0;
}
