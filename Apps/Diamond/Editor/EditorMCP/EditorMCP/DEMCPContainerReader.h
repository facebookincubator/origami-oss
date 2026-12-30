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

#import <EditorMCP/DEMCPIdentifierNames.h>
#import <Model/DEEngineTypes.h>
#import <Utils/DDefines.h>

@class DECommentMembership;
@class DEMCPValueEncoder;
@class DEPatchContainer;
@class DEPortModel;
@class DEValue;
@protocol DEPatchTypeVarianceResolver;

NS_ASSUME_NONNULL_BEGIN

/**
 Renders one container (the root or a component) in the MCP read format (`Docs/plans/OrigamiMCPReadFormat.md`).

 Each patch shows its compact `id`, `prototype`, `name`, its `type` when it can change (describe's `variableTypes`; needs
 `typeVarianceResolver`), `inputCount` / `outputCount` when its repeating ports can be added or removed, and only the inputs
 that deviate: a static value different from
 the port's default, or an incoming connection as `{ "from": "<id>.<output>" }`. Ports are keyed by name, `In[n]` /
 `Out[n]` when unnamed and `Name#n` when a name repeats. Inside a component, the patches that publish its inputs and
 outputs (`builtin.group.input` / `builtin.group.output`) carry `"publishes": "<port>"`.

 Layers are listed in `layers`, front to back, with `children` and, on masks, the `masked` layers. A layer port with only
 some components bound folds its hidden vector patch in: `{ "X": 310, "Y": { "from": … } }`. A child's port driven by its
 parent component's Virtual Sublayer reads `{ "controlledBy": "<instance id>" }`. Comments are listed in `comments`.
 */
D_FINAL_CLASS
@interface DEMCPContainerReader : NSObject

D_INIT_AND_NEW_UNAVAILABLE

- (instancetype)initWithContainer:(DEPatchContainer *)container
                 staticPortValues:(NSDictionary<NSNumber *, DEValue *> *)staticPortValues
               identifierRegistry:(id<DEMCPIdentifierNames>)identifierRegistry
                     valueEncoder:(DEMCPValueEncoder *)valueEncoder
                commentMembership:(nullable DECommentMembership *)commentMembership
             typeVarianceResolver:(nullable id<DEPatchTypeVarianceResolver>)typeVarianceResolver
  NS_DESIGNATED_INITIALIZER;

/// For a component: `kind` (`patch` or `layer`), `documentation` when set, and the `inputs` and `outputs` the user sees, each
/// with `name`, `type`, `default`, `min` / `max` when set, `options` for enums, and `tag` only on a layer component's
/// Enable input. Empty for the root.
- (NSDictionary<NSString *, id> *)interface;

- (NSArray<NSDictionary<NSString *, id> *> *)patches;

- (NSArray<NSDictionary<NSString *, id> *> *)layers;

/// Each comment's `id`, `title`, `color` and the ids it directly `contains` (patches and nested comments), from
/// `-[DEModelController commentMembershipForContainer:]`.
- (NSArray<NSDictionary<NSString *, id> *> *)comments;

@end

/// The read-format key of each port: its name, `<prefix>[index]` when unnamed (`In` for inputs, `Out` for outputs),
/// `Name#n` for the n-th repeat of a name.
FOUNDATION_EXPORT NSArray<NSString *> *DEMCPPortKeys(NSArray<DEPortModel *> *ports, NSString *unnamedPrefix);

/// A component input's loop behavior as the port inspector names it: "Loop the Component" or "Pass into Component".
FOUNDATION_EXPORT NSString *DEMCPLoopBehaviorLabel(DEPortLoopBehavior loopBehavior);

NS_ASSUME_NONNULL_END
