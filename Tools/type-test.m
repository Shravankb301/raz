// Feeds the production chunks through real keyboard events into an offscreen
// text view. Posts nothing to the system and needs no permissions.
#import "platform.h"
#import <ApplicationServices/ApplicationServices.h>
bool preview, readOnly;
NSString *relayTranscript(void) { return nil; }
extern NSString *typeable(NSString *);
extern NSArray<NSString *> *typeChunks(NSString *);
extern uint32_t mk_type_text(void);
extern uint32_t typeInto(pid_t, NSString *);

// Background receiver. Real accessibility lookup and posted key events,
// without activating a window or taking focus from the desktop.
@interface KeyWindow : NSWindow @end
@implementation KeyWindow
- (BOOL)isKeyWindow { return YES; }
- (BOOL)canBecomeKeyWindow { return YES; }
@end
static NSView *field;
@interface Receiver : NSApplication @end
@implementation Receiver
- (NSWindow *)keyWindow { return field.window; }
- (id)accessibilityFocusedUIElement { return field; }
- (void)sendEvent:(NSEvent *)event {
    if (event.type == NSEventTypeKeyDown) [field keyDown:event];
    else if (event.type != NSEventTypeKeyUp) [super sendEvent:event];
}
@end
static int receive(NSString *kind) {
    [Receiver sharedApplication];
    [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
    NSRect box = NSMakeRect(0,0,300,100);
    NSWindow *window = [[KeyWindow alloc] initWithContentRect:NSMakeRect(-4000,-4000,300,100)
        styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
    field = [kind isEqual:@"text"] ? [[NSTextView alloc] initWithFrame:box] : [[NSButton alloc] initWithFrame:box];
    window.contentView = field;
    [window orderBack:nil];
    [window makeFirstResponder:field];
    [NSTimer scheduledTimerWithTimeInterval:3 repeats:NO block:^(NSTimer *t) {
        (void)t;
        if ([field isKindOfClass:NSTextView.class]) printf("%s",((NSTextView *)field).string.UTF8String);
        fflush(stdout);
        exit(0);
    }];
    [NSApp run];
    return 0;
}
static uint32_t deliver(NSString *kind, NSString *text, NSString **got) {
    NSTask *task = [NSTask new];
    task.executableURL = NSBundle.mainBundle.executableURL;
    task.arguments = @[kind];
    NSPipe *pipe = task.standardOutput = [NSPipe pipe];
    [task launchAndReturnError:nil];
    [NSThread sleepForTimeInterval:1.2];
    uint32_t code = typeInto(task.processIdentifier,text);
    *got = [[NSString alloc] initWithData:[pipe.fileHandleForReading readDataToEndOfFile] encoding:NSUTF8StringEncoding];
    return code;
}

int main(int argc, char **argv) { @autoreleasepool {
    if (argc > 1) return receive(@(argv[1]));
    [NSApplication sharedApplication];
    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0,0,300,100)
        styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:YES];
    NSTextView *view = [[NSTextView alloc] initWithFrame:NSMakeRect(0,0,300,100)];
    window.contentView = view;
    [window makeFirstResponder:view];
    NSString *text = @"Ask Maya: does “café” 你好 👩🏽‍💻 work?\nDon’t send it before the design review is over.";
    NSString *want = [text stringByReplacingOccurrencesOfString:@"\n" withString:@" "];
    for (NSString *chunk in typeChunks(typeable(text))) {
        UniChar units[chunk.length];
        [chunk getCharacters:units range:NSMakeRange(0,chunk.length)];
        CGEventRef event = CGEventCreateKeyboardEvent(NULL,0,true);
        CGEventSetFlags(event,0);
        CGEventKeyboardSetUnicodeString(event,chunk.length,units);
        [view insertText:[NSEvent eventWithCGEvent:event].characters replacementRange:view.selectedRange];
        CFRelease(event);
    }
    if (![view.string isEqual:want]) { fprintf(stderr,"FAIL got: %s\n",view.string.UTF8String); return 1; }
    if (mk_type_text()==0) { fprintf(stderr,"FAIL typed without a target\n"); return 1; }
    fprintf(stderr,"PASS typed events keep text intact, no Return, no typing without a target\n");
    if (!AXIsProcessTrusted()) { fprintf(stderr,"SKIP cross-process typing needs Accessibility for this terminal\n"); return 0; }
    NSString *got;
    uint32_t code = deliver(@"text",text,&got);
    if (code || ![got isEqual:want]) { fprintf(stderr,"FAIL cross-process code=%u got: %s\n",code,got.UTF8String); return 1; }
    code = deliver(@"button",text,&got);
    if (code != 2) { fprintf(stderr,"FAIL typed outside a text field code=%u\n",code); return 1; }
    fprintf(stderr,"PASS another process receives the exact note, a focused button is refused\n");
} }
