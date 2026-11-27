// CARenderer applies every animation of a layer that animates a property, under any key,
// inside groups, in the order added (CAAnimation / CAMediaTiming / CAPropertyAnimation
// documentation), the way WebKit drives accelerated CSS animations:
// - additive transform animations compose as CATransform3DConcat(value, underneath), so the
//   one added last acts on the points first (macOS 27.2.1: model translation (4,0), additive
//   translate (20,0) then scale 2 -> scale 2, translation (24,0));
// - a group of infinite duration with a non-additive identity base animation overrides the
//   model transform; additive keyframe animations with kCAValueFunctionTranslate in another
//   group (whose children run on group time) move the layer; fill both shows the first value
//   before a delayed start and the last one after the end;
// - an opacity animation under a key that is not "opacity" (WebKit's "k3_5_0") applies.
// Needs a GL-capable backend (X11 on Xvfb). Exit 2/3: no GL context; otherwise the number of
// failed checks.
#import <AppKit/AppKit.h>
#import <OpenGL/OpenGL.h>
#import <OpenGL/gl.h>
#import <QuartzCore/QuartzCore.h>
#include <float.h>
#include <stdio.h>

#define W 128
#define H 128

static int failures;
#define CHECK(cond, ...) do { if (!(cond)) { failures++; fprintf(stderr, "FAIL line %d: ", __LINE__); fprintf(stderr, __VA_ARGS__); fputc('\n', stderr); } } while (0)

static unsigned char pixels[W * H * 4];
static CARenderer *renderer;
static CALayer *square;

static void render(void) {
    [CATransaction flush];
    glClearColor(0, 0, 0, 1);
    glClear(GL_COLOR_BUFFER_BIT);
    [renderer beginFrameAtTime: CACurrentMediaTime() timeStamp: NULL];
    [renderer addUpdateRect: CGRectMake(0, 0, W, H)];
    [renderer render];
    [renderer endFrame];
    glFinish();
    glReadPixels(0, 0, W, H, GL_RGBA, GL_UNSIGNED_BYTE, pixels);
}

static BOOL lit(int x, int y) {
    const unsigned char *p = pixels + (y * W + x) * 4;
    return p[0] > 200 && p[1] > 200 && p[2] > 200;
}

// A transform animation that holds `values` (value function inputs) for a long time.
static CAKeyframeAnimation *held(NSString *function, NSArray *values) {
    CAKeyframeAnimation *a = [CAKeyframeAnimation animationWithKeyPath: @"transform"];
    a.valueFunction = [CAValueFunction functionWithName: function];
    a.values = values;
    a.duration = 1000;
    a.beginTime = CACurrentMediaTime() - 1;
    a.additive = YES;
    a.fillMode = kCAFillModeBoth;
    a.removedOnCompletion = NO;
    return a;
}

// WebKit's shape: a group starting at time 1 that lasts forever, holding `animation`.
static CAAnimationGroup *group(CAAnimation *animation) {
    CAAnimationGroup *g = [CAAnimationGroup animation];
    g.animations = @[animation];
    g.duration = DBL_MAX;
    g.beginTime = 1;
    g.removedOnCompletion = YES;
    return g;
}

// translateY from 40 to 0 over 1000 s, at `fraction` of its time (negative: not begun yet),
// inside a WebKit-style group after an identity base animation.
static void webKitSlide(double fraction) {
    [square removeAllAnimations];
    CABasicAnimation *base = [CABasicAnimation animationWithKeyPath: @"transform"];
    base.fromValue = base.toValue = [NSValue valueWithCATransform3D: CATransform3DIdentity];
    base.duration = DBL_MAX;
    [square addAnimation: group(base) forKey: @"group-base"];
    CAKeyframeAnimation *slide = held(kCAValueFunctionTranslate, @[@[@0, @40, @0], @[@0, @0, @0]]);
    // group time is parent time - 1
    slide.beginTime = CACurrentMediaTime() - 1 - 1000 * fraction;
    [square addAnimation: group(slide) forKey: @"group-slide"];
    render();
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSRect frame = NSMakeRect(0, 0, W, H);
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
        glViewport(0, 0, W, H);
        glMatrixMode(GL_PROJECTION);
        glLoadIdentity();
        glOrtho(0, W, 0, H, -1, 1);
        glMatrixMode(GL_MODELVIEW);
        glLoadIdentity();
        glPixelStorei(GL_PACK_ALIGNMENT, 1);

        CGColorRef white = CGColorCreateGenericRGB(1, 1, 1, 1);
        CALayer *root = [CALayer layer];
        root.anchorPoint = CGPointZero;
        root.position = CGPointZero;
        root.bounds = CGRectMake(0, 0, W, H);
        square = [CALayer layer];
        square.anchorPoint = CGPointZero;
        square.position = CGPointZero;
        square.bounds = CGRectMake(0, 0, 8, 8);
        square.backgroundColor = white;
        [root addSublayer: square];
        renderer = [CARenderer rendererWithCGLContext: [context CGLContextObj] options: nil];
        renderer.bounds = CGRectMake(0, 0, W, H);
        renderer.layer = root;

        // Additive order: translate (20,0) added first, scale 2 second, on a model translation
        // of (4,0): scaled square (16x16) moved by 24 -> x 24..40, y 0..16.
        square.transform = CATransform3DMakeTranslation(4, 0, 0);
        [square addAnimation: held(kCAValueFunctionTranslate, @[@[@20, @0, @0], @[@20, @0, @0]]) forKey: @"t"];
        [square addAnimation: held(kCAValueFunctionScale, @[@[@2, @2, @1], @[@2, @2, @1]]) forKey: @"s"];
        render();
        CHECK(lit(26, 2) && lit(38, 14), "additive: scaled square at x 24..40");
        CHECK(!lit(6, 2) && !lit(46, 2), "additive: not at the model place, not translated after scaling (x 44..60)");

        // WebKit's groups: the identity base overrides the model translation (50,0 would put the
        // square at x 50); a quarter through 40 -> 0 is y = 30.
        square.transform = CATransform3DMakeTranslation(50, 0, 0);
        webKitSlide(0.25);
        CHECK(lit(4, 34) && !lit(4, 4) && !lit(54, 34), "group: square at y 30, x 0");
        // after the end (fill both): the last value, y = 0
        webKitSlide(2);
        CHECK(lit(4, 4) && !lit(4, 34), "group after the end: square at y 0");
        // before a delayed start (fill both): the first value, y = 40
        webKitSlide(-0.5);
        CHECK(lit(4, 44) && !lit(4, 4), "group before the start: square at y 40");
        [square removeAllAnimations];
        square.transform = CATransform3DIdentity;

        // Opacity under WebKit's key, keyframes 0, 1, 1 starting later (fill both): invisible.
        CAKeyframeAnimation *fade = [CAKeyframeAnimation animationWithKeyPath: @"opacity"];
        fade.values = @[@0, @1, @1];
        fade.keyTimes = @[@0, @0.6, @1];
        fade.duration = 1000;
        fade.beginTime = CACurrentMediaTime() + 500;
        fade.fillMode = kCAFillModeBoth;
        fade.removedOnCompletion = NO;
        [square addAnimation: fade forKey: @"k3_5_0"];
        render();
        CHECK(!lit(4, 4), "opacity under another key, before its start: transparent");
        // and after its end: opaque
        fade.beginTime = CACurrentMediaTime() - 2000;
        [square removeAllAnimations];
        [square addAnimation: fade forKey: @"k3_5_0"];
        render();
        CHECK(lit(4, 4), "opacity under another key, after its end: opaque");

        CGColorRelease(white);
        CHECK(glGetError() == GL_NO_ERROR, "GL error");
        [view unlockFocus];
        [NSOpenGLContext clearCurrentContext];
        [window release];
        if (failures == 0)
            puts("PASS: animation composition rendering");
        return failures != 0;
    }
}
