#ifndef CIOAV_H
#define CIOAV_H

#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOKitLib.h>

// Private IOKit API (exported by IOKit.framework on Apple Silicon). Used by
// MonitorControl, m1ddc, BetterDisplay, etc. to talk DDC/CI to external displays.
typedef CFTypeRef IOAVServiceRef;

extern IOAVServiceRef _Nullable IOAVServiceCreateWithService(CFAllocatorRef _Nullable allocator,
                                                              io_service_t service) CF_RETURNS_RETAINED;
extern IOReturn IOAVServiceReadI2C(IOAVServiceRef _Nonnull service, uint32_t chipAddress, uint32_t offset,
                                   void * _Nonnull outputBuffer, uint32_t outputBufferSize);
extern IOReturn IOAVServiceWriteI2C(IOAVServiceRef _Nonnull service, uint32_t chipAddress, uint32_t dataAddress,
                                    void * _Nonnull inputBuffer, uint32_t inputBufferSize);

#endif
