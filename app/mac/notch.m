#import "platform.h"
#import <QuartzCore/QuartzCore.h>

extern void mk_motion(uint32_t ms, bool reduced, uint32_t tone, double *out, size_t count);
extern uint32_t mk_duration(void);

extern void mk_trace(uint32_t style, uint32_t line, uint32_t ms, bool reduced, double *xy, size_t count);
void drawGlyph(uint32_t style, uint32_t tone, uint32_t ms, bool reduced, NSPoint center, NSColor *ink) {
    CGFloat x = center.x, y = center.y;
    if (!style) {
        double f[13];
        mk_motion(ms, reduced, tone, f, 13);
        for (int i=0;i<10;i++) {
            CGFloat height = f[i+3];
            [[ink colorWithAlphaComponent:.6+.4*height/28.] setFill];
            [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(x-22+i*4.6,y-height/2,2.7,height) xRadius:1.35 yRadius:1.35] fill];
        }
        return;
    }
    BOOL orbit = style == 1;
    for (unsigned j=0; j<(orbit ? 3u : 11u); j++) {
        double xy[130];
        mk_trace(style, j, ms, reduced, xy, 130);
        NSBezierPath *path = [NSBezierPath bezierPath];
        [path moveToPoint:NSMakePoint(x+xy[0],y+xy[1])];
        for (int i=2;i<130;i+=2) [path lineToPoint:NSMakePoint(x+xy[i],y+xy[i+1])];
        path.lineWidth = orbit ? 1.15 : .9;
        [[ink colorWithAlphaComponent:orbit ? .78 : .28+.065*j] setStroke];
        [path stroke];
        if (orbit) {
            [ink setFill];
            [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(x+xy[0]-2,y+xy[1]-2,4,4)] fill];
        }
    }
    if (orbit) {
        [ink setFill];
        [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(x-2.5,y-2.5,5,5)] fill];
    }
}

@interface Island : NSView
@property CGFloat inset, cutout;
@property uint32_t ms, tone, style;
@property BOOL reduced;
@property (copy) NSString *headline, *detail;
@property NSImage *icon;
@end

static void textLine(NSString *line, NSRect frame, CGFloat size, CGFloat weight, NSColor *color) {
    NSMutableParagraphStyle *style = [NSMutableParagraphStyle new];
    style.lineBreakMode = NSLineBreakByTruncatingTail;
    [line drawInRect:frame withAttributes:@{NSFontAttributeName:[NSFont systemFontOfSize:size weight:weight],
        NSForegroundColorAttributeName:color, NSParagraphStyleAttributeName:style}];
}

@implementation Island
- (BOOL)isFlipped { return YES; }
- (void)drawRect:(NSRect)dirty {
    (void)dirty;
    double f[13] = {0};
    mk_motion(self.ms, self.reduced, self.tone, f, 13);
    CGFloat center = NSMidX(self.bounds), m = self.inset;
    CGFloat start = m ? self.cutout : 90;
    CGFloat width = start + (368-start)*f[0];
    CGFloat l = center-width/2, r = center+width/2;
    CGFloat y = m ? 0 : 8, h = m+64*f[0];
    if (h < 2) return;
    CGFloat radius = MIN(21,h/2);
    NSBezierPath *shell = [NSBezierPath bezierPath];
    if (m) {
        // Concave shoulders join the menu bar around the hardware cutout.
        [shell moveToPoint:NSMakePoint(l-11,0)];
        [shell curveToPoint:NSMakePoint(l,11) controlPoint1:NSMakePoint(l-4,0) controlPoint2:NSMakePoint(l,4)];
        [shell lineToPoint:NSMakePoint(l,h-radius)];
        [shell curveToPoint:NSMakePoint(l+radius,h) controlPoint1:NSMakePoint(l,h-5) controlPoint2:NSMakePoint(l+5,h)];
        [shell lineToPoint:NSMakePoint(r-radius,h)];
        [shell curveToPoint:NSMakePoint(r,h-radius) controlPoint1:NSMakePoint(r-5,h) controlPoint2:NSMakePoint(r,h-5)];
        [shell lineToPoint:NSMakePoint(r,11)];
        [shell curveToPoint:NSMakePoint(r+11,0) controlPoint1:NSMakePoint(r,4) controlPoint2:NSMakePoint(r+4,0)];
        [shell closePath];
    } else {
        shell = [NSBezierPath bezierPathWithRoundedRect:NSMakeRect(l,y,width,h) xRadius:radius yRadius:radius];
    }
    NSColor *ink = rgb(mk_accent(self.tone));
    if (self.reduced) CGContextSetAlpha(NSGraphicsContext.currentContext.CGContext, f[1]);
    [NSGraphicsContext saveGraphicsState];
    NSShadow *shadow = [NSShadow new];
    shadow.shadowOffset = NSMakeSize(0,-3);
    shadow.shadowBlurRadius = 9;
    shadow.shadowColor = [NSColor.blackColor colorWithAlphaComponent:.42];
    [shadow set];
    [NSColor.blackColor setFill];
    [shell fill];
    [NSGraphicsContext restoreGraphicsState];
    [NSGraphicsContext saveGraphicsState];
    [shell addClip];
    CGFloat cy = y+m+32;
    NSGradient *bloom = [[NSGradient alloc] initWithStartingColor:[ink colorWithAlphaComponent:.35]
                                                     endingColor:[ink colorWithAlphaComponent:0]];
    CGContextSetAlpha(NSGraphicsContext.currentContext.CGContext, f[1]);
    [bloom drawFromCenter:NSMakePoint(l+36,cy) radius:0 toCenter:NSMakePoint(l+36,cy) radius:70 options:0];
    [bloom drawFromCenter:NSMakePoint(r-43,cy+37) radius:0 toCenter:NSMakePoint(r-43,cy+37) radius:88 options:0];

    if (m && width > self.cutout+70) {
        for (int sign=-1; sign<=1; sign+=2) {
            CGFloat x = center + sign*(self.cutout/2+13);
            [[ink colorWithAlphaComponent:.85] setFill];
            [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(x-2,m*.5-2,4,4)] fill];
            [[ink colorWithAlphaComponent:.25] setFill];
            [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(sign<0 ? x-32 : x+8,m*.5-1,24,2) xRadius:1 yRadius:1] fill];
        }
    }
    CGFloat rad = 15 + 19*f[2];
    NSBezierPath *pulse = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(l+33-rad,cy-rad,2*rad,2*rad)];
    [[ink colorWithAlphaComponent:.8*(1-f[2])] setStroke];
    [pulse stroke];
    [[ink colorWithAlphaComponent:.17] setFill];
    [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(l+15,cy-18,36,36)] fill];
    NSSize size = self.icon.size;
    [self.icon drawInRect:NSMakeRect(l+33-size.width*.5,cy-size.height*.5,size.width,size.height)
                 fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:f[1] respectFlipped:YES hints:nil];
    textLine(self.headline,NSMakeRect(l+63,cy-19,215,21),15,NSFontWeightSemibold,ink);
    textLine(self.detail,NSMakeRect(l+63,cy+2,227,18),11.5,NSFontWeightMedium,rgb(0xd2d2db));
    drawGlyph(self.style, self.tone, self.ms, self.reduced, NSMakePoint(r-41,cy), ink);
    [NSGraphicsContext restoreGraphicsState];
    [[ink colorWithAlphaComponent:.38*f[1]] setStroke];
    shell.lineWidth = .85;
    [shell stroke];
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
static NSPanel *hud;
static NSTimer *timer;
static uint64_t sequence;
static void animate(Island *view, CFTimeInterval start, uint64_t stamp) {
    // Sleep through the still portion. No timers or display link at idle.
    timer = [NSTimer timerWithTimeInterval:1./60 repeats:YES block:^(NSTimer *tick) {
        if (stamp != sequence) { [tick invalidate]; return; }
        uint32_t ms = (uint32_t)((CACurrentMediaTime()-start)*1000);
        if (ms >= mk_duration()) {
            [tick invalidate];
            timer = nil;
            [hud orderOut:nil];
            hud.contentView = nil;
            hud = nil;
            return;
        }
        view.ms = ms;
        view.needsDisplay = YES;
        if (ms >= 920 && ms < 1490) {
            [tick invalidate];
            timer = nil;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(1490-ms)*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
                if (stamp == sequence) animate(view, start, stamp);
            });
        }
    }];
    [NSRunLoop.mainRunLoop addTimer:timer forMode:NSRunLoopCommonModes];
}

NSView *islandView(NSString *icon, NSString *title, NSString *note, uint32_t tone,
                   uint32_t style, CGFloat top, CGFloat gap) {
    Island *view = [[Island alloc] initWithFrame:NSMakeRect(0,0,424,top+100)];
    view.inset = top;
    view.cutout = gap > 0 && gap < 310 ? gap : 190;
    view.tone = tone;
    view.style = style;
    view.ms = 475;
    view.headline = title;
    view.detail = note;
    view.reduced = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
    NSImageSymbolConfiguration *config = [NSImageSymbolConfiguration configurationWithPointSize:17 weight:NSFontWeightSemibold];
    config = [config configurationByApplyingConfiguration:[NSImageSymbolConfiguration configurationWithPaletteColors:@[rgb(mk_accent(tone))]]];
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

void mk_flash(SLICE(icon), SLICE(title), SLICE(note), uint32_t tone, uint32_t style) {
    NSScreen *screen = NSScreen.mainScreen ?: NSScreen.screens.firstObject;
    for (NSScreen *s in NSScreen.screens) {
        if (s.safeAreaInsets.top > 0) { screen = s; break; }
    }
    if (!screen) return;
    CGFloat top = preview ? 36 : screen.safeAreaInsets.top;
    CGFloat gap = preview ? 182 : NSWidth(screen.frame)-NSWidth(screen.auxiliaryTopLeftArea)-NSWidth(screen.auxiliaryTopRightArea);
    CGFloat w = 424, h = top+100;
    Island *view = (Island *)islandView(STR(icon),STR(title),STR(note),tone,style,top,gap);
    if (preview) {
        BOOL showcase = (!style && tone == 1) || (style == 1 && tone == 0) || (style == 2 && tone == 3);
        if (showcase && [NSProcessInfo.processInfo.arguments containsObject:@"--frames"]) {
            // Exercise the actual motion curve and drawing code offscreen.
            view.reduced = NO;
            for (uint32_t ms=0; ms<mk_duration(); ms+=40) @autoreleasepool {
                view.ms = ms;
                view.needsDisplay = YES;
                saveView(view,[NSString stringWithFormat:@"frame-%u-%04u",style,ms]);
            }
        }
        view.ms = 475;
        view.needsDisplay = YES;
        if (style) {
            saveView(view,[NSString stringWithFormat:@"style-%u",style]);
            return;
        }
        saveView(view,[NSString stringWithFormat:@"notch-%u",tone]);
        view.inset = 0;
        view.needsDisplay = YES;
        saveView(view,[NSString stringWithFormat:@"island-%u",tone]);
        return;
    }
    view.ms = 0;
    mk_dismiss();
    NSRect rect = NSMakeRect(round(NSMidX(screen.frame)-w/2),NSMaxY(screen.frame)-h,w,h);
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
