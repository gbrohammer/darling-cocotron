/*
 * Copyright (C) 2026 Darling Developers
 *
 * NSDataAsset: the data of a named data set in a bundle's compiled asset catalog (Assets.car).
 * Microsoft Teams' notification service loads its ringtones with it.
 */
#import <AppKit/NSDataAsset.h>
#import <Foundation/Foundation.h>
#import "NSAssetCatalog.h"

@implementation NSDataAsset

- (instancetype) initWithName: (NSString *) name {
    return [self initWithName: name bundle: [NSBundle mainBundle]];
}

// nil when the bundle's catalog has no data set of that name (macOS 27.2.1: names are case-sensitive, an empty name
// and a bundle without a catalog give nil). Test: tests/appkit-data-asset.m
- (instancetype) initWithName: (NSString *) name bundle: (NSBundle *) bundle {
    self = [super init];
    if (self == nil)
        return nil;
    NSString *typeIdentifier = nil;
    NSData *data = [name length] > 0 ? [[NSAssetCatalog catalogForBundle: bundle ? bundle : [NSBundle mainBundle]]
                                               dataNamed: name typeIdentifier: &typeIdentifier]
                                     : nil;
    if (data == nil) {
        [self release];
        return nil;
    }
    NS_EXTRA(NSDataAsset, self)->_name = [name copy];
    NS_EXTRA(NSDataAsset, self)->_data = [data retain];
    NS_EXTRA(NSDataAsset, self)->_typeIdentifier = [typeIdentifier copy];
    return self;
}

- (void) dealloc {
    if (NS_EXTRA_ALLOCATED(NSDataAsset, self)) {
        [NS_EXTRA(NSDataAsset, self)->_name release];
        [NS_EXTRA(NSDataAsset, self)->_data release];
        [NS_EXTRA(NSDataAsset, self)->_typeIdentifier release];
        NS_EXTRA_FREE(NSDataAsset, self);
    }
    [super dealloc];
}

// immutable: a copy is the object itself (macOS 27.2.1)
- (id) copyWithZone: (NSZone *) zone {
    return [self retain];
}

- (NSString *) name {
    return NS_EXTRA(NSDataAsset, self)->_name;
}

// the same object on every call (macOS 27.2.1)
- (NSData *) data {
    return NS_EXTRA(NSDataAsset, self)->_data;
}

- (NSString *) typeIdentifier {
    return NS_EXTRA(NSDataAsset, self)->_typeIdentifier;
}

// macOS 27.2.1: <NSDataAsset: 0x101330bb0> name:'ring' typeIdentifier='public.mp3' data=0x7a8e864280 (length=304353)
- (NSString *) description {
    NSData *data = [self data];
    return [NSString stringWithFormat: @"<NSDataAsset: %p> name:'%@' typeIdentifier='%@' data=%p (length=%lu)", self,
                                       [self name], [self typeIdentifier], data, (unsigned long) [data length]];
}

@end
