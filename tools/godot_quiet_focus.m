// Preloaded by tools/godot_quiet.sh into test runs only: Godot for macOS
// activates itself when it starts, which takes the keyboard from the app the
// person is using. This turns those calls off and shows the window unfocused.
#import <AppKit/AppKit.h>
#import <ApplicationServices/ApplicationServices.h>
#import <objc/runtime.h>

static void swap(Class c, SEL s, id block) {
	Method m = class_getInstanceMethod(c, s);
	if (m) class_replaceMethod(c, s, imp_implementationWithBlock(block), method_getTypeEncoding(m));
}

// Godot turns itself into a foreground app with this; keep it an accessory.
static OSStatus stay(const ProcessSerialNumber *psn, ProcessApplicationTransformState state) { return noErr; }
__attribute__((used, section("__DATA,__interpose"))) static struct { const void *mine, *theirs; } interpose[] = {
	{ (const void *)stay, (const void *)TransformProcessType },
};

__attribute__((constructor)) static void quiet_focus(void) {
	unsetenv("DYLD_INSERT_LIBRARIES");  // not for programs the game starts
	BOOL behind = getenv("GODOT_QUIET_BEHIND") != NULL;
	Class app = [NSApplication class], win = [NSWindow class];

	SEL policy = @selector(setActivationPolicy:);
	BOOL (*set_policy)(id, SEL, NSInteger) = (void *)class_getMethodImplementation(app, policy);
	swap(app, policy, ^BOOL(id me, NSInteger p) {
		return set_policy(me, policy, p == NSApplicationActivationPolicyRegular ? NSApplicationActivationPolicyAccessory : p);
	});
	swap(app, @selector(activateIgnoringOtherApps:), ^(id me, BOOL f) {});
	swap(app, @selector(activate), ^(id me) {});
	// Godot also fronts SystemUIServer and then itself this way.
	swap([NSRunningApplication class], @selector(activateWithOptions:), ^BOOL(id me, NSUInteger o) { return YES; });
	void (^show)(NSWindow *) = ^(NSWindow *w) {
		if (behind) [w orderBack:nil]; else [w orderFrontRegardless];
	};
	swap(win, @selector(makeKeyAndOrderFront:), ^(NSWindow *me, id sender) { show(me); });
	swap(win, @selector(makeKeyWindow), ^(NSWindow *me) {});
}
