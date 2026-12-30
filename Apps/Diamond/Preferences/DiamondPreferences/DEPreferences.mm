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

#import "DEPreferences.h"

#import <Utils/NSArray+DAdditions.h>
#import <Utils/NSDictionary+DAdditions.h>

@implementation DEPreferences

+ (NSArray<DEPreference *> *)allPreferenceObjects
{
  return self.allPreferencesByKey.allValues;
}

+ (nullable DEPreference *)preferenceForKey:(NSString *)key
{
  return self.allPreferencesByKey[key];
}

+ (NSDictionary<NSString *, NSString *> *)analyticsSnapshot
{
  // We will grab a dictionary from the user defaults to make it easy to just grab by the key.
  NSDictionary<NSString *, id> *const userDefaults = [NSUserDefaults standardUserDefaults].dictionaryRepresentation;

  // Build a dictionary with only preferences that have a snapshot key, which means they want to be snapshotted.
  NSMutableDictionary<NSString *, NSString *> *const analyticsSnapshot = [NSMutableDictionary new];
  for (DEPreference *const preference in DEPreferences.allPreferenceObjects) {
    if (NSString *const snapshotKey = preference.snapshotKey) {
      // Note: Grab from user defaults dictionary with key instead of snapshotKey since the key could be
      // different based on the storage_key set for the preference.
      if (const id<NSObject> preferenceValue = userDefaults[preference.key]) {
        // Note: Turn all the values into strings for logging.
        if (NSString *const snapshotValue = preferenceValue.description) {
          analyticsSnapshot[snapshotKey] = snapshotValue;
        }
      }
    }
  }

  return [analyticsSnapshot copy];
}

#pragma mark - Custom overrides

// Add any custom getters/setters here if customAccessors is true in your preference config.

@end
