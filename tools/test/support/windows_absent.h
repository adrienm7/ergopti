// tools/test/support/windows_absent.h
/*
 * Two calls of Windows 8 the mingw headers do not declare, for the C sources
 * compiled here by the cross compiler. Wine's own ws2_32 answers them.
 */
#ifndef ERGOPTI_WINDOWS_ABSENT_H
#define ERGOPTI_WINDOWS_ABSENT_H
int __stdcall GetAddrInfoExCancel(void *cancellation);
int __stdcall GetAddrInfoExOverlappedResult(void *overlapped);
#endif
