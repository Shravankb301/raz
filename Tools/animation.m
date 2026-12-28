// Offline demo only. Composite the simulated hardware cutout underneath
// the real HUD frames and encode them with the system GIF writer.
#import <AppKit/AppKit.h>
#import <ImageIO/ImageIO.h>
int main(void) {
    @autoreleasepool {
        BOOL after = [NSProcessInfo.processInfo.arguments containsObject:@"--aftercall"];
        BOOL relay = [NSProcessInfo.processInfo.arguments containsObject:@"--relay"];
        NSURL *file = [NSURL fileURLWithPath:relay ? @"relay.gif" : after ? @"aftercall.gif" : @"wings.gif"];
        BOOL buttons = relay || after;
        CGImageDestinationRef out = CGImageDestinationCreateWithURL((__bridge CFURLRef)file, CFSTR("com.compuserve.gif"),relay ? 52 : buttons ? 14 : 48,NULL);
        if (!out) return 1;
        CGImageDestinationSetProperties(out, (__bridge CFDictionaryRef)@{
            (id)kCGImagePropertyGIFDictionary:@{(id)kCGImagePropertyGIFLoopCount:@0}
        });
        for (int tone=relay ? 5 : after ? 4 : 0; tone<(relay ? 6 : after ? 5 : 4); tone++) {
            int enter = buttons ? 320 : 240;
            int end = buttons ? 9000 : tone==2 ? 2600 : 1200;
            for (int ms=relay ? -1520 : 0; ms<=end+200; ms+=40) @autoreleasepool {
                // Match the native still interval without storing duplicate frames.
                if (ms > enter && ms <= end) continue;
                NSString *path = [NSString stringWithFormat:@"wings-%d-%04d.png",ms<0 ? 6 : tone,ms<0 ? ms+1520 : ms];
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
                NSGradient *bg = [[NSGradient alloc] initWithStartingColor:[NSColor colorWithSRGBRed:.34 green:.40 blue:.47 alpha:1]
                    endingColor:[NSColor colorWithSRGBRed:.17 green:.22 blue:.29 alpha:1]];
                [bg drawInRect:area angle:22];
                [[NSColor.whiteColor colorWithAlphaComponent:.08] setFill];
                NSRectFillUsingOperation(NSMakeRect(0,200,848,72),NSCompositingOperationSourceOver);
                [NSColor.blackColor setFill];
                [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(242,200,364,110) xRadius:28 yRadius:28] fill];
                [image drawInRect:area];
                NSGraphicsContext.currentContext = nil;
                CGImageDestinationAddImage(out,rep.CGImage,(__bridge CFDictionaryRef)@{
                    (id)kCGImagePropertyGIFDictionary:@{(id)kCGImagePropertyGIFDelayTime:ms==enter ? @(buttons ? 2.4 : (end-200)/1000.) : ms==end+200 ? @.36 : @.04}
                });
            }
        }
        BOOL ok = CGImageDestinationFinalize(out);
        CFRelease(out);
        return ok ? 0 : 1;
    }
}
