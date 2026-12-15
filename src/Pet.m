#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#import <SceneKit/SceneKit.h>
#include <unistd.h>

static NSPanel *panel, *hitPanel;
static CGWindowID boundWindow;
static pid_t boundOwner;
static int anchorCorner = 3;
static BOOL compact, edgeHidden, moved;
static BOOL pickWindow(BOOL snap);
static CGFloat petScale = 1;
static SCNNode *body, *head, *eyes[2], *arms[2], *fins[6], *tailNode;
static BOOL pinned, dragging;
static NSPoint target, start, origin;
static double touched = -10, last, velocityX, velocityY;
static int mood;
static NSString *sample, *domain, *browser;
static BOOL busy;
#define V SCNVector3Make
static NSColor *color(int hex) {
  return [NSColor colorWithSRGBRed:(hex >> 16) / 255.
                             green:((hex >> 8) & 255) / 255.
                              blue:(hex & 255) / 255.
                             alpha:1];
}
static SCNNode *orb(SCNNode *parent, int tint, double x, double y, double z,
                    double w, double h, double d) {
  SCNSphere *s = [SCNSphere sphereWithRadius:1];
  s.segmentCount = 36;
  SCNMaterial *m = [SCNMaterial material];
  m.diffuse.contents = color(tint);
  m.lightingModelName = SCNLightingModelPhysicallyBased;
  m.roughness.contents = @(tint == 0x211d48 ? .16 : .55);
  s.materials = @[ m ];
  SCNNode *n = [SCNNode nodeWithGeometry:s];
  n.position = V(x, y, z);
  n.scale = V(w, h, d);
  [parent addChildNode:n];
  return n;
}
static SCNNode *group(SCNNode *parent) {
  SCNNode *n = [SCNNode node];
  [parent addChildNode:n];
  return n;
}
static void scene(SCNView *view) {
  SCNScene *world = [SCNScene scene];
  view.scene = world;
  view.backgroundColor = NSColor.clearColor;
  view.antialiasingMode = SCNAntialiasingModeMultisampling4X;
  SCNNode *root = world.rootNode, *cam = group(root);
  cam.camera = [SCNCamera camera];
  cam.camera.usesOrthographicProjection = YES;
  cam.camera.orthographicScale = 4.6;
  cam.position = V(0, 0, 9);
  view.pointOfView = cam;
  for (int i = 0; i < 3; i++) {
    SCNNode *n = group(root);
    n.light = [SCNLight light];
    n.light.type = i ? SCNLightTypeDirectional : SCNLightTypeAmbient;
    n.light.color = color(i == 2 ? 0xffb4cd : 0xffffff);
    n.light.intensity = i == 0 ? 520 : i == 1 ? 1050 : 1300;
    n.eulerAngles = V(-.65, i == 2 ? 2.3 : -.6, 0);
  }
  body = group(root);
  head = group(body);
  head.position = V(0, .33, 0);
  int violet = 0x7742ff;
  SCNNode *core = orb(body, 0x150f35, 0, -.29, 0, 1.08, 1.1, 1);
  NSString *warp = @"#pragma body\nfloat h = max(0.0, "
                   @"_geometry.position.y);\n_geometry.position.xz *= (1.0 - "
                   @"0.58*h);\n_geometry.position.x += "
                   @"h*h*(0.21+0.19*sin(u_time*3.1+h*4.0));\n_geometry."
                   @"position.y += h*h*(0.75+0.09*sin(u_time*4.0));";
  core.geometry.shaderModifiers = @{SCNShaderModifierEntryPointGeometry : warp};
  core.geometry.firstMaterial.shaderModifiers = @{
    SCNShaderModifierEntryPointFragment :
        @"#pragma body\nfloat rim = "
        @"pow(1.0-abs(dot(normalize(_surface.normal),normalize(_surface.view)))"
        @",2.0);\n_output.color.rgb += rim*float3(0.34,0.14,0.95);"
  };
  head.position = V(0, -.32, 0);
  for (int i = 0; i < 2; i++) {
    int s = i ? 1 : -1;
    SCNNode *e = eyes[i] = group(head);
    e.position = V(s * .38, .02, .94);
    SCNNode *iris = orb(e, 0xb4fff9, 0, 0, 0, .105, .202, .055);
    iris.geometry.firstMaterial.emission.contents = color(0x83fff8);
    SCNNode *halo = orb(e, 0x62eafa, 0, 0, -.008, .17, .27, .061);
    halo.opacity = .23;
    halo.geometry.firstMaterial.emission.contents = color(0x53ddff);
    arms[i] = group(body);
    arms[i].position = V(s * .81, -.61, -.06);
    SCNNode *tongue = orb(arms[i], violet, s * .17, .32, 0, .33, .67, .45);
    tongue.opacity = .74;
    tongue.geometry.shaderModifiers =
        @{SCNShaderModifierEntryPointGeometry : warp};
    tongue.geometry.firstMaterial.emission.contents = color(0x371495);
    for (int j = 0; j < 3; j++) {
      SCNNode *spark = fins[i * 3 + j] =
          orb(body, violet, 0, 0, 0, .05, .09, .05);
      spark.geometry.firstMaterial.emission.contents =
          color(j == 1 ? 0x7afaff : 0xc6a4ff);
    }
  }
  tailNode = orb(body, 0x6431fe, 0, -.25, -.1, 1.17, 1.19, 1.02);
  tailNode.geometry.shaderModifiers =
      @{SCNShaderModifierEntryPointGeometry : warp};
  tailNode.geometry.firstMaterial.emission.contents = color(0x7133ff);
  tailNode.opacity = .26;
}
#import <ServiceManagement/ServiceManagement.h>

static NSWindow *dashboard;
static NSStatusItem *statusItem;
static NSTextField *caption;
static SCNNode *snack;
static BOOL home = YES, sleeping, lit;
static int game, score, action;
static double actionTime, deadline, signalAt, elapsedMs, captionUntil, readyAt,
    stroke;
static NSPoint beforeGame, previousMouse, pinnedSpot;

static void say(NSString *text, double duration) {
  caption.stringValue = text;
  captionUntil = CACurrentMediaTime() + duration;
  caption.hidden = NO;
}
static NSPanel *chat;
static void present(void) {
  [chat orderOut:nil];
  [NSApp activateIgnoringOtherApps:YES];
  if (dashboard.isMiniaturized)
    [dashboard deminiaturize:nil];
  [dashboard makeKeyAndOrderFront:nil];
}
void showDashboard(void) {
  dispatch_async(dispatch_get_main_queue(), ^{
    present();
  });
}
void hideDashboard(void) {
  dispatch_async(dispatch_get_main_queue(), ^{
    [dashboard orderOut:nil];
  });
}
void setHome(int enabled) { home = enabled; }
int loginState(void) {
  SMAppServiceStatus status = SMAppService.mainAppService.status;
  return status == SMAppServiceStatusEnabled            ? 1
         : status == SMAppServiceStatusRequiresApproval ? 2
                                                        : 0;
}
int toggleLogin(void) {
  SMAppService *service = SMAppService.mainAppService;
  if (loginState() == 2) {
    [SMAppService openSystemSettingsLoginItems];
    return 1;
  }
  NSError *error = nil;
  return loginState() ? [service unregisterAndReturnError:&error]
                      : [service registerAndReturnError:&error];
}
static NSMenu *petMenu(void);
static void finish(NSString *text) {
  if (!game)
    return;
  target = beforeGame;
  game = 0;
  lit = NO;
  statusItem.menu = petMenu();
  say(text, 3);
}
static void nextSpot(double now) {
  NSRect r =
      NSInsetRect((panel.screen ?: NSScreen.mainScreen).visibleFrame, 94, 94);
  NSPoint center = NSMakePoint(NSMidX(panel.frame), NSMidY(panel.frame));
  NSPoint next = center;
  for (int i = 0; i < 12; i++) {
    double angle = arc4random_uniform(628) / 100.,
           distance = 220 + arc4random_uniform(210);
    next.x = fmax(NSMinX(r), fmin(NSMaxX(r), center.x + distance * cos(angle)));
    next.y = fmax(NSMinY(r), fmin(NSMaxY(r), center.y + distance * sin(angle)));
    if (hypot(next.x - center.x, next.y - center.y) > 190)
      break;
  }
  target = NSMakePoint(next.x - 88, next.y - 88);
  readyAt = now + .38;
}
static void result(double value, NSString *key, NSString *unit) {
  NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
  double best = [defaults doubleForKey:key];
  BOOL record = !best || value < best;
  if (record && ![NSProcessInfo.processInfo.arguments
                    containsObject:@"--lumo-smoke-test"])
    [defaults setDouble:value forKey:key];
  finish([NSString stringWithFormat:@"%@%.0f %@  ·  %.0f", record ? @"★ " : @"",
                                    value, unit, record ? value : best]);
}
void interact(int kind) {
  double now = CACurrentMediaTime();
  if (kind == 0) {
    finish(@"До следующей игры!");
    return;
  }
  if (game)
    finish(@"");
  action = 0;
  sleeping = NO;
  if (kind == 4 || kind == 5) {
    [chat orderOut:nil];
    beforeGame = target;
    score = 0;
    elapsedMs = 0;
    game = kind;
    lit = NO;
    actionTime = now;
    deadline = now + (kind == 4 ? 20 : 35);
    if (kind == 4)
      nextSpot(now);
    else
      signalAt = now + 1.3 + arc4random_uniform(1800) / 1000.;
    statusItem.menu = petMenu();
    hideDashboard();
    return;
  }
  action = kind;
  actionTime = now;
  if (kind == 1)
    say(@"М-м… ещё искру!", 2);
  if (kind == 2)
    say(@"♪   ♫   ♪", 3);
  if (kind == 3) {
    sleeping = YES;
    say(@"Z z z", 3);
  }
  if (kind == 6) {
    pinned = NO;
    boundWindow = 0;
    edgeHidden = NO;
    say(@"Я рядом", 1.6);
  }
  statusItem.menu = petMenu();
  if (kind == 7) {
    touched = now;
    say(@"Привет!", 1.4);
  }
}
static void play(double now) {
  if (now >= deadline) {
    finish(@"Время вышло");
    return;
  }
  if (game == 4) {
    if (now < readyAt)
      return;
    touched = now;
    if (++score == 8)
      result((now - actionTime) * 1000, @"chaseMs", @"мс");
    else
      nextSpot(now);
  } else {
    if (!lit) {
      finish(@"Рано! Попробуй ещё");
      return;
    }
    elapsedMs += (now - signalAt) * 1000;
    lit = NO;
    touched = now;
    if (++score == 5)
      result(elapsedMs / 5, @"reactionMs", @"мс");
    else
      signalAt = now + 1.1 + arc4random_uniform(2000) / 1000.;
  }
}
static void updateGame(double now) {
  if (now >= deadline) {
    finish(@"Время вышло");
    return;
  }
  if (game == 4) {
    say([NSString stringWithFormat:@"Поймай  %d/8   ·   %.0f с", score,
                                   ceil(deadline - now)],
        .2);
  } else {
    if (!lit && now >= signalAt) {
      lit = YES;
      signalAt = now;
    }
    say([NSString
            stringWithFormat:@"%@   %d/5", lit ? @"✦  ЖМИ!" : @"Жди…", score],
        .2);
  }
}

#include "Chat.inc"
@interface LumoMenu : NSObject
@end
static LumoMenu *controller;
@implementation LumoMenu
- (void)talk:(id)sender {
  openChat();
}
- (void)open:(id)sender {
  present();
}
- (void)quit:(id)sender {
  [NSApp terminate:nil];
}
- (void)performPet:(NSMenuItem *)item {
  interact((int)item.tag);
}
@end
static NSMenu *petMenu(void) {
  NSMenu *menu = [NSMenu new];
  if (chatModel.length && !game) {
    NSMenuItem *talk = [menu addItemWithTitle:@"Чат с Lumo"
                                       action:@selector(talk:)
                                keyEquivalent:@""];
    talk.target = controller;
  }
  NSArray *labels = @[
    @"Открыть Lumo", @"Накормить", @"Танцевать",
    sleeping ? @"Разбудить" : @"Уложить спать", @"Догонялки", @"Сигнал",
    @"Следовать за окном", @"Закончить игру", @"Выйти из Lumo"
  ];
  for (int i = 0; i < labels.count; i++) {
    if (i == 7 && !game)
      continue;
    if (i == 1 || i == 4 || i == 6 || i == 8)
      [menu addItem:NSMenuItem.separatorItem];
    SEL sel = i == 0   ? @selector(open:)
              : i == 8 ? @selector(quit:)
                       : @selector(performPet:);
    NSMenuItem *item = [menu addItemWithTitle:labels[i]
                                       action:sel
                                keyEquivalent:@""];
    item.target = controller;
    item.tag = i == 7 ? 0 : (i == 3 && sleeping ? 7 : i);
  }
  return menu;
}
static void setupControls(void) {
  dashboard = NSApp.mainWindow ?: NSApp.keyWindow;
  NSAppleEventDescriptor *event =
      NSAppleEventManager.sharedAppleEventManager.currentAppleEvent;
  BOOL loginLaunch =
      [event attributeDescriptorForKeyword:'prdt'].enumCodeValue == 'logi';
  if (loginLaunch)
    hideDashboard();
  if (!dashboard)
    for (NSWindow *w in NSApp.windows)
      if (w.canBecomeMainWindow) {
        dashboard = w;
        break;
      }
  controller = [LumoMenu new];
  statusItem = [NSStatusBar.systemStatusBar
      statusItemWithLength:NSSquareStatusItemLength];
  statusItem.button.image = [NSImage imageWithSystemSymbolName:@"flame.fill"
                                      accessibilityDescription:@"Lumo"];
  statusItem.menu = petMenu();
  caption = [NSTextField labelWithString:@""];
  caption.frame = NSMakeRect(3, 0, 170, 23);
  caption.alignment = NSTextAlignmentCenter;
  caption.font = [NSFont systemFontOfSize:12 weight:NSFontWeightMedium];
  caption.textColor = color(0xece7ff);
  caption.wantsLayer = YES;
  caption.layer.backgroundColor = color(0x231d39).CGColor;
  caption.layer.cornerRadius = 11;
  caption.layer.masksToBounds = YES;
  caption.hidden = YES;
  [panel.contentView addSubview:caption];
  snack = orb(body, 0xffcc65, 0, 0, 1.2, .14, .14, .14);
  snack.geometry.firstMaterial.emission.contents = color(0xff9f32);
  snack.hidden = YES;
}

@interface PetView : NSView
@end
@implementation PetView
- (BOOL)acceptsFirstMouse:(NSEvent *)event {
  return YES;
}
- (void)mouseDown:(NSEvent *)event {
  if (game) {
    play(CACurrentMediaTime());
    return;
  }
  if (sleeping)
    interact(7);
  else if (event.modifierFlags & NSEventModifierFlagOption)
    interact(1);
  touched = CACurrentMediaTime();
  moved = NO;
  start = NSEvent.mouseLocation;
  origin = panel.frame.origin;
  dragging = YES;
}
- (void)mouseDragged:(NSEvent *)event {
  if (!dragging)
    return;
  NSPoint p = NSEvent.mouseLocation;
  if (!moved && hypot(p.x - start.x, p.y - start.y) < 3)
    return;
  moved = YES;
  velocityX = velocityY = 0;
  boundWindow = 0;
  compact = NO;
  pinned = YES;
  target = NSMakePoint(origin.x + p.x - start.x, origin.y + p.y - start.y);
  pinnedSpot = target;
  [panel setFrameOrigin:target];
}
- (void)mouseUp:(NSEvent *)event {
  if (dragging && moved) {
    if (pickWindow(YES))
      say(@"✦  Угол закреплён", 1.1);
  } else if (dragging && event.clickCount == 2)
    interact(6);
  dragging = NO;
}
- (void)rightMouseDown:(NSEvent *)event {
  if (game)
    finish(@"Игра завершена");
  else if (chatModel.length &&
           !(event.modifierFlags & NSEventModifierFlagOption))
    openChat();
  else
    present();
}
@end
static BOOL docked(void) {
  return !boundWindow && !pinned && !chat.isVisible && home &&
         dashboard.isVisible && !dashboard.isMiniaturized && NSApp.isActive &&
         !game;
}
#include "Anchors.inc"
static void frame(void) {
  double t = CACurrentMediaTime(), dt = fmin(.05, t - last);
  last = t;
  NSPoint p = panel.frame.origin, c = NSEvent.mouseLocation;
  if (game)
    updateGame(t);
  BOOL passThrough = !dragging && !game &&
                     (NSEvent.modifierFlags & NSEventModifierFlagShift) &&
                     NSPointInRect(c, panel.frame);
  BOOL hidden =
      passThrough || (edgeHidden && !game && !chat.isVisible && !docked());
  if (hitPanel.ignoresMouseEvents != hidden)
    hitPanel.ignoresMouseEvents = hidden;
  if (panel.alphaValue != (hidden ? 0 : 1)) {
    panel.alphaValue = hidden ? 0 : 1;
    hitPanel.alphaValue = panel.alphaValue;
  }
  CGFloat wanted = compact && !dragging && !game && !docked() ? .36 : 1;
  petScale += (wanted - petScale) * (1 - exp(-18 * dt));
  caption.hidden = t > captionUntil;
  if (docked() && !dragging) {
    NSRect f = [dashboard convertRectToScreen:dashboard.contentView.bounds];
    target = NSMakePoint(NSMidX(f) - 88, NSMaxY(f) - 260);
  }
  if (!dragging) {
    double decay = exp(-14 * dt);
#define STEP(axis, v)                                                          \
  {                                                                            \
    double a = p.axis - target.axis, b = v + 14 * a;                           \
    p.axis = target.axis + (a + b * dt) * decay;                               \
    v = (v - 14 * b * dt) * decay;                                             \
  }
    STEP(x, velocityX);
    STEP(y, velocityY);
    if (hypot(p.x - panel.frame.origin.x, p.y - panel.frame.origin.y) > .15)
      [panel setFrameOrigin:p];
  }
  if (chat.isVisible)
    positionChat();
  double dx = c.x - p.x - 88, dy = c.y - p.y - 88;
  double travel = hypot(previousMouse.x - c.x, previousMouse.y - c.y);
  previousMouse = c;
  if (!game && !dragging && !sleeping && hypot(dx, dy) < 52 && travel < 50)
    stroke += travel;
  else
    stroke = 0;
  if (stroke > 215 && t - actionTime > 1.4) {
    stroke = 0;
    action = 8;
    actionTime = t;
    say(@"♡   Ещё немного", 1.4);
  }
  double age = t - actionTime;
  double dance = action == 2 && age < 4 ? sin(age * M_PI / 4) : 0;
  double happy = action == 8 && age < 1.5 ? sin(age * M_PI / 1.5) : 0;
  snack.hidden = action != 1 || age > 1;
  if (!snack.hidden) {
    snack.position = V(1.45 * (1 - age), .85 * sin(age * M_PI) - .51, 1.2);
    snack.opacity = fmin(1, (1 - age) * 5);
  }
  if (action == 1 && age > 1 && age < 2)
    happy = sin((age - 1) * M_PI);
  double phase = fmin(1, (t - touched) / .72), jump = 4 * phase * (1 - phase);
  double breath = sin(t * 2.35),
         blink = 1 - .95 * exp(-pow((fmod(t, 4.17) - 2) * 16, 2));
  BOOL reduced =
      NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
  if (reduced) {
    breath = jump = dance = 0;
    t = 0;
  }
  if (sleeping)
    blink = .11;
  else
    blink *= 1 - .85 * happy;
  body.position = V(.37 * dance * sin(7 * t),
                    .21 * dance * fabs(sin(7 * t)) - .23 * sleeping +
                        .047 * breath + .39 * jump - .18 * (mood < 0),
                    0);
  body.scale = V(1 - .016 * breath + .1 * happy,
                 1 + .023 * breath - .13 * sleeping + .1 * lit, 1);
  body.scale = V(body.scale.x * petScale, body.scale.y * petScale, petScale);
  body.position = V(body.position.x * petScale, body.position.y * petScale, 0);
  // The render panel is fully click-through. Only the central flame has a mouse
  // window.
  CGFloat factor = 176. / 4.6;
  NSPoint mid = NSMakePoint(NSMidX(panel.frame) + body.position.x * factor,
                            NSMidY(panel.frame) +
                                (body.position.y - .22 * petScale) * factor);
  CGFloat hw = round(25 * petScale), hh = round(28 * petScale);
  NSRect hit = NSMakeRect(round(mid.x) - hw, round(mid.y) - hh, 2 * hw, 2 * hh);
  if (!NSEqualRects(hitPanel.frame, hit))
    [hitPanel setFrame:hit display:NO];
  body.eulerAngles =
      V(0, .43 * dance * cos(7 * t),
        .32 * dance * sin(7 * t) + .21 * happy + .025 * sin(t * 2) -
            .18 * tanh(velocityX / 700) + .13 * sin(phase * 2 * M_PI) * jump);
  head.eulerAngles = V(-.14 * tanh(dy / 230) + .13 * (mood < 0),
                       .18 * tanh(dx / 250), .06 * sin(t * 1.7));
  tailNode.geometry.firstMaterial.emission.contents =
      color(lit         ? 0x57ffcd
            : happy > 0 ? 0xff6098
                        : 0x7133ff);
  tailNode.opacity = lit ? .96 : .25 + .09 * breath + .26 * jump;
  for (int i = 0; i < 2; i++) {
    int s = i ? 1 : -1;
    eyes[i].scale = V(1, blink * (mood < 0 ? .65 : 1), 1);
    arms[i].eulerAngles = V(0, .12 * sin(t * 2),
                            -s * (.37 + .21 * sin(t * 3 + i) + .39 * jump +
                                  .52 * dance * sin(t * 14)));
    for (int j = 0; j < 3; j++) {
      double q = fmod(t * .39 + j * .33 + i * .13, 1);
      SCNNode *spark = fins[i * 3 + j];
      spark.position = V(s * (1.21 + .29 * sin(q * 5 + i) + .46 * jump),
                         -.86 + 2.75 * q + .29 * jump, .29 * sin(q * 6));
      spark.opacity = sin(q * M_PI);
      spark.eulerAngles = V(0, 0, s * .4 * sin(t * 3 + j));
    }
  }
}
void launchPet(void) {
  NSRect f = NSScreen.mainScreen.visibleFrame;
  target = NSMakePoint(NSMaxX(f) - 190, NSMinY(f) + 10);
  panel = [[NSPanel alloc]
      initWithContentRect:NSMakeRect(target.x, target.y, 176, 176)
                styleMask:NSWindowStyleMaskBorderless |
                          NSWindowStyleMaskNonactivatingPanel
                  backing:NSBackingStoreBuffered
                    defer:NO];
  panel.opaque = NO;
  panel.backgroundColor = NSColor.clearColor;
  panel.hasShadow = NO;
  panel.level = NSFloatingWindowLevel;
  panel.hidesOnDeactivate = NO;
  panel.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces |
                             NSWindowCollectionBehaviorFullScreenAuxiliary;
  SCNView *v = [[SCNView alloc] initWithFrame:NSMakeRect(0, 0, 176, 176)
                                      options:nil];
  scene(v);
  panel.contentView = v;
  setupControls();
  NSInteger corner =
      [NSUserDefaults.standardUserDefaults integerForKey:@"corner"];
  if (corner >= 1 && corner <= 4)
    anchorCorner = (int)corner - 1;
  panel.ignoresMouseEvents = YES;
  [panel orderFrontRegardless];
  hitPanel = [[NSPanel alloc]
      initWithContentRect:NSMakeRect(target.x + 63, target.y + 52, 50, 56)
                styleMask:NSWindowStyleMaskBorderless |
                          NSWindowStyleMaskNonactivatingPanel
                  backing:NSBackingStoreBuffered
                    defer:NO];
  hitPanel.opaque = NO;
  hitPanel.backgroundColor = [NSColor colorWithWhite:0 alpha:.015];
  hitPanel.level = panel.level;
  hitPanel.hasShadow = NO;
  hitPanel.hidesOnDeactivate = NO;
  hitPanel.collectionBehavior = panel.collectionBehavior;
  hitPanel.contentView =
      [[PetView alloc] initWithFrame:NSMakeRect(0, 0, 50, 56)];
  [hitPanel orderFrontRegardless];
  [NSTimer scheduledTimerWithTimeInterval:.10
                                  repeats:YES
                                    block:^(NSTimer *timer) {
                                      locate();
                                    }];
  [NSRunLoop.mainRunLoop
      addTimer:[NSTimer timerWithTimeInterval:1. / 60
                                      repeats:YES
                                        block:^(NSTimer *timer) {
                                          frame();
                                        }]
       forMode:NSRunLoopCommonModes];
  if ([NSProcessInfo.processInfo.arguments
          containsObject:@"--lumo-smoke-test"]) {
    dispatch_after(
        dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC),
        dispatch_get_main_queue(), ^{
          if (!dashboard || !panel.isVisible || !statusItem.menu || !last)
            exit(11);
          if (!panel.ignoresMouseEvents || hitPanel.ignoresMouseEvents ||
              NSWidth(hitPanel.frame) > 50)
            exit(24);
          for (int k = 0; k < 4; k++) {
            BOOL small = NO;
            NSRect screen = NSMakeRect(-1600, 0, 1600, 900);
            NSPoint a = landing(screen, screen, k, &small);
            if (!small || hypot(a.x + 88 - windowCorner(screen, k).x,
                                a.y + 88 - windowCorner(screen, k).y) > 35)
              exit(25);
            NSRect rect = NSMakeRect(-1300, 200, 600, 480);
            NSPoint b = landing(rect, screen, k, &small);
            if (small || NSPointInRect(NSMakePoint(b.x + 88, b.y + 88), rect))
              exit(26);
          }
          [dashboard performClose:nil];
          dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 2),
                         dispatch_get_main_queue(), ^{
                           if (dashboard.isVisible || !panel.isVisible)
                             exit(12);
                           present();
                           if (!dashboard.isVisible)
                             exit(13);
                           interact(3);
                           if (!sleeping)
                             exit(14);
                           interact(7);
                           if (sleeping)
                             exit(15);
                           interact(4);
                           for (int n = 0; n < 8; n++)
                             play(readyAt + .01);
                           if (game || score != 8)
                             exit(16);
                           interact(5);
                           play(signalAt - .2);
                           if (game || score)
                             exit(17);
                           interact(5);
                           for (int n = 0; n < 5; n++) {
                             updateGame(signalAt);
                             play(signalAt + .25);
                           }
                           if (game || score != 5 ||
                               fabs(elapsedMs - 1250) > .01)
                             exit(18);
                           testChat(0);
                         });
        });
  }
}
void setMood(int m) { mood = m; }
const char *activity(int sites) {
  NSRunningApplication *app = NSWorkspace.sharedWorkspace.frontmostApplication;
  NSString *bid = app.bundleIdentifier ?: @"";
  if (!sites || ![browser isEqual:bid]) {
    domain = nil;
    browser = nil;
  }
  if (app.processIdentifier == getpid() ||
      CGEventSourceSecondsSinceLastEventType(
          kCGEventSourceStateCombinedSessionState, kCGAnyInputEventType) > 120)
    return "";
  sample = app.localizedName ?: @"";
  BOOL safari = [bid isEqual:@"com.apple.Safari"];
  if (sites && (safari || [bid isEqual:@"com.google.Chrome"] ||
                [bid isEqual:@"com.microsoft.edgemac"] ||
                [bid isEqual:@"com.brave.Browser"])) {
    browser = bid;
    if (domain.length)
      sample = domain;
    if (!busy) {
      busy = YES;
      NSString *source =
          [NSString stringWithFormat:
                        @"with timeout of 3 seconds\ntell application id "
                        @"\"%@\" to get URL of %@ of front window\nend timeout",
                        bid, safari ? @"current tab" : @"active tab"];
      dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        @autoreleasepool {
          NSTask *task = [NSTask new];
          task.launchPath = @"/usr/bin/osascript";
          task.arguments = @[ @"-e", source ];
          NSPipe *pipe = [NSPipe pipe];
          task.standardOutput = pipe;
          task.standardError = NSFileHandle.fileHandleWithNullDevice;
          NSString *host = nil;
          if ([task launchAndReturnError:nil]) {
            NSString *url = [[NSString alloc]
                initWithData:pipe.fileHandleForReading.readDataToEndOfFile
                    encoding:NSUTF8StringEncoding];
            NSURL *u = [NSURL
                URLWithString:[url stringByTrimmingCharactersInSet:
                                       NSCharacterSet
                                           .whitespaceAndNewlineCharacterSet]];
            if ([@[ @"https", @"http" ] containsObject:u.scheme ?: @""])
              host = u.host.lowercaseString;
          }
          dispatch_async(dispatch_get_main_queue(), ^{
            busy = NO;
            if ([browser isEqual:bid])
              domain = host;
          });
        }
      });
    }
  }
  return sample.UTF8String;
}
int isSleeping(void) { return sleeping; }
