#import "trace.h"
#import <fcntl.h>
#import <stdarg.h>
#import <stdio.h>
#import <unistd.h>

void RFTrace(const char *format, ...) {
    char buffer[256];
    va_list arguments;
    va_start(arguments, format);
    int length = vsnprintf(buffer, sizeof(buffer) - 1, format, arguments);
    va_end(arguments);
    if (length <= 0) return;
    if (length > (int)sizeof(buffer) - 2) length = (int)sizeof(buffer) - 2;
    buffer[length++] = '\n';
    int descriptor = open("/var/mobile/rf-trace.txt", O_WRONLY | O_CREAT | O_APPEND, 0666);
    if (descriptor < 0) return;
    (void)write(descriptor, buffer, (size_t)length);
    fsync(descriptor);
    close(descriptor);
}
