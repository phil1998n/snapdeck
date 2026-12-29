#import <AppKit/AppKit.h>
#import <CoreServices/CoreServices.h>

static NSColor *rgb(int c) {
    return [NSColor colorWithSRGBRed:((c>>16)&255)/255.0 green:((c>>8)&255)/255.0 blue:(c&255)/255.0 alpha:1];
}
static void caption(NSString *s, CGFloat center, CGFloat y, CGFloat fontSize, CGFloat weight, int c) {
    NSDictionary *attrs = @{NSFontAttributeName:[NSFont systemFontOfSize:fontSize weight:weight],
                            NSForegroundColorAttributeName:rgb(c)};
    NSSize size = [s sizeWithAttributes:attrs];
    [s drawAtPoint:NSMakePoint(round(center-size.width/2),round(y-size.height/2)) withAttributes:attrs];
}
static BOOL draw(NSString *icns, NSString *out, int scale) {
    const NSSize size = NSMakeSize(720,448);
    NSImage *icon = [[NSImage alloc] initWithContentsOfFile:icns];
    if (!icon.valid) return NO;
    NSBitmapImageRep *bitmap = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
        pixelsWide:720*scale pixelsHigh:448*scale bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES
        isPlanar:NO colorSpaceName:NSCalibratedRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
    bitmap.size = size;
    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithBitmapImageRep:bitmap];
    NSGraphicsContext.currentContext.imageInterpolation = NSImageInterpolationHigh;
    NSGradient *wash = [[NSGradient alloc] initWithStartingColor:rgb(0xE2E9F7) endingColor:rgb(0xF9FAFE)];
    [wash drawInRect:NSMakeRect(0,0,720,448) angle:90];
    [icon drawInRect:NSMakeRect(251,368,60,60) fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1];
    caption(@"SnapDeck",389,398,31,NSFontWeightBold,0x172039);
    caption(@"Ziehe SnapDeck in den Ordner „Programme“.",360,341,21,NSFontWeightSemibold,0x172039);
    caption(@"Drag SnapDeck to the Applications folder.",360,315,17,NSFontWeightMedium,0x485773);
    [rgb(0xFFFFFF) setFill];
    [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(32,84,656,201) xRadius:28 yRadius:28] fill];
    [rgb(0xFFCA25) setFill];
    [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(310,169,100,64) xRadius:32 yRadius:32] fill];
    NSBezierPath *arrow = [NSBezierPath bezierPath];
    [arrow moveToPoint:NSMakePoint(338,201)]; [arrow lineToPoint:NSMakePoint(382,201)];
    [arrow moveToPoint:NSMakePoint(366,217)]; [arrow lineToPoint:NSMakePoint(382,201)];
    [arrow lineToPoint:NSMakePoint(366,185)];
    arrow.lineCapStyle = NSLineCapStyleRound; arrow.lineJoinStyle = NSLineJoinStyleRound;
    arrow.lineWidth = 6; [rgb(0x172039) setStroke]; [arrow stroke];
    caption(@"Öffne SnapDeck anschließend über „Programme“.",360,52,16,NSFontWeightSemibold,0x25314D);
    caption(@"Then open SnapDeck from Applications.",360,30,15,NSFontWeightRegular,0x485773);
    [NSGraphicsContext restoreGraphicsState];
    NSData *image = [bitmap representationUsingType:NSBitmapImageFileTypeTIFF
        properties:@{NSImageCompressionMethod:@(NSTIFFCompressionLZW)}];
    return [image writeToFile:out atomically:NO];
}
int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc != 4) return 1;
        NSString *first = @(argv[2]), *out = @(argv[3]);
        if (!strcmp(argv[1],"draw")) return !(draw(first,[out stringByAppendingString:@"1.tif"],1) &&
                                                 draw(first,[out stringByAppendingString:@"2.tif"],2));
        if (!strcmp(argv[1],"alias")) {
            FSRef ref; AliasHandle alias = NULL;
            if (FSPathMakeRef((UInt8 *)argv[2], &ref, NULL) || FSNewAlias(NULL, &ref, &alias)) return 2;
            NSData *data = [NSData dataWithBytes:*alias length:GetAliasSize(alias)];
            DisposeHandle((Handle)alias);
            return ![data writeToFile:out atomically:NO];
        }
        if (!strcmp(argv[1],"check")) {
            NSData *alias = [NSData dataWithContentsOfFile:first];
            if (!alias.length) return 3;
            NSData *bookmark = CFBridgingRelease(CFURLCreateBookmarkDataFromAliasRecord(NULL, (__bridge CFDataRef)alias));
            if (!bookmark.length) return 4;
            NSURL *url = [NSURL URLByResolvingBookmarkData:bookmark options:
                NSURLBookmarkResolutionWithoutUI|NSURLBookmarkResolutionWithoutMounting
                relativeToURL:nil bookmarkDataIsStale:NULL error:NULL];
            if (!url || ![url.path.stringByResolvingSymlinksInPath isEqual:out.stringByResolvingSymlinksInPath]) return 5;
            NSImage *img = [[NSImage alloc] initWithContentsOfURL:url];
            return !(img.valid && img.size.width == 720 && img.size.height == 448 && img.representations.count == 2);
        }
        return 6;
    }
}
