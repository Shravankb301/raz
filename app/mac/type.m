#import "platform.h"
#import <ApplicationServices/ApplicationServices.h>
#import <Carbon/Carbon.h>

// Opt-in. Types a finished note into the text field that was in use when the
// hold began. Unverified targets are refused: loose characters would trigger
// single-key shortcuts in apps such as mail clients.
enum { TYPED, NO_ACCESS, NO_FIELD, APP_CHANGED, SECURE, FAILED };

static pid_t target;
uint32_t mockTypeResult;
unsigned mockTyped, mockTargets;

bool mk_type_access(bool prompt) {
    if (preview) return true;
    if (readOnly) return false;
    if (!prompt) return AXIsProcessTrusted();
    return AXIsProcessTrustedWithOptions((__bridge CFDictionaryRef)
        @{(__bridge NSString *)kAXTrustedCheckOptionPrompt: @YES});
}

static id attribute(AXUIElementRef element, CFStringRef name) {
    CFTypeRef value = NULL;
    if (AXUIElementCopyAttributeValue(element, name, &value) != kAXErrorSuccess) return nil;
    return CFBridgingRelease(value);
}

static id focusedElement(pid_t pid) {
    AXUIElementRef app = AXUIElementCreateApplication(pid);
    // A hung target must not freeze the mute key.
    AXUIElementSetMessagingTimeout(app, 0.25);
    id element = attribute(app, kAXFocusedUIElementAttribute);
    CFRelease(app);
    if (!element || CFGetTypeID((__bridge CFTypeRef)element) != AXUIElementGetTypeID()) return nil;
    AXUIElementSetMessagingTimeout((__bridge AXUIElementRef)element, 0.25);
    return element;
}

void mk_type_target(void) {
    if (preview) { mockTargets++; return; }
    target = 0;
    if (readOnly || !AXIsProcessTrusted()) return;
    target = NSWorkspace.sharedWorkspace.frontmostApplication.processIdentifier;
    pid_t pid = target;
    // Electron builds its accessibility tree on request. Ask now, off the main
    // thread, so the field is readable by the time the note is ready.
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        AXUIElementRef app = AXUIElementCreateApplication(pid);
        AXUIElementSetMessagingTimeout(app, 0.25);
        AXUIElementSetAttributeValue(app, CFSTR("AXManualAccessibility"), kCFBooleanTrue);
        (void)attribute(app, kAXRoleAttribute);
        CFRelease(app);
        (void)focusedElement(pid);
    });
}

// One line, no control characters. Return and Tab could send or move focus.
NSString *typeable(NSString *text) {
    NSMutableCharacterSet *breaks = [NSMutableCharacterSet controlCharacterSet];
    [breaks formUnionWithCharacterSet:NSCharacterSet.newlineCharacterSet];
    // The control set includes format characters such as the emoji joiner.
    [breaks removeCharactersInString:@"\u200c\u200d"];
    NSMutableArray *parts = [NSMutableArray new];
    for (NSString *part in [text componentsSeparatedByCharactersInSet:breaks])
        if (part.length) [parts addObject:part];
    return [parts componentsJoinedByString:@" "];
}

// Keyboard events carry short strings. Never split a composed character.
NSArray<NSString *> *typeChunks(NSString *text) {
    NSMutableArray *chunks = [NSMutableArray new];
    __block NSMutableString *chunk = [NSMutableString new];
    [text enumerateSubstringsInRange:NSMakeRange(0,text.length) options:NSStringEnumerationByComposedCharacterSequences
        usingBlock:^(NSString *part, NSRange a, NSRange b, BOOL *stop) {
        (void)a; (void)b; (void)stop;
        if (chunk.length && chunk.length + part.length > 16) {
            [chunks addObject:chunk];
            chunk = [NSMutableString new];
        }
        [chunk appendString:part];
    }];
    if (chunk.length) [chunks addObject:chunk];
    return chunks;
}

uint32_t typeInto(pid_t front, NSString *text) {
    if (IsSecureEventInputEnabled()) return SECURE;
    id field = focusedElement(front);
    if (!field) return NO_FIELD;
    AXUIElementRef element = (__bridge AXUIElementRef)field;
    if ([attribute(element, kAXSubroleAttribute) isEqual:(__bridge id)kAXSecureTextFieldSubrole]) return SECURE;
    NSSet *roles = [NSSet setWithObjects:(__bridge id)kAXTextFieldRole, (__bridge id)kAXTextAreaRole,
        (__bridge id)kAXComboBoxRole, nil];
    id role = attribute(element, kAXRoleAttribute);
    if (!role || ![roles containsObject:role]) return NO_FIELD;
    NSArray *chunks = typeChunks(typeable(text ?: @""));
    if (!chunks.count) return FAILED;
    CGEventSourceRef source = CGEventSourceCreate(kCGEventSourceStatePrivate);
    if (!source) return FAILED;
    uint32_t result = TYPED;
    for (NSString *chunk in chunks) {
        UniChar units[chunk.length];
        [chunk getCharacters:units range:NSMakeRange(0,chunk.length)];
        CGEventRef down = CGEventCreateKeyboardEvent(source, 0, true);
        CGEventRef up = CGEventCreateKeyboardEvent(source, 0, false);
        if (down && up) {
            // Clear modifiers so a held Command cannot turn words into shortcuts.
            CGEventSetFlags(down, 0);
            CGEventSetFlags(up, 0);
            CGEventKeyboardSetUnicodeString(down, chunk.length, units);
            CGEventKeyboardSetUnicodeString(up, chunk.length, units);
            // Address the checked process. A focus change cannot redirect words.
            CGEventPostToPid(front, down);
            CGEventPostToPid(front, up);
        } else result = FAILED;
        if (down) CFRelease(down);
        if (up) CFRelease(up);
        if (result) break;
    }
    CFRelease(source);
    return result;
}

uint32_t mk_type_text(void) {
    if (readOnly) return FAILED;
    if (preview) { if (!mockTypeResult) mockTyped++; return mockTypeResult; }
    pid_t expected = target;
    target = 0; // one note, one attempt
    if (!AXIsProcessTrusted()) return NO_ACCESS;
    pid_t front = NSWorkspace.sharedWorkspace.frontmostApplication.processIdentifier;
    if (!expected || front != expected) return APP_CHANGED;
    if (front == getpid()) return NO_FIELD;
    return typeInto(front, relayTranscript());
}
