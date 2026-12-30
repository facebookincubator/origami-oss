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

#import "DEJSONSourceEditor.h"

#import <DEReportObjC/DEReportObjC.h>
#import <EngineTypeAdapter/DResourceReference.h>
#import <EngineTypeAdapter/objc_interop.h>
#import <OrigamiStyles/NSColor+DEColors.h>
#import <OrigamiStyles/NSFont+DEFonts.h>
#import <Utils/DESafeAccess.h>
#import <Utils/NSArray+DAdditions.h>
#import <Utils/NSDictionary+DAdditions.h>
#import <dispatch/dispatch.h>

#import "DEJSONSyntaxHighlighter.h"

static id packError(NSError *const error, NSString *const content);

static BOOL DEURLHasSupportedScheme(NSURL *const url)
{
  NSString *const scheme = url.scheme.lowercaseString;
  return [scheme isEqualToString:@"http"] || [scheme isEqualToString:@"https"];
}

// This object only holds the NSRange, NSRect and the URL for a much faster comparison while mouse is moving
@interface DETextLinkMatch : NSObject
@property (nonatomic, readonly) NSRange range;
@property (nonatomic, readonly) NSRect rect;
@property (atomic, readonly, copy) NSURL *url;
+ (DETextLinkMatch *)textLinkMatchWithURL:(NSURL *)url range:(NSRange)range andRect:(NSRect)rect;
@end

@implementation DETextLinkMatch

- (instancetype)initWithURL:(NSURL *)url range:(NSRange)range andRect:(NSRect)rect
{
  if (self = [super init]) {
    _url = [url copy];
    _rect = rect;
    _range = range;
  }
  return self;
}

+ (DETextLinkMatch *)textLinkMatchWithURL:(NSURL *)url range:(NSRange)range andRect:(NSRect)rect
{
  return [[DETextLinkMatch alloc] initWithURL:url range:range andRect:rect];
}

@end

@interface DEJSONSourceEditor () <NSTextViewDelegate>
@end

@implementation DEJSONSourceEditor {
  DETextLinkMatch *_currentLinkMatch;
  NSArray<DETextLinkMatch *> *_urlMatches;
  NSAttributedString *_placeHolderAttrString;
  NSEvent *_lastEvent;
  BOOL _beganEditing;
  NSArray<DEJSONHighlightComponent *> *_highlights;
}

#pragma mark - Setup

- (void)_setup
{
  _highlights = nil;
  [self setDelegate:self];
  [[self textStorage] setFont:[NSFont fbeMonospaceJSONFont]];
  [self setFont:[NSFont fbeMonospaceJSONFont]];
  [self setSmartInsertDeleteEnabled:NO];
  [self setAutomaticQuoteSubstitutionEnabled:NO];
  [self setAutomaticDashSubstitutionEnabled:NO];
  [self setAutomaticTextReplacementEnabled:NO];
  [self setAutomaticSpellingCorrectionEnabled:NO];
  [self setAllowsUndo:YES];
  [self setPlaceHolderString:@"{\n  Write your JSON here...\n}"];
}

#pragma mark - Initializers

- (instancetype)initWithFrame:(NSRect)frame
{
  if ((self = [super initWithFrame:frame])) {
    [self _setup];
  }
  return self;
}

- (instancetype)initWithCoder:(NSCoder *)coder
{
  if ((self = [super initWithCoder:coder])) {
    [self _setup];
  }
  return self;
}

- (BOOL)validateUserInterfaceItem:(id<NSValidatedUserInterfaceItem>)anItem
{
  if (anItem.action == @selector(paste:)) {
    if (!self.isEditable) {
      return NO;
    }
    auto *const pasteboardTypes = [NSPasteboard generalPasteboard].types;
    auto *const supportedTypes = @[
// Note: While this type is deprecated, not listing it will result in not being
// able to read the majority of text from the pasteboard.
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
      NSStringPboardType,
#pragma clang diagnostic pop
      NSPasteboardTypeString,
    ];
    return [self preferredPasteboardTypeFromArray:pasteboardTypes restrictedToTypesFromArray:supportedTypes] != nil;
  }
  return [super validateUserInterfaceItem:anItem];
}

#pragma mark - Properties

- (void)setPlaceHolderString:(NSString *)placeHolderString
{
  _placeHolderString = [placeHolderString copy];
  NSDictionary *placeHolderAttributes = @{
    NSForegroundColorAttributeName : [NSColor textColor],
    NSBackgroundColorAttributeName : [NSColor clearColor],
    NSFontAttributeName : [NSFont fbeMonospaceJSONFont]
  };
  _placeHolderAttrString = [[NSAttributedString alloc] initWithString:placeHolderString
                                                           attributes:placeHolderAttributes];
  [self setNeedsDisplay:YES];
}

- (void)paste:(id)sender
{
  // Always copy the text as plain, so we can colour it with the syntax highlight
  [self pasteAsPlainText:sender];
}

- (void)setEditable:(BOOL)editable
{
  [super setEditable:editable];
  [self performSyntaxHighlight];
}

#pragma mark - Syntax Highlight

- (NSDictionary<NSAttributedStringKey, id> *)_regularAttributes
{
  return @{
    NSForegroundColorAttributeName : [NSColor textColor],
    NSBackgroundColorAttributeName : [NSColor clearColor],
    NSFontAttributeName : [NSFont fbeMonospaceJSONFont]
  };
}

- (DEJSONSyntaxHighlighter *)_createConfiguredSyntaxHighlighter
{
  DEJSONSyntaxHighlighter *syntaxHighlighter = [DEJSONSyntaxHighlighter syntaxHighlighter];

  // TODO: We should define separate colors for the highlighter and not rely on patch comment colors
  syntaxHighlighter.keyAttributes = @{
    NSForegroundColorAttributeName : [NSColor deGrayCommentColor],
    NSFontAttributeName : [NSFont fbeMonospaceJSONFont]
  };

  syntaxHighlighter.valueAttributes = @{
    NSForegroundColorAttributeName : [NSColor deBlueCommentColor],
    NSFontAttributeName : [NSFont fbeMonospaceJSONFont]
  };

  syntaxHighlighter.numberAttributes = @{
    NSForegroundColorAttributeName : [NSColor deGreenCommentColor],
    NSFontAttributeName : [NSFont fbeMonospaceJSONFont]
  };

  syntaxHighlighter.errorAttributes = @{
    NSForegroundColorAttributeName : [NSColor whiteColor],
    NSBackgroundColorAttributeName : [NSColor deRedCommentColor],
    NSFontAttributeName : [NSFont fbeMonospaceJSONFont]
  };

  syntaxHighlighter.regularAttributes = [self _regularAttributes];

  return syntaxHighlighter;
}

- (void)_computeSyntaxHighlight
{
  NSString *text = self.string;
  DEJSONSyntaxHighlighter *syntaxHighlighter = [self _createConfiguredSyntaxHighlighter];
  _highlights = [syntaxHighlighter highlightComponentsFromString:text];
}

- (void)invalidateAndPerformSyntaxHighlight
{
  [self _computeSyntaxHighlight];
  [self performSyntaxHighlight];
}

- (void)performSyntaxHighlight
{
  NSTextStorage *textStorage = self.textStorage;

  if (_highlights == nil) {
    [self _computeSyntaxHighlight];
  }

  NSRange visibleRange = [DEJSONSyntaxHighlighter visibleCharacterRangeForTextView:self];

  [textStorage addAttributes:[self _regularAttributes] range:visibleRange];

  auto *dummyComponent = [DEJSONHighlightComponent componentWithAttribute:@{} andRange:visibleRange];

  // _highlights can have dozens of thousands of components, but we probably only need to apply at most 100.
  // The components are already sorted, so we can find the first component to apply with a binary search.
  NSUInteger index = [_highlights indexOfObject:dummyComponent
                                  inSortedRange:NSMakeRange(0, _highlights.count)
                                        options:NSBinarySearchingFirstEqual
                                usingComparator:^NSComparisonResult(DEJSONHighlightComponent *_Nonnull obj1,
                                                                    DEJSONHighlightComponent *_Nonnull obj2) {
                                  NSRange intersection = NSIntersectionRange(obj1.range, obj2.range);
                                  if (intersection.length > 0) {
                                    return NSOrderedSame;
                                  } else if (obj1.range.location > obj2.range.location) {
                                    return NSOrderedDescending;
                                  } else {
                                    return NSOrderedAscending;
                                  }
                                }];

  if (index == NSNotFound) {
    return;
  }

  for (NSUInteger i = index; i < _highlights.count; i++) {
    DEJSONHighlightComponent *component = _highlights[i];
    NSRange intersection = NSIntersectionRange(component.range, visibleRange);
    if (intersection.length > 0) {
      if (!self.editable && self.desaturateOnReadOnly) {
        [component desaturate];
      }
      [textStorage addAttributes:component.attribute range:component.range];
    } else {
      // After we found the first component that doesn't intersect with the visible range we can
      // stop processing everything after that as the hightlight components are sorted by range.
      break;
    }
  }
}

#pragma mark - Placeholder

- (void)drawRect:(NSRect)rect
{
  [super drawRect:rect];
  if (self.placeHolderString.length > 0 && [[self string] isEqualToString:@""]) {
    [_placeHolderAttrString drawAtPoint:self.textContainerOrigin];
  }
}

#pragma mark - URL Detection

- (NSRect)rectFromRange:(NSRange)range
{
  NSRange glyphRange;
  NSLayoutManager *layoutManager = [self layoutManager];
  NSTextContainer *textContainer = [self textContainer];
  NSPoint containerOrigin = [self textContainerOrigin];

  glyphRange = [layoutManager glyphRangeForCharacterRange:range actualCharacterRange:NULL];
  NSRect rect = [layoutManager boundingRectForGlyphRange:glyphRange inTextContainer:textContainer];

  // Convert from container coordinates to view
  // coordinates
  rect = NSOffsetRect(rect, +containerOrigin.x, +containerOrigin.y);
  return rect;
}

- (DETextLinkMatch *)linkMatchWithinPoint:(NSPoint)point
{
  for (DETextLinkMatch *linkMatch in _urlMatches) {
    if (NSPointInRect(point, linkMatch.rect)) {
      return linkMatch;
    }
  }
  return nil;
}

- (NSArray<DETextLinkMatch *> *)_generateLinkMatchesWithRect
{
  // Matches are filtered to HTTP and HTTPS below before they become interactive links.
  // @patternlint-disable-next-line no-nsdatadetector
  NSDataDetector *const detector = [[NSDataDetector alloc] initWithTypes:NSTextCheckingTypeLink error:nil];
  NSArray<NSTextCheckingResult *> *const simpleMatches = [detector matchesInString:self.string
                                                                           options:0
                                                                             range:NSMakeRange(0, self.string.length)];
  NSMutableArray<DETextLinkMatch *> *mutableTextLinkMatch = [NSMutableArray arrayWithCapacity:simpleMatches.count];
  for (NSTextCheckingResult *match in simpleMatches) {
    if (match.resultType == NSTextCheckingTypeLink && DEURLHasSupportedScheme(match.URL)) {
      [mutableTextLinkMatch addObject:[DETextLinkMatch textLinkMatchWithURL:match.URL
                                                                      range:match.range
                                                                    andRect:[self rectFromRange:match.range]]];
    }
  }
  return mutableTextLinkMatch;
}

- (NSDictionary *)hyperLinkAttributeFromURL:(NSURL *)url
{
  NSDictionary *hyperLinkAttribure = @{
    NSLinkAttributeName : [url absoluteString],
    NSForegroundColorAttributeName : [NSColor deBlueCommentColor],
    NSUnderlineStyleAttributeName : @(NSUnderlineStyleSingle)
  };

  return hyperLinkAttribure;
}

- (void)removeCurrentLink
{
  if (_currentLinkMatch) {
    [[NSCursor pointingHandCursor] pop];
    [self.textStorage removeAttribute:NSLinkAttributeName range:_currentLinkMatch.range];
    [self.textStorage removeAttribute:NSUnderlineStyleAttributeName range:_currentLinkMatch.range];
  }
}

- (void)insertLinkWhenMatchesEvent:(NSEvent *)theEvent
{
  NSPoint pos = [self convertPoint:[theEvent locationInWindow] fromView:nil];
  DETextLinkMatch *linkMatch = [self linkMatchWithinPoint:pos];
  if (linkMatch) {
    if (![_currentLinkMatch isEqual:linkMatch]) {
      [self removeCurrentLink];
      [self.textStorage addAttributes:[self hyperLinkAttributeFromURL:linkMatch.url] range:linkMatch.range];
      _currentLinkMatch = linkMatch;
      [[NSCursor pointingHandCursor] push];
    }
  } else {
    [self removeCurrentLink];
    _currentLinkMatch = nil;
  }
}

- (void)mouseMoved:(NSEvent *)theEvent
{
  if (theEvent.timestamp - _lastEvent.timestamp > 0.0) {
    _lastEvent = theEvent;
    if ([theEvent modifierFlags] & NSEventModifierFlagCommand) {
      [self insertLinkWhenMatchesEvent:theEvent];
    } else if (_currentLinkMatch) {
      // Clear the current state
      [self removeCurrentLink];
      _currentLinkMatch = nil;
    }
  }
}

- (void)flagsChanged:(NSEvent *)theEvent
{
  if ([theEvent modifierFlags] & NSEventModifierFlagCommand) {
    _urlMatches = [self _generateLinkMatchesWithRect];
    [self insertLinkWhenMatchesEvent:_lastEvent];
  } else if (!([theEvent modifierFlags] & NSEventModifierFlagCommand)) {
    [self removeCurrentLink];
    _currentLinkMatch = nil;
  }
}

#pragma mark - NSTextFieldDelegate

- (void)textDidBeginEditing:(NSNotification *)notification
{
  [_sourceDelegate JSONSourceEditorDidBeginEditing:self];
  _beganEditing = YES;
}

- (void)textDidChange:(NSNotification *)notification
{
  __weak auto weakSelf = self;
  dispatch_after(
    dispatch_time(DISPATCH_TIME_NOW, static_cast<int64_t>(NSEC_PER_SEC / 60.0)), dispatch_get_main_queue(), ^{
      auto strongSelf = weakSelf;
      if (!strongSelf) {
        return;
      }
      [strongSelf.sourceDelegate JSONSourceEditorDidEdit:strongSelf];
    });

  [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(refreshSyntax) object:nil];
  [self performSelector:@selector(refreshSyntax) withObject:nil afterDelay:0.25];
}

- (void)refreshSyntax
{
  [self _computeSyntaxHighlight];
  [self performSyntaxHighlight];
}

- (void)textDidEndEditing:(NSNotification *)notification
{
  // We do not want the undo actions for this editor to persist, as attempting to call them will crash
  // as this editor will no longer exist. We can safely just remove them all since we do not need to
  // undo the intermediate changes in the editor after it is closed.
  [self.undoManager removeAllActionsWithTarget:self.textStorage];

  if (_beganEditing) {
    [_sourceDelegate JSONSourceEditorDidEndEditing:self];
  }
}

- (void)setDelegate:(id<NSTextViewDelegate>)delegate
{
  [super setDelegate:delegate];

  DEReportWarningIfFalse(
    [delegate isKindOfClass:[DEJSONSourceEditor class]],
    @"If you override the delegate of DEJSONSourceEditor you are required to invoke -performSyntaxHighlight yourself.");
}

#pragma mark - Read

- (id)jsonWithReadingOptions:(NSJSONReadingOptions)readingOptions
{
  NSString *text = [self.string stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
  if (text.length == 0) {
    return [NSNull null];
  }

  NSError *error = nil;
  NSData *const data = [text dataUsingEncoding:NSUTF8StringEncoding];
  id json = [NSJSONSerialization JSONObjectWithData:data options:readingOptions error:&error];
  if (error) {
    json = packError(error, text);
  } else {
    json = [self _convertToUnstructuredValue:json];
  }
  return json;
}

#pragma mark - Write

- (void)setJSON:(nullable id)unstructuredValue withWritingOptions:(NSJSONWritingOptions)writingOptions
{
  id const json = [self _convertFromUnstructuredValue:unstructuredValue];

  // default string if no unstructured data
  NSString *JSONString = @"";

  BOOL isEmptyString = NO;
  if (NSString *const asString = DESafeCastToClass(json, NSString)) {
    isEmptyString = ([asString stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]].length <= 0);
  }
  if (!isEmptyString && json != nil && json != [NSNull null]) {
    NSError *jsonError = nil;
    NSData *const unstructuredData = [NSJSONSerialization dataWithJSONObject:json
                                                                     options:writingOptions
                                                                       error:&jsonError];
    if (jsonError) {
      // Error so not valid JSON and JSON will just be empty string.
    } else if (NSString *const contentError = unpackError(json)) {
      JSONString = contentError;
    } else {
      JSONString = [[NSString alloc] initWithData:unstructuredData encoding:NSUTF8StringEncoding];
    }
  }
  // Removing the escaped / added by JSONSerializer
  JSONString = [JSONString stringByReplacingOccurrencesOfString:@"\\/" withString:@"/"];

  // Set it on the text storage.
  [self.textStorage setAttributedString:[[NSAttributedString alloc] initWithString:JSONString]];
  [self invalidateAndPerformSyntaxHighlight];
}

#pragma mark - Conversion

// Converts from Unstructured representation to what JSON Editor can understand.
- (id)_convertFromUnstructuredValue:(id)unstructuredObj
{
  if (JSONObj *const asDictionary = DESafeDictionary(unstructuredObj)) {
    return [asDictionary mapObjects:^id _Nullable(id _Nonnull key, id _Nonnull obj, BOOL *_Nonnull stop) {
      return [self _convertFromUnstructuredValue:obj];
    }];
  } else if (JSONArr *const asArray = DESafeArray(unstructuredObj)) {
    return [asArray map:^id _Nullable(id _Nonnull obj) {
      return [self _convertFromUnstructuredValue:obj];
    }];
  } else if (DResourceReference *const resourceReference = DESafeCastToClass(unstructuredObj, DResourceReference)) {
    // NOTE: We do not render these here, yet, so just show the type name so users know something is there.
    // If someone edits JSON with this, it will just become that string for now until we support editing with these.
    return diamond::toNSString(std::string(diamond::engine::EnumNameType(resourceReference.type)));
  } else {
    return unstructuredObj;
  }
}

// Converts from what JSON Editor can understand back to Unstructured.
- (id)_convertToUnstructuredValue:(id)unstructuredObj
{
  // We will just lose resources for now if you edit, which is okay.
  return unstructuredObj;
}

@end

#pragma mark - Error Packing

// Arbitrary hash that we insert into the packed error and check for when unpacking.
static NSString *const kDEJSONErrorHash = @"1f19e3b4d123b9ebce76e882bd597959";

NSString *unpackError(id json)
{
  if (NSDictionary<NSString *, id> *asDict = DESafeDictionary(json)) {
    if ([asDict objectForKey:@"Error"] && [asDict objectForKey:@"hash"] &&
        [[asDict objectForKey:@"hash"] isEqualToString:kDEJSONErrorHash]) {
      return asDict[@"content"];
    }
  }
  return nil;
}

/// "Packs" an error into a JSON response so that it can be passed along and read with unpackError().
static id packError(NSError *const error, NSString *const content)
{
  return @ {
    @"Error" : error.description,
    @"content" : content,
    @"hash" : kDEJSONErrorHash,
  };
}
