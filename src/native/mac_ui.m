// The parts of the window macOS draws: title bar, toolbar, menu bar and right-click menus.
// What they contain is decided in `menus.blood` and arrives as text, one item a line:
//   place \t id \t on \t key \t modifiers \t title
// A click queues the item's id and wakes the window, which reads it with `sightline_ui_next`.
// Everything here runs on the main thread.
#import <Accelerate/Accelerate.h>
#import <AppKit/AppKit.h>
#import <QuartzCore/CADisplayLink.h>
#import <QuartzCore/CAMetalLayer.h>
#import <objc/runtime.h>
#include <unistd.h>
#include <sys/mman.h>

// Added to an id that came from its shortcut rather than from a click.
enum { SL_BY_KEY = 1 << 20 };

static int sl_wake = -1;
static NSMutableArray<NSNumber *> *sl_queue;
static NSMutableDictionary<NSNumber *, NSMenuItem *> *sl_items;
static NSArray<NSArray<NSString *> *> *sl_tools;
static NSMapTable<NSNumber *, NSWindow *> *sl_windows; // By the number the app gave them; weak.
static __weak NSWindow *sl_front;

// The number of a window, 0 for one that isn't ours.
static uint64_t sl_number(NSWindow *w) {
    if (w) for (NSNumber *n in sl_windows) if ([sl_windows objectForKey:n] == w) return n.unsignedLongLongValue;
    return 0;
}

static void sl_poke(void) {
    uint8_t one = 1;
    if (sl_wake >= 0) (void)!write(sl_wake, &one, 1);
}

static NSArray<NSArray<NSString *> *> *sl_lines(const uint8_t *text, size_t len) {
    NSMutableArray *out = [NSMutableArray array];
    NSString *s = [[NSString alloc] initWithBytes:text length:len encoding:NSUTF8StringEncoding];
    for (NSString *line in [s componentsSeparatedByString:@"\n"]) {
        NSArray *parts = [line componentsSeparatedByString:@"\t"];
        if (parts.count == 6) [out addObject:parts];
    }
    return out;
}

static NSString *sl_key(NSString *k, BOOL shift) {
    NSDictionary *named = @{ @"left": @(NSLeftArrowFunctionKey), @"right": @(NSRightArrowFunctionKey),
                             @"up": @(NSUpArrowFunctionKey), @"down": @(NSDownArrowFunctionKey), @"tab": @(NSTabCharacter), @"enter": @(NSCarriageReturnCharacter) };
    NSNumber *n = named[k];
    if (n) return [NSString stringWithFormat:@"%C", n.unsignedShortValue];
    return shift ? k.uppercaseString : k;
}

static NSImage *sl_image(NSString *name, BOOL on, NSString *help) {
    if (![name isEqualToString:@"VIM"]) return [NSImage imageWithSystemSymbolName:name accessibilityDescription:help];
    NSImage *image = [NSImage imageWithSize:NSMakeSize(32, 18) flipped:NO drawingHandler:^BOOL(NSRect r) {
        NSBezierPath *box = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(r, 1, 1) xRadius:4 yRadius:4];
        if (on) { [[NSColor systemGreenColor] setFill]; [box fill]; } else { [[NSColor blackColor] setStroke]; [box stroke]; }
        NSDictionary *look = @{ NSFontAttributeName: [NSFont monospacedSystemFontOfSize:10 weight:NSFontWeightHeavy],
                                NSForegroundColorAttributeName: on ? NSColor.whiteColor : NSColor.blackColor };
        NSSize size = [@"VIM" sizeWithAttributes:look];
        [@"VIM" drawAtPoint:NSMakePoint((r.size.width - size.width) / 2, (r.size.height - size.height) / 2) withAttributes:look];
        return YES;
    }];
    image.template = !on;
    image.accessibilityDescription = help;
    return image;
}

@interface SightlineUI : NSObject <NSToolbarDelegate>
@end

@implementation SightlineUI
- (void)run:(id)sender {
    NSInteger ident = [sender tag];
    if (ident <= 0) return;
    BOOL by_key = [sender isKindOfClass:NSMenuItem.class] && NSApp.currentEvent.type == NSEventTypeKeyDown;
    NSWindow *of = NSApp.keyWindow;
    if ([sender isKindOfClass:NSToolbarItem.class]) for (NSWindow *w in sl_windows.objectEnumerator) if (w.toolbar == [(NSToolbarItem *)sender toolbar]) of = w;
    [sl_queue addObject:@((int64_t)(sl_number(of) << 32) | (by_key ? ident | SL_BY_KEY : ident))];
    sl_poke();
}
- (void)themeChanged:(NSNotification *)note { sl_poke(); }
- (NSArray<NSToolbarItemIdentifier> *)toolbarAllowedItemIdentifiers:(NSToolbar *)bar { return [self toolbarDefaultItemIdentifiers:bar]; }
- (NSArray<NSToolbarItemIdentifier> *)toolbarDefaultItemIdentifiers:(NSToolbar *)bar {
    NSMutableArray *out = [NSMutableArray arrayWithObject:NSToolbarFlexibleSpaceItemIdentifier];
    for (NSUInteger i = 0; i < sl_tools.count; i++) [out addObject:[NSString stringWithFormat:@"tool%lu", (unsigned long)i]];
    return out;
}
- (NSToolbarItem *)toolbar:(NSToolbar *)bar itemForItemIdentifier:(NSToolbarItemIdentifier)name willBeInsertedIntoToolbar:(BOOL)flag {
    NSArray<NSString *> *t = sl_tools[(NSUInteger)[name substringFromIndex:4].integerValue];
    NSString *menu_of = t[4];
    NSToolbarItem *item;
    if (menu_of.length) {
        NSMenuToolbarItem *m = [[NSMenuToolbarItem alloc] initWithItemIdentifier:name];
        m.menu = [[NSMenu alloc] init];
        m.showsIndicator = YES;
        item = m;
    } else {
        item = [[NSToolbarItem alloc] initWithItemIdentifier:name];
        item.target = self;
        item.action = @selector(run:);
        item.tag = t[1].integerValue;
    }
    item.bordered = YES;
    return item;
}
@end

static SightlineUI *sl_target;

static void sl_fill(NSMenuItem *item, NSArray<NSString *> *p) {
    if (![item.title isEqualToString:p[5]]) item.title = p[5];
    NSControlStateValue state = [p[2] isEqualToString:@"1"] ? NSControlStateValueOn : NSControlStateValueOff;
    if (item.state != state) item.state = state;
}

static NSMenuItem *sl_make(NSArray<NSString *> *p) {
    if (p[5].length == 0) return [NSMenuItem separatorItem];
    NSString *mods = p[4];
    if ([mods isEqualToString:@"h"]) return [NSMenuItem sectionHeaderWithTitle:p[5]];
    BOOL shift = [mods containsString:@"s"];
    NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:p[5] action:@selector(run:) keyEquivalent:sl_key(p[3], shift)];
    NSEventModifierFlags flags = 0;
    if ([mods containsString:@"c"]) flags |= NSEventModifierFlagCommand;
    if (shift) flags |= NSEventModifierFlagShift;
    if ([mods containsString:@"o"]) flags |= NSEventModifierFlagOption;
    if ([mods containsString:@"t"]) flags |= NSEventModifierFlagControl;
    item.keyEquivalentModifierMask = flags;
    item.target = sl_target;
    item.tag = p[1].integerValue;
    sl_fill(item, p);
    return item;
}

static NSMenu *sl_menu(NSMenu *bar, NSString *title, NSInteger at) {
    for (NSMenuItem *top in bar.itemArray) if ([top.submenu.title isEqualToString:title]) return top.submenu;
    NSMenuItem *top = [[NSMenuItem alloc] initWithTitle:title action:nil keyEquivalent:@""];
    top.submenu = [[NSMenu alloc] initWithTitle:title];
    if (at < 0 || at > bar.numberOfItems) [bar addItem:top]; else [bar insertItem:top atIndex:at];
    return top.submenu;
}

static void sl_build_menus(NSArray<NSArray<NSString *> *> *lines) {
    NSMenu *bar = NSApp.mainMenu;
    if (!bar) return;
    NSMenu *app = bar.itemArray.firstObject.submenu;
    [app insertItem:[NSMenuItem separatorItem] atIndex:0];
    NSMenuItem *about = [[NSMenuItem alloc] initWithTitle:[@"About " stringByAppendingString:app.title] action:@selector(orderFrontStandardAboutPanel:) keyEquivalent:@""];
    [app insertItem:about atIndex:0];
    sl_menu(bar, @"File", 1);
    NSMenu *edit = sl_menu(bar, @"Edit", 2), *view = sl_menu(bar, @"View", 3);
    sl_menu(bar, @"Repository", 4);
    [edit addItem:[NSMenuItem separatorItem]];
    // Ours go above "Enter Full Screen".
    NSInteger above = 0;
    // Blood's own "Close" takes ⌘W, even when hidden, and would close the window instead of a tab. File has ⇧⌘W for that.
    NSMenu *window = sl_menu(bar, @"Window", -1);
    for (NSMenuItem *it in [window.itemArray copy]) if (it.action == @selector(performClose:)) [window removeItem:it];
    for (NSArray<NSString *> *p in lines) {
        NSArray<NSString *> *path = [p[0] componentsSeparatedByString:@"/"];
        if ([path[0] isEqualToString:@"Toolbar"]) continue;
        NSMenu *menu = sl_menu(bar, path[0], -1);
        NSMenuItem *item = sl_make(p);
        if (path.count > 1) {
            NSMenuItem *holder = [menu itemWithTitle:path[1]];
            if (!holder) {
                holder = [[NSMenuItem alloc] initWithTitle:path[1] action:nil keyEquivalent:@""];
                holder.submenu = [[NSMenu alloc] initWithTitle:path[1]];
                if (menu == view) [menu insertItem:holder atIndex:above++]; else [menu addItem:holder];
            }
            [holder.submenu addItem:item];
        } else if (menu == view) [menu insertItem:item atIndex:above++];
        else [menu addItem:item];
        if (!item.isSeparatorItem) sl_items[@(item.tag)] = item;
    }
    [view insertItem:[NSMenuItem separatorItem] atIndex:above];
    NSApp.helpMenu = sl_menu(bar, @"Help", -1);
}

static void sl_dress_tools(NSToolbar *bar) {
    for (NSToolbarItem *item in bar.items) {
        if (![item.itemIdentifier hasPrefix:@"tool"]) continue;
        NSArray<NSString *> *t = sl_tools[(NSUInteger)[item.itemIdentifier substringFromIndex:4].integerValue];
        NSString *look = [NSString stringWithFormat:@"%@%@", t[3], t[2]];
        if (![item.paletteLabel isEqualToString:look]) {
            item.paletteLabel = look;
            item.image = sl_image(t[3], [t[2] isEqualToString:@"1"], t[5]);
        }
        item.label = item.toolTip = t[5];
        if (![item isKindOfClass:NSMenuToolbarItem.class]) continue;
        // A copy of the submenu with the same name in the View menu, checkmarks included.
        NSMenu *from = [[NSApp.mainMenu itemWithTitle:@"View"] ?: [NSApp.mainMenu itemAtIndex:3] submenu];
        ((NSMenuToolbarItem *)item).menu = [[from itemWithTitle:t[4]].submenu copy] ?: [[NSMenu alloc] init];
    }
}

// The window the app calls `number`. A new one is the oldest that has no number yet.
static NSWindow *sl_window(uint64_t number) {
    NSWindow *w = [sl_windows objectForKey:@(number)];
    if (w) return w;
    for (NSWindow *each in NSApp.windows) {
        if (!(each.styleMask & NSWindowStyleMaskTitled) || each.sheetParent || [each isKindOfClass:NSPanel.class] || sl_number(each)) continue;
        if (!w || each.windowNumber < w.windowNumber) w = each;
    }
    if (w) [sl_windows setObject:w forKey:@(number)];
    return w;
}

// As big as the window in front, and a bit lower to the right, so both can be seen.
static void sl_cascade(NSWindow *w, NSWindow *from) {
    if (!from || from == w || (from.styleMask & NSWindowStyleMaskFullScreen)) return;
    NSRect f = NSOffsetRect(from.frame, 28, -28), room = (from.screen ?: NSScreen.mainScreen).visibleFrame;
    for (NSUInteger i = 0; i < sl_windows.count; i++) for (NSWindow *other in sl_windows.objectEnumerator) if (other != w && other.visible && NSEqualPoints(other.frame.origin, f.origin)) f = NSOffsetRect(f, 28, -28);
    if (NSMaxX(f) > NSMaxX(room)) f.origin.x = MAX(NSMinX(room), NSMaxX(room) - f.size.width);
    if (NSMinY(f) < NSMinY(room)) f.origin.y = MIN(NSMinY(room), NSMaxY(room) - f.size.height);
    [w setFrame:f display:YES];
}

/// Sets up a window on its first call, then keeps titles, checkmarks and icons current.
int32_t sightline_ui_show(int32_t wake, uint64_t number, int32_t front, const uint8_t *text, size_t len, const uint8_t *under, size_t under_len) {
    @autoreleasepool {
        if (!sl_windows) sl_windows = [NSMapTable strongToWeakObjectsMapTable];
        NSWindow *w = sl_window(number);
        if (!w) return 0;
        NSArray<NSArray<NSString *> *> *lines = sl_lines(text, len);
        sl_tools = [lines filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSArray *p, id _) { return [p[0] isEqualToString:@"Toolbar"]; }]];
        if (!sl_target) {
            sl_target = [[SightlineUI alloc] init];
            sl_queue = [NSMutableArray array];
            sl_items = [NSMutableDictionary dictionary];
            sl_wake = wake;
            NSWindow.allowsAutomaticWindowTabbing = NO;
            [NSDistributedNotificationCenter.defaultCenter addObserver:sl_target selector:@selector(themeChanged:) name:@"AppleInterfaceThemeChangedNotification" object:nil];
            sl_build_menus(lines);
        } else if (front) {
            for (NSArray<NSString *> *p in lines) { NSMenuItem *item = sl_items[@(p[1].integerValue)]; if (item && p[5].length) sl_fill(item, p); }
        }
        if (w.toolbar.delegate != sl_target) {
            // Blood opens windows with their content under an invisible title bar: the three buttons then cover
            // our content, and macOS ignores a double-click there. Give the normal one back.
            NSResponder *focus = w.firstResponder;
            NSRect frame = w.frame;
            w.styleMask &= ~NSWindowStyleMaskFullSizeContentView;
            w.titlebarAppearsTransparent = NO;
            w.titleVisibility = NSWindowTitleVisible;
            NSToolbar *bar = [[NSToolbar alloc] initWithIdentifier:@"sightline"];
            bar.delegate = sl_target;
            bar.displayMode = NSToolbarDisplayModeIconOnly;
            bar.allowsUserCustomization = NO;
            w.toolbarStyle = NSWindowToolbarStyleUnified;
            w.toolbar = bar;
            [w setFrame:frame display:YES];
            sl_cascade(w, sl_front);
            sl_front = w; // Another new one goes below this one.
            if (focus && focus != w) [w makeFirstResponder:focus];
        }
        if (front) sl_front = w;
        sl_dress_tools(w.toolbar);
        NSString *sub = [[NSString alloc] initWithBytes:under length:under_len encoding:NSUTF8StringEncoding] ?: @"";
        if (![w.subtitle isEqualToString:sub]) w.subtitle = sub;
        return 1;
    }
}

void sightline_ui_raise(uint64_t number) { [[sl_windows objectForKey:@(number)] makeKeyAndOrderFront:nil]; }

/// The next clicked item's id with its window's number in the upper half, 0 for none.
int64_t sightline_ui_next(void) {
    if (sl_queue.count == 0) return 0;
    int64_t ident = sl_queue.firstObject.longLongValue;
    [sl_queue removeObjectAtIndex:0];
    return ident;
}

/// Opens a menu at the pointer once the current event is done with.
int32_t sightline_ui_popup(const uint8_t *text, size_t len) {
    if (!sl_target) return 0;
    NSArray *lines = sl_lines(text, len);
    dispatch_async(dispatch_get_main_queue(), ^{
        NSMenu *menu = [[NSMenu alloc] init];
        for (NSArray<NSString *> *p in lines) [menu addItem:sl_make(p)];
        NSWindow *w = NSApp.keyWindow;
        BOOL right = (NSEvent.pressedMouseButtons & 2) != 0;
        [menu popUpMenuPositioningItem:nil atLocation:NSEvent.mouseLocation inView:nil];
        // The menu swallowed the button's release; without it the window thinks it is still held.
        if (w && right) [NSApp postEvent:[NSEvent mouseEventWithType:NSEventTypeRightMouseUp location:w.mouseLocationOutsideOfEventStream modifierFlags:0 timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:w.windowNumber context:nil eventNumber:0 clickCount:1 pressure:0] atStart:NO];
        sl_poke();
    });
    return 1;
}

void sightline_ui_beep(void) { NSBeep(); }

int32_t sightline_ui_dark(void) {
    @autoreleasepool { return [[NSUserDefaults.standardUserDefaults stringForKey:@"AppleInterfaceStyle"] isEqualToString:@"Dark"]; }
}

// MARK: Measuring (`--glide`, see swift/bench/load.sh)

static _Atomic int sl_shown;
static int sl_ticks;

@interface SLTicker : NSObject
@end
@implementation SLTicker
- (void)tick:(CADisplayLink *)link { sl_ticks++; sl_poke(); }
@end

/// Screen refreshes since the last call; the first call starts counting them, and the frames that reach the screen.
int32_t sightline_ui_ticks(void) {
    static CADisplayLink *link;
    if (!link) {
        Method m = class_getInstanceMethod(CAMetalLayer.class, @selector(nextDrawable));
        id (*next)(id, SEL) = (id (*)(id, SEL))method_getImplementation(m);
        method_setImplementation(m, imp_implementationWithBlock(^id(CAMetalLayer *layer) {
            id<CAMetalDrawable> d = next(layer, @selector(nextDrawable));
            [d addPresentedHandler:^(id<MTLDrawable> done) { if (done.presentedTime > 0) sl_shown++; }];
            return d;
        }));
        NSWindow *w = nil;
        for (NSWindow *each in NSApp.windows) if (each.visible && each.frame.size.width > 400) { w = each; break; }
        if (!w) return 0;
        link = [w.contentView displayLinkWithTarget:[SLTicker new] selector:@selector(tick:)];
        [link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    }
    int32_t n = sl_ticks;
    sl_ticks = 0;
    return n;
}

int32_t sightline_ui_shown(void) { return sl_shown; }

// MARK: Pictures and diagrams for the Markdown preview

#import <WebKit/WebKit.h>
#import <PDFKit/PDFKit.h>
#include <dlfcn.h>

// Finished diagrams by ticket, until a worker has read them. Guarded by itself.
static NSMutableDictionary<NSNumber *, NSImage *> *sl_drawn;
static NSMutableArray<NSArray *> *sl_waiting; // ticket, source, dark
static NSMutableArray<NSNumber *> *sl_done;
static WKWebView *sl_web;
static int32_t sl_ticket, sl_current;

static NSString *sl_text(const uint8_t *text, size_t len) { return [[NSString alloc] initWithBytes:text length:len encoding:NSUTF8StringEncoding]; }

static NSString *sl_mermaid(void) {
    NSString *path = [NSBundle.mainBundle pathForResource:@"mermaid.min" ofType:@"js"];
    if (!path) { // Started from build/ instead of an app.
        NSString *here = NSBundle.mainBundle.executablePath.stringByDeletingLastPathComponent;
        path = [here stringByAppendingPathComponent:@"../Resources/Vendor/mermaid.min.js"].stringByStandardizingPath;
    }
    return [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil];
}

static void sl_draw_next(void);

static void sl_finish(int32_t ticket, NSImage *image) {
    if (sl_current != ticket) return; // It was given up on.
    sl_current = 0;
    if (image) @synchronized (sl_drawn) { sl_drawn[@(ticket)] = image; }
    [sl_done addObject:@(image ? ticket : -ticket)];
    sl_poke();
    sl_draw_next();
}

static void sl_run(WKWebView *web, NSArray *job);

// A script started while the page still loads is thrown away with the old page.
static void sl_run_when_loaded(WKWebView *web, NSArray *job) {
    if (web != sl_web || sl_current != [job[0] intValue]) return;
    if (!web.loading) { sl_run(web, job); return; }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 15 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ sl_run_when_loaded(web, job); });
}

static void sl_draw_next(void) {
    if (sl_current) return;
    if (!sl_waiting.count) {
        // The web view takes far more memory than the rest of the app: it goes when it has been idle for a while.
        int32_t last = sl_ticket;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ if (!sl_current && sl_ticket == last) sl_web = nil; });
        return;
    }
    NSArray *job = sl_waiting.firstObject;
    [sl_waiting removeObjectAtIndex:0];
    int32_t ticket = [job[0] intValue];
    sl_current = ticket;
    if (!sl_web) {
        dlopen("/System/Library/Frameworks/WebKit.framework/WebKit", RTLD_LAZY);
        NSString *library = sl_mermaid();
        Class view = NSClassFromString(@"WKWebView");
        if (!library || !view) { sl_finish(ticket, nil); return; }
        WKWebViewConfiguration *c = [[NSClassFromString(@"WKWebViewConfiguration") alloc] init];
        c.websiteDataStore = [NSClassFromString(@"WKWebsiteDataStore") nonPersistentDataStore];
        WKUserScript *s = [[NSClassFromString(@"WKUserScript") alloc] initWithSource:library injectionTime:WKUserScriptInjectionTimeAtDocumentEnd forMainFrameOnly:YES inContentWorld:[NSClassFromString(@"WKContentWorld") defaultClientWorld]];
        [c.userContentController addUserScript:s];
        c.defaultWebpagePreferences.allowsContentJavaScript = NO; // Only our own script runs.
        sl_web = [[view alloc] initWithFrame:NSMakeRect(0, 0, 1200, 800) configuration:c];
        [sl_web setValue:@NO forKey:@"drawsBackground"];
        // Nothing in a diagram may reach the network.
        [sl_web loadHTMLString:@"<!doctype html><meta charset=utf-8><meta http-equiv=Content-Security-Policy content=\"default-src 'none'; style-src 'unsafe-inline'; img-src data:; font-src data:\"><style>body{margin:0;overflow:hidden;background:transparent;font:14px -apple-system}</style><div id=d></div>" baseURL:nil];
    }
    sl_run_when_loaded(sl_web, job);
    // One that never ends must not hold up the others.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 20 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ if (sl_current == ticket) { sl_web = nil; sl_finish(ticket, nil); } });
}

static void sl_run(WKWebView *web, NSArray *job) {
    int32_t ticket = [job[0] intValue];
    web.frame = NSMakeRect(0, 0, 1200, 800); // Gantt charts are as wide as the page, which the last diagram may have shrunk.
    NSString *js = @"for (let i = 0; typeof mermaid === 'undefined'; i++) { if (i > 400) throw 'no library'; await new Promise(r => setTimeout(r, 20)); }"
        "mermaid.initialize({ startOnLoad: false, securityLevel: 'strict', theme: dark ? 'dark' : 'default', suppressErrorRendering: true });"
        "const { svg } = await mermaid.render('sl' + ticket, source);"
        "const box = document.getElementById('d'); box.innerHTML = svg; const el = box.querySelector('svg');"
        "const v = el.viewBox.baseVal, r = el.getBoundingClientRect();"
        "const w = v && v.width || r.width, h = v && v.height || r.height; if (!(w > 0 && h > 0)) throw 'empty';"
        "const s = Math.min(2, 16000 / w, 16000 / h, Math.sqrt(12e6 / (w * h))) / devicePixelRatio;" // The snapshot has the screen's density on top.
        "el.style.maxWidth = 'none'; el.style.display = 'block'; el.setAttribute('width', w * s); el.setAttribute('height', h * s);"
        "return [w, h, w * s, h * s];";
    [web callAsyncJavaScript:js arguments:@{ @"source": job[1], @"dark": job[2], @"ticket": job[0] } inFrame:nil inContentWorld:[NSClassFromString(@"WKContentWorld") defaultClientWorld] completionHandler:^(id got, NSError *error) {
        NSArray<NSNumber *> *n = [got isKindOfClass:NSArray.class] ? got : nil;
        if (error && getenv("SIGHTLINE_DEBUG")) fprintf(stderr, "diagram: %s\n", error.userInfo.description.UTF8String);
        if (error || n.count != 4 || sl_current != ticket) { sl_finish(ticket, nil); return; }
        NSRect all = NSMakeRect(0, 0, ceil(n[2].doubleValue), ceil(n[3].doubleValue));
        web.frame = all;
        WKSnapshotConfiguration *shot = [[NSClassFromString(@"WKSnapshotConfiguration") alloc] init];
        shot.rect = all;
        [web takeSnapshotWithConfiguration:shot completionHandler:^(NSImage *image, NSError *failed) {
            image.size = NSMakeSize(ceil(n[0].doubleValue), ceil(n[1].doubleValue));
            sl_finish(ticket, failed ? nil : image);
        }];
    }];
}

int32_t sightline_ui_diagram(const uint8_t *text, size_t len, int32_t dark) {
    if (!sl_done) { sl_done = [NSMutableArray array]; sl_waiting = [NSMutableArray array]; sl_drawn = [NSMutableDictionary dictionary]; }
    int32_t ticket = ++sl_ticket;
    [sl_waiting addObject:@[@(ticket), sl_text(text, len) ?: @"", @(dark != 0)]];
    dispatch_async(dispatch_get_main_queue(), ^{ sl_draw_next(); });
    return ticket;
}

int32_t sightline_ui_diagram_done(void) {
    NSNumber *n = sl_done.firstObject;
    if (!n) return 0;
    [sl_done removeObjectAtIndex:0];
    return n.intValue;
}

static NSData *sl_fetch(NSURL *url) {
    __block NSData *got = nil;
    dispatch_semaphore_t end = dispatch_semaphore_create(0);
    NSURLSessionConfiguration *c = NSURLSessionConfiguration.ephemeralSessionConfiguration;
    c.timeoutIntervalForRequest = 8;
    c.timeoutIntervalForResource = 15;
    NSURLSession *s = [NSURLSession sessionWithConfiguration:c];
    [[s dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *r, NSError *e) {
        NSInteger code = [r isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)r).statusCode : 0;
        if (!e && code == 200 && data.length < 30000000) got = data;
        dispatch_semaphore_signal(end);
    }] resume];
    dispatch_semaphore_wait(end, DISPATCH_TIME_FOREVER);
    [s finishTasksAndInvalidate];
    return got;
}

static NSSize sl_page_size(PDFPage *page) {
    NSRect r = [page boundsForBox:kPDFDisplayBoxCropBox];
    return page.rotation % 180 ? NSMakeSize(r.size.height, r.size.width) : r.size;
}

// Writes the width and height of each page. Runs on a worker's thread.
int32_t sightline_ui_pdf_pages(const uint8_t *text, size_t len, float *sizes, size_t room) {
    @autoreleasepool {
        PDFDocument *doc = [[PDFDocument alloc] initWithURL:[NSURL fileURLWithPath:sl_text(text, len)]];
        if (!doc) return -1;
        if (doc.isLocked) return -2;
        NSUInteger n = MIN(doc.pageCount, room / 2);
        for (NSUInteger i = 0; i < n; i++) @autoreleasepool {
            NSSize s = sl_page_size([doc pageAtIndex:i]);
            sizes[i * 2] = MAX(s.width, 1);
            sizes[i * 2 + 1] = MAX(s.height, 1);
        }
        return (int32_t)n;
    }
}

// A page as an image that is drawn when it is needed, at the size it is needed in. `from` is `pdf:<page>:<width>:<path>`.
static NSImage *sl_pdf_page(NSString *from) {
    NSArray<NSString *> *parts = [from componentsSeparatedByString:@":"];
    if (parts.count < 4) return nil;
    NSString *path = [[parts subarrayWithRange:NSMakeRange(3, parts.count - 3)] componentsJoinedByString:@":"];
    PDFDocument *doc = [[PDFDocument alloc] initWithURL:[NSURL fileURLWithPath:path]];
    PDFPage *page = parts[1].integerValue < (NSInteger)doc.pageCount ? [doc pageAtIndex:parts[1].integerValue] : nil;
    if (!page || doc.isLocked) return nil;
    NSSize own = sl_page_size(page);
    CGFloat scale = parts[2].doubleValue / MAX(own.width, 1);
    return [NSImage imageWithSize:NSMakeSize(own.width * scale, own.height * scale) flipped:NO drawingHandler:^BOOL(NSRect r) {
        CGContextRef c = NSGraphicsContext.currentContext.CGContext;
        CGContextSetRGBFillColor(c, 1, 1, 1, 1);
        CGContextFillRect(c, r);
        CGContextScaleCTM(c, r.size.width / own.width, r.size.height / own.height);
        (void)doc; // The page doesn't keep its document.
        [page drawWithBox:kPDFDisplayBoxCropBox toContext:c];
        return YES;
    }];
}

// Both run on a worker's thread, one after the other; the picture waits in between in that thread's own storage.
int64_t sightline_ui_picture_size(const uint8_t *text, size_t len) {
    @autoreleasepool {
        NSString *from = sl_text(text, len);
        NSImage *image = nil;
        BOOL drawn = [from hasPrefix:@"diagram:"];
        if (drawn) {
            NSNumber *ticket = @([from substringFromIndex:8].intValue);
            @synchronized (sl_drawn) { image = sl_drawn[ticket]; [sl_drawn removeObjectForKey:ticket]; }
        } else if ([from hasPrefix:@"pdf:"]) {
            image = sl_pdf_page(from);
        } else if ([from hasPrefix:@"svg:"]) {
            image = [[NSImage alloc] initWithContentsOfFile:[from substringFromIndex:4]];
            // Icons are a few points wide: looked at alone they are shown larger.
            CGFloat most = MAX(image.size.width, image.size.height);
            if (most > 0 && most < 320) image.size = NSMakeSize(image.size.width * 320 / most, image.size.height * 320 / most);
        } else if ([from hasPrefix:@"http"]) {
            NSURL *url = [NSURL URLWithString:from];
            NSData *data = url ? sl_fetch(url) : nil;
            image = data ? [[NSImage alloc] initWithData:data] : nil;
        } else image = [[NSImage alloc] initWithContentsOfFile:from];
        NSImageRep *rep = image.representations.firstObject;
        if (!rep) return 0;
        // A bitmap counts in pixels, like in a browser; a drawing has its own size.
        NSSize size = !drawn && [rep isKindOfClass:NSBitmapImageRep.class] ? NSMakeSize(rep.pixelsWide, rep.pixelsHigh) : image.size;
        if (size.width < 1 || size.height < 1 || size.width > 50000 || size.height > 50000) return 0;
        NSThread.currentThread.threadDictionary[@"sightline.picture"] = image;
        return ((int64_t)ceil(size.width) << 32) | (int64_t)ceil(size.height);
    }
}

// The pixels are on the graphics card and the buffer is about to be freed: macOS would keep its pages (100 MB and more) for later.
void sightline_ui_forget(uint8_t *bytes, size_t len) {
    uintptr_t page = (uintptr_t)getpagesize(), from = ((uintptr_t)bytes + page - 1) & ~(page - 1), to = ((uintptr_t)bytes + len) & ~(page - 1);
    if (to > from) madvise((void *)from, to - from, MADV_FREE_REUSABLE);
}

// A bitmap drawn into a context leaves a converted copy in CoreGraphics' cache that outlives the image
// (100 MB for a page of diagrams), so bitmaps are converted and scaled without a context.
static BOOL sl_copy_bitmap(CGImageRef bits, CGColorSpaceRef space, uint8_t *out, int32_t w, int32_t h) {
    vImage_CGImageFormat f = { .bitsPerComponent = 8, .bitsPerPixel = 32, .colorSpace = space, .bitmapInfo = (CGBitmapInfo)kCGImageAlphaPremultipliedLast };
    vImage_Buffer from = { 0 }, to = { out, h, w, (size_t)w * 4 };
    if (vImageBuffer_InitWithCGImage(&from, &f, NULL, bits, kvImageNoFlags) != kvImageNoError) return NO;
    vImage_Error e = kvImageNoError;
    if (from.width == to.width && from.height == to.height) for (int32_t y = 0; y < h; y++) memcpy(out + (size_t)y * w * 4, (uint8_t *)from.data + y * from.rowBytes, (size_t)w * 4);
    else e = vImageScale_ARGB8888(&from, &to, NULL, kvImageHighQualityResampling);
    sightline_ui_forget(from.data, from.rowBytes * from.height);
    free(from.data);
    return e == kvImageNoError;
}

int32_t sightline_ui_picture_draw(uint8_t *out, size_t len, int32_t w, int32_t h) {
    @autoreleasepool {
        NSMutableDictionary *own = NSThread.currentThread.threadDictionary;
        NSImage *image = own[@"sightline.picture"];
        [own removeObjectForKey:@"sightline.picture"];
        if (!image || w < 1 || h < 1 || len < (size_t)w * h * 4) return 0;
        CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
        NSImageRep *rep = image.representations.firstObject;
        BOOL bitmap = [rep isKindOfClass:NSBitmapImageRep.class] || [rep isKindOfClass:NSClassFromString(@"NSCGImageSnapshotRep")];
        CGImageRef bits = bitmap ? [image CGImageForProposedRect:NULL context:nil hints:nil] : NULL;
        BOOL copied = bits && sl_copy_bitmap(bits, space, out, w, h);
        CGContextRef c = copied ? NULL : CGBitmapContextCreate(out, w, h, 8, (size_t)w * 4, space, (uint32_t)kCGImageAlphaPremultipliedLast);
        CGColorSpaceRelease(space);
        if (!c && !copied) return 0;
        if (c) {
        CGContextSetInterpolationQuality(c, kCGInterpolationHigh);
        [NSGraphicsContext saveGraphicsState];
        NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithCGContext:c flipped:NO];
        [image drawInRect:NSMakeRect(0, 0, w, h) fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1];
        [NSGraphicsContext restoreGraphicsState];
        CGContextRelease(c);
        }
        // The window wants colors that are not multiplied by their transparency.
        for (size_t i = 0; i < (size_t)w * h * 4; i += 4) {
            uint32_t a = out[i + 3];
            if (a == 0 || a == 255) continue;
            for (int k = 0; k < 3; k++) { uint32_t v = out[i + k] * 255 / a; out[i + k] = v > 255 ? 255 : v; }
        }
        return 1;
    }
}
