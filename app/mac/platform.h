#import <AppKit/AppKit.h>
#import <stdbool.h>

#define SLICE(x) const char *x, size_t x##Len
#define STR(x) ([[NSString alloc] initWithBytes:x length:x##Len encoding:NSUTF8StringEncoding] ?: @"")
extern bool preview, readOnly;
NSColor *rgb(unsigned c);
unsigned mk_accent(uint32_t tone);
void mk_ribbon(uint32_t tone, uint32_t line, double *out, size_t count);
void saveView(NSView *view, NSString *name);
extern NSWindow *settings;
extern void mk_event(uint64_t, uint32_t, uint32_t);
void sendEventToBlood(uint32_t action, uint32_t value);
void stopAudio(void);
void mk_unregister(void);
void restoreKeyboard(void);
void createSettings(void);
void snapshot(NSString *name);
void drawGlyph(uint32_t style, uint32_t tone, uint32_t ms, bool reduced, NSPoint center, NSColor *ink);
NSView *islandView(NSString *icon, NSString *title, NSString *note, uint32_t tone,
                   uint32_t style, CGFloat top, CGFloat gap);
