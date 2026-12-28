// Offline demo only. Composite the simulated hardware cutout underneath
// the real HUD frames and encode them with the system GIF writer.
#import <AppKit/AppKit.h>
#import <ImageIO/ImageIO.h>
int main(void) {
    @autoreleasepool {
        NSURL *file = [NSURL fileURLWithPath:@"guardian.gif"];
        CGImageDestinationRef out = CGImageDestinationCreateWithURL((__bridge CFURLRef)file, CFSTR("com.compuserve.gif"),88,NULL);
        if (!out) return 1;
        CGImageDestinationSetProperties(out, (__bridge CFDictionaryRef)@{
            (id)kCGImagePropertyGIFDictionary:@{(id)kCGImagePropertyGIFLoopCount:@0}
        });
        for (int tone=1; tone>=0; tone--) {
            for (int ms=0; ms<1750; ms+=40) @autoreleasepool {
                NSString *path = [NSString stringWithFormat:@"frame-%d-%04d.png",tone,ms];
                NSImage *image = [[NSImage alloc] initWithContentsOfFile:path];
                if (!image) abort();
                NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                    pixelsWide:848 pixelsHigh:272 bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES
                    isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
                NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithBitmapImageRep:rep];
                NSRect area = NSMakeRect(0,0,848,272);
                NSGradient *bg = [[NSGradient alloc] initWithStartingColor:[NSColor colorWithSRGBRed:.095 green:.13 blue:.27 alpha:1]
                    endingColor:[NSColor colorWithSRGBRed:.32 green:.38 blue:.65 alpha:1]];
                [bg drawInRect:area angle:22];
                [[NSColor.whiteColor colorWithAlphaComponent:.08] setFill];
                NSRectFillUsingOperation(NSMakeRect(0,200,848,72),NSCompositingOperationSourceOver);
                [NSColor.blackColor setFill];
                [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(242,200,364,110) xRadius:28 yRadius:28] fill];
                [image drawInRect:area];
                NSGraphicsContext.currentContext = nil;
                CGImageDestinationAddImage(out,rep.CGImage,(__bridge CFDictionaryRef)@{
                    (id)kCGImagePropertyGIFDictionary:@{(id)kCGImagePropertyGIFDelayTime:ms==1720 ? @.24 : @.04}
                });
            }
        }
        BOOL ok = CGImageDestinationFinalize(out);
        CFRelease(out);
        return ok ? 0 : 1;
    }
}
