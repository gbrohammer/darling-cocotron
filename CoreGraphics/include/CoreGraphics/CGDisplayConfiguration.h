#ifndef CGDISPLAYCONFIGURATION_H
#define CGDISPLAYCONFIGURATION_H

#import <CoreFoundation/CoreFoundation.h>
#import <CoreGraphics/CGDirectDisplay.h>
#import <CoreGraphics/CGGeometry.h>

typedef CF_OPTIONS(uint32_t, CGDisplayChangeSummaryFlags) {
	kCGDisplayBeginConfigurationFlag  = (1 << 0),
	kCGDisplayMovedFlag               = (1 << 1),
	kCGDisplaySetMainFlag             = (1 << 2),
	kCGDisplaySetModeFlag             = (1 << 3),
	kCGDisplayAddFlag                 = (1 << 4),
	kCGDisplayRemoveFlag              = (1 << 5),
	kCGDisplayEnabledFlag             = (1 << 8),
	kCGDisplayDisabledFlag            = (1 << 9),
	kCGDisplayMirrorFlag              = (1 << 10),
	kCGDisplayUnMirrorFlag            = (1 << 11),
	kCGDisplayDesktopShapeChangedFlag = (1 << 12),
};

typedef void (*CGDisplayReconfigurationCallBack)(CGDirectDisplayID display, CGDisplayChangeSummaryFlags flags, void *userInfo);

CF_EXTERN_C_BEGIN

extern CGError CGDisplayRegisterReconfigurationCallback(CGDisplayReconfigurationCallBack callback, void *userInfo);
extern CGError CGDisplayRemoveReconfigurationCallback(CGDisplayReconfigurationCallBack callback, void *userInfo);

typedef struct _CGDisplayConfigRef *CGDisplayConfigRef;

typedef CF_OPTIONS(uint32_t, CGConfigureOption) {
	kCGConfigureForAppOnly = 0,
	kCGConfigureForSession = 1,
	kCGConfigurePermanently = 2,
};

extern CGError CGBeginDisplayConfiguration(CGDisplayConfigRef *config);
extern CGError CGConfigureDisplayMirrorOfDisplay(CGDisplayConfigRef config, CGDirectDisplayID display, CGDirectDisplayID master);
extern CGError CGCompleteDisplayConfiguration(CGDisplayConfigRef config, CGConfigureOption option);
extern CGError CGCancelDisplayConfiguration(CGDisplayConfigRef config);

CF_EXTERN_C_END

#endif /* CGDISPLAYCONFIGURATION_H */
