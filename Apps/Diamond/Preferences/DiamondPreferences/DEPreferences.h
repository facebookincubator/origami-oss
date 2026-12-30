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

#import <PreferencesBase/DEPreferencesBase.h>
#import <Utils/DDefines.h>

NS_ASSUME_NONNULL_BEGIN

/**
 DEPreferences wraps NSUserDefaults for preferences.

 Preferences should be added/removed/modified in Apps/Diamond/Preferences/preferences.json.
 Buck will autogenerate DEPreferencesBase for you based on that JSON file.
 */
@interface DEPreferences : DEPreferencesBase

/// Returns an array of all available preference objects.
@property (class, nonatomic, readonly, strong) NSArray<DEPreference *> *allPreferenceObjects;

/// Returns the preference object for the given preference key.
/// Returns the preference for a registered key, or nil if the key is unknown.
+ (nullable DEPreference *)preferenceForKey:(NSString *)key;

/// Returns a dictionary to be used to log a snapshot to analytics.
@property (class, nonatomic, readonly, strong) NSDictionary<NSString *, NSString *> *analyticsSnapshot;

@end

NS_ASSUME_NONNULL_END
