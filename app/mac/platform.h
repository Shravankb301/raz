#import <AppKit/AppKit.h>
#import <stdbool.h>

#define SLICE(x) const char *x, size_t x##Len
#define STR(x) ([[NSString alloc] initWithBytes:x length:x##Len encoding:NSUTF8StringEncoding] ?: @"")
extern bool preview, readOnly;
NSColor *rgb(unsigned c);
unsigned mk_accent(uint32_t tone);
void saveView(NSView *view, NSString *name);
extern NSWindow *settings;
extern NSImage *statusRaven;
extern void mk_event(uint64_t, uint32_t, uint32_t);
void sendEventToBlood(uint32_t action, uint32_t value);
void stopAudio(void);
void mk_unregister(void);
void restoreKeyboard(void);
void createSettings(void);
void snapshot(NSString *name);
NSView *islandView(NSString *icon, NSString *title, NSString *note, NSString *badge,
                   uint32_t tone, BOOL expanded, CGFloat top, CGFloat gap);
void playIsland(NSView *island);
NSString *relayInputUID(uint32_t device);
NSString *watchedInputUID(uint32_t device);
uint32_t mk_scan(void);
uint32_t mk_at(uint32_t index);
uint64_t mk_epoch(uint32_t device);
bool mk_complete(void);
bool setMeetingMute(uint32_t device, NSString *identity, bool muted);
double relayPower(void);
NSView *relayActions(BOOL live);
NSString *relayTranscript(void);
void resetTranscriptEditor(void);
void editTranscript(NSString *text);
int32_t mk_read(uint32_t device);
bool hasVirtualInput(void);
uint64_t mk_key_time(void);
void mk_vm_stop(bool keep);
double virtualPower(void);
void virtualTranscript(NSString *text);
uint8_t runVirtualFixture(void);
bool virtualTestKey(bool down);
NSString *visibleNotchTitle(void);
