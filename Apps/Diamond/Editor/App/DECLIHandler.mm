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

#import "DECLIHandler.h"

#import <Foundation/Foundation.h>

#import <Common/NSURL+OrigamiDocument.h>
#import <Engine/core/builtins.h>
#import <EngineBridge/DEBuiltinLibrary.h>
#import <FlatBuffersUtils/DEFlatBuffersJSONConverter.h>
#import <Model/DEModelWireModel.h>
#import <Model/DEPatchModel.h>
#include <diamond/foundation/graph.h>
#include <diamond/foundation/graph_generated.h>
#include <diamond/foundation/types_generated.h>

#import "DEPatchImageExporter.h"

static void printUsage(void)
{
  printf("Origami Studio CLI\n");
  printf("\n");
  printf("Usage:\n");
  printf("  OrigamiStudio --convert <input> --output <output>\n");
  printf("  OrigamiStudio --dump-prototypes --output <dir>\n");
  printf("  OrigamiStudio --render-patches <prototypes|all> --output <dir> [--appearance light|dark]\n");
  printf("\n");
  printf("Examples:\n");
  printf("  OrigamiStudio --convert file.origami --output file.json\n");
  printf("  OrigamiStudio --convert file.diamond --output file.json\n");
  printf("  OrigamiStudio --convert file.json --output file.diamond\n");
  printf("  OrigamiStudio --dump-prototypes --output ./patchf_json\n");
  printf("  OrigamiStudio --render-patches builtin.bouncy,builtin.math.add --output ./shots\n");
  printf("\n");
  printf("Options:\n");
  printf("  --convert <path>    Input file (.origami, .diamond, or .json)\n");
  printf("  --dump-prototypes   Write every registered patch prototype as JSON\n");
  printf("  --render-patches    Write each patch's image and port rects (comma list or all)\n");
  printf("  --appearance        light or dark (default dark) for --render-patches\n");
  printf("  --output <path>     Output file, or output directory when dumping or rendering\n");
  printf("  --help              Show this help message\n");
}

static void convertOrigamiToJSON(NSURL *inputURL, NSURL *outputURL)
{
  NSError *error = nil;

  BOOL isTemporal = NO;
  NSURL *bundleURL = [inputURL origamiFileURL:&isTemporal error:&error];
  if (error || !bundleURL) {
    fprintf(stderr, "Error: Failed to open input file: %s\n", error.localizedDescription.UTF8String);
    return;
  }

  NSURL *graphURL = [bundleURL URLByAppendingPathComponent:@"graph"];
  NSData *graphData = [NSData dataWithContentsOfURL:graphURL options:0 error:&error];
  if (error || !graphData) {
    fprintf(stderr, "Error: Failed to read graph file: %s\n", error.localizedDescription.UTF8String);
    if (isTemporal) {
      [[NSFileManager defaultManager] removeItemAtURL:bundleURL error:nil];
    }
    return;
  }

  DEFlatBuffersJSONConverter *converter = [DEFlatBuffersJSONConverter origamiFileConverter];
  NSString *json = [converter jsonFromFlatBufferData:graphData error:&error];

  if (isTemporal) {
    [[NSFileManager defaultManager] removeItemAtURL:bundleURL error:nil];
  }

  if (error || !json) {
    fprintf(stderr, "Error: Failed to convert to JSON: %s\n", error.localizedDescription.UTF8String);
    return;
  }

  BOOL success = [json writeToURL:outputURL atomically:YES encoding:NSUTF8StringEncoding error:&error];
  if (!success || error) {
    fprintf(stderr, "Error: Failed to write output file: %s\n", error.localizedDescription.UTF8String);
    return;
  }

  fprintf(stdout, "Successfully converted %s to %s\n", inputURL.path.UTF8String, outputURL.path.UTF8String);
}

static void convertJSONToOrigami(NSURL *inputURL, NSURL *outputURL)
{
  NSError *error = nil;

  NSString *json = [NSString stringWithContentsOfURL:inputURL encoding:NSUTF8StringEncoding error:&error];
  if (error || !json) {
    fprintf(stderr, "Error: Failed to read JSON file: %s\n", error.localizedDescription.UTF8String);
    return;
  }

  DEFlatBuffersJSONConverter *converter = [DEFlatBuffersJSONConverter origamiFileConverter];
  NSData *graphData = [converter flatBufferDataFromJSON:json error:&error];
  if (error || !graphData) {
    fprintf(stderr, "Error: Failed to convert JSON to binary: %s\n", error.localizedDescription.UTF8String);
    return;
  }

  NSString *outputExtension = outputURL.pathExtension.lowercaseString;
  BOOL outputIsOrigami = [outputExtension isEqualToString:@"origami"];

  if (outputIsOrigami) {
    fprintf(stderr, "Error: .origami output not yet implemented. Use .diamond instead.\n");
    return;
  } else {
    [[NSFileManager defaultManager] createDirectoryAtURL:outputURL
                             withIntermediateDirectories:YES
                                              attributes:nil
                                                   error:&error];
    if (error) {
      fprintf(stderr, "Error: Failed to create output directory: %s\n", error.localizedDescription.UTF8String);
      return;
    }

    NSURL *graphURL = [outputURL URLByAppendingPathComponent:@"graph"];
    BOOL success = [graphData writeToURL:graphURL atomically:YES];
    if (!success) {
      fprintf(stderr, "Error: Failed to write graph file\n");
      return;
    }

    fprintf(stdout, "Successfully converted %s to %s\n", inputURL.path.UTF8String, outputURL.path.UTF8String);
  }
}

// Writing a packed patch is the same job for a registry prototype and an
// editor-registered main, so both loops go through here.
static BOOL writePrototype(const diamond::engine::Patch &patch, DEFlatBuffersJSONConverter *converter, NSURL *outputURL)
{
  NSString *prototype = [NSString stringWithUTF8String:patch.prototype.c_str()];

  dflatbuffers::FlatBufferBuilder builder;
  builder.Finish(pack(builder, patch));
  NSData *data = [NSData dataWithBytes:builder.GetBufferPointer() length:builder.GetSize()];

  NSError *conversionError = nil;
  NSString *json = [converter jsonFromFlatBufferData:data error:&conversionError];
  if (json == nil) {
    fprintf(stderr,
            "Error: Failed to convert %s: %s\n",
            patch.prototype.c_str(),
            conversionError.localizedDescription.UTF8String);
    return NO;
  }

  NSString *const fileName = [prototype stringByAppendingPathExtension:@"json"];
  if (fileName == nil) {
    fprintf(stderr, "Error: Invalid prototype filename: %s\n", patch.prototype.c_str());
    return NO;
  }
  NSURL *fileURL = [outputURL URLByAppendingPathComponent:fileName];
  NSError *writeError = nil;
  if (![json writeToURL:fileURL atomically:YES encoding:NSUTF8StringEncoding error:&writeError]) {
    fprintf(
      stderr, "Error: Failed to write %s: %s\n", fileURL.path.UTF8String, writeError.localizedDescription.UTF8String);
    return NO;
  }
  return YES;
}

static int dumpPrototypes(NSURL *outputURL)
{
  using namespace diamond::engine;

  NSFileManager *fileManager = [NSFileManager defaultManager];
  NSError *directoryError = nil;
  if (![fileManager createDirectoryAtURL:outputURL
             withIntermediateDirectories:YES
                              attributes:nil
                                   error:&directoryError]) {
    fprintf(stderr, "Error: Failed to create output directory: %s\n", directoryError.localizedDescription.UTF8String);
    return 1;
  }

  DEFlatBuffersJSONConverter *converter = [DEFlatBuffersJSONConverter patchConverter];
  if (!converter) {
    fprintf(stderr, "Error: Failed to initialize the PatchF converter\n");
    return 1;
  }

  const auto registry = getSharedBuiltinRegistry();
  const std::vector<Patch> &prototypes = registry->prototypePatches();

  NSMutableString *manifest = [NSMutableString stringWithString:@"prototype\ttype\tsubtype\n"];
  NSMutableSet<NSString *> *written = [NSMutableSet set];
  // Counted rather than taken from prototypePatches().size(), which no longer
  // accounts for every row once the editor's own mains are written too.
  NSUInteger variantCount = 0;

  for (const auto &patch : prototypes) {
    NSString *prototype = [NSString stringWithUTF8String:patch.prototype.c_str()];

    // The variant port can be an output: Make Point varies on its VEC2 output
    // while both its inputs are scalars. Scanning inputs alone reports FLOAT
    // for all four of its variants and collapses them to one row.
    const Port *variantPort = nullptr;
    for (const auto &port : patch.inputs) {
      if (port.isVariant()) {
        variantPort = &port;
        break;
      }
    }
    if (variantPort == nullptr) {
      for (const auto &port : patch.outputs) {
        if (port.isVariant()) {
          variantPort = &port;
          break;
        }
      }
    }

    TypeInfo typeInfo;
    if (variantPort != nullptr) {
      typeInfo = variantPort->typeInfo;
    } else if (!patch.inputs.empty()) {
      typeInfo = patch.inputs.front().typeInfo;
    } else if (!patch.outputs.empty()) {
      typeInfo = patch.outputs.front().typeInfo;
    }

    [manifest appendFormat:@"%@\t%s\t%d\n", prototype, EnumNameType(typeInfo.type), (int)typeInfo.subtype];
    variantCount++;

    // A patch supporting several types is registered once per variant, but
    // every consumer wants the canonical form, so only the first is written.
    if ([written containsObject:prototype]) {
      continue;
    }
    [written addObject:prototype];

    if (!writePrototype(patch, converter, outputURL)) {
      return 1;
    }
  }

  // Patches the engine executes but the registry does not publish under their
  // own name. The editor registers these by hand so it can give them a
  // distinct prototype and editor data -- every media carrier is one, and
  // prototypePatches() has never seen any of them. Without this they are
  // absent from the corpus, and anything reading a real document meets a
  // patch it has no entry for.
  for (DEBuiltin *main in [DEBuiltinLibrary sharedLibrary].builtinMains) {
    const auto patch = diamond::wirePatchFromPatchModel(main);
    NSString *prototype = [NSString stringWithUTF8String:patch.prototype.c_str()];
    if (!prototype) {
      continue;
    }
    if ([written containsObject:prototype]) {
      continue;
    }
    // The library also holds plugin placeholders -- a `fake_builtin` standing
    // in for a picker entry, with no builtin and no ports. Nothing about one
    // is documentable, so writing it would add an empty entry to the corpus.
    if (patch.inputs.empty() && patch.outputs.empty()) {
      continue;
    }
    [written addObject:prototype];

    TypeInfo editorTypeInfo;
    if (!patch.inputs.empty()) {
      editorTypeInfo = patch.inputs.front().typeInfo;
    } else if (!patch.outputs.empty()) {
      editorTypeInfo = patch.outputs.front().typeInfo;
    }
    [manifest appendFormat:@"%@\t%s\t%d\n", prototype, EnumNameType(editorTypeInfo.type), (int)editorTypeInfo.subtype];
    variantCount++;

    if (!writePrototype(patch, converter, outputURL)) {
      return 1;
    }
  }

  NSURL *manifestURL = [outputURL URLByAppendingPathComponent:@"_manifest.tsv"];
  if (![manifest writeToURL:manifestURL atomically:YES encoding:NSUTF8StringEncoding error:nil]) {
    fprintf(stderr, "Error: Failed to write the manifest\n");
    return 1;
  }

  // The corpus has a vintage, and a build's flavor decides whether the
  // internal-only patches are in it at all, so the same command against two
  // builds legitimately produces different corpora.
  NSBundle *bundle = [NSBundle mainBundle];
  NSDictionary *provenance = @{
    @"appVersion" : [bundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"unknown",
    @"buildNumber" : [bundle objectForInfoDictionaryKey:@"CFBundleVersion"] ?: @"unknown",
    @"internalBuild" : @NO,
    @"harvestedAt" : [[NSISO8601DateFormatter new] stringFromDate:[NSDate date]],
    @"prototypeCount" : @(written.count),
    @"variantCount" : @(variantCount),
  };
  NSData *provenanceData = [NSJSONSerialization dataWithJSONObject:provenance
                                                           options:NSJSONWritingPrettyPrinted
                                                             error:nil];
  NSURL *provenanceURL = [outputURL URLByAppendingPathComponent:@"_harvest.json"];
  if (![provenanceData writeToURL:provenanceURL atomically:YES]) {
    fprintf(stderr, "Error: Failed to write the provenance file\n");
    return 1;
  }

  fprintf(stdout,
          "Wrote %lu prototypes (%lu variants) to %s\n",
          (unsigned long)written.count,
          (unsigned long)variantCount,
          outputURL.path.UTF8String);
  return 0;
}

int DERunCLI(int argc, char *_Nonnull *_Nonnull argv)
{
  @autoreleasepool {
    NSMutableDictionary<NSString *, NSString *> *args = [NSMutableDictionary new];

    for (int i = 1; i < argc; i++) {
      NSString *arg = [NSString stringWithUTF8String:argv[i]];
      if ([arg isEqualToString:@"--convert"] && i + 1 < argc) {
        args[@"convert"] = [NSString stringWithUTF8String:argv[++i]];
      } else if ([arg isEqualToString:@"--output"] && i + 1 < argc) {
        args[@"output"] = [NSString stringWithUTF8String:argv[++i]];
      } else if ([arg isEqualToString:@"--dump-prototypes"]) {
        args[@"dumpPrototypes"] = @"";
      } else if ([arg isEqualToString:@"--render-patches"] && i + 1 < argc) {
        args[@"renderPatches"] = [NSString stringWithUTF8String:argv[++i]];
      } else if ([arg isEqualToString:@"--appearance"] && i + 1 < argc) {
        args[@"appearance"] = [NSString stringWithUTF8String:argv[++i]];
      } else if ([arg isEqualToString:@"--help"]) {
        args[@"help"] = @"";
      }
    }

    if (args[@"help"]) {
      printUsage();
      return 0;
    }

    NSString *inputPath = args[@"convert"];
    NSString *outputPath = args[@"output"];

    if (NSString *renderPatches = args[@"renderPatches"]) {
      if (!outputPath) {
        fprintf(stderr, "Error: --render-patches requires --output <dir>\n");
        printUsage();
        return 1;
      }
      NSArray<NSString *> *prototypes = [renderPatches isEqualToString:@"all"]
        ? DEAllExportablePatchPrototypes()
        : [renderPatches componentsSeparatedByString:@","];
      return DEExportPatchImages(prototypes,
                                 [NSURL fileURLWithPath:outputPath isDirectory:YES],
                                 ![args[@"appearance"] isEqualToString:@"light"]);
    }

    if (args[@"dumpPrototypes"]) {
      if (!outputPath) {
        fprintf(stderr, "Error: --dump-prototypes requires --output <dir>\n");
        printUsage();
        return 1;
      }
      return dumpPrototypes([NSURL fileURLWithPath:outputPath isDirectory:YES]);
    }

    if (!inputPath || !outputPath) {
      fprintf(stderr, "Error: Both --convert and --output are required\n");
      printUsage();
      return 1;
    }

    NSFileManager *fileManager = [NSFileManager defaultManager];
    if (![fileManager fileExistsAtPath:inputPath]) {
      fprintf(stderr, "Error: Input file does not exist: %s\n", inputPath.UTF8String);
      return 1;
    }

    NSURL *inputURL = [NSURL fileURLWithPath:inputPath];
    NSURL *outputURL = [NSURL fileURLWithPath:outputPath];

    NSString *inputExtension = inputURL.pathExtension.lowercaseString;
    NSString *outputExtension = outputURL.pathExtension.lowercaseString;

    BOOL inputIsJSON = [inputExtension isEqualToString:@"json"];
    BOOL outputIsJSON = [outputExtension isEqualToString:@"json"];

    if (inputIsJSON && !outputIsJSON) {
      convertJSONToOrigami(inputURL, outputURL);
    } else if (!inputIsJSON && outputIsJSON) {
      convertOrigamiToJSON(inputURL, outputURL);
    } else {
      fprintf(stderr, "Error: Unsupported conversion. Use .json with .origami or .diamond\n");
      return 1;
    }

    return 0;
  }
}
