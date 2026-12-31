// Offline explainer. Draws every frame, opens no microphone and records no
// screen. The call, speech and text field are illustrations.
// Usage: demo out.mp4 out.gif poster.png
#import <AppKit/AppKit.h>
#import <AVFoundation/AVFoundation.h>
#import <ImageIO/ImageIO.h>

enum { W = 1600, H = 900, FPS = 30 };
static const double LENGTH = 13.0;
static NSColor *c(unsigned v) {
    return [NSColor colorWithSRGBRed:(v>>16&255)/255. green:(v>>8&255)/255. blue:(v&255)/255. alpha:1];
}
static double ramp(double t, double a, double b) {
    double x = MIN(1,MAX(0,(t-a)/(b-a)));
    return x*x*(3-2*x);
}
static void words(NSString *s, CGFloat x, CGFloat y, CGFloat w, CGFloat size, NSFontWeight weight, NSColor *color, BOOL center) {
    NSMutableParagraphStyle *p = [NSMutableParagraphStyle new];
    p.alignment = center ? NSTextAlignmentCenter : NSTextAlignmentLeft;
    [s drawInRect:NSMakeRect(x,y,w,size*2.7) withAttributes:@{
        NSFontAttributeName:[NSFont systemFontOfSize:size weight:weight],
        NSForegroundColorAttributeName:color, NSParagraphStyleAttributeName:p}];
}
static void round_(NSRect r, CGFloat radius, NSColor *fill, NSColor *line) {
    NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect:r xRadius:radius yRadius:radius];
    [fill setFill]; [path fill];
    if (line) { path.lineWidth = 2; [line setStroke]; [path stroke]; }
}
static void wave(CGFloat x, CGFloat y, CGFloat w, double t, double level, NSColor *color) {
    [color setFill];
    for (int i=0; i*14<w; i++) {
        double n = fabs(sin(i*1.7+t*7)*sin(i*.63-t*4.3))*.8+.2;
        CGFloat h = 6+level*n*104;
        [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(x+i*14,y-h/2,7,h) xRadius:3.5 yRadius:3.5] fill];
    }
}
static NSString *upto(NSString *s, double t, double start, double rate) {
    NSUInteger n = (NSUInteger)MAX(0,(t-start)*rate);
    return [s substringToIndex:MIN(n,s.length)];
}
static void frame(double t) {
    NSColor *ink = c(0xf5f1e8), *soft = c(0x8f8f98), *live = c(0xff6a13), *mute = c(0x4aa0ff);
    [c(0x0e0e10) setFill]; NSRectFill(NSMakeRect(0,0,W,H));
    if (t >= 10.3) {
        double a = ramp(t,10.3,10.7);
        NSColor *in = [ink colorWithAlphaComponent:a], *dim = [soft colorWithAlphaComponent:a];
        words(@"Tap to mute. Hold to dictate.",0,300,W,84,NSFontWeightBold,in,YES);
        words(@"One key. The call hears silence, your cursor gets the words.",0,426,W,40,NSFontWeightRegular,dim,YES);
        words(@"RAZ for Mac  ·  Free  ·  Speech stays on your Mac",0,560,W,32,NSFontWeightMedium,[live colorWithAlphaComponent:a],YES);
        return;
    }
    BOOL held = t >= 3 && t < 7.2;
    BOOL private_ = t >= 3.3;
    double talk = t < 2.7 ? ramp(t,0,.15)*(1-ramp(t,2.4,2.7)) : ramp(t,3.7,3.9)*(1-ramp(t,6.7,7));
    if (t < .15) talk = 1; // the first frame is also the thumbnail
    NSString *head = t<3 ? @"On a call, everyone hears you." : t<7.2 ? @"Hold F5. The call goes silent." : @"Let go. It’s typed where you work.";
    words(head,0,58,W,72,NSFontWeightBold,ink,YES);

    round_(NSMakeRect(80,210,560,300),28,c(0x1a1a1d),c(0x2c2c31));
    words(@"You say",116,236,480,26,NSFontWeightMedium,soft,NO);
    wave(116,338,490,t,talk,private_ ? mute : live);
    NSString *say = t<3 ? upto(@"“I’ll send it over today.”",t+.6,0,26) : upto(@"“Fix the login bug and add a test.”",t,3.8,14);
    words(say,116,424,500,28,NSFontWeightMedium,ink,NO);

    round_(NSMakeRect(960,210,560,300),28,c(0x1a1a1d),private_ ? [mute colorWithAlphaComponent:.6] : [live colorWithAlphaComponent:.7]);
    words(@"The call hears",996,236,480,26,NSFontWeightMedium,soft,NO);
    wave(996,338,490,t,private_ ? 0 : talk,private_ ? mute : live);
    words(private_ ? @"Nothing." : say,996,424,500,28,NSFontWeightSemibold,private_ ? mute : ink,NO);

    CGFloat drop = held ? 10 : 0;
    round_(NSMakeRect(710,286,180,170),30,c(0x050506),nil);
    round_(NSMakeRect(710,270+drop,180,170),30,held ? c(0x1d3a5c) : c(0x35353b),held ? mute : c(0x505058));
    words(@"F5",710,322+drop,180,52,NSFontWeightSemibold,ink,YES);
    words(held ? @"holding" : t<3 ? @"live" : @"muted",710,466,180,24,NSFontWeightMedium,held || private_ ? mute : live,YES);

    double glow = t>=7.5 ? 1-ramp(t,8.8,9.6) : 0;
    round_(NSMakeRect(80,570,1440,250),28,c(0x151517),glow>0 ? [mute colorWithAlphaComponent:.3+.6*glow] : c(0x2c2c31));
    words(@"Your terminal, chat or notes",116,596,800,26,NSFontWeightMedium,soft,NO);
    NSString *typed = upto(@"Fix the login bug and add a test.",t,7.6,60);
    BOOL blink = t>=7.6 || fmod(t,1)<.55;
    NSDictionary *mono = @{NSFontAttributeName:[NSFont monospacedSystemFontOfSize:42 weight:NSFontWeightMedium], NSForegroundColorAttributeName:ink};
    NSString *line = [NSString stringWithFormat:@"> %@",typed];
    [line drawAtPoint:NSMakePoint(116,676) withAttributes:mono];
    if (blink) { [live setFill]; NSRectFill(NSMakeRect(122+[line sizeWithAttributes:mono].width,680,18,46)); }
    words(@"Illustration",1300,836,220,20,NSFontWeightRegular,c(0x66666e),NO);
}
static void draw(CGContextRef ctx, double t) {
    CGContextSaveGState(ctx);
    CGContextTranslateCTM(ctx,0,H); CGContextScaleCTM(ctx,1,-1);
    NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithCGContext:ctx flipped:YES];
    frame(t);
    NSGraphicsContext.currentContext = nil;
    CGContextRestoreGState(ctx);
}
static CGContextRef canvas(void *data, size_t stride, CGColorSpaceRef space) {
    return CGBitmapContextCreate(data,W,H,8,stride,space,(CGBitmapInfo)kCGImageAlphaPremultipliedFirst|kCGBitmapByteOrder32Little);
}
int main(int argc, char **argv) { @autoreleasepool {
    if (argc != 4) return 2;
    NSURL *movie = [NSURL fileURLWithPath:@(argv[1])], *gif = [NSURL fileURLWithPath:@(argv[2])], *poster = [NSURL fileURLWithPath:@(argv[3])];
    [NSFileManager.defaultManager removeItemAtURL:movie error:nil];
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    AVAssetWriter *writer = [AVAssetWriter assetWriterWithURL:movie fileType:AVFileTypeMPEG4 error:nil];
    AVAssetWriterInput *input = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeVideo outputSettings:@{
        AVVideoCodecKey:AVVideoCodecTypeH264, AVVideoWidthKey:@(W), AVVideoHeightKey:@(H),
        AVVideoCompressionPropertiesKey:@{AVVideoAverageBitRateKey:@6000000}}];
    AVAssetWriterInputPixelBufferAdaptor *adaptor = [AVAssetWriterInputPixelBufferAdaptor
        assetWriterInputPixelBufferAdaptorWithAssetWriterInput:input sourcePixelBufferAttributes:@{
        (id)kCVPixelBufferPixelFormatTypeKey:@(kCVPixelFormatType_32BGRA),(id)kCVPixelBufferWidthKey:@(W),(id)kCVPixelBufferHeightKey:@(H)}];
    [writer addInput:input];
    if (![writer startWriting]) { NSLog(@"%@",writer.error); return 1; }
    [writer startSessionAtSourceTime:kCMTimeZero];
    int frames = (int)(LENGTH*FPS), step = 3;
    CGImageDestinationRef out = CGImageDestinationCreateWithURL((__bridge CFURLRef)gif,CFSTR("com.compuserve.gif"),(frames+step-1)/step,NULL);
    CGImageDestinationSetProperties(out,(__bridge CFDictionaryRef)@{(id)kCGImagePropertyGIFDictionary:@{(id)kCGImagePropertyGIFLoopCount:@0}});
    for (int i=0; i<frames; i++) @autoreleasepool {
        while (!input.readyForMoreMediaData) [NSThread sleepForTimeInterval:.002];
        CVPixelBufferRef buffer = NULL;
        if (CVPixelBufferPoolCreatePixelBuffer(NULL,adaptor.pixelBufferPool,&buffer)) return 1;
        CVPixelBufferLockBaseAddress(buffer,0);
        CGContextRef ctx = canvas(CVPixelBufferGetBaseAddress(buffer),CVPixelBufferGetBytesPerRow(buffer),space);
        draw(ctx,(double)i/FPS);
        if (i%step==0 || i==0) {
            CGImageRef full = CGBitmapContextCreateImage(ctx);
            CGContextRef small = CGBitmapContextCreate(NULL,W/2,H/2,8,0,space,(CGBitmapInfo)kCGImageAlphaPremultipliedLast);
            CGContextSetInterpolationQuality(small,kCGInterpolationHigh);
            CGContextDrawImage(small,CGRectMake(0,0,W/2,H/2),full);
            CGImageRef half = CGBitmapContextCreateImage(small);
            CGImageDestinationAddImage(out,half,(__bridge CFDictionaryRef)@{(id)kCGImagePropertyGIFDictionary:@{(id)kCGImagePropertyGIFDelayTime:@(step/(double)FPS)}});
            CGImageRelease(half); CGContextRelease(small); CGImageRelease(full);
        }
        CGContextRelease(ctx);
        CVPixelBufferUnlockBaseAddress(buffer,0);
        if (![adaptor appendPixelBuffer:buffer withPresentationTime:CMTimeMake(i,FPS)]) return 1;
        CVPixelBufferRelease(buffer);
    }
    [input markAsFinished];
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    [writer finishWritingWithCompletionHandler:^{ dispatch_semaphore_signal(done); }];
    dispatch_semaphore_wait(done,DISPATCH_TIME_FOREVER);
    if (!CGImageDestinationFinalize(out) || writer.status != AVAssetWriterStatusCompleted) return 1;
    // Contact sheet for review: opening, hold, typed result, close.
    CGContextRef sheet = canvas(NULL,0,space), one = canvas(NULL,0,space);
    double at[] = {1.2,5.8,8.9,12};
    for (int i=0;i<4;i++) {
        draw(one,at[i]);
        CGImageRef image = CGBitmapContextCreateImage(one);
        CGContextDrawImage(sheet,CGRectMake(i%2*W/2,(1-i/2)*H/2,W/2,H/2),image);
        CGImageRelease(image);
    }
    CGImageRef image = CGBitmapContextCreateImage(sheet);
    CGImageDestinationRef png = CGImageDestinationCreateWithURL((__bridge CFURLRef)poster,CFSTR("public.png"),1,NULL);
    CGImageDestinationAddImage(png,image,NULL);
    return CGImageDestinationFinalize(png) ? 0 : 1;
} }
