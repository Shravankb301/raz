#import "platform.h"
#import <QuartzCore/QuartzCore.h>

extern void mk_motion(uint32_t ms, bool reduced, uint32_t holdUntil, double *out, size_t count);
extern uint32_t mk_entry_ms(uint32_t tone);
extern uint32_t mk_end_ms(uint32_t tone, bool expanded);
extern double mk_action_opacity(uint32_t ms, bool reduced);
extern uint32_t mk_overlay_hold(uint32_t tone, bool expanded);

extern double mk_demo_level(uint32_t ms, uint32_t bar);
extern double mk_relay_expand(uint32_t ms, bool reduced);
extern double mk_relay_level(double db);
static BOOL hasActions(uint32_t tone) { return tone==4 || tone==5; }

@interface Island : NSView {
    CGFloat levels[7];
}
- (void)sampleMeter;
@property BOOL fromCapture, tutorial;
@property CGFloat previousWidth;
@property CGFloat inset, cutout;
@property (strong) NSTimer *meter;
@property uint32_t ms, tone;
@property BOOL reduced, pin, expanded, stay;
@property (copy) NSString *headline, *detail, *badge;
@property NSImage *icon;
@end

static CGFloat widthOf(NSString *text, NSFont *font) {
    return ceil([text sizeWithAttributes:@{NSFontAttributeName:font}].width);
}

static void line(NSString *text, NSFont *font, NSColor *color, CGFloat x, CGFloat cy, CGFloat limit) {
    NSMutableParagraphStyle *style = [NSMutableParagraphStyle new];
    style.lineBreakMode = NSLineBreakByTruncatingTail;
    CGFloat height = ceil(font.ascender-font.descender+font.leading);
    [text drawInRect:NSMakeRect(x,round(cy-height/2),limit,height+2)
      withAttributes:@{NSFontAttributeName:font,NSForegroundColorAttributeName:color,NSParagraphStyleAttributeName:style}];
}

static NSBezierPath *notch(CGFloat l, CGFloat r, CGFloat h) {
    NSBezierPath *shell = [NSBezierPath bezierPath];
    [shell moveToPoint:NSMakePoint(l-7,0)];
    [shell curveToPoint:NSMakePoint(l,7) controlPoint1:NSMakePoint(l-2,0) controlPoint2:NSMakePoint(l,2)];
    [shell lineToPoint:NSMakePoint(l,h-12)];
    [shell curveToPoint:NSMakePoint(l+12,h) controlPoint1:NSMakePoint(l,h-4) controlPoint2:NSMakePoint(l+4,h)];
    [shell lineToPoint:NSMakePoint(r-12,h)];
    [shell curveToPoint:NSMakePoint(r,h-12) controlPoint1:NSMakePoint(r-4,h) controlPoint2:NSMakePoint(r,h-4)];
    [shell lineToPoint:NSMakePoint(r,7)];
    [shell curveToPoint:NSMakePoint(r+7,0) controlPoint1:NSMakePoint(r,2) controlPoint2:NSMakePoint(r+2,0)];
    [shell closePath];
    return shell;
}

// The alert has a separate, tightly cropped hit area below the camera.
// The menu bar, transparent margins and other microphone HUDs stay click-through.
static const CGFloat actionWidth = 312, actionTop = 51;
NSView *relayActions(BOOL live) {
    NSView *row = [[NSView alloc] initWithFrame:NSMakeRect(0,0,actionWidth,28)];
    NSArray *titles = @[@"Edit", @"Save…", @"Copy"];
    NSInteger tags[] = {98,91,89};
    CGFloat width = (actionWidth-12)/3;
    CGFloat x = 0;
    for (unsigned i=0; i<titles.count; i++) {
        NSButton *button = [NSButton buttonWithTitle:titles[i] target:live ? NSApp.delegate : nil
            action:live ? NSSelectorFromString(@"control:") : NULL];
        button.tag = tags[i];
        button.controlSize = NSControlSizeSmall;
        button.font = [NSFont systemFontOfSize:12 weight:NSFontWeightMedium];
        button.frame = NSMakeRect(x,0,width,28);
        button.bezelStyle = NSBezelStyleRounded;
        if (i==2) button.bezelColor = NSColor.controlAccentColor;
        if (i==0) button.toolTip = @"Edit this transcript in Relay";
        if (!live) [button setAccessibilityElement:NO];
        [row addSubview:button];
        x += width+6;
    }
    return row;
}

static NSView *actions(BOOL live) {
    NSView *row = [[NSView alloc] initWithFrame:NSMakeRect(0,0,actionWidth,28)];
    NSArray *labels = @[@"Dismiss", @"Review", @"Mute inputs"];
    CGFloat widths[] = {80, 114, 106};
    CGFloat x = 0;
    for (unsigned i=0; i<3; ++i) {
        NSButton *button = [NSButton buttonWithTitle:labels[i] target:live ? NSApp.delegate : nil
                                            action:live ? NSSelectorFromString(@"control:") : NULL];
        button.tag = 42+i;
        button.controlSize = NSControlSizeSmall;
        button.font = [NSFont systemFontOfSize:12 weight:NSFontWeightMedium];
        button.frame = NSMakeRect(x,0,widths[i],28);
        button.bezelStyle = NSBezelStyleRounded;
        if (i==2) {
            button.bezelColor = NSColor.controlAccentColor;
            if (live) button.toolTip = @"Mute supported microphones once. System audio is unaffected.";
        }
        if (!live) [button setAccessibilityElement:NO];
        [row addSubview:button];
        x += widths[i]+6;
    }
    return row;
}

@implementation Island
- (void)sampleMeter {
    // Seven normalized levels only, owned by this recording's view.
    for (unsigned i=0;i<6;i++) levels[i] = levels[i+1];
    levels[6] = mk_relay_level(relayPower());
    self.needsDisplay = YES;
}
- (BOOL)isFlipped { return YES; }
- (void)drawRect:(NSRect)dirty {
    (void)dirty;
    double f[3];
    mk_motion(self.ms,self.reduced,mk_overlay_hold(self.tone,self.expanded),f,3);
    CGFloat mid = NSMidX(self.bounds), top = self.inset;
    CGFloat left = mid-self.cutout/2, right = mid+self.cutout/2;
    NSFont *font = [NSFont systemFontOfSize:13 weight:NSFontWeightMedium];
    NSColor *white = NSColor.whiteColor, *accent = rgb(mk_accent(self.tone));
    // Geometry is relative to the actual safe areas on either side of the camera.
    CGFloat labelWidth = widthOf(self.headline,font);
    CGFloat width = hasActions(self.tone) ? 340 : self.expanded ? MAX(326,self.cutout) : labelWidth+52;
    CGFloat bottom = hasActions(self.tone) ? 90 : self.expanded ? 50 : 34;
    CGFloat y = top ? 0 : 6;
    BOOL pin = self.pin && self.ms >= mk_overlay_hold(self.tone,self.expanded);
    CGFloat p = pin && self.reduced && !f[1] ? 0 : f[0], opacity = f[1];
    if (self.fromCapture && self.ms < mk_entry_ms(self.tone)) {
        CGFloat t = mk_relay_expand(self.ms,self.reduced);
        width = 326 + 14*t;
        bottom = 50 + 40*t;
        p = self.previousWidth + (1-self.previousWidth)*t;
        opacity = t;
        f[2] = 0;
    }
    CGFloat l = left-36*p, r = right+(labelWidth+26)*p;
    CGFloat height = top;
    if (self.expanded || !top) {
        CGFloat gap = top ? self.cutout : pin ? 128 : 60;
        CGFloat w = gap+(width-gap)*p;
        l = mid-w/2; r = mid+w/2;
        height += bottom*p;
    }
    if (pin) height += (top ? 21 : 27)*(1-p);
    if (height<1) return;
    NSBezierPath *shell = top ? notch(l,r,height) :
        [NSBezierPath bezierPathWithRoundedRect:NSMakeRect(l,y,r-l,height) xRadius:MIN(13,height/2) yRadius:MIN(13,height/2)];
    CGContextRef ctx = NSGraphicsContext.currentContext.CGContext;
    [NSGraphicsContext saveGraphicsState];
    if (self.reduced && !pin && !(self.fromCapture && self.ms < mk_entry_ms(self.tone))) CGContextSetAlpha(ctx,opacity);
    NSShadow *shade = [NSShadow new];
    shade.shadowOffset = NSMakeSize(0,-1);
    shade.shadowBlurRadius = 4;
    shade.shadowColor = [NSColor.blackColor colorWithAlphaComponent:.16*p];
    [shade set];
    [NSColor.blackColor setFill];
    [shell fill];
    [NSGraphicsContext restoreGraphicsState];
    [NSGraphicsContext saveGraphicsState];
    [shell addClip];
    if (pin && opacity<1) {
        NSFont *small = [NSFont systemFontOfSize:11 weight:NSFontWeightMedium];
        NSString *status = self.badge.length ? self.badge : self.headline;
        CGFloat w = widthOf(status,small);
        CGContextSetAlpha(ctx,1-opacity);
        line(status,small,self.tone==0 ? white : accent,mid-w/2,y+top+(top ? 9 : 13),w+2);
    }
    if (opacity>0) {
        CGContextSetAlpha(ctx,opacity);
        CGContextBeginTransparencyLayer(ctx,NULL);
        CGFloat cy = y+(top ? top/2 : 17);
        CGFloat ix = top ? left-17+f[2] : l+18;
        if (self.expanded) {
            ix = l+25;
            cy = y+top+25;
            CGFloat bw = self.badge.length ? widthOf(self.badge,font)+14 : 0;
            CGFloat room = r-l-64-bw;
            line(self.headline,[NSFont systemFontOfSize:13 weight:NSFontWeightSemibold],white,l+45,cy-8,room);
            line(self.detail,[NSFont systemFontOfSize:12],rgb(0xbababe),l+45,cy+9,room);
            if (bw) line(self.badge,font,self.tone==0 ? white : accent,r-bw-4,cy,bw);
        } else {
            line(self.headline,font,white,top ? right+10-f[2] : l+35,cy,labelWidth+2);
        }
        if (self.tone == 6 && !self.reduced) {
            [accent setFill];
            for (int i=-3;i<=3;i++) {
                CGFloat level = self.tutorial ? mk_demo_level(self.ms,i+3) : levels[i+3];
                CGFloat h = 3 + level*(17-abs(i)*2);
                [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(ix+4*i-1,cy-h/2,2,h) xRadius:1 yRadius:1] fill];
            }
        } else {
            NSSize sz = self.icon.size;
            [self.icon drawInRect:NSMakeRect(round(ix-sz.width/2),round(cy-sz.height/2),sz.width,sz.height)
                     fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:YES hints:nil];
        }
        CGContextEndTransparencyLayer(ctx);
    }
    [NSGraphicsContext restoreGraphicsState];
}
@end

// macOS normally constrains a titled window to the visible area below
// the menu bar. This non-interactive panel straddles its upper edge.
@interface OverlayPanel : NSPanel
@end
@implementation OverlayPanel
- (NSRect)constrainFrameRect:(NSRect)rect toScreen:(NSScreen *)screen {
    (void)screen;
    return rect;
}
@end
// Share the tutorial between the settings canvas and offline frame export.
static Island *tutorialIntro(Island *view) {
    Island *intro = (Island *)islandView(@"waveform",@"Listening",@"Release F5 to finish",@"Demo",6,YES,
                                         view.inset,view.cutout);
    intro.frame = view.frame;
    intro.tutorial = YES;
    intro.reduced = NO;
    intro.ms = 0;
    intro.autoresizingMask = view.autoresizingMask;
    view.fromCapture = YES;
    view.previousWidth = 1;
    return intro;
}

// A preview plays in the miniature display only, then rests open.
void playIsland(NSView *island) {
    Island *view = (Island *)island;
    uint32_t enter = mk_entry_ms(view.tone);
    if (preview) {
        if ([NSProcessInfo.processInfo.arguments containsObject:@"--frames"]) {
            NSRect original = view.frame;
            view.inset = 36;
            view.cutout = 182;
            [view setFrameSize:NSMakeSize(424,136)];
            view.reduced = NO;
            // Render the same open-to-review transition as a live hold.
            if (view.tone==5) {
                Island *intro = tutorialIntro(view);
                for (uint32_t ms=0;ms<1520;ms+=40) @autoreleasepool {
                    intro.ms = ms;
                    intro.needsDisplay = YES;
                    saveView(intro,[NSString stringWithFormat:@"wings-6-%04u",ms]);
                }
            }
            NSView *buttons = view.subviews.firstObject;
            NSPoint origin = buttons.frame.origin;
            [buttons setFrameOrigin:NSMakePoint((424-actionWidth)/2,view.inset+actionTop)];
            for (uint32_t ms=0; ms<=mk_end_ms(view.tone,view.expanded); ms+=40) @autoreleasepool {
                if (ms>enter && ms<=mk_overlay_hold(view.tone,view.expanded)) continue;
                buttons.alphaValue = mk_action_opacity(ms,false);
                view.ms = ms;
                view.needsDisplay = YES;
                saveView(view,[NSString stringWithFormat:@"wings-%u-%04u",view.tone,ms]);
            }
            view.fromCapture = NO;
            buttons.alphaValue = 1;
            [buttons setFrameOrigin:origin];
            view.inset = 34;
            view.cutout = 160;
            [view setFrame:original];
            view.ms = 475;
            view.needsDisplay = YES;
        }
        return;
    }
    if (view.reduced) return;
    Island *intro = view.tone==5 ? tutorialIntro(view) : nil;
    if (intro) {
        view.hidden = YES;
        [view.superview addSubview:intro];
    }
    if (hasActions(view.tone)) view.subviews.firstObject.alphaValue = 0;
    view.ms = 0;
    CFTimeInterval start = CACurrentMediaTime();
    __weak Island *weakView = view;
    [NSTimer scheduledTimerWithTimeInterval:1./60 repeats:YES block:^(NSTimer *tick) {
        Island *v = weakView;
        if (!v.window.visible) { [tick invalidate]; return; }
        uint32_t elapsed = (uint32_t)((CACurrentMediaTime()-start)*1000);
        if (intro) {
            if (elapsed<1520) {
                intro.ms = elapsed;
                intro.needsDisplay = YES;
                return;
            }
            if (v.hidden) {
                [intro removeFromSuperview];
                v.hidden = NO;
            }
            elapsed -= 1520;
        }
        v.ms = MIN(enter,elapsed);
        if (hasActions(v.tone)) v.subviews.firstObject.alphaValue = mk_action_opacity(v.ms,false);
        v.needsDisplay = YES;
        if (elapsed>=enter) [tick invalidate];
    }];
}

static NSPanel *hud, *actionPanel;
static void hideActions(void) {
    if (!actionPanel) return;
    [hud removeChildWindow:actionPanel];
    [actionPanel orderOut:nil];
    actionPanel = nil;
}
static void showActions(Island *view) {
    NSRect frame = NSMakeRect(NSMidX(hud.frame)-actionWidth/2,
        NSMaxY(hud.frame)-view.inset-(view.inset ? 0 : 6)-actionTop-28,actionWidth,28);
    actionPanel = [[OverlayPanel alloc] initWithContentRect:frame
        styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
        backing:NSBackingStoreBuffered defer:NO];
    actionPanel.opaque = NO;
    actionPanel.backgroundColor = NSColor.clearColor;
    actionPanel.hasShadow = NO;
    actionPanel.hidesOnDeactivate = NO;
    actionPanel.level = hud.level;
    actionPanel.collectionBehavior = hud.collectionBehavior;
    actionPanel.animationBehavior = NSWindowAnimationBehaviorNone;
    actionPanel.alphaValue = 0;
    actionPanel.ignoresMouseEvents = YES;
    actionPanel.contentView = view.tone==5 ? relayActions(YES) : actions(YES);
    [hud addChildWindow:actionPanel ordered:NSWindowAbove];
    [actionPanel orderFrontRegardless];
}

static NSTimer *timer;
static uint64_t sequence;
static void animate(Island *view, CFTimeInterval start, uint64_t stamp) {
    // Sleep through the still portion. No timers or display link at idle.
    timer = [NSTimer timerWithTimeInterval:1./60 repeats:YES block:^(NSTimer *tick) {
        if (stamp != sequence) { [tick invalidate]; return; }
        uint32_t ms = (uint32_t)((CACurrentMediaTime()-start)*1000);
        uint32_t end = mk_overlay_hold(view.tone,view.expanded);
        uint32_t enter = mk_entry_ms(view.tone);
        // Safety notices stay fully readable until Blood resolves them.
        if (view.stay && ms >= enter) {
            [tick invalidate];
            timer = nil;
            view.ms = enter;
            view.needsDisplay = YES;
            return;
        }
        if (ms >= mk_end_ms(view.tone,view.expanded)) {
            hideActions();
            [tick invalidate];
            timer = nil;
            if (view.pin) {
                view.ms = mk_end_ms(view.tone,view.expanded);
                view.needsDisplay = YES;
                sendEventToBlood(47,1); // compact pin settled
                return;
            }
            [hud orderOut:nil];
            hud.contentView = nil;
            hud = nil;
            sendEventToBlood(47,0);
            return;
        }
        view.ms = ms;
        view.needsDisplay = YES;
        if (hasActions(view.tone)) {
            double alpha = mk_action_opacity(ms,view.reduced);
            if (!actionPanel && alpha>0 && ms<end) showActions(view);
            actionPanel.alphaValue = alpha;
            actionPanel.ignoresMouseEvents = ms<enter || ms>=end;
        }
        if (ms >= enter && ms < end) {
            [tick invalidate];
            timer = nil;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(end-ms)*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
                if (stamp == sequence) animate(view, start, stamp);
            });
        }
    }];
    [NSRunLoop.mainRunLoop addTimer:timer forMode:NSRunLoopCommonModes];
}

NSView *islandView(NSString *icon, NSString *title, NSString *note, NSString *badge,
                   uint32_t tone, BOOL expanded, CGFloat top, CGFloat gap) {
    Island *view = [[Island alloc] initWithFrame:NSMakeRect(0,0,536,top+76)];
    view.inset = top;
    view.cutout = gap > 0 && gap <= 300 ? gap : 190;
    view.tone = tone;
    view.expanded = expanded;
    view.badge = badge;
    view.ms = 475;
    view.headline = title;
    view.detail = note;
    view.reduced = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
    NSImageSymbolConfiguration *config = [NSImageSymbolConfiguration configurationWithPointSize:expanded ? 16 : 14 weight:NSFontWeightMedium];
    config = [config configurationByApplyingConfiguration:[NSImageSymbolConfiguration configurationWithPaletteColors:@[tone==0 ? NSColor.whiteColor : rgb(mk_accent(tone))]]];
    view.icon = [[NSImage imageWithSystemSymbolName:icon accessibilityDescription:nil] imageWithSymbolConfiguration:config];
    if (hasActions(tone)) {
        [view setFrameSize:NSMakeSize(536,top+108)];
        NSView *row = tone==5 ? relayActions(NO) : actions(NO);
        row.autoresizingMask = NSViewMinXMargin | NSViewMaxXMargin;
        [row setFrameOrigin:NSMakePoint((536-actionWidth)/2,top+actionTop)];
        [view addSubview:row];
    }
    return view;
}

// Only the isolated preview harness observes these values.
unsigned previewWarnings;
bool previewPinned;
NSString *previewBadge, *previewHeadline, *previewDetail;
static void stopAnimation(void) {
    hideActions();
    ++sequence;
    [timer invalidate];
    timer = nil;
    [((Island *)hud.contentView).meter invalidate];
}

void mk_dismiss(void) {
    if (preview) previewPinned = false;
    stopAnimation();
    [hud orderOut:nil];
    hud = nil;
}

bool mk_clear_alert(void) {
    if (!hud || ((Island *)hud.contentView).tone != 4) return false;
    mk_dismiss();
    return true;
}

void mk_flash(SLICE(icon), SLICE(title), SLICE(note), SLICE(badge), uint32_t tone, bool expanded, bool pin, bool follow, bool stay) {
    NSScreen *screen = NSScreen.mainScreen ?: NSScreen.screens.firstObject;
    for (NSScreen *s in NSScreen.screens) {
        if (follow ? NSPointInRect(NSEvent.mouseLocation,s.frame) : s.safeAreaInsets.top > 0) { screen = s; break; }
    }
    if (!screen) { mk_dismiss(); return; }
    CGFloat top = preview ? 36 : screen.safeAreaInsets.top;
    CGFloat gap = preview ? 182 : NSWidth(screen.frame)-NSWidth(screen.auxiliaryTopLeftArea)-NSWidth(screen.auxiliaryTopRightArea);
    CGFloat center = NSMidX(screen.frame);
    if (!preview && top && gap>0 && gap<=300) center = NSMaxX(screen.auxiliaryTopLeftArea)+gap/2;
    CGFloat w = 536, h = top+(hasActions(tone) ? 108 : 76);
    Island *view = (Island *)islandView(STR(icon),STR(title),STR(note),STR(badge),tone,expanded,top,gap);
    if (tone == 5) {
        view.detail = relayTranscript() ?: @"";
        [view setAccessibilityLabel:STR(title)];
    }
    view.pin = pin;
    view.stay = stay;
    if (preview) {
        if (tone==4) previewWarnings++;
        previewPinned = pin;
        previewBadge = STR(badge);
        previewHeadline = STR(title);
        previewDetail = STR(note);
        if (tone==6 || tone==7) {
            view.ms = 475;
            saveView(view,[NSString stringWithFormat:@"notch-%u",tone]);
            return;
        }
        if (pin) {
            view.ms = mk_end_ms(view.tone,view.expanded);
            saveView(view,[NSString stringWithFormat:@"ghost-%u",tone]);
            return;
        }
        view.ms = 475;
        view.needsDisplay = YES;
        saveView(view,[NSString stringWithFormat:@"notch-%u",tone]);
        view.inset = 0;
        if (hasActions(tone)) [view.subviews.firstObject setFrameOrigin:NSMakePoint((536-actionWidth)/2,6+actionTop)];
        view.needsDisplay = YES;
        saveView(view,[NSString stringWithFormat:@"island-%u",tone]);
        return;
    }
    // Preserve the open shell across adjacent capture states. Only the
    // result needs more height for the route buttons.
    Island *previous = (Island *)hud.contentView;
    BOOL sameScreen = previous && hud.screen == screen;
    BOOL capture = sameScreen && (previous.tone==6 || previous.tone==7);
    // The room indicator must be readable on its first frame. Waiting for
    // the ordinary entrance fade can hide the entire pause on a short tap.
    BOOL roomStatus = pin && expanded && hasVirtualInput();
    BOOL continuing = (capture && (tone==6 || tone==7)) || (roomStatus && sameScreen);
    view.fromCapture = capture && tone==5;
    view.ms = continuing ? MIN(previous.ms,mk_entry_ms(tone)) : 0;
    if (roomStatus) view.ms = mk_entry_ms(tone);
    if (view.fromCapture) {
        double f[3];
        mk_motion(previous.ms,previous.reduced,mk_overlay_hold(previous.tone,true),f,3);
        view.previousWidth = f[0];
    }
    if (hasActions(tone)) view.subviews = @[];
    CGFloat bottom = NSMaxY(screen.frame)-h;
    NSRect rect = NSMakeRect(round(center-w/2),bottom,w,h);
    if (continuing || view.fromCapture) {
        stopAnimation();
        [hud setFrame:rect display:NO];
    } else {
        mk_dismiss();
        hud = [[OverlayPanel alloc] initWithContentRect:rect styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
                                          backing:NSBackingStoreBuffered defer:NO];
        hud.opaque = NO;
        hud.backgroundColor = NSColor.clearColor;
        hud.hasShadow = NO;
        hud.ignoresMouseEvents = YES;
        hud.hidesOnDeactivate = NO;
        hud.level = NSStatusWindowLevel+1;
        hud.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorFullScreenAuxiliary |
                                 NSWindowCollectionBehaviorIgnoresCycle | NSWindowCollectionBehaviorStationary;
        hud.animationBehavior = NSWindowAnimationBehaviorNone;
    }
    hud.contentView = view;
    [hud orderFrontRegardless];
    if (tone==6 && !view.reduced) {
        __weak Island *weakView = view;
        view.meter = [NSTimer scheduledTimerWithTimeInterval:1./20 repeats:YES block:^(NSTimer *tick) {
            Island *target = weakView;
            if (!target.window.visible) { [tick invalidate]; return; }
            [target sampleMeter];
        }];
    }
    animate(view, CACurrentMediaTime()-view.ms/1000., sequence);
}

NSString *visibleNotchTitle(void) {
    return hud.visible ? ((Island *)hud.contentView).headline : nil;
}
