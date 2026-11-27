// Copyright (C) 2026 Darling Developers
//
// -[CALayer setContentsChanged] is undocumented; programs built against the
// macOS SDK call it when they draw a new frame into the IOSurface a layer
// already shows and hand the layer that same surface again (Chromium's
// ui/accelerated_widget_mac/display_ca_layer_tree.mm does, instead of setting
// the contents again). After the call, the next render must show the
// surface's new pixels.
//
// The layer shows a red IOSurface. The test then writes green into the same
// surface without locking it (so nothing else tells the renderer about the
// change), calls setContentsChanged and renders again: the layer is green.
// Needs a GL-capable backend (X11 on Xvfb).
// Exit 2/3: no GL context; 4: GL error; 5: no IOSurface; 6: first frame not
// red; 7: layer does not respond to setContentsChanged; 8: new pixels not
// shown after setContentsChanged; 0: correct.
#import <AppKit/AppKit.h>
#import <IOSurface/IOSurface.h>
#import <OpenGL/OpenGL.h>
#import <OpenGL/gl.h>
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>

@interface CALayer (PrivateAPI)
- (void)setContentsChanged;
@end

static BOOL isRed(const unsigned char *p) { return p[0] > 200 && p[1] < 20 && p[2] < 20; }
static BOOL isGreen(const unsigned char *p) { return p[0] < 20 && p[1] > 200 && p[2] < 20; }

// Fills the BGRA surface with one colour, writing its memory directly.
static void fill(IOSurfaceRef surface, uint8_t b, uint8_t g, uint8_t r) {
    uint8_t *base = IOSurfaceGetBaseAddress(surface);
    size_t stride = IOSurfaceGetBytesPerRow(surface);
    for (size_t y = 0; y < IOSurfaceGetHeight(surface); y++) {
        for (size_t x = 0; x < IOSurfaceGetWidth(surface); x++) {
            uint8_t *p = base + y * stride + x * 4;
            p[0] = b; p[1] = g; p[2] = r; p[3] = 255;
        }
    }
}

static IOSurfaceRef createSurface(int size) {
    int width = size, height = size, bpe = 4;
    OSType format = 'BGRA';
    CFNumberRef w = CFNumberCreate(NULL, kCFNumberIntType, &width);
    CFNumberRef h = CFNumberCreate(NULL, kCFNumberIntType, &height);
    CFNumberRef e = CFNumberCreate(NULL, kCFNumberIntType, &bpe);
    CFNumberRef f = CFNumberCreate(NULL, kCFNumberSInt32Type, &format);
    const void *keys[] = { kIOSurfaceWidth, kIOSurfaceHeight, kIOSurfaceBytesPerElement, kIOSurfacePixelFormat };
    const void *values[] = { w, h, e, f };
    CFDictionaryRef properties = CFDictionaryCreate(NULL, keys, values, 4,
        &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    IOSurfaceRef surface = IOSurfaceCreate(properties);
    CFRelease(properties);
    CFRelease(w); CFRelease(h); CFRelease(e); CFRelease(f);
    return surface;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSRect frame = NSMakeRect(0, 0, 64, 64);
        NSWindow *window = [[NSWindow alloc] initWithContentRect: frame
                                                      styleMask: NSBorderlessWindowMask
                                                        backing: NSBackingStoreBuffered
                                                          defer: NO];
        NSOpenGLView *view = [[NSOpenGLView alloc] initWithFrame: frame];
        [window setContentView: view];
        [view release];
        NSOpenGLContext *context = [view openGLContext];
        if (context == nil || [context CGLContextObj] == NULL)
            return 2;
        [view lockFocus];
        if (CGLGetCurrentContext() != [context CGLContextObj])
            return 3;

        glViewport(0, 0, 64, 64);
        glMatrixMode(GL_PROJECTION);
        glLoadIdentity();
        glOrtho(0, 64, 0, 64, -1, 1);
        glMatrixMode(GL_MODELVIEW);
        glLoadIdentity();
        glPixelStorei(GL_PACK_ALIGNMENT, 1);

        IOSurfaceRef surface = createSurface(16);
        if (surface == NULL)
            return 5;
        IOSurfaceLock(surface, 0, NULL);
        fill(surface, 0, 0, 255);
        IOSurfaceUnlock(surface, 0, NULL);

        CALayer *root = [CALayer layer];
        root.anchorPoint = CGPointZero;
        root.position = CGPointZero;
        root.bounds = CGRectMake(0, 0, 64, 64);
        CALayer *layer = [CALayer layer];
        layer.anchorPoint = CGPointZero;
        layer.position = CGPointMake(8, 8);
        layer.bounds = CGRectMake(0, 0, 16, 16);
        layer.contents = (id) surface;
        [root addSublayer: layer];

        CARenderer *renderer = [CARenderer rendererWithCGLContext: [context CGLContextObj]
                                                          options: nil];
        renderer.bounds = CGRectMake(0, 0, 64, 64);
        renderer.layer = root;

        unsigned char first[4], second[4];
        glClearColor(0, 0, 0, 1);
        glClear(GL_COLOR_BUFFER_BIT);
        [renderer beginFrameAtTime: CACurrentMediaTime() timeStamp: NULL];
        [renderer render];
        [renderer endFrame];
        glFinish();
        glReadPixels(16, 16, 1, 1, GL_RGBA, GL_UNSIGNED_BYTE, first);

        BOOL responds = [layer respondsToSelector: @selector(setContentsChanged)];
        if (responds) {
            fill(surface, 0, 255, 0);
            [layer setContentsChanged];
            glClear(GL_COLOR_BUFFER_BIT);
            [renderer beginFrameAtTime: CACurrentMediaTime() timeStamp: NULL];
            [renderer render];
            [renderer endFrame];
            glFinish();
            glReadPixels(16, 16, 1, 1, GL_RGBA, GL_UNSIGNED_BYTE, second);
        }
        GLenum error = glGetError();
        BOOL sameContents = layer.contents == (id) surface;
        [view unlockFocus];
        [NSOpenGLContext clearCurrentContext];
        [window release];
        CFRelease(surface);

        if (error != GL_NO_ERROR) {
            fprintf(stderr, "OpenGL error: %u\n", error);
            return 4;
        }
        if (!isRed(first)) {
            fprintf(stderr, "first frame=(%u,%u,%u), expected red\n", first[0], first[1], first[2]);
            return 6;
        }
        if (!responds) {
            fprintf(stderr, "CALayer does not respond to setContentsChanged\n");
            return 7;
        }
        if (!isGreen(second) || !sameContents) {
            fprintf(stderr, "after setContentsChanged=(%u,%u,%u), same contents object: %d\n",
                    second[0], second[1], second[2], sameContents);
            return 8;
        }
        puts("PASS: setContentsChanged shows the surface's new pixels");
        return 0;
    }
}
