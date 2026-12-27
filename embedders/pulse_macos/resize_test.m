// Standalone AppKit probe. Render the retained frame into an offscreen window.
#import "native/macos_embedder.m"

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        int32_t handle = pulse_embedder_open(64, 64, 0);
        assert(handle && pulse_embedder_begin(handle));
        PulseInstance *host = instance_for(handle);
        CGContextSetRGBFillColor(host->ctx, 1, 0, 0, 1);
        CGContextFillRect(host->ctx, CGRectMake(12, 20, 8, 8));
        NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0,0,64,64)
            styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];
        window.contentView = host->surface;
        [window setContentSize:NSMakeSize(128,128)];
        NSView *view = host->surface;
        NSBitmapImageRep *rep = [view bitmapImageRepForCachingDisplayInRect:view.bounds];
        [view cacheDisplayInRect:view.bounds toBitmapImageRep:rep];
        NSInteger scale = rep.pixelsWide / 128;
        assert(scale > 0);
        assert([rep colorAtX:16*scale y:24*scale].alphaComponent > 0.9);
        assert([rep colorAtX:32*scale y:48*scale].alphaComponent < 0.1);
        pulse_embedder_close(handle);
    }
}
