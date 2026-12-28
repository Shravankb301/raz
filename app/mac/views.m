#import "platform.h"
#import <QuartzCore/QuartzCore.h>

@interface Flipped : NSView
@end
@implementation Flipped
- (BOOL)isFlipped { return YES; }
@end

static NSView *root, *panel, *card;
static CGFloat y, tabY;
static const CGFloat sidebar = 172;
NSColor *rgb(unsigned c) {
    return [NSColor colorWithSRGBRed:((c>>16)&255)/255. green:((c>>8)&255)/255. blue:(c&255)/255. alpha:1];
}
// Preserve the blue on-state even when a menu-bar app loses focus.
// Keep NSButton's keyboard, focus and accessibility handling.
@interface SwitchButton : NSButton
@end
@implementation SwitchButton
- (void)drawRect:(NSRect)dirty {
    BOOL on = self.state == NSControlStateValueOn;
    NSColor *color = on ? rgb(0x506df5) : rgb(0x555558);
    [[color colorWithAlphaComponent:self.enabled ? 1 : 0.45] setFill];
    [[NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:9.5 yRadius:9.5] fill];
    [[NSColor.whiteColor colorWithAlphaComponent:self.enabled ? 1 : 0.45] setFill];
    NSRect knob = NSMakeRect(on ? 17 : 2,2,19,15);
    [[NSBezierPath bezierPathWithRoundedRect:knob xRadius:7.5 yRadius:7.5] fill];
}
@end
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
    v.enabled = enabled && (!readOnly || action == 7 || action == 27 || action == 28 || (action >= 10 && action <= 15));
    [v setAccessibilityLabel:title];
}
static void hit(NSView *parent, NSString *title, uint32_t action) {
    NSButton *b = [NSButton buttonWithTitle:@"" target:nil action:NULL];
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
    settings = [[NSWindow alloc] initWithContentRect:NSMakeRect(0,0,756,594)
        styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable |
                  NSWindowStyleMaskResizable | NSWindowStyleMaskFullSizeContentView
        backing:NSBackingStoreBuffered defer:NO];
    settings.title = @"RAZ Guardian";
    settings.titleVisibility = NSWindowTitleHidden;
    settings.titlebarAppearsTransparent = YES;
    settings.movableByWindowBackground = YES;
    settings.releasedWhenClosed = NO;
    settings.contentMinSize = NSMakeSize(minimum,455);
    settings.contentMaxSize = NSMakeSize(1000,820);
    settings.backgroundColor = rgb(0x0e0e11);
    root = [[Flipped alloc] initWithFrame:settings.contentView.bounds];
    root.wantsLayer = YES;
    root.layer.backgroundColor = settings.backgroundColor.CGColor;
    settings.contentView = root;
    [settings center];
}
bool mk_visible(void) { return preview || settings.visible; }

void mk_begin(SLICE(title)) {
    NSString *next = STR(title);
    savedOffset = [next isEqual:page] ? NSMinY(scroll.contentView.bounds) : 0;
    page = next;
    root.subviews = @[];
    CGFloat w = NSWidth(root.bounds), h = NSHeight(root.bounds);
    NSView *surface = box(root, NSMakeRect(sidebar,8,w-sidebar-8,h-16),0x17171b,16);
    surface.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    border(surface,0x313137);
    CGFloat width = NSWidth(surface.bounds);
    label(surface,page,NSMakeRect(21,15,width-50,26),18,NSFontWeightSemibold,0xf3f3f5);
    box(surface,NSMakeRect(0,53,width,0.65),0x2e2e33,0);
    if (readOnly) {
        NSTextField *badge = label(surface,@"Read-only session",NSMakeRect(width-165,18,145,18),12,NSFontWeightMedium,0x94aeff);
        badge.alignment = NSTextAlignmentRight;
        badge.autoresizingMask = NSViewMinXMargin;
    }
    scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(1,54,width-2,h-79)];
    scroll.drawsBackground = NO;
    scroll.hasVerticalScroller = YES;
    scroll.scrollerStyle = NSScrollerStyleOverlay;
    scroll.autohidesScrollers = YES;
    scroll.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    [surface addSubview:scroll];
    panel = [[Flipped alloc] initWithFrame:NSMakeRect(0,0,scroll.contentSize.width,1)];
    panel.autoresizingMask = NSViewWidthSizable;
    scroll.documentView = panel;
    tabY = 111;
    y = 16;
    card = nil;

    NSView *brand = box(root,NSMakeRect(17,47,sidebar-26,42),0x0e0e11,0);
    brand.autoresizingMask = NSViewMaxXMargin;
    NSView *mark = box(brand,NSMakeRect(0,1,38,38),0x202743,12);
    border(mark,0x3a4979);
    symbol(mark,@"shield.lefthalf.filled",NSMakeRect(0,0,38,38),21,0x9ebaff);
    label(brand,@"RAZ",NSMakeRect(48,0,80,24),17,NSFontWeightBold,0xf5f6ff);
    label(brand,@"G U A R D I A N",NSMakeRect(49,23,102,15),9,NSFontWeightSemibold,0x92aaff);
    NSView *foot = box(root,NSMakeRect(15,h-52,sidebar-30,46),0x0e0e11,0);
    foot.autoresizingMask = NSViewMaxXMargin | NSViewMinYMargin;
    box(foot,NSMakeRect(0,0,sidebar-30,0.6),0x2e2e30,0);
    symbol(foot,@"lock.fill",NSMakeRect(1,15,15,16),10,0x868895);
    label(foot,@"Local only",NSMakeRect(21,15,70,16),11,NSFontWeightRegular,0x999aa6);
    label(foot,@"v2.0",NSMakeRect(sidebar-57,15,33,16),11,NSFontWeightMedium,0x858697);
}

void mk_tab(SLICE(icon), SLICE(title), uint32_t action, bool selected) {
    NSView *v = box(root,NSMakeRect(8,tabY,sidebar-16,33),selected?0x212844:0x0e0e11,7);
    v.autoresizingMask = NSViewMaxXMargin;
    symbol(v,STR(icon),NSMakeRect(8,6,20,21),14,selected?0x94aeff:0x909093);
    label(v,STR(title),NSMakeRect(33,8,116,19),13,selected?NSFontWeightMedium:NSFontWeightRegular,
        selected?0xf2f2f4:0xb2b2b5);
    hit(v,STR(title),action);
    tabY += 38;
}

void mk_group(SLICE(title)) {
    CGFloat width = NSWidth(panel.bounds)-40;
    if (titleLen) {
        label(panel,STR(title),NSMakeRect(34,y+15,width-32,19),13,NSFontWeightMedium,0xaaaaae);
        y += 37;
    }
    card = box(panel,NSMakeRect(20,y,width,0),0x212126,10);
    border(card,0x34343b);
}

void mk_row(SLICE(icon), SLICE(title), SLICE(note), SLICE(button), uint32_t action, uint32_t kind, bool enabled) {
    CGFloat w = NSWidth(card.bounds), top = NSHeight(card.bounds);
    NSString *s = STR(title), *help = STR(note);
    BOOL mode = kind == 4 || kind == 5;
    CGFloat right = 16;
    NSControl *control = nil;
    if (kind == 1 || kind == 2) {
        SwitchButton *sw = [[SwitchButton alloc] initWithFrame:NSMakeRect(0,0,38,19)];
        [sw setButtonType:NSButtonTypeSwitch];
        sw.title = @"";
        sw.bordered = NO;
        sw.state = kind == 2 ? NSControlStateValueOn : NSControlStateValueOff;
        control = sw;
    } else if (mode) {
        NSSegmentedControl *seg = [NSSegmentedControl segmentedControlWithLabels:@[@"Dictation", @"Standard F5"]
            trackingMode:NSSegmentSwitchTrackingSelectOne target:nil action:NULL];
        seg.selectedSegment = kind-4;
        seg.segmentStyle = NSSegmentStyleRounded;
        [seg sizeToFit];
        control = seg;
    } else if (kind == 3) {
        right += action ? 63 : 40;
    } else if (kind >= 9) {
        right += 106;
    } else if (buttonLen) {
        NSButton *b = [NSButton buttonWithTitle:STR(button) target:nil action:NULL];
        b.bezelStyle = NSBezelStylePush;
        [b sizeToFit];
        [b setFrameSize:NSMakeSize(MAX(NSWidth(b.frame),74),NSHeight(b.frame))];
        control = b;
    }
    if (control) right += NSWidth(control.frame);
    CGFloat textWidth = w - right - 49;
    NSFont *small = [NSFont systemFontOfSize:11.5];
    // Use the minimum window width to reserve wrapping space during resize.
    CGFloat lines = !noteLen ? 0 :
        ceil([help boundingRectWithSize:NSMakeSize(MAX(100,textWidth-(NSWidth(root.bounds)-minimum)-6),200)
              options:NSStringDrawingUsesLineFragmentOrigin attributes:@{NSFontAttributeName:small}].size.height / 15.);
    CGFloat height = noteLen ? 50+MAX(0,lines-1)*15 : 42;
    [card setFrameSize:NSMakeSize(w,top+height)];
    if (top) box(card,NSMakeRect(1,top,w-2,0.6),0x34343a,0);
    unsigned tint = kind >= 9 ? mk_accent(kind-9) : 0xa1a3b1;
    symbol(card,STR(icon),NSMakeRect(13,top+height/2-10,20,20),13,tint);
    label(card,s,NSMakeRect(39,top+(noteLen?10:13),textWidth,19),13,NSFontWeightMedium,0xf0f0f2).toolTip = s;
    if (noteLen) {
        NSTextField *f = label(card,help,NSMakeRect(39,top+28,textWidth,height-30),11.5,NSFontWeightRegular,0xababaf);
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
    if (kind == 3 || kind >= 9) {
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

void mk_finish(void) {
    [panel setFrameSize:NSMakeSize(scroll.contentSize.width,y+12)];
    [scroll.contentView scrollToPoint:NSMakePoint(0,MIN(savedOffset,MAX(0,y+12-scroll.contentSize.height)))];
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

// Decorative interference pattern. It has no audio input or idle timer.
@interface SignalRibbon : Flipped
@property uint32_t tone;
@end
@implementation SignalRibbon
- (void)drawRect:(NSRect)dirty {
    NSColor *ink = rgb(mk_accent(self.tone));
    NSGradient *wash = [[NSGradient alloc] initWithStartingColor:[ink colorWithAlphaComponent:.18]
                                                  endingColor:[ink colorWithAlphaComponent:0]];
    CGFloat w = NSWidth(self.bounds), h = NSHeight(self.bounds);
    [wash drawFromCenter:NSMakePoint(w*.62,h*.52) radius:0 toCenter:NSMakePoint(w*.62,h*.52) radius:w*.47 options:0];
    for (int j=0; j<22; j++) {
        CGFloat t = j/21.;
        NSBezierPath *line = [NSBezierPath bezierPath];
        double points[181];
        mk_ribbon(self.tone, j, points, 181);
        for (int i=0; i<=180; i++) {
            CGFloat x = i/180.;
            NSPoint p = NSMakePoint(w*x, h*.52+points[i]);
            if (!i) [line moveToPoint:p]; else [line lineToPoint:p];
        }
        line.lineWidth = j==0 || j==21 ? 1.2 : .7;
        [[ink colorWithAlphaComponent:.26 + .54*t] setStroke];
        [line stroke];
    }
}
@end

void mk_hero(SLICE(icon), SLICE(title), SLICE(note), uint32_t tone, SLICE(button), uint32_t action) {
    CGFloat w = NSWidth(panel.bounds)-40;
    NSView *hero = box(panel,NSMakeRect(20,y,w,112),0x1c1e26,15);
    hero.layer.masksToBounds = YES;
    unsigned tint = mk_accent(tone);
    hero.layer.borderWidth = .8;
    hero.layer.borderColor = [rgb(tint) colorWithAlphaComponent:.31].CGColor;
    SignalRibbon *ribbon = [[SignalRibbon alloc] initWithFrame:NSMakeRect(w-226,0,254,112)];
    ribbon.tone = tone;
    ribbon.autoresizingMask = NSViewMinXMargin;
    [hero addSubview:ribbon];
    symbol(hero,STR(icon),NSMakeRect(15,13,23,25),17,tint);
    label(hero,STR(title),NSMakeRect(45,11,w-240,29),21,NSFontWeightSemibold,tint);
    NSTextField *detail = label(hero,STR(note),NSMakeRect(18,42,w-246,31),12,NSFontWeightRegular,0xd0d1dc);
    detail.toolTip = STR(note);
    detail.lineBreakMode = NSLineBreakByWordWrapping;
    detail.maximumNumberOfLines = 2;
    detail.cell.wraps = YES;
    NSButton *b = [NSButton buttonWithTitle:STR(button) target:nil action:NULL];
    b.bezelStyle = NSBezelStylePush;
    b.bezelColor = rgb(0x425adc);
    [b sizeToFit];
    b.frame = NSMakeRect(12,71,MAX(94, NSWidth(b.frame)),NSHeight(b.frame));
    bindAction(b, action, STR(button), true);
    [hero addSubview:b];
    y += 112;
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

// A static miniature desktop behind the very same Island view as the HUD.
@interface Skyline : Flipped
@end
@implementation Skyline
- (void)drawRect:(NSRect)dirty {
    (void)dirty;
    CGFloat w = NSWidth(self.bounds), h = NSHeight(self.bounds);
    NSGradient *sky = [[NSGradient alloc] initWithColors:@[rgb(0x141434),rgb(0x4c589a),rgb(0xee9caa)]];
    [sky drawFromPoint:NSMakePoint(0,0) toPoint:NSMakePoint(0,h) options:0];
    for (int i=0;i<85;i++) {
        CGFloat x = (i*217+33)%503/503.*w, y0 = (i*i*17+31)%103;
        CGFloat r = i%5 ? 1 : 1.8;
        [[NSColor.whiteColor colorWithAlphaComponent:.32+.12*(i%5)] setFill];
        [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(x,y0,r,r)] fill];
    }
    for (int j=0;j<4;j++) {
        NSBezierPath *ridge = [NSBezierPath bezierPath];
        [ridge moveToPoint:NSMakePoint(0,h)];
        for (int i=0;i<=180;i++) {
            CGFloat u = i/180., v = u*7+j*2.1;
            CGFloat height = 70-13*j + 11*sin(1.4*v)+5*cos(3*v)+2*sin(7*v)+sin(17*v);
            [ridge lineToPoint:NSMakePoint(w*u,h-height*(.58+1.7*fabs(u-.5)))];
        }
        [ridge lineToPoint:NSMakePoint(w,h)];
        [ridge closePath];
        const unsigned shades[] = {0x665c94,0x3e4073,0x27284f,0x15172f};
        [rgb(shades[j]) setFill];
        [ridge fill];
    }
}
@end

@interface MotionTile : NSButton
@property uint32_t style;
@end
@implementation MotionTile
- (BOOL)isFlipped { return YES; }
- (void)drawRect:(NSRect)dirty {
    (void)dirty;
    BOOL selected = self.state == NSControlStateValueOn;
    CGFloat mid = NSMidX(self.bounds);
    NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds,1,1) xRadius:12 yRadius:12];
    [rgb(selected ? 0x222b4a : 0x212126) setFill];
    [path fill];
    [rgb(selected || self.highlighted ? 0x718fff : 0x37373e) setStroke];
    path.lineWidth = selected ? 1.5 : .8;
    [path stroke];
    drawGlyph(self.style,1,475,false,NSMakePoint(mid,32),rgb(selected ? 0x96b4ff : 0xb0b1c6));
    NSDictionary *attrs = @{NSFontAttributeName:[NSFont systemFontOfSize:13 weight:NSFontWeightMedium],
        NSForegroundColorAttributeName:rgb(selected ? 0xe0e9ff : 0xc8c8d1)};
    [self.title drawAtPoint:NSMakePoint(round(mid-[self.title sizeWithAttributes:attrs].width/2),59) withAttributes:attrs];
    if (selected) {
        [rgb(0x7292ff) setFill];
        [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(2*mid-24,10,14,14)] fill];
        [@"✓" drawAtPoint:NSMakePoint(2*mid-21,10) withAttributes:@{NSFontAttributeName:[NSFont boldSystemFontOfSize:10],NSForegroundColorAttributeName:NSColor.whiteColor}];
    }
}
@end

@interface StyleRow : Flipped
@end
@implementation StyleRow
- (void)resizeSubviewsWithOldSize:(NSSize)old {
    (void)old;
    CGFloat step = (NSWidth(self.bounds)+8)/3;
    int i = 0;
    for (NSView *tile in self.subviews) {
        tile.frame = NSMakeRect(round(i*step),0,round((i+1)*step)-round(i*step)-8,86);
        i++;
    }
}
@end

void mk_studio(SLICE(icon), SLICE(title), SLICE(note), uint32_t tone, uint32_t style) {
    CGFloat w = NSWidth(panel.bounds)-40;
    Skyline *sky = [[Skyline alloc] initWithFrame:NSMakeRect(20,y,w,152)];
    sky.wantsLayer = YES;
    sky.layer.cornerRadius = 14;
    sky.layer.masksToBounds = YES;
    sky.autoresizingMask = NSViewWidthSizable;
    [panel addSubview:sky];
    NSView *island = islandView(STR(icon),STR(title),STR(note),tone,style,32,182);
    [island setFrameOrigin:NSMakePoint(round((w-NSWidth(island.frame))/2),0)];
    island.autoresizingMask = NSViewMinXMargin | NSViewMaxXMargin;
    [sky addSubview:island];
    y += 152;
}

void mk_tile(SLICE(title), uint32_t style, bool selected, uint32_t action) {
    if (!style) {
        [card removeFromSuperview];
        card = [[StyleRow alloc] initWithFrame:NSMakeRect(20,y,NSWidth(panel.bounds)-40,86)];
        card.autoresizingMask = NSViewWidthSizable;
        [panel addSubview:card];
        y += 86;
    }
    MotionTile *tile = [[MotionTile alloc] initWithFrame:NSZeroRect];
    tile.bordered = NO;
    tile.title = STR(title);
    tile.style = style;
    tile.state = selected;
    NSString *name = selected ? [tile.title stringByAppendingString:@", selected"] : tile.title;
    bindAction(tile, action, name, true);
    [card addSubview:tile];
    [card resizeSubviewsWithOldSize:NSZeroSize];
}
