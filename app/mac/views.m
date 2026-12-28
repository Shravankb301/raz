#import "platform.h"
#import <QuartzCore/QuartzCore.h>

@interface Flipped : NSView
@end
@implementation Flipped
- (BOOL)isFlipped { return YES; }
@end

static NSView *root, *panel, *card;
static CGFloat y, tabY;
static const CGFloat sidebar = 183;
NSColor *rgb(unsigned c) {
    return [NSColor colorWithSRGBRed:((c>>16)&255)/255. green:((c>>8)&255)/255. blue:(c&255)/255. alpha:1];
}
// All custom controls keep native button focus, target/action and VoiceOver.
@interface InkButton : NSButton
@property BOOL hovering;
@property NSTrackingArea *hoverArea;
@end
@implementation InkButton
- (BOOL)isFlipped { return YES; }
- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (_hoverArea) [self removeTrackingArea:_hoverArea];
    _hoverArea = [[NSTrackingArea alloc] initWithRect:NSZeroRect
        options:NSTrackingMouseEnteredAndExited|NSTrackingInVisibleRect|NSTrackingActiveInKeyWindow
        owner:self userInfo:nil];
    [self addTrackingArea:_hoverArea];
}
- (void)mouseEntered:(NSEvent *)event {
    (void)event;
    if (self.enabled) { self.hovering = YES; self.needsDisplay = YES; }
}
- (void)mouseExited:(NSEvent *)event {
    (void)event;
    self.hovering = NO;
    self.needsDisplay = YES;
}
- (void)drawRect:(NSRect)dirty {
    (void)dirty;
    if (!self.highlighted && !self.hovering) return;
    [[NSColor.whiteColor colorWithAlphaComponent:self.highlighted?.105:.055] setFill];
    [[NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:7 yRadius:7] fill];
}
@end

static NSButton *actionButton(NSString *title, uint32_t action, BOOL primary) {
    NSButton *button = [NSButton buttonWithTitle:title target:nil action:NULL];
    button.tag = action;
    if (primary) button.bezelColor = NSColor.controlAccentColor;
    [button sizeToFit];
    return button;
}

static NSView *box(NSView *parent, NSRect frame, unsigned color, CGFloat radius) {
    NSView *v = [[Flipped alloc] initWithFrame:frame];
    v.wantsLayer = YES;
    v.layer.cornerRadius = radius;
    v.layer.cornerCurve = kCACornerCurveContinuous;
    v.layer.backgroundColor = rgb(color).CGColor;
    v.autoresizingMask = NSViewWidthSizable;
    [parent addSubview:v];
    return v;
}
static void border(NSView *v, unsigned color) {
    v.layer.borderColor = rgb(color).CGColor;
    v.layer.borderWidth = 0.75;
}
static NSTextField *label(NSView *parent, NSString *s, NSRect frame, CGFloat size, CGFloat weight, unsigned color) {
    NSTextField *f = [NSTextField labelWithString:s];
    f.frame = frame;
    f.font = [NSFont systemFontOfSize:size weight:weight];
    f.textColor = rgb(color);
    f.lineBreakMode = NSLineBreakByTruncatingTail;
    f.autoresizingMask = NSViewWidthSizable;
    [parent addSubview:f];
    return f;
}
static void symbol(NSView *parent, NSString *name, NSRect frame, CGFloat size, unsigned color) {
    NSImage *image = [NSImage imageWithSystemSymbolName:name accessibilityDescription:nil];
    NSImageView *v = [NSImageView imageViewWithImage:image];
    v.symbolConfiguration = [NSImageSymbolConfiguration configurationWithPointSize:size weight:NSFontWeightMedium];
    v.frame = frame;
    v.contentTintColor = rgb(color);
    [parent addSubview:v];
}
static void bindAction(NSControl *v, uint32_t action, NSString *title, bool enabled) {
    v.target = NSApp.delegate;
    v.action = NSSelectorFromString(@"control:");
    v.tag = action;
    v.enabled = enabled && (!readOnly || (action >= 60 && action <= 65) || action == 7 || action == 27 || action == 28 || (action >= 10 && action <= 18) || action == 45 || action == 96);
    [v setAccessibilityLabel:title];
}
static void hit(NSView *parent, NSString *title, uint32_t action) {
    InkButton *b = [InkButton new];
    b.title = @"";
    b.bordered = NO;
    b.frame = parent.bounds;
    b.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    bindAction(b, action, title, true);
    [parent addSubview:b];
}

static NSScrollView *scroll;
static NSString *page;
static CGFloat savedOffset;
static const CGFloat minimum = 712;
void createSettings(void) {
    settings = [[NSWindow alloc] initWithContentRect:NSMakeRect(0,0,750,578)
        styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable |
                  NSWindowStyleMaskResizable | NSWindowStyleMaskFullSizeContentView
        backing:NSBackingStoreBuffered defer:NO];
    settings.title = [@"RAZ " stringByAppendingString:[NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @""];
    settings.titleVisibility = NSWindowTitleHidden;
    settings.titlebarAppearsTransparent = YES;
    settings.movableByWindowBackground = YES;
    settings.releasedWhenClosed = NO;
    settings.contentMinSize = NSMakeSize(minimum,492);
    settings.contentMaxSize = NSMakeSize(1000,820);
    settings.backgroundColor = rgb(0x1b1b1e);
    root = [[Flipped alloc] initWithFrame:settings.contentView.bounds];
    root.wantsLayer = YES;
    root.layer.backgroundColor = settings.backgroundColor.CGColor;
    settings.contentView = root;
    [settings center];
}
bool mk_visible(void) { return preview || settings.visible; }

// Blood rebuilds settings on device changes. Keep the same field and
// insertion point through a redraw, but let it go when the card disappears.
static __weak NSTextView *transcriptField;
static NSScrollView *redrawingEditor;
static BOOL restoreFocus, focusTranscript;
void mk_focus_transcript(void) { focusTranscript = YES; }

// A hidden settings window can outlive a capture or a session lock.
void resetTranscriptEditor(void) {
    transcriptField.string = @"";
    transcriptField = nil;
}

@interface TranscriptField : NSTextView
@property(nonatomic, copy) NSArray<NSButton *> *textActions;
@end
@implementation TranscriptField
- (void)setTextActions:(NSArray<NSButton *> *)buttons {
    _textActions = [buttons copy];
    [self updateActions];
}
- (void)didChangeText {
    [super didChangeText];
    if (self != transcriptField || self.window != settings) return;
    editTranscript(self.string);
    [self updateActions];
}
- (void)updateActions {
    for (NSButton *button in _textActions) button.enabled = self.editable && self.string.length > 0;
}
@end

void mk_begin(SLICE(title), SLICE(status), uint32_t tone, bool overview, SLICE(warning), bool options) {
    NSString *next = STR(title);
    savedOffset = [next isEqual:page] ? NSMinY(scroll.contentView.bounds) : 0;
    page = next;
    redrawingEditor = transcriptField.enclosingScrollView;
    restoreFocus = transcriptField && settings.firstResponder == transcriptField;
    transcriptField = nil;
    root.subviews = @[];
    CGFloat w = NSWidth(root.bounds), h = NSHeight(root.bounds);
    NSView *surface = box(root,NSMakeRect(sidebar,0,w-sidebar,h),0x141416,0);
    surface.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    NSView *edge = box(surface,NSMakeRect(0,0,1,h),0x303034,0);
    edge.autoresizingMask = NSViewHeightSizable;
    CGFloat width = NSWidth(surface.bounds);
    if (options) {
        NSButton *back = actionButton(@"",10,NO);
        back.image = [NSImage imageWithSystemSymbolName:@"chevron.left" accessibilityDescription:@"Microphone"];
        back.frame = NSMakeRect(20,19,32,30);
        bindAction(back,10,@"Back to Microphone",true);
        [surface addSubview:back];
    }
    label(surface,page,NSMakeRect(options?60:23,21,width-266,28),20,NSFontWeightSemibold,0xf6f6f8);
    BOOL link = overview && !readOnly;
    NSString *state = readOnly ? @"Read-only session" : STR(status);
    CGFloat pill = ceil([state sizeWithAttributes:@{NSFontAttributeName:[NSFont systemFontOfSize:12 weight:NSFontWeightMedium]}].width)+(link?51:37);
    NSView *chip = box(surface,NSMakeRect(width-pill-24,21,pill,25),0x212124,12.5);
    chip.autoresizingMask = NSViewMinXMargin;
    border(chip,0x343437);
    if (link) {
        symbol(chip,@"waveform",NSMakeRect(8,5,15,15),11,0xb0b3be);
        symbol(chip,@"chevron.right",NSMakeRect(pill-17,6,10,13),9,0xb0b3be);
    } else {
        box(chip,NSMakeRect(11,9,7,7),readOnly ? 0x91abff : mk_accent(tone),3.5);
    }
    label(chip,state,NSMakeRect(link?26:22,5,pill-26,16),12,NSFontWeightMedium,0xe2e2e7);
    if (link) hit(chip, [@"Show inputs, " stringByAppendingString:state],13);
    CGFloat start = 61;
    if (warningLen) {
        NSView *banner = box(surface,NSMakeRect(24,start,width-47,34),0x382d20,9);
        symbol(banner,@"exclamationmark.triangle",NSMakeRect(10,8,18,18),13,0xffbb54);
        label(banner,STR(warning),NSMakeRect(35,9,width-133,18),12,NSFontWeightMedium,0xffd599);
        symbol(banner,@"chevron.right",NSMakeRect(NSWidth(banner.frame)-26,9,14,16),10,0xffd599);
        banner.subviews.lastObject.autoresizingMask = NSViewMinXMargin;
        hit(banner,[STR(warning) stringByAppendingString:@" Review inputs"],13);
        start += 39;
    }
    scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(1,start,width-1,h-start)];
    scroll.drawsBackground = NO;
    scroll.hasVerticalScroller = YES;
    scroll.scrollerStyle = NSScrollerStyleOverlay;
    scroll.autohidesScrollers = YES;
    scroll.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    [surface addSubview:scroll];
    panel = [[Flipped alloc] initWithFrame:NSMakeRect(0,0,scroll.contentSize.width,1)];
    panel.autoresizingMask = NSViewWidthSizable;
    scroll.documentView = panel;
    tabY = 85;
    y = 7;
    card = nil;

    NSImageView *raven = [NSImageView imageViewWithImage:statusRaven];
    raven.frame = NSMakeRect(18,46,26,26);
    raven.imageScaling = NSImageScaleProportionallyUpOrDown;
    raven.autoresizingMask = NSViewMaxXMargin;
    [root addSubview:raven];
    label(root,@"RAZ",NSMakeRect(51,48,100,25),17,NSFontWeightSemibold,0xf4f4f6);
    NSView *foot = box(root,NSMakeRect(16,h-52,sidebar-32,48),0x1b1b1e,0);
    foot.autoresizingMask = NSViewMaxXMargin | NSViewMinYMargin;
    box(foot,NSMakeRect(0,0,sidebar-32,.65),0x353538,0);
    symbol(foot,@"lock",NSMakeRect(1,17,15,16),11,0x9999a4);
    label(foot,@"Local speech",NSMakeRect(20,17,84,16),11.5,NSFontWeightRegular,0xadadb6);
    label(foot,[@"v" stringByAppendingString:[NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @""],NSMakeRect(sidebar-59,17,32,16),11.5,NSFontWeightRegular,0x92929c);
}

void mk_tab(SLICE(icon), SLICE(title), uint32_t action, bool selected) {
    if (action == 13 || action == 15) {
        NSView *rule = box(root,NSMakeRect(18,tabY+9,sidebar-36,.65),0x333337,0);
        rule.autoresizingMask = NSViewMaxXMargin;
        tabY += 19;
    }
    BOOL help = action == 12;
    NSView *v = box(root,NSMakeRect(10,help?NSHeight(root.bounds)-99:tabY,sidebar-20,34),
                    selected?0x29334b:0x1b1b1e,8);
    v.autoresizingMask = NSViewMaxXMargin | (help ? NSViewMinYMargin : 0);
    symbol(v,STR(icon),NSMakeRect(9,7,20,20),14,selected?0x8cb6ff:0xa2a2ad);
    label(v,STR(title),NSMakeRect(36,9,sidebar-60,18),13,selected?NSFontWeightSemibold:NSFontWeightRegular,
          selected?0xe9f1ff:0xc1c1c9);
    hit(v,STR(title),action);
    tabY += 35;
}

static const CGFloat inset = 23;
void mk_group(SLICE(title)) {
    CGFloat width = NSWidth(panel.bounds)-2*inset;
    if (titleLen) {
        label(panel,STR(title),NSMakeRect(inset-1,y+18,width,18),13,NSFontWeightSemibold,0xe5e5e9);
        y += 43;
    }
    card = box(panel,NSMakeRect(inset,y,width,0),0x202023,12);
    border(card,0x313135);
}

void mk_caption(SLICE(text)) {
    NSTextField *note = label(panel,STR(text),NSMakeRect(inset+2,y+8,NSWidth(panel.bounds)-2*inset-4,32),
                              11.5,NSFontWeightRegular,0xaaaab2);
    note.lineBreakMode = NSLineBreakByWordWrapping;
    note.maximumNumberOfLines = 2;
    note.cell.wraps = YES;
    y += 38;
}

void mk_key_card(SLICE(title), SLICE(note), SLICE(button), uint32_t action, bool held) {
    CGFloat w = NSWidth(card.bounds);
    NSButton *b = action ? actionButton(STR(button),action,action==97) : nil;
    CGFloat bw = b ? NSWidth(b.frame)+14 : 0;
    CGFloat width = w-92-bw;
    NSFont *font = [NSFont systemFontOfSize:12];
    CGFloat lines = ceil([STR(note) boundingRectWithSize:NSMakeSize(width-(NSWidth(root.bounds)-minimum)-6,400)
        options:NSStringDrawingUsesLineFragmentOrigin attributes:@{NSFontAttributeName:font}].size.height/15.);
    CGFloat h = 80+MAX(0,lines-2)*16;
    [card setFrameSize:NSMakeSize(w,h)];
    NSView *base = box(card,NSMakeRect(16,h/2-22,45,45),0x101013,9);
    base.autoresizingMask = NSViewMaxXMargin;
    NSView *key = box(base,NSMakeRect(1,held?3:0,43,41),held?0x284775:0x36363b,8);
    border(key,held?0x86b7ff:0x535359);
    symbol(key,@"mic",NSMakeRect(11,5,21,16),13,0xf3f3f5);
    label(key,@"F5",NSMakeRect(0,23,43,15),10,NSFontWeightMedium,0xd7d7df).alignment = NSTextAlignmentCenter;
    CGFloat top = lines>1 ? 14 : 21;
    label(card,STR(title),NSMakeRect(75,top,width,20),14,NSFontWeightSemibold,0xf4f4f6);
    NSTextField *detail = label(card,STR(note),NSMakeRect(75,top+22,width,h-top-24),12,NSFontWeightRegular,0xb8b8c0);
    detail.lineBreakMode = NSLineBreakByWordWrapping;
    detail.maximumNumberOfLines = 0;
    detail.cell.wraps = YES;
    if (b) {
        [b setFrameOrigin:NSMakePoint(w-bw-2,round((h-NSHeight(b.frame))/2))];
        b.autoresizingMask = NSViewMinXMargin;
        bindAction(b,action,STR(button),true);
        [card addSubview:b];
    }
    y += h;
}

void mk_row(SLICE(icon), SLICE(title), SLICE(note), SLICE(button), uint32_t action, uint32_t kind, bool enabled) {
    CGFloat w = NSWidth(card.bounds), top = NSHeight(card.bounds);
    NSString *s = STR(title), *help = STR(note);
    BOOL mode = kind == 4 || kind == 5;
    BOOL badgeRow = kind >= 9;
    CGFloat right = 16;
    NSControl *control = nil;
    if (kind == 1 || kind == 2) {
        NSSwitch *sw = [NSSwitch new];
        [sw sizeToFit];
        sw.state = kind == 2 ? NSControlStateValueOn : NSControlStateValueOff;
        control = sw;
    } else if (mode) {
        NSArray *choices = @[@"Dictation", @"Standard F5"];
        NSSegmentedControl *seg = [NSSegmentedControl segmentedControlWithLabels:choices
            trackingMode:NSSegmentSwitchTrackingSelectOne target:nil action:NULL];
        seg.selectedSegment = kind-4;
        seg.segmentStyle = NSSegmentStyleRounded;
        [seg sizeToFit];
        control = seg;
    } else if (kind == 3) {
        right += action ? 63 : 40;
    } else if (badgeRow) {
        right += 106;
    } else if (buttonLen) {
        control = actionButton(STR(button),action,NO);
    }
    if (control) right += NSWidth(control.frame);
    CGFloat textWidth = w - right - 52;
    NSFont *small = [NSFont systemFontOfSize:11.5];
    // Use the minimum window width to reserve wrapping space during resize.
    CGFloat lines = !noteLen ? 0 :
        ceil([help boundingRectWithSize:NSMakeSize(MAX(100,textWidth-(NSWidth(root.bounds)-minimum)-6),200)
              options:NSStringDrawingUsesLineFragmentOrigin attributes:@{NSFontAttributeName:small}].size.height / 15.);
    CGFloat height = noteLen ? 54+MAX(0,lines-1)*15 : 44;
    [card setFrameSize:NSMakeSize(w,top+height)];
    if (top) box(card,NSMakeRect(44,top,w-45,0.6),0x343438,0);
    unsigned tint = badgeRow ? mk_accent(kind-9) : 0xaaaab4;
    symbol(card,STR(icon),NSMakeRect(14,top+height/2-10,20,20),14,tint);
    label(card,s,NSMakeRect(42,top+(noteLen?10:13),textWidth,19),13,NSFontWeightMedium,0xf0f0f2).toolTip = s;
    if (noteLen) {
        NSTextField *f = label(card,help,NSMakeRect(42,top+28,textWidth,height-30),11.5,NSFontWeightRegular,0xaaaab2);
        f.lineBreakMode = NSLineBreakByWordWrapping;
        f.maximumNumberOfLines = 0;
        f.cell.wraps = YES;
        f.toolTip = help;
    }
    if (control) {
        [control setFrameOrigin:NSMakePoint(w-right,top+round((height-NSHeight(control.frame))/2))];
        control.autoresizingMask = NSViewMinXMargin;
        bindAction(control,action,buttonLen ? STR(button) : s,enabled);
        [card addSubview:control];
    }
    if (kind == 3 || badgeRow) {
        NSView *row = box(card,NSMakeRect(w-right,top,right-5,height),0x212126,0);
        row.layer.backgroundColor = NSColor.clearColor.CGColor;
        row.autoresizingMask = NSViewMinXMargin;
        if (kind == 3) {
            NSView *base = box(row,NSMakeRect(0,height/2-13,40,28),0x2d2d31,6);
            NSView *cap = box(base,NSMakeRect(0,0,40,25),0x414144,6);
            border(cap,0x5a5a5d);
            NSTextField *key = label(cap,STR(button),NSMakeRect(0,5,40,18),12,NSFontWeightMedium,0xf1f1f4);
            key.alignment = NSTextAlignmentCenter;
        } else {
            NSString *state = STR(button);
            CGFloat width = ceil([state sizeWithAttributes:@{NSFontAttributeName:[NSFont systemFontOfSize:11 weight:NSFontWeightSemibold]}].width)+22;
            NSView *badge = box(row,NSMakeRect(right-width-15,height/2-12,width,24),tint,12);
            badge.layer.backgroundColor = [rgb(tint) colorWithAlphaComponent:.12].CGColor;
            label(badge,state,NSMakeRect(0,5,width,16),11,NSFontWeightSemibold,tint).alignment = NSTextAlignmentCenter;
        }
        if (action) {
            symbol(row,@"chevron.right",NSMakeRect(right-28,height/2-8,15,16),10,0x919195);
            NSView *area = [NSView new];
            area.frame = NSMakeRect(0,top,w,height);
            area.autoresizingMask = NSViewWidthSizable;
            [card addSubview:area];
            hit(area,s,action);
        }
    }
    y += height;
}

// Native button sizes follow the user's font and macOS control metrics.
static NSButton *toolbarButton(NSString *title, NSString *image, uint32_t action,
                             CGFloat x, CGFloat center, BOOL primary) {
    NSButton *b = actionButton(image ? @"" : title,action,primary);
    if (image) {
        b.image = [NSImage imageWithSystemSymbolName:image accessibilityDescription:title];
        b.bordered = NO;
        b.toolTip = title;
        b.contentTintColor = rgb(0xc7c7ce);
        b.frame = NSMakeRect(x,center-14,30,28);
    } else {
        x -= NSWidth(b.frame);
        [b setFrameOrigin:NSMakePoint(x,round(center-NSHeight(b.frame)/2))];
        b.autoresizingMask = NSViewMinXMargin;
    }
    bindAction(b,action,title,YES);
    [card addSubview:b];
    return b;
}

void mk_finish(void) {
    redrawingEditor = nil;
    if (transcriptField && (focusTranscript || restoreFocus)) {
        [settings makeFirstResponder:transcriptField];
        if (focusTranscript) {
            savedOffset = 0;
            [transcriptField setSelectedRange:NSMakeRange(transcriptField.string.length,0)];
            [transcriptField scrollRangeToVisible:transcriptField.selectedRange];
        }
    }
    focusTranscript = NO;
    [panel setFrameSize:NSMakeSize(scroll.contentSize.width,y+20)];
    [scroll.contentView scrollToPoint:NSMakePoint(0,MIN(savedOffset,MAX(0,y+20-scroll.contentSize.height)))];
    [scroll reflectScrolledClipView:scroll.contentView];
}

void snapshot(NSString *name) { saveView(root, name); }

void saveView(NSView *view, NSString *name) {
    [view layoutSubtreeIfNeeded];
    NSBitmapImageRep *rep = [view bitmapImageRepForCachingDisplayInRect:view.bounds];
    [view cacheDisplayInRect:view.bounds toBitmapImageRep:rep];
    NSData *data = [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    if (![data writeToFile:[name stringByAppendingString:@".png"] atomically:YES]) abort();
}

void mk_hero(SLICE(icon), SLICE(title), SLICE(note), uint32_t tone, SLICE(button), uint32_t action) {
    CGFloat w = NSWidth(panel.bounds)-2*inset;
    NSView *hero = box(panel,NSMakeRect(inset,y,w,86),0x202023,12);
    border(hero,0x313135);
    NSView *well = box(hero,NSMakeRect(16,21,44,44),0,22);
    well.layer.backgroundColor = [rgb(mk_accent(tone)) colorWithAlphaComponent:.12].CGColor;
    well.autoresizingMask = NSViewMaxXMargin;
    symbol(well,STR(icon),NSMakeRect(7,7,30,30),20,mk_accent(tone));
    NSButton *b = actionButton(STR(button),action,action!=3);
    CGFloat bw = MAX(92,NSWidth(b.frame));
    b.frame = NSMakeRect(w-bw-16,28,bw,30);
    b.autoresizingMask = NSViewMinXMargin;
    bindAction(b,action,STR(button),true);
    [hero addSubview:b];
    label(hero,STR(title),NSMakeRect(75,18,w-bw-104,25),18,NSFontWeightSemibold,0xf4f4f6);
    NSTextField *detail = label(hero,STR(note),NSMakeRect(75,45,w-bw-104,34),12,NSFontWeightRegular,0xb8b8c0);
    detail.toolTip = STR(note);
    detail.lineBreakMode = NSLineBreakByWordWrapping;
    detail.maximumNumberOfLines = 2;
    detail.cell.wraps = YES;
    y += 86;
}

void mk_entry(uint64_t time, SLICE(icon), SLICE(title), SLICE(detail)) {
    static NSDateFormatter *clock;
    if (!clock) {
        clock = [NSDateFormatter new];
        clock.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
        clock.dateFormat = @"HH:mm:ss.SSS";
    }
    NSString *stamp = [clock stringFromDate:[NSDate dateWithTimeIntervalSince1970:time/1000.]];
    CGFloat w = NSWidth(card.bounds), top = NSHeight(card.bounds);
    [card setFrameSize:NSMakeSize(w,top+52)];
    if (top) box(card,NSMakeRect(42,top,w-44,.6),0x33333a,0);
    symbol(card,STR(icon),NSMakeRect(13,top+16,19,20),13,0x93afff);
    label(card,STR(title),NSMakeRect(42,top+8,w-160,18),13,NSFontWeightMedium,0xf0f0f5);
    label(card,STR(detail),NSMakeRect(42,top+27,w-58,17),11.5,NSFontWeightRegular,0xadadba).toolTip = STR(detail);
    NSTextField *f = label(card,stamp,NSMakeRect(w-114,top+10,98,17),11,NSFontWeightMedium,0xa1a4b5);
    f.font = [NSFont monospacedDigitSystemFontOfSize:11 weight:NSFontWeightRegular];
    f.alignment = NSTextAlignmentRight;
    f.autoresizingMask = NSViewMinXMargin;
    y += 52;
}

// A scale model of the screen edge. It has no link to the user's wallpaper.
@interface Desktop : Flipped
@end
@implementation Desktop
- (void)drawRect:(NSRect)dirty {
    (void)dirty;
    CGFloat w = NSWidth(self.bounds), h = NSHeight(self.bounds);
    NSGradient *sky = [[NSGradient alloc] initWithStartingColor:rgb(0x67717e) endingColor:rgb(0x344150)];
    [sky drawInRect:self.bounds angle:9];
    for (int i=0; i<2; i++) {
        NSBezierPath *ridge = [NSBezierPath bezierPath];
        [ridge moveToPoint:NSMakePoint(0,h*(.42+.20*i))];
        [ridge curveToPoint:NSMakePoint(w,h*(.8-.37*i))
             controlPoint1:NSMakePoint(w*.29,h*(.95+.18*i)) controlPoint2:NSMakePoint(w*.50,h*(.31+.75*i))];
        [ridge lineToPoint:NSMakePoint(w,h)];
        [ridge lineToPoint:NSMakePoint(0,h)];
        [ridge closePath];
        NSGradient *g = [[NSGradient alloc] initWithStartingColor:rgb(i?0x1b2730:0x314054)
                                                      endingColor:rgb(i?0x3d4d5e:0x536475)];
        [g drawInBezierPath:ridge angle:i?-70:-15];
    }
    [[NSColor.blackColor colorWithAlphaComponent:.19] setFill];
    NSRectFillUsingOperation(NSMakeRect(0,0,w,34),NSCompositingOperationSourceOver);
}
@end

void mk_studio(SLICE(icon), SLICE(title), SLICE(note), SLICE(badge), uint32_t tone,
               bool expanded, uint32_t scene, bool playScene) {
    CGFloat w = NSWidth(panel.bounds)-2*inset;
    BOOL after = scene == 5 || scene == 6;
    CGFloat height = after ? 150 : 128;
    Desktop *canvas = [[Desktop alloc] initWithFrame:NSMakeRect(inset,y,w,height)];
    canvas.wantsLayer = YES;
    canvas.layer.cornerRadius = 12;
    canvas.layer.masksToBounds = YES;
    canvas.autoresizingMask = NSViewWidthSizable;
    [panel addSubview:canvas];
    symbol(canvas,@"apple.logo",NSMakeRect(12,7,18,19),14,0xffffff);
    if (!after) label(canvas,@"Finder",NSMakeRect(34,9,43,18),12,NSFontWeightSemibold,0xffffff).autoresizingMask=NSViewMaxXMargin;
    label(canvas,@"9:41",NSMakeRect(w-47,9,40,18),12,NSFontWeightMedium,0xffffff).autoresizingMask=NSViewMinXMargin;
    NSView *island = islandView(STR(icon),STR(title),STR(note),STR(badge),tone,expanded,34,160);
    // Keep both margins positive at the minimum window width so AppKit
    // can center the miniature notch as the settings window resizes.
    [island setFrameSize:NSMakeSize(424,NSHeight(island.frame))];
    [island setFrameOrigin:NSMakePoint(round((w-NSWidth(island.frame))/2),0)];
    island.autoresizingMask = NSViewMinXMargin | NSViewMaxXMargin;
    [canvas addSubview:island];
    if (playScene && (!preview || scene)) playIsland(island);
    y += height+13;
    if (after) {
        if (scene == 6) {
            label(panel,@"Sample only · No audio captured",NSMakeRect(inset,y+4,w-180,19),
                  11.5,NSFontWeightRegular,0xa6a6ae);
            NSButton *done = actionButton(@"Done",96,NO);
            done.frame = NSMakeRect(inset+w-84,y,84,26);
            done.autoresizingMask = NSViewMinXMargin;
            bindAction(done,96,@"Close preview",true);
            [panel addSubview:done];
        } else label(panel,@"Alert preview · No microphone changes",NSMakeRect(inset,y+4,w-100,19),
              11.5,NSFontWeightRegular,0xa6a6ae);
        NSButton *replay = [NSButton buttonWithTitle:@"Replay" target:nil action:NULL];
        replay.frame = NSMakeRect(inset+w-(scene==6 ? 174 : 84),y,84,26);
        replay.autoresizingMask = NSViewMinXMargin;
        bindAction(replay,45,@"Replay preview",true);
        [panel addSubview:replay];
        y += 39;
        return;
    }
    NSSegmentedControl *scenes = [NSSegmentedControl segmentedControlWithLabels:
        @[@"Current",@"Muted",@"Unmuted",@"Input change",@"Guard"]
        trackingMode:NSSegmentSwitchTrackingSelectOne target:nil action:NULL];
    scenes.segmentStyle = NSSegmentStyleRounded;
    scenes.segmentDistribution = NSSegmentDistributionFill;
    scenes.selectedSegment = scene;
    scenes.frame = NSMakeRect(inset,y,w-94,26);
    scenes.autoresizingMask = NSViewWidthSizable;
    bindAction(scenes,60,@"Preview state",true);
    [panel addSubview:scenes];
    NSButton *replay = [NSButton buttonWithTitle:@"Replay" target:nil action:NULL];
    replay.frame = NSMakeRect(inset+w-(scene==6 ? 174 : 84),y,84,26);
    replay.autoresizingMask = NSViewMinXMargin;
    bindAction(replay,65,@"Replay in preview",true);
    [panel addSubview:replay];
    y += 35;
    label(panel,scene ? @"Simulation only. Your microphone stays unchanged." : @"Preview of your current microphone status.",
          NSMakeRect(inset,y+4,w-142,19),11.5,NSFontWeightRegular,0xa6a6ae);
    NSButton *display = [NSButton buttonWithTitle:@"Show live status" target:nil action:NULL];
    display.frame = NSMakeRect(inset+w-133,y,133,26);
    display.autoresizingMask = NSViewMinXMargin;
    display.toolTip = @"Show the actual microphone state on your desktop";
    bindAction(display,28,display.toolTip,true);
    [panel addSubview:display];
    y += 25;
}

void mk_relay_card(void) {
    CGFloat w = NSWidth(card.bounds);
    CGFloat top = NSHeight(card.bounds);
    [card setFrameSize:NSMakeSize(w,top+156)];
    box(card,NSMakeRect(15,top,w-30,.65),0x39393e,0);
    box(card,NSMakeRect(15,top+105,w-30,.65),0x39393e,0);
    NSRect frame = NSMakeRect(11,12+top,w-22,83);
    NSScrollView *clip = redrawingEditor;
    TranscriptField *text = clip.documentView;
    if (!clip || ![text.string isEqual:relayTranscript()]) {
        clip = [[NSScrollView alloc] initWithFrame:frame];
        clip.drawsBackground = NO;
        clip.hasVerticalScroller = YES;
        clip.autohidesScrollers = YES;
        clip.autoresizingMask = NSViewWidthSizable;
        text = [[TranscriptField alloc] initWithFrame:clip.contentView.bounds];
        text.drawsBackground = NO;
        text.editable = !readOnly;
        text.richText = NO;
        text.font = [NSFont systemFontOfSize:14];
        text.textColor = rgb(0xf0f0f2);
        text.autoresizingMask = NSViewWidthSizable;
        text.verticallyResizable = YES;
        text.horizontallyResizable = NO;
        text.textContainer.widthTracksTextView = YES;
        text.textContainer.containerSize = NSMakeSize(clip.contentSize.width, CGFLOAT_MAX);
        text.string = relayTranscript() ?: @"";
        [text setAccessibilityLabel:@"Last transcript"];
        clip.documentView = text;
    } else {
        [clip removeFromSuperview];
        clip.frame = frame;
    }
    transcriptField = text;
    [card addSubview:clip];
    CGFloat center = top+130;
    toolbarButton(@"Clear transcript",@"trash",92,12,center,NO);
    text.textActions = @[
        toolbarButton(@"Save as text…",@"square.and.arrow.down",91,48,center,NO),
        toolbarButton(@"Show transcript in notch",@"macbook",95,84,center,NO),
        toolbarButton(@"Copy",nil,89,w-14,center,YES)
    ];
    y += 156;
}
