// Offline demo only. Composite the simulated hardware cutout underneath
// the real HUD frames and encode them with the system GIF writer.
#import <AppKit/AppKit.h>
#import <ImageIO/ImageIO.h>
int main(void) {
    @autoreleasepool {
        NSURL *file = [NSURL fileURLWithPath:@"guardian.gif"];
        CGImageDestinationRef out = CGImageDestinationCreateWithURL((__bridge CFURLRef)file, CFSTR("com.compuserve.gif"),90,NULL);
        if (!out) return 1;
        CGImageDestinationSetProperties(out, (__bridge CFDictionaryRef)@{
            (id)kCGImagePropertyGIFDictionary:@{(id)kCGImagePropertyGIFLoopCount:@0}
        });
        for (int style=0; style<3; style++) {
            for (int ms=0; ms<1750; ms+=40) @autoreleasepool {
                // Coalesce the static hold into one 600 ms frame.
                if (ms > 920 && ms < 1520) continue;
                NSString *path = [NSString stringWithFormat:@"frame-%d-%04d.png",style,ms];
                NSImage *image = [[NSImage alloc] initWithContentsOfFile:path];
                if (!image) abort();
                NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                    pixelsWide:636 pixelsHigh:204 bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES
                    isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
                NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithBitmapImageRep:rep];
                NSAffineTransform *scale = [NSAffineTransform transform];
                [scale scaleBy:.75];
                [scale concat];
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
                    (id)kCGImagePropertyGIFDictionary:@{(id)kCGImagePropertyGIFDelayTime:ms==920 ? @.60 : ms==1720 ? @.24 : @.04}
                });
            }
        }
        BOOL ok = CGImageDestinationFinalize(out);
        CFRelease(out);
        return ok ? 0 : 1;
    }
}
