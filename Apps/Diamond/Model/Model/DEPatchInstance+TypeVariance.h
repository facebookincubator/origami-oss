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

#import <Model/DEPatchModel.h>
#import <Model/DEValueType.h>

@interface DEPatchInstance (TypeVariance)
@property (nonatomic, readonly) BOOL hasInputCountVariance;
@property (nonatomic, readonly) BOOL hasOutputCountVariance;

/// One of the variant ports to use to get information about the variant port.
@property (nullable, nonatomic, readonly) DEPortModel *modelVariantPort;

// The current type of this model?
@property (nonatomic, readonly) DEValueType typeVariant;
@property (nonatomic, readonly) DEValueSubtype subtypeVariant;

// The number of input/output ports that are of the variant type
@property (nonatomic, readonly) NSInteger inputCountVariant;
@property (nonatomic, readonly) NSInteger outputCountVariant;

/// Returns the ports that are variant. Either the inputs or outputs depending on the patch
/// and removing non-variant ports.
- (nonnull NSArray<DEPortModel *> *)variantPorts;

@end
