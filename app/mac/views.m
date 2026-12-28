#import "platform.h"
#import <QuartzCore/QuartzCore.h>

@interface Flipped : NSView
@end
@implementation Flipped
- (BOOL)isFlipped { return YES; }
@end

static NSView *root, *panel, *card;
static CGFloat y, tabY;
static const CGFloat sidebar = 166;
static NSColor *rgb(unsigned c) {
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
    v.enabled = enabled && (!readOnly || action == 7 || (action >= 10 && action <= 12));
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

void createSettings(void) {
    settings = [[NSWindow alloc] initWithContentRect:NSMakeRect(0,0,704,474)
        styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable |
                  NSWindowStyleMaskResizable | NSWindowStyleMaskFullSizeContentView
        backing:NSBackingStoreBuffered defer:NO];
    settings.title = @"RAZ";
    settings.titleVisibility = NSWindowTitleHidden;
    settings.titlebarAppearsTransparent = YES;
    settings.movableByWindowBackground = YES;
    settings.releasedWhenClosed = NO;
    settings.contentMinSize = NSMakeSize(680,474);
    settings.contentMaxSize = NSMakeSize(980,760);
    settings.backgroundColor = rgb(0x0a0a0b);
    root = [[Flipped alloc] initWithFrame:settings.contentView.bounds];
    root.wantsLayer = YES;
    root.layer.backgroundColor = rgb(0x0a0a0b).CGColor;
    settings.contentView = root;
    [settings center];
}
bool mk_visible(void) { return preview || settings.visible; }

void mk_begin(SLICE(title)) {
    root.subviews = @[];
    CGFloat w = root.bounds.size.width, h = root.bounds.size.height;
    panel = box(root, NSMakeRect(sidebar,8,w-sidebar-8,h-16),0x161617,13);
    panel.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    border(panel,0x2d2d2f);
    label(panel,STR(title),NSMakeRect(19,15,w-sidebar-50,24),17,NSFontWeightSemibold,0xf3f3f5);
    box(panel,NSMakeRect(0,51,panel.bounds.size.width,0.6),0x2a2a2b,0);
    if (readOnly) {
        NSTextField *badge = label(panel,@"Read-only session",NSMakeRect(NSWidth(panel.bounds)-165,18,145,18),12,NSFontWeightMedium,0x94aeff);
        badge.alignment = NSTextAlignmentRight;
        badge.autoresizingMask = NSViewMinXMargin;
    }
    tabY = 51;
    y = 68;
    card = nil;

    NSView *foot = box(root,NSMakeRect(12,h-65,sidebar-24,63),0x0a0a0b,0);
    foot.autoresizingMask = NSViewMaxXMargin | NSViewMinYMargin;
    box(foot,NSMakeRect(0,0,sidebar-24,0.6),0x2e2e30,0);
    NSView *tile = box(foot,NSMakeRect(4,14,34,34),0x1c2030,9);
    border(tile,0x394266);
    symbol(tile,@"mic.fill",NSMakeRect(0,0,34,34),19,0x96afff);
    label(foot,@"RAZ",NSMakeRect(46,14,90,18),13,NSFontWeightMedium,0xe7e7ea);
    label(foot,@"Version 1.0",NSMakeRect(46,32,90,16),11,NSFontWeightRegular,0x969698);
}

void mk_tab(SLICE(icon), SLICE(title), uint32_t action, bool selected) {
    NSView *v = box(root,NSMakeRect(8,tabY,sidebar-16,33),selected?0x232325:0x0a0a0b,7);
    v.autoresizingMask = NSViewMaxXMargin;
    symbol(v,STR(icon),NSMakeRect(8,6,20,21),14,selected?0x94aeff:0x909093);
    label(v,STR(title),NSMakeRect(33,8,116,19),13,selected?NSFontWeightMedium:NSFontWeightRegular,
        selected?0xf2f2f4:0xb2b2b5);
    hit(v,STR(title),action);
    tabY += 35;
}

void mk_group(SLICE(title)) {
    CGFloat width = NSWidth(panel.bounds)-40;
    if (titleLen) {
        label(panel,STR(title),NSMakeRect(34,y+15,width-32,19),13,NSFontWeightMedium,0xaaaaae);
        y += 37;
    }
    card = box(panel,NSMakeRect(20,y,width,0),0x1e1e20,10);
    border(card,0x323234);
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
    } else if (kind == 6) {
        right += w - 170;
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
        ceil([help boundingRectWithSize:NSMakeSize(MAX(100,textWidth-(NSWidth(root.bounds)-680)-6),200)
              options:NSStringDrawingUsesLineFragmentOrigin attributes:@{NSFontAttributeName:small}].size.height / 15.);
    CGFloat height = noteLen ? 54+MAX(0,lines-1)*15 : 44;
    [card setFrameSize:NSMakeSize(w,top+height)];
    if (top) box(card,NSMakeRect(1,top,w-2,0.6),0x303032,0);
    unsigned tint = kind == 7 ? 0x56d58a : kind == 8 ? 0xffb66d : 0x96969b;
    symbol(card,STR(icon),NSMakeRect(13,top+height/2-10,20,20),13,tint);
    label(card,s,NSMakeRect(39,top+(noteLen?10:13),textWidth,19),13,NSFontWeightRegular,0xf0f0f2);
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
    if (kind == 3 || kind == 6) {
        NSView *row = box(card,NSMakeRect(w-right,top,right-5,height),0x1e1e20,0);
        row.layer.backgroundColor = NSColor.clearColor.CGColor;
        row.autoresizingMask = NSViewMinXMargin;
        if (kind == 3) {
            NSView *base = box(row,NSMakeRect(0,height/2-13,40,28),0x2d2d31,6);
            NSView *cap = box(base,NSMakeRect(0,0,40,25),0x414144,6);
            border(cap,0x5a5a5d);
            NSTextField *key = label(cap,STR(button),NSMakeRect(0,5,40,18),12,NSFontWeightMedium,0xf1f1f4);
            key.alignment = NSTextAlignmentCenter;
        } else {
            NSTextField *f = label(row,deviceName,NSMakeRect(0,height/2-9,right-34,20),13,NSFontWeightRegular,0xececef);
            f.alignment = NSTextAlignmentRight;
            f.toolTip = deviceName;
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
    CGFloat minHeight = MAX(474,y+36);
    settings.contentMinSize = NSMakeSize(680,minHeight);
    if (NSHeight(root.bounds) < minHeight)
        [settings setContentSize:NSMakeSize(NSWidth(root.bounds),minHeight)];
}

void snapshot(NSString *name) {
    [root layoutSubtreeIfNeeded];
    NSBitmapImageRep *rep = [root bitmapImageRepForCachingDisplayInRect:root.bounds];
    [root cacheDisplayInRect:root.bounds toBitmapImageRep:rep];
    NSData *data = [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    if (![data writeToFile:[name stringByAppendingString:@".png"] atomically:YES]) abort();
}
