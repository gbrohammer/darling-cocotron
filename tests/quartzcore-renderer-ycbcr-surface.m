// Copyright (C) 2026 Darling Developers
//
// A layer whose contents are a Y'CbCr IOSurface (a video frame: '420v' bi-planar 4:2:0, '2vuy' packed
// 4:2:2) shows the frame's colors, as on macOS, where video conferencing apps (Microsoft Teams) show
// camera frames that way. The surface's IOSurfaceYCbCrMatrix value (which CoreVideo mirrors from the
// pixel buffer's attachment) picks the matrix; without one the frame is read as BT.601.
//
// Three layers show red frames: BT.601 code values in '420v' without a matrix, BT.709 code values in
// '420v' with the 709 matrix, and BT.601 code values in '2vuy'. Each must render red.
// Needs a GL-capable backend (X11 on Xvfb).
// Exit 2/3: no GL context; 4: GL error; 5: no surface; 6: a layer is not red; 0: correct.
#import <AppKit/AppKit.h>
#import <CoreVideo/CoreVideo.h>
#import <IOSurface/IOSurface.h>
#import <OpenGL/OpenGL.h>
#import <OpenGL/gl.h>
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>
#include <string.h>

static BOOL isRed(const unsigned char *p) { return p[0] > 235 && p[1] < 20 && p[2] < 20; }

static CVPixelBufferRef createBuffer(OSType format) {
    NSDictionary *attributes = @{ (id) kCVPixelBufferIOSurfacePropertiesKey: @{} };
    CVPixelBufferRef buffer = NULL;
    CVPixelBufferCreate(NULL, 16, 16, format, (CFDictionaryRef) attributes, &buffer);
    return buffer;
}

static void fillBiPlanar(CVPixelBufferRef buffer, uint8_t y, uint8_t cb, uint8_t cr) {
    CVPixelBufferLockBaseAddress(buffer, 0);
    uint8_t *luma = CVPixelBufferGetBaseAddressOfPlane(buffer, 0);
    for (size_t r = 0; r < 16; r++)
        memset(luma + r * CVPixelBufferGetBytesPerRowOfPlane(buffer, 0), y, 16);
    uint8_t *chroma = CVPixelBufferGetBaseAddressOfPlane(buffer, 1);
    for (size_t r = 0; r < 8; r++)
        for (size_t x = 0; x < 8; x++) {
            chroma[r * CVPixelBufferGetBytesPerRowOfPlane(buffer, 1) + 2 * x] = cb;
            chroma[r * CVPixelBufferGetBytesPerRowOfPlane(buffer, 1) + 2 * x + 1] = cr;
        }
    CVPixelBufferUnlockBaseAddress(buffer, 0);
}

static void fillUYVY(CVPixelBufferRef buffer, uint8_t y, uint8_t cb, uint8_t cr) {
    CVPixelBufferLockBaseAddress(buffer, 0);
    uint8_t *base = CVPixelBufferGetBaseAddress(buffer);
    for (size_t r = 0; r < 16; r++)
        for (size_t x = 0; x < 8; x++) {
            uint8_t *p = base + r * CVPixelBufferGetBytesPerRow(buffer) + x * 4;
            p[0] = cb; p[1] = y; p[2] = cr; p[3] = y;
        }
    CVPixelBufferUnlockBaseAddress(buffer, 0);
}

static CALayer *layerAt(CGFloat x, IOSurfaceRef surface) {
    CALayer *layer = [CALayer layer];
    layer.anchorPoint = CGPointZero;
    layer.position = CGPointMake(x, 8);
    layer.bounds = CGRectMake(0, 0, 16, 16);
    layer.contents = (id) surface;
    return layer;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSRect frame = NSMakeRect(0, 0, 96, 32);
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

        glViewport(0, 0, 96, 32);
        glMatrixMode(GL_PROJECTION);
        glLoadIdentity();
        glOrtho(0, 96, 0, 32, -1, 1);
        glMatrixMode(GL_MODELVIEW);
        glLoadIdentity();
        glPixelStorei(GL_PACK_ALIGNMENT, 1);

        CVPixelBufferRef red601 = createBuffer(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange);
        CVPixelBufferRef red709 = createBuffer(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange);
        CVPixelBufferRef packed = createBuffer(kCVPixelFormatType_422YpCbCr8);
        if (!red601 || !red709 || !packed || !CVPixelBufferGetIOSurface(red601) || !CVPixelBufferGetIOSurface(red709)
            || !CVPixelBufferGetIOSurface(packed))
            return 5;
        fillBiPlanar(red601, 81, 90, 240);
        fillBiPlanar(red709, 63, 102, 240);
        CVBufferSetAttachment(red709, kCVImageBufferYCbCrMatrixKey, kCVImageBufferYCbCrMatrix_ITU_R_709_2,
                              kCVAttachmentMode_ShouldPropagate);
        fillUYVY(packed, 81, 90, 240);

        CALayer *root = [CALayer layer];
        root.anchorPoint = CGPointZero;
        root.position = CGPointZero;
        root.bounds = CGRectMake(0, 0, 96, 32);
        [root addSublayer: layerAt(8, CVPixelBufferGetIOSurface(red601))];
        [root addSublayer: layerAt(40, CVPixelBufferGetIOSurface(red709))];
        [root addSublayer: layerAt(72, CVPixelBufferGetIOSurface(packed))];

        CARenderer *renderer = [CARenderer rendererWithCGLContext: [context CGLContextObj] options: nil];
        renderer.bounds = CGRectMake(0, 0, 96, 32);
        renderer.layer = root;

        glClearColor(0, 0, 0, 1);
        glClear(GL_COLOR_BUFFER_BIT);
        [renderer beginFrameAtTime: CACurrentMediaTime() timeStamp: NULL];
        [renderer render];
        [renderer endFrame];
        glFinish();
        unsigned char pixels[3][4];
        const int xs[3] = { 16, 48, 80 };
        for (int i = 0; i < 3; i++)
            glReadPixels(xs[i], 16, 1, 1, GL_RGBA, GL_UNSIGNED_BYTE, pixels[i]);
        GLenum error = glGetError();
        [view unlockFocus];
        [NSOpenGLContext clearCurrentContext];
        [window release];
        CVPixelBufferRelease(red601);
        CVPixelBufferRelease(red709);
        CVPixelBufferRelease(packed);

        if (error != GL_NO_ERROR) {
            fprintf(stderr, "OpenGL error: %u\n", error);
            return 4;
        }
        const char *names[3] = { "420v BT.601", "420v BT.709", "2vuy BT.601" };
        int result = 0;
        for (int i = 0; i < 3; i++) {
            if (!isRed(pixels[i])) {
                fprintf(stderr, "%s: (%u,%u,%u), expected red\n", names[i], pixels[i][0], pixels[i][1], pixels[i][2]);
                result = 6;
            }
        }
        if (result == 0)
            puts("PASS: Y'CbCr surfaces are shown with their matrix");
        return result;
    }
}
