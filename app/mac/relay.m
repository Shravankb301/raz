#import "platform.h"
#import <os/log.h>
#import <AVFoundation/AVFoundation.h>
#import <Speech/Speech.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

// Opt-in setup diagnostics contain only stage, access and key counters.
static BOOL diagnostics(void) {
    static BOOL enabled;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        enabled = [NSProcessInfo.processInfo.arguments containsObject:@"--relay-diagnostics"];
    });
    return enabled;
}
void mk_relay_trace(uint32_t action, uint32_t value, uint32_t access, uint64_t signals, SLICE(state)) {
    if (!diagnostics()) return;
    os_log(OS_LOG_DEFAULT, "Relay event=%{public}u value=%{public}u access=%{public}u signals=%{public}llu stage=%{public}@",
           action,value,access,(unsigned long long)signals,STR(state));
}

// Only explicit Relay setup or the Allow button can prompt.
static BOOL requesting;
static uint32_t mockAccess = 1;
static SFSpeechRecognizer *localRecognizer(void) {
    SFSpeechRecognizer *recognizer = [SFSpeechRecognizer new];
    return recognizer.supportsOnDeviceRecognition ? recognizer : nil;
}

static void accessChanged(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        requesting = NO;
        sendEventToBlood(81,0);
    });
}

static void askSpeech(void) {
    if (SFSpeechRecognizer.authorizationStatus != SFSpeechRecognizerAuthorizationStatusNotDetermined) {
        accessChanged();
        return;
    }
    [SFSpeechRecognizer requestAuthorization:^(SFSpeechRecognizerAuthorizationStatus status) {
        (void)status;
        accessChanged();
    }];
}

uint32_t mk_relay_access(bool prompt) {
    if (readOnly) return 0;
    if (preview) return mockAccess;
    if (requesting) return 4;
    AVAuthorizationStatus mic = [AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeAudio];
    SFSpeechRecognizerAuthorizationStatus speech = SFSpeechRecognizer.authorizationStatus;
    if (diagnostics()) os_log(OS_LOG_DEFAULT, "Relay authorization mic=%{public}ld speech=%{public}ld",(long)mic,(long)speech);
    if (mic == AVAuthorizationStatusDenied || mic == AVAuthorizationStatusRestricted ||
        speech == SFSpeechRecognizerAuthorizationStatusDenied || speech == SFSpeechRecognizerAuthorizationStatusRestricted) return 2;
    if (mic == AVAuthorizationStatusAuthorized && speech == SFSpeechRecognizerAuthorizationStatusAuthorized)
        return localRecognizer() ? 1 : 3;
    if (!prompt) return 0;
    requesting = YES;
    if (mic == AVAuthorizationStatusAuthorized) askSpeech();
    else [AVCaptureDevice requestAccessForMediaType:AVMediaTypeAudio completionHandler:^(BOOL granted) {
        if (granted) dispatch_async(dispatch_get_main_queue(), ^{ askSpeech(); });
        else accessChanged();
    }];
    return 4;
}

static NSTimer *relayTimer;
void mk_relay_wait(uint32_t action, uint32_t ms) {
    [relayTimer invalidate];
    relayTimer = nil;
    if (readOnly || preview || !ms) return;
    relayTimer = [NSTimer timerWithTimeInterval:ms/1000. repeats:NO block:^(NSTimer *tick) {
        if (tick != relayTimer) return;
        relayTimer = nil;
        sendEventToBlood(action,0);
    }];
    [NSRunLoop.mainRunLoop addTimer:relayTimer forMode:NSRunLoopCommonModes];
}

// One session per hold. Session identity on the main queue fences all callbacks.
// The capture queue serializes device setup, sample delivery, endAudio and teardown.
@interface RelaySession : NSObject <AVCaptureAudioDataOutputSampleBufferDelegate>
@property (atomic) BOOL closed;
@property (atomic) float power;
@property (nonatomic) BOOL finishing, received;
@property (nonatomic, strong) AVCaptureSession *capture;
@property (nonatomic, strong) SFSpeechRecognizer *recognizer;
@property (nonatomic, strong) SFSpeechAudioBufferRecognitionRequest *request;
@property (nonatomic, strong) SFSpeechRecognitionTask *task;
@end

static RelaySession *current;
static NSString *transcript;
static dispatch_queue_t captureQueue(void) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ queue = dispatch_queue_create("local.raz.relay",DISPATCH_QUEUE_SERIAL); });
    return queue;
}

@implementation RelaySession
- (void)failed {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (current == self) sendEventToBlood(87,0);
    });
}
- (void)interrupted:(NSNotification *)note {
    if (!self.closed) [self failed];
}
- (void)captureOutput:(AVCaptureOutput *)output didOutputSampleBuffer:(CMSampleBufferRef)sample
       fromConnection:(AVCaptureConnection *)connection {
    if (self.closed) return;
    AVCaptureAudioChannel *channel = connection.audioChannels.firstObject;
    self.power = channel ? channel.averagePowerLevel : -100;
    if (!_received) {
        _received = YES;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (current == self && !self.closed) sendEventToBlood(85,0);
        });
    }
    [_request appendAudioSampleBuffer:sample];
}
- (void)start:(NSString *)uid {
    if (self.closed) return;
    AVCaptureDevice *device = [AVCaptureDevice deviceWithUniqueID:uid];
    if (!device || ![device hasMediaType:AVMediaTypeAudio] || ![device.uniqueID isEqual:uid]) {
        [self failed]; return;
    }
    AVCaptureDeviceInput *input = [AVCaptureDeviceInput deviceInputWithDevice:device error:nil];
    AVCaptureAudioDataOutput *output = [AVCaptureAudioDataOutput new];
    output.audioSettings = nil; // device-native samples
    _capture = [AVCaptureSession new];
    if (!input || ![_capture canAddInput:input]) { [self failed]; return; }
    [_capture addInput:input];
    if (![_capture canAddOutput:output]) { [self failed]; return; }
    [_capture addOutput:output];
    [output setSampleBufferDelegate:self queue:captureQueue()];
    NSNotificationCenter *nc = NSNotificationCenter.defaultCenter;
    for (NSString *name in @[AVCaptureSessionRuntimeErrorNotification, AVCaptureSessionWasInterruptedNotification])
        [nc addObserver:self selector:@selector(interrupted:) name:name object:_capture];
    [nc addObserver:self selector:@selector(interrupted:) name:AVCaptureDeviceWasDisconnectedNotification object:device];

    _recognizer = localRecognizer();
    if (!_recognizer || self.closed) { [self failed]; return; }
    _request = [SFSpeechAudioBufferRecognitionRequest new];
    _request.requiresOnDeviceRecognition = YES;
    _request.shouldReportPartialResults = NO;
    _request.taskHint = SFSpeechRecognitionTaskHintDictation;
    __weak RelaySession *weakSession = self;
    _task = [_recognizer recognitionTaskWithRequest:_request resultHandler:^(SFSpeechRecognitionResult *result, NSError *error) {
        if (!result.isFinal && !error) return;
        dispatch_async(dispatch_get_main_queue(), ^{
            RelaySession *session = weakSession;
            if (!session || current != session) return;
            NSString *text = [result.bestTranscription.formattedString
                stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
            if (diagnostics() && error) os_log(OS_LOG_DEFAULT, "Relay recognition error=%{public}ld",(long)error.code);
            if (error || !result.isFinal || !session.finishing || !text.length) {
                sendEventToBlood(87, session.finishing && !text.length);
                return;
            }
            current = nil;
            resetTranscriptEditor();
            transcript = text;
            sendEventToBlood(86,0);
        });
    }];
    if (!_task) { [self failed]; return; }
    if (self.closed) return;
    [_capture startRunning];
    if (!_capture.running && !self.closed) [self failed];
}
- (void)stop:(BOOL)finish {
    [NSNotificationCenter.defaultCenter removeObserver:self];
    @try {
        if (_capture.running) [_capture stopRunning];
    } @catch (NSException *exception) {
        [self failed];
    }
    _capture = nil;
    if (finish) [_request endAudio];
    else [_task cancel];
}
@end

static unsigned mockStarts;
static bool mockCapturing, mockFinishing;
void mk_relay_start(uint32_t device) {
    if (readOnly) return;
    if (preview) { mockStarts++; mockCapturing = true; return; }
    NSString *uid = relayInputUID(device);
    RelaySession *session = [RelaySession new];
    current = session;
    if (!uid || [AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeAudio] != AVAuthorizationStatusAuthorized ||
        SFSpeechRecognizer.authorizationStatus != SFSpeechRecognizerAuthorizationStatusAuthorized) {
        [session failed]; return;
    }
    dispatch_async(captureQueue(), ^{
        // A device can disappear during AVFoundation configuration. Return
        // through the same cancellation path so Blood can restore the loan.
        @try { [session start:uid]; }
        @catch (NSException *exception) { [session failed]; }
    });
}
void mk_relay_stop(bool finish) {
    if (preview) { mockCapturing = false; mockFinishing = finish; return; }
    RelaySession *session = current;
    if (!session) return;
    session.closed = YES;
    session.finishing = finish;
    if (!finish) current = nil;
    dispatch_async(captureQueue(), ^{ [session stop:finish]; });
}

double relayPower(void) {
    if (preview) return -21;
    return current && !current.closed ? current.power : virtualPower();
}

void virtualTranscript(NSString *text) {
    if (readOnly || preview) return;
    if (text.length) {
        resetTranscriptEditor();
        transcript = [text copy];
    }
    sendEventToBlood(202,text.length > 0);
}

NSString *relayTranscript(void) { return transcript; }

void editTranscript(NSString *text) {
    if (!readOnly && transcript) transcript = [text copy];
}

static unsigned mockCopies;
static NSSavePanel *pendingSave;
bool mk_relay_route(uint32_t action) {
    if (readOnly || !transcript) return false;
    if (action == 92) {
        resetTranscriptEditor();
        transcript = nil;
        [pendingSave cancel:nil];
        return true;
    }
    if (!transcript.length) return false;
    if (preview) {
        if (action == 89) mockCopies++;
        return action == 89 || action == 91;
    }
    if (action == 89) {
        NSPasteboard *board = NSPasteboard.generalPasteboard;
        [board clearContents];
        return [board setString:transcript forType:NSPasteboardTypeString];
    }
    if (action != 91 || pendingSave) return false;
    NSString *text = transcript;
    pendingSave = NSSavePanel.savePanel;
    pendingSave.allowedContentTypes = @[UTTypePlainText];
    pendingSave.nameFieldStringValue = @"Relay.txt";
    [NSApp activateIgnoringOtherApps:YES];
    [pendingSave beginWithCompletionHandler:^(NSModalResponse response) {
        NSURL *url = pendingSave.URL;
        pendingSave = nil;
        if (response != NSModalResponseOK || text != transcript) return;
        BOOL ok = [text writeToURL:url atomically:YES encoding:NSUTF8StringEncoding error:nil];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (text == transcript) sendEventToBlood(94,ok);
        });
    }];
    return true;
}

// The preview entry point never requests access, registers a key, starts
// AVFoundation, writes a file or reads the general pasteboard.
static void armMockRelay(void) {
    sendEventToBlood(4,1);
    [NSThread sleepForTimeInterval:.84];
    sendEventToBlood(4,0);
    sendEventToBlood(18,0);
}
static void mockHold(void) {
    [NSThread sleepForTimeInterval:.67];
    sendEventToBlood(4,1);
    sendEventToBlood(84,0);
    sendEventToBlood(85,0);
}
static void mockPhrase(NSString *text) {
    mockHold();
    if (!mockCapturing) abort();
    sendEventToBlood(4,0);
    if (!mockFinishing) abort();
    transcript = text;
    mockFinishing = false;
    sendEventToBlood(86,0);
    sendEventToBlood(86,0); // duplicate recognition callback
}

static void checkLocalTranscript(void) {
    unsigned copies = mockCopies;
    NSString *phrase = @"Copy this, Écris 你好!";
    mockPhrase(phrase);
    if (![transcript isEqual:phrase] || mockCopies != copies) abort();
    sendEventToBlood(10,0);
    sendEventToBlood(98,0);
    NSTextView *editor = (NSTextView *)settings.firstResponder;
    if (![editor isKindOfClass:NSTextView.class] || !editor.editable ||
        ![editor.string isEqual:phrase]) abort();
    [editor insertText:@" Revised." replacementRange:NSMakeRange(phrase.length,0)];
    if (![transcript isEqual:[phrase stringByAppendingString:@" Revised."]]) abort();
    sendEventToBlood(2,0);
    if (settings.firstResponder != editor || ![editor.string isEqual:transcript]) abort();
    sendEventToBlood(89,0);
    if (mockCopies != copies+1) abort();
    NSButton *copy = [settings.contentView viewWithTag:89];
    if (!copy.enabled) abort();
    [editor insertText:@"" replacementRange:NSMakeRange(0,editor.string.length)];
    if (copy.enabled || transcript.length || mk_relay_route(89)) abort();
    [editor insertText:phrase replacementRange:NSMakeRange(0,0)];
    if (!copy.enabled || ![transcript isEqual:phrase]) abort();
    sendEventToBlood(92,0);
    if (transcript || editor.string.length) abort();
    fprintf(stderr,"Local transcript passed: literal Unicode, duplicate final, inline edit, focus, explicit copy, clear.\n");
}

void checkRelay(void) {
    extern int32_t previewValue;
    extern uint32_t previewDevice;
    extern bool previewReject;
    if (!preview || readOnly || previewValue) abort();
    sendEventToBlood(22,1);
    sendEventToBlood(97,0);
    snapshot(@"relay-calibrate");
    sendEventToBlood(4,1);
    [NSThread sleepForTimeInterval:.9];
    sendEventToBlood(4,0);
    if (mockStarts || previewValue) abort();
    snapshot(@"relay-armed");
    sendEventToBlood(18,0);
    [NSThread sleepForTimeInterval:.67];
    sendEventToBlood(4,1);
    sendEventToBlood(4,0);
    sendEventToBlood(84,0);
    if (mockStarts || previewValue!=1) abort();
    sendEventToBlood(4,1);
    sendEventToBlood(4,0);
    if (previewValue!=1) abort();
    [NSThread sleepForTimeInterval:.67];
    sendEventToBlood(4,1);
    sendEventToBlood(4,0);
    if (mockStarts || previewValue) abort();
    for (mockAccess = 2; mockAccess <= 3; mockAccess++) {
        mockHold();
        if (mockStarts || previewValue) abort();
        sendEventToBlood(4,0);
    }
    mockAccess = 1;
    [NSThread sleepForTimeInterval:.67];
    sendEventToBlood(4,1);
    sendEventToBlood(84,0);
    if (!mockCapturing) abort();
    sendEventToBlood(4,0);
    sendEventToBlood(85,0);
    if (mockCapturing || mockFinishing || transcript) abort();
    mockHold();
    sendEventToBlood(4,1);
    if (mockStarts != 2 || !mockCapturing || previewValue) abort();
    snapshot(@"relay-listening");
    sendEventToBlood(4,0);
    if (mockCapturing || !mockFinishing || previewValue) abort();
    transcript = @"Send Ana the revised notes before Friday’s design review.";
    mockFinishing = false;
    sendEventToBlood(86,0);
    snapshot(@"relay-ready");
    NSSize normal = settings.contentView.bounds.size;
    [settings setContentSize:settings.contentMinSize];
    snapshot(@"relay-small");
    [settings setContentSize:normal];
    sendEventToBlood(89,0);
    if (mockCopies != 1) abort();
    sendEventToBlood(92,0);
    if (transcript) abort();
    sendEventToBlood(86,0);
    checkLocalTranscript();
    unsigned beforeGate = mockStarts;
    previewValue = 1;
    sendEventToBlood(2,0);
    mockHold();
    if (previewValue!=1 || mockStarts!=beforeGate) abort();
    sendEventToBlood(4,0);
    sendEventToBlood(83,0);
    mockHold();
    if (previewValue || !mockCapturing) abort();
    sendEventToBlood(4,0);
    if (previewValue!=1 || mockCapturing || !mockFinishing) abort();
    sendEventToBlood(87,1);
    mockHold();
    if (previewValue || !mockCapturing) abort();
    previewDevice = 78;
    sendEventToBlood(2,0);
    if (previewValue!=1 || mockCapturing || mockFinishing) abort();
    sendEventToBlood(4,0);
    previewDevice = 77;
    sendEventToBlood(2,0);
    mockHold();
    if (!mockCapturing) abort();
    sendEventToBlood(88,0);
    if (previewValue!=1 || mockCapturing || mockFinishing) abort();
    sendEventToBlood(4,0);
    [NSThread sleepForTimeInterval:.67];
    armMockRelay();
    sendEventToBlood(83,0);
    mockHold();
    if (!mockCapturing) abort();
    sendEventToBlood(9,0);
    if (previewValue!=1 || mockCapturing || mockFinishing) abort();
    sendEventToBlood(6,0);
    [NSThread sleepForTimeInterval:.67];
    armMockRelay();
    sendEventToBlood(83,0);
    mockHold();
    if (!mockCapturing) abort();
    previewReject = true;
    sendEventToBlood(4,0);
    if (previewValue || mockCapturing || mockFinishing || transcript) abort();
    fprintf(stderr,"Relay simulation passed: combined tap and hold, denied access, offline gating, early release, hold, repeat, release, edit, discard, muted gate, re-mute, failure, handoff, timeout, sleep, restore failure.\n");
}

// Run the real Blood controller across feature boundaries. Only simulated
// devices, process activity, key edges and in-memory speech are used.
static BOOL hasLabel(NSView *root, NSString *part) {
    if ([root isKindOfClass:NSTextField.class] && [((NSTextField *)root).stringValue containsString:part]) return YES;
    for (NSView *child in root.subviews) if (hasLabel(child,part)) return YES;
    return NO;
}

static unsigned failures;
static void expectUI(BOOL condition, const char *name) {
    fprintf(stderr,"%s  %s\n",condition ? "PASS" : "FAIL",name);
    if (!condition) failures++;
}

void checkIntegration(void) {
    extern unsigned previewWarnings;
    extern uint32_t mockActivity, previewDevice;
    extern int32_t previewValue;
    extern bool previewPinned;
    extern NSString *previewBadge, *previewHeadline, *previewDetail;
    if (!preview || readOnly || previewValue) abort();
    // One click arms the key. The very first tap mutes, before any access.
    mockAccess = 0;
    sendEventToBlood(22,1);
    sendEventToBlood(97,0);
    expectUI([previewHeadline isEqual:@"F5 is ready"], "One click makes F5 ready");
    snapshot(@"setup-ready");
    sendEventToBlood(4,1);
    sendEventToBlood(4,0);
    expectUI(previewValue==1, "The first tap mutes with no hold test or speech access");
    [NSThread sleepForTimeInterval:.67];
    sendEventToBlood(4,1);
    sendEventToBlood(84,0);
    sendEventToBlood(4,0);
    expectUI(!mockStarts && previewValue==1, "A hold without access never records or toggles");
    mockAccess = 1;
    sendEventToBlood(9,0);
    sendEventToBlood(6,0);
    [NSThread sleepForTimeInterval:.67];
    sendEventToBlood(4,1);
    sendEventToBlood(4,0);
    expectUI(previewValue==0, "F5 works right after sleep");
    sendEventToBlood(25,0);
    sendEventToBlood(25,0);
    previewValue = 0;
    sendEventToBlood(2,0);
    expectUI(hasLabel(settings.contentView,@"Tap + hold"), "F5 returns after Mute Guard");
    sendEventToBlood(23,0);
    extern void mk_save(uint32_t index, bool value);
    mk_save(8,true);
    mk_save(11,true);
    sendEventToBlood(1,0);
    expectUI(hasLabel(settings.contentView,@"Tap + hold"), "A relaunch arms the saved key by itself");
    sendEventToBlood(23,0);
    sendEventToBlood(97,0);
    sendEventToBlood(139,0);
    expectUI([previewHeadline isEqual:@"No signal from F5"] && hasLabel(settings.contentView,@"F5 not responding?"),
        "A silent key explains itself and offers the other key type");
    snapshot(@"setup-silent");
    [NSThread sleepForTimeInterval:.67];
    sendEventToBlood(4,1);
    [NSThread sleepForTimeInterval:.85];
    sendEventToBlood(4,0);
    expectUI(!hasLabel(settings.contentView,@"F5 not responding?"), "The first press clears the warning");
    // A quit keeps the choice. A fresh launch arms the key by itself.
    extern bool mk_pref(uint32_t index);
    expectUI(mk_pref(8) && !mk_pref(9) && mk_pref(11) && mk_pref(12), "The key, its type and the verified hold are saved");
    expectUI(hasLabel(settings.contentView,@"Tap + hold") && hasLabel(settings.contentView,@"Hold to transcribe"),
             "Guided setup exposes both gestures on Microphone");
    snapshot(@"mic-ready");
    sendEventToBlood(18,0);
    expectUI(hasLabel(settings.contentView,@"No transcript yet"), "Relay starts with an empty local transcript");
    expectUI(hasLabel(settings.contentView,@"Send speech sooner"), "Low latency is opt-in");
    snapshot(@"virtual-setup");
    sendEventToBlood(200,0);
    sendEventToBlood(201,1);
    expectUI(hasLabel(settings.contentView,@"Select RAZ Virtual Microphone") &&
             [previewHeadline isEqual:@"Room muted"], "Virtual Mic starts muted inside Relay");
    snapshot(@"virtual-muted");
    sendEventToBlood(201,2);
    sendEventToBlood(4,1);
    sendEventToBlood(4,0);
    sendEventToBlood(3,0);
    sendEventToBlood(25,0);
    expectUI(!previewValue && !mockStarts && [previewHeadline isEqual:@"Room live"],
             "F5, direct clicks and Guard cannot change hardware during call mode");
    sendEventToBlood(201,4);
    expectUI([previewHeadline isEqual:@"Local note"], "Hold presents the local waveform");
    sendEventToBlood(201,1);
    transcript=@"Check with Maya first.";
    sendEventToBlood(202,1);
    expectUI([previewBadge isEqual:@"Room muted"] && [previewHeadline isEqual:@"Transcript ready"],
             "A virtual hold returns a transcript without opening the room");
    snapshot(@"virtual-result");
    extern unsigned mockTyped, mockTargets;
    sendEventToBlood(138,0);
    sendEventToBlood(201,4);
    sendEventToBlood(201,1);
    sendEventToBlood(202,1);
    expectUI(mockTyped==1 && mockTargets==1 && [previewBadge isEqual:@"Room muted"] &&
        [previewHeadline isEqual:@"Typed at your cursor"], "A private call note is typed while the room stays muted");
    sendEventToBlood(138,0);
    mockTyped = mockTargets = 0;
    sendEventToBlood(47,0);
    expectUI([previewHeadline isEqual:@"Room muted"], "Room status returns after the transcript");
    sendEventToBlood(92,0);
    sendEventToBlood(201,0);
    sendEventToBlood(201,2);
    expectUI(!transcript && [previewHeadline isEqual:@"Check call input"], "Fault rejects a stale live event");
    sendEventToBlood(200,0);
    sendEventToBlood(203,0);
    expectUI(hasLabel(settings.contentView,@"Resets when you stop"), "Low latency warns about speaking early");
    sendEventToBlood(200,0);
    expectUI([previewHeadline isEqual:@"Starting muted"], "Restart requires a fresh tap");
    sendEventToBlood(203,0);
    sendEventToBlood(201,2);
    expectUI([previewDetail containsString:@"Low latency"], "Timing is fixed during a live session");
    sendEventToBlood(200,0);
    expectUI(hasLabel(settings.contentView,@"Send speech sooner"), "Stop restores protection");
    expectUI(hasLabel(settings.contentView,@"RAZ Direct"), "Relay offers the local receiver separately");
    sendEventToBlood(203,0);
    sendEventToBlood(205,0);
    sendEventToBlood(201,1);
    expectUI([previewHeadline isEqual:@"Room muted"] && [previewBadge isEqual:@"Direct"] &&
        hasLabel(settings.contentView,@"40 ms protection"), "Direct overrides Low latency and starts muted");
    snapshot(@"direct-muted");
    sendEventToBlood(201,2);
    expectUI(![previewDetail containsString:@"Low latency"] &&
        !hasLabel(settings.contentView,@"Select RAZ Virtual Microphone"), "Direct uses one protected output");
    sendEventToBlood(201,0);
    sendEventToBlood(201,2);
    expectUI(hasLabel(settings.contentView,@"Receiver disconnected") &&
        [previewHeadline isEqual:@"Check call input"], "A dropped receiver cannot reopen the room");
    sendEventToBlood(200,0);
    expectUI(hasLabel(settings.contentView,@"Send speech sooner"), "Direct stop resets timing");
    expectUI(hasLabel(settings.contentView,@"Zoom and Google Meet"), "Meeting driver has its own connection action");
    sendEventToBlood(207,0);
    sendEventToBlood(201,1);
    expectUI([previewHeadline isEqual:@"Room muted"] && [previewBadge isEqual:@"Direct"] &&
        hasLabel(settings.contentView,@"Meeting audio") && hasLabel(settings.contentView,@"40 ms protection"),
        "The approved meeting route starts muted with privacy protection");
    sendEventToBlood(200,0);
    sendEventToBlood(11,0);
    expectUI(hasLabel(settings.contentView,@"Key signals") && hasLabel(settings.contentView,@"Standard F5"),
             "Diagnostic counters remain available in Relay");
    snapshot(@"f5-active");
    previewDevice = 79;
    sendEventToBlood(2,0);
    for (int tap=0; tap<2; tap++) {
        [NSThread sleepForTimeInterval:.7];
        if (!virtualTestKey(true) || !virtualTestKey(false)) abort();
        expectUI(previewValue == (tap==0) && !mockStarts && previewDevice==79,
                 tap==0 ? "Direct default F5 mutes the built-in mic" : "Direct default F5 unmutes the built-in mic");
    }
    previewDevice = 77;
    sendEventToBlood(2,0);
    NSSize initial = settings.contentView.bounds.size;
    [settings setContentSize:settings.contentMinSize];
    snapshot(@"f5-small");
    [settings setContentSize:initial];
    sendEventToBlood(137,0);
    [NSThread sleepForTimeInterval:.67];
    sendEventToBlood(4,1);
    sendEventToBlood(4,0);
    expectUI(!previewValue && !mockStarts && hasLabel(settings.contentView,@"Hold only"),"Hold only ignores short presses");
    sendEventToBlood(137,0);
    [NSThread sleepForTimeInterval:.67];
    mockHold();
    sendEventToBlood(88,0);
    expectUI(!mockCapturing && mockFinishing, "A long hold is transcribed at the limit, not thrown away");
    transcript = @"Long note";
    mockFinishing = false;
    sendEventToBlood(86,0);
    sendEventToBlood(4,0);
    [NSThread sleepForTimeInterval:.67];
    sendEventToBlood(4,1);
    sendEventToBlood(4,0);
    expectUI(previewValue==1, "F5 still works after the time limit");
    [NSThread sleepForTimeInterval:.67];
    sendEventToBlood(4,1);
    sendEventToBlood(4,0);
    sendEventToBlood(92,0);
    sendEventToBlood(11,0);
    expectUI(hasLabel(settings.contentView,@"Tap + hold"),"Two enabled gestures share one F5 setup");
    extern uint32_t mockTypeResult;
    extern NSString *typeable(NSString *text);
    extern NSArray<NSString *> *typeChunks(NSString *text);
    NSString *mixed = @"One 👩🏽‍💻 café 你好 — a longer sentence that needs several events.";
    expectUI([[typeChunks(mixed) componentsJoinedByString:@""] isEqual:mixed] && [typeable(mixed) isEqual:mixed],
        "Typing keeps every composed character");
    expectUI([typeable(@"Send\r\nthis\tnow\n") isEqual:@"Send this now"], "Typing never sends Return or Tab");
    transcript = nil;
    mockPhrase(@"Not typed.");
    expectUI(!mockTyped && !mockTargets && [previewHeadline isEqual:@"Transcript ready"], "Notes are not typed by default");
    sendEventToBlood(18,0);
    sendEventToBlood(138,0);
    mockPhrase(@"Ship the fix today.");
    expectUI(mockTyped==1 && mockTargets==1 && [previewHeadline isEqual:@"Typed at your cursor"],
        "Type at cursor types each note once");
    snapshot(@"type-at-cursor");
    mockTypeResult = 3;
    mockPhrase(@"Wrong window.");
    expectUI(mockTyped==1 && [transcript isEqual:@"Wrong window."] && [previewHeadline hasPrefix:@"App changed"],
        "A changed app keeps the note in the notch");
    mockTypeResult = 0;
    sendEventToBlood(95,0);
    expectUI(mockTyped==1, "Reopening a transcript never types it again");
    sendEventToBlood(138,0);
    sendEventToBlood(18,0);
    sendEventToBlood(40,0);
    mockActivity = 3;
    sendEventToBlood(41,0);
    mockActivity = 2;
    sendEventToBlood(41,0);
    mockHold();
    if (!mockCapturing) abort();
    sendEventToBlood(48,0);
    expectUI(!previewWarnings && previewPinned, "Aftercall does not interrupt Listening");
    sendEventToBlood(4,0);
    transcript = @"Example";
    mockFinishing = false;
    sendEventToBlood(86,0);
    sendEventToBlood(47,0);
    sendEventToBlood(47,0);
    expectUI(previewWarnings==1, "Aftercall appears exactly once after Relay");
    sendEventToBlood(42,0);
    mockActivity = 3;
    sendEventToBlood(41,0);
    mockActivity = 2;
    sendEventToBlood(41,0);
    mockHold();
    sendEventToBlood(48,0);
    sendEventToBlood(4,0);
    sendEventToBlood(87,1);
    mockActivity = 0;
    sendEventToBlood(47,0);
    expectUI(previewWarnings==1 && hasLabel(settings.contentView,@"Previous transcript"),
        "A stopped recorder cancels the pending warning and failed capture marks old text");
    sendEventToBlood(34,0);
    sendEventToBlood(95,0);
    sendEventToBlood(98,0);
    expectUI(previewPinned, "Edit restores pinned microphone status");
    sendEventToBlood(18,0);
    sendEventToBlood(95,0);
    sendEventToBlood(91,0);
    expectUI(previewPinned, "Save restores pinned status even without a completion");
    mockHold();
    previewDevice = 78;
    sendEventToBlood(2,0);
    expectUI(!mockCapturing && [previewBadge isEqual:@"Muted"] &&
        [previewDetail containsString:@"AirPods"],"Capture stops with the new device and its mute badge");
    sendEventToBlood(4,0);
    previewDevice = 77;
    sendEventToBlood(2,0);
    sendEventToBlood(29,0);
    mockHold();
    previewDevice = 78;
    sendEventToBlood(4,0);
    expectUI(!mockCapturing && [previewBadge isEqual:@"Muted"] && ![previewDetail containsString:@"AirPods"] &&
        ![previewDetail containsString:@"MacBook"],"A switch on release respects hidden device names");
    previewDevice = 77;
    sendEventToBlood(2,0);
    [NSThread sleepForTimeInterval:.67];
    sendEventToBlood(4,1);
    previewDevice = 78;
    sendEventToBlood(2,0);
    sendEventToBlood(4,0);
    expectUI(!previewValue && [previewBadge isEqual:@"Muted"],"A device change during a tap cancels it");
    previewDevice = 77;
    sendEventToBlood(2,0);
    [NSThread sleepForTimeInterval:.67];
    sendEventToBlood(4,1);
    [NSThread sleepForTimeInterval:.34]; // simulate a stalled hold timer
    sendEventToBlood(4,0);
    expectUI(!previewValue && !mockCapturing, "A late hold timer cannot turn a hold into a tap");
    sendEventToBlood(82,0);
    sendEventToBlood(11,0);
    [NSThread sleepForTimeInterval:.67];
    sendEventToBlood(4,1);
    sendEventToBlood(4,1);
    sendEventToBlood(4,0);
    if (previewValue!=1 || mockCapturing) abort();
    sendEventToBlood(33,0);
    [NSThread sleepForTimeInterval:.67];
    sendEventToBlood(4,1);
    if (previewValue!=0 || !previewPinned) abort();
    sendEventToBlood(18,0);
    expectUI(hasLabel(settings.contentView,@"Release F5 to re-mute"),"The open-mic warning survives navigation");
    snapshot(@"mic-open");
    sendEventToBlood(95,0);
    sendEventToBlood(94,1);
    sendEventToBlood(98,0);
    sendEventToBlood(91,0);
    expectUI(previewPinned && [previewHeadline isEqual:@"Unmuted"] &&
             [previewDetail containsString:@"re-mute"],"Previous transcript cannot replace the live microphone warning");
    sendEventToBlood(4,0);
    expectUI(previewValue==1, "Borrowed Voice restored mute");
    sendEventToBlood(33,0);
    sendEventToBlood(11,0);
    sendEventToBlood(82,0);
    sendEventToBlood(18,0);
    sendEventToBlood(25,0);
    sendEventToBlood(4,1);
    sendEventToBlood(4,0);
    expectUI(previewValue==1 && !mockCapturing && hasLabel(settings.contentView,@"Mute Guard is on"),
        "Mute Guard disarms dual gestures and never opens a muted mic");
    if (failures) exit(1);
}
