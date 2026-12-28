#import <AppKit/AppKit.h>
#import <stdbool.h>

#define SLICE(x) const char *x, size_t x##Len
#define STR(x) ([[NSString alloc] initWithBytes:x length:x##Len encoding:NSUTF8StringEncoding] ?: @"")
extern bool preview, readOnly;
extern NSString *deviceName;
extern NSWindow *settings;
extern void mk_event(uint64_t, uint32_t, uint32_t);
void sendEventToBlood(uint32_t action, uint32_t value);
void stopAudio(void);
void mk_unregister(void);
void restoreKeyboard(void);
void createSettings(void);
void snapshot(NSString *name);
