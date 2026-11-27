#import <CoreGraphics/CGGeometry.h>
#import <Foundation/NSObject.h>
#import <OpenGL/OpenGL.h>
#import <CoreGraphics/CGSubWindow.h>

@class CARenderer, CALayer, CGLPixelSurface, NSTimer, NSMutableArray, NSNumber;

@interface CALayerContext : NSObject {
    CGRect _frame;
    CGLPixelFormatObj _pixelFormat;
    CGLContextObj _glContext;
    CALayer *_layer;
    CARenderer *_renderer;

    NSMutableArray *_deleteTextureIds;

    NSTimer *_timer;
    CGSubWindow* _subwindow;
    // The drawable rendered into: the subwindow's own one, which this context
    // created and owns, or the parent window's, which the subwindow lends.
    void* _cglWindow;
    BOOL _ownsCglWindow;
    BOOL _renderRequested;
    BOOL _hidden;
    // The swap interval last set for the Metal layers in the tree, or -1.
    GLint _swapInterval;
    BOOL _renderInProgress;
    // The root layer trees of one window are composited together, in the order of their views, as macOS
    // does: the first context of the window owns the drawable and draws every member's tree into it. A
    // member that does not own it has a compositor (not retained) and no subwindow of its own.
    CALayerContext *_compositor;
    NSArray *_members; // the owner's: every member, itself included, back to front
}

@property(readonly) CGLContextObj glContext;

- initWithFrame: (CGRect) rect;

- (void) setFrame: (CGRect) value;
- (void) setLayer: (CALayer *) layer;
- (void) setHidden: (BOOL) hidden;
- (void) setSubwindow: (CGSubWindow*) subwindow;
// Compositing with the other root layer trees of the window (see the instance variables). The owner gets
// the members in drawing order; the others get the owner (nil: the context draws only its own tree).
- (void) setCompositor: (CALayerContext *) owner;
- (void) setCompositingMembers: (NSArray *) members;
- (CGRect) frame;
- (BOOL) isHidden;
// The native child window the tree is drawn into, and the root of that tree.
- (CGSubWindow*) subwindow;
- (CALayer*) layer;

- (void) invalidate;

- (void) render;

// Composites and presents now, for a caller on the main thread that is waiting for the
// drawables a pass hands back. Returns NO, doing nothing, off the main thread or while a
// pass is already running.
- (BOOL) renderPendingPresents;

- (void) startTimerIfNeeded;

- (void) deleteTextureId: (NSNumber *) textureId;

- (void) flush;

@end
