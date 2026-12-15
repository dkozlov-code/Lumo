// Included in Pet.m. All interaction with AppKit and history stays on the main
// queue.
static NSString *chatModel;
static NSMutableArray<NSDictionary *> *turns;
static NSTextField *composer, *modelBadge;
static NSTextView *transcript;
static NSButton *sendButton;
extern void changeRevision(NSUInteger ticket);
extern char *localAnswer(NSUInteger index, NSUInteger ticket, const char *body,
                         NSUInteger limit);
extern void releaseAnswer(char *answer);
static BOOL request;
static NSUInteger modelIndex;
static NSUInteger revision;
static NSString *pendingText, *notice;

static NSDictionary *message(NSString *role, NSString *content) {
  return @{@"role" : role, @"content" : content};
}
// Reserve space in the 8192-token window for the system prompt, template and
// output. UTF-8 bytes conservatively bound input for these byte-level models.
static void trimTurns(NSMutableArray *list, NSUInteger budget) {
  NSUInteger bytes = 0;
  for (NSDictionary *item in list)
    bytes += [item[@"content"] lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
  while (list.count >= 2 && (list.count > 24 || bytes > budget)) {
    for (int i = 0; i < 2; i++)
      bytes -=
          [list[i][@"content"] lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
    [list removeObjectsInRange:NSMakeRange(0, 2)];
  }
}
static void positionChat(void) {
  NSRect f = (panel.screen ?: NSScreen.mainScreen).visibleFrame,
         p = panel.frame;
  CGFloat w = chat.frame.size.width, h = chat.frame.size.height;
  CGFloat x = NSMaxX(p) - 8;
  if (x + w > NSMaxX(f))
    x = NSMinX(p) - w + 8;
  NSPoint dest =
      NSMakePoint(fmax(NSMinX(f), fmin(x, NSMaxX(f) - w)),
                  fmax(NSMinY(f), fmin(NSMidY(p) - h / 2, NSMaxY(f) - h)));
  if (!NSEqualPoints(dest, chat.frame.origin))
    [chat setFrameOrigin:dest];
}
static void line(NSString *text, int tint, CGFloat size) {
  NSDictionary *attrs = @{
    NSFontAttributeName : [NSFont
        systemFontOfSize:size
                  weight:size < 14 ? NSFontWeightMedium : NSFontWeightRegular],
    NSForegroundColorAttributeName : color(tint)
  };
  [transcript.textStorage
      appendAttributedString:
          [[NSAttributedString alloc]
              initWithString:[text stringByAppendingString:@"\n"]
                  attributes:attrs]];
}
static void redrawChat(void) {
  if (!chat)
    return;
  sendButton.title = request ? @"Стоп" : @"↑";
  composer.editable = !request;
  [transcript.textStorage beginEditing];
  transcript.string = @"";
  if (!turns.count && !pendingText) {
    line(@"✦   Lumo", 0x95f5db, 12);
    line(@"Привет! Как проходит твой день?\n", 0xf5f2ff, 15);
  }
  for (NSDictionary *item in turns) {
    BOOL mine = [item[@"role"] isEqual:@"user"];
    line(mine ? @"Вы" : @"✦   Lumo", mine ? 0xc4aeff : 0x95f5db, 12);
    line([item[@"content"] stringByAppendingString:@"\n"], 0xf5f2ff, 15);
  }
  if (pendingText) {
    line(@"Вы", 0xc4aeff, 12);
    line(pendingText, 0xf5f2ff, 15);
    line(@"\n✦   Думаю…", 0x95f5db, 13);
  }
  if (notice.length)
    line(notice, 0xffafc0, 13);
  [transcript.textStorage endEditing];
  [transcript scrollRangeToVisible:NSMakeRange(transcript.string.length, 0)];
  if (chat.isKeyWindow && !request)
    [chat makeFirstResponder:composer];
}
static void cancelAnswer(BOOL reset) {
  revision++;
  changeRevision(revision);
  request = NO;
  if (reset) {
    [turns removeAllObjects];
    composer.stringValue = @"";
  } else if (pendingText)
    composer.stringValue = pendingText;
  pendingText = nil;
  notice = nil;
  redrawChat();
}
static void sendMessage(void);
@interface ChatControls : NSObject
@end
@implementation ChatControls
- (void)submit:(id)sender {
  if (request)
    cancelAnswer(NO);
  else
    sendMessage();
}
- (void)clearChat:(id)sender {
  cancelAnswer(YES);
}
@end
static ChatControls *chatControls;

static void sendMessage(void) {
  NSString *text = [composer.stringValue
      stringByTrimmingCharactersInSet:NSCharacterSet
                                          .whitespaceAndNewlineCharacterSet];
  if (!text.length || !chatModel.length || request)
    return;
  NSUInteger size = [text lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
  if (size > 3000) {
    notice = @"Сократите сообщение до 3000 байт.";
    redrawChat();
    return;
  }
  NSMutableArray *context = [turns mutableCopy];
  trimTurns(context, 6000 - size);
  [context
      insertObject:
          message(@"system",
                  @"Ты — Lumo, маленький дружелюбный теневой огонёк на рабочем "
                  @"столе Mac. Отвечай кратко, тепло и по делу на языке "
                  @"собеседника. По умолчанию говори по-русски. Ты видишь "
                  @"только этот диалог. Не выдумывай действия на компьютере.")
           atIndex:0];
  [context addObject:message(@"user", text)];
  NSData *data =
      [NSJSONSerialization dataWithJSONObject:context options:0 error:nil];
  NSString *body =
      [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
  if (!body)
    return;
  NSUInteger ticket = ++revision, index = modelIndex;
  changeRevision(ticket);
  pendingText = text;
  notice = nil;
  composer.stringValue = @"";
  request = YES;
  redrawChat();
  dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
    @autoreleasepool {
      NSUInteger limit = [NSProcessInfo.processInfo.arguments
                             containsObject:@"--lumo-smoke-test"]
                             ? 10
                             : 160;
      char *buffer = localAnswer(index, ticket, body.UTF8String, limit);
      NSString *answer = [NSString stringWithUTF8String:buffer];
      releaseAnswer(buffer);
      dispatch_async(dispatch_get_main_queue(), ^{
        if (ticket != revision)
          return;
        request = NO;
        pendingText = nil;
        if (!answer.length) {
          composer.stringValue = text;
          notice = @"Нет ответа. Проверьте модель в настройках.";
        } else {
          [turns addObject:message(@"user", text)];
          [turns addObject:message(@"assistant", answer)];
          trimTurns(turns, 6000);
          if (chat.isVisible && !sleeping)
            touched = CACurrentMediaTime();
        }
        redrawChat();
      });
    }
  });
}
static void createChat(void) {
  chatControls = [ChatControls new];
  turns = [NSMutableArray array];
  chat = [[NSPanel alloc]
      initWithContentRect:NSMakeRect(0, 0, 336, 368)
                styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                  backing:NSBackingStoreBuffered
                    defer:NO];
  chat.title = @"✦  Lumo";
  chat.titlebarAppearsTransparent = YES;
  chat.backgroundColor = color(0x191624);
  chat.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
  chat.releasedWhenClosed = NO;
  chat.hidesOnDeactivate = NO;
  chat.level = NSFloatingWindowLevel;
  chat.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces |
                            NSWindowCollectionBehaviorFullScreenAuxiliary;
  NSView *root = chat.contentView;
  modelBadge = [NSTextField labelWithString:@""];
  modelBadge.frame = NSMakeRect(18, 336, 205, 20);
  modelBadge.font = [NSFont systemFontOfSize:12];
  modelBadge.textColor = color(0xada5c9);
  [root addSubview:modelBadge];
  NSButton *clear = [NSButton buttonWithTitle:@"Очистить"
                                       target:chatControls
                                       action:@selector(clearChat:)];
  clear.frame = NSMakeRect(228, 332, 96, 28);
  clear.bordered = NO;
  clear.contentTintColor = color(0xbda4fa);
  [root addSubview:clear];
  NSScrollView *scroll =
      [[NSScrollView alloc] initWithFrame:NSMakeRect(14, 60, 308, 260)];
  scroll.hasVerticalScroller = YES;
  scroll.autohidesScrollers = YES;
  scroll.drawsBackground = NO;
  transcript = [[NSTextView alloc]
      initWithFrame:NSMakeRect(0, 0, scroll.contentSize.width, 260)];
  transcript.editable = NO;
  transcript.selectable = YES;
  transcript.drawsBackground = NO;
  transcript.verticallyResizable = YES;
  transcript.horizontallyResizable = NO;
  transcript.maxSize = NSMakeSize(CGFLOAT_MAX, CGFLOAT_MAX);
  transcript.autoresizingMask = NSViewWidthSizable;
  transcript.textContainer.containerSize =
      NSMakeSize(scroll.contentSize.width, CGFLOAT_MAX);
  transcript.textContainer.widthTracksTextView = YES;
  scroll.documentView = transcript;
  [root addSubview:scroll];
  composer = [[NSTextField alloc] initWithFrame:NSMakeRect(14, 14, 249, 32)];
  composer.placeholderString = @"Напишите огоньку…";
  composer.bezelStyle = NSTextFieldRoundedBezel;
  composer.font = [NSFont systemFontOfSize:15];
  composer.usesSingleLineMode = YES;
  composer.target = chatControls;
  composer.action = @selector(submit:);
  [(NSTextFieldCell *)composer.cell setSendsActionOnEndEditing:NO];
  [root addSubview:composer];
  sendButton = [NSButton buttonWithTitle:@"↑"
                                  target:chatControls
                                  action:@selector(submit:)];
  sendButton.frame = NSMakeRect(267, 13, 56, 34);
  sendButton.bezelColor = color(0x7751cd);
  [root addSubview:sendButton];
}
void openChat(void) {
  if (!chatModel.length || game)
    return;
  if (!chat)
    createChat();
  if (sleeping)
    interact(7);
  modelBadge.stringValue = [@"Локально  ·  " stringByAppendingString:chatModel];
  target = panel.frame.origin;
  velocityX = velocityY = 0;
  positionChat();
  redrawChat();
  [NSApp activateIgnoringOtherApps:YES];
  [chat makeKeyAndOrderFront:nil];
  if (!request)
    [chat makeFirstResponder:composer];
}
void setChatModel(int index) {
  NSString *model = index == 1   ? @"SmolLM2 135M"
                    : index == 2 ? @"Qwen 0.5B"
                                 : @"";
  if ([chatModel isEqual:model])
    return;
  cancelAnswer(YES);
  [chat orderOut:nil];
  chatModel = model;
  modelIndex = index ? index - 1 : 0;
  if (statusItem)
    statusItem.menu = petMenu();
}
static void testChat(int stage) {
  if (request) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 20),
                   dispatch_get_main_queue(), ^{
                     testChat(stage);
                   });
    return;
  }
  if (stage == 0) {
    setChatModel(1);
    openChat();
    if (!chat.isVisible || !turns || turns.count)
      exit(19);
    composer.stringValue = @"Я Мира";
    [sendButton performClick:nil];
  } else if (stage == 1) {
    if (turns.count != 2)
      exit(20);
    [chat performClose:nil];
    openChat();
    composer.stringValue = @"Как меня зовут?";
    [composer sendAction:composer.action to:composer.target];
  } else {
    if (turns.count != 4)
      exit(21);
    NSUInteger budget = 0;
    for (int j = 2; j < 4; j++)
      budget += [turns[j][@"content"]
          lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
    trimTurns(turns, budget);
    if (turns.count != 2 || ![turns[0][@"content"] isEqual:@"Как меня зовут?"])
      exit(22);
    setChatModel(0);
    if (chat.isVisible || turns.count)
      exit(23);
    exit(0);
  }
  testChat(stage + 1);
}
