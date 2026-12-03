#import "trace.h"
#import <fcntl.h>
#import <stdarg.h>
#import <stdio.h>
#import <sys/time.h>
#import <time.h>
#import <unistd.h>
void RFTrace(const char *format, ...) {
    char buffer[320];
    struct timeval now;
    gettimeofday(&now, NULL);
    time_t seconds = now.tv_sec;
    struct tm local;
    localtime_r(&seconds, &local);
    int prefix = snprintf(buffer, sizeof(buffer), "%02d:%02d:%02d.%03d ", local.tm_hour, local.tm_min, local.tm_sec, (int)(now.tv_usec / 1000));
    if (prefix <= 0) return;
    va_list arguments;
    va_start(arguments, format);
    int length = vsnprintf(buffer + prefix, sizeof(buffer) - (size_t)prefix - 1, format, arguments);
    va_end(arguments);
    if (length <= 0) return;
    if (length > (int)sizeof(buffer) - prefix - 2) length = (int)sizeof(buffer) - prefix - 2;
    length += prefix;
    buffer[length++] = '\n';
    int descriptor = open("/var/mobile/rf-trace.txt", O_WRONLY | O_CREAT | O_APPEND, 0666);
    if (descriptor < 0) return;
    (void)write(descriptor, buffer, (size_t)length);
    close(descriptor);
}
