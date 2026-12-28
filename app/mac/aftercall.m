#import "platform.h"
#import <CoreAudio/CoreAudio.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

// Read process metadata only. The app never creates a tap or opens a stream.
extern bool mk_belongs(SLICE(bundle), SLICE(root));
#define PROPERTY(key) {key, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain}
static const AudioObjectPropertyAddress list = PROPERTY(kAudioHardwarePropertyProcessObjectList);
static const AudioObjectPropertyAddress restart = PROPERTY(kAudioHardwarePropertyServiceRestarted);
static const AudioObjectPropertyAddress bundle = PROPERTY(kAudioProcessPropertyBundleID);
static const AudioObjectPropertyAddress running = PROPERTY(kAudioProcessPropertyIsRunningInput);
static NSMutableSet<NSNumber *> *observed;
static NSTimer *deadline;
static bool queued, resetPending;

uint32_t mockActivity;

enum { maxPrograms = 32 };
static NSMutableArray<NSString *> *roots, *aliases;
static bool selected[maxPrograms];
static AudioObjectID recorders[maxPrograms];
static NSMutableDictionary *previewChoices;
static NSArray *previewExtras;
static NSString *const extrasKey = @"AftercallExtraApps";

static NSString *choiceKey(NSString *bundleID) {
    return [@"AftercallWatch." stringByAppendingString:bundleID];
}

bool mk_slot(uint32_t slot, SLICE(identifier), SLICE(alternate), bool initial, bool custom) {
    if (!slot) {
        roots = [NSMutableArray array];
        aliases = [NSMutableArray array];
        memset(selected, 0, sizeof(selected));
    }
    if (slot >= maxPrograms || slot != roots.count) return false;
    NSString *root = STR(identifier);
    [roots addObject:root];
    [aliases addObject:STR(alternate)];
    NSString *key = choiceKey(root);
    NSNumber *pref = preview ? previewChoices[key] : [NSUserDefaults.standardUserDefaults objectForKey:key];
    selected[slot] = custom || (pref ? pref.boolValue : initial);
    return selected[slot];
}

static NSArray *extras(void) {
    if (preview) return previewExtras ?: @[];
    return [NSUserDefaults.standardUserDefaults arrayForKey:extrasKey] ?: @[];
}

uint64_t mk_extra(uint32_t index, uint32_t field, char *buffer, size_t capacity) {
    NSArray *list = extras();
    if (index >= list.count || field > 2 || ![list[index] isKindOfClass:NSDictionary.class]) return 0;
    NSString *value = list[index][@[@"id", @"name", @"group"][field]];
    if (![value isKindOfClass:NSString.class] || ![value getCString:buffer maxLength:capacity encoding:NSUTF8StringEncoding]) return 0;
    return strlen(buffer);
}

static void saveExtras(NSArray *list) {
    if (preview) previewExtras = list;
    else if (!readOnly) [NSUserDefaults.standardUserDefaults setObject:list forKey:extrasKey];
}

void mk_change(uint32_t slot, bool enabled, bool custom) {
    if (readOnly || slot >= roots.count) return;
    NSString *root = roots[slot];
    if (custom) {
        NSMutableArray *list = [extras() mutableCopy];
        for (NSDictionary *entry in [list copy]) {
            if ([entry[@"id"] isEqual:root]) [list removeObject:entry];
        }
        saveExtras(list);
    } else if (preview) {
        if (!previewChoices) previewChoices = [NSMutableDictionary dictionary];
        previewChoices[choiceKey(root)] = @(enabled);
    } else {
        [NSUserDefaults.standardUserDefaults setBool:enabled forKey:choiceKey(root)];
    }
}

static bool matches(NSString *identifier, NSString *root) {
    const char *s = identifier.UTF8String, *r = root.UTF8String;
    return s && r && mk_belongs(s, strlen(s), r, strlen(r));
}

static void appendApp(NSString *root, NSString *name, bool call) {
    NSDictionary *entry = @{@"id":root, @"name":name, @"group":call ? @"call" : @"voice"};
    saveExtras([extras() arrayByAddingObject:entry]);
    sendEventToBlood(52,0);
}

void simulateCustomApp(void) {
    if (!preview || readOnly) abort();
    appendApp(@"local.raz.fixture", @"Test Notes", false);
}

void mk_choose(bool call) {
    if (preview || readOnly || !settings || roots.count >= maxPrograms) return;
    NSOpenPanel *picker = [NSOpenPanel openPanel];
    picker.directoryURL = [NSURL fileURLWithPath:@"/Applications" isDirectory:YES];
    picker.allowedContentTypes = @[UTTypeApplicationBundle];
    picker.prompt = @"Add";
    picker.message = call ? @"Choose a call app" : @"Choose a voice app";
    [picker beginSheetModalForWindow:settings completionHandler:^(NSModalResponse result) {
        if (result != NSModalResponseOK) return;
        NSString *root = [NSBundle bundleWithURL:picker.URL].bundleIdentifier;
        NSString *name = picker.URL.lastPathComponent.stringByDeletingPathExtension;
        NSString *problem = nil;
        if (!root.length || !name.length || [root lengthOfBytesUsingEncoding:NSUTF8StringEncoding] >= 512 ||
            [name lengthOfBytesUsingEncoding:NSUTF8StringEncoding] >= 512 ||
            [name rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location != NSNotFound)
            problem = @"Choose a Mac app with a valid name and bundle identifier.";
        for (NSString *known in [roots arrayByAddingObjectsFromArray:aliases]) {
            if (!known.length) continue;
            if (matches(root, known) || matches(known, root))
                problem = @"This app or its helper is already listed. Check Call apps and Voice apps.";
        }
        if (problem) {
            NSAlert *alert = [NSAlert new];
            alert.messageText = @"Couldn’t add app";
            alert.informativeText = problem;
            [alert beginSheetModalForWindow:settings completionHandler:nil];
            return;
        }
        appendApp(root, name, call);
    }];
}

uint32_t mk_recorder(uint32_t slot) {
    return slot < maxPrograms ? recorders[slot] : 0;
}

void mk_review(void) {
    if (preview || readOnly) return;
    [settings makeKeyAndOrderFront:nil];
    [NSApp activateIgnoringOtherApps:YES];
}
static AudioObjectPropertyListenerBlock const notify = ^(UInt32 count, const AudioObjectPropertyAddress *addresses) {
    if (!observed) return;
    for (UInt32 i = 0; i < count; ++i)
        if (addresses[i].mSelector == restart.mSelector) resetPending = true;
    if (queued) return;
    queued = true;
    dispatch_async(dispatch_get_main_queue(), ^{
        queued = false;
        bool reset = resetPending;
        resetPending = false;
        if (observed) sendEventToBlood(reset ? 46 : 41, 0);
    });
};

static void removeListener(AudioObjectID object, const AudioObjectPropertyAddress *address) {
    AudioObjectRemovePropertyListenerBlock(object, address, dispatch_get_main_queue(), notify);
}
static bool subscribeActivity(AudioObjectID object, const AudioObjectPropertyAddress *address) {
    return AudioObjectAddPropertyListenerBlock(object, address, dispatch_get_main_queue(), notify) == noErr;
}
static void stopWatching(void) {
    if (!observed) return;
    for (NSNumber *proc in observed) removeListener(proc.unsignedIntValue, &running);
    removeListener(kAudioObjectSystemObject, &list);
    removeListener(kAudioObjectSystemObject, &restart);
    observed = nil;
}

// Listener identity, subscription and readback all happen on the main queue.
// Re-evaluate bundle IDs on each snapshot in case a process object was recycled.
bool mk_activity(bool enabled) {
    AudioObjectID previous[maxPrograms];
    memcpy(previous, recorders, sizeof(previous));
    memset(recorders, 0, sizeof(recorders));
    if (preview) {
        if (!enabled || readOnly) return false;
        for (unsigned i=0; i<roots.count; ++i)
            if (selected[i] && (mockActivity & (1u << i))) recorders[i] = i+1;
        return true;
    }
    if (!enabled || readOnly) {
        stopWatching();
        return false;
    }
    if (!observed) {
        observed = [NSMutableSet set];
        if (!subscribeActivity(kAudioObjectSystemObject, &list) || !subscribeActivity(kAudioObjectSystemObject, &restart)) {
            stopWatching();
            return false;
        }
    }
    UInt32 bytes = 0;
    if (AudioObjectGetPropertyDataSize(kAudioObjectSystemObject, &list, 0, NULL, &bytes) ||
        bytes > sizeof(AudioObjectID)*4096 || bytes % sizeof(AudioObjectID)) return false;
    NSMutableData *data = [NSMutableData dataWithLength:bytes];
    AudioObjectID *ids = data.mutableBytes;
    if (bytes && (AudioObjectGetPropertyData(kAudioObjectSystemObject, &list, 0, NULL, &bytes, ids) ||
                  bytes != data.length)) return false;
    NSMutableSet *current = [NSMutableSet set];
    bool complete = true;
    for (unsigned i=0; i<bytes/sizeof(AudioObjectID); i++) {
        CFStringRef raw = NULL;
        UInt32 size = sizeof(raw);
        if (AudioObjectGetPropertyData(ids[i], &bundle, 0, NULL, &size, &raw)) {
            complete = false;
            continue;
        }
        NSString *identifier = CFBridgingRelease(raw);
        NSUInteger slot = 0;
        for (; slot < roots.count; slot++) {
            if (!selected[slot]) continue;
            if (matches(identifier, roots[slot]) ||
                (aliases[slot].length && matches(identifier, aliases[slot]))) break;
        }
        if (slot == roots.count) {
            if ([observed containsObject:@(ids[i])]) complete = false;
            continue;
        }
        NSNumber *proc = @(ids[i]);
        [current addObject:proc];
        if (![observed containsObject:proc]) {
            if (!subscribeActivity(ids[i], &running)) { complete = false; continue; }
            [observed addObject:proc];
        }
        UInt32 active = 0;
        size = sizeof(active);
        if (AudioObjectGetPropertyData(ids[i], &running, 0, NULL, &size, &active) ||
            size != sizeof(active) || active > 1) complete = false;
        else if (active) {
            // Preserve the same active object across list reorderings.
            if (!recorders[slot] || ids[i] == previous[slot]) recorders[slot] = ids[i];
        }
    }
    for (NSNumber *proc in observed.allObjects) {
        if (![current containsObject:proc]) {
            removeListener(proc.unsignedIntValue, &running);
            [observed removeObject:proc];
        }
    }
    return complete;
}

void mk_wait_after(uint32_t ms) {
    [deadline invalidate];
    deadline = nil;
    if (!ms || preview || readOnly) return;
    deadline = [NSTimer timerWithTimeInterval:ms/1000. repeats:NO block:^(NSTimer *tick) {
        if (tick != deadline) return;
        deadline = nil;
        sendEventToBlood(48, 0);
    }];
    [NSRunLoop.mainRunLoop addTimer:deadline forMode:NSRunLoopCommonModes];
}

// Bring forward a running instance only. Never launch a new recorder.
bool mk_show_app(SLICE(identifier)) {
    if (preview || readOnly) return false;
    for (NSRunningApplication *app in [NSRunningApplication runningApplicationsWithBundleIdentifier:STR(identifier)]) {
        if (!app.terminated && [app activateWithOptions:0]) return true;
    }
    return false;
}
