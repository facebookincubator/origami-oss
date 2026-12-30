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

#import "DETemplateRecipe.h"

#import <DEReportObjC/DEReportObjC.h>
#import <Model/DEComposition.h>
#import <Model/DELayer+Utils.h>
#import <Model/DELayerHierarchy.h>
#import <Model/DEPatchModel+Search.h>
#import <Model/DEPortModel.h>
#import <Model/DETypeInfo.h>
#import <Utils/DESafeAccess.h>
#import <Utils/NSArray+DAdditions.h>

#import "DEDocument.h"
#import "DEInsertionModel+Mutations.h"
#import "DEModelController.h"
#import "DETemplateRecipeValueResolvers.h"

NSURL *DETemplateRecipeURLForTemplateURL(NSURL *templateUrl)
{
  return [[templateUrl URLByDeletingPathExtension] URLByAppendingPathExtension:@"json"];
}

static DEPatchInstance *_Nullable DEResolveLayerForPath(NSString *path, DEPatchContainer *root)
{
  __block DEPatchInstance *_Nullable result = nil;
  [root.layerHierarchy enumerateChildren:^(DELayer *_Nonnull layer,
                                           DELayer *_Nonnull parent,
                                           DELayer *_Nullable maskedBy,
                                           NSUInteger level,
                                           BOOL *_Nonnull stop) {
    if (const auto layerPatch = [root findPatchWithIdentifier:layer.identifier]) {
      // TODO implement path instead of direct string matching
      if ([layerPatch.name isEqualToString:path]) {
        result = layerPatch;
        *stop = YES;
      }
    }
  }];

  return result;
}

static DEPortModel *_Nullable DEResolvePortForPath(NSString *path, DEPatchInstance *layer)
{
  return [layer findInputPortWithName:path];
}

static NSDictionary<NSNumber *, DEValue *> *DEParseLayerObjectJSON(NSDictionary<NSString *, id> *json,
                                                                   DEPatchContainer *root)
{
  const auto portValues = [NSMutableDictionary<NSNumber *, DEValue *> new];

  for (NSDictionary *dic in json) {
    NSString *name = DESafeCastToClass(dic[@"path"], NSString);
    NSArray<NSDictionary *> *props = DESafeArray(dic[@"props"]);
    if (!name || !props) {
      DECReportMustFix(@"Malformed JSON %@", dic);
      continue;
    }

    // resolve layer path
    if (const auto layer = DEResolveLayerForPath(name, root)) {
      // resolve value
      for (NSDictionary *propJSON in props) {
        if (const auto propPort = DEResolvePortForPath(propJSON[@"path"], layer)) {
          if (const auto valueResolver = DETemplateRecipeValueResolverForJSON(propJSON, propPort.typeInfo.type)) {
            portValues[@(propPort.identifier)] = valueResolver.value;
          } else {
            DECReportMustFix(@"Failed to get value resolver for %@", propJSON);
            continue;
          }
        } else {
          DECReportMustFix(@"Failed to parse property for %@", propJSON);
          continue;
        }
      }
    } else {
      DECReportMustFix(@"Can't resolve the layer for %@", name);
    }
  }
  return portValues;
}

@implementation DETemplateRecipe {
  NSDictionary<NSString *, id> *_json;
}

- (instancetype)initWithContentsOfURL:(NSURL *)url
{
  const auto data = [NSData dataWithContentsOfURL:url];
  if (!data) {
    return nil;
  }
  return [self initWithData:data];
}

- (instancetype)initWithData:(NSData *)jsonData
{
  self = [super init];
  if (!self) {
    return nil;
  }

  const id object = [NSJSONSerialization JSONObjectWithData:jsonData options:0 error:nil];
  if (![object isKindOfClass:NSDictionary.class]) {
    return nil;
  }

  _json = object;

  return self;
}

- (void)applyToDocument:(DEDocument *)document
             completion:(nullable DEDocumentTemplateRecipeApplicationHandler)completion
{
  DEInsertionModel *im = [document.modelController insertionModelForRootWithCurrentFocus:nil];
  const auto layerValues = im ? DEParseLayerObjectJSON(_json[@"layers"], im.patch) : nil;

  if (layerValues.count) {
    im = [im addValues:layerValues];
    [document.modelController insertInsertionModel:im priorityRenderer:nil error:nil];
  }
  if (completion) {
    completion();
  }
}

@end
