// Build-time vector artwork, independent of the running application.
#import <AppKit/AppKit.h>

static NSBezierPath *pill(NSRect r, CGFloat radius) {
    return [NSBezierPath bezierPathWithRoundedRect:r xRadius:radius yRadius:radius];
}
static NSColor *color(CGFloat r, CGFloat g, CGFloat b) {
    return [NSColor colorWithSRGBRed:r green:g blue:b alpha:1];
}
static void drawIcon(void) {
    NSBezierPath *base = pill(NSMakeRect(90,86,844,844),198);
    NSGradient *body = [[NSGradient alloc] initWithStartingColor:color(.18,.20,.29)
        endingColor:color(.045,.05,.08)];
    [body drawInBezierPath:base angle:-90];
    [color(.28,.31,.42) setStroke];
    base.lineWidth = 7;
    [base stroke];
    NSBezierPath *inner = pill(NSMakeRect(151,175,722,701),152);
    inner.lineWidth = 5;
    [color(.32,.37,.51) setStroke];
    [inner stroke];
    NSBezierPath *capsule = pill(NSMakeRect(399,418,226,368),113);
    NSGradient *blue = [[NSGradient alloc] initWithStartingColor:color(.68,.82,1)
        endingColor:color(.34,.46,1)];
    [blue drawInBezierPath:capsule angle:-75];
    NSBezierPath *stem = [NSBezierPath bezierPath];
    [stem moveToPoint:NSMakePoint(322,531)];
    [stem appendBezierPathWithArcWithCenter:NSMakePoint(512,531) radius:190 startAngle:180 endAngle:360];
    [stem moveToPoint:NSMakePoint(512,341)];
    [stem lineToPoint:NSMakePoint(512,254)];
    [stem moveToPoint:NSMakePoint(439,254)];
    [stem lineToPoint:NSMakePoint(585,254)];
    stem.lineWidth = 47;
    stem.lineCapStyle = NSLineCapStyleRound;
    [color(.65,.77,1) setStroke];
    [stem stroke];
}
int main(void) {
    for (NSNumber *n in @[@16,@32,@128,@256,@512]) {
        for (int scale = 1; scale <= 2; scale++) @autoreleasepool {
            int side = n.intValue * scale;
            NSBitmapImageRep *bitmap = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                pixelsWide:side pixelsHigh:side bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES
                isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
            NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithBitmapImageRep:bitmap];
            NSAffineTransform *t = [NSAffineTransform transform];
            [t scaleBy:side / 1024.];
            [t concat];
            drawIcon();
            NSString *file = [NSString stringWithFormat:@".build/RAZ.iconset/icon_%@x%@%@.png",n,n,scale==2?@"@2x":@""];
            if (![[bitmap representationUsingType:NSBitmapImageFileTypePNG properties:@{}]
                writeToFile:file atomically:YES]) return 1;
            NSGraphicsContext.currentContext = nil;
        }
    }
    return 0;
}
