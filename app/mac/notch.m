#import "platform.h"
#import <QuartzCore/QuartzCore.h>

extern void mk_motion(uint32_t ms, bool reduced, uint32_t holdUntil, double *out, size_t count);
extern uint32_t mk_duration(bool expanded);
extern uint32_t mk_hold_end(bool expanded);

@interface Island : NSView
@property CGFloat inset, cutout;
@property uint32_t ms, tone;
@property BOOL reduced, pin, expanded;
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

@implementation Island
- (BOOL)isFlipped { return YES; }
- (void)drawRect:(NSRect)dirty {
    (void)dirty;
    double f[3];
    mk_motion(self.ms,self.reduced,mk_hold_end(self.expanded),f,3);
    CGFloat mid = NSMidX(self.bounds), top = self.inset;
    CGFloat left = mid-self.cutout/2, right = mid+self.cutout/2;
    NSFont *font = [NSFont systemFontOfSize:13 weight:NSFontWeightMedium];
    NSColor *white = NSColor.whiteColor, *accent = rgb(mk_accent(self.tone));
    // Geometry is relative to the actual safe areas on either side of the camera.
    CGFloat labelWidth = widthOf(self.headline,font);
    CGFloat width = self.expanded ? MAX(326,self.cutout) : labelWidth+52;
    CGFloat bottom = self.expanded ? 50 : 34;
    CGFloat y = top ? 0 : 6;
    BOOL pin = self.pin && self.ms >= mk_hold_end(self.expanded);
    CGFloat p = pin && self.reduced && !f[1] ? 0 : f[0], opacity = f[1];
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
    if (self.reduced && !pin) CGContextSetAlpha(ctx,opacity);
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
        NSSize sz = self.icon.size;
        [self.icon drawInRect:NSMakeRect(round(ix-sz.width/2),round(cy-sz.height/2),sz.width,sz.height)
                     fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:YES hints:nil];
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
// A preview plays in the miniature display only, then rests open.
void playIsland(NSView *island) {
    Island *view = (Island *)island;
    if (preview) {
        if ([NSProcessInfo.processInfo.arguments containsObject:@"--frames"]) {
            NSRect original = view.frame;
            view.inset = 36;
            view.cutout = 182;
            [view setFrameSize:NSMakeSize(424,136)];
            view.reduced = NO;
            for (uint32_t ms=0; ms<=mk_duration(view.expanded); ms+=40) @autoreleasepool {
                if (ms>240 && ms<=mk_hold_end(view.expanded)) continue;
                view.ms = ms;
                view.needsDisplay = YES;
                saveView(view,[NSString stringWithFormat:@"wings-%u-%04u",view.tone,ms]);
            }
            view.inset = 34;
            view.cutout = 160;
            [view setFrame:original];
            view.ms = 475;
            view.needsDisplay = YES;
        }
        return;
    }
    if (view.reduced) return;
    view.ms = 0;
    CFTimeInterval start = CACurrentMediaTime();
    __weak Island *weakView = view;
    [NSTimer scheduledTimerWithTimeInterval:1./60 repeats:YES block:^(NSTimer *tick) {
        Island *v = weakView;
        if (!v.window.visible) { [tick invalidate]; return; }
        uint32_t elapsed = (uint32_t)((CACurrentMediaTime()-start)*1000);
        v.ms = MIN(240u,elapsed);
        v.needsDisplay = YES;
        if (elapsed>=240) [tick invalidate];
    }];
}

static NSPanel *hud;
static NSTimer *timer;
static uint64_t sequence;
static void animate(Island *view, CFTimeInterval start, uint64_t stamp) {
    // Sleep through the still portion. No timers or display link at idle.
    timer = [NSTimer timerWithTimeInterval:1./60 repeats:YES block:^(NSTimer *tick) {
        if (stamp != sequence) { [tick invalidate]; return; }
        uint32_t ms = (uint32_t)((CACurrentMediaTime()-start)*1000);
        if (ms >= mk_duration(view.expanded)) {
            [tick invalidate];
            timer = nil;
            if (view.pin) {
                view.ms = mk_duration(view.expanded);
                view.needsDisplay = YES;
                return;
            }
            [hud orderOut:nil];
            hud.contentView = nil;
            hud = nil;
            return;
        }
        view.ms = ms;
        view.needsDisplay = YES;
        uint32_t end = mk_hold_end(view.expanded);
        if (ms >= 240 && ms < end) {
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
    return view;
}

void mk_dismiss(void) {
    ++sequence;
    [timer invalidate];
    timer = nil;
    [hud orderOut:nil];
    hud = nil;
}

void mk_flash(SLICE(icon), SLICE(title), SLICE(note), SLICE(badge), uint32_t tone, bool expanded, bool pin, bool follow) {
    NSScreen *screen = NSScreen.mainScreen ?: NSScreen.screens.firstObject;
    for (NSScreen *s in NSScreen.screens) {
        if (follow ? NSPointInRect(NSEvent.mouseLocation,s.frame) : s.safeAreaInsets.top > 0) { screen = s; break; }
    }
    if (!screen) { mk_dismiss(); return; }
    CGFloat top = preview ? 36 : screen.safeAreaInsets.top;
    CGFloat gap = preview ? 182 : NSWidth(screen.frame)-NSWidth(screen.auxiliaryTopLeftArea)-NSWidth(screen.auxiliaryTopRightArea);
    CGFloat center = NSMidX(screen.frame);
    if (!preview && top && gap>0 && gap<=300) center = NSMaxX(screen.auxiliaryTopLeftArea)+gap/2;
    CGFloat w = 536, h = top+76;
    Island *view = (Island *)islandView(STR(icon),STR(title),STR(note),STR(badge),tone,expanded,top,gap);
    view.pin = pin;
    if (preview) {
        if (pin) {
            view.ms = mk_duration(view.expanded);
            saveView(view,[NSString stringWithFormat:@"ghost-%u",tone]);
            return;
        }
        view.ms = 475;
        view.needsDisplay = YES;
        saveView(view,[NSString stringWithFormat:@"notch-%u",tone]);
        view.inset = 0;
        view.needsDisplay = YES;
        saveView(view,[NSString stringWithFormat:@"island-%u",tone]);
        return;
    }
    view.ms = 0;
    mk_dismiss();
    NSRect rect = NSMakeRect(round(center-w/2),NSMaxY(screen.frame)-h,w,h);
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
    hud.contentView = view;
    [hud orderFrontRegardless];
    animate(view, CACurrentMediaTime(), sequence);
}
