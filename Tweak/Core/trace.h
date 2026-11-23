#pragma once
#import <Foundation/Foundation.h>

FOUNDATION_EXTERN void RFTrace(const char *format, ...) __attribute__((format(printf, 1, 2)));

#define RFTraceOnce(text) do { static BOOL traced; if (!traced) { traced = YES; RFTrace("%s", text); } } while (0)
