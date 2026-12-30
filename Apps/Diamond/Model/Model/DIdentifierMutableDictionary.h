/*
 * Copyright (c) Meta Platforms, Inc. and affiliates.
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *     http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

#import <Foundation/Foundation.h>

#import <Model/DEIdentifier.h>

@class DIdentifierMutableDictionary;

NS_ASSUME_NONNULL_BEGIN

// TODO: Delete the NSDictionary superclass and just be NSObject
// NOLINTNEXTLINE(facebook-missing-designated-initializer-check)
@interface DIdentifierDictionary<__covariant ObjectType> : NSDictionary <NSNumber *, ObjectType>

- (instancetype)init;
- (nullable instancetype)initWithCoder:(NSCoder *)coder NS_UNAVAILABLE;

/**
 Most of the time, you'll create a mutable dictionary, add values, and then create an immutable copy. This is
 a convenience for the rare cases (usually in testing code) where you want an immutable dictionary with a single
 key/value pair.
 */
+ (instancetype)newWithSingleValue:(ObjectType)value forIdentifier:(DEIdentifier)identifier;

+ (instancetype)newFromNSDictionary:(NSDictionary<NSNumber *, ObjectType> *)dictionary;

/*
 This creates a mutable dictionary you can populate in the block, and then returns the immutable copy. This is useful for creating
 a dictionary that shouldn't be mutable without keeping a reference to the mutable version for long.
 */
+ (instancetype)newUsingTemporaryMutableDictionary:
  (void (^NS_NOESCAPE)(DIdentifierMutableDictionary *scopedMutableDict))scopedCreationBlock;

+ (instancetype)dictionary __attribute__((deprecated("Use +new to create an empty dictionary.")));

/**
 This is declared on NSDictionary. Stop using it please! Use [DIdentifierMutableDictionary mutableCopyOf:]
 */
- (NSMutableDictionary<NSNumber *, ObjectType> *)mutableCopy
  __attribute__((deprecated("Use +mutableCopyOf: instead.")));

/*
 This is the method that enables
 ObjectType someObject = dictionary[someIdentifier];
 */
- (nullable ObjectType)objectAtIndexedSubscript:(DEIdentifier)identifier;

- (nullable ObjectType)objectForIdentifier:(DEIdentifier)identifier;

- (void)enumerateObjects:(void(NS_NOESCAPE ^)(DEIdentifier identifier, ObjectType object, BOOL *stop))block;

- (instancetype)copyWithObject:(nullable ObjectType)object forIdentifier:(DEIdentifier)identifier;

- (instancetype)dictionaryByAddingDictionary:(nullable NSDictionary<NSNumber *, ObjectType> *)dict;

- (instancetype)dictionaryByAddingDictionary:(nullable NSDictionary<NSNumber *, ObjectType> *)dict
             andRemovingValuesForIdentifiers:(NSArray<NSNumber *> *)portValuesToRemove;

- (BOOL)isEqualToIdentifierDictionary:(nullable DIdentifierDictionary<ObjectType> *)otherDictionary;

@end

#pragma mark - DIdentifierMutableDictionary

@interface DIdentifierMutableDictionary<__covariant ObjectType> : NSObject

+ (instancetype)identifierDictionaryFromNSDictionary:(nullable NSDictionary<NSNumber *, ObjectType> *)nsDictionary;

/*
 This convenience method is more convenient than a "mutableCopy" method because it can deal with nil more easily.
 Also, mutableCopy on DIdentifierDictionary returns an NSMutableDictionary because its superclass is NSDictionary,
 but we don't want DIdentifierMutableDictionary to inherit from NSMutableDictionary.
 */
+ (instancetype)mutableCopyOf:(nullable DIdentifierDictionary<ObjectType> *)otherDictionary;

- (nullable ObjectType)objectForIdentifier:(DEIdentifier)identifier;

- (NSUInteger)count;

- (void)setObject:(nullable ObjectType)anObject forIdentifier:(DEIdentifier)identifier;

/*
 This returns an immutable view. This is a copy-on-write container, which means
 that the copy is done later only if this original DIdentifierMutableDictionary is
 modified.

 It is fairly efficient to create this, pass it into a method which reads it temporarily,
 and then discards the immutable view. The copy cost is only paid if the immutable view
 is retained and then this original mutable version is mutated.
 */
- (DIdentifierDictionary<ObjectType> *)immutableCopy;

- (void)enumerateObjects:(void(NS_NOESCAPE ^)(DEIdentifier identifier, ObjectType object, BOOL *stop))block;

- (void)addEntriesFrom:(nullable DIdentifierDictionary<ObjectType> *)otherDictionary;

- (void)addEntriesFromNSDictionary:(nullable NSDictionary<NSNumber *, ObjectType> *)nsDictionary;

- (void)removeEntriesForIdentifiers:(nullable NSSet<NSNumber *> *)identifiersToRemove;

/*
 This is the method that enables
 ObjectType someObject = mutableDictionary[someIdentifier];
 */
- (nullable ObjectType)objectAtIndexedSubscript:(DEIdentifier)identifier;

/*
 This is the method that enables
 mutableDictionary[someIdentifier] = someObject;
 */
- (void)setObject:(nullable ObjectType)obj atIndexedSubscript:(DEIdentifier)idx;

- (void)reserveCapacity:(NSUInteger)capacity;

@end

NS_ASSUME_NONNULL_END
