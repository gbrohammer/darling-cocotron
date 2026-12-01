#import <Foundation/NSObject.h>
#import <AppKit/AppKitIvarLayout.h>

@class NSString, NSData, NSBundle;

// Legacy ObjC ABI (i386): instance size must stay 0x8, Apple's; the reserved word holds the pointer to the extras.
@interface NSDataAsset : NSObject <NSCopying> {
    NS_EXTRA_IVARS_BEGIN(NSDataAsset)
        NSString *_name;
        NSData *_data;
        NSString *_typeIdentifier;
    NS_EXTRA_IVARS_END(NSDataAsset)
}

- (instancetype) initWithName: (NSString *) name;
- (instancetype) initWithName: (NSString *) name bundle: (NSBundle *) bundle;

@property(readonly, copy) NSString *name;
@property(readonly, copy) NSData *data;
@property(readonly, copy) NSString *typeIdentifier;

@end
