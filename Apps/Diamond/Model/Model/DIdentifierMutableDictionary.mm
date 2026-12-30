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

#import "DIdentifierMutableDictionary.h"

#import <Model/NSNumber+DEIdentifier.h>
#import <folly/MapUtil.h>
#import <folly/container/F14Map.h>

using IdentifierDictionaryType = folly::F14FastMap<DEIdentifier, id>;
using SharedIdentifierStorage = std::shared_ptr<IdentifierDictionaryType>;

NS_ASSUME_NONNULL_BEGIN

@interface DIdentifierDictionaryKeyEnumerator : NSEnumerator

@end

@implementation DIdentifierDictionaryKeyEnumerator {
  IdentifierDictionaryType::iterator _iter;
  IdentifierDictionaryType::iterator _endIter;
}

- (instancetype)initWithBeginIterator:(IdentifierDictionaryType::iterator)beginIterator
                          endIterator:(IdentifierDictionaryType::iterator)endIterator
{
  if (self = [super init]) {
    _iter = beginIterator;
    _endIter = endIterator;
  }
  return self;
}

- (nullable NSNumber *)nextObject
{
  if (_iter == _endIter) {
    return nil;
  }
  NSNumber *key = @(_iter->first);
  _iter++;
  return key;
}

@end

@interface DIdentifierDictionary ()

- (instancetype)initWithStorage:(SharedIdentifierStorage)storage NS_DESIGNATED_INITIALIZER;

@end

@implementation DIdentifierDictionary {
  SharedIdentifierStorage _storage;
}

- (instancetype)init
{
  return [self initWithStorage:std::make_shared<IdentifierDictionaryType>()];
}

- (instancetype)initWithStorage:(SharedIdentifierStorage)storage
{
  if (self = [super init]) {
    _storage = storage;
  }
  return self;
}

+ (instancetype)dictionary
{
  return [[self alloc] init];
}

+ (instancetype)newWithSingleValue:(id)value forIdentifier:(DEIdentifier)identifier
{
  const auto storage = std::make_shared<IdentifierDictionaryType>();
  (*storage)[identifier] = value;
  return [[DIdentifierDictionary alloc] initWithStorage:storage];
}

+ (instancetype)newFromNSDictionary:(NSDictionary<NSNumber *, id> *)dictionary
{
  DIdentifierMutableDictionary *mutableDictionary = [DIdentifierMutableDictionary new];
  [mutableDictionary addEntriesFromNSDictionary:dictionary];
  return mutableDictionary.immutableCopy;
}

+ (instancetype)newUsingTemporaryMutableDictionary:
  (void (^NS_NOESCAPE)(DIdentifierMutableDictionary *scopedMutableDict))scopedCreationBlock
{
  DIdentifierMutableDictionary *mutableDictionary = [DIdentifierMutableDictionary new];
  if (scopedCreationBlock) {
    scopedCreationBlock(mutableDictionary);
  }
  return mutableDictionary.immutableCopy;
}

- (NSMutableDictionary<NSNumber *, id> *)mutableCopy
{
  return [super mutableCopy];
}

- (NSUInteger)count
{
  return _storage->size();
}

- (nullable id)objectForKey:(id)aKey
{
  if ([aKey isKindOfClass:[NSNumber class]]) {
    DEIdentifier identifier = [static_cast<NSNumber *>(aKey) deIdentifierValue];
    return folly::get_default(
      *_storage, identifier, nil); // We could call [self objectForIdentifier:] but not worth the overhead
  }
  return nil;
}

- (nullable id)objectAtIndexedSubscript:(DEIdentifier)identifier
{
  return folly::get_default(*_storage, identifier, nil);
}

- (nullable id)objectForIdentifier:(DEIdentifier)identifier
{
  return self[identifier];
}

- (NSEnumerator<NSNumber *> *)keyEnumerator
{
  return [[DIdentifierDictionaryKeyEnumerator alloc] initWithBeginIterator:_storage->begin()
                                                               endIterator:_storage->end()];
}

- (instancetype)copyWithZone:(nullable NSZone *)zone
{
  // We are immutable, so we can return self
  return self;
}

- (instancetype)copyWithObject:(nullable id)object forIdentifier:(DEIdentifier)identifier
{
  DIdentifierMutableDictionary *mutableCopy = [DIdentifierMutableDictionary mutableCopyOf:self];
  mutableCopy[identifier] = object;
  return mutableCopy.immutableCopy;
}

- (instancetype)dictionaryByAddingDictionary:(nullable NSDictionary *)dict
{
  if (dict.count == 0) {
    return self;
  }
  DIdentifierMutableDictionary *mutableCopy = [DIdentifierMutableDictionary mutableCopyOf:self];
  [mutableCopy addEntriesFromNSDictionary:dict];
  return mutableCopy.immutableCopy;
}

- (instancetype)dictionaryByAddingDictionary:(nullable NSDictionary *)dict
             andRemovingValuesForIdentifiers:(NSArray<NSNumber *> *)portValuesToRemove
{
  DIdentifierMutableDictionary *mutableCopy = [DIdentifierMutableDictionary mutableCopyOf:self];
  if (dict.count > 0) {
    [mutableCopy addEntriesFromNSDictionary:dict];
  }
  if (portValuesToRemove.count > 0) {
    [mutableCopy removeEntriesForIdentifiers:[[NSSet alloc] setByAddingObjectsFromArray:portValuesToRemove]];
  }
  return mutableCopy.immutableCopy;
}

- (void)enumerateObjects:(void(NS_NOESCAPE ^)(DEIdentifier identifier, id object, BOOL *stop))block
{
  BOOL stop = NO;
  for (const auto &it : *_storage) {
    block(it.first, it.second, &stop);
    if (stop) {
      break;
    }
  }
}

- (BOOL)isEqualToIdentifierDictionary:(nullable DIdentifierDictionary *)otherDictionary
{
  if (!otherDictionary) {
    return NO;
  }

  if (_storage->size() != otherDictionary->_storage->size()) {
    return NO;
  }

  for (const auto &it : *otherDictionary->_storage) {
    id obj = folly::get_default(*_storage, it.first, nil);
    if (!(obj == it.second || [obj isEqual:it.second])) {
      return NO;
    }
  }

  return YES;
}

- (NSUInteger)hash
{
  return [self count];
}

- (SharedIdentifierStorage)_sharedStoragePointer
{
  return _storage;
}

- (BOOL)_hasSharedStorage
{
  // Note: This is unreliable in a threaded environment so this should
  // only be used in a single thread and/or ensure proper fencing
  return _storage.use_count() > 1;
}

@end

template <typename StorageType>
static inline void copyIfNotUnique(std::shared_ptr<StorageType> &storage, BOOL &hasEverCopiedStorage)
{
  if (storage.use_count() > 1) {
    storage = std::make_shared<StorageType>(*storage);
    hasEverCopiedStorage = true;
  }
}

@implementation DIdentifierMutableDictionary {
  SharedIdentifierStorage _storage;
  BOOL _hasEverCopiedStorage;
}

- (instancetype)init
{
  if (self = [super init]) {
    _storage = std::make_shared<IdentifierDictionaryType>();
  }
  return self;
}

+ (instancetype)identifierDictionaryFromNSDictionary:(nullable NSDictionary<NSNumber *, id> *)nsDictionary
{
  DIdentifierMutableDictionary *identifierDict = [DIdentifierMutableDictionary new];
  [identifierDict addEntriesFromNSDictionary:nsDictionary];
  return identifierDict;
}

+ (instancetype)mutableCopyOf:(nullable DIdentifierDictionary *)otherDictionary
{
  DIdentifierMutableDictionary *identifierDict = [DIdentifierMutableDictionary new];
  if (otherDictionary) {
    [identifierDict addEntriesFrom:otherDictionary];
  }
  return identifierDict;
}

- (nullable id)objectAtIndexedSubscript:(DEIdentifier)identifier
{
  return folly::get_default(*_storage, identifier, nil);
}

- (nullable id)objectForIdentifier:(DEIdentifier)identifier
{
  return self[identifier];
}

- (void)setObject:(nullable id)anObject atIndexedSubscript:(DEIdentifier)identifier
{
  copyIfNotUnique(_storage, _hasEverCopiedStorage);
  if (anObject) {
    (*_storage)[identifier] = anObject;
  } else {
    _storage->erase(identifier);
  }
}

- (void)setObject:(nullable id)anObject forIdentifier:(DEIdentifier)identifier
{
  self[identifier] = anObject;
}

- (void)reserveCapacity:(NSUInteger)capacity
{
  _storage->reserve(capacity);
}

- (NSUInteger)count
{
  return _storage->size();
}

- (DIdentifierDictionary *)immutableCopy
{
  return [[DIdentifierDictionary alloc] initWithStorage:_storage];
}

- (instancetype)copyWithZone:(NSZone *)zone
{
  auto *const dict = [DIdentifierMutableDictionary new];
  // NOTE: We can just copy the std::shared_ptr here because this object does copy on write.
  // So this will increase the use count to trigger a copy when a write needs to happen.
  dict->_storage = _storage;
  return dict;
}

- (void)enumerateObjects:(void(NS_NOESCAPE ^)(DEIdentifier identifier, id object, BOOL *stop))block
{
  BOOL stop = NO;
  for (const auto &it : *_storage) {
    block(it.first, it.second, &stop);
    if (stop) {
      break;
    }
  }
}

- (void)addEntriesFrom:(nullable DIdentifierDictionary *)otherDictionary
{
  if (otherDictionary.count == 0) {
    return;
  }
  if (_storage->empty()) {
    // When we are empty, we can discard our storage and just get a reference to the other dictionary's storage.
    // Later, copy-on-write will kick in which does a more efficient copy in C++
    _storage = [otherDictionary _sharedStoragePointer];
  } else {
    copyIfNotUnique(_storage, _hasEverCopiedStorage);
    auto &storage = *_storage;
    [otherDictionary enumerateObjects:^void(DEIdentifier identifier, id _Nonnull object, BOOL *stop) {
      storage[identifier] = object;
    }];
  }
}

- (void)addEntriesFromNSDictionary:(nullable NSDictionary<NSNumber *, id> *)nsDictionary
{
  if (nsDictionary.count == 0) {
    return;
  }
  if ([nsDictionary isKindOfClass:[DIdentifierDictionary class]]) {
    // If this NSDictionary is actually a DIdentifierDictionary we can use the more efficient methods
    // which don't do any NSNumber wrapping / unwrapping
    [self addEntriesFrom:static_cast<DIdentifierDictionary *>(nsDictionary)];
  } else {
    copyIfNotUnique(_storage, _hasEverCopiedStorage);
    auto &storage = *_storage;
    [nsDictionary enumerateKeysAndObjectsUsingBlock:^(NSNumber *_Nonnull key, id _Nonnull obj, BOOL *_Nonnull stop) {
      storage[key.deIdentifierValue] = obj;
    }];
  }
}

- (void)removeEntriesForIdentifiers:(nullable NSSet<NSNumber *> *)identifiersToRemove
{
  if (identifiersToRemove.count == 0) {
    return; // Early out without a copy-on-write if nil or empty
  }

  copyIfNotUnique(_storage, _hasEverCopiedStorage);
  for (NSNumber *identifier in identifiersToRemove) {
    _storage->erase(identifier.deIdentifierValue);
  }
}

- (BOOL)_hasSharedStorage
{
  return _storage.use_count() > 1;
}

- (BOOL)_hasEverCopiedStorage
{
  return _hasEverCopiedStorage;
}

- (NSString *)description
{
  NSMutableString *contents = [NSMutableString stringWithString:@""];
  [self enumerateObjects:^(DEIdentifier identifier, id _Nonnull object, BOOL *_Nonnull stop) {
    if (contents.length != 0) {
      [contents appendString:@"\n"];
    }
    [contents appendFormat:@"  %llu: %@", identifier, object];
  }];
  return [NSString stringWithFormat:@"<%@ %p count: %lu>\n{\n%@\n}", self.class, self, self.count, contents];
}

@end

NS_ASSUME_NONNULL_END
