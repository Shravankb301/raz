#import <AppKit/AppKit.h>

static NSData *renderIcon(NSImage *artwork, NSInteger side) {
    NSBitmapImageRep *bitmap = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
        pixelsWide:side pixelsHigh:side bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES
        isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
    NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithBitmapImageRep:bitmap];
    NSGraphicsContext.currentContext.imageInterpolation = NSImageInterpolationHigh;

    // Keep the macOS tile and transparent margins consistent at every resolution.
    CGFloat scale = side / 1024.0;
    NSRect tile = NSMakeRect(90 * scale, 86 * scale, 844 * scale, 844 * scale);
    CGFloat radius = 198 * scale;
    [[NSBezierPath bezierPathWithRoundedRect:tile xRadius:radius yRadius:radius] addClip];
    [artwork drawInRect:tile];
    NSGraphicsContext.currentContext = nil;
    return [bitmap representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
}

int main(void) {
    @autoreleasepool {
        NSImage *artwork = [[NSImage alloc] initWithContentsOfFile:@"Resources/RAZ.png"];
        if (!artwork.isValid) {
            NSLog(@"Could not load Resources/RAZ.png");
            return 1;
        }
        for (NSNumber *size in @[@16, @32, @128, @256, @512]) {
            for (int scale = 1; scale <= 2; scale++) {
                NSString *file = [NSString stringWithFormat:@".build/RAZ.iconset/icon_%@x%@%@.png",
                                  size, size, scale == 2 ? @"@2x" : @""];
                NSData *png = renderIcon(artwork, size.integerValue * scale);
                if (![png writeToFile:file atomically:YES]) {
                    NSLog(@"Could not write %@", file);
                    return 1;
                }
            }
        }
    }
    return 0;
}
