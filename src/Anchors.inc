// AppKit coordinates. Bits 0 and 1 indicate right and top respectively.
static NSPoint windowCorner(NSRect r, int corner) {
  return NSMakePoint(corner & 1 ? NSMaxX(r) : NSMinX(r),
                     corner & 2 ? NSMaxY(r) : NSMinY(r));
}
static NSPoint landing(NSRect r, NSRect f, int corner, BOOL *small) {
  NSPoint p = windowCorner(r, corner);
  CGFloat sx = corner & 1 ? 1 : -1, sy = corner & 2 ? 1 : -1;
  CGFloat gapX = sx > 0 ? NSMaxX(f) - p.x : p.x - NSMinX(f);
  CGFloat gapY = sy > 0 ? NSMaxY(f) - p.y : p.y - NSMinY(f);
  *small = (gapX < 116 && gapY < 142);
  CGFloat inset = *small ? 20 : 62;
  if (gapX >= 116) {
    p.x += sx * 58;
    p.y -= sy * 74;
  } else if (gapY >= 142) {
    p.x -= sx * 62;
    p.y += sy * 71;
  } else {
    p.x -= sx * inset;
    p.y -= sy * 24;
  }
  p.x = fmax(NSMinX(f) + inset, fmin(NSMaxX(f) - inset, p.x));
  CGFloat pad = *small ? 24 : 71;
  p.y = fmax(NSMinY(f) + pad, fmin(NSMaxY(f) - pad, p.y));
  return NSMakePoint(p.x - 88, p.y - 88);
}
static NSScreen *screenAt(NSPoint p) {
  for (NSScreen *s in NSScreen.screens)
    if (NSPointInRect(p, s.frame))
      return s;
  return panel.screen ?: NSScreen.mainScreen;
}
static BOOL pickWindow(BOOL snap) {
  NSArray *windows = CFBridgingRelease(CGWindowListCopyWindowInfo(
      kCGWindowListOptionOnScreenOnly | kCGWindowListExcludeDesktopElements,
      kCGNullWindowID));
  pid_t front =
      NSWorkspace.sharedWorkspace.frontmostApplication.processIdentifier;
  NSPoint mouse = NSEvent.mouseLocation;
  CGFloat best = 110;
  NSRect selected = NSZeroRect;
  int choice = anchorCorner;
  CGWindowID chosen = 0;
  pid_t owner = 0;
  for (NSDictionary *w in windows) {
    pid_t pid = [w[(__bridge id)kCGWindowOwnerPID] intValue];
    CGWindowID wid = [w[(__bridge id)kCGWindowNumber] unsignedIntValue];
    if (pid == getpid() || [w[(__bridge id)kCGWindowLayer] intValue] != 0)
      continue;
    if (!snap && (boundWindow ? (wid != boundWindow || pid != boundOwner)
                              : pid != front))
      continue;
    CGRect r;
    if (!CGRectMakeWithDictionaryRepresentation(
            (__bridge CFDictionaryRef)w[(__bridge id)kCGWindowBounds], &r) ||
        r.size.width < 180 || r.size.height < 120)
      continue;
    r.origin.y = NSMaxY(NSScreen.screens.firstObject.frame) - CGRectGetMaxY(r);
    if (snap) {
      for (int k = 0; k < 4; k++) {
        NSPoint a = windowCorner(r, k);
        CGFloat distance = hypot(mouse.x - a.x, mouse.y - a.y);
        if (distance < best) {
          best = distance;
          choice = k;
          selected = r;
          chosen = wid;
          owner = pid;
        }
      }
      if (NSPointInRect(mouse, r))
        break;
    } else {
      selected = r;
      chosen = wid;
      break;
    }
  }
  if (!chosen)
    return NO;
  edgeHidden = NO;
  if (snap) {
    boundWindow = chosen;
    boundOwner = owner;
    anchorCorner = choice;
    pinned = NO;
    [NSUserDefaults.standardUserDefaults setInteger:choice + 1
                                             forKey:@"corner"];
  }
  NSPoint edge = windowCorner(selected, choice);
  edge.x += choice & 1 ? -1 : 1;
  edge.y += choice & 2 ? -1 : 1;
  NSScreen *s = screenAt(edge);
  target = landing(selected, s.visibleFrame, choice, &compact);
  return YES;
}
static void locate(void) {
  if (chat.isVisible || game || dragging || docked())
    return;
  if (pinned) {
    target = pinnedSpot;
    compact = NO;
    return;
  }
  if (boundWindow) {
    if (pickWindow(NO))
      return;
    // Keep the binding while the window is minimized or on another Space.
    if ([NSRunningApplication
            runningApplicationWithProcessIdentifier:boundOwner]) {
      NSArray *info = CFBridgingRelease(CGWindowListCopyWindowInfo(
          kCGWindowListOptionIncludingWindow, boundWindow));
      if (info.count) {
        edgeHidden = YES;
        return;
      }
    }
    boundWindow = 0;
    edgeHidden = NO;
  }
  if (NSApp.isActive && dashboard.isVisible) {
    target = landing(dashboard.frame,
                     (dashboard.screen ?: NSScreen.mainScreen).visibleFrame,
                     anchorCorner, &compact);
    return;
  }
  pickWindow(NO);
}
