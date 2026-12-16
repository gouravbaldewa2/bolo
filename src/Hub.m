#import "Hub.h"
#import "BoloCore.h"
#import <QuartzCore/QuartzCore.h>
#import <AVKit/AVKit.h>
#import <CoreText/CoreText.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

#pragma mark - Look

// Pages sit in a centred column this wide, so full screen on a big display stays balanced.
static const CGFloat kPageMax = 1200;

static NSColor *RGB(CGFloat r, CGFloat g, CGFloat b) { return [NSColor colorWithSRGBRed:r green:g blue:b alpha:1]; }
// Every colour has a light and a dark version and switches with the Mac's appearance.
static NSColor *Dyn(NSColor *light, NSColor *dark) {
    return [NSColor colorWithName:nil dynamicProvider:^NSColor *(NSAppearance *a) {
        return [a bestMatchFromAppearancesWithNames:@[NSAppearanceNameAqua, NSAppearanceNameDarkAqua]] == NSAppearanceNameDarkAqua ? dark : light;
    }];
}
// Light is the "training plan" look: cool paper, white cards, navy ink, a coral accent.
// Dark borrows the studio look: charcoal panels, hairline edges, a lime accent.
static NSColor *Paper(void)    { return Dyn(RGB(0.953, 0.961, 0.973), RGB(0.051, 0.055, 0.063)); }
static NSColor *Side(void)     { return Dyn(RGB(0.953, 0.961, 0.973), RGB(0.039, 0.043, 0.047)); }
static NSColor *Ink(void)      { return Dyn(RGB(0.059, 0.106, 0.176), RGB(0.925, 0.929, 0.933)); }
static NSColor *Muted(void)    { return Dyn(RGB(0.290, 0.333, 0.408), RGB(0.545, 0.565, 0.588)); }
static NSColor *Rule(void)     { return Dyn(RGB(0.902, 0.918, 0.941), RGB(0.141, 0.153, 0.173)); }
static NSColor *Card(void)     { return Dyn(RGB(1.0, 1.0, 1.0), RGB(0.078, 0.086, 0.098)); }
static NSColor *Indigo(void)   { return Dyn(RGB(0.114, 0.310, 0.839), RGB(0.659, 0.757, 1.0)); }
static NSColor *Track(void)    { return Dyn(RGB(0.929, 0.941, 0.957), RGB(0.122, 0.133, 0.149)); }
static NSColor *Soft(void)     { return Dyn(RGB(0.953, 0.961, 0.973), RGB(0.059, 0.067, 0.075)); }
static NSColor *CoolTint(void) { return Dyn(RGB(0.929, 0.949, 1.0), RGB(0.090, 0.125, 0.200)); }
static NSColor *GoodInk(void)  { return Dyn(RGB(0.086, 0.439, 0.239), RGB(0.494, 0.886, 0.627)); }
static NSColor *GoodFill(void) { return RGB(0.122, 0.616, 0.333); }
static NSColor *GoodTint(void) { return Dyn(RGB(0.918, 0.969, 0.937), RGB(0.075, 0.149, 0.106)); }
static NSColor *WarnInk(void)  { return Dyn(RGB(0.698, 0.227, 0.122), RGB(1.0, 0.710, 0.278)); }
static NSColor *WarnTint(void) { return Dyn(RGB(1.0, 0.949, 0.933), RGB(0.165, 0.125, 0.063)); }
static NSColor *Faint(void)    { return Dyn(RGB(0.604, 0.643, 0.698), RGB(0.365, 0.384, 0.408)); }
static NSColor *Selected(void) { return Dyn(RGB(1.0, 1.0, 1.0), RGB(0.110, 0.122, 0.137)); }
static NSColor *Gold(void)     { return RGB(0.80, 0.58, 0.18); }
// Card edges show only in dark mode; light cards sit on the paper without an outline.
static NSColor *RaisedEdge(void) { return Dyn(RGB(0.906, 0.914, 0.929), RGB(0.122, 0.133, 0.149)); }
static NSColor *CardEdge(void) { return Dyn([NSColor clearColor], RGB(0.122, 0.133, 0.149)); }
// The accent: coral by day, lime at night. Text on it is always dark navy.
static NSColor *SaffronC(CGFloat a) {
    return Dyn([NSColor colorWithSRGBRed:1.0 green:0.357 blue:0.227 alpha:a], [NSColor colorWithSRGBRed:0.831 green:1.0 blue:0.247 alpha:a]);
}
static NSColor *OnAccent(void) { return RGB(0.059, 0.106, 0.176); }

// Bricolage Grotesque for headings, Figtree for everything else. Both ship inside the app
// (SIL Open Font License); the Mac's own fonts stand in if they ever fail to load.
static void RegisterBoloFonts(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableArray *dirs = [NSMutableArray array];
        NSString *res = [[NSBundle mainBundle] resourcePath];
        if (res) [dirs addObject:[res stringByAppendingPathComponent:@"Fonts"]];
        [dirs addObject:@"fonts"];   // the preview tool runs from the project folder
        for (NSString *dir in dirs)
            for (NSString *f in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:dir error:nil] ?: @[])
                if ([f.pathExtension isEqualToString:@"ttf"])
                    CTFontManagerRegisterFontsForURL((__bridge CFURLRef)[NSURL fileURLWithPath:[dir stringByAppendingPathComponent:f]], kCTFontManagerScopeProcess, NULL);
    });
}

static NSFont *VariableFont(NSString *family, CGFloat size, NSDictionary *axes) {
    RegisterBoloFonts();
    NSFontDescriptor *d = [NSFontDescriptor fontDescriptorWithFontAttributes:@{NSFontFamilyAttribute: family, NSFontVariationAttribute: axes}];
    NSFont *f = [NSFont fontWithDescriptor:d size:size];
    return [f.familyName isEqualToString:family] ? f : nil;
}

static const long kWght = 0x77676874, kOpsz = 0x6F70737A;

// Display type for page titles and card headings.
static NSFont *Display(CGFloat size) {
    double weight = size >= 26 ? 800 : 700;
    return VariableFont(@"Bricolage Grotesque", size, @{@(kWght): @(weight), @(kOpsz): @(MAX(12, MIN(96, size)))})
        ?: [NSFont systemFontOfSize:size weight:NSFontWeightBold];
}
static NSFont *Sans(CGFloat size, NSFontWeight w) {
    double weight = w <= 0.01 ? 400 : w < 0.25 ? 500 : w < 0.35 ? 600 : 700;
    return VariableFont(@"Figtree", size, @{@(kWght): @(weight)}) ?: [NSFont systemFontOfSize:size weight:w];
}

NSFont *BoloDisplayFont(CGFloat size) { return Display(size); }
NSFont *BoloSansFont(CGFloat size, NSFontWeight w) { return Sans(size, w); }
NSColor *BoloDynamic(NSColor *light, NSColor *dark) { return Dyn(light, dark); }
NSColor *BoloAccent(CGFloat a) { return SaffronC(a); }
NSColor *BoloOnAccent(void) { return OnAccent(); }
NSColor *BoloInk(void) { return Ink(); }
NSColor *BoloMuted(void) { return Muted(); }
NSColor *BoloCardFill(void) { return Card(); }
NSColor *BoloCardEdge(void) { return CardEdge(); }
NSColor *BoloTrack(void) { return Track(); }

static NSImage *Symbol(NSString *name, CGFloat size, NSColor *color) {
    NSImageSymbolConfiguration *cfg = [NSImageSymbolConfiguration configurationWithPointSize:size weight:NSFontWeightMedium];
    NSImage *s = [[NSImage imageWithSystemSymbolName:name accessibilityDescription:nil] imageWithSymbolConfiguration:cfg];
    if (!s) return nil;
    return [NSImage imageWithSize:s.size flipped:NO drawingHandler:^BOOL(NSRect r) {
        [s drawInRect:r];
        [color set];
        NSRectFillUsingOperation(r, NSCompositingOperationSourceAtop);
        return YES;
    }];
}

static NSTextField *Text(NSString *s, NSFont *font, NSColor *color) {
    NSTextField *t = [NSTextField labelWithString:s ?: @""];
    t.font = font;
    t.textColor = color;
    return t;
}

static CGFloat TextHeight(NSString *s, NSFont *font, CGFloat width) {
    NSRect r = [s boundingRectWithSize:NSMakeSize(width, CGFLOAT_MAX)
                               options:NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingUsesFontLeading
                            attributes:@{NSFontAttributeName: font}];
    return ceil(r.size.height);
}

static NSString *Compact(NSUInteger n) {
    if (n >= 1000000) return [NSString stringWithFormat:@"%.1fM", n / 1e6];
    if (n >= 10000) return [NSString stringWithFormat:@"%.1fK", n / 1e3];
    NSNumberFormatter *f = [NSNumberFormatter new];
    f.numberStyle = NSNumberFormatterDecimalStyle;
    return [f stringFromNumber:@(n)];
}

static BOOL ReduceMotion(void) { return NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion; }

// Every filled, rounded panel (radius 12 or more) is a raised card: a soft shadow under it and, for cards
// small enough to be one thing (not a whole page column), a lift and a light sheen that follows the pointer.
// Anything you can click shows the pointing hand, so it feels clickable before you try it. Buttons with
// their own cursor rules (PrimaryButton, PillTab) override this.
@implementation NSButton (BoloPointer)
- (void)resetCursorRects { if (self.enabled && !self.hidden) [self addCursorRect:self.bounds cursor:NSCursor.pointingHandCursor]; }
@end
@implementation NSSegmentedControl (BoloPointer)
- (void)resetCursorRects { if (self.enabled) [self addCursorRect:self.bounds cursor:NSCursor.pointingHandCursor]; }
@end

@interface FlippedView : NSView
@property (nonatomic, strong) NSColor *fill;
@property (nonatomic, strong) NSColor *border;
@property (nonatomic) CGFloat radius;
@property (nonatomic) BOOL flat;   // a filled panel that should stay flat on the page
@end
@implementation FlippedView {
    NSTrackingArea *_liftArea;
    BOOL _hovered;
    NSPoint _pointer;
}
- (BOOL)isFlipped { return YES; }
- (BOOL)raised { return !self.flat && self.fill && self.radius >= 12 && self.fill != NSColor.clearColor; }
- (BOOL)lifts { return [self raised] && self.bounds.size.height <= 420 && self.bounds.size.width >= 60; }
- (BOOL)darkMode { return [[self.effectiveAppearance bestMatchFromAppearancesWithNames:@[NSAppearanceNameAqua, NSAppearanceNameDarkAqua]] isEqualToString:NSAppearanceNameDarkAqua]; }

- (void)applyShadow {
    if (![self raised]) return;
    self.wantsLayer = YES;
    self.layer.masksToBounds = NO;
    BOOL dark = [self darkMode];
    self.layer.shadowColor = NSColor.blackColor.CGColor;
    self.layer.shadowOpacity = _hovered ? (dark ? 0.7 : 0.16) : (dark ? 0.5 : 0.08);
    self.layer.shadowRadius = _hovered ? 18 : 10;
    // The layer's y runs up whatever the view does, so a negative offset puts the shadow below the card.
    self.layer.shadowOffset = CGSizeMake(0, _hovered ? -9 : -4);
    CGPathRef path = CGPathCreateWithRoundedRect(self.bounds, MIN(self.radius, self.bounds.size.width / 2), MIN(self.radius, self.bounds.size.height / 2), NULL);
    self.layer.shadowPath = path;
    CGPathRelease(path);
}
- (void)viewDidMoveToWindow { [super viewDidMoveToWindow]; [self applyShadow]; }
- (void)setFrameSize:(NSSize)size { [super setFrameSize:size]; if (self.layer.shadowOpacity > 0) [self applyShadow]; }
- (void)viewDidChangeEffectiveAppearance { [super viewDidChangeEffectiveAppearance]; [self applyShadow]; }

- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (_liftArea) { [self removeTrackingArea:_liftArea]; _liftArea = nil; }
    if (![self lifts]) return;
    _liftArea = [[NSTrackingArea alloc] initWithRect:NSZeroRect
                                             options:NSTrackingMouseEnteredAndExited | NSTrackingMouseMoved | NSTrackingActiveInKeyWindow | NSTrackingInVisibleRect
                                               owner:self userInfo:@{@"lift": @YES}];
    [self addTrackingArea:_liftArea];
}
- (void)setHovered:(BOOL)on {
    if (_hovered == on) return;
    _hovered = on;
    [NSAnimationContext runAnimationGroup:^(NSAnimationContext *ctx) {
        ctx.duration = ReduceMotion() ? 0 : 0.18;
        ctx.allowsImplicitAnimation = YES;
        [self applyShadow];
        CATransform3D lift = CATransform3DMakeTranslation(0, on && !ReduceMotion() ? 3 : 0, 0);
        self.layer.transform = lift;
    }];
    self.needsDisplay = YES;
}
- (void)mouseEntered:(NSEvent *)e { if ([e.trackingArea.userInfo[@"lift"] boolValue]) [self setHovered:YES]; else [super mouseEntered:e]; }
- (void)mouseExited:(NSEvent *)e { if ([e.trackingArea.userInfo[@"lift"] boolValue]) [self setHovered:NO]; else [super mouseExited:e]; }
- (void)mouseMoved:(NSEvent *)e {
    if (_hovered) { _pointer = [self convertPoint:e.locationInWindow fromView:nil]; self.needsDisplay = YES; }
    [super mouseMoved:e];
}

- (void)drawRect:(NSRect)r {
    if (!self.fill && !self.border) return;
    NSBezierPath *p = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, 0.5, 0.5) xRadius:self.radius yRadius:self.radius];
    if (self.fill) { [self.fill setFill]; [p fill]; }
    if ([self raised]) {
        BOOL dark = [self darkMode];
        [NSGraphicsContext saveGraphicsState];
        [p addClip];
        // Light falls from above: a faint glow at the top edge, a touch of shade at the bottom.
        NSGradient *g = [[NSGradient alloc] initWithColors:@[[NSColor colorWithWhite:1 alpha:dark ? 0.045 : 0.5], [NSColor colorWithWhite:1 alpha:0],
                                                             [NSColor colorWithWhite:0 alpha:dark ? 0.12 : 0.018]]];
        [g drawInRect:self.bounds angle:90];
        if (_hovered && !ReduceMotion()) {
            NSGradient *sheen = [[NSGradient alloc] initWithStartingColor:[NSColor colorWithWhite:1 alpha:dark ? 0.06 : 0.55]
                                                              endingColor:[NSColor colorWithWhite:1 alpha:0]];
            [sheen drawFromCenter:_pointer radius:0 toCenter:_pointer radius:MAX(140, self.bounds.size.width * 0.45) options:0];
        }
        [NSGraphicsContext restoreGraphicsState];
        if (dark) {   // a hairline of light on the top edge reads as a bevel in dark mode
            NSBezierPath *top = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, 0.5, 0.5) xRadius:self.radius yRadius:self.radius];
            [[NSColor colorWithWhite:1 alpha:0.07] setStroke];
            top.lineWidth = 1;
            [top stroke];
        }
    }
    if (self.border) { [self.border setStroke]; p.lineWidth = 1; [p stroke]; }
}
@end

// Cards rising into place one after another, the first time a page or tab shows them.
// A layer-backed view whose fill, border and sheen follow light and dark mode. Layer colours are fixed
// values, so they're set again whenever the view's appearance changes rather than once at creation.
@interface TintLayerView : NSView
@property (nonatomic, strong, nullable) NSColor *fill, *stroke, *band;
@property (nonatomic, strong, nullable) CAGradientLayer *sheen;
@end
@implementation TintLayerView
- (BOOL)wantsUpdateLayer { return YES; }
- (void)updateLayer {
    [self.effectiveAppearance performAsCurrentDrawingAppearance:^{
        self.layer.backgroundColor = self.fill.CGColor;
        self.layer.borderColor = self.stroke.CGColor;
        if (self.band) self.sheen.colors = @[(id)[self.band colorWithAlphaComponent:0].CGColor, (id)self.band.CGColor, (id)[self.band colorWithAlphaComponent:0].CGColor];
    }];
}
- (void)layout { [super layout]; self.sheen.frame = self.bounds; }
@end

// A band of light that sweeps across a view, for work happening in the background. Still when Reduce Motion is on.
static TintLayerView *ShimmerOver(NSRect frame, CGFloat radius, NSColor *band) {
    TintLayerView *v = [[TintLayerView alloc] initWithFrame:frame];
    v.wantsLayer = YES;
    v.layer.cornerRadius = radius; v.layer.masksToBounds = YES;
    v.band = band;
    CAGradientLayer *g = [CAGradientLayer layer];
    g.frame = v.bounds;
    g.startPoint = CGPointMake(0, 0.5); g.endPoint = CGPointMake(1, 0.5);
    g.locations = @[@0, @0.5, @1];
    [v.layer addSublayer:g];
    v.sheen = g;
    v.needsDisplay = YES;
    if (ReduceMotion()) { g.opacity = 0; return v; }
    CABasicAnimation *a = [CABasicAnimation animationWithKeyPath:@"locations"];
    a.fromValue = @[@-0.6, @-0.3, @0];
    a.toValue = @[@1, @1.3, @1.6];
    a.duration = 1.7;
    a.repeatCount = HUGE_VALF;
    a.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
    [g addAnimation:a forKey:@"shimmer"];
    return v;
}

// A soft glow that breathes, for a border or a dot.
static void Breathe(CALayer *l, CGFloat from, CGFloat to, CFTimeInterval period) {
    l.opacity = (float)to;
    if (ReduceMotion()) return;
    CABasicAnimation *a = [CABasicAnimation animationWithKeyPath:@"opacity"];
    a.fromValue = @(from); a.toValue = @(to);
    a.duration = period / 2; a.autoreverses = YES; a.repeatCount = HUGE_VALF;
    a.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
    [l addAnimation:a forKey:@"breathe"];
}

static NSView *PulseDot(NSColor *c, CGFloat size) {
    TintLayerView *d = [[TintLayerView alloc] initWithFrame:NSMakeRect(0, 0, size, size)];
    d.wantsLayer = YES;
    d.fill = c;
    d.layer.cornerRadius = size / 2;
    d.needsDisplay = YES;
    Breathe(d.layer, 0.25, 1, 1.4);
    return d;
}

static NSView *GlowRing(NSRect frame, CGFloat radius, NSColor *c) {
    TintLayerView *g = [[TintLayerView alloc] initWithFrame:frame];
    g.wantsLayer = YES;
    g.stroke = c;
    g.layer.cornerRadius = radius;
    g.layer.borderWidth = 1.5;
    g.needsDisplay = YES;
    Breathe(g.layer, 0.15, 0.75, 2.4);
    return g;
}

static void RiseIn(NSArray<NSView *> *views) {
#ifdef BOLO_PREVIEW
    return;   // snapshots are taken before an animation would finish
#endif
    if (ReduceMotion()) return;
    [views enumerateObjectsUsingBlock:^(NSView *v, NSUInteger i, BOOL *stop) {
        NSRect to = v.frame;
        v.alphaValue = 0;
        [v setFrameOrigin:NSMakePoint(to.origin.x, to.origin.y + 12)];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(MIN(i, 8) * 0.045 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [NSAnimationContext runAnimationGroup:^(NSAnimationContext *ctx) {
                ctx.duration = 0.32;
                ctx.timingFunction = [CAMediaTimingFunction functionWithControlPoints:0.2 :0.8 :0.2 :1];
                v.animator.alphaValue = 1;
                [v.animator setFrameOrigin:to.origin];
            }];
        });
    }];
}

#pragma mark - Primary button

// The one main action on a page: a filled accent pill with navy text, readable in light and dark mode.
@interface PrimaryButton : NSButton
@property (nonatomic) BOOL outline;   // secondary: ink outline, no fill
@end
@implementation PrimaryButton
- (void)drawRect:(NSRect)r {
    CGFloat rad = self.bounds.size.height / 2;
    NSBezierPath *p = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, 0.5, 0.5) xRadius:rad yRadius:rad];
    CGFloat a = !self.enabled ? 0.35 : self.isHighlighted ? 0.8 : 1;
    NSColor *ink;
    if (self.outline) {
        if (self.isHighlighted) { [[Ink() colorWithAlphaComponent:0.08] setFill]; [p fill]; }
        p.lineWidth = 1.5;
        [[Ink() colorWithAlphaComponent:0.85 * a] setStroke];
        [p stroke];
        ink = [Ink() colorWithAlphaComponent:self.enabled ? 1 : 0.5];
    } else {
        [SaffronC(a) setFill];
        [p fill];
        ink = [OnAccent() colorWithAlphaComponent:self.enabled ? 1 : 0.5];
    }
    NSDictionary *at = @{NSFontAttributeName: self.font ?: Sans(14, NSFontWeightSemibold), NSForegroundColorAttributeName: ink};
    NSSize ts = [self.title sizeWithAttributes:at];
    CGFloat iw = self.image ? self.image.size.width + 7 : 0, x = (self.bounds.size.width - ts.width - iw) / 2;
    if (self.image) {
        NSImage *im = self.image;
        [im drawInRect:NSMakeRect(x, (self.bounds.size.height - im.size.height) / 2, im.size.width, im.size.height)
              fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:self.enabled ? 1 : 0.5 respectFlipped:YES hints:nil];
    }
    [self.title drawAtPoint:NSMakePoint(x + iw, (self.bounds.size.height - ts.height) / 2) withAttributes:at];
}
- (void)resetCursorRects { if (self.enabled) [self addCursorRect:self.bounds cursor:NSCursor.pointingHandCursor]; }
@end

static PrimaryButton *Primary(NSString *title, id target, SEL action) {
    PrimaryButton *b = [PrimaryButton buttonWithTitle:title target:target action:action];
    b.bordered = NO;
    b.font = Sans(14, NSFontWeightBold);
    return b;
}

static PrimaryButton *Secondary(NSString *title, id target, SEL action) {
    PrimaryButton *b = Primary(title, target, action);
    b.outline = YES;
    b.font = Sans(13.5, NSFontWeightSemibold);
    return b;
}

// Width for a primary button that fits its title (and icon) with comfortable padding.
static CGFloat PrimaryWidth(NSButton *b) {
    CGFloat w = [b.title sizeWithAttributes:@{NSFontAttributeName: b.font ?: Sans(14, NSFontWeightSemibold)}].width + 36;
    return w + (b.image ? b.image.size.width + 7 : 0);
}

#pragma mark - Illustrations and empty states

// Spot art lives in Resources/Art/<name>.png (art/<name>.png when the preview tool runs from the
// project folder). Until a file is there, a drawn stand-in in the same colours holds its place.
static NSImage *ArtImage(NSString *name) {
    static NSMutableDictionary *cache;
    if (!cache) cache = [NSMutableDictionary dictionary];
    if (!name.length) return nil;
    id hit = cache[name];
    if (hit) return hit == NSNull.null ? nil : hit;
    NSString *res = [[NSBundle mainBundle] resourcePath];
    NSImage *im = nil;
    for (NSString *p in @[res ? [res stringByAppendingFormat:@"/Art/%@.png", name] : @"", [NSString stringWithFormat:@"art/%@.png", name]])
        if (p.length && (im = [[NSImage alloc] initWithContentsOfFile:p])) break;
    cache[name] = im ?: NSNull.null;
    return im;
}

@interface IllustrationView : NSView
@property (nonatomic, copy) NSString *art;
@property (nonatomic, copy) NSString *symbol;
@property (nonatomic, strong) NSColor *tint;
@end
@implementation IllustrationView
- (BOOL)isFlipped { return YES; }
- (void)drawRect:(NSRect)r {
    NSRect b = self.bounds;
    NSBezierPath *clip = [NSBezierPath bezierPathWithRoundedRect:b xRadius:18 yRadius:18];
    [(self.tint ?: SaffronC(0.10)) setFill];
    [clip fill];
    NSImage *im = ArtImage(self.art);
    if (im) {
        // Fit the whole picture and fill the rest with its own paper colour, so nothing gets cropped.
        [NSGraphicsContext saveGraphicsState];
        [clip addClip];
        // A corner of the picture stretched over the frame: the same paper, through the same colour handling.
        [im drawInRect:b fromRect:NSMakeRect(2, 2, 6, 6) operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:YES hints:nil];
        NSSize s = im.size;
        CGFloat k = MIN(b.size.width / s.width, b.size.height / s.height);
        [im drawInRect:NSMakeRect(NSMidX(b) - s.width * k / 2, NSMidY(b) - s.height * k / 2, s.width * k, s.height * k)
              fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:YES hints:nil];
        [NSGraphicsContext restoreGraphicsState];
        return;
    }
    NSPoint c = NSMakePoint(NSMidX(b), NSMidY(b));
    CGFloat d0 = round(MIN(b.size.width, b.size.height) * 0.32);
    for (int i = 3; i >= 1; i--) {
        CGFloat rr = d0 / 2 + i * d0 * 0.30;
        [SaffronC(0.06 * (4 - i)) setFill];
        [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(c.x - rr, c.y - rr, rr * 2, rr * 2)] fill];
    }
    [SaffronC(1) setFill];
    [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(c.x - d0 / 2, c.y - d0 / 2, d0, d0)] fill];
    NSImage *sym = Symbol(self.symbol ?: @"sparkles", round(d0 * 0.36), OnAccent());
    if (sym) [sym drawInRect:NSMakeRect(round(c.x - sym.size.width / 2), round(c.y - sym.size.height / 2), sym.size.width, sym.size.height)
                    fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:YES hints:nil];
}
@end

static NSTextField *WrapText(NSString *s, NSFont *font, NSColor *color) {
    NSTextField *t = [NSTextField wrappingLabelWithString:s ?: @""];
    t.font = font; t.textColor = color; t.selectable = NO;
    return t;
}

// A page with nothing in it yet: a picture, a plain line about what will show up here, and the one thing to do now.
@interface EmptyStateView : FlippedView
- (instancetype)initWithArt:(NSString *)art symbol:(NSString *)symbol title:(NSString *)title body:(NSString *)body button:(NSButton *)button;
- (CGFloat)layoutForWidth:(CGFloat)w;
@end
@implementation EmptyStateView {
    IllustrationView *_art;
    NSTextField *_title, *_body;
    NSButton *_button;
}
- (instancetype)initWithArt:(NSString *)art symbol:(NSString *)symbol title:(NSString *)title body:(NSString *)body button:(NSButton *)button {
    if ((self = [super initWithFrame:NSZeroRect])) {
        self.fill = Card(); self.border = CardEdge(); self.radius = 22;
        _art = [IllustrationView new]; _art.art = art; _art.symbol = symbol;
        _title = WrapText(title, Display(26), Ink());
        _body = WrapText(body, Sans(15, NSFontWeightRegular), Muted());
        _button = button;
        for (NSView *v in @[_art, _title, _body]) [self addSubview:v];
        if (button) [self addSubview:button];
    }
    return self;
}
- (CGFloat)layoutForWidth:(CGFloat)w {
    CGFloat in = 24, artW, artH, tx, tw, ty;
    BOOL wide = w >= 620;
    if (wide) { artW = MIN(320, round(w * 0.40)); artH = round(artW * 0.75); tx = in + artW + 32; tw = w - tx - in; }
    else { artW = w - in * 2; artH = round(artW * 0.5); tx = in; tw = artW; }
    CGFloat th = TextHeight(_title.stringValue, _title.font, tw - 4) + 2, bh = TextHeight(_body.stringValue, _body.font, tw - 4) + 2;
    CGFloat btnH = _button ? 36 : 0, textH = th + 8 + bh + (_button ? 20 + btnH : 0);
    _art.frame = NSMakeRect(in, in, artW, artH);
    ty = wide ? in + MAX(0, round((artH - textH) / 2)) : in + artH + 22;
    _title.frame = NSMakeRect(tx, ty, tw, th); ty += th + 8;
    _body.frame = NSMakeRect(tx, ty, tw, bh); ty += bh;
    if (_button) {
        CGFloat bw = [_button isKindOfClass:[PrimaryButton class]] ? PrimaryWidth(_button) : _button.frame.size.width;
        _button.frame = NSMakeRect(tx, ty + 20, bw, btnH); ty += 20 + btnH;
    }
    CGFloat h = wide ? in * 2 + MAX(artH, textH) : ty + in;
    [self setFrameSize:NSMakeSize(w, h)];
    self.needsDisplay = YES;
    return h;
}
@end

#pragma mark - Asking before deleting

// A yes/no question as a sheet on the window, with the destructive choice first and Cancel as the default for Esc.
static void ConfirmDelete(NSView *from, NSString *title, NSString *detail, NSString *verb, void (^yes)(void)) {
    NSAlert *a = [NSAlert new];
    a.messageText = title;
    a.informativeText = detail;
    NSButton *go = [a addButtonWithTitle:verb];
    go.hasDestructiveAction = YES;
    [a addButtonWithTitle:@"Cancel"].keyEquivalent = @"\e";
    if (from.window) [a beginSheetModalForWindow:from.window completionHandler:^(NSModalResponse r) { if (r == NSAlertFirstButtonReturn) yes(); }];
    else if ([a runModal] == NSAlertFirstButtonReturn) yes();
}

static void ShowDeleteError(NSView *from, NSString *error) {
    NSAlert *a = [NSAlert new];
    a.messageText = @"Couldn't delete it";
    a.informativeText = error;
    if (from.window) [a beginSheetModalForWindow:from.window completionHandler:nil]; else [a runModal];
}

#pragma mark - A dictation row

@interface HistoryRow : FlippedView
@property (nonatomic, copy) NSString *text;
@property (nonatomic, copy) void (^onCopy)(NSString *);
@property (nonatomic, strong) NSDate *when;
@property (nonatomic, copy) void (^onDelete)(HistoryRow *row);
- (instancetype)initWithRow:(NSDictionary *)row;
- (CGFloat)heightForWidth:(CGFloat)w;
@end

@implementation HistoryRow {
    NSTextField *_time, *_body, *_words;
    NSButton *_copy, *_trash;
}

static const CGFloat kTimeW = 84, kRightW = 156, kPadX = 22;

- (instancetype)initWithRow:(NSDictionary *)row {
    if ((self = [super initWithFrame:NSZeroRect])) {
        _text = row[@"text"];
        self.when = row[@"time"];
        NSDateFormatter *f = [NSDateFormatter new];
        f.dateFormat = @"h:mma";
        f.AMSymbol = @"am"; f.PMSymbol = @"pm";
        _time = Text([f stringFromDate:row[@"time"]], Sans(13, NSFontWeightRegular), Muted());
        _body = [NSTextField wrappingLabelWithString:_text];
        _body.font = Sans(15, NSFontWeightRegular);
        _body.textColor = Ink();
        _body.selectable = YES;
        NSUInteger w = [row[@"words"] unsignedIntegerValue];
        _words = Text([NSString stringWithFormat:@"%lu %@", (unsigned long)w, w == 1 ? @"word" : @"words"], Sans(12.5, NSFontWeightMedium), Muted());
        _words.alignment = NSTextAlignmentRight;
        _copy = [NSButton buttonWithImage:Symbol(@"doc.on.doc", 13, Muted()) target:self action:@selector(copyPressed)];
        _copy.bordered = NO;
        _copy.toolTip = @"Copy this dictation";
        _trash = [NSButton buttonWithImage:Symbol(@"trash", 13, Muted()) target:self action:@selector(trashPressed)];
        _trash.bordered = NO;
        _trash.toolTip = @"Delete this dictation";
        [_trash setAccessibilityLabel:@"Delete this dictation"];
        for (NSView *v in @[_time, _body, _words, _copy, _trash]) [self addSubview:v];
    }
    return self;
}

- (CGFloat)bodyWidth:(CGFloat)w { return MAX(120, w - kPadX - kTimeW - kRightW - kPadX); }

// Ask the text field itself: it wraps a little narrower than the raw string would.
- (CGFloat)bodyHeight:(CGFloat)bw {
    return ceil([_body.cell cellSizeForBounds:NSMakeRect(0, 0, bw, CGFLOAT_MAX)].height);
}

- (CGFloat)heightForWidth:(CGFloat)w {
    return MAX(56, [self bodyHeight:[self bodyWidth:w]] + 32);
}

- (void)setFrameSize:(NSSize)s {
    [super setFrameSize:s];
    CGFloat bw = [self bodyWidth:s.width];
    CGFloat bh = [self bodyHeight:bw];
    _time.frame = NSMakeRect(kPadX, 18, kTimeW - 10, 18);
    _body.frame = NSMakeRect(kPadX + kTimeW, 16, bw, bh + 2);
    _body.preferredMaxLayoutWidth = bw;
    _words.frame = NSMakeRect(s.width - kPadX - kRightW, 18, kRightW - 62, 18);
    _trash.frame = NSMakeRect(s.width - kPadX - 24, 14, 24, 24);
    _copy.frame = NSMakeRect(s.width - kPadX - 52, 14, 24, 24);
}

- (void)trashPressed {
    NSString *preview = self.text.length > 90 ? [[self.text substringToIndex:90] stringByAppendingString:@"..."] : self.text;
    __weak typeof(self) weakSelf = self;
    ConfirmDelete(self, @"Delete this dictation?", [NSString stringWithFormat:@"\u201c%@\u201d\n\nIt comes off your history for good. Text you already pasted stays where it is.", preview],
                  @"Delete", ^{ HistoryRow *me = weakSelf; if (me.onDelete) me.onDelete(me); });
}

- (void)copyPressed {
    if (self.onCopy) self.onCopy(self.text);
    _copy.image = Symbol(@"checkmark", 13, SaffronC(1));
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        self->_copy.image = Symbol(@"doc.on.doc", 13, Muted());
    });
}

@end

#pragma mark - Home: stats and history

@interface HomeView : FlippedView <NSSearchFieldDelegate>
- (instancetype)initWithActions:(id<BoloHubActions>)actions;
- (void)reload;
@end

@implementation HomeView {
    __weak id<BoloHubActions> _actions;
    NSTextField *_title;
    FlippedView *_stats;
    NSTextField *_statWords, *_statWpm, *_statStreak, *_statWordsL, *_statWpmL, *_statStreakL, *_holdTitle, *_holdSub;
    FlippedView *_micTile;
    NSSearchField *_search;
    NSScrollView *_scroll;
    FlippedView *_list;
    NSArray<NSDictionary *> *_rows;
}

- (instancetype)initWithActions:(id<BoloHubActions>)actions {
    if ((self = [super initWithFrame:NSZeroRect])) {
        _actions = actions;
        _title = Text(@"Dictation", Display(34), Ink());
        [self addSubview:_title];

        // A dark card: how to dictate, and your numbers.
        _stats = [FlippedView new];
        _stats.fill = Dyn(RGB(0.059, 0.106, 0.176), Card()); _stats.border = CardEdge(); _stats.radius = 22;
        NSColor *dInk = Dyn(NSColor.whiteColor, Ink()), *dMuted = Dyn(RGB(0.667, 0.706, 0.765), Muted());
        _micTile = [FlippedView new]; _micTile.fill = SaffronC(1); _micTile.radius = 16;
        NSImageView *mic = [NSImageView imageViewWithImage:Symbol(@"mic.fill", 22, OnAccent()) ?: [NSImage new]];
        mic.frame = NSMakeRect(13, 13, 26, 26);
        [_micTile addSubview:mic];
        [_stats addSubview:_micTile];
        _holdTitle = Text(@"", Display(22), dInk);
        _holdSub = Text(@"Talk, let go, and the words land where your cursor is. Add Space for hands-free.", Sans(13, NSFontWeightRegular), dMuted);
        _holdSub.lineBreakMode = NSLineBreakByWordWrapping; _holdSub.maximumNumberOfLines = 2;
        _statWords = Text(@"", Display(28), dInk); _statWordsL = Text(@"all time", Sans(12, NSFontWeightRegular), dMuted);
        _statWpm = Text(@"", Display(28), dInk); _statWpmL = Text(@"words a minute", Sans(12, NSFontWeightRegular), dMuted);
        _statStreak = Text(@"", Display(28), dInk); _statStreakL = Text(@"words today", Sans(12, NSFontWeightRegular), dMuted);
        for (NSView *v in @[_holdTitle, _holdSub, _statWords, _statWordsL, _statWpm, _statWpmL, _statStreak, _statStreakL]) [_stats addSubview:v];
        [self addSubview:_stats];

        _search = [NSSearchField new];
        _search.placeholderString = @"Search your dictations";
        _search.delegate = self;
        _search.font = Sans(13.5, NSFontWeightRegular);
        [self addSubview:_search];

        _scroll = [NSScrollView new];
        _scroll.drawsBackground = NO;
        _scroll.hasVerticalScroller = YES;
        _scroll.autohidesScrollers = YES;
        _list = [FlippedView new];
        _scroll.documentView = _list;
        [self addSubview:_scroll];
    }
    return self;
}

- (void)controlTextDidChange:(NSNotification *)n { [self rebuildList]; }

- (void)reload {
    _rows = [_actions hubHistoryRows];
    NSDictionary *s = BoloHistoryStats(_rows, [NSDate date]);
    _statWords.stringValue = Compact([s[@"totalWords"] unsignedIntegerValue]);
    _statWpm.stringValue = [s[@"wpm"] unsignedIntegerValue] ? [s[@"wpm"] stringValue] : @"–";
    // Words today, not a streak: the Voice gym owns the one streak in Bolo.
    NSUInteger today = 0;
    for (NSDictionary *r in _rows) if ([[NSCalendar currentCalendar] isDateInToday:r[@"time"]]) today += [r[@"words"] unsignedIntegerValue];
    _statStreak.stringValue = Compact(today);
    _holdTitle.stringValue = [@"Hold " stringByAppendingString:[_actions hubHotkeyName]];
    [self rebuildList];
    [self setFrameSize:self.frame.size];
}

static NSString *DayTitle(NSDate *day) {
    NSCalendar *cal = [NSCalendar currentCalendar];
    if ([cal isDateInToday:day]) return @"Today";
    if ([cal isDateInYesterday:day]) return @"Yesterday";
    NSDateFormatter *f = [NSDateFormatter new];
    f.dateFormat = @"EEEE d MMM";
    return [f stringFromDate:day];
}

- (void)rebuildList {
    for (NSView *v in [_list.subviews copy]) [v removeFromSuperview];
    NSString *q = [_search.stringValue stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    NSCalendar *cal = [NSCalendar currentCalendar];
    NSMutableArray<NSDictionary *> *groups = [NSMutableArray array];   // {day, rows}
    for (NSDictionary *r in _rows) {
        if (q.length && [r[@"text"] rangeOfString:q options:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch].location == NSNotFound) continue;
        NSDate *day = [cal startOfDayForDate:r[@"time"]];
        if (![groups.lastObject[@"day"] isEqualToDate:day]) [groups addObject:@{@"day": day, @"rows": [NSMutableArray array]}];
        [groups.lastObject[@"rows"] addObject:r];
    }
    __weak id<BoloHubActions> actions = _actions;
    for (NSDictionary *g in groups) {
        NSUInteger words = 0;
        for (NSDictionary *r in g[@"rows"]) words += [r[@"words"] unsignedIntegerValue];
        NSTextField *h = Text([NSString stringWithFormat:@"%@   ·   %@ words", DayTitle(g[@"day"]), Compact(words)], Sans(12, NSFontWeightSemibold), Muted());
        h.attributedStringValue = [[NSAttributedString alloc] initWithString:h.stringValue
                                                                  attributes:@{NSFontAttributeName: h.font, NSForegroundColorAttributeName: Muted()}];
        [_list addSubview:h];
        FlippedView *box = [FlippedView new];
        box.fill = Card(); box.border = CardEdge(); box.radius = 22;
        for (NSDictionary *r in g[@"rows"]) {
            HistoryRow *row = [[HistoryRow alloc] initWithRow:r];
            row.onCopy = ^(NSString *t) { [actions hubCopyText:t]; };
            __weak typeof(self) weakHome = self;
            row.onDelete = ^(HistoryRow *hr) {
                NSString *err = [actions hubDeleteDictationAt:hr.when text:hr.text];
                if (err) ShowDeleteError(hr, err); else [weakHome reload];
            };
            [box addSubview:row];
        }
        [_list addSubview:box];
    }
    if (!groups.count) {
        if (q.length) [_list addSubview:Text(@"Nothing matches that search.", Sans(15, NSFontWeightRegular), Muted())];
        else [_list addSubview:[[EmptyStateView alloc] initWithArt:@"empty-dictation" symbol:@"mic.fill" title:@"Nothing dictated yet"
            body:[NSString stringWithFormat:@"Hold %@, talk, and let go. The words land wherever your cursor is, and each dictation shows up here so you can find it or copy it again.", [_actions hubHotkeyName]]
            button:nil]];
    }
    [self layoutList];
}

- (void)layoutList {
    CGFloat w = _scroll.contentSize.width - 4;
    CGFloat y = 4;
    for (NSView *v in _list.subviews) {
        if ([v isKindOfClass:[EmptyStateView class]]) {
            CGFloat h = [(EmptyStateView *)v layoutForWidth:w - 8];
            [v setFrameOrigin:NSMakePoint(4, y)];
            y += h + 16;
            continue;
        }
        if ([v isKindOfClass:[NSTextField class]]) {
            y += (y > 4 ? 22 : 0);
            v.frame = NSMakeRect(4, y, w - 8, 18);
            y += 28;
        } else {
            CGFloat inner = 0;
            for (HistoryRow *row in v.subviews) {
                CGFloat h = [row heightForWidth:w];
                row.frame = NSMakeRect(0, inner, w, h);
                inner += h;
            }
            v.frame = NSMakeRect(0, y, w, inner);
            v.needsDisplay = YES;
            y += inner;
        }
    }
    [_list setFrameSize:NSMakeSize(w, MAX(y + 30, _scroll.contentSize.height))];
    _list.needsDisplay = YES;
}

- (void)setFrameSize:(NSSize)s {
    [super setFrameSize:s];
    CGFloat contentW = MIN(s.width - 88, 980), pad = round((s.width - contentW) / 2), top = 24;
    _title.frame = NSMakeRect(pad, top, contentW, 44);
    // Stats sit in one strip under the heading, so the dictations get the full width.
    CGFloat y = top + 66;
    BOOL wide = contentW >= 760;
    CGFloat leftW = wide ? round(contentW * 0.5) : contentW, cardH = wide ? 112 : 196;
    _stats.frame = NSMakeRect(pad, y, contentW, cardH);
    _micTile.frame = NSMakeRect(24, 24, 52, 52);
    _holdTitle.frame = NSMakeRect(92, 22, leftW - 110, 30);
    _holdSub.frame = NSMakeRect(92, 54, leftW - 110, 36);
    CGFloat sx = wide ? leftW : 24, sy = wide ? 28 : 112, colW = ((wide ? contentW - leftW - 24 : contentW - 48)) / 3;
    NSArray *pairs = @[@[_statWords, _statWordsL], @[_statWpm, _statWpmL], @[_statStreak, _statStreakL]];
    for (NSUInteger i = 0; i < pairs.count; i++) {
        NSTextField *num = pairs[i][0], *label = pairs[i][1];
        num.frame = NSMakeRect(sx + i * colW, sy, colW - 8, 36);
        label.frame = NSMakeRect(sx + i * colW, sy + 38, colW - 8, 16);
    }
    y += cardH + 24;
    _search.frame = NSMakeRect(pad, y, MIN(contentW, 380), 28);
    y += 44;
    _scroll.frame = NSMakeRect(pad - 4, y, contentW + 8, MAX(100, s.height - y - 20));
    [self layoutList];
}

@end

#pragma mark - Transforms page

@interface TransformsView : FlippedView
- (instancetype)initWithActions:(id<BoloHubActions>)actions;
- (void)reload;
@end

@interface KeyCap : FlippedView
@property (nonatomic, copy) NSString *label;
@end
@implementation KeyCap
- (void)drawRect:(NSRect)r {
    self.fill = Soft(); self.border = Rule(); self.radius = 7;
    [super drawRect:r];
    NSDictionary *a = @{NSFontAttributeName: Sans(14, NSFontWeightMedium), NSForegroundColorAttributeName: Ink()};
    NSSize s = [self.label sizeWithAttributes:a];
    [self.label drawAtPoint:NSMakePoint((self.bounds.size.width - s.width) / 2, (self.bounds.size.height - s.height) / 2) withAttributes:a];
}
@end

@implementation TransformsView {
    __weak id<BoloHubActions> _actions;
    NSTextField *_title, *_hint;
    NSMutableArray<FlippedView *> *_cards;
}

- (instancetype)initWithActions:(id<BoloHubActions>)actions {
    if ((self = [super initWithFrame:NSZeroRect])) {
        _actions = actions;
        _title = Text(@"My transforms", Display(34), Ink());
        _hint = [NSTextField wrappingLabelWithString:@""];
        _hint.font = Sans(14, NSFontWeightRegular);
        _hint.textColor = Muted();
        for (NSView *v in @[_title, _hint]) [self addSubview:v];
        _cards = [NSMutableArray array];
    }
    return self;
}

- (NSPopUpButton *)modelPicker:(NSString *)current {
    NSPopUpButton *p = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    p.font = Sans(12.5, NSFontWeightRegular);
    for (NSArray *m in BoloClaudeModels()) {
        [p addItemWithTitle:m[1]];
        p.lastItem.representedObject = m[0];
        if ([m[0] isEqualToString:current]) [p selectItem:p.lastItem];
    }
    return p;
}

- (void)modelPicked:(NSPopUpButton *)p {
    [_actions hubSetModel:p.selectedItem.representedObject forTransformAtIndex:(NSUInteger)p.tag];
}

- (void)reload {
    for (NSView *c in _cards) [c removeFromSuperview];
    [_cards removeAllObjects];
    NSString *keyLabel = [_actions hubTransformKeyLabel];
    _hint.stringValue = keyLabel
        ? [NSString stringWithFormat:@"Select text in any app, then hold %@ and press the number. The result replaces your selection, and Cmd+Z undoes it. You can also run these from the floating bar. To change or add transforms, open Settings, which starts Claude Code.", [_actions hubHotkeyName]]
        : @"Select text in any app, then run a transform from the floating bar. The result replaces your selection, and Cmd+Z undoes it. To change or add transforms, open Settings, which starts Claude Code.";
    for (NSDictionary *t in [_actions hubTransforms]) {
        // Tinted tiles, one colour per transform, with its key on the right.
        NSUInteger idx = _cards.count;
        NSArray *tints = @[@[CoolTint(), Indigo(), @"wand.and.stars"], @[WarnTint(), SaffronC(1), @"chevron.left.forwardslash.chevron.right"], @[GoodTint(), GoodFill(), @"sparkles"]];
        NSArray *tone = tints[idx % tints.count];
        FlippedView *card = [FlippedView new];
        card.fill = tone[0]; card.border = CardEdge(); card.radius = 22;
        FlippedView *ic = [FlippedView new]; ic.fill = tone[1]; ic.radius = 12;
        ic.frame = NSMakeRect(28, 26, 38, 38);
        NSImageView *iv = [NSImageView imageViewWithImage:Symbol(tone[2], 16, idx % tints.count == 1 ? OnAccent() : NSColor.whiteColor) ?: [NSImage new]];
        iv.frame = NSMakeRect(9, 9, 20, 20);
        [ic addSubview:iv];
        [card addSubview:ic];
        NSArray *caps = keyLabel ? @[keyLabel, t[@"key"] ?: @"?"] : @[@"Floating bar"];
        CGFloat capsW = 0;
        for (NSString *c in caps) capsW += [c sizeWithAttributes:@{NSFontAttributeName: Sans(14, NSFontWeightMedium)}].width + 22 + 6;
        CGFloat x = 336 - 24 - capsW + 6;
        for (NSString *c in caps) {
            KeyCap *k = [KeyCap new];
            k.label = c;
            CGFloat w = [c sizeWithAttributes:@{NSFontAttributeName: Sans(14, NSFontWeightMedium)}].width + 22;
            k.frame = NSMakeRect(x, 30, w, 30);
            x += w + 6;
            [card addSubview:k];
        }
        NSTextField *name = Text(t[@"name"], Display(19), Ink());
        name.frame = NSMakeRect(28, 76, 280, 26);
        NSTextField *desc = Text(t[@"description"] ?: @"", Sans(15, NSFontWeightRegular), Muted());
        desc.frame = NSMakeRect(28, 106, 280, 22);
        [card addSubview:name]; [card addSubview:desc];
        NSTextField *ml = Text(@"Claude model", Sans(12.5, NSFontWeightMedium), Muted());
        ml.frame = NSMakeRect(28, 152, 90, 18);
        NSPopUpButton *pick = [self modelPicker:t[@"model"] ?: @"haiku"];
        pick.tag = (NSInteger)_cards.count;
        pick.target = self;
        pick.action = @selector(modelPicked:);
        pick.frame = NSMakeRect(118, 146, 190, 28);
        [card addSubview:ml]; [card addSubview:pick];
        [self addSubview:card];
        [_cards addObject:card];
    }
    [self setFrameSize:self.frame.size];
}

- (void)setFrameSize:(NSSize)s {
    [super setFrameSize:s];
    CGFloat pad = round((s.width - MIN(s.width - 88, kPageMax)) / 2), top = 24;
    _title.frame = NSMakeRect(pad, top, s.width - pad * 2, 44);
    CGFloat hintW = MIN(680, s.width - pad * 2);
    CGFloat hintH = TextHeight(_hint.stringValue, _hint.font, hintW);
    _hint.frame = NSMakeRect(pad, top + 56, hintW, hintH + 4);
    CGFloat y = top + 56 + hintH + 28, x = pad, cardW = 336, cardH = 196, gap = 20;
    for (FlippedView *c in _cards) {
        if (x + cardW > s.width - pad + 1 && x > pad) { x = pad; y += cardH + gap; }
        c.frame = NSMakeRect(x, y, cardW, cardH);
        x += cardW + gap;
    }
    if (_cards.count) y += cardH + 28;
}

@end

#pragma mark - Notetaker page

@interface MeetingItem : FlippedView
@property (nonatomic) NSInteger index;
@property (nonatomic, copy) void (^onClick)(NSInteger);
@end
@implementation MeetingItem {
    NSTrackingArea *_area;
    BOOL _over;
}
- (void)mouseDown:(NSEvent *)e { if (self.onClick) self.onClick(self.index); }
- (void)resetCursorRects { [self addCursorRect:self.bounds cursor:NSCursor.pointingHandCursor]; }
- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (_area) [self removeTrackingArea:_area];
    _area = [[NSTrackingArea alloc] initWithRect:NSZeroRect options:NSTrackingMouseEnteredAndExited | NSTrackingActiveInKeyWindow | NSTrackingInVisibleRect
                                           owner:self userInfo:@{@"item": @YES}];
    [self addTrackingArea:_area];
}
- (void)mouseEntered:(NSEvent *)e { if (e.trackingArea == _area) { _over = YES; self.needsDisplay = YES; } else [super mouseEntered:e]; }
- (void)mouseExited:(NSEvent *)e { if (e.trackingArea == _area) { _over = NO; self.needsDisplay = YES; } else [super mouseExited:e]; }
- (void)drawRect:(NSRect)r {
    // Unselected rows have no fill, so the hover tint is what tells you they can be picked.
    if (_over && !self.fill) {
        [[Ink() colorWithAlphaComponent:0.05] setFill];
        [[NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:self.radius yRadius:self.radius] fill];
    }
    [super drawRect:r];
}
@end

// A borderless button that runs a block, so rows can carry their own actions.
@interface BlockButton : NSButton
@property (nonatomic, copy) void (^handler)(BlockButton *b);
@property (nonatomic) CGFloat hoverRadius;   // corner of the hover wash on an overlay; 12 if unset
+ (instancetype)withTitle:(NSString *)title image:(NSImage *)image handler:(void (^)(BlockButton *b))handler;
@end
@implementation BlockButton {
    NSTrackingArea *_area;
    BOOL _over;
}
- (BOOL)overlay { return !self.title.length && !self.image; }
- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (_area) [self removeTrackingArea:_area];
    _area = [[NSTrackingArea alloc] initWithRect:NSZeroRect options:NSTrackingMouseEnteredAndExited | NSTrackingActiveInKeyWindow | NSTrackingInVisibleRect
                                           owner:self userInfo:nil];
    [self addTrackingArea:_area];
}
- (void)mouseEntered:(NSEvent *)e { _over = YES; self.needsDisplay = YES; }
- (void)mouseExited:(NSEvent *)e { _over = NO; self.needsDisplay = YES; }
- (void)setEnabled:(BOOL)on { [super setEnabled:on]; [self.window invalidateCursorRectsForView:self]; }
- (void)drawRect:(NSRect)r {
    if ([self overlay]) {
        // An overlay covers a whole row or card; a light wash under the pointer shows the whole thing is one target.
        if (_over && self.enabled) {
            [[Ink() colorWithAlphaComponent:self.isHighlighted ? 0.09 : 0.05] setFill];
            CGFloat rad = self.hoverRadius > 0 ? self.hoverRadius : 12;
            [[NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:rad yRadius:rad] fill];
        }
        return;
    }
    if (_over && self.enabled) {
        [[Ink() colorWithAlphaComponent:0.06] setFill];
        [[NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:6 yRadius:6] fill];
    }
    [super drawRect:r];
}
+ (instancetype)withTitle:(NSString *)title image:(NSImage *)image handler:(void (^)(BlockButton *))handler {
    BlockButton *b = [BlockButton new];
    b.bordered = NO;
    b.title = title ?: @"";
    if (image) { b.image = image; b.imagePosition = title.length ? NSImageLeft : NSImageOnly; }
    b.handler = handler;
    b.target = b;
    b.action = @selector(fire);
    return b;
}
- (void)fire { if (self.handler) self.handler(self); }
@end

// The summary and coaching menus list what the chosen AI engine can use: Claude's models for Claude Code,
// Codex's default plus any model in Codex's settings, or the models Ollama has installed.
static void FillEngineModels(NSPopUpButton *p, NSDictionary *st, NSString *claudeCurrent) {
    [p removeAllItems];
    NSString *engine = [st[@"aiEngine"] length] ? st[@"aiEngine"] : @"claude", *current;
    NSMutableArray<NSArray *> *items = [NSMutableArray array];
    if ([engine isEqualToString:@"codex"]) {
        [items addObject:@[@"", @"Codex default"]];
        NSMutableOrderedSet *names = [NSMutableOrderedSet orderedSetWithArray:st[@"codexModels"] ?: @[]];
        if ([st[@"codexModel"] length]) [names addObject:st[@"codexModel"]];
        for (NSString *n in names) [items addObject:@[n, n]];
        current = st[@"codexModel"] ?: @"";
    } else if ([engine isEqualToString:@"ollama"]) {
        [items addObject:@[@"", @"First installed model"]];
        for (NSString *n in st[@"ollamaModels"] ?: @[]) [items addObject:@[n, n]];
        current = st[@"ollamaModel"] ?: @"";
    } else {
        [items addObjectsFromArray:BoloClaudeModels()];
        current = claudeCurrent ?: @"";
    }
    for (NSArray *m in items) { [p addItemWithTitle:m[1]]; p.lastItem.representedObject = m[0]; }
    for (NSMenuItem *i in p.itemArray) if ([i.representedObject isEqualToString:current]) [p selectItem:i];
}

static NSString *MeetingLength(double seconds) {
    NSInteger m = (NSInteger)llround(seconds / 60);
    if (m < 1) return @"under a minute";
    if (m < 60) return [NSString stringWithFormat:@"%ld min", (long)m];
    return [NSString stringWithFormat:@"%ld h %02ld min", (long)(m / 60), (long)(m % 60)];
}

static NSTextField *Wrap(NSString *s, NSFont *font, NSColor *color) {
    NSTextField *t = [NSTextField wrappingLabelWithString:s ?: @""];
    t.font = font;
    t.textColor = color;
    t.selectable = YES;
    return t;
}

static CGFloat LabelHeight(NSTextField *f, CGFloat w) {
    return ceil([f.cell cellSizeForBounds:NSMakeRect(0, 0, w, CGFLOAT_MAX)].height);
}

static NSAttributedString *Caps(NSString *s) {
    return [[NSAttributedString alloc] initWithString:s attributes:@{NSFontAttributeName: Sans(11.5, NSFontWeightSemibold),
                                                                     NSForegroundColorAttributeName: Muted()}];
}

// Meeting folders are named "yyyy-MM-dd HHmm App"; newest first.
static NSArray<NSDictionary *> *ScanMeetingFolder(NSString *folder) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSDateFormatter *f = [NSDateFormatter new]; f.dateFormat = @"yyyy-MM-dd HHmm";
    NSMutableArray *out = [NSMutableArray array];
    NSArray *names = [[fm contentsOfDirectoryAtPath:folder error:nil] sortedArrayUsingSelector:@selector(compare:)];
    for (NSString *name in names.reverseObjectEnumerator) {
        NSString *dir = [folder stringByAppendingPathComponent:name];
        BOOL isDir = NO;
        if (![fm fileExistsAtPath:dir isDirectory:&isDir] || !isDir || name.length < 15) continue;
        NSDate *when = [f dateFromString:[name substringToIndex:15]];
        if (!when) continue;
        NSString *app = [[name substringFromIndex:15] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        unsigned long long bytes = [[fm attributesOfItemAtPath:[dir stringByAppendingPathComponent:@"me.wav"] error:nil] fileSize];
        NSString *title = [app isEqualToString:@"Notes"] || !app.length ? @"Meeting notes" : [app stringByAppendingString:@" call"];
        // Prefer the title Claude gave the meeting, if there is one.
        NSData *js = [NSData dataWithContentsOfFile:[dir stringByAppendingPathComponent:@"summary.json"]];
        NSDictionary *sum = js ? [NSJSONSerialization JSONObjectWithData:js options:0 error:nil] : nil;
        NSString *aiTitle = [sum isKindOfClass:[NSDictionary class]] ? sum[@"title"] : nil;
        if ([aiTitle isKindOfClass:[NSString class]] && aiTitle.length) title = aiTitle;
        NSDictionary *info = BoloMeetingInfo(dir);   // a title you typed wins over Claude's
        if ([info[@"title"] isKindOfClass:[NSString class]] && [info[@"title"] length]) title = info[@"title"];
        NSString *folderName = [info[@"folder"] isKindOfClass:[NSString class]] ? info[@"folder"] : @"";
        NSString *suggested = [info[@"suggestedFolder"] isKindOfClass:[NSString class]] && !folderName.length ? info[@"suggestedFolder"] : @"";
        [out addObject:@{@"dir": dir, @"date": when, @"app": app.length ? app : @"Notes", @"title": title, @"folder": folderName,
                         @"suggestedFolder": suggested,
                         @"seconds": @(bytes > 44 ? (bytes - 44) / 32000.0 : 0)}];
    }
    return out;
}

@interface NotetakerView : FlippedView <NSTextFieldDelegate>
- (instancetype)initWithActions:(id<BoloHubActions>)actions;
- (void)reload;
@property (nonatomic, copy) void (^onOpenCoaching)(NSString *dir);   // the coaching for this meeting
@end

// A small rounded tag: a meeting's role, or whether it was coached.
static FlippedView *TagPill(NSString *text, NSColor *fill, NSColor *ink) {
    NSFont *f = Sans(11.5, NSFontWeightSemibold);
    CGFloat w = ceil([text sizeWithAttributes:@{NSFontAttributeName: f}].width) + 18;
    FlippedView *p = [FlippedView new];
    p.fill = fill; p.radius = 10;
    p.frame = NSMakeRect(0, 0, w, 20);
    NSTextField *t = Text(text, f, ink);
    t.frame = NSMakeRect(9, 2, w - 14, 16);
    [p addSubview:t];
    return p;
}

// Role tags: leading in the accent, contributing in blue, the rest quiet.
static FlippedView *RoleTag(NSString *type) {
    if (!BoloMeetingTypeIsCoached(type)) return TagPill(@"Personal, notes only", Track(), Muted());
    NSString *label = [type isEqualToString:@"leading"] ? @"You led" : BoloMeetingTypeLabel(type);
    if ([type isEqualToString:@"leading"]) return TagPill(label, WarnTint(), WarnInk());
    if ([type isEqualToString:@"contributing"]) return TagPill(label, CoolTint(), Indigo());
    return TagPill(label, Track(), Muted());
}

@implementation NotetakerView {
    __weak id<BoloHubActions> _actions;
    NSTextField *_title, *_banner, *_detailTitle, *_detailMeta, *_empty, *_modelLabel, *_askField;
    EmptyStateView *_emptyState;
    FlippedView *_bannerBox, *_detailBox, *_askBox, *_answerBox;
    NSButton *_start, *_ask, *_askBtn, *_phone;
    BlockButton *_copy, *_finder, *_regen, *_expandAll, *_trash, *_share, *_more, *_search, *_fold, *_prev, *_next, *_popout, *_folderChip;
    BOOL _writingRecap;
    NSTextView *_notesView;
    NSTextField *_notesHint;
    NSUInteger _notesGen;
    NSPopUpButton *_folderFilter;
    BlockButton *_organise;
    BOOL _organising;
    NSArray<NSDictionary *> *_allMeetings;
    NSPopUpButton *_model, *_scope;
    NSScrollView *_listScroll, *_contentScroll;
    FlippedView *_listDoc;
    NSTextView *_textView;
    NSSegmentedControl *_tabs;
    NSArray<NSDictionary *> *_meetings;
    NSInteger _selected;
    NSMutableDictionary *_summary;      // structured summary of the selected meeting, or nil
    NSString *_summaryPlain, *_transcript;
    NSMutableSet<NSString *> *_collapsedSections, *_openBullets;
    NSMutableSet<NSString *> *_showDone;      // action groups with their done items open
    NSDictionary<NSString *, NSString *> *_names;   // speaker names for the meeting on screen
    NSString *_riseKey;
    NSPopover *_namePopover;
    AVAudioPlayer *_voicePlayer;
    NSInteger _voicePlayGen;
    BlockButton *_hearButton;
    NSMapTable<NSString *, NSString *> *_linkLabels;   // name shown in the transcript -> its voice label
    NSString *_brewState, *_brewSeen;   // recording / brewing / unprocessed, for a meeting with no notes yet
    NSTimer *_brewTimer;
    BOOL _regenerating;
    BOOL _outOfStep;   // the notes name voices the transcript no longer has
    NSMutableSet<NSString *> *_autoRewrote;   // meetings already rewritten for that this session, so a failure never loops
    NSString *_regenError;
    // asking
    BOOL _asking;
    NSString *_question, *_askError;
    NSDictionary *_answer;
}

- (instancetype)initWithActions:(id<BoloHubActions>)actions {
    if ((self = [super initWithFrame:NSZeroRect])) {
        _actions = actions;
        _collapsedSections = [NSMutableSet set];
        _openBullets = [NSMutableSet set];
        _title = Text(@"Notetaker", Display(34), Ink());
        _start = Primary(@"Start notes now", self, @selector(startPressed));
        _phone = Secondary(@"Phone on speaker", self, @selector(phonePressed));
        _phone.image = Symbol(@"iphone.gen3", 12, Ink());
        _phone.toolTip = @"For a call on your phone: put it on speaker next to the Mac. Bolo records the room and works out which voice is you.";
        _ask = [NSButton checkboxWithTitle:@"Ask when a meeting starts" target:self action:@selector(askToggled)];
        _modelLabel = Text(@"Summaries by", Sans(13, NSFontWeightRegular), Muted());
        _model = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
        _model.font = Sans(12.5, NSFontWeightRegular);
        _model.target = self; _model.action = @selector(modelPicked);

        _bannerBox = [FlippedView new];
        _bannerBox.fill = SaffronC(0.14); _bannerBox.border = SaffronC(0.45); _bannerBox.radius = 12;
        _banner = Text(@"", Sans(14, NSFontWeightMedium), Ink());
        [_bannerBox addSubview:_banner];

        // Ask across meetings
        _askBox = [FlippedView new];
        _askBox.fill = Card(); _askBox.border = CardEdge(); _askBox.radius = 22;
        _askField = [NSTextField new];
        _askField.placeholderString = @"Ask across your meetings, e.g. what did we decide on pricing?";
        _askField.font = Sans(14.5, NSFontWeightRegular);
        _askField.bezeled = NO; _askField.drawsBackground = NO; _askField.focusRingType = NSFocusRingTypeNone;
        _askField.target = self; _askField.action = @selector(askPressed);
        _scope = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
        _scope.font = Sans(12.5, NSFontWeightRegular);
        [_scope addItemsWithTitles:@[@"All meetings", @"This meeting"]];
        _askBtn = [NSButton buttonWithTitle:@"Ask" target:self action:@selector(askPressed)];
        _askBtn.bezelStyle = NSBezelStyleRounded;
        NSImageView *spark = [NSImageView imageViewWithImage:Symbol(@"sparkles", 15, SaffronC(1))];
        spark.tag = 77;
        for (NSView *v in @[spark, _askField, _scope, _askBtn]) [_askBox addSubview:v];
        _answerBox = [FlippedView new];
        _answerBox.fill = Card(); _answerBox.border = SaffronC(0.45); _answerBox.radius = 16;

        _listScroll = [NSScrollView new];
        _listScroll.drawsBackground = NO; _listScroll.hasVerticalScroller = YES; _listScroll.autohidesScrollers = YES;
        _listDoc = [FlippedView new];
        _listScroll.documentView = _listDoc;

        _detailBox = [FlippedView new];
        _detailBox.fill = Card(); _detailBox.border = CardEdge(); _detailBox.radius = 22;
        _detailTitle = Text(@"", Display(24), Ink());
        _detailTitle.editable = YES; _detailTitle.selectable = YES;
        _detailTitle.bezeled = NO; _detailTitle.drawsBackground = NO; _detailTitle.focusRingType = NSFocusRingTypeNone;
        _detailTitle.delegate = self;
        _detailTitle.cell.usesSingleLineMode = YES;
        _detailMeta = Text(@"", Sans(13, NSFontWeightRegular), Muted());
        _tabs = [NSSegmentedControl segmentedControlWithLabels:@[@"Summary", @"Action items", @"Transcript", @"My notes"]
                                                  trackingMode:NSSegmentSwitchTrackingSelectOne target:self action:@selector(tabChanged)];
        _tabs.selectedSegment = 0;
        __weak typeof(self) weakSelf = self;
        _expandAll = [BlockButton withTitle:@"" image:nil handler:^(BlockButton *b) { [weakSelf toggleExpandAll]; }];
        _copy = [BlockButton withTitle:@"" image:Symbol(@"doc.on.doc", 12, Ink()) handler:^(BlockButton *b) { [weakSelf copyPressed]; }];
        _regen = [BlockButton withTitle:@" Regenerate" image:Symbol(@"arrow.clockwise", 12, Ink()) handler:^(BlockButton *b) { [weakSelf regeneratePressed]; }];
        _finder = [BlockButton withTitle:@"" image:Symbol(@"folder", 12, Ink()) handler:^(BlockButton *b) { [weakSelf finderPressed]; }];
        _trash = [BlockButton withTitle:@"" image:Symbol(@"trash", 12, Ink()) handler:^(BlockButton *b) { [weakSelf trashPressed]; }];
        _trash.toolTip = @"Move this meeting to the Bin";
        [_trash setAccessibilityLabel:@"Move this meeting to the Bin"];
        _share = [BlockButton withTitle:@" Share" image:Symbol(@"square.and.arrow.up", 12, Ink()) handler:^(BlockButton *b) { [weakSelf sharePressed:b]; }];
        _more = [BlockButton withTitle:@"" image:Symbol(@"ellipsis", 13, Ink()) handler:^(BlockButton *b) { [weakSelf morePressed:b]; }];
        _search = [BlockButton withTitle:@"" image:Symbol(@"magnifyingglass", 12, Ink()) handler:^(BlockButton *b) { [weakSelf searchPressed]; }];
        _fold = [BlockButton withTitle:@" Fold into summary" image:Symbol(@"sparkles", 12, Ink()) handler:^(BlockButton *b) { [weakSelf regeneratePressed]; }];
        _prev = [BlockButton withTitle:@"" image:Symbol(@"chevron.left", 12, Ink()) handler:^(BlockButton *b) { [weakSelf step:-1]; }];
        _next = [BlockButton withTitle:@"" image:Symbol(@"chevron.right", 12, Ink()) handler:^(BlockButton *b) { [weakSelf step:1]; }];
        _popout = [BlockButton withTitle:@"" image:Symbol(@"macwindow.on.rectangle", 12, Ink()) handler:^(BlockButton *b) { [weakSelf popOut]; }];
        _folderChip = [BlockButton withTitle:@"" image:Symbol(@"folder", 11, Muted()) handler:^(BlockButton *b) { [weakSelf folderPressed:b]; }];
        _share.toolTip = @"Share this meeting's notes";
        _more.toolTip = @"Copy, export, rename the other speaker and more";
        _search.toolTip = @"Search this meeting's transcript";
        _fold.toolTip = @"Write the summary again with your notes included";
        _prev.toolTip = @"Newer meeting";
        _next.toolTip = @"Older meeting";
        _popout.toolTip = @"Open this meeting in its own window";
        _folderChip.toolTip = @"Put this meeting in a folder";
        for (BlockButton *b in @[_expandAll, _copy, _regen, _finder, _trash, _share, _more, _search, _fold, _prev, _next, _popout]) b.font = Sans(12.5, NSFontWeightMedium);
        _folderChip.font = Sans(12, NSFontWeightMedium);
        _folderChip.imagePosition = NSImageLeft;
        _search.imagePosition = NSImageOnly; _more.imagePosition = NSImageOnly;
        _notesView = [[NSTextView alloc] initWithFrame:NSZeroRect];
        _notesView.editable = YES; _notesView.richText = NO; _notesView.drawsBackground = NO;
        _notesView.font = Sans(14.5, NSFontWeightRegular); _notesView.textColor = Ink();
        _notesView.insertionPointColor = Ink();
        _notesView.textContainerInset = NSMakeSize(0, 6);
        _notesView.verticallyResizable = YES;
        _notesView.maxSize = NSMakeSize(CGFLOAT_MAX, CGFLOAT_MAX);
        _notesView.textContainer.widthTracksTextView = YES;
        _notesView.allowsUndo = YES;
        _notesView.delegate = (id<NSTextViewDelegate>)self;
        _notesHint = Text(@"Your own notes on this meeting: what you thought, what to follow up, anything the transcript missed. They save as you type, and Fold into summary writes them into the notes.",
                          Sans(14.5, NSFontWeightRegular), Faint());
        _notesHint.maximumNumberOfLines = 0;
        _notesHint.lineBreakMode = NSLineBreakByWordWrapping;
        [_notesView addSubview:_notesHint];
        _folderFilter = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
        _folderFilter.font = Sans(12.5, NSFontWeightRegular);
        _folderFilter.target = self; _folderFilter.action = @selector(folderFilterPicked);
        _organise = [BlockButton withTitle:@" Organise into folders" image:Symbol(@"sparkles", 11, Muted()) handler:^(BlockButton *b) { [weakSelf organisePressed]; }];
        _organise.font = Sans(12, NSFontWeightMedium);
        _organise.imagePosition = NSImageLeft;
        _organise.contentTintColor = Muted();
        _organise.toolTip = @"Claude suggests a folder for each meeting that isn't in one. You review the list before anything moves.";
        _copy.toolTip = @"Copy what this tab shows";
        _finder.toolTip = @"Show this meeting's files in Finder";
        _regen.toolTip = @"Write the notes again from the transcript";
        _contentScroll = [NSScrollView new];
        _contentScroll.drawsBackground = NO; _contentScroll.hasVerticalScroller = YES; _contentScroll.autohidesScrollers = YES;
        _textView = [[NSTextView alloc] initWithFrame:NSZeroRect];
        _textView.editable = NO; _textView.selectable = YES; _textView.drawsBackground = NO;
        _textView.font = Sans(14.5, NSFontWeightRegular); _textView.textColor = Ink();
        _textView.textContainerInset = NSMakeSize(0, 4);
        _textView.verticallyResizable = YES;
        _textView.maxSize = NSMakeSize(CGFLOAT_MAX, CGFLOAT_MAX);
        _textView.textContainer.widthTracksTextView = YES;
        _textView.usesFindBar = YES;
        _textView.delegate = (id<NSTextViewDelegate>)self;
        _textView.linkTextAttributes = @{NSCursorAttributeName: NSCursor.pointingHandCursor};
        _textView.incrementalSearchingEnabled = YES;
        _contentScroll.findBarPosition = NSScrollViewFindBarPositionAboveContent;
        for (NSView *v in @[_detailTitle, _detailMeta, _tabs, _expandAll, _copy, _share, _more, _search, _fold, _prev, _next, _popout, _folderChip, _contentScroll]) [_detailBox addSubview:v];

        _empty = [NSTextField wrappingLabelWithString:@""];
        _empty.font = Sans(15, NSFontWeightRegular); _empty.textColor = Muted();
        for (NSView *v in @[_title, _start, _phone, _ask, _modelLabel, _model, _bannerBox, _askBox, _answerBox, _folderFilter, _organise, _listScroll, _detailBox, _empty])
            [self addSubview:v];
    }
    return self;
}

#pragma mark Controls

- (void)startPressed {
    if ([[_actions hubNotesState][@"running"] boolValue]) [_actions hubStopNotes]; else [_actions hubStartNotes];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 400 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ [self reload]; });
}
- (void)phonePressed {
    [_actions hubStartRoomNotes];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 400 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ [self reload]; });
}
- (void)askToggled { [_actions hubSetMeetingDetection:_ask.state == NSControlStateValueOn]; }
- (void)modelPicked {
    NSString *engine = [_actions hubSettings][@"aiEngine"] ?: @"claude", *v = _model.selectedItem.representedObject ?: @"";
    if ([engine isEqualToString:@"codex"]) [_actions hubSetSetting:@"codexModel" value:v];
    else if ([engine isEqualToString:@"ollama"]) [_actions hubSetSetting:@"ollamaModel" value:v];
    else [_actions hubSetSummaryModel:v];
}
- (void)tabChanged { [self loadContent]; [self setFrameSize:self.frame.size]; }

- (NSDictionary *)current { return _meetings.count ? _meetings[(NSUInteger)_selected] : nil; }

- (NSArray<NSDictionary *> *)scanMeetings { return ScanMeetingFolder([_actions hubNotesFolder]); }

- (void)reload {
    NSDictionary *state = [_actions hubNotesState];
    BOOL running = [state[@"running"] boolValue];
    _start.title = running ? @"Stop notes" : @"Start notes now";
    _phone.hidden = running;
    _ask.state = [_actions hubMeetingDetection] ? NSControlStateValueOn : NSControlStateValueOff;
    FillEngineModels(_model, [_actions hubSettings], [_actions hubSummaryModel]);
    _bannerBox.hidden = !running;
    if (running) {
        NSDateFormatter *hm = [NSDateFormatter new]; hm.dateFormat = @"h:mm a";
        NSMutableAttributedString *b = [[NSMutableAttributedString alloc] initWithString:@"●  "
                                                                              attributes:@{NSFontAttributeName: Sans(14, NSFontWeightMedium), NSForegroundColorAttributeName: NSColor.systemRedColor}];
        BOOL room = [state[@"title"] isEqualToString:@"Phone on speaker"];
        [b appendAttributedString:[[NSAttributedString alloc] initWithString:room
            ? [NSString stringWithFormat:@"Taking notes from the room since %@. Keep the phone on speaker near the Mac.", [hm stringFromDate:state[@"start"]]]
            : [NSString stringWithFormat:@"Taking notes: %@, since %@. Bolo writes the summary when you stop.", state[@"title"], [hm stringFromDate:state[@"start"]]]
                                                                  attributes:@{NSFontAttributeName: Sans(14, NSFontWeightMedium), NSForegroundColorAttributeName: Ink()}]];
        _banner.attributedStringValue = b;
    }
    NSString *keepDir = [self current][@"dir"];
    _allMeetings = [self scanMeetings];
    [self rebuildFolderFilter];
    NSString *only = _folderFilter.indexOfSelectedItem > 0 ? _folderFilter.titleOfSelectedItem : nil;
    _meetings = only ? [_allMeetings filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"folder == %@", only]] : _allMeetings;
    _selected = 0;
    for (NSUInteger i = 0; i < _meetings.count; i++) if ([_meetings[i][@"dir"] isEqualToString:keepDir]) _selected = (NSInteger)i;
    [self rebuildList];
    [self loadMeeting];
#ifdef BOLO_PREVIEW
    if (getenv("BOLO_NOTES_TAB")) { _tabs.selectedSegment = atoi(getenv("BOLO_NOTES_TAB")); [self loadContent]; }
    if (getenv("BOLO_NAME_SNAP") && [self current]) [self askNameFor:@(getenv("BOLO_NAME_WHO") ?: "Others 2") relativeTo:NSZeroRect ofView:self];
#endif
    [self setFrameSize:self.frame.size];
}

- (void)rebuildList {
    for (NSView *v in [_listDoc.subviews copy]) [v removeFromSuperview];
    NSDateFormatter *f = [NSDateFormatter new]; f.dateFormat = @"EEE d MMM, h:mm a";
    __weak typeof(self) weakSelf = self;
    for (NSUInteger i = 0; i < _meetings.count; i++) {
        NSDictionary *m = _meetings[i];
        MeetingItem *item = [MeetingItem new];
        item.index = (NSInteger)i;
        item.radius = 14;
        item.fill = (NSInteger)i == _selected ? Card() : nil;
        item.border = (NSInteger)i == _selected ? Rule() : nil;
        item.onClick = ^(NSInteger idx) { [weakSelf select:idx jumpTo:nil]; };
        NSTextField *t = Text(m[@"title"], Sans(14.5, NSFontWeightSemibold), Ink());
        t.lineBreakMode = NSLineBreakByTruncatingTail;
        NSTextField *d = Text([NSString stringWithFormat:@"%@  ·  %@", [f stringFromDate:m[@"date"]], MeetingLength([m[@"seconds"] doubleValue])],
                              Sans(12.5, NSFontWeightRegular), Muted());
        t.frame = NSMakeRect(16, 12, 240, 20);
        d.frame = NSMakeRect(16, 34, 240, 18);
        [item addSubview:t]; [item addSubview:d];
        NSString *type = BoloMeetingTypeInDir(m[@"dir"], m[@"app"]);
        NSString *state = [self stateOf:m];
        if (state.length) {
            // Notes still on their way: say so where the tags would be, with a dot that breathes while work is happening.
            BOOL live = ![state isEqualToString:@"unprocessed"];
            NSString *label = [state isEqualToString:@"recording"] ? @"Recording" : live ? @"Writing notes" : @"Not transcribed";
            FlippedView *pill = TagPill(label, live ? SaffronC(0.14) : Track(), live ? SaffronC(1) : Muted());
            if (live) {
                NSRect r = pill.frame; r.size.width += 12; pill.frame = r;
                for (NSView *v in pill.subviews) [v setFrameOrigin:NSMakePoint(NSMinX(v.frame) + 12, NSMinY(v.frame))];
                NSView *dot = PulseDot([state isEqualToString:@"recording"] ? RGB(0.89, 0.29, 0.24) : SaffronC(1), 7);
                [dot setFrameOrigin:NSMakePoint(10, 6.5)];
                [pill addSubview:dot];
            }
            [pill setFrameOrigin:NSMakePoint(16, 58)];
            [item addSubview:pill];
            [_listDoc addSubview:item];
            continue;
        }
        FlippedView *role = RoleTag(type);
        [role setFrameOrigin:NSMakePoint(16, 58)];
        [item addSubview:role];
        if (BoloMeetingTypeIsCoached(type)) {
            BOOL coached = [[NSFileManager defaultManager] fileExistsAtPath:[m[@"dir"] stringByAppendingPathComponent:@"coach.json"]];
            FlippedView *c = coached ? TagPill(@"Coached", GoodTint(), GoodInk()) : TagPill(@"Not coached", Track(), Muted());
            [c setFrameOrigin:NSMakePoint(NSMaxX(role.frame) + 6, 58)];
            [item addSubview:c];
        }
        [_listDoc addSubview:item];
    }
}

- (void)select:(NSInteger)idx jumpTo:(NSString *)stamp {
    if (idx < 0 || idx >= (NSInteger)_meetings.count) return;
    if (idx != _selected) [self flushNotes];
    BOOL changed = idx != _selected;
    _selected = idx;
    if (changed) {
        [_collapsedSections removeAllObjects];
        [_openBullets removeAllObjects];
        _regenError = nil;
        [self rebuildList];
        [self loadMeeting];
    }
    if (stamp.length) { _tabs.selectedSegment = 2; [self loadContent]; }
    [self setFrameSize:self.frame.size];
    if (stamp.length) [self jumpTo:stamp];
}

#pragma mark The selected meeting

- (void)loadMeeting {
    NSDictionary *m = [self current];
    _summary = nil; _summaryPlain = nil; _transcript = nil;
    if (m) {
        NSData *js = [NSData dataWithContentsOfFile:[m[@"dir"] stringByAppendingPathComponent:@"summary.json"]];
        id parsed = js ? [NSJSONSerialization JSONObjectWithData:js options:NSJSONReadingMutableContainers error:nil] : nil;
        if ([parsed isKindOfClass:[NSMutableDictionary class]]) _summary = parsed;
        _summaryPlain = [NSString stringWithContentsOfFile:[m[@"dir"] stringByAppendingPathComponent:@"summary.md"] encoding:NSUTF8StringEncoding error:nil];
        _transcript = [[NSString stringWithContentsOfFile:[m[@"dir"] stringByAppendingPathComponent:@"transcript.md"]
                                                 encoding:NSUTF8StringEncoding error:nil] stringByReplacingOccurrencesOfString:@"**" withString:@""];
    }
    _outOfStep = _summary && BoloNotesOutOfStep(_summaryPlain ?: [[NSString alloc] initWithData:[NSJSONSerialization dataWithJSONObject:_summary options:0 error:nil] encoding:NSUTF8StringEncoding], _transcript);
    if (_outOfStep && !_regenerating && m && ![_autoRewrote containsObject:m[@"dir"]]) {
        if (!_autoRewrote) _autoRewrote = [NSMutableSet set];
        [_autoRewrote addObject:m[@"dir"]];
        [self regeneratePressed];
    }
    [self loadContent];
}

- (void)saveSummary {
    NSDictionary *m = [self current];
    if (!m || !_summary) return;
    NSData *json = [NSJSONSerialization dataWithJSONObject:_summary options:NSJSONWritingPrettyPrinted error:nil];
    [json writeToFile:[m[@"dir"] stringByAppendingPathComponent:@"summary.json"] atomically:YES];
    [BoloSummaryMarkdown(_summary) writeToFile:[m[@"dir"] stringByAppendingPathComponent:@"summary.md"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
}

// Picks what the content area shows for the current tab; layoutContent then sizes it.
- (void)loadContent {
    NSInteger tab = _tabs.selectedSegment;
    _fold.hidden = tab != 3;
    _search.hidden = tab != 2;
    if (tab == 3) {
        NSDictionary *m = [self current];
        _expandAll.hidden = YES;
        _notesView.string = m ? [NSString stringWithContentsOfFile:[m[@"dir"] stringByAppendingPathComponent:@"my-notes.md"] encoding:NSUTF8StringEncoding error:nil] ?: @"" : @"";
        _notesHint.hidden = _notesView.string.length > 0;
        _contentScroll.documentView = _notesView;
        [_contentScroll.contentView scrollToPoint:NSZeroPoint];
        return;
    }
    _brewState = nil;
    NSString *state = [self stateOf:[self current]];
    if (state.length && (!_summary || _outOfStep) && !(tab == 2 && _transcript.length)) {
        _brewState = state;
        _expandAll.hidden = YES;
        [self watchBrewing];
        return;   // built in layoutContent
    }
    [self watchBrewing];
    BOOL structured = _summary && tab != 2;
    _expandAll.hidden = !(structured && tab == 0);
    if (structured) return;   // built in layoutContent, because it depends on the width
    NSString *text;
    if (tab == 2) text = _transcript.length ? BoloReadableTranscript(_transcript, [self speakerNames]) : @"The transcript isn't ready yet. Bolo writes it a minute or two after notes stop.";
    else if (_summaryPlain.length) {
        // Older summaries are Markdown; show them as plain text rather than with raw # and ** marks.
        NSString *plain = [_summaryPlain stringByReplacingOccurrencesOfString:@"**" withString:@""];
        plain = [[NSRegularExpression regularExpressionWithPattern:@"(?m)^#+\\s*" options:0 error:nil]
                 stringByReplacingMatchesInString:plain options:0 range:NSMakeRange(0, plain.length) withTemplate:@""];
        text = [NSString stringWithFormat:@"This meeting has an older summary. Press Regenerate for the new collapsible notes and action items.\n\n%@", plain];
    }
    else text = _transcript.length ? @"No summary yet. Press Regenerate to write one from the transcript."
                                   : @"No summary yet. It appears after the meeting's transcript is ready.";
    _textView.string = text;
    if (tab == 2 && _transcript.length) [self linkSpeakersInTranscript];
    _contentScroll.documentView = _textView;
    [_contentScroll.contentView scrollToPoint:NSZeroPoint];
}

- (BlockButton *)sourceButton:(NSString *)stamp {
    if (!stamp.length) return nil;
    __weak typeof(self) weakSelf = self;
    BlockButton *b = [BlockButton withTitle:@"" image:nil handler:^(BlockButton *x) { [weakSelf jumpTo:stamp]; }];
    NSString *short_ = [stamp hasPrefix:@"00:"] ? [stamp substringFromIndex:3] : stamp;
    b.attributedTitle = [[NSAttributedString alloc] initWithString:short_ attributes:@{NSFontAttributeName: [NSFont monospacedDigitSystemFontOfSize:11.5 weight:NSFontWeightMedium],
                                                                                    NSForegroundColorAttributeName: Muted()}];
    b.image = Symbol(@"text.magnifyingglass", 11, Muted());
    b.imagePosition = NSImageLeft;
    b.toolTip = @"Show where this came from in the transcript";
    return b;
}

- (CGFloat)addBullets:(NSArray *)bullets depth:(int)depth key:(NSString *)prefix to:(FlippedView *)doc y:(CGFloat)y width:(CGFloat)w {
    __weak typeof(self) weakSelf = self;
    for (NSUInteger j = 0; j < bullets.count; j++) {
        NSDictionary *b = bullets[j];
        NSString *key = [NSString stringWithFormat:@"%@b%lu", prefix, (unsigned long)j];
        NSArray *kids = [b[@"children"] isKindOfClass:[NSArray class]] ? b[@"children"] : @[];
        BOOL open = [_openBullets containsObject:key];
        CGFloat indent = 26 + depth * 24;
        if (kids.count) {
            BlockButton *chev = [BlockButton withTitle:@"" image:Symbol(open ? @"chevron.down" : @"chevron.right", 10, Muted())
                                               handler:^(BlockButton *x) { [weakSelf toggle:key inSet:@"bullets"]; }];
            chev.toolTip = open ? @"Hide details" : @"Show details";
            chev.frame = NSMakeRect(indent - 20, y + 1, 18, 18);
            [doc addSubview:chev];
        }
        NSTextField *dot = Text(depth ? @"◦" : @"•", Sans(15, NSFontWeightBold), depth ? Muted() : SaffronC(1));
        dot.frame = NSMakeRect(indent, y - 1, 14, 20);
        [doc addSubview:dot];
        NSString *text = BoloApplySpeakerNames(b[@"text"], _names);
        if (kids.count && !open) text = [text stringByAppendingFormat:@"   +%lu", (unsigned long)kids.count];
        NSTextField *t = Wrap(text, Sans(depth ? 14 : 14.5, NSFontWeightRegular), depth ? Muted() : Ink());
        CGFloat tw = w - indent - 16 - 76;
        CGFloat th = LabelHeight(t, tw);
        t.frame = NSMakeRect(indent + 16, y, tw, th);
        [doc addSubview:t];
        BlockButton *src = [self sourceButton:b[@"at"]];
        if (src) { src.frame = NSMakeRect(w - 72, y, 72, 20); [doc addSubview:src]; }
        y += MAX(th, 20) + 7;
        if (kids.count && open) y = [self addBullets:kids depth:depth + 1 key:key to:doc y:y width:w];
    }
    return y;
}

- (CGFloat)addSectionTitle:(NSString *)heading key:(NSString *)key count:(NSUInteger)count to:(FlippedView *)doc y:(CGFloat)y width:(CGFloat)w {
    BOOL collapsed = [_collapsedSections containsObject:key];
    __weak typeof(self) weakSelf = self;
    BlockButton *chev = [BlockButton withTitle:@"" image:Symbol(collapsed ? @"chevron.right" : @"chevron.down", 11, Ink())
                                       handler:^(BlockButton *x) { [weakSelf toggle:key inSet:@"sections"]; }];
    chev.toolTip = collapsed ? @"Expand section" : @"Collapse section";
    chev.frame = NSMakeRect(0, y + 2, 20, 20);
    [doc addSubview:chev];
    NSMutableAttributedString *h = [[NSMutableAttributedString alloc] initWithString:heading
                                                                          attributes:@{NSFontAttributeName: Sans(16.5, NSFontWeightSemibold), NSForegroundColorAttributeName: Ink()}];
    if (collapsed)
        [h appendAttributedString:[[NSAttributedString alloc] initWithString:[NSString stringWithFormat:@"   %lu %@", (unsigned long)count, count == 1 ? @"point" : @"points"]
                                                                  attributes:@{NSFontAttributeName: Sans(13, NSFontWeightRegular), NSForegroundColorAttributeName: Muted()}]];
    NSTextField *t = [NSTextField labelWithAttributedString:h];
    t.frame = NSMakeRect(24, y, w - 24, 24);
    // Clicking the heading itself also folds it.
    BlockButton *hit = [BlockButton withTitle:@"" image:nil handler:^(BlockButton *x) { [weakSelf toggle:key inSet:@"sections"]; }];
    hit.frame = t.frame;
    hit.transparent = YES;
    [doc addSubview:t];
    [doc addSubview:hit];
    return y + 32;
}

// Decisions and action items side by side under the overview: the two things you come back for.
- (CGFloat)addDecisionsAndActionsTo:(FlippedView *)doc y:(CGFloat)y width:(CGFloat)w {
    NSArray *dec = [_summary[@"decisions"] isKindOfClass:[NSArray class]] ? _summary[@"decisions"] : @[];
    NSArray *acts = [_summary[@"action_items"] isKindOfClass:[NSArray class]] ? _summary[@"action_items"] : @[];
    if (!dec.count && !acts.count) return y;
    BOOL side = w >= 560;
    CGFloat bw = side ? (w - 14) / 2 : w;
    FlippedView *(^panel)(NSString *, NSArray *, BOOL) = ^FlippedView *(NSString *title, NSArray *items, BOOL actions) {
        FlippedView *p = [FlippedView new];
        p.fill = Card(); p.border = RaisedEdge(); p.radius = 18;
        CGFloat py = 14, iw = bw - 32;
        NSTextField *h = Text(title, Display(17), Ink());
        h.frame = NSMakeRect(16, py, iw, 24);
        [p addSubview:h];
        py += 34;
        if (!items.count) {
            NSTextField *none = Text(actions ? @"No action items" : @"No decisions recorded", Sans(13.5, NSFontWeightRegular), Muted());
            none.frame = NSMakeRect(16, py, iw, 18);
            [p addSubview:none];
            py += 30;
        }
        for (NSUInteger i = 0; i < items.count; i++) {
            NSDictionary *it = items[i];
            BOOL done = [it[@"done"] boolValue];
            if (actions) {
                NSButton *box = [NSButton checkboxWithTitle:@"" target:self action:@selector(actionToggled:)];
                box.tag = (NSInteger)i;
                box.state = done ? NSControlStateValueOn : NSControlStateValueOff;
                box.frame = NSMakeRect(14, py + 1, 20, 20);
                [p addSubview:box];
            } else {
                NSImageView *ok = [NSImageView imageViewWithImage:Symbol(@"checkmark.circle.fill", 14, GoodFill()) ?: [NSImage new]];
                ok.frame = NSMakeRect(16, py + 2, 18, 18);
                [p addSubview:ok];
            }
            NSDictionary *attrs = done ? @{NSFontAttributeName: Sans(14, NSFontWeightRegular), NSForegroundColorAttributeName: Muted(), NSStrikethroughStyleAttributeName: @(NSUnderlineStyleSingle)}
                                       : @{NSFontAttributeName: Sans(14, NSFontWeightRegular), NSForegroundColorAttributeName: Ink()};
            NSTextField *t = Wrap(@"", Sans(14, NSFontWeightRegular), Ink());
            t.attributedStringValue = [[NSAttributedString alloc] initWithString:BoloApplySpeakerNames(it[@"text"], _names) attributes:attrs];
            CGFloat tw = iw - 26 - 70, th = LabelHeight(t, tw);
            t.frame = NSMakeRect(42, py, tw, th);
            [p addSubview:t];
            BlockButton *src = [self sourceButton:it[@"at"]];
            if (src) { src.frame = NSMakeRect(bw - 16 - 68, py, 68, 20); [p addSubview:src]; }
            py += MAX(th, 20) + 4;
            if (actions) {
                BOOL inferred = [it[@"kind"] isEqualToString:@"inferred"];
                NSString *owner = [it[@"owner"] length] ? BoloApplySpeakerNames(it[@"owner"], _names) : @"Unassigned";
                FlippedView *tag = TagPill(inferred ? [owner stringByAppendingString:@", inferred"] : owner,
                                          inferred || [owner isEqualToString:@"Unassigned"] ? Track() : CoolTint(),
                                          inferred || [owner isEqualToString:@"Unassigned"] ? Muted() : Indigo());
                [tag setFrameOrigin:NSMakePoint(42, py)];
                [p addSubview:tag];
                py += 26;
            }
            py += 8;
        }
        p.frame = NSMakeRect(0, 0, bw, py + 6);
        return p;
    };
    FlippedView *a = panel(@"Decisions", dec, NO), *b = panel(@"Action items", acts, YES);
    if (side) {
        CGFloat h = MAX(a.frame.size.height, b.frame.size.height);
        a.frame = NSMakeRect(0, y, bw, h); b.frame = NSMakeRect(bw + 14, y, bw, h);
        [doc addSubview:a]; [doc addSubview:b];
        return y + h + 24;
    }
    a.frame = NSMakeRect(0, y, bw, a.frame.size.height); [doc addSubview:a];
    y += a.frame.size.height + 12;
    b.frame = NSMakeRect(0, y, bw, b.frame.size.height); [doc addSubview:b];
    return y + b.frame.size.height + 24;
}

// A dark strip at the end of the notes: how this meeting was coached, one click to the full coaching.
- (CGFloat)addCoachingStripTo:(FlippedView *)doc y:(CGFloat)y width:(CGFloat)w {
    if (_selected < 0 || _selected >= (NSInteger)_meetings.count) return y;
    NSDictionary *m = _meetings[(NSUInteger)_selected];
    NSString *type = BoloMeetingTypeInDir(m[@"dir"], m[@"app"]);
    if (!BoloMeetingTypeIsCoached(type)) return y;
    NSData *js = [NSData dataWithContentsOfFile:[m[@"dir"] stringByAppendingPathComponent:@"coach.json"]];
    NSDictionary *rep = js ? [NSJSONSerialization JSONObjectWithData:js options:0 error:nil] : nil;
    FlippedView *strip = [FlippedView new];
    strip.fill = Dyn(RGB(0.059, 0.106, 0.176), Soft()); strip.border = CardEdge(); strip.radius = 16;
    NSColor *sInk = Dyn(NSColor.whiteColor, Ink()), *sMuted = Dyn(RGB(0.667, 0.706, 0.765), Muted());
    FlippedView *icon = [FlippedView new]; icon.fill = SaffronC(1); icon.radius = 11;
    icon.frame = NSMakeRect(16, 16, 38, 38);
    NSImageView *iv = [NSImageView imageViewWithImage:Symbol(@"chart.bar.fill", 15, OnAccent()) ?: [NSImage new]];
    iv.frame = NSMakeRect(9, 9, 20, 20);
    [icon addSubview:iv];
    [strip addSubview:icon];
    NSString *role = [type isEqualToString:@"leading"] ? @"you led this one" : [BoloMeetingTypeLabel(type) lowercaseString];
    NSTextField *t = Text(rep ? [@"Coached: " stringByAppendingString:role] : [@"Not coached yet: " stringByAppendingString:role], Sans(14.5, NSFontWeightBold), sInk);
    t.frame = NSMakeRect(66, 14, w - 66 - 160, 20);
    [strip addSubview:t];
    NSString *line = [rep isKindOfClass:[NSDictionary class]] && [rep[@"headline"] length] ? rep[@"headline"] : @"Coaching shows how you came across and the lines worth saying differently.";
    NSTextField *sub = Wrap(line, Sans(13, NSFontWeightRegular), sMuted);
    CGFloat sh = MIN(LabelHeight(sub, w - 66 - 160), 54);
    sub.frame = NSMakeRect(66, 36, w - 66 - 160, sh);
    [strip addSubview:sub];
    __weak typeof(self) weakSelf = self;
    NSString *dir = m[@"dir"];
    BlockButton *open = [BlockButton withTitle:rep ? @"Open coaching" : @"Coach it" image:nil handler:^(BlockButton *x) {
        if (weakSelf.onOpenCoaching) weakSelf.onOpenCoaching(dir);
    }];
    open.attributedTitle = [[NSAttributedString alloc] initWithString:open.title attributes:@{NSFontAttributeName: Sans(13.5, NSFontWeightBold), NSForegroundColorAttributeName: sInk}];
    open.frame = NSMakeRect(w - 150, 22, 136, 24);
    [strip addSubview:open];
    CGFloat h = MAX(70, 36 + sh + 16);
    strip.frame = NSMakeRect(0, y, w, h);
    [doc addSubview:strip];
    return y + h + 10;
}

- (FlippedView *)summaryDocWidth:(CGFloat)w0 height:(CGFloat *)hOut {
    FlippedView *doc = [FlippedView new];
    // Cards sit 8 pt in from the sides so their shadows aren't cut off by the scroll view.
    CGFloat m = 8, w = w0 - 2 * m, y = 8;
    if ([_summary[@"overview"] length]) {
        FlippedView *card = [self raisedCard];
        FlippedView *bar = [FlippedView new]; bar.fill = SaffronC(1); bar.radius = 1.5; bar.flat = YES;
        NSTextField *o = Wrap(BoloApplySpeakerNames(_summary[@"overview"], _names), Display(16.5), Ink());
        CGFloat oh = LabelHeight(o, w - 52);
        o.frame = NSMakeRect(32, 18, w - 52, oh);
        bar.frame = NSMakeRect(18, 20, 3, MAX(oh - 4, 10));
        [card addSubview:bar]; [card addSubview:o];
        card.frame = NSMakeRect(m, y, w, oh + 36);
        [doc addSubview:card];
        y += oh + 36 + 16;
    }
    FlippedView *pair = [FlippedView new];
    CGFloat ph = [self addDecisionsAndActionsTo:pair y:0 width:w];
    if (ph > 0) { pair.frame = NSMakeRect(m, y, w, ph); [doc addSubview:pair]; y += ph - 8; }
    NSArray *sections = _summary[@"sections"];
    for (NSUInteger i = 0; i < sections.count; i++) {
        NSString *key = [NSString stringWithFormat:@"s%lu", (unsigned long)i];
        FlippedView *card = [self raisedCard];
        FlippedView *inner = [FlippedView new];
        CGFloat iy = [self addSectionTitle:sections[i][@"heading"] key:key count:[sections[i][@"bullets"] count] to:inner y:0 width:w - 32];
        if (![_collapsedSections containsObject:key]) iy = [self addBullets:sections[i][@"bullets"] depth:0 key:key to:inner y:iy + 2 width:w - 32];
        else iy -= 8;
        inner.frame = NSMakeRect(16, 14, w - 32, iy);
        [card addSubview:inner];
        card.frame = NSMakeRect(m, y, w, iy + 24);
        [doc addSubview:card];
        y += iy + 24 + 14;
    }
    y = [self addCoachingStripTo:doc y:y + 4 width:w];
    for (NSView *v in doc.subviews) if (NSMinX(v.frame) == 0 && NSWidth(v.frame) == w) [v setFrameOrigin:NSMakePoint(m, NSMinY(v.frame))];
    *hOut = y + 16;
    return doc;
}

- (FlippedView *)raisedCard {
    FlippedView *c = [FlippedView new];
    c.fill = Card(); c.border = RaisedEdge(); c.radius = 18;
    return c;
}

- (NSString *)actionGroupMode {
    NSString *m = [NSUserDefaults.standardUserDefaults stringForKey:@"BoloActionGroup"];
    return [@[@"person", @"when", @"topic", @"type"] containsObject:m] ? m : @"person";
}

- (void)actionGroupPicked:(NSSegmentedControl *)c {
    [NSUserDefaults.standardUserDefaults setObject:@[@"person", @"when", @"topic", @"type"][(NSUInteger)c.selectedSegment] forKey:@"BoloActionGroup"];
    _riseKey = nil;
    [self layoutContent];
}

- (void)justMineToggled:(NSButton *)b {
    [NSUserDefaults.standardUserDefaults setBool:b.state == NSControlStateValueOn forKey:@"BoloActionsJustMine"];
    [self layoutContent];
}

// A speaker label ("Others 3") as a link: dotted underline, click to name them.
- (BlockButton *)speakerLink:(NSString *)label font:(NSFont *)font color:(NSColor *)color {
    __weak typeof(self) weakSelf = self;
    NSString *shown = _names[label].length ? _names[label] : label;
    BlockButton *b = [BlockButton withTitle:@"" image:nil handler:^(BlockButton *x) { [weakSelf askNameFor:label from:x]; }];
    b.attributedTitle = [[NSAttributedString alloc] initWithString:shown attributes:@{NSFontAttributeName: font, NSForegroundColorAttributeName: color,
        NSUnderlineStyleAttributeName: @(NSUnderlineStyleSingle | NSUnderlinePatternDot), NSUnderlineColorAttributeName: [color colorWithAlphaComponent:0.6]}];
    b.toolTip = _names[label].length ? [NSString stringWithFormat:@"%@ (%@). Click to rename.", shown, label] : @"Click to say who this is";
    [b sizeToFit];
    return b;
}

- (FlippedView *)actionsDocWidth:(CGFloat)w0 height:(CGFloat *)hOut {
    FlippedView *doc = [FlippedView new];
    CGFloat m = 8, w = w0 - 2 * m, y = 6;
    NSArray *items = _summary[@"action_items"];
    NSString *mode = [self actionGroupMode];
    BOOL justMine = [NSUserDefaults.standardUserDefaults boolForKey:@"BoloActionsJustMine"];

    NSTextField *by = Text(@"Group by", Sans(12.5, NSFontWeightMedium), Muted());
    by.frame = NSMakeRect(m, y + 5, 64, 18);
    NSSegmentedControl *seg = [NSSegmentedControl segmentedControlWithLabels:@[@"Person", @"When", @"Topic", @"Type"] trackingMode:NSSegmentSwitchTrackingSelectOne
                                                                     target:self action:@selector(actionGroupPicked:)];
    seg.selectedSegment = (NSInteger)[@[@"person", @"when", @"topic", @"type"] indexOfObject:mode];
    seg.font = Sans(12.5, NSFontWeightMedium);
    [seg sizeToFit];
    seg.frame = NSMakeRect(m + 66, y, seg.frame.size.width, 26);
    NSButton *mine = [NSButton checkboxWithTitle:@"Just mine" target:self action:@selector(justMineToggled:)];
    mine.font = Sans(12.5, NSFontWeightMedium);
    mine.state = justMine ? NSControlStateValueOn : NSControlStateValueOff;
    [mine sizeToFit];
    mine.frame = NSMakeRect(m + w - mine.frame.size.width, y + 3, mine.frame.size.width, 20);
    [doc addSubview:by]; [doc addSubview:seg]; [doc addSubview:mine];
    y += 40;

    // Notes written before deadlines and topics were picked up have neither, so say how to get them.
    BOOL hasDue = NO, hasTopic = NO;
    for (NSDictionary *a in items) { if ([a[@"due_date"] length] || [a[@"due"] length]) hasDue = YES; if ([a[@"topic"] length]) hasTopic = YES; }
    if (items.count && (([mode isEqualToString:@"when"] && !hasDue && ![_summary[@"action_items"][0] objectForKey:@"due"]) ||
                        ([mode isEqualToString:@"topic"] && !hasTopic))) {
        NSTextField *hint = Wrap(@"These notes were written before Bolo picked up deadlines and topics. Write the notes again to sort them this way.",
                                 Sans(13, NSFontWeightRegular), Muted());
        CGFloat hh = LabelHeight(hint, w - 190);
        hint.frame = NSMakeRect(m, y, w - 190, hh);
        __weak typeof(self) weakSelf = self;
        BlockButton *again = [BlockButton withTitle:@"Write the notes again" image:Symbol(@"arrow.clockwise", 11, Ink())
                                            handler:^(BlockButton *x) { [weakSelf regeneratePressed]; }];
        again.font = Sans(12.5, NSFontWeightSemibold);
        again.imagePosition = NSImageLeft;
        again.frame = NSMakeRect(m + w - 176, y - 2, 176, 24);
        [doc addSubview:hint]; [doc addSubview:again];
        y += MAX(hh, 22) + 16;
    }

    NSMutableArray *topics = [NSMutableArray array];
    for (NSDictionary *sec in _summary[@"sections"]) if ([sec[@"heading"] length]) [topics addObject:sec[@"heading"]];
    NSArray *groups = BoloActionGroups(items, mode, [NSDate date], topics, _names, justMine);
    if (!groups.count) {
        NSTextField *none = Text(justMine ? @"Nothing here is yours." : @"No action items in this meeting.", Sans(14, NSFontWeightRegular), Muted());
        none.frame = NSMakeRect(m + 4, y, w, 20);
        [doc addSubview:none];
        y += 34;
    }
    __weak typeof(self) weakSelf = self;
    for (NSDictionary *g in groups) {
        FlippedView *card = [self raisedCard];
        CGFloat cy = 16, iw = w - 36;
        NSArray<NSNumber *> *idx = g[@"items"];
        NSMutableArray *open = [NSMutableArray array], *done = [NSMutableArray array];
        for (NSNumber *n in idx) [([items[n.unsignedIntegerValue][@"done"] boolValue] ? done : open) addObject:n];
        NSString *title = g[@"title"];
        // In "Person", a voice nobody has named yet is a link: click it to say who it is.
        NSString *voiceLabel = nil;
        for (NSString *k in _names) if ([_names[k] isEqualToString:title]) voiceLabel = k;
        if (!voiceLabel && [title hasPrefix:@"Others"]) voiceLabel = title;
        CGFloat hx = 18;
        if ([mode isEqualToString:@"person"] && voiceLabel) {
            BlockButton *link = [self speakerLink:voiceLabel font:Sans(16.5, NSFontWeightSemibold) color:Ink()];
            link.frame = NSMakeRect(hx - 2, cy, link.frame.size.width + 4, 24);
            [card addSubview:link];
            hx += link.frame.size.width + 6;
        } else {
            NSTextField *ht = Text(title, Sans(16.5, NSFontWeightSemibold), Ink());
            [ht sizeToFit];
            ht.frame = NSMakeRect(hx, cy + 1, MIN(ht.frame.size.width + 4, iw - 60), 24);
            [card addSubview:ht];
            hx += ht.frame.size.width + 6;
        }
        NSTextField *count = Text([NSString stringWithFormat:@"%lu", (unsigned long)open.count], Sans(13, NSFontWeightMedium), Muted());
        count.frame = NSMakeRect(hx + 4, cy + 4, 60, 18);
        [card addSubview:count];
        cy += 30;
        if ([g[@"sub"] length]) {
            NSTextField *sub = Text(g[@"sub"], Sans(12.5, NSFontWeightRegular), Muted());
            sub.frame = NSMakeRect(18, cy - 4, iw, 18);
            [card addSubview:sub];
            cy += 20;
        }
        BOOL showDone = [_showDone containsObject:[mode stringByAppendingString:title]];
        NSMutableArray *rows = [open mutableCopy];
        if (showDone) [rows addObjectsFromArray:done];
        for (NSNumber *n in rows) {
            NSUInteger i = n.unsignedIntegerValue;
            NSDictionary *a = items[i];
            BOOL isDone = [a[@"done"] boolValue];
            NSButton *box = [NSButton checkboxWithTitle:@"" target:self action:@selector(actionToggled:)];
            box.tag = (NSInteger)i;
            box.state = isDone ? NSControlStateValueOn : NSControlStateValueOff;
            box.frame = NSMakeRect(16, cy + 1, 20, 20);
            NSDictionary *attrs = isDone ? @{NSFontAttributeName: Sans(14.5, NSFontWeightRegular), NSForegroundColorAttributeName: Muted(),
                                             NSStrikethroughStyleAttributeName: @(NSUnderlineStyleSingle)}
                                         : @{NSFontAttributeName: Sans(14.5, NSFontWeightRegular), NSForegroundColorAttributeName: Ink()};
            NSTextField *t = Wrap(@"", Sans(14.5, NSFontWeightRegular), Ink());
            t.attributedStringValue = [[NSAttributedString alloc] initWithString:BoloApplySpeakerNames(a[@"text"], _names) attributes:attrs];
            CGFloat tw = iw - 28 - 76, th = LabelHeight(t, tw);
            t.frame = NSMakeRect(44, cy, tw, th);
            [card addSubview:box]; [card addSubview:t];
            BlockButton *src = [self sourceButton:a[@"at"]];
            if (src) { src.frame = NSMakeRect(w - 18 - 72, cy, 72, 20); [card addSubview:src]; }
            // Under the task: who (unless the group already says), when it's due, and whether it was only implied.
            CGFloat mx = 44, my = cy + th + 3;
            NSString *owner = a[@"owner"] ?: @"Unassigned";
            if (![mode isEqualToString:@"person"]) {
                if ([owner hasPrefix:@"Others"]) {
                    BlockButton *link = [self speakerLink:owner font:Sans(12.5, NSFontWeightMedium) color:SaffronC(1)];
                    link.frame = NSMakeRect(mx - 2, my - 1, link.frame.size.width + 4, 18);
                    [card addSubview:link];
                    mx += link.frame.size.width + 10;
                } else {
                    NSTextField *o = Text([owner isEqualToString:@"Unassigned"] ? @"Nobody yet" : owner, Sans(12.5, NSFontWeightMedium), Muted());
                    [o sizeToFit];
                    o.frame = NSMakeRect(mx, my, o.frame.size.width + 2, 17);
                    [card addSubview:o];
                    mx += o.frame.size.width + 10;
                }
            }
            NSMutableArray *bits = [NSMutableArray array];
            if ([a[@"due"] length] && ![mode isEqualToString:@"when"]) [bits addObject:a[@"due"]];
            else if ([a[@"due"] length]) [bits addObject:a[@"due"]];
            if ([a[@"kind"] isEqualToString:@"inferred"] && ![mode isEqualToString:@"type"]) [bits addObject:@"implied, not claimed"];
            if (bits.count) {
                NSTextField *meta = Text([bits componentsJoinedByString:@"  \u00b7  "], Sans(12.5, NSFontWeightRegular), Muted());
                meta.frame = NSMakeRect(mx, my, iw - mx, 17);
                [card addSubview:meta];
            }
            BOOL hasMeta = bits.count || ![mode isEqualToString:@"person"];
            cy += th + (hasMeta ? 28 : 12);
        }
        if (done.count) {
            NSString *key = [mode stringByAppendingString:title];
            BlockButton *fold = [BlockButton withTitle:showDone ? @" Hide done" : [NSString stringWithFormat:@" %lu done", (unsigned long)done.count]
                                                 image:Symbol(showDone ? @"chevron.up" : @"checkmark.circle", 11, Muted()) handler:^(BlockButton *x) {
                typeof(self) me = weakSelf;
                if (!me) return;
                if ([me->_showDone containsObject:key]) [me->_showDone removeObject:key]; else [me->_showDone addObject:key];
                [me layoutContent];
            }];
            fold.font = Sans(12.5, NSFontWeightMedium);
            fold.contentTintColor = Muted();
            fold.imagePosition = NSImageLeft;
            [fold sizeToFit];
            fold.frame = NSMakeRect(40, cy, fold.frame.size.width + 8, 22);
            [card addSubview:fold];
            cy += 28;
        } else if (!rows.count) cy += 4;
        card.frame = NSMakeRect(m, y, w, cy + 8);
        [doc addSubview:card];
        y += cy + 8 + 14;
    }
    *hOut = y + 10;
    return doc;
}

// Rebuilds the structured views for the current width (folding changes the layout too).
- (void)layoutContent {
    NSInteger tab = _tabs.selectedSegment;
    CGFloat w = _contentScroll.contentSize.width - 6;
    _names = [self speakerNames];
    if (!_showDone) _showDone = [NSMutableSet set];
    if (_brewState) {
        CGFloat h = 0;
        FlippedView *doc = [self brewDocWidth:w height:&h];
        doc.frame = NSMakeRect(0, 0, w, MAX(h, _contentScroll.contentSize.height));
        _contentScroll.documentView = doc;
        return;
    }
    if (_summary && (tab == 0 || tab == 1)) {
        NSPoint keep = _contentScroll.contentView.bounds.origin;
        CGFloat h = 0;
        FlippedView *doc = tab == 0 ? [self summaryDocWidth:w height:&h] : [self actionsDocWidth:w height:&h];
        doc.frame = NSMakeRect(0, 0, w, MAX(h, _contentScroll.contentSize.height));
        BOOL same = [_contentScroll.documentView isKindOfClass:[FlippedView class]];
        _contentScroll.documentView = doc;
        if (same) [_contentScroll.contentView scrollToPoint:keep];
        // The cards rise in when a meeting or tab is first shown, not every time something folds or the window resizes.
        NSString *key = [NSString stringWithFormat:@"%@|%ld|%@", [self current][@"dir"], (long)tab, tab == 1 ? [self actionGroupMode] : @""];
        if (![key isEqualToString:_riseKey]) {
            _riseKey = key;
            NSMutableArray *cards = [NSMutableArray array];
            for (NSView *v in doc.subviews) if ([v isKindOfClass:[FlippedView class]] && NSHeight(v.frame) > 30) [cards addObject:v];
            RiseIn(cards);
        }
    } else if (tab == 3) {
        _notesView.frame = NSMakeRect(0, 0, w, MAX(_notesView.frame.size.height, _contentScroll.contentSize.height));
        _notesView.minSize = NSMakeSize(0, _contentScroll.contentSize.height);
        _notesView.textContainer.containerSize = NSMakeSize(w, CGFLOAT_MAX);
        [_notesView.layoutManager ensureLayoutForTextContainer:_notesView.textContainer];
        [_notesView sizeToFit];
        _notesHint.frame = NSMakeRect(5, 6, w - 10, LabelHeight(_notesHint, w - 10));
    } else {
        _textView.frame = NSMakeRect(0, 0, w, _textView.frame.size.height);
        _textView.minSize = NSMakeSize(0, _contentScroll.contentSize.height);
        _textView.textContainer.containerSize = NSMakeSize(w, CGFLOAT_MAX);
        [_textView.layoutManager ensureLayoutForTextContainer:_textView.textContainer];
        [_textView sizeToFit];
    }
}

#pragma mark Notes on their way

// "recording" while the call is still going, "brewing" while Bolo turns it into notes, "unprocessed" when
// the audio is saved but was never transcribed, and "" once the notes exist.
- (NSString *)stateOf:(NSDictionary *)m {
    if (!m) return @"";
#ifdef BOLO_PREVIEW
    if (getenv("BOLO_FAKE_STATE") && [m[@"dir"] isEqualToString:_meetings.firstObject[@"dir"]]) return @(getenv("BOLO_FAKE_STATE"));
#endif
    NSDictionary *ns = [_actions hubNotesState];
    if ([ns[@"running"] boolValue] && [ns[@"dir"] length] && [[ns[@"dir"] stringByStandardizingPath] isEqualToString:[m[@"dir"] stringByStandardizingPath]])
        return @"recording";
    NSDictionary *info = BoloMeetingInfo(m[@"dir"]);
    if ([info[@"stage"] isKindOfClass:[NSString class]] && [info[@"stagePid"] intValue] == getpid()) return @"brewing";
    if (![[NSFileManager defaultManager] fileExistsAtPath:[m[@"dir"] stringByAppendingPathComponent:@"transcript.md"]] && [m[@"seconds"] doubleValue] >= 2)
        return @"unprocessed";
    return @"";
}

// While notes are being made, look every two seconds and refresh the page as each part lands.
- (void)watchBrewing {
    BOOL live = [_brewState isEqualToString:@"brewing"] || [_brewState isEqualToString:@"recording"];
    for (NSDictionary *m in _meetings) if (!live && [[self stateOf:m] isEqualToString:@"brewing"]) live = YES;
    if (!live) { [_brewTimer invalidate]; _brewTimer = nil; return; }
    if (_brewTimer) return;
    __weak typeof(self) weakSelf = self;
    _brewTimer = [NSTimer scheduledTimerWithTimeInterval:2 repeats:YES block:^(NSTimer *t) {
        typeof(self) me = weakSelf;
        if (!me || !me.window) { [t invalidate]; if (me) me->_brewTimer = nil; return; }
        [me checkBrewing];
    }];
}

- (NSString *)brewFingerprint {
    NSMutableString *f = [NSMutableString string];
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSDictionary *m in _meetings) {
        NSDictionary *info = BoloMeetingInfo(m[@"dir"]);
        [f appendFormat:@"%@|%@|%d|%d;", [self stateOf:m], info[@"stage"] ?: @"",
            [fm fileExistsAtPath:[m[@"dir"] stringByAppendingPathComponent:@"transcript.md"]],
            [fm fileExistsAtPath:[m[@"dir"] stringByAppendingPathComponent:@"summary.json"]]];
    }
    return f;
}

- (void)checkBrewing {
    NSString *now = [self brewFingerprint];
    if (_brewSeen && [now isEqualToString:_brewSeen]) return;
    BOOL first = _brewSeen == nil;
    _brewSeen = now;
    if (first) return;
    [_brewTimer invalidate]; _brewTimer = nil;
    _riseKey = nil;   // the finished notes rise in, like a page opening
    [self reload];
}

- (FlippedView *)brewStep:(NSString *)title state:(NSInteger)st width:(CGFloat)w {
    // st: 0 waiting, 1 under way, 2 done
    FlippedView *row = [FlippedView new];
    row.frame = NSMakeRect(0, 0, w, 26);
    if (st == 1) {
        NSProgressIndicator *spin = [[NSProgressIndicator alloc] initWithFrame:NSMakeRect(1, 4, 16, 16)];
        spin.style = NSProgressIndicatorStyleSpinning;
        spin.controlSize = NSControlSizeSmall;
        [spin startAnimation:nil];
        [row addSubview:spin];
    } else {
        NSImageView *icon = [NSImageView imageViewWithImage:Symbol(st == 2 ? @"checkmark.circle.fill" : @"circle", 15, st == 2 ? GoodInk() : Muted())];
        icon.frame = NSMakeRect(0, 3, 18, 18);
        [row addSubview:icon];
    }
    NSTextField *t = Text(title, Sans(14.5, st == 1 ? NSFontWeightSemibold : NSFontWeightRegular), st == 0 ? Muted() : Ink());
    t.frame = NSMakeRect(30, 3, w - 30, 20);
    [row addSubview:t];
    return row;
}

- (void)transcribeNowPressed {
    NSDictionary *m = [self current];
    if (!m) return;
    [_actions hubTranscribeMeetingInDir:m[@"dir"]];
    _brewSeen = nil;
    [self reload];
}

- (FlippedView *)brewDocWidth:(CGFloat)w0 height:(CGFloat *)hOut {
    FlippedView *doc = [FlippedView new];
    CGFloat m = 8, w = w0 - 2 * m, y = 8;
    NSDictionary *cur = [self current];
    NSDictionary *info = BoloMeetingInfo(cur[@"dir"]);
    NSString *stage = [info[@"stage"] isKindOfClass:[NSString class]] ? info[@"stage"] : @"transcript";
#ifdef BOLO_PREVIEW
    if (getenv("BOLO_FAKE_STAGE")) stage = @(getenv("BOLO_FAKE_STAGE"));
#endif
    BOOL brewing = [_brewState isEqualToString:@"brewing"], recording = [_brewState isEqualToString:@"recording"];
    FlippedView *card = [self raisedCard];
    CGFloat cy = 24, iw = w - 56;

    NSString *head = recording ? @"Listening to the call" : brewing ? @"Brewing your notes" : @"This recording hasn't been turned into notes";
    NSString *body = recording ? @"Bolo is recording both sides. Most of the transcript is written while the call goes on, so notes follow soon after it ends."
                   : brewing ? @"The call is safely recorded. Bolo is working through it now, and this page fills itself in when each part is ready."
                   : [NSString stringWithFormat:@"Bolo saved %@ of audio but stopped before transcribing it. Nothing is lost: it can still be turned into notes.",
                      MeetingLength([cur[@"seconds"] doubleValue])];
    if (brewing || recording) {
        NSView *dot = PulseDot(recording ? RGB(0.89, 0.29, 0.24) : SaffronC(1), 10);
        [dot setFrameOrigin:NSMakePoint(28, cy + 9)];
        [card addSubview:dot];
    }
    NSTextField *ht = Text(head, Display(21), Ink());
    ht.frame = NSMakeRect(brewing || recording ? 48 : 28, cy, iw - 20, 28);
    [card addSubview:ht];
    cy += 36;
    NSTextField *bt = Wrap(body, Sans(14.5, NSFontWeightRegular), Muted());
    CGFloat bh = LabelHeight(bt, iw);
    bt.frame = NSMakeRect(28, cy, iw, bh);
    [card addSubview:bt];
    cy += bh + 18;

    if (brewing) {
        NSString *type = BoloMeetingTypeInDir(cur[@"dir"], cur[@"app"]);
        BOOL coached = BoloMeetingTypeIsCoached(type);
        BOOL onNotes = [stage isEqualToString:@"notes"];
        FlippedView *s1 = [self brewStep:@"Finishing the transcript and telling voices apart" state:onNotes ? 2 : 1 width:iw];
        FlippedView *s2 = [self brewStep:coached ? @"Writing the summary, action items and coaching" : @"Writing the summary and action items" state:onNotes ? 1 : 0 width:iw];
        [s1 setFrameOrigin:NSMakePoint(28, cy)]; cy += 32;
        [s2 setFrameOrigin:NSMakePoint(28, cy)]; cy += 32;
        [card addSubview:s1]; [card addSubview:s2];
        double at = [info[@"stageAt"] doubleValue];
        if (at > 0) {
            int secs = (int)MAX(0, [NSDate date].timeIntervalSince1970 - at);
            NSTextField *since = Text(secs < 60 ? @"This step started a few seconds ago" : [NSString stringWithFormat:@"This step started %d min ago", secs / 60],
                                      Sans(12.5, NSFontWeightRegular), Muted());
            since.frame = NSMakeRect(28, cy + 2, iw, 17);
            [card addSubview:since];
            cy += 24;
        }
        cy += 6;
    } else if (!recording) {
        PrimaryButton *go = Primary(@"Transcribe now", self, @selector(transcribeNowPressed));
        go.image = Symbol(@"waveform", 13, OnAccent());
        go.frame = NSMakeRect(28, cy, 172, 36);
        [card addSubview:go];
        cy += 50;
    }
    card.frame = NSMakeRect(m, y, w, cy);
    [doc addSubview:card];
    if (brewing || recording) {
        // The glow around the card, so it reads as busy at a glance.
        [doc addSubview:GlowRing(card.frame, 18, recording ? RGB(0.89, 0.29, 0.24) : SaffronC(1))];
        [doc addSubview:ShimmerOver(card.frame, 18, SaffronC(0.09))];
    }
    y += cy + 18;

    if (brewing || recording) {
        // Grey placeholders in the shape of the notes to come.
        NSArray *widths = @[@[@0.92, @0.85, @0.55], @[@0.4, @0.8, @0.7, @0.6], @[@0.35, @0.9, @0.75]];
        for (NSArray *lines in widths) {
            FlippedView *sk = [self raisedCard];
            CGFloat sy = 22;
            for (NSUInteger i = 0; i < lines.count; i++) {
                FlippedView *bar = [FlippedView new];
                bar.fill = Soft(); bar.radius = 6; bar.flat = YES;
                CGFloat bw = (w - 56) * [lines[i] doubleValue];
                bar.frame = NSMakeRect(28, sy, bw, i == 0 && lines.count > 3 ? 16 : 12);
                [sk addSubview:bar];
                sy += i == 0 && lines.count > 3 ? 30 : 24;
            }
            sk.frame = NSMakeRect(m, y, w, sy + 12);
            [doc addSubview:sk];
            [doc addSubview:ShimmerOver(sk.frame, 18, Dyn([NSColor colorWithWhite:1 alpha:0.6], [NSColor colorWithWhite:1 alpha:0.06]))];
            y += sy + 12 + 14;
        }
    }
    *hOut = y + 10;
    return doc;
}

- (void)toggle:(NSString *)key inSet:(NSString *)which {
    NSMutableSet *set = [which isEqualToString:@"sections"] ? _collapsedSections : _openBullets;
    if ([set containsObject:key]) [set removeObject:key]; else [set addObject:key];
    [self layoutContent];
    [self updateExpandAllTitle];
}

- (NSArray<NSString *> *)allBulletKeys {
    NSMutableArray *keys = [NSMutableArray array];
    NSArray *sections = _summary[@"sections"];
    for (NSUInteger i = 0; i < sections.count; i++) {
        NSArray *bullets = sections[i][@"bullets"];
        for (NSUInteger j = 0; j < bullets.count; j++)
            if ([bullets[j][@"children"] count]) [keys addObject:[NSString stringWithFormat:@"s%lub%lu", (unsigned long)i, (unsigned long)j]];
    }
    return keys;
}

- (void)updateExpandAllTitle {
    BOOL allOpen = _collapsedSections.count == 0 && [[NSSet setWithArray:[self allBulletKeys]] isSubsetOfSet:_openBullets];
    _expandAll.title = allOpen ? @"Collapse all" : @"Expand all";
    _expandAll.image = Symbol(allOpen ? @"rectangle.compress.vertical" : @"rectangle.expand.vertical", 12, Ink());
    _expandAll.imagePosition = NSImageLeft;
}

- (void)toggleExpandAll {
    BOOL allOpen = _collapsedSections.count == 0 && [[NSSet setWithArray:[self allBulletKeys]] isSubsetOfSet:_openBullets];
    [_collapsedSections removeAllObjects];
    [_openBullets removeAllObjects];
    if (allOpen) {
        for (NSUInteger i = 0; i < [_summary[@"sections"] count]; i++) [_collapsedSections addObject:[NSString stringWithFormat:@"s%lu", (unsigned long)i]];
        [_collapsedSections addObject:@"dec"];
    } else {
        [_openBullets addObjectsFromArray:[self allBulletKeys]];
    }
    [self layoutContent];
    [self updateExpandAllTitle];
}

- (void)showTab:(NSInteger)tab { _tabs.selectedSegment = tab; [self tabChanged]; }

- (void)actionToggled:(NSButton *)box {
    NSMutableArray *items = _summary[@"action_items"];
    if (box.tag < 0 || box.tag >= (NSInteger)items.count) return;
    items[(NSUInteger)box.tag][@"done"] = @(box.state == NSControlStateValueOn);
    [self saveSummary];
    [self layoutContent];
}

// Shows the transcript paragraph a summary line came from.
- (void)jumpTo:(NSString *)stamp {
    if (_tabs.selectedSegment != 2) { _tabs.selectedSegment = 2; [self loadContent]; [self setFrameSize:self.frame.size]; }
    double target = BoloTimestampSeconds(stamp);
    NSString *s = _textView.string;
    if (target < 0 || !s.length) return;
    NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:@"\\[(\\d{2}:\\d{2}:\\d{2})\\]" options:0 error:nil];
    NSRange best = NSMakeRange(NSNotFound, 0);
    for (NSTextCheckingResult *m in [re matchesInString:s options:0 range:NSMakeRange(0, s.length)]) {
        double t = BoloTimestampSeconds([s substringWithRange:[m rangeAtIndex:1]]);
        if (best.location == NSNotFound || t <= target) best = m.range;
        if (t > target) break;
    }
    if (best.location == NSNotFound) return;
    NSRange para = [s paragraphRangeForRange:best];
    [_textView scrollRangeToVisible:para];
    [_textView setSelectedRange:para];
    [_textView showFindIndicatorForRange:para];
}

- (void)copyPressed {
    NSInteger tab = _tabs.selectedSegment;
    NSString *text = nil;
    if (tab == 2) text = BoloReadableTranscript(_transcript, [self speakerNames]);
    else if (tab == 3) text = _notesView.string;
    else if (!_summary) text = _summaryPlain;
    else if (tab == 0) text = BoloSummaryMarkdown(_summary);
    else {
        NSMutableDictionary *only = [@{@"title": @"", @"overview": @"", @"sections": @[], @"decisions": @[]} mutableCopy];
        only[@"action_items"] = _summary[@"action_items"];
        text = BoloSummaryMarkdown(only);
    }
    if (text.length) [_actions hubCopyText:text];
}

- (void)regeneratePressed {
    [self flushNotes];
    NSDictionary *m = [self current];
    if (!m || _regenerating || !_transcript.length) return;
    _regenerating = YES;
    _regenError = nil;
    [self setFrameSize:self.frame.size];
    NSString *dir = m[@"dir"];
    [_actions hubRegenerateSummaryInDir:dir completion:^(NSString *error) {
        self->_regenerating = NO;
        self->_regenError = error;
        if ([[self current][@"dir"] isEqualToString:dir]) { [self->_collapsedSections removeAllObjects]; [self->_openBullets removeAllObjects]; }
        [self reload];
    }];
}

- (void)trashPressed {
    NSDictionary *m = [self current];
    if (!m) return;
    NSString *dir = m[@"dir"];
    NSString *title = _detailTitle.stringValue.length ? _detailTitle.stringValue : @"this meeting";
    __weak typeof(self) weakSelf = self;
    ConfirmDelete(self, [NSString stringWithFormat:@"Move \u201c%@\u201d to the Bin?", title],
                  @"Its notes, transcript, recording and coaching go to the Bin together. You can put them back from there until you empty it.",
                  @"Move to Bin", ^{
        typeof(self) me = weakSelf;
        if (!me) return;
        NSString *err = [me->_actions hubTrashMeetingInDir:dir];
        if (err) { ShowDeleteError(me, err); return; }
        me->_selected = 0;
        [me reload];
    });
}

- (void)finderPressed {
    NSDictionary *m = [self current];
    if (m) [NSWorkspace.sharedWorkspace activateFileViewerSelectingURLs:@[[NSURL fileURLWithPath:m[@"dir"]]]];
}

#pragma mark Notes, sharing and the rest

- (NSString *)othersName {
    NSDictionary *m = [self current];
    id n = m ? BoloMeetingInfo(m[@"dir"])[@"othersName"] : nil;
    return [n isKindOfClass:[NSString class]] ? n : @"";
}

- (NSDictionary *)speakerNames { NSDictionary *m = [self current]; return m ? BoloSpeakerNames(BoloMeetingInfo(m[@"dir"])) : @{}; }

// "Others 1", "Others 2"... in this transcript, when Bolo told the other side's voices apart.
- (NSArray<NSString *> *)voiceLabels {
    NSMutableOrderedSet *set = [NSMutableOrderedSet orderedSet];
    NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:@"(?m)^(?:\\*\\*)?\\[\\d\\d:\\d\\d:\\d\\d\\] (Others \\d+):" options:0 error:nil];
    for (NSTextCheckingResult *r in [re matchesInString:_transcript ?: @"" options:0 range:NSMakeRange(0, _transcript.length)])
        [set addObject:[_transcript substringWithRange:[r rangeAtIndex:1]]];
    return [set.array sortedArrayUsingSelector:@selector(localizedStandardCompare:)];
}

// Each voice keeps one colour everywhere it appears: transcript names, the voice card, its underline.
static NSColor *VoiceTint(NSString *label) {
    NSArray<NSColor *> *tints = @[SaffronC(1), Dyn(RGB(0.15, 0.50, 0.38), RGB(0.45, 0.85, 0.65)), Dyn(RGB(0.25, 0.42, 0.85), RGB(0.55, 0.68, 1.0)),
                                  Dyn(RGB(0.58, 0.32, 0.72), RGB(0.80, 0.62, 0.95)), Dyn(RGB(0.78, 0.36, 0.28), RGB(0.98, 0.62, 0.52)), Dyn(RGB(0.15, 0.52, 0.66), RGB(0.45, 0.80, 0.92))];
    NSInteger n = MAX(1, [[label stringByReplacingOccurrencesOfString:@"Others" withString:@""] integerValue]);
    return tints[(NSUInteger)(n - 1) % tints.count];
}

// Speaker names in the transcript ("Others 3:" or the name you gave them) become links that open the naming card.
- (void)linkSpeakersInTranscript {
    NSDictionary *names = [self speakerNames];
    _linkLabels = [NSMapTable strongToStrongObjectsMapTable];
    for (NSString *label in [self voiceLabels]) [_linkLabels setObject:label forKey:[names[label] length] ? names[label] : label];
    if (!_linkLabels.count) return;
    NSTextStorage *ts = _textView.textStorage;
    NSString *str = ts.string;
    NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:@"(?m)^\\[\\d\\d:\\d\\d:\\d\\d\\] ([^:\\n]+):" options:0 error:nil];
    [ts beginEditing];
    for (NSTextCheckingResult *r in [re matchesInString:str options:0 range:NSMakeRange(0, str.length)]) {
        NSRange nr = [r rangeAtIndex:1];
        NSString *label = [_linkLabels objectForKey:[str substringWithRange:nr]];
        if (!label) continue;
        NSColor *c = VoiceTint(label);
        [ts addAttributes:@{NSToolTipAttributeName: @"Click to hear this voice and name it", NSLinkAttributeName: [@"bolo-voice:" stringByAppendingString:[label stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.URLPathAllowedCharacterSet]],
                            NSForegroundColorAttributeName: c, NSFontAttributeName: Sans(14.5, NSFontWeightSemibold),
                            NSUnderlineStyleAttributeName: @(NSUnderlineStyleSingle | NSUnderlinePatternDot), NSUnderlineColorAttributeName: [c colorWithAlphaComponent:0.6]}
                    range:nr];
    }
    [ts endEditing];
}

- (BOOL)textView:(NSTextView *)tv clickedOnLink:(id)link atIndex:(NSUInteger)charIndex {
    NSString *s = [link isKindOfClass:[NSURL class]] ? [link absoluteString] : link;
    if (tv != _textView || ![s hasPrefix:@"bolo-voice:"]) return NO;
    NSString *label = [[s substringFromIndex:11] stringByRemovingPercentEncoding];
    NSRange glyphs = [tv.layoutManager glyphRangeForCharacterRange:NSMakeRange(charIndex, 1) actualCharacterRange:NULL];
    NSRect r = [tv.layoutManager boundingRectForGlyphRange:glyphs inTextContainer:tv.textContainer];
    r = NSOffsetRect(r, tv.textContainerOrigin.x, tv.textContainerOrigin.y);
    [self askNameFor:label relativeTo:r ofView:tv];
    return YES;
}

- (void)askNameFor:(NSString *)label from:(NSView *)anchor { [self askNameFor:label relativeTo:anchor.bounds ofView:anchor]; }

// Names you've given people in other meetings, most used first: likely the same people again.
- (NSArray<NSString *> *)knownNames {
    NSCountedSet *seen = [NSCountedSet set];
    for (NSDictionary *m in _allMeetings ?: _meetings) {
        NSDictionary *n = BoloSpeakerNames(BoloMeetingInfo(m[@"dir"]));
        for (NSString *k in n) [seen addObject:n[k]];
    }
    return [seen.allObjects sortedArrayUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
        NSUInteger ca = [seen countForObject:a], cb = [seen countForObject:b];
        return ca != cb ? (ca > cb ? NSOrderedAscending : NSOrderedDescending) : [a localizedCaseInsensitiveCompare:b];
    }];
}

// What this voice did in the call, from segments.json: how long they spoke, their share of all talk,
// and their longest line with where it sits in the other side's recording.
- (NSDictionary *)voiceStats:(NSString *)label {
    NSDictionary *m = [self current];
    NSData *js = m ? [NSData dataWithContentsOfFile:[m[@"dir"] stringByAppendingPathComponent:@"segments.json"]] : nil;
    NSArray *segs = js ? [NSJSONSerialization JSONObjectWithData:js options:0 error:nil] : nil;
    if (![segs isKindOfClass:[NSArray class]]) return @{};
    NSInteger want = [label isEqualToString:@"Others"] ? 0 : [[label stringByReplacingOccurrencesOfString:@"Others" withString:@""] integerValue];
    double all = 0, mine = 0, bestLen = 0, bestStart = 0;
    NSString *best = nil;
    for (NSDictionary *g in segs) {
        if (![g isKindOfClass:[NSDictionary class]]) continue;
        double d = MAX(0, [g[@"end"] doubleValue] - [g[@"start"] doubleValue]);
        all += d;
        if (![g[@"speaker"] isEqual:@"Others"] || (want && [g[@"voice"] integerValue] != want)) continue;
        mine += d;
        NSString *t = [g[@"text"] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        // The longest line that still reads as one thought, so the quote doesn't need cutting.
        double score = t.length <= 160 ? t.length : 160 - (t.length - 160) * 0.2;
        if (score > bestLen) { bestLen = score; best = t; bestStart = [g[@"start"] doubleValue]; }
    }
    double offset = [BoloMeetingInfo(m[@"dir"])[@"othersOffsetMs"] doubleValue];
    return @{@"seconds": @(mine / 1000), @"share": @(all > 0 ? mine / all : 0), @"quote": best ?: @"",
             @"at": @(bestStart / 1000), @"audioAt": @(MAX(0, (bestStart - offset) / 1000))};
}

static NSString *VoiceClock(double secs) {
    int s = (int)secs;
    return s >= 3600 ? [NSString stringWithFormat:@"%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60] : [NSString stringWithFormat:@"%d:%02d", s / 60, s % 60];
}

- (void)stopVoice {
    _voicePlayGen++;
    [_voicePlayer stop]; _voicePlayer = nil;
    _hearButton.title = @" Hear them";
    _hearButton.image = Symbol(@"play.fill", 10, Ink());
}

// Plays eight seconds of the voice from its quoted line, so you can tell who it is by ear.
- (void)hearVoiceAt:(double)at {
    if (_voicePlayer) { [self stopVoice]; return; }
    NSString *path = [[self current][@"dir"] stringByAppendingPathComponent:@"others.wav"];
    AVAudioPlayer *p = [[AVAudioPlayer alloc] initWithContentsOfURL:[NSURL fileURLWithPath:path] error:nil];
    if (!p) { _hearButton.title = @" Recording not found"; return; }
    p.currentTime = MAX(0, at - 0.3);
    [p play];
    _voicePlayer = p;
    NSInteger gen = ++_voicePlayGen;
    _hearButton.title = @" Stop";
    _hearButton.image = Symbol(@"stop.fill", 10, Ink());
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        typeof(self) me = weakSelf;
        if (me && me->_voicePlayGen == gen) [me stopVoice];
    });
}

- (void)askNameFor:(NSString *)label relativeTo:(NSRect)rect ofView:(NSView *)view {
    [_namePopover close];
    [self stopVoice];
    NSString *current = [self speakerNames][label];
    NSDictionary *st = [self voiceStats:label];
    NSColor *tint = VoiceTint(label);
    NSMutableArray *suggest = [NSMutableArray array];
    for (NSString *n in [self knownNames]) if (![n isEqualToString:current] && suggest.count < 4) [suggest addObject:n];
    __weak typeof(self) weakSelf = self;
    CGFloat W = 340, P = 22, y = 22;
    FlippedView *box = [FlippedView new];

    // A small waveform in the voice's colour, then who this is so far.
    FlippedView *mark = [FlippedView new];
    NSArray *hs = @[@6, @12, @18, @10, @14];
    for (NSUInteger i = 0; i < hs.count; i++) {
        FlippedView *bar = [FlippedView new]; bar.fill = tint; bar.radius = 1.5; bar.flat = YES;
        CGFloat h = [hs[i] doubleValue];
        bar.frame = NSMakeRect(i * 5, (18 - h) / 2, 3, h);
        [mark addSubview:bar];
    }
    mark.frame = NSMakeRect(P, y + 1, 24, 18);
    [box addSubview:mark];
    NSTextField *who = Text(current.length ? [NSString stringWithFormat:@"%@  ·  %@", current, label] : label, Sans(13, NSFontWeightSemibold), tint);
    who.frame = NSMakeRect(P + 32, y + 1, W - 2 * P - 32, 18);
    [box addSubview:who];
    y += 28;
    double secs = [st[@"seconds"] doubleValue];
    if (secs > 0) {
        NSString *len = secs < 60 ? @"under a minute" : [NSString stringWithFormat:@"%d min", (int)round(secs / 60)];
        NSTextField *fact = Wrap([NSString stringWithFormat:@"Spoke for %@, %d%% of the call", len, (int)round([st[@"share"] doubleValue] * 100)],
                                 Display(17), Ink());
        CGFloat fh = LabelHeight(fact, W - 2 * P);
        fact.frame = NSMakeRect(P, y, W - 2 * P, fh);
        [box addSubview:fact];
        y += fh + 14;
    }

    // Their own words, and the chance to hear them say it.
    NSString *quote = st[@"quote"];
    if (quote.length) {
        FlippedView *rule = [FlippedView new]; rule.fill = [tint colorWithAlphaComponent:0.7]; rule.radius = 1; rule.flat = YES;
        NSFont *qf = [[NSFontManager sharedFontManager] convertFont:Sans(14, NSFontWeightRegular) toHaveTrait:NSItalicFontMask];
        NSTextField *q = Wrap([NSString stringWithFormat:@"“%@”", quote], qf, Ink());
        q.maximumNumberOfLines = 4;
        q.cell.truncatesLastVisibleLine = YES;
        CGFloat qh = MIN(LabelHeight(q, W - 2 * P - 14), 84);
        q.frame = NSMakeRect(P + 14, y, W - 2 * P - 14, qh);
        rule.frame = NSMakeRect(P, y + 2, 2.5, qh - 4);
        [box addSubview:rule]; [box addSubview:q];
        y += qh + 10;
        double audioAt = [st[@"audioAt"] doubleValue];
        FlippedView *cap = [FlippedView new]; cap.fill = [tint colorWithAlphaComponent:0.13]; cap.radius = 13; cap.flat = YES;
        cap.frame = NSMakeRect(P, y, 112, 26);
        _hearButton = [BlockButton withTitle:@" Hear them" image:Symbol(@"play.fill", 10, Ink()) handler:^(BlockButton *x) { [weakSelf hearVoiceAt:audioAt]; }];
        _hearButton.font = Sans(12.5, NSFontWeightSemibold);
        _hearButton.imagePosition = NSImageLeft;
        _hearButton.imageHugsTitle = YES;
        _hearButton.transparent = NO;
        _hearButton.bordered = NO;
        _hearButton.frame = cap.bounds;
        [cap addSubview:_hearButton];
        NSTextField *when = Text([@"from " stringByAppendingString:VoiceClock([st[@"at"] doubleValue])], Sans(12, NSFontWeightRegular), Muted());
        when.frame = NSMakeRect(P + 122, y + 5, 100, 16);
        [box addSubview:cap]; [box addSubview:when];
        y += 38;
    }

    // The name, written on a line in the voice's colour rather than typed into a box.
    NSTextField *field = [NSTextField textFieldWithString:current ?: @""];
    field.placeholderAttributedString = [[NSAttributedString alloc] initWithString:@"Name this voice"
        attributes:@{NSFontAttributeName: Sans(16, NSFontWeightMedium), NSForegroundColorAttributeName: [Muted() colorWithAlphaComponent:0.7]}];
    field.font = Sans(16, NSFontWeightMedium);
    field.bordered = NO; field.drawsBackground = NO; field.focusRingType = NSFocusRingTypeNone;
    field.frame = NSMakeRect(P, y, W - 2 * P - 26, 24);
    __weak NSTextField *weakField = field;
    BlockButton *enter = [BlockButton withTitle:@"" image:Symbol(@"return", 12, Muted()) handler:^(BlockButton *x) {
        NSString *t = [weakField.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        [weakSelf setName:t forVoice:label];
    }];
    enter.toolTip = @"Save (Return)";
    enter.frame = NSMakeRect(W - P - 22, y + 2, 22, 20);
    field.target = enter; field.action = @selector(performClick:);
    TintLayerView *line = [[TintLayerView alloc] initWithFrame:NSMakeRect(P, y + 28, W - 2 * P, 1.5)];
    line.wantsLayer = YES; line.fill = tint; line.needsDisplay = YES;
    [box addSubview:field]; [box addSubview:enter]; [box addSubview:line];
    y += 42;

    // Names used in other calls, as quick picks.
    if (suggest.count) {
        NSTextField *seen = Text(@"From your other calls", Sans(11.5, NSFontWeightMedium), Muted());
        seen.frame = NSMakeRect(P, y, W - 2 * P, 16);
        [box addSubview:seen];
        y += 22;
        CGFloat x = P;
        for (NSString *n in suggest) {
            NSFont *cf = Sans(13, NSFontWeightMedium);
            CGFloat cw = ceil([n sizeWithAttributes:@{NSFontAttributeName: cf}].width) + 24;
            if (x + cw > W - P && x > P) { x = P; y += 32; }
            FlippedView *chip = [FlippedView new]; chip.fill = Soft(); chip.radius = 13; chip.flat = YES;
            chip.frame = NSMakeRect(x, y, cw, 26);
            NSTextField *ct = Text(n, cf, Ink());
            ct.frame = NSMakeRect(12, 4, cw - 20, 18);
            [chip addSubview:ct];
            BlockButton *pick = [BlockButton withTitle:@"" image:nil handler:^(BlockButton *b) { [weakSelf setName:n forVoice:label]; }];
            pick.transparent = YES;
            pick.frame = chip.bounds;
            [chip addSubview:pick];
            [box addSubview:chip];
            x += cw + 8;
        }
        y += 38;
    }
    if (current.length) {
        BlockButton *back = [BlockButton withTitle:[NSString stringWithFormat:@"Back to “%@”", label] image:nil
                                           handler:^(BlockButton *b) { [weakSelf setName:@"" forVoice:label]; }];
        back.font = Sans(12.5, NSFontWeightMedium);
        back.contentTintColor = Muted();
        [back sizeToFit];
        back.frame = NSMakeRect(P - 4, y - 4, back.frame.size.width + 8, 22);
        [box addSubview:back];
        y += 26;
    }
    y += 12;
    box.frame = NSMakeRect(0, 0, W, y);
#ifdef BOLO_PREVIEW
    if (getenv("BOLO_NAME_SNAP")) {
        static BOOL once; if (once) return; once = YES;
        NSAppearance *ap = [NSAppearance appearanceNamed:getenv("BOLO_NAME_DARK") ? NSAppearanceNameDarkAqua : NSAppearanceNameAqua];
        box.appearance = ap;
        [ap performAsCurrentDrawingAppearance:^{
            box.wantsLayer = YES; box.layer.backgroundColor = Card().CGColor;
            NSBitmapImageRep *rep = [box bitmapImageRepForCachingDisplayInRect:box.bounds];
            [box cacheDisplayInRect:box.bounds toBitmapImageRep:rep];
            [[rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:@(getenv("BOLO_NAME_SNAP")) atomically:YES];
        }];
        return;
    }
#endif
    NSViewController *vc = [NSViewController new];
    vc.view = box;
    _namePopover = [NSPopover new];
    _namePopover.behavior = NSPopoverBehaviorTransient;
    _namePopover.delegate = (id<NSPopoverDelegate>)self;
    _namePopover.contentViewController = vc;
    _namePopover.contentSize = box.frame.size;
    [_namePopover showRelativeToRect:rect ofView:view preferredEdge:NSRectEdgeMaxY];
    [box.window makeFirstResponder:field];
}

- (void)popoverDidClose:(NSNotification *)n { if (n.object == _namePopover) [self stopVoice]; }

- (void)setName:(NSString *)name forVoice:(NSString *)label {
    [_namePopover close];
    [self stopVoice];
    NSDictionary *m = [self current];
    if (!m) return;
    if ([label isEqualToString:@"Others"]) BoloSetMeetingInfo(m[@"dir"], @"othersName", name);
    else {
        NSDictionary *info = BoloMeetingInfo(m[@"dir"]);
        NSMutableDictionary *names = [info[@"voiceNames"] isKindOfClass:[NSDictionary class]] ? [info[@"voiceNames"] mutableCopy] : [NSMutableDictionary dictionary];
        if (name.length) names[label] = name; else [names removeObjectForKey:label];
        BoloSetMeetingInfo(m[@"dir"], @"voiceNames", names.count ? names : nil);
    }
    NSPoint keep = _contentScroll.contentView.bounds.origin;
    [self loadContent];
    [self setFrameSize:self.frame.size];
    [_contentScroll.contentView scrollToPoint:keep];
}

- (void)nameVoice:(NSMenuItem *)item {
    NSDictionary *m = [self current];
    NSString *label = item.representedObject;
    if (!m || !label) return;
    NSDictionary *info = BoloMeetingInfo(m[@"dir"]);
    NSMutableDictionary *names = [info[@"voiceNames"] isKindOfClass:[NSDictionary class]] ? [info[@"voiceNames"] mutableCopy] : [NSMutableDictionary dictionary];
    [self askText:[NSString stringWithFormat:@"Who is %@?", label]
             info:@"Bolo tells voices on the other side apart and numbers them in the order they first spoke. Give this one a name and the transcript, copies and exports use it. Leave it empty to go back to the number."
            value:names[label] ?: @"" done:^(NSString *text) {
        if (text.length) names[label] = text; else [names removeObjectForKey:label];
        BoloSetMeetingInfo(m[@"dir"], @"voiceNames", names.count ? names : nil);
        [self loadContent];
        [self setFrameSize:self.frame.size];
    }];
}

- (NSString *)whenLine {
    NSDictionary *m = [self current];
    if (!m) return @"";
    NSDateFormatter *f = [NSDateFormatter new]; f.dateFormat = @"EEEE d MMMM, h:mm a";
    return [NSString stringWithFormat:@"%@  ·  %@", [f stringFromDate:m[@"date"]], MeetingLength([m[@"seconds"] doubleValue])];
}

- (NSString *)markdownWithTranscript:(BOOL)withTranscript {
    NSDictionary *m = [self current];
    if (!m) return @"";
    return BoloMeetingMarkdown(m[@"title"], [self whenLine], _summary, _summaryPlain, BoloMyNotesInDir(m[@"dir"]),
                               withTranscript ? _transcript : nil, [self speakerNames]);
}

// My notes save a moment after you stop typing.
- (void)textDidChange:(NSNotification *)n {
    if (n.object != _notesView) return;
    _notesHint.hidden = _notesView.string.length > 0;
    NSString *dir = [self current][@"dir"];
    NSString *text = [_notesView.string copy];
    NSUInteger g = ++_notesGen;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (self->_notesGen == g && dir) BoloSaveMyNotes(dir, text);
    });
}

- (void)flushNotes {
    if (_tabs.selectedSegment != 3) return;
    NSString *dir = [self current][@"dir"];
    if (dir) { _notesGen++; BoloSaveMyNotes(dir, _notesView.string); }
}

// Renaming: the title field saves when you press Return or click away.
- (void)controlTextDidEndEditing:(NSNotification *)n {
    if (n.object != _detailTitle) return;
    NSDictionary *m = [self current];
    NSString *t = [_detailTitle.stringValue stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (!m || !t.length || [t isEqualToString:m[@"title"]]) { _detailTitle.stringValue = m[@"title"] ?: @""; return; }
    BoloSetMeetingInfo(m[@"dir"], @"title", t);
    if (_summary) { _summary[@"title"] = t; [self saveSummary]; }
    [self reload];
}

- (void)step:(NSInteger)d { [self flushNotes]; [self select:_selected + d jumpTo:nil]; }

- (void)searchPressed {
    if (_tabs.selectedSegment != 2) [self showTab:2];
    [self.window makeFirstResponder:_textView];
    NSButton *probe = [NSButton new];
    probe.tag = NSTextFinderActionShowFindInterface;
    [_textView performTextFinderAction:probe];
}

- (NSMenuItem *)item:(NSString *)title action:(SEL)sel in:(NSMenu *)menu {
    NSMenuItem *i = [menu addItemWithTitle:title action:sel keyEquivalent:@""];
    i.target = self;
    return i;
}

- (void)morePressed:(NSView *)from {
    NSMenu *menu = [NSMenu new];
    menu.autoenablesItems = NO;
    [self item:@"Copy as Markdown" action:@selector(copyMarkdown) in:menu];
    [self item:@"Copy as plain text" action:@selector(copyPlain) in:menu];
    [self item:@"Copy action items as a checklist" action:@selector(copyChecklist) in:menu].enabled = [_summary[@"action_items"] count] > 0;
    [self item:@"Copy transcript" action:@selector(copyTranscript) in:menu].enabled = _transcript.length > 0;
    [menu addItem:NSMenuItem.separatorItem];
    [self item:@"Save as Markdown file..." action:@selector(saveMarkdownFile) in:menu];
    [self item:@"Export as PDF..." action:@selector(exportPDF) in:menu];
    [menu addItem:NSMenuItem.separatorItem];
    NSArray *voices = [self voiceLabels];
    if (voices.count) {
        NSDictionary *names = [self speakerNames];
        for (NSString *v in voices) {
            NSMenuItem *i = [self item:[names[v] length] ? [NSString stringWithFormat:@"Rename \u201c%@\u201d (%@)...", names[v], v]
                                                         : [NSString stringWithFormat:@"Name %@...", v]
                                action:@selector(nameVoice:) in:menu];
            i.representedObject = v;
        }
    } else {
        NSString *on = [self othersName];
        [self item:on.length ? [NSString stringWithFormat:@"Rename \u201c%@\u201d...", on] : @"Name the other speaker..." action:@selector(nameOthers) in:menu];
    }
    [self item:@"Write the notes again" action:@selector(regeneratePressed) in:menu].enabled = !_regenerating && _transcript.length > 0;
    [self item:@"Open in its own window" action:@selector(popOut) in:menu];
    [self item:@"Show in Finder" action:@selector(finderPressed) in:menu];
    [menu addItem:NSMenuItem.separatorItem];
    NSMenuItem *del = [self item:@"Move to Bin..." action:@selector(trashPressed) in:menu];
    del.attributedTitle = [[NSAttributedString alloc] initWithString:@"Move to Bin..." attributes:@{NSForegroundColorAttributeName: NSColor.systemRedColor, NSFontAttributeName: [NSFont menuFontOfSize:0]}];
    [menu popUpMenuPositioningItem:nil atLocation:NSMakePoint(0, NSHeight(from.bounds) + 4) inView:from];
}

- (void)copyMarkdown { [self flushNotes]; [_actions hubCopyText:[self markdownWithTranscript:NO]]; }
- (void)copyPlain { [self flushNotes]; [_actions hubCopyText:BoloMarkdownToPlain([self markdownWithTranscript:NO])]; }
- (void)copyChecklist { if (_summary) [_actions hubCopyText:BoloActionChecklist(_summary)]; }
- (void)copyTranscript { if (_transcript.length) [_actions hubCopyText:BoloReadableTranscript(_transcript, [self speakerNames])]; }

static NSString *SafeFileName(NSString *s) {
    NSString *t = [[s ?: @"Meeting notes" componentsSeparatedByCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"/\\:?*\"<>|"]] componentsJoinedByString:@" "];
    return t.length ? t : @"Meeting notes";
}

- (void)saveMarkdownFile {
    [self flushNotes];
    NSSavePanel *sp = [NSSavePanel savePanel];
    sp.nameFieldStringValue = [SafeFileName([self current][@"title"]) stringByAppendingPathExtension:@"md"];
    sp.message = @"Saves the summary, your notes and the transcript as one Markdown file.";
    NSString *md = [self markdownWithTranscript:YES];
    [sp beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse r) {
        if (r == NSModalResponseOK) [md writeToURL:sp.URL atomically:YES encoding:NSUTF8StringEncoding error:nil];
    }];
}

// Markdown to styled text for the PDF and the pop-out window: headings, bullets, checkboxes, the rest as body text.
static NSAttributedString *StyledMarkdown(NSString *md, CGFloat base) {
    NSMutableAttributedString *out = [NSMutableAttributedString new];
    NSMutableParagraphStyle *body = [NSMutableParagraphStyle new];
    body.paragraphSpacing = 6; body.lineSpacing = 2;
    for (NSString *raw in [md componentsSeparatedByString:@"\n"]) {
        NSString *line = raw;
        NSDictionary *at = @{NSFontAttributeName: Sans(base, NSFontWeightRegular), NSForegroundColorAttributeName: NSColor.textColor, NSParagraphStyleAttributeName: body};
        if ([line hasPrefix:@"# "]) { line = [line substringFromIndex:2]; at = @{NSFontAttributeName: Display(base + 12), NSForegroundColorAttributeName: NSColor.textColor, NSParagraphStyleAttributeName: body}; }
        else if ([line hasPrefix:@"## "]) {
            line = [line substringFromIndex:3];
            NSMutableParagraphStyle *h = [body mutableCopy]; h.paragraphSpacingBefore = 10;
            at = @{NSFontAttributeName: Sans(base + 3, NSFontWeightBold), NSForegroundColorAttributeName: NSColor.textColor, NSParagraphStyleAttributeName: h};
        } else if ([line hasPrefix:@"_"] && [line hasSuffix:@"_"] && line.length > 2) {
            line = [line substringWithRange:NSMakeRange(1, line.length - 2)];
            at = @{NSFontAttributeName: Sans(base - 1, NSFontWeightRegular), NSForegroundColorAttributeName: NSColor.secondaryLabelColor, NSParagraphStyleAttributeName: body};
        } else {
            NSUInteger indent = 0;
            while (indent < line.length && [line characterAtIndex:indent] == ' ') indent++;
            NSString *rest = [line substringFromIndex:indent];
            if ([rest hasPrefix:@"- [ ] "] || [rest hasPrefix:@"- [x] "]) line = [([rest hasPrefix:@"- [x]"] ? @"\u2611  " : @"\u2610  ") stringByAppendingString:[rest substringFromIndex:6]];
            else if ([rest hasPrefix:@"- "]) line = [@"\u2022  " stringByAppendingString:[rest substringFromIndex:2]];
            if (indent || [rest hasPrefix:@"- "]) {
                NSMutableParagraphStyle *b = [body mutableCopy];
                b.headIndent = 18 + indent * 6; b.firstLineHeadIndent = 4 + indent * 6;
                at = @{NSFontAttributeName: Sans(base, NSFontWeightRegular), NSForegroundColorAttributeName: NSColor.textColor, NSParagraphStyleAttributeName: b};
            }
        }
        line = [line stringByReplacingOccurrencesOfString:@"**" withString:@""];
        [out appendAttributedString:[[NSAttributedString alloc] initWithString:[line stringByAppendingString:@"\n"] attributes:at]];
    }
    return out;
}

- (void)exportPDF {
    [self flushNotes];
    NSSavePanel *sp = [NSSavePanel savePanel];
    sp.nameFieldStringValue = [SafeFileName([self current][@"title"]) stringByAppendingPathExtension:@"pdf"];
    sp.allowedContentTypes = @[UTTypePDF];
    sp.message = @"Exports the summary and your notes as a PDF.";
    NSString *md = [self markdownWithTranscript:NO];
    [sp beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse r) {
        if (r != NSModalResponseOK) return;
        NSPrintInfo *pi = [[NSPrintInfo alloc] initWithDictionary:@{NSPrintJobSavingURL: sp.URL}];
        pi.jobDisposition = NSPrintSaveJob;
        pi.horizontalPagination = NSPrintingPaginationModeFit;
        pi.verticallyCentered = NO;
        CGFloat w = pi.paperSize.width - pi.leftMargin - pi.rightMargin;
        NSTextView *tv = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, w, 100)];
        tv.appearance = [NSAppearance appearanceNamed:NSAppearanceNameAqua];   // paper is white whatever the app's theme
        [tv.textStorage setAttributedString:StyledMarkdown(md, 11)];
        [tv.textStorage addAttribute:NSForegroundColorAttributeName value:NSColor.blackColor range:NSMakeRange(0, tv.textStorage.length)];
        [tv sizeToFit];
        NSPrintOperation *op = [NSPrintOperation printOperationWithView:tv printInfo:pi];
        op.showsPrintPanel = NO; op.showsProgressPanel = NO;
        [op runOperation];
    }];
}

// Share through the Mac's own share sheet: Mail, Messages, AirDrop, Notes and so on. Nothing is uploaded by Bolo.
- (void)sharePressed:(NSView *)from {
    NSMenu *menu = [NSMenu new];
    [self item:@"Share summary..." action:@selector(shareSummary) in:menu].representedObject = from;
    [self item:@"Share summary and transcript..." action:@selector(shareWithTranscript) in:menu].representedObject = from;
    [menu addItem:NSMenuItem.separatorItem];
    [self item:@"Email a recap..." action:@selector(emailRecap) in:menu];
    NSString *dir = [self current][@"dir"];
    if (dir && [[NSFileManager defaultManager] fileExistsAtPath:[dir stringByAppendingPathComponent:@"recap.json"]])
        [self item:@"Write a fresh recap..." action:@selector(emailFreshRecap) in:menu];
    [menu popUpMenuPositioningItem:nil atLocation:NSMakePoint(0, NSHeight(from.bounds) + 4) inView:from];
}

- (void)shareSummary { [self shareIncludingTranscript:NO]; }
- (void)shareWithTranscript { [self shareIncludingTranscript:YES]; }

- (void)shareIncludingTranscript:(BOOL)withTranscript {
    [self flushNotes];
    NSString *md = [self markdownWithTranscript:withTranscript];
    NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:@"bolo-share"];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    NSString *file = [dir stringByAppendingPathComponent:[SafeFileName([self current][@"title"]) stringByAppendingPathExtension:@"md"]];
    [md writeToFile:file atomically:YES encoding:NSUTF8StringEncoding error:nil];
    NSSharingServicePicker *picker = [[NSSharingServicePicker alloc] initWithItems:@[BoloMarkdownToPlain(md), [NSURL fileURLWithPath:file]]];
    [picker showRelativeToRect:_share.bounds ofView:_share preferredEdge:NSRectEdgeMinY];
}

// Opens a Mail draft; you check it and press Send yourself.
- (void)openMailDraftWithSubject:(NSString *)subject body:(NSString *)body {
    NSSharingService *mail = [NSSharingService sharingServiceNamed:NSSharingServiceNameComposeEmail];
    mail.subject = subject;
    if ([mail canPerformWithItems:@[body]]) [mail performWithItems:@[body]];
    else [_actions hubCopyText:body];
}

// The plain recap from the notes, used when Claude can't write one.
- (void)emailTemplateRecap {
    NSDictionary *m = [self current];
    if (!m) return;
    NSMutableString *body = [NSMutableString stringWithFormat:@"Hi all,\n\nHere's a quick recap of %@ (%@).\n\n", m[@"title"], [self whenLine]];
    if ([_summary[@"overview"] length]) [body appendFormat:@"%@\n\n", _summary[@"overview"]];
    if ([_summary[@"decisions"] count]) {
        [body appendString:@"Decisions\n"];
        for (NSDictionary *d in _summary[@"decisions"]) [body appendFormat:@"- %@\n", d[@"text"]];
        [body appendString:@"\n"];
    }
    if ([_summary[@"action_items"] count]) {
        [body appendString:@"Next steps\n"];
        [body appendString:BoloMarkdownToPlain(BoloActionChecklist(_summary))];
        [body appendString:@"\n"];
    }
    if (!_summary && _summaryPlain.length) [body appendFormat:@"%@\n\n", BoloMarkdownToPlain(_summaryPlain)];
    NSString *me = [_actions hubSettings][@"userName"];
    [body appendString:[me length] ? [@"Thanks,\n" stringByAppendingString:me] : @"Thanks"];
    [self openMailDraftWithSubject:[@"Recap: " stringByAppendingString:m[@"title"]] body:body];
}

- (void)emailRecap { [self writeRecapFresh:NO]; }
- (void)emailFreshRecap { [self writeRecapFresh:YES]; }

// Claude writes the email only when you ask. A saved one opens straight away.
- (void)writeRecapFresh:(BOOL)fresh {
    [self flushNotes];
    NSDictionary *m = [self current];
    if (!m || _writingRecap) return;
    if (!BoloMeetingTypeIsCoached(BoloMeetingTypeInDir(m[@"dir"], nil))) {
        NSAlert *a = [NSAlert new];
        a.messageText = @"Personal meetings don't get a recap";
        a.informativeText = @"Bolo keeps personal meetings out of anything it writes for other people.";
        [a addButtonWithTitle:@"OK"];
        [a beginSheetModalForWindow:self.window completionHandler:nil];
        return;
    }
    _writingRecap = YES;
    NSString *idle = _share.title;
    _share.title = @" Writing the recap...";
    __weak typeof(self) weakSelf = self;
    [_actions hubWriteRecapInDir:m[@"dir"] fresh:fresh completion:^(NSDictionary *recap, NSString *err) {
        NotetakerView *me = weakSelf;
        if (!me) return;
        me->_writingRecap = NO;
        me->_share.title = idle;
        if (recap) { [me openMailDraftWithSubject:recap[@"subject"] body:recap[@"body"]]; return; }
        NSAlert *a = [NSAlert new];
        a.messageText = @"Couldn't write the recap";
        a.informativeText = [err stringByAppendingString:@"\n\nBolo can open the simple version built from the notes instead."];
        [a addButtonWithTitle:@"Open simple version"]; [a addButtonWithTitle:@"Cancel"];
        [a beginSheetModalForWindow:me.window completionHandler:^(NSModalResponse r) {
            if (r == NSAlertFirstButtonReturn) [me emailTemplateRecap];
        }];
    }];
}

// Asks for one line of text in a sheet.
- (void)askText:(NSString *)title info:(NSString *)info value:(NSString *)value done:(void (^)(NSString *text))done {
    NSAlert *a = [NSAlert new];
    a.messageText = title; a.informativeText = info;
    [a addButtonWithTitle:@"Save"]; [a addButtonWithTitle:@"Cancel"];
    NSTextField *f = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 260, 24)];
    f.stringValue = value ?: @"";
    a.accessoryView = f;
    a.window.initialFirstResponder = f;
    [a beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse r) {
        if (r == NSAlertFirstButtonReturn) done([f.stringValue stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]]);
    }];
}

- (void)nameOthers {
    NSDictionary *m = [self current];
    if (!m) return;
    [self askText:@"Who was on the other side?" info:@"Bolo hears you as \u201cMe\u201d and everyone else as one voice. Give them a name and the transcript, copies and exports use it. Leave it empty to go back to \u201cOthers\u201d."
            value:[self othersName] done:^(NSString *text) {
        BoloSetMeetingInfo(m[@"dir"], @"othersName", text);
        [self loadContent];
        [self setFrameSize:self.frame.size];
    }];
}

#pragma mark Folders

- (NSArray<NSString *> *)folderNames {
    NSMutableOrderedSet *set = [NSMutableOrderedSet orderedSet];
    for (NSDictionary *m in _allMeetings ?: _meetings) if ([m[@"folder"] length]) [set addObject:m[@"folder"]];
    return [set.array sortedArrayUsingSelector:@selector(localizedCaseInsensitiveCompare:)];
}

- (void)rebuildFolderFilter {
    NSString *keep = _folderFilter.indexOfSelectedItem > 0 ? _folderFilter.titleOfSelectedItem : nil;
    [_folderFilter removeAllItems];
    [_folderFilter addItemWithTitle:@"All meetings"];
    for (NSString *f in [self folderNames]) [_folderFilter addItemWithTitle:f];
    if (keep && [_folderFilter itemWithTitle:keep]) [_folderFilter selectItemWithTitle:keep]; else [_folderFilter selectItemAtIndex:0];
}

- (void)folderFilterPicked { _selected = 0; [self reload]; }

- (void)folderPressed:(NSView *)from {
    NSDictionary *m = [self current];
    if (!m) return;
    NSMenu *menu = [NSMenu new];
    NSString *sugg = [m[@"folder"] length] ? @"" : m[@"suggestedFolder"];
    if ([sugg length]) {
        NSMenuItem *yes = [self item:[NSString stringWithFormat:@"Move to %@", sugg] action:@selector(moveToFolder:) in:menu];
        yes.representedObject = sugg;
        [self item:@"Don't suggest a folder" action:@selector(dismissSuggestedFolder) in:menu];
        [menu addItem:NSMenuItem.separatorItem];
    }
    for (NSString *f in [self folderNames]) {
        NSMenuItem *i = [self item:f action:@selector(moveToFolder:) in:menu];
        i.representedObject = f;
        i.state = [m[@"folder"] isEqualToString:f] ? NSControlStateValueOn : NSControlStateValueOff;
    }
    if (menu.numberOfItems) [menu addItem:NSMenuItem.separatorItem];
    [self item:@"New folder..." action:@selector(newFolder) in:menu];
    if ([m[@"folder"] length]) [self item:@"Remove from folder" action:@selector(removeFromFolder) in:menu];
    [menu popUpMenuPositioningItem:nil atLocation:NSMakePoint(0, NSHeight(from.bounds) + 4) inView:from];
}

- (void)moveToFolder:(NSMenuItem *)i {
    NSDictionary *m = [self current];
    if (!m) return;
    BoloSetMeetingInfo(m[@"dir"], @"folder", i.representedObject);
    BoloSetMeetingInfo(m[@"dir"], @"suggestedFolder", nil);
    [self reload];
}
- (void)dismissSuggestedFolder { NSDictionary *m = [self current]; if (m) { BoloSetMeetingInfo(m[@"dir"], @"suggestedFolder", nil); [self reload]; } }

// Claude proposes a folder for each unfiled meeting (the 40 most recent); you tick what to keep, then they move.
- (void)organisePressed {
    if (_organising) return;
    NSMutableArray *unfiled = [NSMutableArray array];
    NSArray *all = [(_allMeetings ?: _meetings) sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) { return [b[@"date"] compare:a[@"date"]]; }];
    for (NSDictionary *m in all) if (![m[@"folder"] length] && unfiled.count < 40) [unfiled addObject:m];
    if (!unfiled.count) { [self showOrganiseMessage:@"Every meeting is already in a folder." info:nil]; return; }
    _organising = YES;
    [self setFrameSize:self.frame.size];
    __weak typeof(self) weakSelf = self;
    [_actions hubOrganiseMeetings:unfiled folders:[self folderNames] completion:^(NSArray<NSDictionary *> *plan, NSString *error) {
        typeof(self) me = weakSelf;
        if (!me) return;
        me->_organising = NO;
        [me setFrameSize:me.frame.size];
        if (error) [me showOrganiseMessage:@"Couldn't sort your meetings" info:error];
        else if (!plan.count) [me showOrganiseMessage:@"No clear folders yet"
                                                 info:@"Claude couldn't tell which client, project or team these meetings belong to, so nothing was suggested."];
        else [me reviewFolderPlan:plan];
    }];
}

- (void)showOrganiseMessage:(NSString *)title info:(NSString *)info {
    NSAlert *a = [NSAlert new];
    a.messageText = title; a.informativeText = info ?: @"";
    [a addButtonWithTitle:@"OK"];
    [a beginSheetModalForWindow:self.window completionHandler:nil];
}

- (void)reviewFolderPlan:(NSArray<NSDictionary *> *)plan {
    CGFloat rowH = 24, w = 420, h = MIN(320, plan.count * rowH + 4);
    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, w, h)];
    scroll.hasVerticalScroller = plan.count * rowH > h; scroll.drawsBackground = NO;
    FlippedView *doc = [[FlippedView alloc] initWithFrame:NSMakeRect(0, 0, w, plan.count * rowH)];
    NSMutableArray<NSButton *> *boxes = [NSMutableArray array];
    [plan enumerateObjectsUsingBlock:^(NSDictionary *p, NSUInteger i, BOOL *stop) {
        NSButton *b = [NSButton checkboxWithTitle:[NSString stringWithFormat:@"%@: %@", p[@"folder"], p[@"title"]] target:nil action:nil];
        b.state = NSControlStateValueOn;
        b.lineBreakMode = NSLineBreakByTruncatingTail;
        b.frame = NSMakeRect(0, i * rowH, w - 16, rowH - 2);
        [doc addSubview:b];
        [boxes addObject:b];
    }];
    scroll.documentView = doc;
    NSAlert *a = [NSAlert new];
    a.messageText = plan.count == 1 ? @"Put 1 meeting in a folder?" : [NSString stringWithFormat:@"Put %lu meetings in folders?", (unsigned long)plan.count];
    a.informativeText = @"Untick any that look wrong. Meetings Claude wasn't sure about stay where they are.";
    a.accessoryView = scroll;
    [a addButtonWithTitle:@"Move them"]; [a addButtonWithTitle:@"Cancel"];
    [a beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse r) {
        if (r != NSAlertFirstButtonReturn) return;
        [plan enumerateObjectsUsingBlock:^(NSDictionary *p, NSUInteger i, BOOL *stop) {
            if (boxes[i].state != NSControlStateValueOn || ![p[@"dir"] length]) return;
            BoloSetMeetingInfo(p[@"dir"], @"folder", p[@"folder"]);
            BoloSetMeetingInfo(p[@"dir"], @"suggestedFolder", nil);
        }];
        [self reload];
    }];
}
- (void)removeFromFolder { NSDictionary *m = [self current]; if (m) { BoloSetMeetingInfo(m[@"dir"], @"folder", nil); [self reload]; } }
- (void)newFolder {
    NSDictionary *m = [self current];
    if (!m) return;
    [self askText:@"New folder" info:@"Folders group meetings, for example by client or project. Pick a folder above the list to see only its meetings."
            value:@"" done:^(NSString *text) {
        if (!text.length) return;
        BoloSetMeetingInfo(m[@"dir"], @"folder", text);
        [self reload];
    }];
}

#pragma mark Pop-out

static NSMutableArray *gMeetingWindows;

- (void)popOut {
    [self flushNotes];
    NSDictionary *m = [self current];
    if (!m) return;
    if (!gMeetingWindows) gMeetingWindows = [NSMutableArray array];
    NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 640, 720)
                                              styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable | NSWindowStyleMaskMiniaturizable
                                                backing:NSBackingStoreBuffered defer:NO];
    BoloCapturePrivacy(w);
    w.title = m[@"title"];
    w.releasedWhenClosed = NO;
    NSScrollView *sv = [[NSScrollView alloc] initWithFrame:w.contentView.bounds];
    sv.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    sv.hasVerticalScroller = YES;
    NSTextView *tv = [[NSTextView alloc] initWithFrame:sv.bounds];
    tv.editable = NO; tv.selectable = YES;
    tv.textContainerInset = NSMakeSize(28, 24);
    tv.autoresizingMask = NSViewWidthSizable;
    [tv.textStorage setAttributedString:StyledMarkdown([self markdownWithTranscript:NO], 14)];
    sv.documentView = tv;
    w.contentView = sv;
    [w center];
    [w makeKeyAndOrderFront:nil];
    [gMeetingWindows addObject:w];
    __block id token = [[NSNotificationCenter defaultCenter] addObserverForName:NSWindowWillCloseNotification object:w queue:nil usingBlock:^(NSNotification *n) {
        [gMeetingWindows removeObject:n.object];
        [[NSNotificationCenter defaultCenter] removeObserver:token];
    }];
}

#pragma mark Ask across meetings

- (void)askPressed {
    NSString *q = [_askField.stringValue stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (!q.length || _asking) return;
    NSArray *pool = _scope.indexOfSelectedItem == 1 && [self current] ? @[[self current]] : (_allMeetings ?: _meetings);
    if (!pool.count) { _question = q; _answer = nil; _askError = @"There are no meetings to search yet."; [self setFrameSize:self.frame.size]; return; }
    _question = q; _answer = nil; _askError = nil; _asking = YES;
    [self setFrameSize:self.frame.size];
    [_actions hubAsk:q meetings:pool completion:^(NSDictionary *result, NSString *error) {
        self->_asking = NO;
        self->_answer = result;
        self->_askError = result ? nil : (error ?: @"No answer came back.");
        [self setFrameSize:self.frame.size];
    }];
}

- (void)previewTab:(NSInteger)tab question:(NSString *)q answer:(NSDictionary *)a {
    for (NSUInteger i = 0; i < _meetings.count; i++)
        if ([[NSFileManager defaultManager] fileExistsAtPath:[_meetings[i][@"dir"] stringByAppendingPathComponent:@"summary.json"]]) {
            [self select:(NSInteger)i jumpTo:nil];
            break;
        }
    _tabs.selectedSegment = tab;
    [self loadContent];
    _question = q; _answer = a;
    if (tab == 0) [_openBullets addObject:@"s0b0"];
    [self setFrameSize:self.frame.size];
}

- (void)showDir:(NSString *)dir {
    for (NSUInteger i = 0; i < _meetings.count; i++)
        if ([_meetings[i][@"dir"] isEqualToString:dir]) { [self select:(NSInteger)i jumpTo:nil]; return; }
}

- (void)closeAnswer { _question = nil; _answer = nil; _askError = nil; [self setFrameSize:self.frame.size]; }

- (void)openSource:(NSDictionary *)src {
    for (NSUInteger i = 0; i < _meetings.count; i++)
        if ([_meetings[i][@"dir"] isEqualToString:src[@"dir"]]) { [self select:(NSInteger)i jumpTo:src[@"at"]]; return; }
}

- (CGFloat)layoutAnswerWidth:(CGFloat)w {
    for (NSView *v in [_answerBox.subviews copy]) [v removeFromSuperview];
    if (!_question) return 0;
    CGFloat pad = 20, inner = w - pad * 2, y = 16;
    __weak typeof(self) weakSelf = self;
    NSTextField *h = Text(@"", Sans(11.5, NSFontWeightSemibold), Muted());
    h.attributedStringValue = Caps(_asking ? @"Searching your meetings" : @"Answer");
    h.frame = NSMakeRect(pad, y, inner - 40, 16);
    BlockButton *x = [BlockButton withTitle:@"" image:Symbol(@"xmark", 11, Muted()) handler:^(BlockButton *b) { [weakSelf closeAnswer]; }];
    x.toolTip = @"Close";
    x.frame = NSMakeRect(w - pad - 18, y - 2, 20, 20);
    [_answerBox addSubview:h]; [_answerBox addSubview:x];
    y += 24;
    NSTextField *q = Wrap(_question, Sans(15.5, NSFontWeightSemibold), Ink());
    CGFloat qh = LabelHeight(q, inner);
    q.frame = NSMakeRect(pad, y, inner, qh);
    [_answerBox addSubview:q];
    y += qh + 10;
    if (_asking) {
        NSProgressIndicator *spin = [NSProgressIndicator new];
        spin.style = NSProgressIndicatorStyleSpinning;
        spin.controlSize = NSControlSizeSmall;
        spin.frame = NSMakeRect(pad, y, 16, 16);
        [spin startAnimation:nil];
        NSTextField *t = Text(@"Reading the relevant meetings with Claude. This takes a few seconds.", Sans(13.5, NSFontWeightRegular), Muted());
        t.frame = NSMakeRect(pad + 24, y - 1, inner - 24, 18);
        [_answerBox addSubview:spin]; [_answerBox addSubview:t];
        return y + 34;
    }
    if (_askError) {
        NSTextField *e = Wrap(_askError, Sans(14, NSFontWeightRegular), NSColor.systemRedColor);
        CGFloat eh = LabelHeight(e, inner);
        e.frame = NSMakeRect(pad, y, inner, eh);
        [_answerBox addSubview:e];
        return y + eh + 18;
    }
    // Long answers scroll inside the card so the meeting list stays on screen.
    NSTextField *a = Wrap(_answer[@"answer"], Sans(14.5, NSFontWeightRegular), Ink());
    CGFloat ah = LabelHeight(a, inner - 16);
    CGFloat shown = MIN(ah, 190);
    NSScrollView *as = [[NSScrollView alloc] initWithFrame:NSMakeRect(pad, y, inner, shown)];
    as.drawsBackground = NO; as.hasVerticalScroller = ah > shown; as.autohidesScrollers = YES;
    FlippedView *adoc = [[FlippedView alloc] initWithFrame:NSMakeRect(0, 0, inner - 16, ah)];
    a.frame = adoc.bounds;
    [adoc addSubview:a];
    as.documentView = adoc;
    [_answerBox addSubview:as];
    y += shown + 14;
    NSArray *sources = _answer[@"sources"];
    if (sources.count) {
        NSTextField *sh = Text(@"", Sans(11.5, NSFontWeightSemibold), Muted());
        sh.attributedStringValue = Caps(@"Sources");
        sh.frame = NSMakeRect(pad, y, inner, 16);
        [_answerBox addSubview:sh];
        y += 22;
        NSDateFormatter *f = [NSDateFormatter new]; f.dateFormat = @"d MMM";
        for (NSDictionary *src in sources) {
            NSString *label = [NSString stringWithFormat:@"%@  ·  %@  ·  %@", src[@"title"], [f stringFromDate:src[@"date"]], src[@"at"]];
            NSMutableAttributedString *t = [[NSMutableAttributedString alloc] initWithString:label
                                                                                  attributes:@{NSFontAttributeName: Sans(13, NSFontWeightMedium), NSForegroundColorAttributeName: Indigo()}];
            if ([src[@"quote"] length])
                [t appendAttributedString:[[NSAttributedString alloc] initWithString:[NSString stringWithFormat:@"    \"%@\"", src[@"quote"]]
                                                                          attributes:@{NSFontAttributeName: Sans(13, NSFontWeightRegular), NSForegroundColorAttributeName: Muted()}]];
            BlockButton *b = [BlockButton withTitle:@"" image:Symbol(@"text.magnifyingglass", 11, Indigo()) handler:^(BlockButton *x) { [weakSelf openSource:src]; }];
            b.attributedTitle = t;
            b.imagePosition = NSImageLeft;
            b.alignment = NSTextAlignmentLeft;
            ((NSButtonCell *)b.cell).lineBreakMode = NSLineBreakByTruncatingTail;
            b.toolTip = @"Open this meeting at that moment";
            b.frame = NSMakeRect(pad - 2, y, inner, 22);
            [_answerBox addSubview:b];
            y += 26;
        }
    }
    return y + 10;
}

#pragma mark Layout

- (void)setFrameSize:(NSSize)s {
    [super setFrameSize:s];
    CGFloat w = MIN(s.width - 88, kPageMax), pad = round((s.width - w) / 2), top = 24;
    _title.frame = NSMakeRect(pad, top, w, 44);
    CGFloat y = top + 58;
    _start.frame = NSMakeRect(pad, y, PrimaryWidth(_start), 30);
    _phone.frame = NSMakeRect(NSMaxX(_start.frame) + 10, y, _phone.hidden ? 0 : PrimaryWidth(_phone), 30);
    [_ask sizeToFit];
    _ask.frame = NSMakeRect((_phone.hidden ? NSMaxX(_start.frame) : NSMaxX(_phone.frame)) + 18, y + 5, _ask.frame.size.width, 20);
    _modelLabel.frame = NSMakeRect(NSMaxX(_ask.frame) + 24, y + 6, 92, 18);
    _model.frame = NSMakeRect(NSMaxX(_modelLabel.frame), y + 1, 200, 28);
    y += 46;
    if (!_bannerBox.hidden) {
        _bannerBox.frame = NSMakeRect(pad, y, w, 44);
        _banner.frame = NSMakeRect(16, 12, w - 32, 20);
        y += 56;
    }
    _askBox.frame = NSMakeRect(pad, y, w, 52);
    [[_askBox viewWithTag:77] setFrame:NSMakeRect(16, 17, 18, 18)];
    _askBtn.frame = NSMakeRect(w - 16 - 72, 11, 72, 30);
    _scope.frame = NSMakeRect(NSMinX(_askBtn.frame) - 10 - 140, 12, 140, 28);
    _askField.frame = NSMakeRect(42, 16, NSMinX(_scope.frame) - 52, 22);
    y += 52 + 12;
    CGFloat ah = [self layoutAnswerWidth:w];
    _answerBox.hidden = ah == 0;
    if (ah > 0) { _answerBox.frame = NSMakeRect(pad, y, w, ah); y += ah + 14; }

    BOOL has = _meetings.count > 0;
    _detailBox.hidden = !has;
    _listScroll.hidden = !has;
    _empty.hidden = YES;
    if (!_emptyState) {
        _emptyState = [[EmptyStateView alloc] initWithArt:@"empty-meetings" symbol:@"person.2.wave.2.fill" title:@"No meetings yet"
            body:@"When a call starts, Bolo asks whether to take notes. The summary, decisions and action items land here, and you can ask questions across every meeting."
            button:Primary(@"Start notes now", _start.target, _start.action)];
        [self addSubview:_emptyState];
    }
    _emptyState.hidden = has;
    if (!has) { [_emptyState layoutForWidth:MIN(w, 980)]; [_emptyState setFrameOrigin:NSMakePoint(pad, y + 6)]; }
    CGFloat listW = 280, h = MAX(260, s.height - y - 24);
    BOOL folders = [self folderNames].count > 0;
    _folderFilter.hidden = !has || !folders;
    _organise.hidden = !has;
    _organise.title = _organising ? @" Sorting your meetings..." : (folders ? @" Organise" : @" Organise into folders");
    _organise.enabled = !_organising;
    [_organise sizeToFit];
    CGFloat ow = _organise.frame.size.width + 12;
    _organise.frame = NSMakeRect(folders ? pad + listW - 12 - ow : pad, y + 2, ow, 24);
    if (!_folderFilter.hidden) _folderFilter.frame = NSMakeRect(pad, y, listW - 12 - ow - 8, 28);
    CGFloat ly = has ? 36 : 0;
    _listScroll.frame = NSMakeRect(pad, y + ly, listW, h - ly);
    CGFloat iy = 0;
    for (MeetingItem *it in _listDoc.subviews) { it.frame = NSMakeRect(0, iy, listW - 12, 90); iy += 96; }
    [_listDoc setFrameSize:NSMakeSize(listW - 4, MAX(iy, h - ly))];
    if (!has) return;

    CGFloat dx = pad + listW + 10, dw = s.width - dx - pad;
    _detailBox.frame = NSMakeRect(dx, y, dw, h);
    NSDictionary *m = [self current];
    NSDateFormatter *f = [NSDateFormatter new]; f.dateFormat = @"EEEE d MMMM, h:mm a";
    _detailTitle.stringValue = m[@"title"];
    _detailTitle.lineBreakMode = NSLineBreakByTruncatingTail;
    NSUInteger readMin = BoloReadMinutes(_summary ? BoloSummaryMarkdown(_summary) : _summaryPlain);
    NSString *readPart = readMin ? [NSString stringWithFormat:@"  ·  %lu min read", (unsigned long)readMin] : @"";
    _detailMeta.stringValue = _regenerating ? @"Writing new notes with Claude. This takes about 10 to 30 seconds."
                            : _regenError ? [@"Regenerate failed: " stringByAppendingString:_regenError]
                            : [NSString stringWithFormat:@"%@  ·  %@  ·  %@%@", [f stringFromDate:m[@"date"]], MeetingLength([m[@"seconds"] doubleValue]), m[@"app"], readPart];
    _detailMeta.textColor = _regenError ? NSColor.systemRedColor : Muted();
    _regen.enabled = !_regenerating && _transcript.length > 0;
    _regen.title = _regenerating ? @" Regenerating" : @" Regenerate";
    [self updateExpandAllTitle];
    // The title gets the full width so long meeting names aren't cut short; every action sits on the tabs row.
    // Newer / older / pop-out sit at the top right; the title takes the rest and can be renamed in place.
    CGFloat hx = dw - 18;
    for (BlockButton *b in @[_popout, _next, _prev]) { hx -= 28; b.frame = NSMakeRect(hx, 22, 28, 26); }
    _prev.enabled = _selected > 0;
    _next.enabled = _selected + 1 < (NSInteger)_meetings.count;
    if (_detailTitle.currentEditor == nil) _detailTitle.stringValue = m[@"title"];
    _detailTitle.frame = NSMakeRect(22, 20, hx - 30, 32);
    _detailTitle.toolTip = @"Click to rename";
    NSString *fname = m[@"folder"];
    NSString *sugg = [fname length] ? @"" : m[@"suggestedFolder"];
    _folderChip.title = [fname length] ? [@" " stringByAppendingString:fname]
                      : [sugg length] ? [NSString stringWithFormat:@" Move to %@?", sugg] : @" Add folder";
    _folderChip.contentTintColor = [sugg length] ? Ink() : Muted();
    [_folderChip sizeToFit];
    _folderChip.frame = NSMakeRect(20, 52, _folderChip.frame.size.width + 12, 22);
    _detailMeta.frame = NSMakeRect(NSMaxX(_folderChip.frame) + 8, 54, dw - NSMaxX(_folderChip.frame) - 32, 18);
    [_tabs sizeToFit];
    _tabs.frame = NSMakeRect(24, 84, _tabs.frame.size.width, 26);
    // Labels when they fit; when the panel is narrow, icons only (each has a tooltip) so nothing overlaps the tabs.
    for (int pass = 0; pass < 2; pass++) {
        BOOL iconsOnly = pass == 1;
        _regen.title = iconsOnly ? @"" : (_regenerating ? @" Regenerating" : @" Regenerate");
        if (iconsOnly) _expandAll.title = @"";
        _regen.imagePosition = iconsOnly ? NSImageOnly : NSImageLeft;
        _expandAll.imagePosition = iconsOnly ? NSImageOnly : NSImageLeft;
        _expandAll.toolTip = [_expandAll.title length] ? nil : @"Expand or collapse every section";
        CGFloat bx = dw - 20;
        _share.title = iconsOnly ? @"" : @" Share";
        _share.imagePosition = iconsOnly ? NSImageOnly : NSImageLeft;
        _fold.title = iconsOnly ? @"" : @" Fold into summary";
        _fold.imagePosition = iconsOnly ? NSImageOnly : NSImageLeft;
        _fold.enabled = !_regenerating && _transcript.length > 0;
        for (BlockButton *b in @[_more, _share, _copy, _search, _fold, _expandAll]) {
            if (b.hidden) continue;
            [b sizeToFit];
            CGFloat bw = b.frame.size.width + 12;
            bx -= bw;
            b.frame = NSMakeRect(bx, 85, bw, 24);
            bx -= 4;
        }
        if (bx >= NSMaxX(_tabs.frame) + 12) break;
    }
    _contentScroll.frame = NSMakeRect(24, 126, dw - 40, h - 140);
    [self layoutContent];
}

@end

#pragma mark - Coach page

static NSDictionary *LoadJSONFile(NSString *path) {
    NSData *d = [NSData dataWithContentsOfFile:path];
    id j = d ? [NSJSONSerialization JSONObjectWithData:d options:0 error:nil] : nil;
    return [j isKindOfClass:[NSDictionary class]] ? j : nil;
}

static NSString *SkillLabel(NSString *key) {
    for (NSArray *s in BoloCoachSkills()) if ([s[0] isEqualToString:key]) return s[1];
    return key ?: @"";
}

@interface CoachView : FlippedView
- (instancetype)initWithActions:(id<BoloHubActions>)actions;
- (void)reload;
- (void)selectIndex:(NSInteger)idx;
- (void)showDir:(NSString *)dir;
- (void)setTab:(NSInteger)tab;   // 0 = You (profile and path), 1 = Coaching (meetings)
@property (nonatomic, copy) void (^onPractise)(NSDictionary *rep);   // send a line to the Voice gym
@property (nonatomic, copy) void (^onOpenGymPath)(void);            // the path tab of the Voice gym
- (void)pickSkill:(NSString *)key;   // show only that scorecard skill's rewrites (again to show all)
@end

@implementation CoachView {
    __weak id<BoloHubActions> _actions;
    NSScrollView *_scroll;
    FlippedView *_doc;
    NSArray<NSDictionary *> *_meetings;
    NSInteger _selected;
    NSDictionary *_report, *_path;
    NSString *_coachingDir, *_error;
    NSInteger _tab;              // 0 = You (profile and path), 1 = Meetings
    NSString *_skillFilter;      // the scorecard skill picked, so only its rewrites show; nil shows all
    NSString *_findingSkill, *_findError;
}

- (instancetype)initWithActions:(id<BoloHubActions>)actions {
    if ((self = [super initWithFrame:NSZeroRect])) {
        _actions = actions;
        _scroll = [NSScrollView new];
        _scroll.drawsBackground = NO; _scroll.hasVerticalScroller = YES; _scroll.autohidesScrollers = YES;
        _doc = [FlippedView new];
        _scroll.documentView = _doc;
        [self addSubview:_scroll];
    }
    return self;
}

- (NSDictionary *)current { return _meetings.count ? _meetings[(NSUInteger)_selected] : nil; }

- (void)reload {
    NSString *keep = [self current][@"dir"];
    NSMutableArray *list = [NSMutableArray array];
    for (NSDictionary *m in ScanMeetingFolder([_actions hubNotesFolder])) {
        NSMutableDictionary *x = [m mutableCopy];
        x[@"type"] = BoloMeetingTypeInDir(m[@"dir"], m[@"app"]);
        [list addObject:x];
    }
    _meetings = list;
    _selected = 0;
    for (NSUInteger i = 0; i < _meetings.count; i++) if ([_meetings[i][@"dir"] isEqualToString:keep]) _selected = (NSInteger)i;
    [self loadReport];
    [self rebuild];
}

- (void)loadReport {
    NSDictionary *m = [self current];
    _report = m ? LoadJSONFile([m[@"dir"] stringByAppendingPathComponent:@"coach.json"]) : nil;
}

- (void)setTab:(NSInteger)tab { _tab = tab; }

- (void)showDir:(NSString *)dir {
    [self reload];
    for (NSUInteger i = 0; i < _meetings.count; i++) if ([_meetings[i][@"dir"] isEqualToString:dir]) { [self selectIndex:(NSInteger)i]; return; }
}

- (void)selectIndex:(NSInteger)idx {
    if (idx < 0 || idx >= (NSInteger)_meetings.count) return;
    _tab = 1;
    _selected = idx;
    _error = nil;
    _skillFilter = nil; _findError = nil;
    [self loadReport];
    [self rebuild];
    [_scroll.contentView scrollToPoint:NSZeroPoint];
}

- (void)setFrameSize:(NSSize)s {
    [super setFrameSize:s];
    _scroll.frame = self.bounds;
    [self rebuild];
}

#pragma mark Actions

- (void)modelPicked:(NSPopUpButton *)p {
    NSString *engine = [_actions hubSettings][@"aiEngine"] ?: @"claude", *v = p.selectedItem.representedObject ?: @"";
    // Codex and Ollama use one model for everything, so the coaching menu changes the same setting.
    if ([engine isEqualToString:@"codex"]) [_actions hubSetSetting:@"codexModel" value:v];
    else if ([engine isEqualToString:@"ollama"]) [_actions hubSetSetting:@"ollamaModel" value:v];
    else [_actions hubSetCoachModel:v];
}

- (void)typePicked:(NSPopUpButton *)p {
    NSDictionary *m = [self current];
    if (!m) return;
    BoloSetMeetingTypeInDir(m[@"dir"], p.selectedItem.representedObject);
    [self reload];
}

- (void)coachPressed {
    NSDictionary *m = [self current];
    if (!m || _coachingDir) return;
    _coachingDir = m[@"dir"];
    _error = nil;
    [self rebuild];
    __weak typeof(self) weakSelf = self;
    [_actions hubCoachMeetingInDir:m[@"dir"] completion:^(NSString *err) {
        CoachView *me = weakSelf;
        if (!me) return;
        me->_coachingDir = nil;
        me->_error = err;
        [me reload];
    }];
}

- (void)pickSkill:(NSString *)key {
    _skillFilter = [_skillFilter isEqualToString:key] ? nil : key;
    _findError = nil;
    [self rebuild];
}

- (void)findMomentsPressed {
    NSDictionary *m = [self current];
    NSString *skill = _skillFilter;
    if (!m || !skill || _findingSkill) return;
    _findingSkill = skill; _findError = nil;
    [self rebuild];
    __weak typeof(self) weakSelf = self;
    [_actions hubFindMomentsForSkill:skill inDir:m[@"dir"] completion:^(NSString *err) {
        CoachView *me = weakSelf;
        if (!me) return;
        me->_findingSkill = nil;
        me->_findError = err;
        [me loadReport];
        [me rebuild];
    }];
}

- (void)copyPressed {
    if (_report) [_actions hubCopyText:BoloCoachMarkdown(_report)];
}

#pragma mark Building

// Selectable so any line can be copied.
static NSTextField *Para(NSString *s, NSFont *font, NSColor *color) {
    NSTextField *t = [NSTextField wrappingLabelWithString:s ?: @""];
    t.font = font; t.textColor = color; t.selectable = YES;
    return t;
}

// The script with its delivery marks drawn in: a bar for each beat or pause, key words underlined, a line highlighted.
// With results (tokens carrying "hit"), each bar turns green or red and shows how long the silence was.
static NSAttributedString *CueText(NSArray<NSDictionary *> *tokens, NSFont *font, NSColor *ink) {
    NSMutableAttributedString *a = [NSMutableAttributedString new];
    NSFont *bold = [[NSFontManager sharedFontManager] convertFont:font toHaveTrait:NSBoldFontMask] ?: font;
    NSDictionary *plain = @{NSFontAttributeName: font, NSForegroundColorAttributeName: ink};
    NSDictionary *(^barStyle)(NSDictionary *) = ^NSDictionary *(NSDictionary *tok) {
        NSColor *c = tok[@"hit"] ? ([tok[@"hit"] boolValue] ? GoodInk() : NSColor.systemRedColor) : Indigo();
        return @{NSFontAttributeName: bold, NSForegroundColorAttributeName: c};
    };
    NSString *(^barText)(NSDictionary *) = ^NSString *(NSDictionary *tok) {
        return tok[@"silence"] ? [NSString stringWithFormat:@"\u2016 %.1fs", [tok[@"silence"] doubleValue]] : @"\u2016";
    };
    for (NSUInteger i = 0; i < tokens.count; i++) {
        NSDictionary *tok = tokens[i];
        NSString *mark = tok[@"mark"];
        if (i) [a appendAttributedString:[[NSAttributedString alloc] initWithString:@" " attributes:plain]];
        if ([mark isEqualToString:@"beat"]) {
            [a appendAttributedString:[[NSAttributedString alloc] initWithString:barText(tok) attributes:barStyle(tok)]];
            [a appendAttributedString:[[NSAttributedString alloc] initWithString:@" " attributes:plain]];
        }
        NSMutableDictionary *st = [plain mutableCopy];
        if ([mark isEqualToString:@"stress"]) { st[NSFontAttributeName] = bold; st[NSUnderlineStyleAttributeName] = @(NSUnderlineStyleThick); st[NSUnderlineColorAttributeName] = SaffronC(1); }
        if ([mark isEqualToString:@"line"]) st[NSBackgroundColorAttributeName] = SaffronC(0.35);
        [a appendAttributedString:[[NSAttributedString alloc] initWithString:tok[@"t"] attributes:st]];
        if ([mark isEqualToString:@"pause"]) {
            [a appendAttributedString:[[NSAttributedString alloc] initWithString:@" " attributes:plain]];
            [a appendAttributedString:[[NSAttributedString alloc] initWithString:barText(tok) attributes:barStyle(tok)]];
        }
    }
    return a;
}

// The cell's own measurement matches how the field wraps; measuring the bare string cut off last lines.
static CGFloat FieldHeight(NSTextField *t, CGFloat w) {
    t.preferredMaxLayoutWidth = w;
    return ceil([t.cell cellSizeForBounds:NSMakeRect(0, 0, w, CGFLOAT_MAX)].height);
}

- (CGFloat)put:(NSView *)v in:(NSView *)parent x:(CGFloat)x y:(CGFloat)y w:(CGFloat)w {
    CGFloat h = [v isKindOfClass:[NSTextField class]] ? FieldHeight((NSTextField *)v, w) : v.frame.size.height;
    v.frame = NSMakeRect(x, y, w, h);
    [parent addSubview:v];
    return y + h;
}

- (void)rebuild {
    for (NSView *v in [_doc.subviews copy]) [v removeFromSuperview];
    CGFloat W = MAX(640, _scroll.contentSize.width), w = MIN(W - 88, kPageMax), pad = round((W - w) / 2), y = 24;

    [self put:Text(_tab == 0 ? @"You" : @"Coaching", Display(34), Ink()) in:_doc x:pad y:y w:300];
    NSPopUpButton *model = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    model.font = Sans(12.5, NSFontWeightRegular);
    FillEngineModels(model, [_actions hubSettings], [_actions hubCoachModel]);
    model.target = self; model.action = @selector(modelPicked:);
    model.frame = NSMakeRect(pad + w - 200, y + 10, 200, 28);
    [_doc addSubview:model];
    NSTextField *ml = Text(@"Coaching by", Sans(13, NSFontWeightRegular), Muted());
    ml.alignment = NSTextAlignmentRight;
    ml.frame = NSMakeRect(NSMinX(model.frame) - 104, y + 15, 98, 18);
    [_doc addSubview:ml];
    y += 48;
    y = [self put:Para(_tab == 0 ? @"Your skills and coaching path, built from your meetings. Personal calls are never coached."
                                 : @"Every meeting you lead, join or listen to, coached. Personal calls keep their notes and are never coached.",
                       Sans(14, NSFontWeightRegular), Muted())
               in:_doc x:pad y:y w:w] + 22;

    _path = BoloAdvanceCoachPath(BoloLoadCoachHistory([_actions hubNotesFolder]), [NSDate date]);
    if (_tab == 0) {
        y = [self buildYouHeaderAtY:y x:pad w:w] + 16;
        y = [self buildUnlockAtY:y x:pad w:w];
        y = [self buildProfileAtY:y x:pad w:w] + 16;
        y = [self buildPathAtY:y x:pad w:w] + 16;
        y = [self buildMilestonesAtY:y x:pad w:w] + 16;
        y += 24;
        [_doc setFrameSize:NSMakeSize(W, MAX(y, _scroll.contentSize.height))];
        return;
    }

    if (!_meetings.count) {
        EmptyStateView *es = [[EmptyStateView alloc] initWithArt:@"empty-coach" symbol:@"chart.bar.fill" title:@"Nothing to coach yet"
            body:@"After your next call with notes, Bolo scores how you came across on eight skills and picks out the lines worth saying differently, with a better version of each."
            button:nil];
        CGFloat eh = [es layoutForWidth:MIN(w, 980)];
        [es setFrameOrigin:NSMakePoint(pad, y)];
        [_doc addSubview:es];
        [_doc setFrameSize:NSMakeSize(W, MAX(y + eh + 40, _scroll.contentSize.height))];
        return;
    }
    CGFloat listW = 260, top = y;
    CGFloat ly = [self buildListAtY:top x:pad w:listW];
    CGFloat ry = [self buildReportAtY:top x:pad + listW + 14 w:w - listW - 14];
    [_doc setFrameSize:NSMakeSize(W, MAX(MAX(ly, ry) + 40, _scroll.contentSize.height))];
}

#pragma mark You: header, milestones, settings

- (NSDictionary *)gameNow {
    NSDictionary *settings = [_actions hubGymSettings];
    NSArray *history = BoloLoadCoachHistory([_actions hubNotesFolder]);
    return BoloGymGame(BoloLoadGymLog(nil), history, settings[@"path"], [_path[@"focus"] valueForKey:@"skill"] ?: @[],
                       [settings[@"goal"] unsignedIntegerValue], [NSDate date]);
}

// When your first meetings unlock a path, say so here until you've opened it in the gym.
- (CGFloat)buildUnlockAtY:(CGFloat)y0 x:(CGFloat)x w:(CGFloat)w {
    NSDictionary *u = [_actions hubPathUnlocks];
    NSString *rec = u[@"recommended"];
    if (![rec length]) return y0;
    NSDictionary *path = nil;
    for (NSDictionary *p in BoloGymPaths()) if ([p[@"id"] isEqualToString:rec]) path = p;
    if (!path) return y0;
    BOOL started = [[_actions hubGymSettings][@"path"] isEqualToString:rec] || [BoloGymPathState(rec, BoloLoadGymLog(nil))[@"done"] integerValue] > 0;
    if (started) return y0;
    FlippedView *card = [FlippedView new];
    card.fill = Card(); card.border = SaffronC(0.9); card.radius = 22;
    [_doc addSubview:card];
    CGFloat in = 24, artW = w >= 760 ? 220 : 0, cw = w - in * 2 - (artW ? artW + 20 : 0), y = 22;
    if (artW) {
        IllustrationView *art = [IllustrationView new];
        art.art = [@"path-" stringByAppendingString:rec];
        art.symbol = path[@"symbol"] ?: @"sparkles";
        art.tint = CoolTint();
        art.frame = NSMakeRect(w - in - artW, 18, artW, round(artW * 0.56));
        [card addSubview:art];
    }
    [self put:Text(@"Your meetings unlocked a path", Sans(12.5, NSFontWeightSemibold), Indigo()) in:card x:in y:y w:cw];
    y += 22;
    y = [self put:Text(path[@"name"], Display(24), Ink()) in:card x:in y:y w:cw] + 6;
    NSDictionary *why = u[@"reason"];
    NSString *line = [why[@"skill"] length]
        ? [NSString stringWithFormat:@"Across your first %@ coached meetings, your lowest score was %@ (%@ of 10). This path works on exactly that.",
           why[@"meetings"], [SkillLabel(why[@"skill"]) lowercaseString], why[@"score"]]
        : path[@"blurb"];
    y = [self put:Para(line, Sans(14, NSFontWeightRegular), Muted()) in:card x:in y:y w:cw] + 16;
    NSButton *go = Primary(@"Start this path", self, @selector(openUnlockedPath:));
    go.identifier = rec;
    go.toolTip = @"Switches your Voice gym path. Progress on your current path is kept.";
    go.frame = NSMakeRect(in, y, PrimaryWidth(go), 38);
    [card addSubview:go];
    y += 38 + 22;
    if (artW) y = MAX(y, 18 + round(artW * 0.56) + 18);
    card.frame = NSMakeRect(x, y0, w, y);
    return y0 + y + 16;
}

- (void)openUnlockedPath:(NSButton *)b {
    [_actions hubSetGymPath:b.identifier];
    if (self.onOpenGymPath) self.onOpenGymPath();
}

- (CGFloat)buildYouHeaderAtY:(CGFloat)y0 x:(CGFloat)x w:(CGFloat)w {
    NSDictionary *g = [self gameNow];
    FlippedView *card = [FlippedView new];
    card.fill = Card(); card.border = CardEdge(); card.radius = 22;
    [_doc addSubview:card];
    NSString *first = [[NSFullUserName() componentsSeparatedByString:@" "] firstObject];
    if (!first.length) first = @"You";
    FlippedView *av = [FlippedView new];
    av.fill = Dyn(RGB(0.059, 0.106, 0.176), SaffronC(1)); av.radius = 22;
    av.frame = NSMakeRect(24, 22, 68, 68);
    NSTextField *ini = Text([first substringToIndex:1], Display(30), Dyn(NSColor.whiteColor, OnAccent()));
    ini.alignment = NSTextAlignmentCenter;
    ini.frame = NSMakeRect(0, 15, 68, 38);
    [av addSubview:ini];
    [card addSubview:av];
    NSTextField *nm = Text(first, Display(28), Ink());
    nm.frame = NSMakeRect(108, 24, 300, 34);
    [card addSubview:nm];
    NSDate *since = nil;
    NSISO8601DateFormatter *iso = [NSISO8601DateFormatter new];
    for (NSDictionary *e in BoloLoadGymLog(nil)) {
        id d = e[@"date"];
        NSDate *when = [d isKindOfClass:[NSDate class]] ? d : [d isKindOfClass:[NSString class]] ? [iso dateFromString:d] : nil;
        if (when && (!since || [when compare:since] == NSOrderedAscending)) since = when;
    }
    NSDateFormatter *df = [NSDateFormatter new]; df.dateFormat = @"d MMM";
    NSString *pathName = @"";
    for (NSDictionary *p in BoloGymPaths()) if ([p[@"id"] isEqualToString:[_actions hubGymSettings][@"path"]]) pathName = p[@"name"];
    NSString *sub = since ? [NSString stringWithFormat:@"Practising since %@%@", [df stringFromDate:since], pathName.length ? [NSString stringWithFormat:@" · %@ path", pathName] : @""]
                          : @"No practice yet. The Voice gym is where it starts.";
    NSTextField *st = Text(sub, Sans(13.5, NSFontWeightRegular), Muted());
    st.lineBreakMode = NSLineBreakByTruncatingTail;
    st.frame = NSMakeRect(108, 60, MAX(120, w - 108 - 350), 18);
    [card addSubview:st];
    NSUInteger streak = [g[@"streak"] unsignedIntegerValue];
    NSArray *stats = @[@[[NSString stringWithFormat:@"%lu", (unsigned long)streak], @"day streak", WarnTint()],
                       @[g[@"league"] ?: @"Bronze", @"league", Track()],
                       @[[NSString stringWithFormat:@"%@", g[@"xpToday"]], [NSString stringWithFormat:@"of %@ XP today", g[@"goal"]], CoolTint()]];
    CGFloat sx = w - 24 - 3 * 100 - 16;
    for (NSUInteger i = 0; i < stats.count; i++) {
        FlippedView *b = [FlippedView new]; b.fill = stats[i][2]; b.radius = 16;
        b.frame = NSMakeRect(sx + i * 108, 22, 100, 68);
        NSTextField *v = Text(stats[i][0], Display(20), Ink()); v.alignment = NSTextAlignmentCenter; v.frame = NSMakeRect(4, 12, 92, 26);
        NSTextField *l = Text(stats[i][1], Sans(11, NSFontWeightRegular), Muted()); l.alignment = NSTextAlignmentCenter; l.frame = NSMakeRect(4, 40, 92, 15);
        [b addSubview:v]; [b addSubview:l];
        [card addSubview:b];
    }
    card.frame = NSMakeRect(x, y0, w, 112);
    return y0 + 112;
}

- (CGFloat)buildMilestonesAtY:(CGFloat)y0 x:(CGFloat)x w:(CGFloat)w {
    NSUInteger streak = [[self gameNow][@"streak"] unsignedIntegerValue];
    FlippedView *card = [FlippedView new];
    card.fill = Card(); card.border = CardEdge(); card.radius = 22;
    [_doc addSubview:card];
    CGFloat in = 24, cw = w - in * 2, y = 20;
    [self put:Text(@"Streak milestones", Display(21), Ink()) in:card x:in y:y w:cw];
    y += 40;
    NSArray *marks = @[@7, @30, @100, @365];
    CGFloat gap = 12, tw = (cw - gap * 3) / 4;
    for (NSUInteger i = 0; i < marks.count; i++) {
        NSUInteger m = [marks[i] unsignedIntegerValue];
        BOOL reached = streak >= m, next = !reached && (i == 0 || streak >= [marks[i - 1] unsignedIntegerValue]);
        FlippedView *t = [FlippedView new];
        t.fill = reached ? GoodTint() : next ? WarnTint() : Soft(); t.radius = 16;
        t.frame = NSMakeRect(in + i * (tw + gap), y, tw, 86);
        NSTextField *v = Text([NSString stringWithFormat:@"%lu", (unsigned long)m], Display(30), reached ? GoodInk() : next ? WarnInk() : Faint());
        v.frame = NSMakeRect(16, 12, tw - 32, 36);
        NSString *what = reached ? @"days. Reached" : next ? [NSString stringWithFormat:@"days. %lu to go%@", (unsigned long)(m - streak), m == 7 ? @", and a streak freeze" : @""] : @"days";
        NSTextField *l = Text(what, Sans(12.5, NSFontWeightRegular), Muted());
        l.lineBreakMode = NSLineBreakByTruncatingTail;
        l.frame = NSMakeRect(16, 52, tw - 24, 18);
        [t addSubview:v]; [t addSubview:l];
        [card addSubview:t];
    }
    y += 86 + 20;
    card.frame = NSMakeRect(x, y0, w, y);
    return y0 + y;
}

- (CGFloat)buildProfileAtY:(CGFloat)y0 x:(CGFloat)x w:(CGFloat)w {
    NSMutableArray *reports = [NSMutableArray array];
    for (NSDictionary *m in _meetings) {
        if (!BoloMeetingTypeIsCoached(m[@"type"])) continue;
        NSDictionary *r = LoadJSONFile([m[@"dir"] stringByAppendingPathComponent:@"coach.json"]);
        if (r) [reports addObject:r];
    }
    NSDictionary *p = BoloCoachProfile(reports);
    NSUInteger n = [p[@"meetings"] unsignedIntegerValue];
    NSArray *focus = [_path[@"focus"] valueForKey:@"skill"] ?: @[];
    FlippedView *card = [FlippedView new];
    card.fill = Card(); card.border = CardEdge(); card.radius = 22;
    [_doc addSubview:card];
    CGFloat in = 24, cw = w - in * 2, y = 20;
    [self put:Text(@"Your profile", Display(21), Ink()) in:card x:in y:y w:260];
    NSString *status = n == 0 ? @"No coached meetings yet"
                     : n < 3 ? [NSString stringWithFormat:@"Baseline: %lu of 3 meetings", (unsigned long)n]
                             : [NSString stringWithFormat:@"Across %lu meetings", (unsigned long)n];
    NSTextField *st = Text(status, Sans(13, NSFontWeightMedium), Muted());
    st.alignment = NSTextAlignmentRight;
    st.frame = NSMakeRect(in + cw - 260, y + 6, 260, 18);
    [card addSubview:st];
    y += 36;
    NSString *line;
    if (n == 0) line = @"Each meeting you coach scores the eight skills below. After three, Bolo sets your baseline and picks two skills to focus on.";
    else if (!focus.count) line = @"Averages across your coached meetings. Your two focus skills are picked once the baseline is set.";
    else line = @"Averages across your coached meetings. Your focus skills are in saffron; your path below tracks them.";
    y = [self put:Para(line, Sans(14, NSFontWeightRegular), Ink()) in:card x:in y:y w:cw] + 16;

    NSArray *skills = BoloCoachSkills();
    CGFloat gap = 36, colW = (cw - gap) / 2, rowH = 46;
    for (NSUInteger i = 0; i < skills.count; i++) {
        NSString *key = skills[i][0];
        CGFloat cx = in + (i % 2) * (colW + gap), cy = y + (i / 2) * rowH;
        NSNumber *score = p[@"scores"][key];
        BOOL isFocus = [focus containsObject:key];
        NSTextField *label = Text(skills[i][1], Sans(13.5, isFocus ? NSFontWeightSemibold : NSFontWeightMedium), Ink());
        label.frame = NSMakeRect(cx, cy, colW - 120, 18);
        [card addSubview:label];
        NSString *right = score ? [NSString stringWithFormat:@"%.1f", score.doubleValue]
                        : @"Not scored yet";
        NSTextField *val = Text(right, score ? Sans(13.5, NSFontWeightSemibold) : Sans(12, NSFontWeightRegular), score ? Ink() : Muted());
        val.alignment = NSTextAlignmentRight;
        val.frame = NSMakeRect(cx + colW - 150, cy + 1, 150, 18);
        [card addSubview:val];
        FlippedView *track = [FlippedView new];
        track.fill = Track(); track.radius = 3;
        track.frame = NSMakeRect(cx, cy + 24, colW, 6);
        [card addSubview:track];
        if (score) {
            FlippedView *bar = [FlippedView new];
            bar.fill = isFocus ? SaffronC(1) : Indigo(); bar.radius = 3;
            bar.frame = NSMakeRect(0, 0, MAX(6, colW * score.doubleValue / 10), 6);
            [track addSubview:bar];
        }
    }
    y += ((skills.count + 1) / 2) * rowH + 6;
    card.frame = NSMakeRect(x, y0, w, y);
    return y0 + y;
}

static NSString *ShortDate(NSDate *d) {
    NSDateFormatter *f = [NSDateFormatter new]; f.dateFormat = @"d MMM";
    return [f stringFromDate:d];
}

// Dots: filled for each meeting in the current run at the graduation score.
- (NSView *)streakDots:(NSUInteger)filled of:(NSUInteger)total {
    FlippedView *v = [FlippedView new];
    v.frame = NSMakeRect(0, 0, total * 16, 10);
    for (NSUInteger i = 0; i < total; i++) {
        FlippedView *d = [FlippedView new];
        d.radius = 5;
        d.fill = i < filled ? SaffronC(1) : nil;
        d.border = i < filled ? nil : Faint();
        d.frame = NSMakeRect(i * 16, 0, 10, 10);
        [v addSubview:d];
    }
    return v;
}

- (CGFloat)buildPathAtY:(CGFloat)y0 x:(CGFloat)x w:(CGFloat)w {
    NSDictionary *p = _path;
    FlippedView *card = [FlippedView new];
    card.fill = Card(); card.border = CardEdge(); card.radius = 22;
    [_doc addSubview:card];
    CGFloat in = 24, cw = w - in * 2, y = 20;
    [self put:Text(@"Your path", Display(21), Ink()) in:card x:in y:y w:260];
    NSUInteger coached = [p[@"coached"] unsignedIntegerValue], needed = [p[@"baselineNeeded"] unsignedIntegerValue];
    BOOL baseline = [p[@"stage"] isEqualToString:@"baseline"];
    NSTextField *st = Text(baseline ? @"Setting your baseline" : ![p[@"graduated"] count] ? @"No skills graduated yet"
                           : [NSString stringWithFormat:@"%lu skill%@ graduated", (unsigned long)[p[@"graduated"] count], [p[@"graduated"] count] == 1 ? @"" : @"s"],
                           Sans(13, NSFontWeightMedium), Muted());
    st.alignment = NSTextAlignmentRight;
    st.frame = NSMakeRect(in + cw - 260, y + 6, 260, 18);
    [card addSubview:st];
    y += 38;

    if (baseline) {
        NSUInteger left = needed - MIN(needed, coached);
        y = [self put:Para([NSString stringWithFormat:@"Coach %lu more meeting%@ to set your baseline. Then Bolo picks your two weakest skills, and keeps you on them "
                            @"until each one scores %.0f or more in %lu meetings in a row. Personal calls and webinars don't count.",
                            (unsigned long)left, left == 1 ? @"" : @"s", [p[@"graduateScore"] doubleValue], (unsigned long)needed],
                           Sans(14, NSFontWeightRegular), Ink()) in:card x:in y:y w:cw] + 10;
        NSView *dots = [self streakDots:coached of:needed];
        [dots setFrameOrigin:NSMakePoint(in, y)];
        [card addSubview:dots];
        y += 26;
    } else {
        NSArray *focus = p[@"focus"];
        CGFloat gap = 16, colW = focus.count > 1 ? (cw - gap) / 2 : cw, rowBottom = y;
        for (NSUInteger i = 0; i < focus.count; i++) {
            NSDictionary *f = focus[i];
            CGFloat cx = in + i * (colW + gap), cy = y;
            FlippedView *box = [FlippedView new];
            box.fill = SaffronC(0.10); box.radius = 12;
            [card addSubview:box];
            CGFloat bx = 16, bw = colW - 32, by = 14;
            by = [self put:Text(SkillLabel(f[@"skill"]), Sans(15, NSFontWeightSemibold), Ink()) in:box x:bx y:by w:bw] + 2;
            NSUInteger days = [f[@"days"] unsignedIntegerValue];
            NSString *meta = [NSString stringWithFormat:@"Focus since %@ (%@)  ·  started at %@, latest %@",
                              ShortDate(f[@"since"]), days == 0 ? @"today" : days == 1 ? @"1 day" : [NSString stringWithFormat:@"%lu days", (unsigned long)days],
                              f[@"startScore"], f[@"latest"]];
            by = [self put:Para(meta, Sans(12.5, NSFontWeightRegular), Muted()) in:box x:bx y:by w:bw] + 10;
            NSView *dots = [self streakDots:[f[@"streak"] unsignedIntegerValue] of:[f[@"needed"] unsignedIntegerValue]];
            [dots setFrameOrigin:NSMakePoint(bx, by + 3)];
            [box addSubview:dots];
            NSTextField *sl = Text([NSString stringWithFormat:@"%@ of %@ in a row at %.0f+ to graduate", f[@"streak"], f[@"needed"], [p[@"graduateScore"] doubleValue]],
                                   Sans(12.5, NSFontWeightMedium), Ink());
            sl.frame = NSMakeRect(bx + 56, by, bw - 56, 18);
            [box addSubview:sl];
            by += 28;
            by = [self put:Para([@"Cue: " stringByAppendingString:BoloSkillCue(f[@"skill"])], Sans(13, NSFontWeightRegular), Ink()) in:box x:bx y:by w:bw] + 14;
            box.frame = NSMakeRect(cx, cy, colW, by);
            rowBottom = MAX(rowBottom, cy + by);
        }
        for (NSView *b in card.subviews) if ([b isKindOfClass:[FlippedView class]] && NSMinY(b.frame) == y) [b setFrameSize:NSMakeSize(b.frame.size.width, rowBottom - y)];
        y = rowBottom + 18;

        // Weekly check
        NSDictionary *wk = p[@"week"];
        y = [self heading:@"This week" in:card y:y x:in w:cw];
        NSMutableArray *bits = [NSMutableArray arrayWithObject:[NSString stringWithFormat:@"%@ coached meeting%@ in the last 7 days.", wk[@"meetings"],
                                                                [wk[@"meetings"] intValue] == 1 ? @"" : @"s"]];
        for (NSDictionary *s in wk[@"skills"]) {
            NSString *name = SkillLabel(s[@"skill"]);
            if (!s[@"thisWeek"]) { [bits addObject:[NSString stringWithFormat:@"%@: no score this week yet.", name]]; continue; }
            if (!s[@"before"]) { [bits addObject:[NSString stringWithFormat:@"%@: %@ this week.", name, s[@"thisWeek"]]]; continue; }
            double d = [s[@"thisWeek"] doubleValue] - [s[@"before"] doubleValue];
            [bits addObject:[NSString stringWithFormat:@"%@: %@ this week, %@ from %@ before.", name, s[@"thisWeek"],
                             fabs(d) < 0.25 ? @"level" : d > 0 ? @"up" : @"down", s[@"before"]]];
        }
        y = [self put:Para([bits componentsJoinedByString:@"\n"], Sans(14, NSFontWeightRegular), Ink()) in:card x:in y:y w:cw] + 14;
    }
    if ([p[@"graduated"] count]) {
        y = [self heading:@"Graduated" in:card y:y x:in w:cw];
        for (NSDictionary *g in p[@"graduated"])
            y = [self put:Para([NSString stringWithFormat:@"%@: from %@ to %@, on %@", SkillLabel(g[@"skill"]), g[@"from"], g[@"to"], ShortDate(g[@"on"])],
                               Sans(14, NSFontWeightRegular), Ink()) in:card x:in y:y w:cw] + 4;
        y += 10;
    }
    card.frame = NSMakeRect(x, y0, w, y + 8);
    return y0 + y + 8;
}

- (CGFloat)buildListAtY:(CGFloat)y x:(CGFloat)x w:(CGFloat)w {
    NSDateFormatter *f = [NSDateFormatter new]; f.dateFormat = @"EEE d MMM, h:mm a";
    __weak typeof(self) weakSelf = self;
    for (NSUInteger i = 0; i < _meetings.count; i++) {
        NSDictionary *m = _meetings[i];
        BOOL sel = (NSInteger)i == _selected;
        MeetingItem *item = [MeetingItem new];
        item.index = (NSInteger)i;
        item.radius = 14;
        item.fill = sel ? Card() : nil;
        item.border = sel ? Rule() : nil;
        item.onClick = ^(NSInteger idx) { [weakSelf selectIndex:idx]; };
        item.frame = NSMakeRect(x, y, w, 78);
        NSTextField *t = Text(m[@"title"], Sans(14.5, NSFontWeightSemibold), Ink());
        t.lineBreakMode = NSLineBreakByTruncatingTail;
        t.frame = NSMakeRect(16, 12, w - 32, 20);
        NSTextField *d = Text([f stringFromDate:m[@"date"]], Sans(12.5, NSFontWeightRegular), Muted());
        d.frame = NSMakeRect(16, 33, w - 32, 18);
        BOOL coached = [[NSFileManager defaultManager] fileExistsAtPath:[m[@"dir"] stringByAppendingPathComponent:@"coach.json"]];
        FlippedView *role = RoleTag(m[@"type"]);
        [role setFrameOrigin:NSMakePoint(16, 53)];
        for (NSView *v in @[t, d, role]) [item addSubview:v];
        if (BoloMeetingTypeIsCoached(m[@"type"])) {
            FlippedView *c = coached ? TagPill(@"Coached", GoodTint(), GoodInk()) : TagPill(@"Not coached", Track(), Muted());
            [c setFrameOrigin:NSMakePoint(NSMaxX(role.frame) + 6, 53)];
            [item addSubview:c];
        }
        [_doc addSubview:item];
        y += 84;
    }
    return y;
}

- (CGFloat)heading:(NSString *)s in:(NSView *)card y:(CGFloat)y x:(CGFloat)x w:(CGFloat)w {
    return [self put:Text(s, Sans(11.5, NSFontWeightSemibold), Muted()) in:card x:x y:y w:w] + 6;
}

// A tinted box holding one block of text, used for rewrites and the closing.
- (CGFloat)box:(NSString *)s in:(NSView *)card y:(CGFloat)y x:(CGFloat)x w:(CGFloat)w tint:(NSColor *)tint font:(NSFont *)font {
    FlippedView *b = [FlippedView new];
    b.fill = tint; b.radius = 10;
    NSTextField *t = Para(s, font, Ink());
    CGFloat h = FieldHeight(t, w - 28);
    t.frame = NSMakeRect(14, 10, w - 28, h);
    [b addSubview:t];
    b.frame = NSMakeRect(x, y, w, h + 20);
    [card addSubview:b];
    return y + h + 20;
}

- (CGFloat)buildReportAtY:(CGFloat)y0 x:(CGFloat)x w:(CGFloat)w {
    NSDictionary *m = [self current];
    FlippedView *card = [FlippedView new];
    card.fill = Card(); card.border = CardEdge(); card.radius = 22;
    [_doc addSubview:card];
    CGFloat in = 24, cw = w - in * 2, y = 20;
    NSTextField *title = Text(m[@"title"], Display(23), Ink());
    title.lineBreakMode = NSLineBreakByTruncatingTail;
    title.frame = NSMakeRect(in, y, cw, 30);
    [card addSubview:title];
    y += 34;
    NSDateFormatter *f = [NSDateFormatter new]; f.dateFormat = @"EEEE d MMMM, h:mm a";
    y = [self put:Text([NSString stringWithFormat:@"%@  ·  %@  ·  %@", [f stringFromDate:m[@"date"]], MeetingLength([m[@"seconds"] doubleValue]), m[@"app"]],
                       Sans(13, NSFontWeightRegular), Muted()) in:card x:in y:y w:cw] + 14;

    // Type picker and the coach button share one row.
    NSString *type = m[@"type"];
    BOOL coachable = BoloMeetingTypeIsCoached(type);
    NSTextField *tl = Text(@"Meeting type", Sans(13, NSFontWeightMedium), Ink());
    tl.frame = NSMakeRect(in, y + 5, 96, 18);
    [card addSubview:tl];
    NSPopUpButton *tp = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(in + 98, y, 150, 28) pullsDown:NO];
    tp.font = Sans(12.5, NSFontWeightRegular);
    for (NSArray *t in BoloMeetingTypes()) { [tp addItemWithTitle:t[1]]; tp.lastItem.representedObject = t[0]; tp.lastItem.toolTip = t[2]; }
    for (NSMenuItem *i in tp.itemArray) if ([i.representedObject isEqualToString:type]) [tp selectItem:i];
    tp.target = self; tp.action = @selector(typePicked:);
    [card addSubview:tp];
    BOOL busy = [_coachingDir isEqualToString:m[@"dir"]];
    if (coachable) {
        NSButton *go = Primary(busy ? @"Coaching..." : (_report ? @"Coach again" : @"Coach this meeting"), self, @selector(coachPressed));
        go.font = Sans(13, NSFontWeightSemibold);
        go.enabled = !_coachingDir;
        go.frame = NSMakeRect(NSMaxX(tp.frame) + 12, y, PrimaryWidth(go), 28);
        [card addSubview:go];
        if (_report) {
            __weak typeof(self) weakSelf = self;
            BlockButton *copy = [BlockButton withTitle:@" Copy" image:Symbol(@"doc.on.doc", 12, Ink()) handler:^(BlockButton *b) { [weakSelf copyPressed]; }];
            copy.font = Sans(12.5, NSFontWeightMedium);
            copy.toolTip = @"Copy the whole report as text";
            [copy sizeToFit];
            CGFloat cx = NSMaxX(go.frame) + 8, cwid = copy.frame.size.width + 12;
            if (cx + cwid > in + cw) { copy.title = @""; copy.imagePosition = NSImageOnly; cwid = 30; }   // narrow window: icon only
            copy.frame = NSMakeRect(cx, y + 2, cwid, 24);
            [card addSubview:copy];
        }
    }
    y += 30;
    for (NSArray *t in BoloMeetingTypes()) if ([t[0] isEqualToString:type])
        y = [self put:Para(t[2], Sans(12.5, NSFontWeightRegular), Muted()) in:card x:in y:y + 4 w:cw] + 14;

    NSString *notice = nil;
    NSColor *noticeColor = Muted();
    if (!coachable) notice = @"Personal meeting. Its notes stay in the Notetaker; Bolo never coaches these.";
    else if (busy) notice = @"Coaching with Claude. This usually takes 20 to 60 seconds.";
    else if (_error) { notice = [@"Coaching failed: " stringByAppendingString:_error]; noticeColor = NSColor.systemRedColor; }
    else if (!_report) notice = @"Not coached yet. Pick the right meeting type, then press Coach this meeting.";
    else if (![_report[@"type"] isEqualToString:type])
        notice = [NSString stringWithFormat:@"This report judged the meeting as %@. Press Coach again to judge it as %@.",
                  BoloMeetingTypeLabel(_report[@"type"]), BoloMeetingTypeLabel(type)];
    if (notice) y = [self put:Para(notice, Sans(14, NSFontWeightMedium), noticeColor) in:card x:in y:y w:cw] + 14;

    if (_report && coachable) y = [self buildReportBody:_report in:card y:y x:in w:cw];
    card.frame = NSMakeRect(x, y0, w, y + 10);
    return y0 + y + 10;
}

// Measured on this Mac from the meeting audio. Guide lines are rough, and say so.
- (CGFloat)buildVoice:(NSDictionary *)v in:(NSView *)card y:(CGFloat)y x:(CGFloat)in w:(CGFloat)cw {
    NSDictionary *me = v[@"me"], *ot = v[@"others"], *ra = v[@"rapport"];
    NSMutableArray *tiles = [NSMutableArray array];   // @[value, label, detail]
    if (me[@"wpm"]) {
        NSString *detail = @"Roughly 130 to 170 is easy to follow";
        if (ra[@"paceRatio"]) {
            double r = [ra[@"paceRatio"] doubleValue];
            detail = fabs(r - 1) < 0.1 ? [NSString stringWithFormat:@"Matched the room (%@)", ot[@"wpm"]]
                   : [NSString stringWithFormat:@"%.0f%% %@ than the room (%@)", fabs(r - 1) * 100, r > 1 ? @"faster" : @"slower", ot[@"wpm"]];
        }
        [tiles addObject:@[[NSString stringWithFormat:@"%@ wpm", me[@"wpm"]], @"Pace", detail]];
    }
    if (me[@"pausesPerMin"])
        [tiles addObject:@[[NSString stringWithFormat:@"%@ / min", me[@"pausesPerMin"]], @"Deliberate pauses",
                           [me[@"pausesPerMin"] doubleValue] > 0 ? [NSString stringWithFormat:@"Average %@ s each", me[@"avgPauseSec"]] : @"No pauses of half a second or more"]];
    if (me[@"pitchRangeSt"])
        [tiles addObject:@[[NSString stringWithFormat:@"%@ semitones", me[@"pitchRangeSt"]], @"Pitch variety",
                           [NSString stringWithFormat:@"Around %@ Hz. Under 4 sounds flat, 6 or more lively", me[@"pitchHz"]]]];
    if (me[@"loudnessRangeDb"])
        [tiles addObject:@[[NSString stringWithFormat:@"%@ dB", me[@"loudnessRangeDb"]], @"Volume range",
                           me[@"checkedTurns"] ? [NSString stringWithFormat:@"Trailed off at the end of %@ of %@ longer turns", me[@"trailedTurns"], me[@"checkedTurns"]] : @"Quiet to loud, across your speech"]];
    if (ra) {
        [tiles addObject:@[[NSString stringWithFormat:@"%@ / %@", ra[@"youCutIn"], ra[@"theyCutIn"]], @"Talking over",
                           @"Times you cut in / times you were cut off"]];
        if (ra[@"responseSec"]) [tiles addObject:@[[NSString stringWithFormat:@"%@ s", ra[@"responseSec"]], @"Before you answer", @"Typical gap after someone stops"]];
    }
    if (!tiles.count) return y;
    y = [self heading:@"Your voice, measured from the audio" in:card y:y x:in w:cw];
    NSUInteger cols = cw > 560 ? 3 : 2;
    CGFloat gap = 12, tw = (cw - gap * (cols - 1)) / cols;
    for (NSUInteger r0 = 0; r0 < tiles.count; r0 += cols) {
        NSMutableArray *row = [NSMutableArray array];
        CGFloat rowH = 0;
        for (NSUInteger i = r0; i < MIN(tiles.count, r0 + cols); i++) {
            NSArray *t = tiles[i];
            FlippedView *tile = [FlippedView new];
            tile.fill = Soft(); tile.radius = 12;
            NSTextField *val = Text(t[0], Display(21), Ink());
            val.frame = NSMakeRect(14, 12, tw - 28, 28);
            NSTextField *lab = Text(t[1], Sans(11, NSFontWeightSemibold), Muted());
            lab.frame = NSMakeRect(14, 42, tw - 28, 16);
            NSTextField *det = Para(t[2], Sans(12, NSFontWeightRegular), Muted());
            CGFloat dh = FieldHeight(det, tw - 28);
            det.frame = NSMakeRect(14, 60, tw - 28, dh);
            for (NSView *x in @[val, lab, det]) [tile addSubview:x];
            tile.frame = NSMakeRect(in + (i - r0) * (tw + gap), y, tw, 0);
            [card addSubview:tile];
            [row addObject:tile];
            rowH = MAX(rowH, 72 + dh);
        }
        for (NSView *tile in row) [tile setFrameSize:NSMakeSize(tw, rowH)];   // even rows
        y += rowH + gap;
    }
    return y + 10;
}

// A light box with a small coloured label and a quote, for "You said" and "Try".
- (FlippedView *)quoteBox:(NSString *)label text:(NSString *)text fill:(NSColor *)fill labelColor:(NSColor *)lc w:(CGFloat)w {
    FlippedView *b = [FlippedView new];
    b.fill = fill; b.radius = 14;
    NSTextField *l = Text(label, Sans(11.5, NSFontWeightBold), lc);
    l.frame = NSMakeRect(14, 12, w - 28, 15);
    [b addSubview:l];
    NSTextField *t = Para([NSString stringWithFormat:@"\"%@\"", text ?: @""], Sans(14, NSFontWeightRegular), Ink());
    CGFloat h = FieldHeight(t, w - 28);
    t.frame = NSMakeRect(14, 32, w - 28, h);
    [b addSubview:t];
    b.frame = NSMakeRect(0, 0, w, h + 46);
    return b;
}

- (void)practise:(NSButton *)b {
    NSArray *moments = _report[@"moments"];
    if (b.tag < 0 || b.tag >= (NSInteger)moments.count || !self.onPractise) return;
    NSDictionary *mo = moments[(NSUInteger)b.tag];
    NSString *skill = [mo[@"skill"] length] ? mo[@"skill"] : @"structure";
    self.onPractise(@{@"skill": skill, @"title": @"Say it better", @"source": @"From your meeting",
                      @"how": [NSString stringWithFormat:@"Say this line again out loud, the stronger way. The coach's version: \"%@\"", mo[@"better"] ?: @""],
                      @"prompt": mo[@"said"] ?: @"", @"prompts": @[mo[@"said"] ?: @""], @"limit": @45, @"needsClaude": @YES});
}

- (void)showAllMoments { _skillFilter = nil; _findError = nil; [self rebuild]; }

// The picked skill has no rewrite yet: say why, and offer to look for one.
- (CGFloat)buildNoMomentsIn:(NSView *)card r:(NSDictionary *)r x:(CGFloat)x y:(CGFloat)y w:(CGFloat)w {
    NSString *name = [SkillLabel(_skillFilter) lowercaseString];
    BOOL searched = [r[@"searchedSkills"] isKindOfClass:[NSArray class]] && [r[@"searchedSkills"] containsObject:_skillFilter];
    BOOL finding = [_findingSkill isEqualToString:_skillFilter];
    NSString *msg = [_skillFilter isEqualToString:@"voice"]
        ? @"Voice is about how you sound, so there's no line to rewrite. The Voice gym has drills for pitch, volume and finishing your sentences."
        : finding ? [NSString stringWithFormat:@"Looking through the transcript for %@ moments\u2026", name]
        : searched ? [NSString stringWithFormat:@"Nothing you said in this meeting shows %@ clearly enough to rewrite.", name]
        : [NSString stringWithFormat:@"This meeting's coaching didn't pick a moment for %@. Bolo can look through the transcript for one or two.", name];
    FlippedView *box = [FlippedView new];
    box.fill = Track(); box.radius = 14;
    NSTextField *t = Para(msg, Sans(13.5, NSFontWeightRegular), Ink());
    CGFloat h = FieldHeight(t, w - 32);
    t.frame = NSMakeRect(16, 16, w - 32, h);
    [box addSubview:t];
    CGFloat by = 16 + h + 12;
    if (!searched && !finding && ![_skillFilter isEqualToString:@"voice"]) {
        NSButton *find = [NSButton buttonWithTitle:[NSString stringWithFormat:@"Find %@ moments", name] target:self action:@selector(findMomentsPressed)];
        find.bezelStyle = NSBezelStyleRounded; find.font = Sans(12.5, NSFontWeightSemibold);
        find.enabled = _findingSkill == nil;
        [find sizeToFit];
        find.frame = NSMakeRect(12, by, find.frame.size.width + 12, 26);
        [box addSubview:find];
        by += 34;
    }
    if (_findError.length) {
        NSTextField *e = Para(_findError, Sans(12, NSFontWeightRegular), WarnInk());
        CGFloat eh = FieldHeight(e, w - 32);
        e.frame = NSMakeRect(16, by, w - 32, eh);
        [box addSubview:e];
        by += eh + 10;
    }
    box.frame = NSMakeRect(x, y, w, by + 4);
    [card addSubview:box];
    return y + by + 16;
}

- (CGFloat)buildReportBody:(NSDictionary *)r in:(NSView *)card y:(CGFloat)y x:(CGFloat)in w:(CGFloat)cw {
    NSDictionary *st = r[@"stats"];
    // The headline in a dark band, with the counts that back it up.
    FlippedView *band = [FlippedView new];
    band.fill = Dyn(RGB(0.059, 0.106, 0.176), Soft()); band.border = CardEdge(); band.radius = 18;
    NSColor *bInk = Dyn(NSColor.whiteColor, Ink()), *bMuted = Dyn(RGB(0.667, 0.706, 0.765), Muted()), *bTile = Dyn(RGB(0.106, 0.165, 0.259), Track());
    NSMutableArray *chips = [NSMutableArray array];
    if (st.count) {
        [chips addObject:@[[NSString stringWithFormat:@"%@", st[@"hedgesPer100"]], @"hedges per 100 words"]];
        [chips addObject:@[[NSString stringWithFormat:@"%.0f%%", [st[@"talkShare"] doubleValue] * 100], @"of the words were yours"]];
        [chips addObject:@[[NSString stringWithFormat:@"%@", st[@"myQuestions"]], [st[@"myQuestions"] intValue] == 1 ? @"turn with a question" : @"turns with a question"]];
    }
    BOOL chipsRight = cw >= 760;
    CGFloat chipW = 118, chipsW = chipsRight ? chips.count * (chipW + 8) : 0;
    NSTextField *head = Para([r[@"headline"] length] ? r[@"headline"] : @"Coached.", Display(19), bInk);
    CGFloat hw = cw - 40 - chipsW, hh = FieldHeight(head, hw);
    head.frame = NSMakeRect(20, 18, hw, hh);
    [band addSubview:head];
    CGFloat by = 18 + hh + 18;
    for (NSUInteger i = 0; i < chips.count; i++) {
        FlippedView *c = [FlippedView new];
        c.fill = bTile; c.radius = 12;
        NSTextField *v = Text(chips[i][0], Display(22), bInk);
        v.alignment = NSTextAlignmentCenter; v.frame = NSMakeRect(6, 8, chipW - 12, 28);
        NSTextField *l = Para(chips[i][1], Sans(11, NSFontWeightRegular), bMuted);
        l.alignment = NSTextAlignmentCenter; l.frame = NSMakeRect(6, 38, chipW - 12, FieldHeight(l, chipW - 12));
        [c addSubview:v]; [c addSubview:l];
        c.frame = chipsRight ? NSMakeRect(cw - chipsW - 12 + i * (chipW + 8), 16, chipW, 76) : NSMakeRect(20 + i * (chipW + 8), by, chipW, 76);
        [band addSubview:c];
    }
    CGFloat bandH = chipsRight ? MAX(by, 108) : by + (chips.count ? 92 : 0);
    band.frame = NSMakeRect(in, y, cw, bandH);
    [card addSubview:band];
    y += bandH + 22;

    // Scorecard beside the moments to rewrite (stacked when narrow).
    BOOL two = cw >= 700;
    CGFloat leftW = two ? round(cw * 0.36) : cw, rightW = two ? cw - leftW - 24 : cw, rx = two ? in + leftW + 24 : in;
    CGFloat ly = y;
    ly = [self put:Text(@"Scorecard", Display(18), Ink()) in:card x:in y:ly w:leftW] + 4;
    ly = [self put:Text(@"Click a skill to see its rewrites.", Sans(12, NSFontWeightRegular), Faint()) in:card x:in y:ly w:leftW] + 12;
    BOOL audio = [st[@"voice"] isKindOfClass:[NSDictionary class]];
    __weak typeof(self) weakSelf = self;
    for (NSDictionary *s in r[@"skills"]) {
        BOOL scored = [s[@"score"] isKindOfClass:[NSNumber class]];
        CGFloat rowTop = ly;
        double sc = scored ? [s[@"score"] doubleValue] : 0;
        NSTextField *nm = Text(SkillLabel(s[@"key"]), Sans(13.5, scored ? NSFontWeightMedium : NSFontWeightRegular), scored ? Ink() : Muted());
        nm.lineBreakMode = NSLineBreakByTruncatingTail;
        nm.frame = NSMakeRect(in, ly, leftW - 150, 18);
        [card addSubview:nm];
        if (scored) {
            FlippedView *tr = [FlippedView new]; tr.fill = Track(); tr.radius = 5;
            tr.frame = NSMakeRect(in + leftW - 140, ly + 4, 110, 10);
            [card addSubview:tr];
            FlippedView *fl = [FlippedView new]; fl.fill = sc <= 4 ? WarnInk() : sc >= 7 ? GoodFill() : Indigo(); fl.radius = 5;
            fl.frame = NSMakeRect(0, 0, MAX(10, 110 * sc / 10), 10);
            [tr addSubview:fl];
            NSTextField *v = Text([NSString stringWithFormat:@"%.0f", sc], Sans(14, NSFontWeightBold), Ink());
            v.alignment = NSTextAlignmentRight;
            v.frame = NSMakeRect(in + leftW - 24, ly, 24, 18);
            [card addSubview:v];
        } else {
            NSString *why = [s[@"key"] isEqualToString:@"voice"] && !audio ? @"needs audio" : @"not enough to judge";
            NSTextField *v = Text(why, Sans(12, NSFontWeightRegular), Faint());
            v.alignment = NSTextAlignmentRight;
            v.frame = NSMakeRect(in + leftW - 150, ly + 1, 150, 16);
            [card addSubview:v];
        }
        ly += 22;
        if (scored && [s[@"note"] length]) {
            NSString *note = [s[@"at"] length] ? [NSString stringWithFormat:@"%@ (%@)", s[@"note"], s[@"at"]] : s[@"note"];
            ly = [self put:Para(note, Sans(12, NSFontWeightRegular), Muted()) in:card x:in y:ly w:leftW] + 10;
        } else ly += 4;
        if (!scored) continue;
        BOOL picked = [_skillFilter isEqualToString:s[@"key"]];
        // A link-style line under each skill says what clicking does, and how many rewrites are waiting.
        NSUInteger count = 0;
        for (NSDictionary *mo in r[@"moments"]) if ([mo[@"skill"] isEqualToString:s[@"key"]]) count++;
        BOOL searched = [r[@"searchedSkills"] isKindOfClass:[NSArray class]] && [r[@"searchedSkills"] containsObject:s[@"key"]];
        NSString *cta = picked ? @"Showing its rewrites. Click again to see all"
            : [s[@"key"] isEqualToString:@"voice"] ? @"How to work on it \u203A"
            : count ? [NSString stringWithFormat:@"%lu rewrite%@ \u203A", (unsigned long)count, count == 1 ? @"" : @"s"]
            : searched ? @"No rewrite in this meeting" : @"Find a rewrite \u203A";
        NSTextField *link = Text(cta, Sans(12, NSFontWeightSemibold), searched && !count && !picked ? Faint() : Indigo());
        link.frame = NSMakeRect(in, ly - 4, leftW, 16);
        [card addSubview:link];
        ly += 18;
        if (picked) {
            FlippedView *hl = [FlippedView new];
            hl.fill = Track(); hl.border = Indigo(); hl.radius = 12;
            hl.frame = NSMakeRect(in - 10, rowTop - 7, leftW + 20, ly - rowTop + 4);
            [card addSubview:hl positioned:NSWindowBelow relativeTo:nil];
        }
        // The whole row is the button; the note text stays selectable underneath only when not over it.
        BlockButton *row = [BlockButton withTitle:@"" image:nil handler:^(BlockButton *b) { [weakSelf pickSkill:b.identifier]; }];
        row.identifier = s[@"key"];
        row.toolTip = picked ? @"Show rewrites for every skill" : [NSString stringWithFormat:@"Show rewrites for %@", SkillLabel(s[@"key"])];
        row.frame = NSMakeRect(in - 10, rowTop - 7, leftW + 20, ly - rowTop + 4);
        [card addSubview:row];
    }
    if ([r[@"next_time"] length]) {
        ly += 8;
        FlippedView *nt = [self quoteBox:@"Try next time" text:r[@"next_time"] fill:WarnTint() labelColor:WarnInk() w:leftW];
        NSTextField *body = nt.subviews.lastObject;   // no quote marks on advice
        body.stringValue = r[@"next_time"];
        [nt setFrameOrigin:NSMakePoint(in, ly)];
        [card addSubview:nt];
        ly += nt.frame.size.height;
    }

    CGFloat ry = two ? y : ly + 28;
    NSArray *moments = r[@"moments"];
    NSMutableArray<NSNumber *> *shown = [NSMutableArray array];   // indexes into moments, so Practise picks the right one
    for (NSUInteger i = 0; i < moments.count; i++)
        if (!_skillFilter || [moments[i][@"skill"] isEqualToString:_skillFilter]) [shown addObject:@(i)];
    if (moments.count || _skillFilter) {
        ry = [self put:Text(@"Moments to rewrite", Display(18), Ink()) in:card x:rx y:ry w:rightW] + 8;
        if (_skillFilter) {
            NSTextField *f = Text([NSString stringWithFormat:@"Showing %@", SkillLabel(_skillFilter)], Sans(13, NSFontWeightSemibold), Indigo());
            [f sizeToFit];
            f.frame = NSMakeRect(rx, ry + 3, f.frame.size.width + 4, 18);
            [card addSubview:f];
            NSButton *all = [NSButton buttonWithTitle:@"Show all" target:self action:@selector(showAllMoments)];
            all.bezelStyle = NSBezelStyleRounded; all.font = Sans(12, NSFontWeightSemibold);
            [all sizeToFit];
            all.frame = NSMakeRect(NSMaxX(f.frame) + 10, ry - 1, all.frame.size.width + 8, 24);
            [card addSubview:all];
            ry += 32;
        } else ry += 4;
        if (_skillFilter && !shown.count) ry = [self buildNoMomentsIn:card r:r x:rx y:ry w:rightW];
        BOOL side = rightW >= 520;
        CGFloat qw = side ? (rightW - 10) / 2 : rightW;
        for (NSNumber *n in shown) {
            NSUInteger i = n.unsignedIntegerValue;
            NSDictionary *mo = moments[i];
            NSMutableArray *parts = [NSMutableArray array];
            if ([mo[@"at"] length]) [parts addObject:mo[@"at"]];
            if ([mo[@"skill"] length]) [parts addObject:SkillLabel(mo[@"skill"])];
            ry = [self put:Text([parts componentsJoinedByString:@"  ·  "], Sans(12, NSFontWeightSemibold), Indigo()) in:card x:rx y:ry w:rightW] + 6;
            FlippedView *said = [self quoteBox:@"You said" text:mo[@"said"] fill:Track() labelColor:WarnInk() w:qw];
            FlippedView *better = [self quoteBox:@"Try" text:mo[@"better"] fill:GoodTint() labelColor:GoodInk() w:qw];
            CGFloat bh = side ? MAX(said.frame.size.height, better.frame.size.height) : 0;
            if (side) {
                said.frame = NSMakeRect(rx, ry, qw, bh); better.frame = NSMakeRect(rx + qw + 10, ry, qw, bh);
                ry += bh + 8;
            } else {
                [said setFrameOrigin:NSMakePoint(rx, ry)]; ry += said.frame.size.height + 8;
                [better setFrameOrigin:NSMakePoint(rx, ry)]; ry += better.frame.size.height + 8;
            }
            [card addSubview:said]; [card addSubview:better];
            if ([mo[@"why"] length]) ry = [self put:Para(mo[@"why"], Sans(12.5, NSFontWeightRegular), Muted()) in:card x:rx y:ry w:rightW - 150] ;
            NSButton *pr = [NSButton buttonWithTitle:@"Practise this line" target:self action:@selector(practise:)];
            pr.bezelStyle = NSBezelStyleRounded; pr.font = Sans(12.5, NSFontWeightSemibold); pr.tag = (NSInteger)i;
            pr.toolTip = @"Opens the Voice gym with this line, so you can say it the stronger way and get coached";
            [pr sizeToFit];
            pr.frame = NSMakeRect(rx + rightW - pr.frame.size.width - 12, ry - ([mo[@"why"] length] ? 18 : -2), pr.frame.size.width + 12, 26);
            [card addSubview:pr];
            ry += 26;
        }
    }
    y = MAX(ly, ry) + 24;

    // Measured voice, then the closing, questions and what worked, full width.
    NSDictionary *voice = st[@"voice"];
    if ([voice isKindOfClass:[NSDictionary class]]) y = [self buildVoice:voice in:card y:y x:in w:cw];
    if ([r[@"bbg"] count]) {
        y = [self heading:@"Brief, brilliant, gone" in:card y:y x:in w:cw];
        y = [self put:Para(@"The moments you made an ask, answered a direct question or gave an update, checked against Yue Zhao's framework.",
                          Sans(12.5, NSFontWeightRegular), Muted()) in:card x:in y:y w:cw] + 10;
        BOOL side = cw >= 520;
        CGFloat qw = side ? (cw - 10) / 2 : cw;
        for (NSDictionary *b in r[@"bbg"]) {
            NSMutableArray *parts = [NSMutableArray array];
            if ([b[@"at"] length]) [parts addObject:b[@"at"]];
            [parts addObject:BoloBBGKindLabel(b[@"kind"])];
            y = [self put:Text([parts componentsJoinedByString:@"  \u00B7  "], Sans(12, NSFontWeightSemibold), Indigo()) in:card x:in y:y w:cw] + 6;
            CGFloat gx = in;
            for (NSArray *pp in @[@[@"brief", @"Brief"], @[@"brilliant", @"Brilliant"], @[@"gone", @"Gone"]]) {
                NSString *g = b[pp[0]];
                NSString *mark = [g isEqualToString:@"yes"] ? @"checkmark.circle.fill" : [g isEqualToString:@"no"] ? @"xmark.circle.fill" : @"circle.lefthalf.filled";
                NSColor *col = [g isEqualToString:@"yes"] ? GoodFill() : [g isEqualToString:@"no"] ? WarnInk() : Muted();
                NSImageView *iv = [NSImageView imageViewWithImage:Symbol(mark, 13, col) ?: [NSImage new]];
                iv.frame = NSMakeRect(gx, y + 1, 16, 16);
                [card addSubview:iv];
                NSTextField *lab = Text([NSString stringWithFormat:@"%@: %@", pp[1], g], Sans(12.5, NSFontWeightMedium), Ink());
                [lab sizeToFit];
                lab.frame = NSMakeRect(gx + 20, y, lab.frame.size.width + 4, 18);
                [card addSubview:lab];
                gx += 20 + lab.frame.size.width + 22;
            }
            y += 26;
            FlippedView *said = [self quoteBox:@"You said" text:b[@"said"] fill:Track() labelColor:WarnInk() w:qw];
            FlippedView *better = [b[@"rewrite"] length] ? [self quoteBox:@"In 30 seconds" text:b[@"rewrite"] fill:GoodTint() labelColor:GoodInk() w:qw] : nil;
            CGFloat bh = side && better ? MAX(said.frame.size.height, better.frame.size.height) : 0;
            if (side && better) {
                said.frame = NSMakeRect(in, y, qw, bh); better.frame = NSMakeRect(in + qw + 10, y, qw, bh);
                y += bh + 8;
            } else {
                [said setFrameOrigin:NSMakePoint(in, y)]; y += said.frame.size.height + 8;
                if (better) { [better setFrameOrigin:NSMakePoint(in, y)]; y += better.frame.size.height + 8; }
            }
            [card addSubview:said]; if (better) [card addSubview:better];
            if ([b[@"note"] length]) y = [self put:Para(b[@"note"], Sans(12.5, NSFontWeightRegular), Muted()) in:card x:in y:y w:cw];
            y += 14;
        }
        y += 6;
    }
    if ([r[@"closing"] length]) {
        y = [self heading:@"The closing you could have given" in:card y:y x:in w:cw];
        y = [self box:r[@"closing"] in:card y:y x:in w:cw tint:CoolTint() font:Sans(14.5, NSFontWeightRegular)] + 20;
    }
    if ([r[@"questions"] count]) {
        y = [self heading:@"Questions you could have asked" in:card y:y x:in w:cw];
        for (NSDictionary *q in r[@"questions"]) {
            y = [self put:Para([@"•  " stringByAppendingString:q[@"text"]], Sans(14, NSFontWeightMedium), Ink()) in:card x:in y:y w:cw];
            if ([q[@"why"] length]) y = [self put:Para(q[@"why"], Sans(13, NSFontWeightRegular), Muted()) in:card x:in + 14 y:y w:cw - 14];
            y += 8;
        }
        y += 12;
    }
    if ([r[@"share"] length]) {
        y = [self heading:@"A point to share afterwards" in:card y:y x:in w:cw];
        y = [self put:Para(r[@"share"], Sans(14, NSFontWeightRegular), Ink()) in:card x:in y:y w:cw] + 20;
    }
    if ([r[@"did_well"] count]) {
        y = [self heading:@"What worked" in:card y:y x:in w:cw];
        for (NSString *g in r[@"did_well"]) {
            NSImageView *ok = [NSImageView imageViewWithImage:Symbol(@"checkmark.circle.fill", 14, GoodFill()) ?: [NSImage new]];
            ok.frame = NSMakeRect(in, y + 1, 18, 18);
            [card addSubview:ok];
            y = [self put:Para(g, Sans(14, NSFontWeightRegular), Ink()) in:card x:in + 26 y:y w:cw - 26] + 8;
        }
        y += 12;
    }
    return y;
}

@end

#pragma mark - Voice gym page

static CGFloat PutIn(NSView *parent, NSView *v, CGFloat x, CGFloat y, CGFloat w) {
    CGFloat h = [v isKindOfClass:[NSTextField class]] ? FieldHeight((NSTextField *)v, w) : v.frame.size.height;
    v.frame = NSMakeRect(x, y, w, h);
    [parent addSubview:v];
    return y + h;
}

static CGFloat HeadingIn(NSView *parent, NSString *s, CGFloat x, CGFloat y, CGFloat w) {
    return PutIn(parent, Text(s, Sans(11.5, NSFontWeightSemibold), Muted()), x, y, w) + 6;
}

static FlippedView *CardBox(void) {
    FlippedView *c = [FlippedView new];
    c.fill = Card(); c.border = CardEdge(); c.radius = 22;
    return c;
}

static NSString *Clock(double s) {
    int t = (int)ceil(MAX(0, s));
    return [NSString stringWithFormat:@"%d:%02d", t / 60, t % 60];
}

// Small celebrations: a pop for a view, and a number that counts up.
static void Pop(NSView *v, double delay) {
    v.wantsLayer = YES;
    CGFloat cx = NSMidX(v.bounds), cy = NSMidY(v.bounds);
    CATransform3D (^scale)(CGFloat) = ^CATransform3D(CGFloat k) {
        return CATransform3DConcat(CATransform3DConcat(CATransform3DMakeTranslation(-cx, -cy, 0), CATransform3DMakeScale(k, k, 1)), CATransform3DMakeTranslation(cx, cy, 0));
    };
    CAKeyframeAnimation *a = [CAKeyframeAnimation animationWithKeyPath:@"transform"];
    a.values = @[[NSValue valueWithCATransform3D:scale(0.82)], [NSValue valueWithCATransform3D:scale(1.07)], [NSValue valueWithCATransform3D:scale(1)]];
    a.keyTimes = @[@0, @0.6, @1];
    a.duration = 0.45;
    a.beginTime = CACurrentMediaTime() + delay;
    a.fillMode = kCAFillModeBackwards;
    a.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
    [v.layer addAnimation:a forKey:@"pop"];
}

static void CountUp(NSTextField *label, NSUInteger from, NSUInteger to, NSString *format) {
    if (to <= from) { label.stringValue = [NSString stringWithFormat:format, (unsigned long)to]; return; }
    __block NSUInteger step = 0;
    const NSUInteger steps = 24;   // about 0.8 s at 30 frames a second
    label.stringValue = [NSString stringWithFormat:format, (unsigned long)from];
    __weak NSTextField *weak = label;
    [NSTimer scheduledTimerWithTimeInterval:1.0 / 30 repeats:YES block:^(NSTimer *t) {
        step++;
        double p = 1 - pow(1 - (double)step / steps, 3);   // ease out
        weak.stringValue = [NSString stringWithFormat:format, (unsigned long)(from + (to - from) * p + 0.5)];
        if (step >= steps || !weak) [t invalidate];
    }];
}

// A lesson node on the path trail.
@interface PathNode : FlippedView
@property (nonatomic, copy) NSString *lessonId;
@property (nonatomic, copy) void (^onClick)(NSString *lessonId);
@property (nonatomic) BOOL clickable;
@end
@implementation PathNode
- (void)mouseDown:(NSEvent *)e { if (self.clickable && self.onClick) self.onClick(self.lessonId); }
- (void)resetCursorRects { if (self.clickable) [self addCursorRect:self.bounds cursor:NSCursor.pointingHandCursor]; }
@end

#pragma mark - Exercise line art

// Line drawings for the gym steps that need a body or mouth shape. Drawn in code so they
// stay sharp, follow light and dark mode, and can move in time with the breath count.
// Everything is laid out on a 100 x 100 grid (y up) and scaled to the view.
@interface LineFigureView : NSView
@property (nonatomic, copy) NSString *kind;
@property (nonatomic, copy) NSString *caption;   // what to say while holding the note ("sustain", "hum")
@property (nonatomic) BOOL animating;
@property (nonatomic) double time;               // seconds into the loop; below 0 means "show the typical pose"
@property (nonatomic) BOOL plain;                // no backdrop or caption, for small tiles
@property (nonatomic) BOOL hoverAnimates;        // plays while the pointer is over it
@property (nonatomic) double inCount, outCount;   // belly breathing counts for today (0 = 4 in, 6 out)
@property (nonatomic) double boxCount;            // box breathing count per side for today (0 = 4)
@end

static double Ease(double x) { x = MAX(0, MIN(1, x)); return 0.5 - 0.5 * cos(M_PI * x); }

static NSBezierPath *Stroke(CGFloat w) {
    NSBezierPath *p = [NSBezierPath bezierPath];
    p.lineWidth = w; p.lineCapStyle = NSLineCapStyleRound; p.lineJoinStyle = NSLineJoinStyleRound;
    return p;
}
static void Line(CGFloat x1, CGFloat y1, CGFloat x2, CGFloat y2, CGFloat w) {
    NSBezierPath *p = Stroke(w); [p moveToPoint:NSMakePoint(x1, y1)]; [p lineToPoint:NSMakePoint(x2, y2)]; [p stroke];
}
static void Arc(CGFloat cx, CGFloat cy, CGFloat r, CGFloat a1, CGFloat a2, CGFloat w) {
    NSBezierPath *p = Stroke(w);
    [p appendBezierPathWithArcWithCenter:NSMakePoint(cx, cy) radius:r startAngle:a1 endAngle:a2];
    [p stroke];
}
static void Curve(NSPoint a, NSPoint c1, NSPoint c2, NSPoint b, CGFloat w) {
    NSBezierPath *p = Stroke(w); [p moveToPoint:a]; [p curveToPoint:b controlPoint1:c1 controlPoint2:c2]; [p stroke];
}
static void Dot(CGFloat x, CGFloat y, CGFloat r) {
    [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(x - r, y - r, r * 2, r * 2)] fill];
}
// A short arrow from a to b, for breath and movement cues.
static void Arrow(CGFloat x1, CGFloat y1, CGFloat x2, CGFloat y2, CGFloat w) {
    Line(x1, y1, x2, y2, w);
    double ang = atan2(y2 - y1, x2 - x1), h = 3.2;
    Line(x2, y2, x2 - h * cos(ang - 0.5), y2 - h * sin(ang - 0.5), w);
    Line(x2, y2, x2 - h * cos(ang + 0.5), y2 - h * sin(ang + 0.5), w);
}

@implementation LineFigureView {
    NSTimer *_timer;
    NSDate *_last;
}

- (instancetype)initWithFrame:(NSRect)r { if ((self = [super initWithFrame:r])) _time = -1; return self; }
- (void)dealloc { [_timer invalidate]; }

+ (BOOL)reduceMotion { return NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion; }
- (BOOL)moving { return _animating && ![LineFigureView reduceMotion]; }

- (void)setAnimating:(BOOL)a { _animating = a; [self syncTimer]; [self setNeedsDisplay:YES]; }

- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    for (NSTrackingArea *t in self.trackingAreas) [self removeTrackingArea:t];
    if (_hoverAnimates)
        [self addTrackingArea:[[NSTrackingArea alloc] initWithRect:NSZeroRect
            options:NSTrackingMouseEnteredAndExited | NSTrackingActiveInActiveApp | NSTrackingInVisibleRect owner:self userInfo:nil]];
}
- (void)mouseEntered:(NSEvent *)e { if (_hoverAnimates) { self.time = 0; self.animating = YES; } }
- (void)mouseExited:(NSEvent *)e { if (_hoverAnimates) { self.animating = NO; self.time = -1; } }
- (void)viewDidMoveToWindow { [super viewDidMoveToWindow]; [self syncTimer]; }

// The clock only runs while the drawing is on screen, so a rebuilt page leaves no timers behind.
- (void)syncTimer {
    BOOL run = [self moving] && self.window;
    if (run && !_timer) {
        if (_time < 0) _time = 0;
        _last = [NSDate date];
        __weak LineFigureView *weakSelf = self;
        _timer = [NSTimer timerWithTimeInterval:1.0 / 30 repeats:YES block:^(NSTimer *t) {
            LineFigureView *v = weakSelf;
            if (!v) { [t invalidate]; return; }
            NSDate *now = [NSDate date];
            v->_time += [now timeIntervalSinceDate:v->_last];
            v->_last = now;
            [v setNeedsDisplay:YES];
        }];
        [[NSRunLoop mainRunLoop] addTimer:_timer forMode:NSRunLoopCommonModes];
    } else if (!run && _timer) {
        [_timer invalidate]; _timer = nil;
    }
}

// A pose that explains the exercise on its own, for Reduce Motion and while recording.
- (double)restTime {
    NSDictionary *t = @{@"stretch": @2.5, @"belly": @3.6, @"sustain": @8, @"box": @6, @"trill": @0, @"siren": @2.2, @"hum": @0.5, @"open": @3.2, @"three": @0.6};
    return [t[_kind] doubleValue];
}

- (void)drawRect:(NSRect)dirty {
    NSRect b = self.bounds;
    if (!_plain) {
        [SaffronC(0.07) setFill];
        [[NSBezierPath bezierPathWithRoundedRect:b xRadius:14 yRadius:14] fill];
    }
    CGFloat labelH = _plain ? 0 : 30, side = MIN(b.size.width - (_plain ? 0 : 16), b.size.height - labelH - (_plain ? 0 : 10));
    double t = [self moving] ? MAX(0, _time) : (_time >= 0 ? _time : [self restTime]);
    BOOL live = [self moving] || _time >= 0;
    NSString *label = @"";

    [NSGraphicsContext saveGraphicsState];
    NSAffineTransform *xf = [NSAffineTransform transform];
    [xf translateXBy:NSMidX(b) - side / 2 yBy:labelH + 2];
    [xf scaleBy:side / 100.0];
    [xf concat];
    CGFloat w = 2.2;
    double pulse = 0.45 + 0.45 * fabs(sin(2 * M_PI * 2.5 * t));

    if ([_kind isEqualToString:@"stretch"]) {
        // Arms sweep up over two seconds, hold, then come down. Jaw hangs loose.
        double u = fmod(t, 5), r = u < 2 ? Ease(u / 2) : u < 3 ? 1 : 1 - Ease((u - 3) / 2);
        [Ink() setStroke];
        Arc(50, 82, 7, 0, 360, w);
        [Ink() setFill];
        [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(48.4, 76.6, 3.2, 3.4)] fill];
        Line(50, 75, 50, 42, w);
        Line(50, 42, 42, 10, w); Line(50, 42, 58, 10, w);
        Line(43, 68, 57, 68, w);
        double a = (250 - 145 * r) * M_PI / 180, len = 25;
        Line(43, 68, 43 + len * cos(a), 68 + len * sin(a), w);
        Line(57, 68, 57 - len * cos(a), 68 + len * sin(a), w);
        [SaffronC(0.9) setStroke];
        Arc(43, 69, 5.5, 100, 200, 1.6);
        Arc(57, 69, 5.5, -20, 80, 1.6);
        label = @"Arms up, jaw loose";
    } else if ([_kind isEqualToString:@"belly"] || [_kind isEqualToString:@"sustain"]) {
        // Side view: the belly fills on the in-breath and the shoulders stay put.
        BOOL sustain = [_kind isEqualToString:@"sustain"];
        double inLen = !sustain && _inCount > 0 ? _inCount : 4;
        double outLen = sustain ? 12 : (_outCount > 0 ? _outCount : 6), cyc = inLen + outLen, u = fmod(t, cyc);
        BOOL inhale = u < inLen;
        double fill = inhale ? Ease(u / inLen) : 1 - Ease((u - inLen) / outLen);
        [Ink() setStroke];
        Arc(44, 84, 8, 0, 360, w);
        Curve(NSMakePoint(51.5, 86), NSMakePoint(54, 84.5), NSMakePoint(54, 83.5), NSMakePoint(51.8, 82.5), 1.6);
        Line(43, 76, 43, 70, w);
        Curve(NSMakePoint(37, 70), NSMakePoint(33, 55), NSMakePoint(33, 40), NSMakePoint(34, 26), w);
        Curve(NSMakePoint(49, 70), NSMakePoint(52, 67), NSMakePoint(54, 61), NSMakePoint(53, 56), w);
        CGFloat bx = 56 + 9 * fill;
        Curve(NSMakePoint(53, 56), NSMakePoint(bx, 50), NSMakePoint(bx, 34), NSMakePoint(50, 26), w);
        Line(34, 26, 50, 26, w);
        CGFloat hx = 54.9 + 6.75 * fill;
        Line(43, 67, 44, 50, w); Line(44, 50, hx - 1.5, 43, w);
        Line(hx - 3.5, 46, hx + 0.8, 40.5, w);
        [SaffronC(0.95) setStroke];
        if (inhale) {
            Arrow(72, 86, 59, 84.5, 1.6);
            Arrow(bx + 6, 42, bx + 12, 42, 1.6);
        } else if (sustain) {
            [Ink() setStroke];
            Arc(52.6, 80.6, 1.5, 0, 360, 1.4);
            [SaffronC(pulse + 0.1) setStroke];
            for (int i = 0; i < 3; i++) Arc(53, 80.5, 5 + i * 4.5, -35, 35, 1.6);
        } else {
            Arrow(58, 83, 71, 81, 1.6);
            Arrow(bx + 12, 42, bx + 6, 42, 1.6);
        }
        if (sustain) label = !live ? (_caption.length ? _caption : @"Ahh, steady")
                                   : inhale ? @"Breathe in low" : (_caption.length ? _caption : @"Ahh, steady");
        else label = !live ? [NSString stringWithFormat:@"In for %.0f, out for %.0f", inLen, outLen]
                           : [NSString stringWithFormat:inhale ? @"Breathe in   %d" : @"Breathe out   %d",
                                                        (int)ceil(inhale ? inLen - u : cyc - u)];
    } else if ([_kind isEqualToString:@"box"]) {
        // One side of the square per phase: up = in, across = hold, down = out, back = hold.
        double sideLen = _boxCount > 0 ? _boxCount : 4;
        double u = fmod(t, 4 * sideLen), along = u / (4 * sideLen) * 200;
        NSPoint c[5] = {{25, 22}, {25, 72}, {75, 72}, {75, 22}, {25, 22}};
        [Rule() setStroke];
        NSBezierPath *sq = Stroke(2.4);
        [sq appendBezierPathWithRect:NSMakeRect(25, 22, 50, 50)];
        [sq stroke];
        [SaffronC(1) setStroke];
        NSBezierPath *tr = Stroke(3);
        [tr moveToPoint:c[0]];
        NSPoint head = c[0];
        for (int i = 0; i < 4; i++) {
            double seg = MIN(50, MAX(0, along - i * 50));
            if (seg <= 0) break;
            head = NSMakePoint(c[i].x + (c[i + 1].x - c[i].x) * seg / 50, c[i].y + (c[i + 1].y - c[i].y) * seg / 50);
            [tr lineToPoint:head];
        }
        if (live) { [tr stroke]; [SaffronC(1) setFill]; Dot(head.x, head.y, 3.4); }
        int phase = MIN(3, (int)(u / sideLen));
        int sl = (int)sideLen;
        NSString *word = live ? @[@"In", @"Hold", @"Out", @"Hold"][phase] : [NSString stringWithFormat:@"%d · %d · %d · %d", sl, sl, sl, sl];
        NSString *count = live ? [NSString stringWithFormat:@"%d", (int)ceil(sideLen - fmod(u, sideLen))] : @"";
        NSMutableParagraphStyle *ps = [NSMutableParagraphStyle new]; ps.alignment = NSTextAlignmentCenter;
        NSDictionary *big = @{NSFontAttributeName: Display(live ? 15 : 10), NSForegroundColorAttributeName: Ink(), NSParagraphStyleAttributeName: ps};
        NSDictionary *small = @{NSFontAttributeName: Sans(10, NSFontWeightMedium), NSForegroundColorAttributeName: Muted(), NSParagraphStyleAttributeName: ps};
        [word drawInRect:NSMakeRect(25, live ? 46 : 41, 50, 20) withAttributes:big];
        [count drawInRect:NSMakeRect(25, 32, 50, 14) withAttributes:small];
        label = live ? @"In, hold, out, hold" : [NSString stringWithFormat:@"%d counts each side", sl];
    } else if ([_kind isEqualToString:@"trill"]) {
        // Lower face, cheeks loose; the lips flutter and the buzz shows either side.
        double j = [self moving] ? 0.9 * sin(2 * M_PI * 13 * t) : 0;
        [Ink() setStroke];
        Curve(NSMakePoint(47, 95), NSMakePoint(46, 89), NSMakePoint(44, 84), NSMakePoint(44, 80), 1.8);
        Curve(NSMakePoint(44, 80), NSMakePoint(46, 76.5), NSMakePoint(54, 76.5), NSMakePoint(56, 80), 1.8);
        Curve(NSMakePoint(56, 80), NSMakePoint(56, 84), NSMakePoint(54, 89), NSMakePoint(53, 95), 1.8);
        Curve(NSMakePoint(22, 90), NSMakePoint(13, 62), NSMakePoint(19, 34), NSMakePoint(36, 20), w);
        Curve(NSMakePoint(78, 90), NSMakePoint(87, 62), NSMakePoint(81, 34), NSMakePoint(64, 20), w);
        Curve(NSMakePoint(36, 20), NSMakePoint(43, 13), NSMakePoint(57, 13), NSMakePoint(64, 20), w);
        Curve(NSMakePoint(34, 51), NSMakePoint(40, 55 + j), NSMakePoint(45, 58 + j), NSMakePoint(50, 55.5 + j), w);
        Curve(NSMakePoint(50, 55.5 + j), NSMakePoint(55, 58 + j), NSMakePoint(60, 55 + j), NSMakePoint(66, 51), w);
        Curve(NSMakePoint(34, 51), NSMakePoint(44, 51 + j), NSMakePoint(56, 51 - j), NSMakePoint(66, 51), 1.6);
        Curve(NSMakePoint(34, 51), NSMakePoint(41, 41 - j), NSMakePoint(59, 41 - j), NSMakePoint(66, 51), w);
        [SaffronC([self moving] ? pulse + 0.1 : 0.85) setStroke];
        for (int i = 0; i < 2; i++) { Arc(34, 51, 7 + i * 5, 150, 210, 1.6); Arc(66, 51, 7 + i * 5, -30, 30, 1.6); }
        label = @"brrr, la-la, rrr";
    } else if ([_kind isEqualToString:@"siren"]) {
        // Rounded lips on the left; the dot rides the pitch from a high "wee" down to a low "or".
        double u = fmod(t, 6) / 6;
        [Ink() setStroke];
        NSBezierPath *outer = Stroke(w); [outer appendBezierPathWithOvalInRect:NSMakeRect(8, 40, 24, 26)]; [outer stroke];
        NSBezierPath *inner = Stroke(1.8); [inner appendBezierPathWithOvalInRect:NSMakeRect(14.5, 47, 11, 12)]; [inner stroke];
        NSBezierPath *guide = Stroke(2.2);
        for (int i = 0; i <= 40; i++) {
            double v = i / 40.0;
            NSPoint p = NSMakePoint(42 + 52 * v, 24 + 28 * (1 + cos(M_PI * v)));
            if (i == 0) [guide moveToPoint:p]; else [guide lineToPoint:p];
        }
        [Rule() setStroke]; [guide stroke];
        NSDictionary *tiny = @{NSFontAttributeName: Sans(8, NSFontWeightMedium), NSForegroundColorAttributeName: Muted()};
        [@"wee" drawAtPoint:NSMakePoint(40, 84) withAttributes:tiny];
        [@"or" drawAtPoint:NSMakePoint(86, 12) withAttributes:tiny];
        [SaffronC(1) setStroke];
        NSBezierPath *done = Stroke(3);
        for (int i = 0; i <= (int)(u * 40); i++) {
            double v = i / 40.0;
            NSPoint p = NSMakePoint(42 + 52 * v, 24 + 28 * (1 + cos(M_PI * v)));
            if (i == 0) [done moveToPoint:p]; else [done lineToPoint:p];
        }
        if (live) [done stroke];
        [SaffronC(1) setFill];
        Dot(42 + 52 * u, 24 + 28 * (1 + cos(M_PI * u)), 3.4);
        label = @"High wee, low or";
    } else if ([_kind isEqualToString:@"hum"] || [_kind isEqualToString:@"open"]) {
        // Head and shoulders. Closed lips buzz on "mmm"; for "open" the mouth widens into "ah".
        BOOL opens = [_kind isEqualToString:@"open"];
        double u = fmod(t, 5), o = 0;
        if (opens) o = u < 2 ? 0 : u < 2.6 ? Ease((u - 2) / 0.6) : u < 4.4 ? 1 : 1 - Ease((u - 4.4) / 0.6);
        [Ink() setStroke];
        NSBezierPath *head = Stroke(w); [head appendBezierPathWithOvalInRect:NSMakeRect(35, 50, 30, 38)]; [head stroke];
        Line(45, 50.5, 45, 44, w); Line(55, 50.5, 55, 44, w);
        Curve(NSMakePoint(45, 44), NSMakePoint(36, 40), NSMakePoint(20, 38), NSMakePoint(15, 28), w);
        Curve(NSMakePoint(55, 44), NSMakePoint(64, 40), NSMakePoint(80, 38), NSMakePoint(85, 28), w);
        Line(15, 28, 15, 6, w); Line(85, 28, 85, 6, w);
        if (o < 0.08) {
            Curve(NSMakePoint(45, 60), NSMakePoint(48, 59), NSMakePoint(52, 59), NSMakePoint(55, 60), w);
        } else {
            CGFloat mw = 7 + 2 * o, mh = 1.5 + 7 * o;
            NSBezierPath *m = Stroke(w); [m appendBezierPathWithOvalInRect:NSMakeRect(50 - mw / 2, 60 - mh / 2, mw, mh)]; [m stroke];
        }
        double buzz = [self moving] ? pulse : 0.85;
        [SaffronC(buzz * (1 - o) + 0.05) setStroke];
        Arc(45, 60, 4.5, 150, 210, 1.5); Arc(55, 60, 4.5, -30, 30, 1.5);
        Arc(45, 60, 8, 150, 210, 1.5); Arc(55, 60, 8, -30, 30, 1.5);
        [SaffronC(buzz) setStroke];
        for (int i = 0; i < 3; i++) { Arc(50, 22, 4 + i * 4.5, 25, 155, 1.6); Arc(50, 22, 4 + i * 4.5, 205, 335, 1.6); }
        if (opens) label = !live ? @"mmm, then ah" : (o > 0.5 ? @"ah" : @"mmm");
        else label = _caption.length ? _caption : @"mmm, feel the buzz";
    }
    else if ([_kind isEqualToString:@"three"]) {
        // The same line said three ways: flat, over the top, then the middle one you keep.
        double ph = t * 5;
        NSArray *amps = @[@1.2, @17, @8];
        NSArray *names = @[@"flat", @"wild", @"you"];
        for (int k = 0; k < 3; k++) {
            CGFloat x0 = 6 + k * 31, amp = [amps[k] doubleValue];
            [(k == 2 ? SaffronC(1) : Ink()) setStroke];
            NSBezierPath *wv = Stroke(k == 2 ? 2.6 : 2);
            for (int i = 0; i <= 26; i++) {
                double env = k == 1 ? 0.45 + 0.55 * fabs(sin(i * 0.23 + ph * 0.3)) : 1;
                NSPoint pt = NSMakePoint(x0 + i, 56 + amp * env * sin(i * (k == 1 ? 0.75 : 0.45) + ph));
                if (i == 0) [wv moveToPoint:pt]; else [wv lineToPoint:pt];
            }
            [wv stroke];
            NSMutableParagraphStyle *cp = [NSMutableParagraphStyle new]; cp.alignment = NSTextAlignmentCenter;
            [names[k] drawInRect:NSMakeRect(x0 - 2, 18, 30, 12) withAttributes:@{NSFontAttributeName: Sans(8.5, NSFontWeightSemibold),
                NSForegroundColorAttributeName: k == 2 ? SaffronC(1) : Muted(), NSParagraphStyleAttributeName: cp}];
        }
        label = @"Flat, wild, in between";
    }
    [NSGraphicsContext restoreGraphicsState];
    if (_plain) return;

    NSMutableParagraphStyle *ps = [NSMutableParagraphStyle new];
    ps.alignment = NSTextAlignmentCenter; ps.lineBreakMode = NSLineBreakByTruncatingTail;
    [label drawInRect:NSMakeRect(6, 8, b.size.width - 12, 18)
       withAttributes:@{NSFontAttributeName: Sans(12, NSFontWeightMedium), NSForegroundColorAttributeName: Muted(), NSParagraphStyleAttributeName: ps}];
}
@end

// Every drawing in a grid, for checking them by eye in light and dark mode.
NSView *BoloFigureSheet(void) {
    NSArray *kinds = @[@[@"stretch", @1.2], @[@"belly", @2.4], @[@"box", @5.2], @[@"trill", @0.3],
                       @[@"siren", @2.0], @[@"hum", @0.9], @[@"open", @3.2], @[@"sustain", @7]];
    FlippedView *sheet = [FlippedView new];
    sheet.fill = Paper();
    CGFloat cell = 180, gap = 20;
    sheet.frame = NSMakeRect(0, 0, gap + 4 * (cell + gap), gap + 4 * (cell + 24 + gap));
    for (NSUInteger row = 0; row < 2; row++)
        for (NSUInteger i = 0; i < 8; i++) {
            NSArray *k = kinds[i];
            NSUInteger r = row * 2 + i / 4;
            CGFloat x = gap + (i % 4) * (cell + gap), y = gap + r * (cell + 24 + gap);
            LineFigureView *f = [[LineFigureView alloc] initWithFrame:NSMakeRect(x, y + 22, cell, cell)];
            f.kind = k[0];
            f.time = row ? -1 : [k[1] doubleValue];   // top: mid-animation frame, bottom: the still pose
            [sheet addSubview:f];
            NSTextField *t = Text([NSString stringWithFormat:@"%@%@", k[0], row ? @" (still)" : @""], Sans(12, NSFontWeightSemibold), Muted());
            t.frame = NSMakeRect(x, y, cell, 18);
            [sheet addSubview:t];
        }
    return sheet;
}

// Round record button face: a filled circle with a ring that fills as the time limit runs down.
@interface MicRing : NSView
@property (nonatomic) double progress;
@property (nonatomic) BOOL live;
@end
@implementation MicRing
- (void)setProgress:(double)p { _progress = MAX(0, MIN(1, p)); [self setNeedsDisplay:YES]; }
- (void)drawRect:(NSRect)dirty {
    NSRect b = NSInsetRect(self.bounds, 3, 3);
    NSPoint c = NSMakePoint(NSMidX(b), NSMidY(b));
    CGFloat r = b.size.width / 2;
    NSBezierPath *track = [NSBezierPath bezierPath];
    [track appendBezierPathWithArcWithCenter:c radius:r startAngle:0 endAngle:360];
    track.lineWidth = 4; [Track() setStroke]; [track stroke];
    if (_live && _progress > 0) {
        NSBezierPath *arc = [NSBezierPath bezierPath];
        [arc appendBezierPathWithArcWithCenter:c radius:r startAngle:90 endAngle:90 - 360 * _progress clockwise:YES];
        arc.lineWidth = 4; arc.lineCapStyle = NSLineCapStyleRound;
        [NSColor.systemRedColor setStroke]; [arc stroke];
    }
    [(_live ? NSColor.systemRedColor : SaffronC(1)) setFill];
    [[NSBezierPath bezierPathWithOvalInRect:NSInsetRect(b, 6, 6)] fill];
}
@end

// Small rounded tags in a row, e.g. the exercise name and where the prompt came from.
static CGFloat PillsIn(NSView *card, NSArray<NSString *> *titles, CGFloat x, CGFloat y) {
    CGFloat px = x;
    NSFont *f = Sans(12, NSFontWeightSemibold);
    for (NSString *t in titles) {
        if (![t isKindOfClass:[NSString class]] || !t.length) continue;
        CGFloat w = ceil([t sizeWithAttributes:@{NSFontAttributeName: f}].width) + 22;
        FlippedView *pill = [FlippedView new];
        pill.fill = CoolTint(); pill.radius = 11;
        pill.frame = NSMakeRect(px, y, w, 22);
        NSTextField *l = Text(t, f, Indigo());
        l.frame = NSMakeRect(11, 3, w - 18, 16);
        [pill addSubview:l];
        [card addSubview:pill];
        px += w + 6;
    }
    return y + 22;
}

@interface GymView : FlippedView
- (instancetype)initWithActions:(id<BoloHubActions>)actions;
- (void)reload;
- (void)previewResult:(nullable NSDictionary *)result rep:(nullable NSDictionary *)rep warmupStep:(NSInteger)step;
- (void)previewLesson:(NSString *)lessonId result:(nullable NSDictionary *)result;
- (void)startSession;   // opens the next lesson on your path (or the path chooser)
@property (nonatomic) NSInteger tab;   // 0 Today (warm-up, next lesson, quests), 1 Path, 2 Free practice
@property (nonatomic, copy) void (^onOpenPath)(void);   // the hub switches to the Path tab so its tab bar follows
- (void)practiseRep:(NSDictionary *)rep;   // load a ready-made rep (a line from a coach report) into free practice
@end

@implementation GymView {
    __weak id<BoloHubActions> _actions;
    NSScrollView *_scroll;
    FlippedView *_doc;
    NSTimer *_tick;
    // warm-up
    NSInteger _step;            // -1 when not running
    double _stepLeft;
    BOOL _paused, _warmDone;
    NSTextField *_countdown;
    FlippedView *_bar;
    CGFloat _barW;
    // reps: "free" (any skill) and "lesson" (the path) each keep their own prompt and result
    NSString *_skill, *_lessonId;
    NSMutableDictionary<NSString *, NSNumber *> *_promptIndex;
    NSMutableDictionary<NSString *, NSDictionary *> *_reps, *_results;
    NSMutableDictionary<NSString *, NSString *> *_errors;
    NSString *_recMode;          // which one is recording or being analysed
    BOOL _recording, _analyzing;
    NSDate *_recStart;
    NSTextField *_elapsed;
    MicRing *_ring;
    FlippedView *_livePanel;     // live readings while a voice rep records
    BOOL _customFree;            // free practice holds a line sent from a coach report
    NSDictionary *_liveSpec;
    BOOL _warmToday;
    NSArray *_history;
    NSDictionary *_path, *_game, *_settings, *_unlocks;
    NSDictionary *_figureCounts;   // today's breathing counts for the warm-up drawing being built
    AVAudioPlayer *_coach;          // the guide voice for the current warm-up step
    NSString *_coachNext;           // queued after the theme intro
    NSArray *_gymLog;
    // the optional real-person demo under a drawing; the player outlives rebuilds so playback continues
    NSString *_demoKind;
    AVPlayer *_demoPlayer;
    NSString *_demoFile;
    // celebrations, played once on the next rebuild
    BOOL _celebrate, _streakBump;
    NSUInteger _xpFrom;
}

- (instancetype)initWithActions:(id<BoloHubActions>)actions {
    if ((self = [super initWithFrame:NSZeroRect])) {
        _actions = actions;
        _step = -1;
        _promptIndex = [NSMutableDictionary dictionary];
        _reps = [NSMutableDictionary dictionary];
        _results = [NSMutableDictionary dictionary];
        _errors = [NSMutableDictionary dictionary];
        _scroll = [NSScrollView new];
        _scroll.drawsBackground = NO; _scroll.hasVerticalScroller = YES; _scroll.autohidesScrollers = YES;
        _doc = [FlippedView new];
        _scroll.documentView = _doc;
        [self addSubview:_scroll];
    }
    return self;
}

- (NSArray<NSString *> *)focusSkills {
    NSArray *f = [_path[@"focus"] valueForKey:@"skill"];
    return f.count ? f : @[@"structure", @"assertive"];   // before the baseline: the two most common gaps
}

- (void)refreshState {
    _history = BoloLoadCoachHistory([_actions hubNotesFolder]);
    _path = BoloAdvanceCoachPath(_history, [NSDate date]);
    _settings = [_actions hubGymSettings];
    _unlocks = [_actions hubPathUnlocks];
    NSArray *gymLog = BoloLoadGymLog(nil);
    _gymLog = gymLog;
    _warmToday = NO;
    NSISO8601DateFormatter *iso = [NSISO8601DateFormatter new];
    for (NSDictionary *e in gymLog) {
        id d = e[@"date"];
        NSDate *when = [d isKindOfClass:[NSDate class]] ? d : [d isKindOfClass:[NSString class]] ? [iso dateFromString:d] : nil;
        if ([e[@"kind"] isEqualToString:@"warmup"] && when && [[NSCalendar currentCalendar] isDateInToday:when]) _warmToday = YES;
    }
    _game = BoloGymGame(gymLog, _history, _settings[@"path"], [_path[@"focus"] valueForKey:@"skill"] ?: @[],
                        [_settings[@"goal"] unsignedIntegerValue], [NSDate date]);
}

- (void)reload {
    [self refreshState];
    if (!_skill) _skill = [self focusSkills].firstObject;
    if (!_reps[@"free"] || (!_recMode && !_results[@"free"] && !_customFree)) _reps[@"free"] = BoloGymRep(_skill, _history, [_promptIndex[_skill] unsignedIntegerValue]);
    [self rebuild];
}

- (void)setFrameSize:(NSSize)s {
    [super setFrameSize:s];
    _scroll.frame = self.bounds;
    [self rebuild];
}

- (void)previewResult:(NSDictionary *)result rep:(NSDictionary *)rep warmupStep:(NSInteger)step {
    [self reload];
    if (rep) { _reps[@"free"] = rep; _skill = rep[@"skill"]; }
    if (result) _results[@"free"] = result;
    if (step >= 0) { _step = step; _stepLeft = [BoloGymWarmup()[(NSUInteger)step][@"seconds"] doubleValue] - 12; }
    NSString *fig = step >= 0 ? BoloGymWarmup()[(NSUInteger)step][@"figure"] : nil;
    NSDictionary *demo = getenv("BOLO_DEMO_PREVIEW") ? BoloDemoForFigure(fig) : nil;
    if (demo) {   // preview renders show the demo panel open on its first frame
        _demoPlayer = [AVPlayer playerWithURL:[NSURL fileURLWithPath:demo[@"file"]]];
        _demoFile = demo[@"file"]; _demoKind = fig; _paused = YES;
    }
    [self rebuild];
}

- (void)previewLesson:(NSString *)lessonId result:(NSDictionary *)result {
    [self reload];
    [self openLesson:lessonId];
    NSString *fig = _reps[@"lesson"][@"figure"];
    NSDictionary *demo = getenv("BOLO_DEMO_PREVIEW") ? BoloDemoForFigure(fig) : nil;
    if (demo) {
        _demoPlayer = [AVPlayer playerWithURL:[NSURL fileURLWithPath:demo[@"file"]]];
        _demoFile = demo[@"file"]; _demoKind = fig;
    }
    if (result) _results[@"lesson"] = result;
    if ([result[@"recording"] boolValue]) {   // preview only: show the live panel mid-rep
        [_results removeObjectForKey:@"lesson"];
        _recording = YES; _recMode = @"lesson"; _recStart = [NSDate dateWithTimeIntervalSinceNow:-11];
    }
    [self rebuild];
    if ([result[@"recording"] boolValue]) { _recording = NO; _recMode = nil; }
}

#pragma mark Timer

- (void)ensureTick {
    BOOL need = (_step >= 0 && !_paused) || _recording;
    if (need && !_tick) _tick = [NSTimer scheduledTimerWithTimeInterval:0.2 target:self selector:@selector(tick) userInfo:nil repeats:YES];
    if (!need) { [_tick invalidate]; _tick = nil; }
}

- (void)tick {
    if (_step >= 0 && !_paused) {
        _stepLeft -= 0.2;
        if (_stepLeft <= 0) [self nextStep];
        else {
            _countdown.stringValue = Clock(_stepLeft);
            double total = [BoloGymWarmup()[(NSUInteger)_step][@"seconds"] doubleValue];
            [_bar setFrameSize:NSMakeSize(MAX(6, _barW * (1 - _stepLeft / total)), 6)];
        }
    }
    if (_recording) {
        double el = -[_recStart timeIntervalSinceNow], limit = [_reps[_recMode][@"limit"] doubleValue];
        _elapsed.stringValue = [NSString stringWithFormat:@"Recording  %@ / %@", Clock(el), Clock(limit)];
        _ring.progress = limit > 0 ? el / limit : 0;
        [self fillLivePanel];
        if (el >= limit + 5) [self stopRecording];   // a little grace past the limit, then stop on its own
    }
}

#pragma mark Warm-up

- (void)startWarmup {
    _step = 0; _paused = NO; _warmDone = NO; _stepLeft = [BoloGymWarmup()[0][@"seconds"] doubleValue];
    [self ensureTick]; [self rebuild];
    // The coach opens with today's theme, then talks you through the first step.
    _coachNext = BoloGymWarmup()[0][@"voice"];
    if (![self playCoach:[@"theme-" stringByAppendingString:BoloWarmupTheme([NSDate date])[@"id"]]]) { [self playCoach:_coachNext]; _coachNext = nil; }
}

#pragma mark Coach voice

// Clips live in Resources/Coach (coach/ when the preview tool runs from the project). A missing clip just means silence.
static NSString *CoachClipPath(NSString *key) {
    if (!key.length) return nil;
    NSString *p = [[NSBundle mainBundle] pathForResource:key ofType:@"mp3" inDirectory:@"Coach"];
    if (!p) { NSString *local = [@"coach" stringByAppendingPathComponent:[key stringByAppendingPathExtension:@"mp3"]]; if ([[NSFileManager defaultManager] fileExistsAtPath:local]) p = local; }
    return p;
}

static double CoachClipSeconds(NSString *key) {
    static NSMutableDictionary *cache;
    if (!cache) cache = [NSMutableDictionary dictionary];
    if (cache[key]) return [cache[key] doubleValue];
    NSString *path = CoachClipPath(key);
    double d = path ? [[AVAudioPlayer alloc] initWithContentsOfURL:[NSURL fileURLWithPath:path] error:nil].duration : 0;
    cache[key] = @(d);
    return d;
}

- (BOOL)coachOn {
    id v = [[NSUserDefaults standardUserDefaults] objectForKey:@"BoloCoachVoice"];
    return v ? [v boolValue] : YES;
}

- (BOOL)playCoach:(NSString *)key {
    [_coach stop]; _coach = nil;
    if (![self coachOn]) return NO;
    NSString *path = CoachClipPath(key);
    if (!path) return NO;
    _coach = [[AVAudioPlayer alloc] initWithContentsOfURL:[NSURL fileURLWithPath:path] error:nil];
    _coach.delegate = (id<AVAudioPlayerDelegate>)self;
    BOOL ok = [_coach play];
    // Spoken counts run a little slower than the clock, so the step waits for the coach to finish.
    if (ok && _step >= 0 && ![key hasPrefix:@"theme-"]) _stepLeft = MAX(_stepLeft, _coach.duration + 1.5);
    return ok;
}

- (void)audioPlayerDidFinishPlaying:(AVAudioPlayer *)player successfully:(BOOL)ok {
    if (player != _coach || !_coachNext || _step < 0) return;
    NSString *k = _coachNext; _coachNext = nil;
    [self playCoach:k];
}

- (void)toggleCoach:(NSButton *)b {
    [[NSUserDefaults standardUserDefaults] setBool:b.state == NSControlStateValueOn forKey:@"BoloCoachVoice"];
    if (b.state != NSControlStateValueOn) { [_coach stop]; _coach = nil; _coachNext = nil; }
    else if (_step >= 0 && !_paused) [self playCoach:BoloGymWarmup()[(NSUInteger)_step][@"voice"]];
}

- (void)nextStep {
    [self closeDemo];
    NSArray *steps = BoloGymWarmup();
    if (_step + 1 >= (NSInteger)steps.count) {
        _step = -1; _warmDone = YES;
        [_actions hubLogWarmup];
        [_actions hubPlaySound:@"Glass"];
        NSUInteger oldXP = [_game[@"xpToday"] unsignedIntegerValue];
        BOOL wasActive = [_game[@"activeToday"] boolValue];
        [self refreshState];
        _xpFrom = oldXP;
        _streakBump = !wasActive && [_game[@"activeToday"] boolValue];
    } else {
        _step++;
        _stepLeft = [steps[(NSUInteger)_step][@"seconds"] doubleValue];
        [_actions hubPlaySound:@"Tink"];
        _coachNext = nil;
        [self playCoach:steps[(NSUInteger)_step][@"voice"]];
    }
    if (_step < 0) { [_coach stop]; _coach = nil; _coachNext = nil; }
    [self ensureTick];
    [self rebuild];
    _streakBump = NO; _xpFrom = 0;
}

- (void)pauseWarmup { _paused = !_paused; if (_paused) [_coach pause]; else [_coach play]; [self ensureTick]; [self rebuild]; }
- (void)stopWarmup { [self closeDemo]; [_coach stop]; _coach = nil; _coachNext = nil; _step = -1; [self ensureTick]; [self rebuild]; }
- (void)openVinh { [[NSWorkspace sharedWorkspace] openURL:[NSURL URLWithString:@"https://vinhgiang.com/resources"]]; }

#pragma mark Settings

- (void)reminderToggled:(NSButton *)b { [_actions hubSetGymReminder:b.state == NSControlStateValueOn time:_settings[@"time"]]; [self refreshState]; }
- (void)reminderTimeChanged:(NSDatePicker *)p {
    NSDateFormatter *f = [NSDateFormatter new]; f.dateFormat = @"HH:mm";
    [_actions hubSetGymReminder:[_settings[@"reminder"] boolValue] time:[f stringFromDate:p.dateValue]];
    _settings = [_actions hubGymSettings];
}

- (void)choosePath:(NSButton *)b {
    [_actions hubSetGymPath:b.identifier];
    _lessonId = nil;
    [_reps removeObjectForKey:@"lesson"]; [_results removeObjectForKey:@"lesson"];
    [self refreshState];
    [self rebuild];
}

- (void)switchPath {
    if (_recMode) return;
    [_actions hubSetGymPath:@""];   // progress lives in the log, so nothing is lost by switching
    _lessonId = nil;
    [self refreshState];
    [self rebuild];
}

#pragma mark Lessons and reps

- (void)openLesson:(NSString *)lessonId {
    if (_recMode) return;
    NSDictionary *lesson = BoloGymLesson(lessonId);
    if (!lesson) return;
    [self closeDemo];
    _lessonId = lessonId;
    _reps[@"lesson"] = BoloLessonRep(lesson, [_promptIndex[lessonId] unsignedIntegerValue]);
    [_results removeObjectForKey:@"lesson"]; [_errors removeObjectForKey:@"lesson"];
    [self rebuild];
}

- (void)continuePressed {
    NSString *cur = _game[@"path"][@"current"];
    if ([cur length]) [self openLesson:cur];
}

- (void)startSession {
    self.tab = 0;
    [self reload];
    [self continuePressed];
    [_scroll.contentView scrollToPoint:NSZeroPoint];
}

- (void)closeLesson { if (_recMode) return; [self closeDemo]; _lessonId = nil; [self rebuild]; }

- (void)practiseRep:(NSDictionary *)rep {
    if (_recMode) return;
    [self refreshState];
    self.tab = 2;
    _skill = rep[@"skill"];
    _reps[@"free"] = rep;
    _customFree = YES;
    [_results removeObjectForKey:@"free"]; [_errors removeObjectForKey:@"free"];
    [self rebuild];
    [_scroll.contentView scrollToPoint:NSZeroPoint];
}

- (void)newPrompt:(NSButton *)b {
    if (_recMode) return;
    if (!b.tag) _customFree = NO;
    NSString *mode = b.tag ? @"lesson" : @"free";
    NSString *key = b.tag ? _lessonId : _skill;
    _promptIndex[key] = @([_promptIndex[key] unsignedIntegerValue] + 1);
    _reps[mode] = b.tag ? BoloLessonRep(BoloGymLesson(_lessonId), [_promptIndex[key] unsignedIntegerValue])
                        : BoloGymRep(_skill, _history, [_promptIndex[key] unsignedIntegerValue]);
    [_results removeObjectForKey:mode]; [_errors removeObjectForKey:mode];
    [self rebuild];
}

- (void)recordPressed:(NSButton *)b {
    NSString *mode = b.tag ? @"lesson" : @"free";
    if (_analyzing) return;
    if (_recording) { if ([_recMode isEqualToString:mode]) [self stopRecording]; return; }
    [_demoPlayer pause];   // the mic would pick the demo up
    [_results removeObjectForKey:mode]; [_errors removeObjectForKey:mode];
    NSString *err = [_actions hubStartRep];
    if (err) { _errors[mode] = err; [self rebuild]; return; }
    _recMode = mode;
    _recording = YES;
    _recStart = [NSDate date];
    [self ensureTick];
    [self rebuild];
}

- (void)stopRecording {
    if (!_recording) return;
    _recording = NO;
    _analyzing = YES;
    [self ensureTick];
    [self rebuild];
    NSString *mode = _recMode;
    __weak typeof(self) weakSelf = self;
    [_actions hubFinishRep:_reps[mode] completion:^(NSDictionary *result, NSString *error) {
        GymView *me = weakSelf;
        if (!me) return;
        me->_analyzing = NO;
        me->_recMode = nil;
        if (result) me->_results[mode] = result;
        if (error) me->_errors[mode] = error;
        if ([result[@"passed"] boolValue]) [me->_actions hubPlaySound:@"Glass"];
        NSUInteger oldXP = [me->_game[@"xpToday"] unsignedIntegerValue];
        BOOL wasActive = [me->_game[@"activeToday"] boolValue];
        [me refreshState];
        me->_xpFrom = oldXP;
        me->_celebrate = [result[@"passed"] boolValue];
        me->_streakBump = !wasActive && [me->_game[@"activeToday"] boolValue];
        [me rebuild];
        me->_celebrate = NO; me->_streakBump = NO; me->_xpFrom = 0;
    }];
}

- (void)cancelRecording {
    [_actions hubCancelRep];
    _recording = NO;
    _recMode = nil;
    [self ensureTick];
    [self rebuild];
}

#pragma mark Building

- (void)rebuild {
    for (NSView *v in [_doc.subviews copy]) [v removeFromSuperview];
    _countdown = nil; _bar = nil; _elapsed = nil;
    if (!_game) [self refreshState];
    CGFloat W = MAX(640, _scroll.contentSize.width), w = MIN(W - 88, kPageMax), pad = round((W - w) / 2), y = 24;
    PutIn(_doc, Text(@"Voice gym", Display(34), Ink()), pad, y, 400);
    y += 48;
    y = PutIn(_doc, Para(@"A few minutes a day. Reps are measured on this Mac; the recording is deleted and only the words and numbers are kept.",
                         Sans(14, NSFontWeightRegular), Muted()), pad, y, w) + 18;
    if (self.tab == 2) {
        y = [self buildFreeAtY:y x:pad w:w] + 40;
    } else if (self.tab == 1) {
        y = [self buildPathAtY:y x:pad w:w] + 40;
    } else {
        y = [self buildStatusAtY:y x:pad w:w] + 16;
        y = [self buildCallAtY:y x:pad w:w];
        y = [self buildNextAtY:y x:pad w:w] + 16;
        y = [self buildWarmupAtY:y x:pad w:w] + 16;
        y = [self buildQuestsAtY:y x:pad w:w] + 40;
    }
    [_doc setFrameSize:NSMakeSize(W, MAX(y, _scroll.contentSize.height))];
}

// Icon, big value, small label: one block of the status strip.
- (NSArray *)stat:(NSString *)symbol color:(NSColor *)color value:(NSString *)value label:(NSString *)label in:(NSView *)card x:(CGFloat)x y:(CGFloat)y w:(CGFloat)w {
    NSImageView *iv = [NSImageView imageViewWithImage:Symbol(symbol, 20, color) ?: [NSImage new]];
    iv.frame = NSMakeRect(x, y + 2, 26, 26);
    [card addSubview:iv];
    NSTextField *v = Text(value, Display(21), Ink());
    v.frame = NSMakeRect(x + 32, y, w - 32, 28);
    [card addSubview:v];
    NSTextField *l = Para(label, Sans(12, NSFontWeightRegular), Muted());
    l.frame = NSMakeRect(x + 32, y + 30, w - 32, FieldHeight(l, w - 32));
    [card addSubview:l];
    return @[iv, v];
}

- (CGFloat)buildStatusAtY:(CGFloat)y0 x:(CGFloat)x w:(CGFloat)w {
    NSDictionary *g = _game;
    FlippedView *card = CardBox();
    [_doc addSubview:card];
    CGFloat in = 24, cw = w - in * 2, y = 20;
    NSUInteger milestone = [g[@"milestone"] unsignedIntegerValue];
    if (milestone) {
        FlippedView *ban = [FlippedView new];
        ban.fill = SaffronC(0.22); ban.radius = 12;
        NSTextField *t = Text([NSString stringWithFormat:@"%lu days in a row. That's a habit now.", (unsigned long)milestone], Display(19), Ink());
        t.frame = NSMakeRect(16, 12, cw - 32, 26);
        [ban addSubview:t];
        ban.frame = NSMakeRect(in, y, cw, 50);
        [card addSubview:ban];
        y += 64;
    }
    NSUInteger cols = cw >= 900 ? 4 : 2;
    CGFloat colW = (cw - 12 * (cols - 1)) / cols, rowH = 92;
    // Block i sits at column i % cols, row i / cols.
    CGFloat (^bx)(NSUInteger) = ^CGFloat(NSUInteger i) { return in + (i % cols) * (colW + 12); };
    CGFloat (^by)(NSUInteger) = ^CGFloat(NSUInteger i) { return y + (i / cols) * rowH; };
    NSUInteger streak = [g[@"streak"] unsignedIntegerValue], freezes = [g[@"freezes"] unsignedIntegerValue];
    NSString *streakLabel = [g[@"activeToday"] boolValue] ? @"Done for today" : streak ? @"Practise today to keep it" : @"Practise today to start one";
    if (freezes) streakLabel = [streakLabel stringByAppendingFormat:@". %lu streak freeze%@ saved", (unsigned long)freezes, freezes == 1 ? @"" : @"s"];
    NSArray *streakViews = [self stat:@"flame.fill" color:streak ? SaffronC(1) : Faint() value:streak ? [NSString stringWithFormat:@"%lu-day streak", (unsigned long)streak] : @"No streak yet"
         label:streakLabel in:card x:bx(0) y:by(0) w:colW];
    NSUInteger xp = [g[@"xpToday"] unsignedIntegerValue], goal = [g[@"goal"] unsignedIntegerValue];
    NSArray *xpViews = [self stat:@"bolt.fill" color:Indigo() value:[NSString stringWithFormat:@"%lu / %lu XP", (unsigned long)xp, (unsigned long)goal]
         label:[g[@"goalMet"] boolValue] ? @"Daily goal reached" : @"Today's goal (regular)" in:card x:bx(1) y:by(1) w:colW];
    FlippedView *track = [FlippedView new];
    track.fill = Track(); track.radius = 3;
    track.frame = NSMakeRect(bx(1) + 32, by(1) + 66, colW - 44, 6);
    [card addSubview:track];
    FlippedView *fill = [FlippedView new];
    fill.fill = [g[@"goalMet"] boolValue] ? GoodFill() : Indigo(); fill.radius = 3;
    fill.frame = NSMakeRect(0, 0, MAX(6, (colW - 44) * MIN(1.0, (double)xp / MAX(1, goal))), 6);
    [track addSubview:fill];
    NSString *lg = [g[@"nextLeague"] length] ? [NSString stringWithFormat:@"%@ XP this week. %@ at %@", g[@"weekXP"], g[@"nextLeague"], g[@"nextLeagueAt"]]
                                             : [NSString stringWithFormat:@"%@ XP this week. Top league", g[@"weekXP"]];
    [self stat:@"trophy.fill" color:Gold() value:[NSString stringWithFormat:@"%@ league", g[@"league"]]
         label:[lg stringByAppendingFormat:@". Measured against your usual %@ XP week.", g[@"usualWeekXP"]] in:card x:bx(2) y:by(2) w:colW];
    // Reminder: on or off, and when.
    CGFloat rx = bx(3);
    y = by(3);
    NSImageView *bell = [NSImageView imageViewWithImage:Symbol(@"bell.fill", 20, Muted()) ?: [NSImage new]];
    bell.frame = NSMakeRect(rx, y + 2, 26, 26);
    [card addSubview:bell];
    NSButton *rem = [NSButton checkboxWithTitle:@"Daily reminder" target:self action:@selector(reminderToggled:)];
    rem.state = [_settings[@"reminder"] boolValue] ? NSControlStateValueOn : NSControlStateValueOff;
    rem.frame = NSMakeRect(rx + 32, y + 4, colW - 32, 20);
    [card addSubview:rem];
    NSDatePicker *dp = [NSDatePicker new];
    dp.datePickerElements = NSDatePickerElementFlagHourMinute;
    dp.datePickerStyle = NSDatePickerStyleTextFieldAndStepper;
    NSDateFormatter *f = [NSDateFormatter new]; f.dateFormat = @"HH:mm";
    dp.dateValue = [f dateFromString:_settings[@"time"]] ?: [NSDate date];
    dp.target = self; dp.action = @selector(reminderTimeChanged:);
    dp.enabled = [_settings[@"reminder"] boolValue];
    dp.frame = NSMakeRect(rx + 32, y + 30, 110, 24);
    [card addSubview:dp];
    NSTextField *rl = Text(@"Only if you haven't practised", Sans(11.5, NSFontWeightRegular), Muted());
    rl.frame = NSMakeRect(rx + 32, y + 58, colW - 32, 16);
    [card addSubview:rl];
    y += rowH;
    card.frame = NSMakeRect(x, y0, w, y);
    if (_streakBump) { Pop(streakViews[0], 0.1); Pop(streakViews[1], 0.15); }
    if (_xpFrom < xp && (_xpFrom || _celebrate || _streakBump)) {
        CountUp(xpViews[1], _xpFrom, xp, [NSString stringWithFormat:@"%%lu / %lu XP", (unsigned long)goal]);
        Pop(xpViews[0], 0);
    }
    return y0 + y;
}

- (CGFloat)buildQuestsAtY:(CGFloat)y0 x:(CGFloat)x w:(CGFloat)w {
    FlippedView *card = CardBox();
    [_doc addSubview:card];
    CGFloat in = 24, cw = w - in * 2, y = 20;
    PutIn(card, Text(@"Today's quests", Display(21), Ink()), in, y, 300);
    BOOL chest = [_game[@"chest"] boolValue];
    NSTextField *ch = Text(chest ? @"Chest opened: +15 XP" : @"Clear all three to open the chest: +15 XP", Sans(13, NSFontWeightMedium), chest ? GoodInk() : Muted());
    ch.alignment = NSTextAlignmentRight;
    ch.frame = NSMakeRect(in + cw - 320, y + 6, 320, 18);
    [card addSubview:ch];
    y += 42;
    for (NSDictionary *q in _game[@"quests"]) {
        BOOL done = [q[@"done"] boolValue];
        NSImageView *iv = [NSImageView imageViewWithImage:Symbol(done ? @"checkmark.circle.fill" : @"circle", 18, done ? GoodFill() : Faint()) ?: [NSImage new]];
        iv.frame = NSMakeRect(in, y, 22, 22);
        [card addSubview:iv];
        NSTextField *t = Text(q[@"title"], Sans(14.5, done ? NSFontWeightRegular : NSFontWeightMedium), done ? Muted() : Ink());
        t.frame = NSMakeRect(in + 32, y + 2, cw - 200, 20);
        [card addSubview:t];
        NSTextField *p = Text([q[@"progress"] length] ? q[@"progress"] : @"+5 XP", Sans(12.5, NSFontWeightMedium), Muted());
        p.alignment = NSTextAlignmentRight;
        p.frame = NSMakeRect(in + cw - 160, y + 3, 160, 18);
        [card addSubview:p];
        y += 32;
    }
    y += 8;
    card.frame = NSMakeRect(x, y0, w, y);
    return y0 + y;
}

static NSString *PathTitle(NSString *pid) {
    for (NSDictionary *p in BoloGymPaths()) if ([p[@"id"] isEqualToString:pid]) return p[@"name"];
    return pid;
}

static NSString *SkillLower(NSString *key) {
    for (NSArray *k in BoloCoachSkills()) if ([k[0] isEqualToString:key]) return [k[1] lowercaseString];
    return key;
}

static IllustrationView *PathArt(NSDictionary *p, NSUInteger i, NSRect frame) {
    IllustrationView *art = [IllustrationView new];
    art.art = [@"path-" stringByAppendingString:p[@"id"]];
    art.symbol = p[@"symbol"] ?: @"waveform";
    art.tint = i % 2 ? CoolTint() : SaffronC(0.12);
    art.frame = frame;
    return art;
}

// Paths you can start now, two to a row; buttons line up along each row.
- (CGFloat)openTiles:(NSArray *)paths in:(NSView *)card x:(CGFloat)in y:(CGFloat)y w:(CGFloat)cw {
    CGFloat tw = (cw - 16) / 2;
    NSString *rec = _unlocks[@"recommended"];
    for (NSUInteger row = 0; row * 2 < paths.count; row++) {
        NSMutableArray *tiles = [NSMutableArray array];
        CGFloat th = 0;
        for (NSUInteger i = row * 2; i < MIN(paths.count, row * 2 + 2); i++) {
            NSDictionary *p = paths[i];
            FlippedView *tile = [FlippedView new];
            tile.fill = Soft(); tile.border = CardEdge(); tile.radius = 20;
            IllustrationView *art = PathArt(p, [BoloGymPaths() indexOfObject:p], NSMakeRect(12, 12, tw - 24, round((tw - 24) * 0.56)));
            [tile addSubview:art];
            CGFloat ty = NSMaxY(art.frame) + 18;
            if ([p[@"id"] isEqualToString:rec]) {
                NSDictionary *why = _unlocks[@"reason"];
                NSTextField *badge = Text(@"Unlocked from your meetings", Sans(12, NSFontWeightSemibold), Indigo());
                ty = PutIn(tile, badge, 20, ty, tw - 40) + 2;
                if ([why[@"skill"] length])
                    ty = PutIn(tile, Para([NSString stringWithFormat:@"Your lowest score across your first %@ meetings was %@ (%@ of 10).",
                                           why[@"meetings"], SkillLower(why[@"skill"]), why[@"score"]], Sans(12.5, NSFontWeightRegular), Muted()), 20, ty, tw - 40) + 8;
                else ty += 6;
            }
            ty = PutIn(tile, Text(p[@"name"], Display(22), Ink()), 20, ty, tw - 40) + 4;
            ty = PutIn(tile, Para(p[@"blurb"], Sans(13.5, NSFontWeightRegular), Muted()), 20, ty, tw - 40) + 14;
            NSUInteger un = 0;
            for (NSDictionary *u in p[@"units"]) {
                un++;
                NSTextField *num = Text([NSString stringWithFormat:@"%lu", (unsigned long)un], Sans(11.5, NSFontWeightBold), Muted());
                num.alignment = NSTextAlignmentCenter;
                FlippedView *dot = [FlippedView new]; dot.fill = Track(); dot.radius = 10;
                dot.frame = NSMakeRect(20, ty, 20, 20);
                num.frame = NSMakeRect(0, 2, 20, 16);
                [dot addSubview:num];
                [tile addSubview:dot];
                NSTextField *un1 = Text(u[@"name"], Sans(13.5, NSFontWeightMedium), Ink());
                un1.lineBreakMode = NSLineBreakByTruncatingTail;
                un1.frame = NSMakeRect(50, ty + 1, tw - 70, 18);
                [tile addSubview:un1];
                ty += 28;
            }
            ty += 10;
            NSDictionary *st = BoloGymPathState(p[@"id"], _gymLog ?: @[]);
            NSUInteger done = [st[@"done"] unsignedIntegerValue];
            NSButton *go = Primary(done ? @"Continue this path" : @"Start this path", self, @selector(choosePath:));
            go.identifier = p[@"id"];
            if (done) {
                NSTextField *pr = Text([NSString stringWithFormat:@"%lu of %@ lessons done", (unsigned long)done, st[@"total"]], Sans(13, NSFontWeightSemibold), GoodInk());
                pr.identifier = @"progress";
                [tile addSubview:pr];
                pr.frame = NSMakeRect(PrimaryWidth(go) + 36, ty + 9, tw - PrimaryWidth(go) - 56, 18);
            }
            go.frame = NSMakeRect(20, ty, PrimaryWidth(go), 36);
            [tile addSubview:go];
            ty += 36 + 20;
            tile.frame = NSMakeRect(in + (i % 2) * (tw + 16), y, tw, ty);
            [card addSubview:tile];
            [tiles addObject:tile];
            th = MAX(th, ty);
        }
        for (NSView *t in tiles) {
            [t setFrameSize:NSMakeSize(tw, th)];
            for (NSView *b in t.subviews) {
                if ([b isKindOfClass:[PrimaryButton class]]) [b setFrameOrigin:NSMakePoint(20, th - 56)];
                if ([b.identifier isEqualToString:@"progress"]) [b setFrameOrigin:NSMakePoint(b.frame.origin.x, th - 47)];
            }
        }
        y += th + 16;
    }
    return y;
}

// Paths that open from meetings: what each teaches, and how far you are from opening it.
- (CGFloat)lockedTiles:(NSArray *)paths in:(NSView *)card x:(CGFloat)in y:(CGFloat)y w:(CGFloat)cw {
    NSUInteger counted = [_unlocks[@"counted"] unsignedIntegerValue], first = [_unlocks[@"firstNeeded"] unsignedIntegerValue];
    BOOL firstDone = [_unlocks[@"recommended"] length] > 0;
    NSString *choice = _unlocks[@"choice"];
    FlippedView *rule = [FlippedView new]; rule.fill = Rule();
    rule.frame = NSMakeRect(in, y, cw, 1);
    [card addSubview:rule];
    y += 22;
    PutIn(card, Text(@"Unlock more paths", Display(19), Ink()), in, y, cw);
    y += 30;
    NSString *lead = firstDone
        ? [NSString stringWithFormat:@"Pick one to work towards. It opens after %@ more meetings that Bolo coaches. Meetings you lead or contribute to and webinars you host count; meetings where you mostly listen, webinars you attend and personal calls don't.", _unlocks[@"choiceNeeded"]]
        : [NSString stringWithFormat:@"Let Bolo join your meetings. After %lu coached meetings it unlocks the path that fits you best. %lu of %lu so far.",
           (unsigned long)first, (unsigned long)MIN(counted, first), (unsigned long)first];
    y = PutIn(card, Para(lead, Sans(14, NSFontWeightRegular), Muted()), in, y, cw) + 12;
    if (!firstDone && counted == 0) {
        NSButton *join = [NSButton buttonWithTitle:@"Meeting settings" target:self action:@selector(showMeetingSettings)];
        join.bezelStyle = NSBezelStyleRounded;
        [join sizeToFit];
        join.frame = NSMakeRect(in, y, join.frame.size.width + 12, 28);
        [card addSubview:join];
        y += 28 + 14;
    }
    NSUInteger cols = cw >= 760 ? 3 : 2;
    CGFloat gap = 14, tw = floor((cw - gap * (cols - 1)) / cols);
    for (NSUInteger row = 0; row * cols < paths.count; row++) {
        NSMutableArray *tiles = [NSMutableArray array];
        CGFloat th = 0;
        for (NSUInteger i = row * cols; i < MIN(paths.count, (row + 1) * cols); i++) {
            NSDictionary *p = paths[i];
            BOOL working = [choice isEqualToString:p[@"id"]];
            FlippedView *tile = [FlippedView new];
            tile.fill = Soft(); tile.border = working ? SaffronC(1) : CardEdge(); tile.radius = 18;
            IllustrationView *art = PathArt(p, [BoloGymPaths() indexOfObject:p], NSMakeRect(10, 10, tw - 20, round((tw - 20) * 0.42)));
            art.alphaValue = working ? 0.9 : 0.45;
            [tile addSubview:art];
            FlippedView *chip = [FlippedView new];
            chip.fill = Card(); chip.radius = 14; chip.border = CardEdge();
            chip.frame = NSMakeRect(tw - 46, 18, 28, 28);
            NSImageView *lk = [NSImageView imageViewWithImage:Symbol(working ? @"lock.open.fill" : @"lock.fill", 12, working ? SaffronC(1) : Muted()) ?: [NSImage new]];
            lk.frame = NSMakeRect(5, 5, 18, 18);
            [chip addSubview:lk];
            [tile addSubview:chip];
            CGFloat ty = NSMaxY(art.frame) + 14;
            ty = PutIn(tile, Text(p[@"name"], Display(18), Ink()), 16, ty, tw - 32) + 4;
            ty = PutIn(tile, Para(p[@"blurb"], Sans(12.5, NSFontWeightRegular), Muted()), 16, ty, tw - 32) + 12;
            if (working) {
                NSUInteger n = [_unlocks[@"choiceCount"] unsignedIntegerValue], need = [_unlocks[@"choiceNeeded"] unsignedIntegerValue];
                ty = PutIn(tile, Text([NSString stringWithFormat:@"%lu of %lu meetings", (unsigned long)n, (unsigned long)need], Sans(12.5, NSFontWeightSemibold), Ink()), 16, ty, tw - 32) + 6;
                FlippedView *track = [FlippedView new]; track.fill = Track(); track.radius = 3;
                track.frame = NSMakeRect(16, ty, tw - 32, 6);
                FlippedView *fillv = [FlippedView new]; fillv.fill = SaffronC(1); fillv.radius = 3;
                fillv.frame = NSMakeRect(0, 0, round((tw - 32) * n / MAX(need, 1)), 6);
                [track addSubview:fillv];
                [tile addSubview:track];
                ty += 6 + 16;
            } else if (firstDone) {
                NSButton *pick = [NSButton buttonWithTitle:choice.length ? @"Work towards this instead" : @"Work towards this" target:self action:@selector(pickUnlock:)];
                pick.bezelStyle = NSBezelStyleRounded;
                pick.identifier = p[@"id"];
                if (choice.length) pick.toolTip = @"Your meeting count starts again from zero.";
                [pick sizeToFit];
                pick.frame = NSMakeRect(14, ty, pick.frame.size.width + 8, 28);
                [tile addSubview:pick];
                ty += 28 + 14;
            } else {
                ty = PutIn(tile, Text(@"Opens from your meetings", Sans(12.5, NSFontWeightMedium), Muted()), 16, ty, tw - 32) + 14;
            }
            tile.frame = NSMakeRect(in + (i % cols) * (tw + gap), y, tw, ty);
            [card addSubview:tile];
            [tiles addObject:tile];
            th = MAX(th, ty);
        }
        for (NSView *t in tiles) {
            CGFloat d = th - t.frame.size.height;
            [t setFrameSize:NSMakeSize(tw, th)];
            for (NSView *b in t.subviews) if ([b isKindOfClass:[NSButton class]]) [b setFrameOrigin:NSMakePoint(b.frame.origin.x, b.frame.origin.y + d)];
        }
        y += th + gap;
    }
    return y + 6;
}

- (void)pickUnlock:(NSButton *)b {
    [_actions hubChooseUnlock:b.identifier];
    [self refreshState];
    [self rebuild];
}

- (void)showMeetingSettings { [[NSNotificationCenter defaultCenter] postNotificationName:@"BoloShowSettings" object:nil]; }

- (CGFloat)buildPathAtY:(CGFloat)y0 x:(CGFloat)x w:(CGFloat)w {
    FlippedView *card = CardBox();
    [_doc addSubview:card];
    CGFloat in = 24, cw = w - in * 2, y = 20;
    NSDictionary *ps = _game[@"path"];
    if (![ps[@"id"] length]) {
        PutIn(card, Text(@"Choose a path", Display(21), Ink()), in, y, 300);
        y += 34;
        y = PutIn(card, Para(@"Paths run on their own, whatever happens in your meetings. One at a time keeps each day short; you can switch later and keep your progress.",
                             Sans(14, NSFontWeightRegular), Muted()), in, y, cw) + 14;
        NSMutableArray *open = [NSMutableArray array], *locked = [NSMutableArray array];
        for (NSDictionary *p in BoloGymPaths()) [BoloPathIsOpen(_unlocks, p[@"id"]) ? open : locked addObject:p];
        y = [self openTiles:open in:card x:in y:y w:cw] + 8;
        if (locked.count) y = [self lockedTiles:locked in:card x:in y:y w:cw];
        card.frame = NSMakeRect(x, y0, w, y + 4);
        return y0 + y + 4;
    }

    PutIn(card, Text([ps[@"name"] stringByAppendingString:@" path"], Display(21), Ink()), in, y, cw - 300);
    NSTextField *prog = Text([NSString stringWithFormat:@"%@ of %@ lessons", ps[@"done"], ps[@"total"]], Sans(13, NSFontWeightMedium), Muted());
    prog.alignment = NSTextAlignmentRight;
    prog.frame = NSMakeRect(in + cw - 300, y + 6, 190, 18);
    [card addSubview:prog];
    NSButton *sw = Secondary(@"Switch path", self, @selector(switchPath));
    sw.image = Symbol(@"arrow.left.arrow.right", 12, Ink());
    CGFloat sww = PrimaryWidth(sw);
    sw.frame = NSMakeRect(in + cw - sww, y - 2, sww, 36);
    sw.toolTip = @"See every path. Your progress on this one is kept.";
    [card addSubview:sw];
    prog.frame = NSMakeRect(in + cw - sww - 16 - 190, y + 6, 190, 18);
    y += 44;

    if (_lessonId) y = [self buildLessonPanelIn:card y:y x:in w:cw] + 16;

    // Every unit and its lessons as plain line items: what's done, what's next, how long each takes.
    __weak typeof(self) weakSelf = self;
    NSUInteger cols = cw >= 980 ? 5 : cw >= 700 ? 3 : 2;
    CGFloat labelW = cw >= 700 ? 220 : cw, gridX = cw >= 700 ? in + labelW + 16 : in, gridW = cw >= 700 ? cw - labelW - 16 : cw;
    CGFloat gap = 8, itemW = floor((gridW - gap * (cols - 1)) / cols), itemH = 58;
    NSUInteger ui = 0;
    for (NSDictionary *u in ps[@"units"]) {
        ui++;
        NSArray *nodes = u[@"nodes"];
        NSUInteger doneHere = 0; BOOL hasCurrent = NO;
        for (NSDictionary *nd in nodes) { if ([nd[@"status"] isEqualToString:@"done"]) doneHere++; if ([nd[@"status"] isEqualToString:@"current"]) hasCurrent = YES; }
        FlippedView *rule = [FlippedView new]; rule.fill = Rule();
        rule.frame = NSMakeRect(in, y, cw, 1);
        [card addSubview:rule];
        y += 14;
        CGFloat rowTop = y;
        NSTextField *un = Text([NSString stringWithFormat:@"Unit %lu", (unsigned long)ui], Sans(12, NSFontWeightSemibold), hasCurrent ? Indigo() : Muted());
        un.frame = NSMakeRect(in, y, labelW, 16);
        [card addSubview:un];
        NSTextField *nm = Para(u[@"name"], Sans(15, NSFontWeightSemibold), Ink());
        CGFloat nh = FieldHeight(nm, labelW - 8);
        nm.frame = NSMakeRect(in, y + 18, labelW - 8, nh);
        [card addSubview:nm];
        NSString *prog = [u[@"done"] boolValue] ? @"Done" : [NSString stringWithFormat:@"%lu of %lu done", (unsigned long)doneHere, (unsigned long)nodes.count];
        NSTextField *pg = Text(prog, Sans(12.5, NSFontWeightMedium), [u[@"done"] boolValue] ? GoodInk() : Muted());
        pg.frame = NSMakeRect(in, y + 22 + nh, labelW, 16);
        [card addSubview:pg];
        CGFloat labelH = 22 + nh + 20;
        if (cw < 700) y += labelH + 6;
        CGFloat gy = y;
        for (NSUInteger i = 0; i < nodes.count; i++) {
            NSDictionary *nd = nodes[i];
            NSDictionary *lesson = BoloGymLesson(nd[@"id"]);
            NSString *status = nd[@"status"];
            BOOL cp = [nd[@"checkpoint"] boolValue], here = [nd[@"id"] isEqualToString:_lessonId];
            BOOL done = [status isEqualToString:@"done"], current = [status isEqualToString:@"current"], locked = [status isEqualToString:@"locked"];
            PathNode *item = [PathNode new];
            item.radius = 12;
            item.fill = here ? SaffronC(0.16) : current ? CoolTint() : Soft();
            item.border = here ? SaffronC(1) : nil;
            item.lessonId = nd[@"id"];
            item.clickable = !locked || cp;   // checkpoints stay open: pass one to skip its unit
            item.onClick = ^(NSString *lid) { [weakSelf openLesson:lid]; };
            item.toolTip = item.clickable ? (cp ? @"Checkpoint: pass it to skip the rest of this unit" : @"Open this lesson")
                                          : @"Finish the lessons before this one, or pass the unit checkpoint";
            item.frame = NSMakeRect(gridX + (i % cols) * (itemW + gap), gy + (i / cols) * (itemH + gap), itemW, itemH);
            NSString *sym = done ? @"checkmark.circle.fill" : current ? @"circle.inset.filled" : cp ? @"flag" : @"lock";
            NSColor *sc = done ? GoodFill() : current ? Indigo() : Faint();
            NSImageView *iv = [NSImageView imageViewWithImage:Symbol(sym, 13, sc) ?: [NSImage new]];
            iv.frame = NSMakeRect(10, 10, 18, 18);
            [item addSubview:iv];
            NSTextField *tt = Text(nd[@"title"], Sans(13, current || here ? NSFontWeightSemibold : NSFontWeightMedium), locked && !cp ? Muted() : Ink());
            tt.lineBreakMode = NSLineBreakByTruncatingTail;
            tt.frame = NSMakeRect(32, 10, itemW - 40, 18);
            [item addSubview:tt];
            NSString *meta = cp ? [NSString stringWithFormat:@"Checkpoint · %@", Clock([lesson[@"limit"] doubleValue])]
                                : [NSString stringWithFormat:@"%@%@", Clock([lesson[@"limit"] doubleValue]), current ? @" · up next" : @""];
            NSTextField *mt = Text(meta, Sans(12, NSFontWeightRegular), current ? Indigo() : Muted());
            mt.frame = NSMakeRect(32, 30, itemW - 40, 16);
            [item addSubview:mt];
            [card addSubview:item];
        }
        NSUInteger rowsN = (nodes.count + cols - 1) / cols;
        CGFloat gridH = rowsN * (itemH + gap) - gap;
        y = cw < 700 ? gy + gridH + 16 : rowTop + MAX(labelH, gridH) + 16;
    }
    card.frame = NSMakeRect(x, y0, w, y + 8);
    return y0 + y + 8;
}

// Today: one thing to practise from your latest call, until you do it or wave it away.
static NSString *const kDismissedCalls = @"BoloDismissedCallCards";

- (NSDictionary *)callSuggestion {
    NSMutableArray *open = [NSMutableArray array];
    for (NSDictionary *p in BoloGymPaths()) if (BoloPathIsOpen(_unlocks ?: @{}, p[@"id"])) [open addObject:p[@"id"]];
    NSDictionary *c = BoloCallSuggestion(_history ?: @[], _settings[@"path"], open, _gymLog ?: @[], [NSDate date]);
    NSArray *gone = [[NSUserDefaults standardUserDefaults] arrayForKey:kDismissedCalls] ?: @[];
    return c && ![gone containsObject:c[@"dir"]] ? c : nil;
}

- (CGFloat)buildCallAtY:(CGFloat)y0 x:(CGFloat)x w:(CGFloat)w {
    NSDictionary *c = [self callSuggestion];
    if (!c) return y0;
    FlippedView *card = CardBox();
    card.border = [c[@"done"] boolValue] ? CardEdge() : SaffronC(0.9);
    [_doc addSubview:card];
    CGFloat in = 24, cw = w - in * 2, y = 20;
    NSDateFormatter *df = [NSDateFormatter new];
    df.dateFormat = [[NSCalendar currentCalendar] isDateInToday:c[@"date"]] ? @"'today at' h:mm a" : @"'yesterday at' h:mm a";
    if (![[NSCalendar currentCalendar] isDateInToday:c[@"date"]] && ![[NSCalendar currentCalendar] isDateInYesterday:c[@"date"]]) df.dateFormat = @"EEE 'at' h:mm a";
    NSString *head = [NSString stringWithFormat:@"From your last call: %@, %@", c[@"title"], [df stringFromDate:c[@"date"]]];
    NSTextField *k = Text(head, Sans(12.5, NSFontWeightSemibold), Indigo());
    k.lineBreakMode = NSLineBreakByTruncatingTail;
    k.frame = NSMakeRect(in, y, cw - 40, 18);
    [card addSubview:k];
    NSButton *x0 = [NSButton buttonWithImage:Symbol(@"xmark", 11, Muted()) ?: [NSImage new] target:self action:@selector(dismissCall)];
    x0.bordered = NO; x0.toolTip = @"Hide this suggestion";
    x0.frame = NSMakeRect(in + cw - 22, y - 2, 22, 22);
    [card addSubview:x0];
    y += 26;
    if ([c[@"done"] boolValue]) {
        y = PutIn(card, Text([NSString stringWithFormat:@"Done: you practised %@ from this call. +10 XP.", [SkillLabel(c[@"skill"]) lowercaseString]],
                             Sans(15, NSFontWeightSemibold), GoodInk()), in, y, cw) + 18;
        card.frame = NSMakeRect(x, y0, w, y);
        return y0 + y + 16;
    }
    NSString *what = [c[@"bbgPart"] length] ? [NSString stringWithFormat:@"\u201C%@\u201D slipped in two of your last three calls", c[@"bbgPart"]]
                   : c[@"score"] ? [NSString stringWithFormat:@"%@ was your lowest score (%@ of 10)", SkillLabel(c[@"skill"]), c[@"score"]]
                                 : [NSString stringWithFormat:@"%@ is worth a few minutes", SkillLabel(c[@"skill"])];
    y = PutIn(card, Para(what, Display(21), Ink()), in, y, cw - 220) + 8;
    if ([c[@"said"] length]) {
        NSString *q = [c[@"at"] length] ? [NSString stringWithFormat:@"At %@ you said: \u201C%@\u201D", c[@"at"], c[@"said"]]
                                         : [NSString stringWithFormat:@"You said: \u201C%@\u201D", c[@"said"]];
        y = PutIn(card, Para(q, Sans(14, NSFontWeightRegular), Muted()), in, y, cw - 220) + 4;
    }
    NSString *plan = [c[@"lessonId"] length]
        ? ([c[@"onYourPath"] boolValue] ? [NSString stringWithFormat:@"Practise it with \u201C%@\u201D, the next %@ lesson on your path.", c[@"lessonTitle"], [SkillLabel(c[@"skill"]) lowercaseString]]
                                        : [NSString stringWithFormat:@"Practise it with \u201C%@\u201D from %@. Your own path stays as it is.", c[@"lessonTitle"], c[@"pathName"]])
        : @"Say that line again, the stronger way. The coach has a version ready.";
    y = PutIn(card, Para(plan, Sans(14, NSFontWeightMedium), Ink()), in, y + 4, cw - 220) + 18;
    NSButton *go = Primary(@"Practise now  +10 XP", self, @selector(practiseCall));
    CGFloat gw = PrimaryWidth(go);
    go.frame = NSMakeRect(in + cw - gw, 46, gw, 40);
    [card addSubview:go];
    y = MAX(y, 46 + 40 + 20);
    card.frame = NSMakeRect(x, y0, w, y);
    return y0 + y + 16;
}

- (void)dismissCall {
    NSDictionary *c = [self callSuggestion];
    if (!c) return;
    NSArray *gone = [[NSUserDefaults standardUserDefaults] arrayForKey:kDismissedCalls] ?: @[];
    gone = [[gone arrayByAddingObject:c[@"dir"]] subarrayWithRange:NSMakeRange(MAX(0, (NSInteger)gone.count + 1 - 30), MIN(30, gone.count + 1))];
    [[NSUserDefaults standardUserDefaults] setObject:gone forKey:kDismissedCalls];
    [self rebuild];
}

- (void)openPathTab { if (self.onOpenPath) self.onOpenPath(); }

- (void)practiseCall {
    if (_recMode) return;
    NSDictionary *c = [self callSuggestion];
    if (!c) return;
    if ([c[@"lessonId"] length] && [c[@"onYourPath"] boolValue]) {
        self.tab = 1;
        [self openLesson:c[@"lessonId"]];
        NSMutableDictionary *r = [_reps[@"lesson"] mutableCopy];
        r[@"fromCall"] = c[@"dir"];
        _reps[@"lesson"] = r;
        [self rebuild];
        return;
    }
    NSMutableDictionary *rep;
    if ([c[@"lessonId"] length]) {
        // A lesson from another path runs as free practice, so your own path doesn't change.
        rep = [BoloLessonRep(BoloGymLesson(c[@"lessonId"]), 0) mutableCopy];
        [rep removeObjectForKey:@"lessonId"];
        rep[@"source"] = [NSString stringWithFormat:@"From %@", c[@"pathName"]];
    } else {
        rep = [@{@"skill": c[@"skill"], @"title": @"Say it better", @"source": @"From your meeting",
                 @"how": [NSString stringWithFormat:@"Say this line again out loud, the stronger way. The coach's version: \"%@\"", c[@"better"] ?: @""],
                 @"prompt": c[@"said"] ?: @"", @"prompts": @[c[@"said"] ?: @""], @"limit": @45, @"needsClaude": @YES} mutableCopy];
    }
    rep[@"fromCall"] = c[@"dir"];
    [self practiseRep:rep];
}

// Today: the next lesson on your path, one click away; the full lesson opens right here.
- (CGFloat)buildNextAtY:(CGFloat)y0 x:(CGFloat)x w:(CGFloat)w {
    FlippedView *card = CardBox();
    [_doc addSubview:card];
    CGFloat in = 24, cw = w - in * 2, y = 20;
    NSDictionary *ps = _game[@"path"];
    if (![ps[@"id"] length]) {
        PutIn(card, Text(@"Pick a path", Display(21), Ink()), in, y, cw - 190);
        y += 34;
        y = PutIn(card, Para(@"Voice, career, presenting, sales and more. Choose what to work on first.", Sans(14, NSFontWeightRegular), Muted()), in, y, cw - 190) + 20;
        __weak typeof(self) weakSelf = self;
        void (^open)(void) = ^{ typeof(self) me = weakSelf; if (me && me.onOpenPath) me.onOpenPath(); };
        // The whole card is the button; the visible one just says so.
        BlockButton *whole = [BlockButton withTitle:@"" image:nil handler:^(BlockButton *b) { open(); }];
        whole.bordered = NO; whole.transparent = YES;
        whole.frame = NSMakeRect(0, 0, w, y);
        whole.toolTip = @"Open the Path tab";
        [card addSubview:whole];
        NSButton *go = Primary(@"Choose a path", self, @selector(openPathTab));
        [go sizeToFit];
        CGFloat gw = MAX(150, go.frame.size.width + 28);
        go.frame = NSMakeRect(in + cw - gw, (y - 36) / 2, gw, 36);
        [card addSubview:go];
        card.frame = NSMakeRect(x, y0, w, y);
        return y0 + y;
    }
    if (_lessonId) {
        y = [self buildLessonPanelIn:card y:y x:in w:cw] + 14;
        card.frame = NSMakeRect(x, y0, w, y);
        return y0 + y;
    }
    NSString *cur = ps[@"current"];
    NSDictionary *curL = [cur length] ? BoloGymLesson(cur) : nil;
    NSString *unitName = @"";
    for (NSDictionary *u in ps[@"units"]) for (NSDictionary *nd in u[@"nodes"]) if ([nd[@"id"] isEqualToString:cur]) unitName = u[@"name"];
    NSTextField *k = Text([NSString stringWithFormat:@"Next on your %@ path", [ps[@"name"] lowercaseString]], Sans(12.5, NSFontWeightSemibold), Indigo());
    k.frame = NSMakeRect(in, y, cw, 17);
    [card addSubview:k];
    y += 22;
    PutIn(card, Text(curL ? curL[@"title"] : @"Path complete", Display(26), Ink()), in, y, cw - 220);
    y += 38;
    if (curL) y = PutIn(card, Para([NSString stringWithFormat:@"%@ · %@ · %@ of %@ lessons done", unitName, Clock([curL[@"limit"] doubleValue]), ps[@"done"], ps[@"total"]],
                                   Sans(13.5, NSFontWeightRegular), Muted()), in, y, cw - 220) + 4;
    NSButton *go = Primary(curL ? @"Open lesson" : @"Path complete", self, @selector(continuePressed));
    go.image = curL ? Symbol(@"play.fill", 12, OnAccent()) : nil;
    go.enabled = curL != nil;
    go.frame = NSMakeRect(in + cw - PrimaryWidth(go) - 8, 34, PrimaryWidth(go) + 8, 40);
    [card addSubview:go];
    y += 18;
    card.frame = NSMakeRect(x, y0, w, y);
    return y0 + y;
}

- (CGFloat)buildLessonPanelIn:(NSView *)card y:(CGFloat)y x:(CGFloat)in w:(CGFloat)cw {
    NSDictionary *lesson = BoloGymLesson(_lessonId);
    FlippedView *panel = [FlippedView new];
    panel.fill = Soft(); panel.border = Rule(); panel.radius = 14;
    [card addSubview:panel];
    CGFloat px = 18, pw = cw - 36, py = 16;
    NSString *pass = lesson[@"pass"][@"minScore"] ? [NSString stringWithFormat:@"Pass: a coach score of %@ or more", lesson[@"pass"][@"minScore"]]
                   : [lesson[@"pass"][@"minTargets"] intValue] >= 99 ? @"Pass: hit every target"
                   : [NSString stringWithFormat:@"Pass: hit %@ of the targets", lesson[@"pass"][@"minTargets"]];
    if ([lesson[@"strictTime"] boolValue]) pass = [pass stringByAppendingFormat:@", inside %@ seconds", lesson[@"limit"]];
    PutIn(panel, Text(lesson[@"title"], Display(22), Ink()), px, py, pw - 90);
    NSButton *close = [NSButton buttonWithTitle:@"Close" target:self action:@selector(closeLesson)];
    close.bezelStyle = NSBezelStyleRounded; close.controlSize = NSControlSizeSmall;
    [close sizeToFit];
    close.frame = NSMakeRect(px + pw - close.frame.size.width - 8, py + 2, close.frame.size.width + 8, 24);
    [panel addSubview:close];
    py += 34;
    py = PutIn(panel, Text(pass, Sans(12.5, NSFontWeightMedium), Indigo()), px, py, pw) + 8;
    NSDictionary *res = _results[@"lesson"];
    if (res[@"passed"]) {
        BOOL ok = [res[@"passed"] boolValue];
        FlippedView *ban = [FlippedView new];
        ban.fill = ok ? GoodTint() : WarnTint(); ban.radius = 10;
        NSString *msg = ok ? [NSString stringWithFormat:@"Lesson passed. +%@ XP", res[@"xp"]]
                           : [NSString stringWithFormat:@"Not yet. +%@ XP for the rep. Try it again.", res[@"xp"]];
        NSTextField *t = Text(msg, Display(18), Ink());
        t.frame = NSMakeRect(14, 11, pw - 180, 24);
        [ban addSubview:t];
        if (ok && [_game[@"path"][@"current"] length]) {
            NSButton *next = Primary(@"Next lesson", self, @selector(continuePressed));
            next.font = Sans(13, NSFontWeightSemibold);
            CGFloat nw = PrimaryWidth(next);
            next.frame = NSMakeRect(pw - nw - 12, 9, nw, 28);
            [ban addSubview:next];
        }
        // The verdict goes first, above the prompt and details.
        ban.frame = NSMakeRect(px, py, pw, 46);
        [panel addSubview:ban];
        if (ok && _celebrate) {
            Pop(ban, 0.05);
            CountUp(t, 0, [res[@"xp"] unsignedIntegerValue], @"Lesson passed. +%lu XP");
        }
        py += 58;
    }
    py = [self buildRepPanel:@"lesson" in:panel y:py x:px w:pw];
    panel.frame = NSMakeRect(in, y, cw, py + 6);
    return y + py + 6;
}

// Instructions with the exercise's line drawing beside them (or above them when the card is narrow).
// The drawing stands still while recording or paused, so it doesn't pull attention mid-rep.
// Under the drawing, "Watch a demo" opens a short clip of a real person doing the move.
- (CGFloat)putHow:(NSString *)how font:(NSFont *)font figure:(nullable NSString *)kind caption:(nullable NSString *)caption time:(double)t
        animating:(BOOL)animating in:(NSView *)card y:(CGFloat)y x:(CGFloat)x w:(CGFloat)w {
    if (!kind.length) return PutIn(card, Para(how, font, Ink()), x, y, w);
    CGFloat fw = 160, fh = 176;
    LineFigureView *f = [[LineFigureView alloc] initWithFrame:NSZeroRect];
    f.kind = kind; f.caption = caption;
    f.inCount = [_figureCounts[@"in"] doubleValue]; f.outCount = [_figureCounts[@"out"] doubleValue]; f.boxCount = [_figureCounts[@"count"] doubleValue];
    if (animating) f.time = t;
    NSDictionary *demo = BoloDemoForFigure(kind);
    BOOL open = demo && [_demoKind isEqualToString:kind];
    NSButton *link = nil;
    if (demo) {
        BOOL have = [[NSFileManager defaultManager] fileExistsAtPath:demo[@"file"]];
        NSString *title = !have ? @"Watch on YouTube" : open ? @"Hide demo" : @"Watch a demo";
        link = [NSButton buttonWithTitle:title target:self action:@selector(demoPressed:)];
        link.bordered = NO;
        link.identifier = kind;
        link.attributedTitle = [[NSAttributedString alloc] initWithString:title
            attributes:@{NSFontAttributeName: Sans(12.5, NSFontWeightSemibold), NSForegroundColorAttributeName: Indigo()}];
        link.image = Symbol(have ? (open ? @"chevron.up" : @"play.circle") : @"arrow.up.right.square", 12, Indigo());
        link.imagePosition = NSImageLeft;
        [link sizeToFit];
    }
    CGFloat linkH = link ? 26 : 0, bottom;
    if (open) return [self putDemo:demo how:how font:font link:link in:card y:y x:x w:w];
    if (w < 440) {
        f.frame = NSMakeRect(x, y, fw, fh);
        [card addSubview:f];
        if (link) { link.frame = NSMakeRect(x, y + fh + 4, link.frame.size.width + 6, 20); [card addSubview:link]; }
        bottom = PutIn(card, Para(how, font, Ink()), x, y + fh + linkH + 12, w);
    } else {
        f.frame = NSMakeRect(x + w - fw, y, fw, fh);
        [card addSubview:f];
        if (link) {
            CGFloat lw = link.frame.size.width + 6;
            link.frame = NSMakeRect(x + w - fw + (fw - lw) / 2, y + fh + 4, lw, 20);
            [card addSubview:link];
        }
        bottom = MAX(PutIn(card, Para(how, font, Ink()), x, y, w - fw - 20), y + fh + linkH);
    }
    f.animating = animating;
    return bottom;
}

// With the demo open, the clip takes the drawing's place (larger), so the text keeps its column
// and nothing leaves a gap. Narrow cards stack text, clip, then the links.
- (CGFloat)putDemo:(NSDictionary *)demo how:(NSString *)how font:(NSFont *)font link:(NSButton *)link
                in:(NSView *)card y:(CGFloat)y x:(CGFloat)x w:(CGFloat)w {
    BOOL narrow = w < 640;
    CGFloat vw = narrow ? MIN(w, 560) : MIN(round(w * 0.5), 520), vh = round(vw * 9 / 16);
    CGFloat vx = narrow ? x : x + w - vw, vy = y, textBottom;
    if (narrow) { textBottom = PutIn(card, Para(how, font, Ink()), x, y, w); vy = textBottom + 14; }
    else textBottom = PutIn(card, Para(how, font, Ink()), x, y, w - vw - 24);
    AVPlayerView *pv = [[AVPlayerView alloc] initWithFrame:NSMakeRect(vx, vy, vw, vh)];
    pv.controlsStyle = AVPlayerViewControlsStyleInline;
    pv.wantsLayer = YES; pv.layer.cornerRadius = 12; pv.layer.masksToBounds = YES;
    pv.player = _demoPlayer;
    [card addSubview:pv];
    CGFloat ly = vy + vh + 8, lw = link.frame.size.width + 6;
    link.frame = NSMakeRect(vx, ly + 2, lw, 20);
    [card addSubview:link];
    CGFloat rowBottom = ly + 24;
    if (![demo[@"own"] boolValue]) {   // someone else's clip: say whose, and link to the source
        int st = [demo[@"start"] intValue];
        NSButton *src = [NSButton buttonWithTitle:@"Open on YouTube" target:self action:@selector(openDemoSource)];
        src.bezelStyle = NSBezelStyleRounded; src.controlSize = NSControlSizeSmall;
        [src sizeToFit];
        CGFloat sw = src.frame.size.width + 8;
        src.frame = NSMakeRect(vx + vw - sw, ly, sw, 24);
        [card addSubview:src];
        NSString *credit = [NSString stringWithFormat:@"From \"%@\" by %@, at %d:%02d.", demo[@"title"], demo[@"channel"], st / 60, st % 60];
        rowBottom = MAX(rowBottom, PutIn(card, Para(credit, Sans(12, NSFontWeightRegular), Muted()), vx, ly + 30, vw));
    }
    return MAX(textBottom, rowBottom);
}

- (void)demoPressed:(NSButton *)b {
    NSString *kind = b.identifier;
    NSDictionary *demo = BoloDemoForFigure(kind);
    if (!demo) return;
    if (![[NSFileManager defaultManager] fileExistsAtPath:demo[@"file"]]) {
        [[NSWorkspace sharedWorkspace] openURL:[NSURL URLWithString:demo[@"url"]]];
        return;
    }
    if ([_demoKind isEqualToString:kind]) { [self closeDemo]; [self rebuild]; return; }
    if (_recording || _analyzing) return;
    if (![_demoFile isEqualToString:demo[@"file"]]) {
        _demoPlayer = [AVPlayer playerWithURL:[NSURL fileURLWithPath:demo[@"file"]]];
        _demoFile = demo[@"file"];
    }
    if (_step >= 0 && !_paused) [self pauseWarmup];   // the step timer waits while you watch
    _demoKind = kind;
    [_demoPlayer seekToTime:kCMTimeZero];
    [_demoPlayer play];
    [self rebuild];
}

- (void)openDemoSource {
    NSDictionary *demo = BoloDemoForFigure(_demoKind);
    if (demo) [[NSWorkspace sharedWorkspace] openURL:[NSURL URLWithString:demo[@"url"]]];
}

- (void)closeDemo { [_demoPlayer pause]; _demoKind = nil; }

// Leaving the gym page (or closing the window) stops the clip's sound.
- (void)viewDidHide { [super viewDidHide]; [self closeDemo]; }
- (void)viewDidMoveToWindow { [super viewDidMoveToWindow]; if (!self.window) [self closeDemo]; }

// What a rep is measured on, as a lesson spec. Career skills are judged by Claude, so they have none.
static NSDictionary *LiveSpecForRep(NSDictionary *r) {
    if ([r[@"targets"] isKindOfClass:[NSDictionary class]] && [r[@"targets"] count]) {
        NSMutableDictionary *spec = [r[@"targets"] mutableCopy];
        [spec removeObjectForKey:@"hedges"];
        return spec.count ? spec : nil;
    }
    NSString *skill = r[@"skill"];
    if ([skill isEqualToString:@"voice"]) return @{@"pitch": @6, @"noTrail": @YES};
    if ([skill isEqualToString:@"pace"]) return @{@"pauses": @2, @"wpm": @[@130, @170]};
    if ([skill isEqualToString:@"composure"]) return @{@"pauses": @2};
    return nil;
}

// Before a rep: what each measure means and its aim. During a rep: live bars, refreshed five times a second.
- (CGFloat)buildLiveFor:(NSDictionary *)r mode:(NSString *)mode mine:(BOOL)mine in:(NSView *)card y:(CGFloat)y x:(CGFloat)in w:(CGFloat)cw {
    NSDictionary *spec = LiveSpecForRep(r);
    if (!spec || _results[mode] || (_analyzing && mine)) return y;
    BOOL live = _recording && mine;
    FlippedView *panel = [FlippedView new];
    panel.fill = live ? Soft() : nil; panel.radius = 16;
    panel.frame = NSMakeRect(in, y, cw, [self livePanelHeightFor:spec live:live]);
    [card addSubview:panel];
    if (live) { _livePanel = panel; _liveSpec = spec; [self fillLivePanel]; }
    else [self fillPanel:panel spec:spec snapshot:nil];
    return y + panel.frame.size.height + 14;
}

- (CGFloat)livePanelHeightFor:(NSDictionary *)spec live:(BOOL)live {
    NSUInteger n = BoloLiveTargets(spec, @{@"warming": @YES}).count;
    return live ? 52 + n * 78 : 30 + n * 46;
}

- (void)fillLivePanel {
    if (!_livePanel || !_recording) return;
    [self fillPanel:_livePanel spec:_liveSpec snapshot:[_actions hubLiveRepSnapshot] ?: @{@"warming": @YES}];
}

- (void)fillPanel:(FlippedView *)panel spec:(NSDictionary *)spec snapshot:(NSDictionary *)snap {
    for (NSView *v in [panel.subviews copy]) [v removeFromSuperview];
    BOOL live = snap != nil;
    CGFloat w = panel.frame.size.width, pin = live ? 18 : 0, iw = w - pin * 2, y = live ? 14 : 0;
    NSArray *rows = BoloLiveTargets(spec, snap ?: @{@"warming": @YES});
    if (live) {
        // A level meter, so you can see the mic is hearing you.
        NSTextField *lt = Text(@"Live", Sans(12, NSFontWeightBold), NSColor.systemRedColor);
        lt.frame = NSMakeRect(pin, y, 40, 16);
        [panel addSubview:lt];
        double lvl = [snap[@"levelDb"] doubleValue], f = MAX(0, MIN(1, (lvl + 60) / 50));
        FlippedView *tr = [FlippedView new]; tr.fill = Track(); tr.radius = 3;
        tr.frame = NSMakeRect(pin + 44, y + 5, iw - 44 - 150, 6);
        [panel addSubview:tr];
        FlippedView *fl = [FlippedView new]; fl.fill = [snap[@"activeNow"] boolValue] ? SaffronC(1) : Faint(); fl.radius = 3;
        fl.frame = NSMakeRect(0, 0, MAX(6, tr.frame.size.width * f), 6);
        [tr addSubview:fl];
        NSString *pitchNow = snap[@"pitchHzNow"] ? [NSString stringWithFormat:@"voice %@ Hz", snap[@"pitchHzNow"]] : ([snap[@"activeNow"] boolValue] ? @"hearing you" : @"quiet");
        NSTextField *pn = Text(pitchNow, Sans(12, NSFontWeightMedium), Muted());
        pn.alignment = NSTextAlignmentRight;
        pn.frame = NSMakeRect(pin + iw - 140, y, 140, 16);
        [panel addSubview:pn];
        y += 30;
    } else {
        NSTextField *h = Text(@"What's measured", Sans(12.5, NSFontWeightBold), Muted());
        h.frame = NSMakeRect(0, y, iw, 18);
        [panel addSubview:h];
        y += 26;
    }
    for (NSDictionary *row in rows) {
        NSString *state = row[@"state"];
        NSColor *col = [state isEqualToString:@"ok"] ? GoodInk() : ([state isEqualToString:@"low"] || [state isEqualToString:@"high"]) ? WarnInk() : Muted();
        NSTextField *lab = Text(row[@"label"], Sans(14, NSFontWeightSemibold), Ink());
        lab.frame = NSMakeRect(pin, y, iw * 0.45, 19);
        [panel addSubview:lab];
        NSTextField *aim = Text([@"aim " stringByAppendingString:row[@"target"]], Sans(12.5, NSFontWeightRegular), Muted());
        aim.frame = NSMakeRect(pin + iw * 0.45, y + 1, iw * 0.55, 17);
        aim.alignment = NSTextAlignmentRight;
        if (!live) { [panel addSubview:aim]; }
        if (live) {
            NSTextField *val = Text(row[@"value"], Sans(14, NSFontWeightSemibold), col);
            val.alignment = NSTextAlignmentRight;
            val.lineBreakMode = NSLineBreakByTruncatingTail;
            val.frame = NSMakeRect(pin + iw * 0.4, y, iw * 0.6, 19);
            [panel addSubview:val];
            y += 24;
            FlippedView *tr = [FlippedView new]; tr.fill = Track(); tr.radius = 4;
            tr.frame = NSMakeRect(pin, y, iw, 8);
            [panel addSubview:tr];
            if (row[@"bandLo"]) {   // the target zone, so you can see where to land
                double lo = [row[@"bandLo"] doubleValue], hi = [row[@"bandHi"] doubleValue];
                FlippedView *band = [FlippedView new]; band.fill = [GoodFill() colorWithAlphaComponent:0.28]; band.radius = 4;
                band.frame = NSMakeRect(iw * lo, 0, iw * (hi - lo), 8);
                band.toolTip = [@"Aim: " stringByAppendingString:row[@"target"]];
                [tr addSubview:band];
            }
            if (![state isEqualToString:@"after"]) {
                FlippedView *fl = [FlippedView new];
                fl.fill = [state isEqualToString:@"ok"] ? GoodFill() : [state isEqualToString:@"wait"] ? Faint() : WarnInk(); fl.radius = 4;
                fl.frame = NSMakeRect(0, 0, MAX(8, iw * [row[@"frac"] doubleValue]), 8);
                [tr addSubview:fl];
                double mark = row[@"mark"] ? [row[@"mark"] doubleValue] : 1.0;
                if (mark < 1.0) {
                    FlippedView *mk = [FlippedView new]; mk.fill = Ink(); mk.radius = 1;
                    mk.frame = NSMakeRect(pin + iw * mark - 1, y - 4, 2, 16);
                    mk.toolTip = [@"Aim: " stringByAppendingString:row[@"target"]];
                    [panel addSubview:mk];
                }
            }
            y += 14;
            NSTextField *tip = Text([NSString stringWithFormat:@"%@  ·  aim %@", row[@"tip"], row[@"target"]], Sans(12.5, NSFontWeightRegular), col);
            tip.lineBreakMode = NSLineBreakByTruncatingTail;
            tip.frame = NSMakeRect(pin, y, iw, 17);
            [panel addSubview:tip];
            y += 40;
        } else {
            y += 20;
            NSTextField *hint = Text(row[@"hint"], Sans(12.5, NSFontWeightRegular), Muted());
            hint.lineBreakMode = NSLineBreakByTruncatingTail;
            hint.frame = NSMakeRect(pin, y, iw, 17);
            [panel addSubview:hint];
            y += 26;
        }
    }
}

// Free practice's record control: a big round mic whose ring fills as the time limit runs down.
- (CGFloat)buildMicRow:(NSDictionary *)r title:(NSString *)title mine:(BOOL)mine in:(NSView *)card y:(CGFloat)y x:(CGFloat)in w:(CGFloat)cw {
    BOOL live = _recording && mine;
    double limit = [r[@"limit"] doubleValue];
    MicRing *ring = [[MicRing alloc] initWithFrame:NSMakeRect(in, y, 62, 62)];
    ring.live = live;
    ring.progress = live && limit > 0 ? -[_recStart timeIntervalSinceNow] / limit : 0;
    NSImageView *ic = [NSImageView imageViewWithImage:Symbol(live ? @"stop.fill" : @"mic.fill", 20, live ? NSColor.whiteColor : OnAccent())];
    ic.frame = NSMakeRect(19, 19, 24, 24);
    [ring addSubview:ic];
    NSButton *hit = [NSButton buttonWithTitle:@"" target:self action:@selector(recordPressed:)];
    hit.bordered = NO; hit.transparent = YES; hit.tag = 0;
    hit.frame = ring.bounds;
    hit.enabled = !_analyzing && (!_recording || mine);
    hit.toolTip = title;
    [ring addSubview:hit];
    [card addSubview:ring];
    _ring = live ? ring : nil;
    if (!hit.enabled) ring.alphaValue = 0.45;

    NSTextField *t = Text(title, Sans(15, NSFontWeightSemibold), Ink());
    t.frame = NSMakeRect(in + 78, y + 11, 260, 20);
    [card addSubview:t];
    NSString *status = live ? [NSString stringWithFormat:@"Recording  %@ / %@", Clock(-[_recStart timeIntervalSinceNow]), Clock(limit)]
                     : (_analyzing && mine) ? ([r[@"needsClaude"] boolValue] ? @"Transcribing, measuring and coaching. About 15 seconds." : @"Measuring.")
                     : [NSString stringWithFormat:@"Up to %@", Clock(limit)];
    NSTextField *st = Text(status, Sans(12.5, live ? NSFontWeightSemibold : NSFontWeightMedium), live ? NSColor.systemRedColor : Muted());
    st.frame = NSMakeRect(in + 78, y + 33, MAX(200, cw - 260), 18);
    [card addSubview:st];
    if (live) _elapsed = st;

    NSButton *side = live ? [NSButton buttonWithTitle:@"Cancel" target:self action:@selector(cancelRecording)]
                          : [NSButton buttonWithTitle:@"New prompt" target:self action:@selector(newPrompt:)];
    side.tag = 0;
    side.bezelStyle = NSBezelStyleRounded;
    if (!live) side.enabled = !_recMode && [r[@"prompts"] count] != 1;
    [side sizeToFit];
    CGFloat sw = side.frame.size.width + 16;
    side.frame = NSMakeRect(in + cw - sw, y + 16, sw, 30);
    [card addSubview:side];
    return y + 78;
}

// Prompt, record controls and the result, for either the lesson or free practice.
- (CGFloat)buildRepPanel:(NSString *)mode in:(NSView *)card y:(CGFloat)y x:(CGFloat)in w:(CGFloat)cw {
    NSDictionary *r = _reps[mode];
    NSInteger tag = [mode isEqualToString:@"lesson"] ? 1 : 0;
    BOOL mine = [_recMode isEqualToString:mode];
    if ([r[@"framework"] isEqualToString:@"bbg"])
        y = PutIn(card, Text(@"BRIEF, BRILLIANT, GONE  \u00B7  Yue Zhao's framework", Sans(11, NSFontWeightSemibold), Indigo()), in, y, cw) + 6;
    y = [self putHow:r[@"how"] font:Sans(14, NSFontWeightRegular) figure:tag ? r[@"figure"] : nil caption:r[@"figureCaption"] time:0
              animating:!_analyzing && !(_recording && mine) in:card y:y x:in w:cw] + 10;
    FlippedView *pbox = [FlippedView new];
    pbox.fill = SaffronC(0.12); pbox.radius = 12;
    NSTextField *pt = Para(r[@"prompt"], Display(17), Ink());
    NSString *legend = [r[@"cue"] length] ? BoloCueLegend(r[@"cue"]) : nil;
    if (legend) {
        pt.selectable = NO;   // a selectable field drops the marks' styling when clicked
        pt.attributedStringValue = CueText(BoloScriptCues(r[@"prompt"], r[@"cue"]), Display(17), Ink());
    }
    CGFloat ph = MAX(24, FieldHeight(pt, cw - 66));
    NSImageView *qm = [NSImageView imageViewWithImage:Symbol(@"quote.opening", 18, SaffronC(1))];
    qm.frame = NSMakeRect(18, 14, 24, 22);
    [pbox addSubview:qm];
    pt.frame = NSMakeRect(50, 14, cw - 66, ph);
    [pbox addSubview:pt];
    pbox.frame = NSMakeRect(in, y, cw, ph + 28);
    [card addSubview:pbox];
    y += ph + 40;
    if (legend) {
        BOOL pauses = [r[@"cue"] hasPrefix:@"beat"] || [r[@"cue"] hasPrefix:@"pause"];
        CGFloat lw = pauses ? cw - 150 : cw;
        CGFloat ly = PutIn(card, Para(legend, Sans(13, NSFontWeightMedium), Muted()), in, y - 6, lw);
        if (pauses) {
            // Hear and see how long a beat is before you start: a tick, one second of a filling dot, a tick.
            double len = [r[@"cue"] isEqualToString:@"pauseSections"] ? 2.0 : 1.0;
            BlockButton *feel = [BlockButton withTitle:@" Feel a beat" image:Symbol(@"circle", 12, Indigo()) handler:^(BlockButton *b) {
                [[NSSound soundNamed:@"Tink"] play];
                b.title = len > 1.5 ? @" one-and, two-and" : @" one-and";
                b.image = Symbol(@"circle.fill", 12, Indigo());
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(len * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    [[NSSound soundNamed:@"Tink"] play];
                    b.title = @" Feel a beat";
                    b.image = Symbol(@"circle", 12, Indigo());
                });
            }];
            feel.imagePosition = NSImageLeft;
            feel.toolTip = len > 1.5 ? @"Plays two seconds between two ticks: the length of the pause to aim for" : @"Plays one second between two ticks: the length of a beat";
            feel.frame = NSMakeRect(in + cw - 140, y - 8, 140, 26);
            [card addSubview:feel];
            ly = MAX(ly, y + 20);
        }
        y = ly + 12;
    }

    NSString *recTitle = (_recording && mine) ? @"Stop and analyse" : (_results[mode] ? @"Try again" : @"Record");
    if (!tag) {
        y = [self buildMicRow:r title:recTitle mine:mine in:card y:y x:in w:cw];
        y = [self buildLiveFor:r mode:mode mine:mine in:card y:y x:in w:cw];
        if (_errors[mode]) y = PutIn(card, Para(_errors[mode], Sans(14, NSFontWeightMedium), NSColor.systemRedColor), in, y, cw) + 12;
        if (_results[mode]) y = [self buildResult:_results[mode] in:card y:y x:in w:cw];
        return y;
    }
    NSButton *rec;
    if (tag) {   // the lesson's Record is the page's main action
        rec = Primary(recTitle, self, @selector(recordPressed:));
        rec.image = Symbol((_recording && mine) ? @"stop.fill" : @"mic.fill", 12, OnAccent());
    } else {
        rec = [NSButton buttonWithTitle:recTitle target:self action:@selector(recordPressed:)];
        rec.bezelStyle = NSBezelStyleRounded;
        rec.image = Symbol((_recording && mine) ? @"stop.fill" : @"mic.fill", 12, (_recording && mine) ? NSColor.systemRedColor : Ink());
        rec.imagePosition = NSImageLeft;
    }
    rec.tag = tag;
    rec.enabled = !_analyzing && (!_recording || mine);
    if (tag) rec.frame = NSMakeRect(in, y, PrimaryWidth(rec), 32);
    else { [rec sizeToFit]; rec.frame = NSMakeRect(in, y, rec.frame.size.width + 20, 30); }
    [card addSubview:rec];
    CGFloat bx = NSMaxX(rec.frame) + 8;
    if (_recording && mine) {
        NSButton *cancel = [NSButton buttonWithTitle:@"Cancel" target:self action:@selector(cancelRecording)];
        cancel.bezelStyle = NSBezelStyleRounded;
        [cancel sizeToFit];
        cancel.frame = NSMakeRect(bx, y, cancel.frame.size.width + 16, 30);
        [card addSubview:cancel];
        _elapsed = Text([NSString stringWithFormat:@"Recording  %@ / %@", Clock(-[_recStart timeIntervalSinceNow]), Clock([r[@"limit"] doubleValue])],
                        Sans(13.5, NSFontWeightSemibold), NSColor.systemRedColor);
        _elapsed.frame = NSMakeRect(NSMaxX(cancel.frame) + 14, y + 6, 240, 18);
        [card addSubview:_elapsed];
    } else {
        NSButton *next = [NSButton buttonWithTitle:@"New prompt" target:self action:@selector(newPrompt:)];
        next.tag = tag;
        next.bezelStyle = NSBezelStyleRounded;
        next.enabled = !_recMode && [r[@"prompts"] count] != 1;
        [next sizeToFit];
        next.frame = NSMakeRect(bx, y, next.frame.size.width + 16, 30);
        [card addSubview:next];
        NSString *status = (_analyzing && mine) ? ([r[@"needsClaude"] boolValue] ? @"Transcribing, measuring and coaching. About 15 seconds." : @"Measuring.")
                                               : [NSString stringWithFormat:@"Up to %@", Clock([r[@"limit"] doubleValue])];
        NSTextField *lim = Text(status, Sans(13, NSFontWeightMedium), Muted());
        lim.frame = NSMakeRect(NSMaxX(next.frame) + 14, y + 6, MAX(100, cw - (NSMaxX(next.frame) + 14 - in)), 18);
        [card addSubview:lim];
    }
    y += 46;
    y = [self buildLiveFor:r mode:mode mine:mine in:card y:y x:in w:cw];
    if (_errors[mode]) y = PutIn(card, Para(_errors[mode], Sans(14, NSFontWeightMedium), NSColor.systemRedColor), in, y, cw) + 12;
    if (_results[mode]) y = [self buildResult:_results[mode] in:card y:y x:in w:cw];
    return y;
}

// After the warm-up: today's tip card (a deck to collect, rare ones with streaks) and a 30-second bonus round.
- (BOOL)bonusDoneToday {
    for (NSDictionary *e in _gymLog) {
        id d = e[@"date"];
        if ([e[@"kind"] isEqualToString:@"bonus"] && [d isKindOfClass:[NSDate class]] && [[NSCalendar currentCalendar] isDateInToday:d]) return YES;
    }
    return NO;
}

- (CGFloat)buildCardAndBonusIn:(NSView *)card y:(CGFloat)y x:(CGFloat)in w:(CGFloat)cw {
    NSDictionary *tip = BoloWarmupCard([NSDate date], [_game[@"streak"] unsignedIntegerValue]);
    NSDictionary *col = BoloWarmupCollection(_gymLog ?: @[]);
    NSDictionary *bonus = BoloWarmupBonus([NSDate date]);
    BOOL rare = [tip[@"title"] hasPrefix:@"Rare"];
    BOOL two = cw >= 640;
    CGFloat gap = 14, tw = two ? floor((cw - gap) / 2) : cw;
    FlippedView *c1 = [FlippedView new];
    c1.fill = rare ? SaffronC(0.16) : Soft(); c1.border = SaffronC(rare ? 1 : 0.55); c1.radius = 16;
    CGFloat cy = 16;
    NSString *kick = [NSString stringWithFormat:@"Today's card  ·  %@ of %@ collected", col[@"collected"], col[@"total"]];
    cy = PutIn(c1, Text(kick, Sans(12, NSFontWeightSemibold), Indigo()), 18, cy, tw - 36) + 6;
    cy = PutIn(c1, Para(tip[@"title"], Display(19), Ink()), 18, cy, tw - 36) + 4;
    cy = PutIn(c1, Para(tip[@"body"], Sans(14, NSFontWeightRegular), Muted()), 18, cy, tw - 36) + 18;
    BOOL done = [self bonusDoneToday];
    FlippedView *c2 = [FlippedView new];
    c2.fill = Soft(); c2.border = done ? GoodInk() : CardEdge(); c2.radius = 16;
    CGFloat by = 16;
    by = PutIn(c2, Text(@"Bonus round  ·  30 s  ·  +5 XP", Sans(12, NSFontWeightSemibold), Indigo()), 18, by, tw - 36) + 6;
    by = PutIn(c2, Para(bonus[@"title"], Display(19), Ink()), 18, by, tw - 36) + 4;
    by = PutIn(c2, Para(bonus[@"how"], Sans(14, NSFontWeightRegular), Muted()), 18, by, tw - 36) + 14;
    if (done) {
        by = PutIn(c2, Text(@"Done today. +5 XP.", Sans(13.5, NSFontWeightSemibold), GoodInk()), 18, by, tw - 36) + 18;
    } else {
        NSButton *ok = Primary(@"I did it  +5 XP", self, @selector(bonusDone));
        ok.frame = NSMakeRect(18, by, PrimaryWidth(ok), 34);
        [c2 addSubview:ok];
        by += 34 + 18;
    }
    CGFloat h = two ? MAX(cy, by) : 0;
    c1.frame = NSMakeRect(in, y, tw, two ? h : cy);
    [card addSubview:c1];
    c2.frame = two ? NSMakeRect(in + tw + gap, y, tw, h) : NSMakeRect(in, y + cy + gap, tw, by);
    [card addSubview:c2];
    return two ? y + h : y + cy + gap + by;
}

- (void)bonusDone {
    [_actions hubLogBonus];
    [self refreshState];
    [self rebuild];
}

- (CGFloat)buildWarmupAtY:(CGFloat)y0 x:(CGFloat)x w:(CGFloat)w {
    NSArray *steps = BoloGymWarmup();
    double total = 0; for (NSDictionary *s in steps) total += [s[@"seconds"] doubleValue];
    if ([self coachOn] && CoachClipPath(@"three")) {
        // With the coach talking, a step lasts as long as its clip, plus the theme intro at the start.
        total = CoachClipSeconds([@"theme-" stringByAppendingString:BoloWarmupTheme([NSDate date])[@"id"]]);
        for (NSDictionary *s in steps) total += MAX([s[@"seconds"] doubleValue], CoachClipSeconds(s[@"voice"]) + 1.5);
    }
    FlippedView *card = CardBox();
    [_doc addSubview:card];
    CGFloat in = 24, cw = w - in * 2, y = 20;
    NSDate *today = [NSDate date];
    NSDictionary *theme = BoloWarmupTheme(today);
    PutIn(card, Text(@"Daily warm-up", Sans(12.5, NSFontWeightSemibold), Indigo()), in, y, 300);
    NSTextField *len = Text([NSString stringWithFormat:@"About %.0f minutes  ·  +10 XP", round(total / 60)], Sans(13, NSFontWeightMedium), Muted());
    len.alignment = NSTextAlignmentRight;
    len.frame = NSMakeRect(in + cw - 240, y, 240, 18);
    [card addSubview:len];
    if (CoachClipPath(@"three")) {
        NSButton *cv = [NSButton checkboxWithTitle:@"Coach voice" target:self action:@selector(toggleCoach:)];
        cv.state = [self coachOn] ? NSControlStateValueOn : NSControlStateValueOff;
        cv.font = Sans(12.5, NSFontWeightMedium);
        [cv sizeToFit];
        cv.frame = NSMakeRect(in + cw - cv.frame.size.width, y + 22, cv.frame.size.width, 20);
        cv.toolTip = @"A calm voice talks you through each step and counts the breaths";
        [card addSubview:cv];
    }
    y += 20;
    // Today's theme picture sits to the right of the heading when there's room, and only before you start.
    BOOL art = _step < 0 && cw >= 640;
    CGFloat artW = art ? 220 : 0, tw = art ? cw - artW - 24 : cw, top = y;
    if (art) {
        IllustrationView *iv = [IllustrationView new];
        iv.art = [@"theme-" stringByAppendingString:theme[@"id"]];
        iv.symbol = @"sun.max.fill";
        iv.tint = SaffronC(0.12);
        iv.frame = NSMakeRect(in + cw - artW, top - 18, artW, round(artW * 0.5625));
        [card addSubview:iv];
    }
    y = PutIn(card, Text(theme[@"name"], Display(24), Ink()), in, y, tw) + 2;
    y = PutIn(card, Para(theme[@"line"], Sans(14, NSFontWeightRegular), Muted()), in, y, tw) + 4;
    if (_step < 0) y = PutIn(card, Para(BoloWarmupTwist(today), Sans(12.5, NSFontWeightMedium), Faint()), in, y, tw) + 4;
    if (art) {
        len.hidden = YES;   // the picture takes that corner; the length moves under the heading
        y = PutIn(card, Text(len.stringValue, Sans(13, NSFontWeightSemibold), Muted()), in, y + 4, tw) + 4;
        y = MAX(y, top - 18 + round(artW * 0.5625) + 4);
    }
    y += 14;
    if (_step >= 0) {
        NSDictionary *s = steps[(NSUInteger)_step];
        NSString *meta = [NSString stringWithFormat:@"Step %ld of %lu%@", (long)_step + 1, (unsigned long)steps.count,
                          [s[@"from"] length] ? [@"  ·  from " stringByAppendingString:s[@"from"]] : @""];
        y = PutIn(card, Text(meta, Sans(12.5, NSFontWeightMedium), Indigo()), in, y, cw) + 4;
        NSTextField *name = Text(s[@"name"], Display(30), Ink());
        name.frame = NSMakeRect(in, y, cw - 140, 40);
        [card addSubview:name];
        _countdown = Text(Clock(_stepLeft), Display(36), _paused ? Muted() : Ink());
        _countdown.alignment = NSTextAlignmentRight;
        _countdown.frame = NSMakeRect(in + cw - 140, y - 2, 140, 44);
        [card addSubview:_countdown];
        y += 48;
        FlippedView *track = [FlippedView new];
        track.fill = Track(); track.radius = 3;
        track.frame = NSMakeRect(in, y, cw, 6);
        [card addSubview:track];
        _barW = cw;
        _bar = [FlippedView new];
        _bar.fill = SaffronC(1); _bar.radius = 3;
        _bar.frame = NSMakeRect(0, 0, MAX(6, cw * (1 - _stepLeft / [s[@"seconds"] doubleValue])), 6);
        [track addSubview:_bar];
        y += 20;
        double elapsed = [s[@"seconds"] doubleValue] - _stepLeft;   // keeps the drawing in step with the countdown
        _figureCounts = s;
        y = [self putHow:s[@"how"] font:Sans(16, NSFontWeightRegular) figure:s[@"figure"] caption:nil time:elapsed
                  animating:!_paused in:card y:y x:in w:cw] + 18;
        _figureCounts = nil;
        CGFloat bx = in;
        for (NSArray *b in @[@[_paused ? @"Resume" : @"Pause", NSStringFromSelector(@selector(pauseWarmup))],
                             @[_step + 1 < (NSInteger)steps.count ? @"Next step" : @"Finish", NSStringFromSelector(@selector(nextStep))],
                             @[@"Stop", NSStringFromSelector(@selector(stopWarmup))]]) {
            NSButton *btn = [NSButton buttonWithTitle:b[0] target:self action:NSSelectorFromString(b[1])];
            btn.bezelStyle = NSBezelStyleRounded;
            [btn sizeToFit];
            btn.frame = NSMakeRect(bx, y, btn.frame.size.width + 16, 28);
            [card addSubview:btn];
            bx = NSMaxX(btn.frame) + 8;
        }
        y += 44;
    } else {
        if (_warmDone) y = PutIn(card, Text(@"Done. Today's warm-up is logged: +10 XP.", Sans(14, NSFontWeightSemibold), Indigo()), in, y, cw) + 10;
        if (_warmDone || _warmToday) y = [self buildCardAndBonusIn:card y:y x:in w:cw] + 18;
        // One tile per step; pointing at a tile plays its drawing.
        NSUInteger n = steps.count;
        CGFloat gap = 10;
        NSUInteger cols = (cw - gap * (n - 1)) / n >= 104 ? n : cw >= 520 ? 4 : 3;
        CGFloat tw = floor((cw - gap * (cols - 1)) / cols), th = 164;
        for (NSUInteger i = 0; i < n; i++) {
            NSDictionary *s = steps[i];
            FlippedView *tile = [FlippedView new];
            tile.fill = Soft(); tile.radius = 14;
            if (_warmToday) tile.border = GoodInk();
            tile.frame = NSMakeRect(in + (i % cols) * (tw + gap), y + (i / cols) * (th + gap), tw, th);
            tile.toolTip = s[@"how"];
            [card addSubview:tile];
            NSTextField *num = Text([NSString stringWithFormat:@"%lu", (unsigned long)i + 1], Sans(11, NSFontWeightSemibold), Muted());
            num.frame = NSMakeRect(11, 8, 24, 14);
            [tile addSubview:num];
            if (_warmToday) {
                NSImageView *ok = [NSImageView imageViewWithImage:Symbol(@"checkmark.circle.fill", 15, GoodInk())];
                ok.frame = NSMakeRect(tw - 27, 6, 18, 18);
                [tile addSubview:ok];
            }
            LineFigureView *f = [[LineFigureView alloc] initWithFrame:NSMakeRect(10, 24, tw - 20, 84)];
            f.kind = s[@"figure"]; f.plain = YES; f.hoverAnimates = YES;
            f.inCount = [s[@"in"] doubleValue]; f.outCount = [s[@"out"] doubleValue]; f.boxCount = [s[@"count"] doubleValue];
            [tile addSubview:f];
            NSTextField *nm = Text(s[@"name"], Sans(13, NSFontWeightSemibold), Ink());
            nm.lineBreakMode = NSLineBreakByTruncatingTail;
            nm.frame = NSMakeRect(11, 116, tw - 20, 18);
            [tile addSubview:nm];
            NSString *meta = [s[@"from"] length] ? [NSString stringWithFormat:@"%@ s  ·  %@", s[@"seconds"], s[@"from"]] : [NSString stringWithFormat:@"%@ s", s[@"seconds"]];
            NSTextField *mt = Text(meta, Sans(11.5, NSFontWeightRegular), Muted());
            mt.lineBreakMode = NSLineBreakByTruncatingTail;
            mt.frame = NSMakeRect(11, 136, tw - 20, 16);
            [tile addSubview:mt];
        }
        y += ((n + cols - 1) / cols) * (th + gap) + 6;
        // The session as a timeline: each step's share of the five minutes.
        CGFloat bx = in, avail = cw - 3 * (n - 1);
        for (NSUInteger i = 0; i < n; i++) {
            CGFloat sw = round(avail * [steps[i][@"seconds"] doubleValue] / total);
            FlippedView *seg = [FlippedView new];
            seg.fill = _warmToday ? GoodInk() : SaffronC(i % 2 ? 0.45 : 0.9); seg.radius = 4;
            seg.frame = NSMakeRect(bx, y, i + 1 == n ? in + cw - bx : sw, 8);
            seg.toolTip = [NSString stringWithFormat:@"%@, %@ s", steps[i][@"name"], steps[i][@"seconds"]];
            [card addSubview:seg];
            NSTextField *sn = Text([NSString stringWithFormat:@"%lu", (unsigned long)i + 1], Sans(10, NSFontWeightSemibold), Muted());
            sn.alignment = NSTextAlignmentCenter;
            sn.frame = NSMakeRect(bx, y + 11, MAX(14, sw), 13);
            [card addSubview:sn];
            bx += sw + 3;
        }
        NSTextField *tot = Text(Clock(total), Sans(11, NSFontWeightMedium), Muted());
        tot.alignment = NSTextAlignmentRight;
        tot.frame = NSMakeRect(in + cw - 80, y + 11, 80, 13);
        [card addSubview:tot];
        y += 40;
        NSButton *go = Primary(_warmDone || _warmToday ? @"Warm up again" : @"Start warm-up", self, @selector(startWarmup));
        go.image = Symbol(@"play.fill", 12, OnAccent());
        go.frame = NSMakeRect(in, y, PrimaryWidth(go), 36);
        [card addSubview:go];
        NSButton *vinh = [NSButton buttonWithTitle:@"Vinh Giang's own routine and free videos" target:self action:@selector(openVinh)];
        vinh.bordered = NO;
        vinh.attributedTitle = [[NSAttributedString alloc] initWithString:vinh.title attributes:@{NSFontAttributeName: Sans(12.5, NSFontWeightMedium),
            NSForegroundColorAttributeName: Indigo()}];
        [vinh sizeToFit];
        vinh.frame = NSMakeRect(NSMaxX(go.frame) + 18, y + 9, vinh.frame.size.width, 20);
        vinh.toolTip = @"Opens vinhgiang.com/resources in your browser";
        [card addSubview:vinh];
        y += 56;
    }
    card.frame = NSMakeRect(x, y0, w, y);
    return y0 + y;
}

// All eight skills as chips; focus skills from meetings are tinted saffron, the picked one is filled.
- (CGFloat)buildSkillChipsIn:(NSView *)card y:(CGFloat)y x:(CGFloat)in w:(CGFloat)cw {
    NSArray *focus = [self focusSkills];
    NSMutableArray *order = [focus mutableCopy];
    for (NSArray *k in BoloCoachSkills()) if (![order containsObject:k[0]]) [order addObject:k[0]];
    NSDictionary *icons = @{@"voice": @"waveform", @"pace": @"metronome", @"structure": @"list.number", @"assertive": @"checkmark.seal",
                            @"warmth": @"heart", @"rapport": @"person.2", @"story": @"book", @"composure": @"leaf"};
    CGFloat cx = in, cy = y, ch = 32;
    for (NSString *k in order) {
        BOOL sel = [k isEqualToString:_skill], foc = [focus containsObject:k];
        NSString *label = SkillLabel(k);
        NSFont *font = Sans(13, sel ? NSFontWeightSemibold : NSFontWeightMedium);
        CGFloat w = ceil([label sizeWithAttributes:@{NSFontAttributeName: font}].width) + 52;
        if (cx > in && cx + w > in + cw) { cx = in; cy += ch + 8; }
        FlippedView *chip = [FlippedView new];
        chip.fill = sel ? SaffronC(1) : foc ? SaffronC(0.16) : Soft();
        if (!sel && !foc) chip.border = Rule();
        chip.radius = ch / 2;
        chip.frame = NSMakeRect(cx, cy, w, ch);
        NSColor *ink = sel ? OnAccent() : Ink();
        NSImageView *ic = [NSImageView imageViewWithImage:Symbol(icons[k] ?: @"circle", 12, ink)];
        ic.frame = NSMakeRect(12, 8, 16, 16);
        [chip addSubview:ic];
        NSTextField *t = Text(label, font, ink);
        t.frame = NSMakeRect(33, 7, w - 42, 18);
        [chip addSubview:t];
        NSButton *hit = [NSButton buttonWithTitle:@"" target:self action:@selector(chipPicked:)];
        hit.bordered = NO; hit.transparent = YES;
        hit.identifier = k;
        hit.frame = chip.bounds;
        hit.enabled = !_recMode;
        if (foc) hit.toolTip = @"A focus skill from your meetings";
        [chip addSubview:hit];
        [card addSubview:chip];
        cx += w + 8;
    }
    return cy + ch;
}

- (void)chipPicked:(NSButton *)b {
    if (_recMode || ([b.identifier isEqualToString:_skill] && !_customFree)) return;
    _customFree = NO;
    _skill = b.identifier;
    [_results removeObjectForKey:@"free"]; [_errors removeObjectForKey:@"free"];
    _reps[@"free"] = BoloGymRep(_skill, _history, [_promptIndex[_skill] unsignedIntegerValue]);
    [self rebuild];
}

- (CGFloat)buildFreeAtY:(CGFloat)y0 x:(CGFloat)x w:(CGFloat)w {
    FlippedView *card = CardBox();
    [_doc addSubview:card];
    CGFloat in = 24, cw = w - in * 2, y = 20;
    PutIn(card, Text(@"Free practice", Display(21), Ink()), in, y, 300);
    y += 34;
    y = PutIn(card, Para(@"Any skill, any time. The saffron ones are your focus skills from meetings.", Sans(13, NSFontWeightRegular), Muted()), in, y, cw) + 12;
    y = [self buildSkillChipsIn:card y:y x:in w:cw] + 18;
    NSDictionary *r = _reps[@"free"];
    y = PillsIn(card, @[r[@"title"] ?: @"", r[@"source"] ?: @""], in, y) + 10;
    y = [self buildRepPanel:@"free" in:card y:y x:in w:cw];
    y = [self buildRepHistoryIn:card y:y x:in w:cw];
    card.frame = NSMakeRect(x, y0, w, y + 8);
    return y0 + y + 8;
}

- (CGFloat)buildResult:(NSDictionary *)res in:(NSView *)card y:(CGFloat)y x:(CGFloat)in w:(CGFloat)cw {
    NSArray *targets = res[@"targets"];
    if (targets.count) {
        y = HeadingIn(card, @"Measured", in, y, cw);
        NSUInteger cols = cw > 560 ? 4 : 2;
        CGFloat gap = 10, tw = (cw - gap * (cols - 1)) / cols;
        for (NSUInteger i = 0; i < targets.count; i++) {
            NSDictionary *t = targets[i];
            BOOL met = [t[@"met"] boolValue];
            FlippedView *tile = [FlippedView new];
            tile.fill = met ? GoodTint() : WarnTint(); tile.radius = 10;
            NSTextField *v = Text(t[@"value"], Display(19), Ink()); v.frame = NSMakeRect(12, 10, tw - 24, 26);
            NSTextField *l = Text(t[@"label"], Sans(11.5, NSFontWeightMedium), Muted());
            l.frame = NSMakeRect(12, 38, tw - 24, 16);
            l.lineBreakMode = NSLineBreakByTruncatingTail;
            NSTextField *tg = Text([@"Target " stringByAppendingString:t[@"target"]], Sans(11.5, NSFontWeightRegular), Muted());
            tg.frame = NSMakeRect(12, 54, tw - 24, 16);
            tg.lineBreakMode = NSLineBreakByTruncatingTail;
            NSTextField *m = Text(met ? @"On target" : @"Not yet", Sans(11.5, NSFontWeightSemibold), met ? GoodInk() : WarnInk());
            m.frame = NSMakeRect(12, 72, tw - 24, 16);
            for (NSView *z in @[v, l, tg, m]) [tile addSubview:z];
            tile.frame = NSMakeRect(in + (i % cols) * (tw + gap), y + (i / cols) * 108, tw, 98);
            [card addSubview:tile];
        }
        y += ((targets.count + cols - 1) / cols) * 108 + 8;
    }
    NSDictionary *bc = res[@"beatCheck"];
    if ([bc[@"total"] unsignedIntegerValue]) {
        BOOL numbers = [bc[@"mode"] isEqualToString:@"numbers"];
        y = HeadingIn(card, numbers ? @"Where you paused before numbers" : @"Where you paused after sentences", in, y, cw);
        FlippedView *b = [FlippedView new];
        b.fill = Track(); b.radius = 10;
        NSTextField *t = Para(@"", Sans(14.5, NSFontWeightRegular), Ink());
        t.selectable = NO;
        t.attributedStringValue = CueText(bc[@"tokens"], Sans(14.5, NSFontWeightRegular), Ink());
        CGFloat h = FieldHeight(t, cw - 28);
        t.frame = NSMakeRect(14, 10, cw - 28, h);
        [b addSubview:t];
        b.frame = NSMakeRect(in, y, cw, h + 20);
        [card addSubview:b];
        y += h + 26;
        NSUInteger miss = [bc[@"total"] unsignedIntegerValue] - [bc[@"hits"] unsignedIntegerValue];
        NSString *sum = miss == 0 ? @"Every one landed. Green bars are pauses of 0.6 s or more."
                      : [NSString stringWithFormat:@"%lu %@ rushed (red). Green bars are pauses of 0.6 s or more.", (unsigned long)miss,
                         miss == 1 ? (numbers ? @"number was" : @"sentence end was") : (numbers ? @"numbers were" : @"sentence ends were")];
        y = PutIn(card, Text(sum, Sans(12.5, NSFontWeightRegular), Muted()), in, y, cw) + 14;
    }
    NSDictionary *fb = res[@"feedback"];
    if (fb) {
        y = HeadingIn(card, [fb[@"score"] isKindOfClass:[NSNumber class]] ? [NSString stringWithFormat:@"Coach  ·  %@/10", fb[@"score"]] : @"Coach", in, y, cw);
        if ([fb[@"worked"] length]) y = PutIn(card, Para([@"Worked: " stringByAppendingString:fb[@"worked"]], Sans(14, NSFontWeightRegular), Ink()), in, y, cw) + 6;
        if ([fb[@"fix"] length]) y = PutIn(card, Para([@"Fix: " stringByAppendingString:fb[@"fix"]], Sans(14, NSFontWeightSemibold), Ink()), in, y, cw) + 10;
        if ([fb[@"better"] length]) {
            FlippedView *b = [FlippedView new];
            b.fill = CoolTint(); b.radius = 10;
            NSTextField *t = Para(fb[@"better"], Sans(14.5, NSFontWeightMedium), Ink());
            CGFloat h = FieldHeight(t, cw - 28);
            t.frame = NSMakeRect(14, 10, cw - 28, h);
            [b addSubview:t];
            b.frame = NSMakeRect(in, y, cw, h + 20);
            [card addSubview:b];
            y += h + 20 + 6;
            y = PutIn(card, Text(@"Say that version out loud once, then press Try again.", Sans(12.5, NSFontWeightRegular), Muted()), in, y, cw) + 14;
        }
    } else if (res[@"feedbackError"]) {
        y = PutIn(card, Para([@"Coach feedback skipped: " stringByAppendingString:res[@"feedbackError"]], Sans(13, NSFontWeightRegular), NSColor.systemRedColor), in, y, cw) + 12;
    }
    if ([res[@"transcript"] length]) {
        y = HeadingIn(card, @"What Bolo heard", in, y, cw);
        y = PutIn(card, Para(res[@"transcript"], Sans(13.5, NSFontWeightRegular), Muted()), in, y, cw) + 18;
    }
    return y;
}

- (CGFloat)buildRepHistoryIn:(NSView *)card y:(CGFloat)y x:(CGFloat)in w:(CGFloat)cw {
    NSArray *reps = BoloGymProgress(BoloLoadGymLog(nil), [NSDate date])[@"reps"][_skill];
    if (!reps.count) return y;
    y = HeadingIn(card, [NSString stringWithFormat:@"Your last reps: %@", SkillLabel(_skill)], in, y, cw);
    NSDateFormatter *f = [NSDateFormatter new]; f.dateFormat = @"EEE d MMM, h:mm a";
    NSArray *last = [reps subarrayWithRange:NSMakeRange(reps.count - MIN(5, reps.count), MIN(5, reps.count))];
    for (NSDictionary *e in last.reverseObjectEnumerator) {
        NSMutableArray *bits = [NSMutableArray arrayWithObject:[f stringFromDate:e[@"date"]]];
        if (e[@"score"]) [bits addObject:[NSString stringWithFormat:@"%@/10", e[@"score"]]];
        if (e[@"wpm"] && [_skill isEqualToString:@"pace"]) [bits addObject:[NSString stringWithFormat:@"%@ wpm", e[@"wpm"]]];
        if (e[@"pitchRangeSt"] && [_skill isEqualToString:@"voice"]) [bits addObject:[NSString stringWithFormat:@"%@ semitones", e[@"pitchRangeSt"]]];
        [bits addObject:[NSString stringWithFormat:@"%@ of %@ targets", e[@"targetsMet"], e[@"targetsTotal"]]];
        y = PutIn(card, Text([bits componentsJoinedByString:@"  ·  "], Sans(13, NSFontWeightRegular), Ink()), in, y, cw) + 4;
    }
    return y + 12;
}

@end

#pragma mark - Dictionary page

@interface DictionaryView : FlippedView
- (instancetype)initWithActions:(id<BoloHubActions>)actions;
- (void)reload;
@end

@implementation DictionaryView {
    __weak id<BoloHubActions> _actions;
    NSTextField *_title, *_hint, *_learnedH, *_wordsH, *_words, *_none;
    FlippedView *_chipBox;   // the dictionary words as chips
    NSButton *_learn;
    FlippedView *_box;
    NSArray<NSString *> *_keys;
}

- (instancetype)initWithActions:(id<BoloHubActions>)actions {
    if ((self = [super initWithFrame:NSZeroRect])) {
        _actions = actions;
        _title = Text(@"Dictionary", Display(34), Ink());
        _hint = [NSTextField wrappingLabelWithString:@"When Bolo mishears a word and you fix it in the text box (\"baada\" to \"bata\"), it remembers the fix and spells it right next time. It only learns near-miss spellings, not rewrites, and you can remove anything here."];
        _hint.font = Sans(14, NSFontWeightRegular); _hint.textColor = Muted();
        _learn = [NSButton checkboxWithTitle:@"Learn from my edits" target:self action:@selector(learnToggled)];
        NSDictionary *cap = @{NSFontAttributeName: Sans(12, NSFontWeightSemibold), NSForegroundColorAttributeName: Muted()};
        _learnedH = Text(@"", Sans(12, NSFontWeightSemibold), Muted());
        _learnedH.attributedStringValue = [[NSAttributedString alloc] initWithString:@"Learned corrections" attributes:cap];
        _wordsH = Text(@"", Sans(12, NSFontWeightSemibold), Muted());
        _wordsH.attributedStringValue = [[NSAttributedString alloc] initWithString:@"Words Bolo listens for" attributes:cap];
        _words = [NSTextField wrappingLabelWithString:@""];
        _words.font = Sans(14.5, NSFontWeightRegular); _words.textColor = Ink();
        _none = Text(@"Nothing learned yet. Fix a misheard word after dictating and it will show up here.", Sans(14, NSFontWeightRegular), Muted());
        _box = [FlippedView new];
        _box.fill = Card(); _box.border = CardEdge(); _box.radius = 22;
        _chipBox = [FlippedView new];
        for (NSView *v in @[_title, _hint, _learn, _learnedH, _box, _none, _wordsH, _chipBox, _words]) [self addSubview:v];
    }
    return self;
}

- (void)learnToggled { [_actions hubSetLearnEdits:_learn.state == NSControlStateValueOn]; }
- (void)removePressed:(NSButton *)b {
    if (b.tag < (NSInteger)_keys.count) [_actions hubRemoveCorrection:_keys[(NSUInteger)b.tag]];
    [self reload];
}

- (void)reload {
    _learn.state = [_actions hubLearnEdits] ? NSControlStateValueOn : NSControlStateValueOff;
    for (NSView *v in [_box.subviews copy]) [v removeFromSuperview];
    NSDictionary *c = [_actions hubCorrections];
    _keys = [c.allKeys sortedArrayUsingSelector:@selector(caseInsensitiveCompare:)];
    for (NSUInteger i = 0; i < _keys.count; i++) {
        FlippedView *row = [FlippedView new];
        NSTextField *t = Text([NSString stringWithFormat:@"%@   to   %@", _keys[i], c[_keys[i]]], Sans(15, NSFontWeightRegular), Ink());
        t.tag = 1;
        NSButton *x = [NSButton buttonWithImage:Symbol(@"xmark.circle", 14, Muted()) target:self action:@selector(removePressed:)];
        x.bordered = NO; x.tag = (NSInteger)i; x.toolTip = @"Forget this correction";
        [row addSubview:t]; [row addSubview:x];
        [_box addSubview:row];
    }
    _none.hidden = _keys.count > 0;
    _box.hidden = _keys.count == 0;
    NSArray *words = [_actions hubDictionaryWords];
    for (NSView *v in [_chipBox.subviews copy]) [v removeFromSuperview];
    for (NSString *wd in words) {
        NSFont *f = Sans(14, NSFontWeightSemibold);
        CGFloat cw = ceil([wd sizeWithAttributes:@{NSFontAttributeName: f}].width) + 30;
        FlippedView *chip = [FlippedView new];
        chip.fill = Card(); chip.border = CardEdge(); chip.radius = 16;
        chip.frame = NSMakeRect(0, 0, cw, 32);
        NSTextField *t = Text(wd, f, Ink());
        t.frame = NSMakeRect(15, 7, cw - 24, 18);
        [chip addSubview:t];
        [_chipBox addSubview:chip];
    }
    _words.stringValue = [(words.count ? @"" : @"None yet.\n\n") stringByAppendingString:
        @"Names on your screen are hinted automatically while you dictate. To add words for good, open Settings, which starts Claude Code."];
    _words.textColor = Muted(); _words.font = Sans(13, NSFontWeightRegular);
    [self setFrameSize:self.frame.size];
}

- (void)setFrameSize:(NSSize)s {
    [super setFrameSize:s];
    CGFloat w = MIN(s.width - 88, 760), pad = round((s.width - MIN(s.width - 88, kPageMax)) / 2), top = 24;
    _title.frame = NSMakeRect(pad, top, w, 44);
    CGFloat hh = TextHeight(_hint.stringValue, _hint.font, w) + 6;
    _hint.frame = NSMakeRect(pad, top + 56, w, hh);
    CGFloat y = top + 56 + hh + 14;
    [_learn sizeToFit];
    _learn.frame = NSMakeRect(pad, y, _learn.frame.size.width, 20);
    y += 44;
    _learnedH.frame = NSMakeRect(pad + 4, y, w, 18);
    y += 28;
    if (_keys.count) {
        CGFloat ry = 0;
        for (FlippedView *row in _box.subviews) {
            row.frame = NSMakeRect(0, ry, w, 46);
            for (NSView *v in row.subviews) {
                if ([v isKindOfClass:[NSButton class]]) v.frame = NSMakeRect(w - 44, 11, 24, 24);
                else v.frame = NSMakeRect(22, 13, w - 80, 20);
            }
            ry += 46;
        }
        _box.frame = NSMakeRect(pad, y, w, ry);
        y += ry + 30;
    } else {
        _none.frame = NSMakeRect(pad + 4, y, w, 20);
        y += 46;
    }
    _wordsH.frame = NSMakeRect(pad + 4, y, w, 18);
    y += 28;
    CGFloat cx = 0, cy = 0;
    for (NSView *c in _chipBox.subviews) {
        if (cx > 0 && cx + c.frame.size.width > w) { cx = 0; cy += 40; }
        [c setFrameOrigin:NSMakePoint(cx, cy)];
        cx += c.frame.size.width + 8;
    }
    CGFloat chH = _chipBox.subviews.count ? cy + 32 : 0;
    _chipBox.frame = NSMakeRect(pad, y, w, chH);
    y += chH + (chH ? 14 : 0);
    CGFloat wh = TextHeight(_words.stringValue, _words.font, w) + 6;
    _words.frame = NSMakeRect(pad + 4, y, w, wh);
}

@end

#pragma mark - Recording chip

@interface ChipView : FlippedView
@end
@implementation ChipView
- (void)drawRect:(NSRect)r {
    NSRect b = NSInsetRect(self.bounds, 1, 1);
    NSBezierPath *p = [NSBezierPath bezierPathWithRoundedRect:b xRadius:b.size.height / 2 yRadius:b.size.height / 2];
    NSGradient *g = [[NSGradient alloc] initWithStartingColor:[NSColor colorWithSRGBRed:0.15 green:0.18 blue:0.46 alpha:0.97]
                                                  endingColor:[NSColor colorWithSRGBRed:0.05 green:0.06 blue:0.21 alpha:0.97]];
    [g drawInBezierPath:p angle:90];
    [[NSColor colorWithWhite:1 alpha:0.16] setStroke]; p.lineWidth = 1; [p stroke];
}
@end

@implementation NotesChip {
    NSPanel *_panel;
    NSTextField *_label, *_time;
    NSView *_dot;
    NSTimer *_timer;
    NSDate *_start;
    void (^_onStop)(void);
}

- (void)build {
    _panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, 320, 40)
                                        styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
                                          backing:NSBackingStoreBuffered defer:NO];
    BoloCapturePrivacy(_panel);
    _panel.level = NSStatusWindowLevel;
    _panel.opaque = NO; _panel.backgroundColor = NSColor.clearColor; _panel.hasShadow = YES;
    _panel.hidesOnDeactivate = NO; _panel.becomesKeyOnlyIfNeeded = YES;
    _panel.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorFullScreenAuxiliary;
    ChipView *v = [[ChipView alloc] initWithFrame:NSMakeRect(0, 0, 320, 40)];
    _panel.contentView = v;
    _dot = [[NSView alloc] initWithFrame:NSMakeRect(16, 15, 10, 10)];
    _dot.wantsLayer = YES;
    _dot.layer.cornerRadius = 5;
    _dot.layer.backgroundColor = NSColor.systemRedColor.CGColor;
    _label = Text(@"", Sans(13, NSFontWeightMedium), [NSColor colorWithWhite:1 alpha:0.92]);
    _time = Text(@"00:00", [NSFont monospacedDigitSystemFontOfSize:13 weight:NSFontWeightMedium], SaffronC(1));
    NSButton *stop = [NSButton buttonWithTitle:@"Stop" target:self action:@selector(stopPressed)];
    stop.bordered = NO;
    stop.attributedTitle = [[NSAttributedString alloc] initWithString:@"Stop"
                                                           attributes:@{NSFontAttributeName: Sans(13, NSFontWeightSemibold),
                                                                        NSForegroundColorAttributeName: NSColor.whiteColor}];
    _label.frame = NSMakeRect(36, 11, 170, 18);
    _time.frame = NSMakeRect(206, 11, 54, 18);
    stop.frame = NSMakeRect(262, 6, 46, 28);
    for (NSView *x in @[_dot, _label, _time, stop]) [v addSubview:x];
}

- (void)showTitle:(NSString *)title start:(NSDate *)start onStop:(void (^)(void))onStop {
    if (!_panel) [self build];
    _start = start;
    _onStop = [onStop copy];
    _label.stringValue = [NSString stringWithFormat:@"Taking notes · %@", title];
    NSScreen *s = NSScreen.mainScreen ?: NSScreen.screens.firstObject;
    NSRect vf = s.visibleFrame;
    [_panel setFrameOrigin:NSMakePoint(round(NSMidX(vf) - 160), NSMaxY(vf) - 52)];
    [_panel orderFrontRegardless];
    [_timer invalidate];
    __weak typeof(self) weakSelf = self;
    _timer = [NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(__unused NSTimer *t) { [weakSelf tick]; }];
    [self tick];
}

- (void)tick {
    NSInteger sec = (NSInteger)[[NSDate date] timeIntervalSinceDate:_start];
    _time.stringValue = sec >= 3600 ? [NSString stringWithFormat:@"%ld:%02ld:%02ld", (long)(sec / 3600), (long)(sec / 60 % 60), (long)(sec % 60)]
                                    : [NSString stringWithFormat:@"%02ld:%02ld", (long)(sec / 60), (long)(sec % 60)];
    _dot.alphaValue = sec % 2 ? 0.45 : 1.0;   // a slow blink so it reads as "recording"
}

- (void)stopPressed { if (_onStop) _onStop(); }

- (void)hide {
    [_timer invalidate]; _timer = nil;
    [_panel orderOut:nil];
}

@end

#pragma mark - Home: the daily front door

// Today's XP as a thick ring with the number inside.
@interface XPRing : NSView
@property (nonatomic) NSUInteger value, goal;
@end
@implementation XPRing
- (void)drawRect:(NSRect)dirty {
    NSRect b = NSInsetRect(self.bounds, 12, 12);
    NSPoint c = NSMakePoint(NSMidX(b), NSMidY(b));
    CGFloat r = b.size.width / 2;
    NSBezierPath *t = [NSBezierPath bezierPath];
    [t appendBezierPathWithArcWithCenter:c radius:r startAngle:0 endAngle:360];
    t.lineWidth = 18; [Track() setStroke]; [t stroke];
    double f = self.goal ? MIN(1.0, (double)self.value / self.goal) : 0;
    if (f > 0) {
        NSBezierPath *a = [NSBezierPath bezierPath];
        [a appendBezierPathWithArcWithCenter:c radius:r startAngle:90 endAngle:90 - 360 * f clockwise:YES];
        a.lineWidth = 18; a.lineCapStyle = NSLineCapStyleRound;
        [(self.value >= self.goal ? GoodFill() : SaffronC(1)) setStroke]; [a stroke];
    }
    NSMutableParagraphStyle *ps = [NSMutableParagraphStyle new]; ps.alignment = NSTextAlignmentCenter;
    NSString *num = [NSString stringWithFormat:@"%lu", (unsigned long)self.value];
    NSDictionary *big = @{NSFontAttributeName: Display(44), NSForegroundColorAttributeName: Ink(), NSParagraphStyleAttributeName: ps};
    NSDictionary *small = @{NSFontAttributeName: Sans(14, NSFontWeightRegular), NSForegroundColorAttributeName: Muted(), NSParagraphStyleAttributeName: ps};
    [num drawInRect:NSMakeRect(0, c.y - 8, self.bounds.size.width, 54) withAttributes:big];
    [[NSString stringWithFormat:@"of %lu XP", (unsigned long)self.goal] drawInRect:NSMakeRect(0, c.y - 30, self.bounds.size.width, 20) withAttributes:small];
}
@end

@interface DashView : FlippedView
- (instancetype)initWithActions:(id<BoloHubActions>)actions;
- (void)reload;
@property (nonatomic, copy) void (^onNavigate)(NSInteger page, NSString *_Nullable arg);
@end

@implementation DashView {
    __weak id<BoloHubActions> _actions;
    NSScrollView *_scroll;
    FlippedView *_doc;
    NSInteger _weekOffset;   // 0 this week, -1 last week...
}

- (instancetype)initWithActions:(id<BoloHubActions>)actions {
    if ((self = [super initWithFrame:NSZeroRect])) {
        _actions = actions;
        _scroll = [NSScrollView new];
        _scroll.drawsBackground = NO; _scroll.hasVerticalScroller = YES; _scroll.autohidesScrollers = YES;
        _doc = [FlippedView new];
        _scroll.documentView = _doc;
        [self addSubview:_scroll];
    }
    return self;
}

- (void)reload { [self rebuild]; }
- (void)setFrameSize:(NSSize)s { [super setFrameSize:s]; _scroll.frame = self.bounds; [self rebuild]; }

- (void)go:(NSButton *)b { if (self.onNavigate) self.onNavigate(b.tag, b.identifier); }

- (NSButton *)link:(NSString *)title page:(NSInteger)page arg:(NSString *)arg {
    NSButton *b = [NSButton buttonWithTitle:title target:self action:@selector(go:)];
    b.bezelStyle = NSBezelStyleRounded;
    b.font = Sans(13.5, NSFontWeightSemibold);
    b.tag = page; b.identifier = arg;
    [b sizeToFit];
    [b setFrameSize:NSMakeSize(b.frame.size.width + 16, 28)];
    return b;
}

static NSString *MeetingTitleInDir(NSString *dir) {
    NSData *js = [NSData dataWithContentsOfFile:[dir stringByAppendingPathComponent:@"summary.json"]];
    NSDictionary *sum = js ? [NSJSONSerialization JSONObjectWithData:js options:0 error:nil] : nil;
    NSString *t = [sum isKindOfClass:[NSDictionary class]] ? sum[@"title"] : nil;
    if ([t isKindOfClass:[NSString class]] && t.length) return t;
    NSString *name = dir.lastPathComponent;
    NSString *app = name.length > 15 ? [[name substringFromIndex:15] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet] : @"";
    return app.length && ![app isEqualToString:@"Notes"] ? [app stringByAppendingString:@" call"] : @"Meeting notes";
}

// One row of today's session checklist: a coloured icon tile, a title and a short line, the time on the right.
static FlippedView *SessionRow(NSString *symbol, NSColor *tile, NSColor *tint, NSString *title, NSString *detail, NSString *right, BOOL done, CGFloat w) {
    FlippedView *row = [FlippedView new];
    row.fill = tint; row.radius = 16;
    row.frame = NSMakeRect(0, 0, w, 62);
    FlippedView *t = [FlippedView new];
    t.fill = done ? GoodFill() : tile; t.radius = 12;
    t.frame = NSMakeRect(12, 12, 38, 38);
    NSImageView *ic = [NSImageView imageViewWithImage:Symbol(done ? @"checkmark" : symbol, 15, done ? NSColor.whiteColor : OnAccent()) ?: [NSImage new]];
    ic.frame = NSMakeRect(9, 9, 20, 20);
    [t addSubview:ic];
    [row addSubview:t];
    NSTextField *tt = Text(title, Sans(15, NSFontWeightSemibold), Ink());
    tt.lineBreakMode = NSLineBreakByTruncatingTail;
    tt.frame = NSMakeRect(64, 11, w - 160, 20);
    [row addSubview:tt];
    NSTextField *dt = Text(detail, Sans(13, NSFontWeightRegular), Muted());
    dt.lineBreakMode = NSLineBreakByTruncatingTail;
    dt.frame = NSMakeRect(64, 32, w - 160, 18);
    [row addSubview:dt];
    NSTextField *rt = Text(right, Sans(14, NSFontWeightSemibold), done ? GoodInk() : Ink());
    rt.alignment = NSTextAlignmentRight;
    rt.frame = NSMakeRect(w - 92, 21, 78, 20);
    [row addSubview:rt];
    return row;
}

- (void)rebuild {
    for (NSView *v in [_doc.subviews copy]) [v removeFromSuperview];
    CGFloat W = MAX(640, _scroll.contentSize.width), w = MIN(W - 88, kPageMax), pad = round((W - w) / 2), y = 24;
    NSArray *history = BoloLoadCoachHistory([_actions hubNotesFolder]);
    NSDictionary *coachPath = BoloAdvanceCoachPath(history, [NSDate date]);
    NSDictionary *settings = [_actions hubGymSettings];
    NSArray *log = BoloLoadGymLog(nil);
    NSDictionary *g = BoloGymGame(log, history, settings[@"path"], [coachPath[@"focus"] valueForKey:@"skill"] ?: @[],
                                  [settings[@"goal"] unsignedIntegerValue], [NSDate date]);
    BOOL wide = w >= 820;
    NSUInteger streak = [g[@"streak"] unsignedIntegerValue], xp = [g[@"xpToday"] unsignedIntegerValue], goal = [g[@"goal"] unsignedIntegerValue];

    // Today's session: warm-up, the next lesson, and an open quest, with the XP ring beside it.
    BOOL warmToday = NO;
    NSISO8601DateFormatter *iso = [NSISO8601DateFormatter new];
    for (NSDictionary *e in log) {
        id d = e[@"date"];
        NSDate *when = [d isKindOfClass:[NSDate class]] ? d : [d isKindOfClass:[NSString class]] ? [iso dateFromString:d] : nil;
        if ([e[@"kind"] isEqualToString:@"warmup"] && when && [[NSCalendar currentCalendar] isDateInToday:when]) warmToday = YES;
    }
    NSString *cur = g[@"path"][@"current"];
    NSDictionary *curL = [cur length] ? BoloGymLesson(cur) : nil;
    NSDictionary *quest = nil;
    for (NSDictionary *q in g[@"quests"]) if (![q[@"done"] boolValue] && ![q[@"id"] isEqualToString:@"warmup"]) { quest = q; break; }
    double warmSec = 0; for (NSDictionary *st in BoloGymWarmup()) warmSec += [st[@"seconds"] doubleValue];
    double lessonSec = curL ? [curL[@"limit"] doubleValue] : 0;
    int minutes = (int)ceil(((warmToday ? 0 : warmSec) + lessonSec + (quest ? 60 : 0)) / 60.0);

    FlippedView *hero = CardBox();
    [_doc addSubview:hero];
    CGFloat heroW = wide ? round(w * 0.64) : w, in = 28, ringW = 200;
    CGFloat listW = heroW - in * 2 - (wide ? ringW + 24 : 0), hy = 26;
    NSDateFormatter *df = [NSDateFormatter new]; df.dateFormat = @"EEEE d MMM";
    PutIn(hero, Text([df stringFromDate:[NSDate date]], Sans(14, NSFontWeightRegular), Muted()), in, hy, listW);
    hy += 22;
    NSString *headline = minutes > 0 ? [NSString stringWithFormat:@"Your %d-minute session", minutes] : @"Today's practice is done";
    hy = PutIn(hero, Para(headline, Display(40), Ink()), in, hy, listW) + 16;
    NSMutableArray *rows = [NSMutableArray array];
    [rows addObject:SessionRow(@"waveform", SaffronC(1), WarnTint(), @"Warm-up", @"7 steps: breath, trill, siren, hum",
                               warmToday ? @"Done" : [NSString stringWithFormat:@"%.0f min", round(warmSec / 60)], warmToday, listW)];
    if (curL) [rows addObject:SessionRow(@"text.alignleft", Indigo(), CoolTint(), [@"Lesson: " stringByAppendingString:curL[@"title"]],
                                         settings[@"path"] ? [NSString stringWithFormat:@"%@ path", PathTitle(settings[@"path"])] : @"",
                                         [NSString stringWithFormat:@"%@", Clock(lessonSec)], NO, listW)];
    else [rows addObject:SessionRow(@"map", Indigo(), CoolTint(), @"Pick a path", @"Voice modulation or career communication", @"", NO, listW)];
    if (quest) [rows addObject:SessionRow(@"star", GoodFill(), GoodTint(), [@"Quest: " stringByAppendingString:quest[@"title"]], @"+5 XP", @"", NO, listW)];
    for (FlippedView *r in rows) { [r setFrameOrigin:NSMakePoint(in, hy)]; [hero addSubview:r]; hy += 70; }
    hy += 6;
    NSButton *start = Primary(minutes > 0 ? @"Start session" : @"Practise again", self, @selector(go:));
    start.tag = 5; start.identifier = @"session";
    start.image = Symbol(@"play.fill", 12, OnAccent());
    start.font = Sans(16, NSFontWeightBold);
    start.frame = NSMakeRect(in, hy, PrimaryWidth(start) + 16, 48);
    [hero addSubview:start];
    hy += 48 + 26;
    if (wide) {
        XPRing *ring = [[XPRing alloc] initWithFrame:NSMakeRect(heroW - in - ringW, 60, ringW, ringW)];
        ring.value = xp; ring.goal = goal;
        [hero addSubview:ring];
        NSString *toGo = xp >= goal ? @"Today's goal reached" : [NSString stringWithFormat:@"%lu XP to today's goal", (unsigned long)(goal - xp)];
        NSTextField *tg = Text(toGo, Sans(14, NSFontWeightSemibold), xp >= goal ? GoodInk() : Ink());
        tg.alignment = NSTextAlignmentCenter;
        tg.frame = NSMakeRect(heroW - in - ringW, 60 + ringW + 10, ringW, 20);
        [hero addSubview:tg];
        NSString *chips = [NSString stringWithFormat:@"%@  ·  %@ league", streak ? [NSString stringWithFormat:@"%lu-day streak", (unsigned long)streak] : @"No streak yet", g[@"league"]];
        NSTextField *ch = Text(chips, Sans(12.5, NSFontWeightMedium), Muted());
        ch.alignment = NSTextAlignmentCenter;
        ch.frame = NSMakeRect(heroW - in - ringW - 20, 60 + ringW + 34, ringW + 40, 18);
        [hero addSubview:ch];
        hy = MAX(hy, 60 + ringW + 70);
    } else {
        hy = PutIn(hero, Text([NSString stringWithFormat:@"%lu / %lu XP today  ·  %@", (unsigned long)xp, (unsigned long)goal,
                               streak ? [NSString stringWithFormat:@"%lu-day streak", (unsigned long)streak] : @"no streak yet"],
                              Sans(13.5, NSFontWeightSemibold), Ink()), in, hy - 10, listW) + 20;
    }

    // This week: the practice strip and dictation numbers, on a dark card.
    FlippedView *week = [FlippedView new];
    week.fill = Dyn(RGB(0.059, 0.106, 0.176), Card()); week.border = CardEdge(); week.radius = 22;
    [_doc addSubview:week];
    CGFloat weekW = wide ? w - heroW - 18 : w, wy = 24, wi = 24, wcw = weekW - wi * 2;
    NSColor *wInk = Dyn(NSColor.whiteColor, Ink()), *wMuted = Dyn(RGB(0.667, 0.706, 0.765), Muted()), *wTile = Dyn(RGB(0.106, 0.165, 0.259), Track());
    NSArray *hrows = [_actions hubHistoryRows];
    NSDictionary *wk = BoloWeekView(BoloLoadGymLog(nil), hrows, [NSDate date], _weekOffset);
    _weekOffset = [wk[@"offset"] integerValue];
    BOOL current = _weekOffset == 0;
    PutIn(week, Text(wk[@"label"], Display(22), wInk), wi, wy, wcw - 80);
    __weak typeof(self) weakSelf = self;
    NSArray *arrows = @[@[@"chevron.left", @(-1), @"Previous week"], @[@"chevron.right", @1, @"Next week"]];
    for (NSUInteger a = 0; a < 2; a++) {
        NSInteger step = [arrows[a][1] integerValue];
        BOOL can = step < 0 ? _weekOffset > [wk[@"earliest"] integerValue] : _weekOffset < 0;
        BlockButton *b = [BlockButton withTitle:@"" image:Symbol(arrows[a][0], 12, can ? wInk : wMuted) handler:^(BlockButton *btn) {
            typeof(self) me = weakSelf;
            if (!me) return;
            me->_weekOffset += step;
            [me rebuild];
        }];
        b.enabled = can;
        b.toolTip = can ? arrows[a][2] : (step < 0 ? @"This is the week you started" : nil);
        b.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];   // the card is dark in both modes
        b.frame = NSMakeRect(wi + wcw - 72 + a * 38, wy + 2, 32, 28);
        [week addSubview:b];
    }
    wy += 40;
    NSArray *letters = @[@"M", @"T", @"W", @"T", @"F", @"S", @"S"];
    NSInteger todayIdx = current ? ([[NSCalendar currentCalendar] component:NSCalendarUnitWeekday fromDate:[NSDate date]] + 5) % 7 : -1;
    CGFloat dw = (wcw - 6 * 6) / 7;
    for (NSInteger i = 0; i < 7; i++) {
        NSTextField *l = Text(letters[(NSUInteger)i], Sans(12, i == todayIdx ? NSFontWeightBold : NSFontWeightMedium), i == todayIdx ? wInk : wMuted);
        l.alignment = NSTextAlignmentCenter;
        l.frame = NSMakeRect(wi + i * (dw + 6), wy, dw, 16);
        [week addSubview:l];
        FlippedView *d = [FlippedView new];
        BOOL active = [wk[@"days"][(NSUInteger)i] boolValue];
        d.fill = active ? SaffronC(1) : wTile; d.radius = 10;
        if (i == todayIdx && !active) { d.fill = nil; d.border = SaffronC(1); }
        d.frame = NSMakeRect(wi + i * (dw + 6), wy + 20, dw, 34);
        d.toolTip = active ? wk[@"dayKinds"][(NSUInteger)i] : nil;
        [week addSubview:d];
    }
    wy += 74;
    NSDictionary *hst = BoloHistoryStats(hrows, [NSDate date]);
    NSUInteger todayWords = 0;
    for (NSDictionary *r in hrows) if ([[NSCalendar currentCalendar] isDateInToday:r[@"time"]]) todayWords += [r[@"words"] unsignedIntegerValue];
    NSUInteger dd = [wk[@"dictDays"] unsignedIntegerValue];
    NSArray *nums = current
        ? @[@[Compact([hst[@"totalWords"] unsignedIntegerValue]), @"words dictated"],
            @[[hst[@"wpm"] unsignedIntegerValue] ? [hst[@"wpm"] stringValue] : @"-", @"words a minute"],
            @[Compact(todayWords), @"words today"]]
        : @[@[Compact([wk[@"words"] unsignedIntegerValue]), @"words that week"],
            @[[wk[@"wpm"] unsignedIntegerValue] ? [wk[@"wpm"] stringValue] : @"-", @"words a minute"],
            @[[NSString stringWithFormat:@"%lu", (unsigned long)dd], dd == 1 ? @"day you dictated" : @"days you dictated"]];
    CGFloat nw = wcw / 3;
    for (NSUInteger i = 0; i < nums.count; i++) {
        PutIn(week, Text(nums[i][0], Display(26), wInk), wi + i * nw, wy, nw);
        PutIn(week, Text(nums[i][1], Sans(12, NSFontWeightRegular), wMuted), wi + i * nw, wy + 34, nw);
    }
    wy += 66;
    // The strip counts any use; the streak and its freezes come from the Voice gym alone, so say so.
    wy = PutIn(week, Para(streak >= 7 ? [NSString stringWithFormat:@"%@ streak freezes saved from the Voice gym.", g[@"freezes"]]
                                      : @"Practise in the Voice gym seven days in a row to earn a streak freeze, so one missed day won't reset you.",
                          Sans(13, NSFontWeightRegular), wMuted), wi, wy, wcw) + 12;
    NSButton *all = [self link:@"See all dictations" page:6 arg:nil];
    [all setFrameOrigin:NSMakePoint(wi, wy)];
    all.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];   // the card is dark in both modes
    [week addSubview:all];
    wy += 50;

    CGFloat rowH = wide ? MAX(hy, wy) : 0;
    hero.frame = NSMakeRect(pad, y, heroW, wide ? rowH : hy);
    week.frame = wide ? NSMakeRect(pad + heroW + 18, y, weekW, rowH) : NSMakeRect(pad, y + hy + 18, w, wy);
    y += wide ? rowH + 18 : hy + 18 + wy + 18;

    // Focus from your meetings, with bars against the graduation mark, and one line to fix.
    CGFloat leftW = wide ? round(w * 0.42) : w, rightW = wide ? w - leftW - 18 : w;
    FlippedView *focus = CardBox();
    [_doc addSubview:focus];
    CGFloat fy = 24, fw = leftW - 52;
    PutIn(focus, Text(@"Focus from your meetings", Display(22), Ink()), 26, fy, fw);
    fy += 42;
    NSArray *fs = coachPath[@"focus"];
    if (!fs.count) {
        NSUInteger left = [coachPath[@"baselineNeeded"] unsignedIntegerValue] - MIN([coachPath[@"baselineNeeded"] unsignedIntegerValue], [coachPath[@"coached"] unsignedIntegerValue]);
        fy = PutIn(focus, Para([NSString stringWithFormat:@"Coach %lu more meeting%@ to set your baseline. Then Bolo picks the two skills to work on.",
                                (unsigned long)left, left == 1 ? @"" : @"s"], Sans(14, NSFontWeightRegular), Ink()), 26, fy, fw) + 16;
    } else for (NSDictionary *f in fs) {
        double latest = [f[@"latest"] doubleValue];
        NSTextField *nm = Text(SkillLabel(f[@"skill"]), Sans(15, NSFontWeightSemibold), Ink());
        nm.frame = NSMakeRect(26, fy, fw - 60, 20);
        [focus addSubview:nm];
        NSTextField *sc = Text([NSString stringWithFormat:@"%@ / 10", f[@"latest"]], Sans(15, NSFontWeightSemibold), Ink());
        sc.alignment = NSTextAlignmentRight;
        sc.frame = NSMakeRect(26 + fw - 60, fy, 60, 20);
        [focus addSubview:sc];
        fy += 28;
        FlippedView *tr = [FlippedView new];
        tr.fill = Track(); tr.radius = 6;
        tr.frame = NSMakeRect(26, fy, fw, 12);
        [focus addSubview:tr];
        FlippedView *bf = [FlippedView new];
        bf.fill = Indigo(); bf.radius = 6;
        bf.frame = NSMakeRect(0, 0, MAX(12, fw * MIN(1, latest / 10)), 12);
        [tr addSubview:bf];
        FlippedView *mark = [FlippedView new];
        mark.fill = Ink(); mark.radius = 1.5;
        mark.frame = NSMakeRect(26 + fw * 0.7 - 1.5, fy - 4, 3, 20);
        mark.toolTip = @"7 graduates the skill";
        [focus addSubview:mark];
        fy += 22;
        fy = PutIn(focus, Para(BoloSkillCue(f[@"skill"]), Sans(13, NSFontWeightRegular), Muted()), 26, fy, fw) + 16;
    }
    NSButton *oc = [self link:@"See your coaching path" page:40 arg:nil];
    [oc setFrameOrigin:NSMakePoint(26, fy)];
    [focus addSubview:oc];
    fy += 52;

    FlippedView *fix = CardBox();
    [_doc addSubview:fix];
    CGFloat xy = 24, xw = rightW - 52;
    NSDictionary *last = nil;
    for (NSDictionary *h in history.reverseObjectEnumerator) if (BoloMeetingTypeIsCoached(h[@"type"])) { last = h; break; }
    NSDictionary *moment = [last[@"report"][@"moments"] isKindOfClass:[NSArray class]] ? [last[@"report"][@"moments"] firstObject] : nil;
    PutIn(fix, Text(moment ? @"One line to fix" : @"Latest coached meeting", Display(22), Ink()), 26, xy, xw);
    if (last) {
        NSDateFormatter *mf = [NSDateFormatter new]; mf.dateFormat = @"EEE d MMM";
        NSTextField *meta = Text([NSString stringWithFormat:@"%@, %@, %@", MeetingTitleInDir(last[@"dir"]), [mf stringFromDate:last[@"date"]],
                                  [BoloMeetingTypeLabel(last[@"type"]) lowercaseString]], Sans(13, NSFontWeightRegular), Muted());
        meta.alignment = NSTextAlignmentRight;
        meta.lineBreakMode = NSLineBreakByTruncatingTail;
        meta.frame = NSMakeRect(26 + xw - 320, xy + 6, 320, 18);
        [fix addSubview:meta];
    }
    xy += 42;
    if (moment) {
        BOOL side = xw >= 480;
        CGFloat bw = side ? (xw - 12) / 2 : xw;
        NSArray *boxes = @[@[@"You said", moment[@"said"] ?: @"", Track(), WarnInk()], @[@"Try", moment[@"better"] ?: @"", GoodTint(), GoodInk()]];
        CGFloat bh = 0;
        NSMutableArray *made = [NSMutableArray array];
        for (NSArray *bx in boxes) {
            FlippedView *b = [FlippedView new];
            b.fill = bx[2]; b.radius = 16;
            NSTextField *lab = Text(bx[0], Sans(12, NSFontWeightBold), bx[3]);
            lab.frame = NSMakeRect(16, 14, bw - 32, 16);
            [b addSubview:lab];
            NSTextField *body = Para([NSString stringWithFormat:@"\"%@\"", bx[1]], Sans(14.5, NSFontWeightRegular), Ink());
            CGFloat th = FieldHeight(body, bw - 32);
            body.frame = NSMakeRect(16, 36, bw - 32, th);
            [b addSubview:body];
            bh = MAX(bh, th + 52);
            [made addObject:b];
        }
        for (NSUInteger i = 0; i < made.count; i++) {
            FlippedView *b = made[i];
            b.frame = side ? NSMakeRect(26 + i * (bw + 12), xy, bw, bh) : NSMakeRect(26, xy + i * (bh + 10), bw, bh);
            [fix addSubview:b];
        }
        xy += side ? bh + 16 : bh * 2 + 26;
    } else if (last) {
        NSString *head = last[@"report"][@"headline"];
        if ([head length]) xy = PutIn(fix, Para(head, Sans(14, NSFontWeightRegular), Ink()), 26, xy, xw) + 14;
    } else {
        xy = PutIn(fix, Para(@"No coached meetings yet. When your next call's notes finish, Bolo coaches it and the line worth fixing shows up here.",
                             Sans(14, NSFontWeightRegular), Muted()), 26, xy, xw) + 16;
    }
    if (last) {
        NSButton *orep = [self link:@"Open the full report" page:4 arg:last[@"dir"]];
        [orep setFrameOrigin:NSMakePoint(26, xy)];
        [fix addSubview:orep];
        xy += 52;
    }
    CGFloat row2 = wide ? MAX(fy, xy) : 0;
    focus.frame = NSMakeRect(pad, y, leftW, wide ? row2 : fy);
    fix.frame = wide ? NSMakeRect(pad + leftW + 18, y, rightW, row2) : NSMakeRect(pad, y + fy + 18, w, xy);
    y += wide ? row2 + 40 : fy + 18 + xy + 40;
    [_doc setFrameSize:NSMakeSize(W, MAX(y, _scroll.contentSize.height))];
}

@end

#pragma mark - Screen share privacy

BOOL BoloHideFromCapture = NO;
void BoloCapturePrivacy(NSWindow *w) { w.sharingType = BoloHideFromCapture ? NSWindowSharingNone : NSWindowSharingReadOnly; }
void BoloApplyCapturePrivacy(void) { for (NSWindow *w in NSApp.windows) BoloCapturePrivacy(w); }

#pragma mark - The window

@interface HubWindow () <NSWindowDelegate>
@end

// One segment of the top tab bar (and of the sub-tabs under it): a pill when selected.
@interface PillTab : NSButton
@property (nonatomic) BOOL selectedItem;
@property (nonatomic, copy) NSString *label;
@property (nonatomic) CGFloat fontSize;
@end
@implementation PillTab
- (void)drawRect:(NSRect)r {
    if (self.selectedItem) {
        CGFloat rad = self.bounds.size.height / 2;
        [Selected() setFill];
        [[NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:rad yRadius:rad] fill];
    }
    NSDictionary *a = @{NSFontAttributeName: Sans(self.fontSize ?: 14, self.selectedItem ? NSFontWeightSemibold : NSFontWeightMedium),
                        NSForegroundColorAttributeName: self.selectedItem ? Ink() : Muted()};
    NSSize ts = [self.label sizeWithAttributes:a];
    [self.label drawAtPoint:NSMakePoint((self.bounds.size.width - ts.width) / 2, (self.bounds.size.height - ts.height) / 2) withAttributes:a];
}
- (void)resetCursorRects { [self addCursorRect:self.bounds cursor:NSCursor.pointingHandCursor]; }
@end

#pragma mark - Settings page

// Its own page, opened only from the gear: every setting people change, saved as soon as it changes.
@interface SettingsView : FlippedView
- (instancetype)initWithActions:(id<BoloHubActions>)actions;
- (void)reload;
@end

@implementation SettingsView {
    __weak id<BoloHubActions> _actions;
    NSScrollView *_scroll;
    FlippedView *_doc;
}

- (instancetype)initWithActions:(id<BoloHubActions>)actions {
    if ((self = [super initWithFrame:NSZeroRect])) {
        _actions = actions;
        _scroll = [NSScrollView new];
        _scroll.drawsBackground = NO; _scroll.hasVerticalScroller = YES; _scroll.autohidesScrollers = YES;
        _doc = [FlippedView new];
        _scroll.documentView = _doc;
        [self addSubview:_scroll];
    }
    return self;
}

- (void)setFrameSize:(NSSize)s { [super setFrameSize:s]; _scroll.frame = self.bounds; [self reload]; }

- (void)reload {
    for (NSView *v in [_doc.subviews copy]) [v removeFromSuperview];
    CGFloat W = MAX(640, _scroll.contentSize.width), w = MIN(W - 88, 860), pad = round((W - w) / 2), y = 24;
    NSTextField *t = Text(@"Settings", Display(34), Ink());
    t.frame = NSMakeRect(pad, y, w, 44);
    [_doc addSubview:t];
    y += 50;
    NSTextField *sub = Text(@"Changes save as you make them and take effect straight away.", Sans(14, NSFontWeightRegular), Muted());
    sub.frame = NSMakeRect(pad, y, w, 20);
    [_doc addSubview:sub];
    y += 38;
    y = [self buildSettingsAtY:y x:pad w:w] + 40;
    [_doc setFrameSize:NSMakeSize(W, MAX(y, _scroll.contentSize.height))];
}

- (void)switchFlipped:(NSSwitch *)sw {
    [_actions hubSetSetting:sw.identifier value:@(sw.state == NSControlStateValueOn)];
    if ([sw.identifier isEqualToString:@"detect"]) [self reload];   // starting without asking needs calls to be noticed
}
- (void)askAgainPicked:(NSPopUpButton *)p {
    NSString *app = p.selectedItem.representedObject;
    if (!app.length) return;
    [_actions hubSetSetting:@"askAgain" value:app];
    [self reload];
}
- (void)chooseNotesFolder {
    NSOpenPanel *panel = [NSOpenPanel openPanel];
    panel.canChooseDirectories = YES; panel.canChooseFiles = NO; panel.canCreateDirectories = YES;
    panel.prompt = @"Use this folder";
    panel.message = @"New meeting notes go here. Notes already saved stay where they are.";
    NSString *now = [[_actions hubSettings][@"notesFolder"] stringByExpandingTildeInPath];
    if (now.length) panel.directoryURL = [NSURL fileURLWithPath:now];
    void (^done)(NSModalResponse) = ^(NSModalResponse r) {
        if (r != NSModalResponseOK || !panel.URL.path.length) return;
        [self->_actions hubSetSetting:@"notesFolder" value:panel.URL.path];
        [self reload];
    };
    if (self.window) [panel beginSheetModalForWindow:self.window completionHandler:done];
    else done([panel runModal]);
}
- (void)settingPicked:(NSPopUpButton *)p {
    [_actions hubSetSetting:p.identifier value:p.selectedItem.representedObject];
    // the engine decides which rows apply (Claude model pickers, the Ollama model), so redraw
    if ([p.identifier isEqualToString:@"aiEngine"] || [p.identifier isEqualToString:@"ollamaModel"]) [self reload];
}
- (void)reminderTimePicked:(NSDatePicker *)d {
    NSDateFormatter *f = [NSDateFormatter new]; f.dateFormat = @"HH:mm"; f.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    [_actions hubSetSetting:@"time" value:[f stringFromDate:d.dateValue]];
}
- (void)moreSettings { [_actions hubOpenSettings]; }
- (void)editAboutYou { [SetupWindow showWithActions:_actions editing:YES]; }

static NSPopUpButton *SettingPopup(NSString *key, NSArray<NSArray *> *options, id current, id target) {
    NSPopUpButton *pk = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(0, 0, 220, 28) pullsDown:NO];
    pk.font = Sans(13, NSFontWeightRegular);
    for (NSArray *o in options) { [pk addItemWithTitle:o[0]]; pk.lastItem.representedObject = o[1]; }
    for (NSMenuItem *it in pk.itemArray) if ([it.representedObject isEqual:current]) [pk selectItem:it];
    pk.identifier = key; pk.target = target; pk.action = @selector(settingPicked:);
    return pk;
}

// Every setting people change, editable right here and saved as soon as it changes.
- (CGFloat)buildSettingsAtY:(CGFloat)y0 x:(CGFloat)x w:(CGFloat)w {
    FlippedView *card = [FlippedView new];
    card.fill = Card(); card.border = CardEdge(); card.radius = 22;
    [_doc addSubview:card];
    CGFloat in = 24, cw = w - in * 2, y = 20;
    y += 4;
    NSDictionary *st = [_actions hubSettings];
    NSMutableArray *models = [NSMutableArray array];
    for (NSArray *m in BoloClaudeModels()) [models addObject:@[m[1], m[0]]];
    NSDateFormatter *hm = [NSDateFormatter new]; hm.dateFormat = @"HH:mm"; hm.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    NSDatePicker *time = [NSDatePicker new];
    time.datePickerStyle = NSDatePickerStyleTextFieldAndStepper;
    time.datePickerElements = NSDatePickerElementFlagHourMinute;
    time.dateValue = [hm dateFromString:st[@"time"]] ?: [hm dateFromString:@"18:30"];
    time.font = Sans(13, NSFontWeightRegular);
    time.target = self; time.action = @selector(reminderTimePicked:);
    [time sizeToFit];

    NSArray *never = st[@"neverAsk"] ?: @[];
    NSString *neverAskHint = never.count ? [never componentsJoinedByString:@", "] : @"None yet. Pick Never on a meeting card to add one.";
    NSPopUpButton *neverAsk = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(0, 0, 220, 28) pullsDown:YES];
    neverAsk.font = Sans(13, NSFontWeightRegular);
    [neverAsk addItemWithTitle:never.count ? @"Ask again in..." : @"No apps"];
    for (NSString *app in never) { [neverAsk addItemWithTitle:app]; neverAsk.lastItem.representedObject = app; }
    neverAsk.enabled = never.count > 0;
    neverAsk.target = self; neverAsk.action = @selector(askAgainPicked:);
    NSButton *folder = [NSButton buttonWithTitle:@"Choose folder" target:self action:@selector(chooseNotesFolder)];
    folder.bezelStyle = NSBezelStyleRounded; folder.font = Sans(13, NSFontWeightSemibold);

    // section, label, hint, control
    NSButton *about = [NSButton buttonWithTitle:@"Edit your details" target:self action:@selector(editAboutYou)];
    about.bezelStyle = NSBezelStyleRounded; about.font = Sans(13, NSFontWeightSemibold);
    NSString *who = [st[@"userName"] length] ? [NSString stringWithFormat:@"%@, %@", st[@"userName"], [st[@"userRole"] length] ? st[@"userRole"] : @"role not set"]
                                             : @"Not set yet";
    NSArray *rows = @[
        @[@"About you", @"Name, role and goals", [NSString stringWithFormat:@"%@. The coach also keeps a note of what it learns.", who], about],
        @[@"", @"Share anonymous usage counts", @"Helps count how many people use Bolo. Never your words, audio or details.", @"analytics"],
        @[@"Dictation", @"Dictation key", @"Hold it to talk. Add Space for hands-free.",
          SettingPopup(@"hotkey", @[@[@"Right Option", @"right_option"], @[@"Right Command", @"right_command"], @[@"Fn", @"fn"], @[@"Fn + R", @"fn+r"], @[@"R", @"r"]], st[@"hotkey"], self)],
        @[@"", @"Language", @"English unless you pick another. Hinglish writes Hindi words in English letters.",
          SettingPopup(@"language", @[@[@"Auto-detect", @"auto"], @[@"English", @"en"], @[@"Hindi", @"hi"], @[@"Hinglish", @"hinglish"]], st[@"language"], self)],
        @[@"", @"Hint names from my screen", @"Spells names right when they're on screen. Nothing is saved.", @"screenContext"],
        @[@"", @"Learn from my edits", @"Remembers words you fix in the text box.", @"learn"],
        @[@"", @"Sounds", @"A soft click when dictation starts and stops.", @"sounds"],
        @[@"", @"Floating bar", @"The bar at the edge of your screen with the mic and transforms.", @"floatingBar"],
        @[@"Notetaker", @"Notice calls", @"Spots when a call app starts using your microphone.", @"detect"],
        @[@"", @"Start notes without asking", @"Records as soon as Bolo notices a call. Tell the others you're recording.", @"autoStart"],
        @[@"", @"When a call ends", @"What Bolo does once the call app lets go of your microphone.",
          SettingPopup(@"endAction", @[@[@"Ask, then stop in 30 s", @"ask"], @[@"Stop straight away", @"stop"], @[@"Keep recording", @"keep"]], st[@"endAction"], self)],
        @[@"", @"Longest recording", @"Notes stop on their own at this length.",
          SettingPopup(@"maxHours", @[@[@"1 hour", @1], @[@"2 hours", @2], @[@"3 hours", @3], @[@"4 hours", @4]], st[@"maxHours"], self)],
        @[@"", @"Open notes when ready", @"Opens the Notetaker page as soon as the summary is written.", @"openNotes"],
        @[@"", @"Notes shortcut", @"Starts notes, or stops them if they're already running.",
          SettingPopup(@"notesShortcut", @[@[@"Off", @""], @[@"Option + M", @"opt+m"], @[@"Control + Option + M", @"ctrl+opt+m"]], st[@"notesShortcut"], self)],
        @[@"", @"Hide Bolo when sharing your screen", @"The bar, cards and Bolo window stay out of screen shares and screenshots.", @"hideCapture"],
        @[@"", @"Apps Bolo never asks about", neverAskHint, neverAsk],
        @[@"", @"Notes folder", st[@"notesFolder"] ?: @"", folder],
        @[@"", @"Coach every meeting", @"Right after the notes, unless the call is personal.", @"autoCoach"],
        @[@"Voice gym", @"Daily goal", @"How much practice counts as a full day.",
          SettingPopup(@"goal", @[@[@"Casual, 20 XP", @20], @[@"Regular, 40 XP", @40], @[@"Serious, 60 XP", @60], @[@"Intense, 80 XP", @80]], st[@"goal"], self)],
        @[@"", @"Practice reminder", @"One nudge a day, only if you haven't practised.", @"reminder", time],
    ];
    // AI engine: Claude Code, Codex, or Ollama on this Mac. Only Claude Code has model choices here.
    NSString *engine = [st[@"aiEngine"] length] ? st[@"aiEngine"] : @"claude", *problem = st[@"aiProblem"] ?: @"";
    NSMutableArray *engines = [NSMutableArray array];
    for (NSArray *e in BoloAIEngines()) [engines addObject:@[e[1], e[0]]];
    NSDictionary *engineHint = @{@"claude": @"Uses your Claude Code sign-in. Audio never leaves your Mac.",
                                 @"codex": @"Uses your Codex sign-in. Audio never leaves your Mac.",
                                 @"ollama": @"Runs on this Mac. Audio and transcripts never leave it."};
    NSMutableArray *ai = [NSMutableArray arrayWithObject:@[@"AI", @"AI engine", problem.length ? problem : engineHint[engine],
                                                            SettingPopup(@"aiEngine", engines, engine, self)]];
    if ([engine isEqualToString:@"ollama"]) {
        NSMutableArray *local = [NSMutableArray arrayWithObject:@[@"First installed", @""]];
        for (NSString *m in st[@"ollamaModels"] ?: @[]) [local addObject:@[m, m]];
        [ai addObject:@[@"", @"Local model", @"The Ollama model that writes notes and coaching.", SettingPopup(@"ollamaModel", local, st[@"ollamaModel"] ?: @"", self)]];
    }
    if ([engine isEqualToString:@"codex"]) {
        NSMutableArray *cm = [NSMutableArray arrayWithObject:@[@"Codex default", @""]];
        NSMutableOrderedSet *names = [NSMutableOrderedSet orderedSetWithArray:st[@"codexModels"] ?: @[]];
        if ([st[@"codexModel"] length]) [names addObject:st[@"codexModel"]];
        for (NSString *n in names) [cm addObject:@[n, n]];
        [ai addObject:@[@"", @"Codex model", @"Codex's default, or a model named in Codex's own settings (~/.codex/config.toml).",
                        SettingPopup(@"codexModel", cm, st[@"codexModel"] ?: @"", self)]];
    }
    if ([engine isEqualToString:@"claude"]) {
        [ai addObject:@[@"", @"Summaries by", @"The Claude model that writes meeting notes.", SettingPopup(@"summaryModel", models, st[@"summaryModel"], self)]];
        [ai addObject:@[@"", @"Coaching by", @"The Claude model that coaches your meetings.", SettingPopup(@"coachModel", models, st[@"coachModel"], self)]];
    }
    NSMutableArray *all = [rows mutableCopy];
    NSUInteger gymAt = [all indexOfObjectPassingTest:^BOOL(NSArray *r, NSUInteger i, BOOL *stop) { return [r[0] isEqualToString:@"Voice gym"]; }];
    [all insertObjects:ai atIndexes:[NSIndexSet indexSetWithIndexesInRange:NSMakeRange(gymAt == NSNotFound ? all.count : gymAt, ai.count)]];
    rows = all;
    for (NSArray *r in rows) {
        if ([r[0] length]) {
            if (y > 70) y += 14;
            NSTextField *sec = Text(r[0], Sans(13, NSFontWeightSemibold), Muted());
            sec.frame = NSMakeRect(in, y, cw, 16); [card addSubview:sec];
            y += 22;
        }
        NSTextField *l = Text(r[1], Sans(14.5, NSFontWeightMedium), Ink());
        l.frame = NSMakeRect(in, y + 7, cw - 300, 20);
        [card addSubview:l];
        NSTextField *h = Text(r[2], Sans(12.5, NSFontWeightRegular), Muted());
        h.lineBreakMode = [r[1] isEqualToString:@"Notes folder"] ? NSLineBreakByTruncatingMiddle : NSLineBreakByTruncatingTail;
        if ([r[1] isEqualToString:@"AI engine"] && problem.length) h.textColor = WarnInk();
        h.frame = NSMakeRect(in, y + 28, cw - 300, 17);
        [card addSubview:h];
        CGFloat right = in + cw;
        if ([r[3] isKindOfClass:[NSString class]]) {
            NSSwitch *sw = [NSSwitch new];
            sw.state = [st[r[3]] boolValue] ? NSControlStateValueOn : NSControlStateValueOff;
            sw.identifier = r[3]; sw.target = self; sw.action = @selector(switchFlipped:);
            if ([r[3] isEqualToString:@"autoStart"] && ![st[@"detect"] boolValue]) sw.enabled = NO;
            [sw sizeToFit];
            sw.frame = NSMakeRect(right - sw.frame.size.width, y + 14, sw.frame.size.width, sw.frame.size.height);
            [sw setAccessibilityLabel:r[1]];
            [card addSubview:sw];
            right = NSMinX(sw.frame) - 14;
            if (r.count > 4) {
                NSView *extra = r[4];
                extra.frame = NSMakeRect(right - extra.frame.size.width, y + 13, extra.frame.size.width, extra.frame.size.height);
                [card addSubview:extra];
            }
        } else {
            NSView *c = r[3];
            c.frame = NSMakeRect(right - 220, y + 12, 220, 28);
            [c setAccessibilityLabel:r[1]];
            [card addSubview:c];
        }
        y += 54;
        FlippedView *rule = [FlippedView new]; rule.fill = Rule();
        rule.frame = NSMakeRect(in, y, cw, 1);
        [card addSubview:rule];
        y += 4;
    }
    y += 18;
    NSButton *more = [NSButton buttonWithTitle:@"Advanced settings in Claude Code" target:self action:@selector(moreSettings)];
    more.bezelStyle = NSBezelStyleRounded; more.font = Sans(13, NSFontWeightSemibold);
    [more sizeToFit];
    more.frame = NSMakeRect(in, y, more.frame.size.width + 16, 28);
    [card addSubview:more];
    NSTextField *hint = Text(@"Transforms, the Whisper model and other rarely changed options.", Sans(12.5, NSFontWeightRegular), Muted());
    hint.frame = NSMakeRect(in + more.frame.size.width + 28, y + 6, cw - more.frame.size.width - 28, 18);
    [card addSubview:hint];
    y += 52;
    card.frame = NSMakeRect(x, y0, w, y);
    return y0 + y;
}

@end

@implementation HubWindow {
    __weak id<BoloHubActions> _actions;
    NSWindow *_window;
    HomeView *_home;
    TransformsView *_transforms;
    NotetakerView *_notes;
    DictionaryView *_dictionary;
    DashView *_dash;
    CoachView *_coach;
    GymView *_gym;
    SettingsView *_settings;
    NSArray<PillTab *> *_tabs;
    FlippedView *_tabBox, *_subBar, *_subBox, *_main, *_permBar;
    NSTimer *_permTimer;
    NSString *_permKey;   // which permissions were missing last time we looked
    CGFloat _permW;       // window width the strip was laid out for
    NSInteger _page, _coachTab;
}

- (instancetype)initWithActions:(id<BoloHubActions>)actions {
    if ((self = [super init])) { _actions = actions; if (!getenv("BOLO_UI_PREVIEW")) ApplySavedAppearance(); }
    return self;
}

// Top tabs. Each opens a page (see -pages); "You" is the Coach page on its profile tab.
static NSArray *TopTabs(void) {
    return @[@[@"Today", @0], @[@"Speak", @6], @[@"Meetings", @1], @[@"Voice gym", @5], @[@"You", @40]];
}
// Sub-tabs under Speak and Meetings. 41 is the Coach page on its meetings tab.
static NSArray *SubTabs(NSInteger top) {
    if (top == 1) return @[@[@"Dictation", @6], @[@"Transforms", @2], @[@"Dictionary", @3]];
    if (top == 2) return @[@[@"Notes", @1], @[@"Coaching", @41]];
    if (top == 3) return @[@[@"Today", @50], @[@"Path", @51], @[@"Free practice", @52]];
    return @[];
}

- (PillTab *)pill:(NSString *)title tag:(NSInteger)tag size:(CGFloat)size action:(SEL)action {
    PillTab *b = [PillTab new];
    b.bordered = NO; b.title = @""; b.label = title; b.tag = tag; b.fontSize = size;
    b.target = self; b.action = action;
    b.toolTip = title;
    return b;
}

// Lays a row of pills inside a rounded track and returns the track.
- (FlippedView *)pillRow:(NSArray *)items size:(CGFloat)size height:(CGFloat)h action:(SEL)action {
    FlippedView *box = [FlippedView new];
    box.fill = Rule(); box.radius = h / 2;
    CGFloat x = 4;
    for (NSArray *it in items) {
        CGFloat w = ceil([it[0] sizeWithAttributes:@{NSFontAttributeName: Sans(size, NSFontWeightSemibold)}].width) + 34;
        PillTab *p = [self pill:it[0] tag:[it[1] integerValue] size:size action:action];
        p.frame = NSMakeRect(x, 4, w, h - 8);
        [box addSubview:p];
        x += w + 2;
    }
    box.frame = NSMakeRect(0, 0, x + 2, h);
    return box;
}

- (void)build {
    _window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 1060, 720)
                                          styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable |
                                                    NSWindowStyleMaskResizable | NSWindowStyleMaskFullSizeContentView
                                            backing:NSBackingStoreBuffered defer:NO];
    BoloCapturePrivacy(_window);
    _window.titlebarAppearsTransparent = YES;
    _window.titleVisibility = NSWindowTitleHidden;
    _window.title = @"Bolo";
    _window.releasedWhenClosed = NO;
    _window.minSize = NSMakeSize(820, 540);
    _window.backgroundColor = Paper();
    _window.delegate = self;
    [_window center];
    [_window setFrameAutosaveName:@"BoloHub"];

    FlippedView *root = [[FlippedView alloc] initWithFrame:_window.contentView.bounds];
    root.fill = Paper();
    root.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    _window.contentView = root;
    CGFloat W = root.bounds.size.width, barH = 64;

    FlippedView *bar = [[FlippedView alloc] initWithFrame:NSMakeRect(0, 0, W, barH)];
    bar.fill = Side();
    bar.autoresizingMask = NSViewWidthSizable;
    [root addSubview:bar];
    // The window's close and minimise buttons sit at the top left, so the name starts after them.
    NSImageView *icon = [NSImageView imageViewWithImage:NSApp.applicationIconImage ?: [NSImage new]];
    icon.frame = NSMakeRect(88, 19, 28, 28);
    [bar addSubview:icon];
    NSTextField *name = Text(@"Bolo", Display(24), Ink());
    name.frame = NSMakeRect(122, 16, 90, 32);
    [bar addSubview:name];

    _tabBox = [self pillRow:TopTabs() size:14 height:40 action:@selector(tabPressed:)];
    _tabBox.frame = NSMakeRect(round((W - _tabBox.frame.size.width) / 2), 12, _tabBox.frame.size.width, 40);
    _tabBox.autoresizingMask = NSViewMinXMargin | NSViewMaxXMargin;
    [bar addSubview:_tabBox];
    _tabs = (NSArray *)_tabBox.subviews;

    NSButton *gear = [NSButton buttonWithImage:Symbol(@"gearshape", 16, Muted()) target:self action:@selector(settingsPressed)];
    gear.bordered = NO;
    gear.frame = NSMakeRect(W - 56, 18, 32, 28);
    gear.autoresizingMask = NSViewMinXMargin;
    gear.toolTip = @"Settings";
    [gear setAccessibilityLabel:@"Settings"];
    [bar addSubview:gear];

    NSButton *look = [NSButton buttonWithImage:Symbol(@"circle.lefthalf.filled", 16, Muted()) target:self action:@selector(appearancePressed:)];
    look.bordered = NO;
    look.frame = NSMakeRect(W - 96, 18, 32, 28);
    look.autoresizingMask = NSViewMinXMargin;
    look.toolTip = @"Light or dark";
    [look setAccessibilityLabel:@"Light or dark appearance"];
    [bar addSubview:look];

    _permBar = [[FlippedView alloc] initWithFrame:NSMakeRect(0, barH, W, 0)];
    _permBar.autoresizingMask = NSViewWidthSizable;
    [root addSubview:_permBar];

    _subBar = [[FlippedView alloc] initWithFrame:NSMakeRect(0, barH, W, 44)];
    _subBar.autoresizingMask = NSViewWidthSizable;
    [root addSubview:_subBar];

    _main = [[FlippedView alloc] initWithFrame:NSMakeRect(0, barH, W, root.bounds.size.height - barH)];
    _main.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    [root addSubview:_main];
    _home = [[HomeView alloc] initWithActions:_actions];
    _transforms = [[TransformsView alloc] initWithActions:_actions];
    _notes = [[NotetakerView alloc] initWithActions:_actions];
    _dictionary = [[DictionaryView alloc] initWithActions:_actions];
    _coach = [[CoachView alloc] initWithActions:_actions];
    _gym = [[GymView alloc] initWithActions:_actions];
    _settings = [[SettingsView alloc] initWithActions:_actions];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(settingsPressed) name:@"BoloShowSettings" object:nil];
    _dash = [[DashView alloc] initWithActions:_actions];
    __weak typeof(self) weakSelf = self;
    _dash.onNavigate = ^(NSInteger page, NSString *arg) { [weakSelf navigateTo:page arg:arg]; };
    _notes.onOpenCoaching = ^(NSString *dir) {
        typeof(self) me = weakSelf;
        if (!me) return;
        me->_coachTab = 1; [me->_coach setTab:1];
        [me select:4];
        [me->_coach showDir:dir];
    };
    _coach.onOpenGymPath = ^{
        typeof(self) me = weakSelf;
        if (me) [me openTag:51];
    };
    _gym.onOpenPath = ^{
        typeof(self) me = weakSelf;
        if (me) [me openTag:51];
    };
    _coach.onPractise = ^(NSDictionary *rep) {
        typeof(self) me = weakSelf;
        if (!me) return;
        [me openTag:52];
        [me->_gym practiseRep:rep];
    };
    for (NSView *v in @[_home, _notes, _transforms, _dictionary, _coach, _gym, _dash, _settings]) {
        v.frame = _main.bounds;
        v.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
        [_main addSubview:v];
    }
    [self select:0];
    [_window addObserver:self forKeyPath:@"effectiveAppearance" options:0 context:NULL];
}

- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if ([keyPath isEqualToString:@"effectiveAppearance"]) dispatch_async(dispatch_get_main_queue(), ^{ [self windowDidChangeEffectiveAppearance]; });
}

- (void)windowDidChangeEffectiveAppearance { [self select:_page]; [_window.contentView setNeedsDisplay:YES]; }

- (void)settingsPressed { [self select:7]; }

#pragma mark Permissions

// "Accessibility,Input Monitoring": which permissions are missing, to notice when that changes.
static NSString *PermKey(NSArray<NSArray *> *missing) {
    NSMutableArray *names = [NSMutableArray array];
    for (NSArray *m in missing) [names addObject:m[0]];
    return [names componentsJoinedByString:@","];
}

// What Bolo still needs from macOS. After every rebuild macOS forgets the old app, so this comes up often.
- (NSArray<NSArray *> *)missingPermissions {
    if (getenv("BOLO_UI_PREVIEW") && !getenv("BOLO_PERM_PREVIEW")) return @[];
    NSMutableArray *m = [NSMutableArray array];
    BOOL fake = getenv("BOLO_PERM_PREVIEW") != NULL;
    if (fake || !AXIsProcessTrusted()) [m addObject:@[@"Accessibility", @"Privacy_Accessibility"]];
    if (fake || !CGPreflightListenEventAccess()) [m addObject:@[@"Input Monitoring", @"Privacy_ListenEvent"]];
    if ([AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeAudio] == AVAuthorizationStatusDenied) [m addObject:@[@"Microphone", @"Privacy_Microphone"]];
    // Only nag about this once setup is done: before then the setup window already asks for it.
    if (!fake && [[_actions hubSettings][@"onboarded"] boolValue] && !CGPreflightScreenCaptureAccess())
        [m addObject:@[@"Screen & System Audio", @"Privacy_ScreenCapture"]];
    return m;
}

// A warning strip under the tab bar while anything is missing, with one button per System Settings pane.
- (CGFloat)layoutPermissionBar {
    NSArray *missing = [self missingPermissions];
    NSString *key = PermKey(missing);
    CGFloat W = _window.contentView.bounds.size.width, h = missing.count ? 66 : 0;
    if (![key isEqualToString:_permKey ?: @""] || _permW != W) {
        _permKey = key; _permW = W;
        for (NSView *v in [_permBar.subviews copy]) [v removeFromSuperview];
        if (missing.count) {
            CGFloat colW = MIN(W - 88, kPageMax), x = round((W - colW) / 2);
            FlippedView *box = [FlippedView new];
            box.fill = WarnTint(); box.radius = 16;
            box.frame = NSMakeRect(x, 6, colW, 54);
            [_permBar addSubview:box];
            NSImageView *iv = [NSImageView imageViewWithImage:Symbol(@"exclamationmark.triangle.fill", 15, WarnInk()) ?: [NSImage new]];
            iv.frame = NSMakeRect(16, 17, 20, 20);
            [box addSubview:iv];
            BOOL keys = [key containsString:@"Accessibility"] || [key containsString:@"Input Monitoring"];
            NSString *what = keys ? [NSString stringWithFormat:@"The %@ hotkey is off until macOS lets Bolo in", [_actions hubHotkeyName]]
                           : [key containsString:@"Microphone"] ? @"Bolo can't hear your microphone"
                           : @"Meeting notes can't hear the other side of calls";
            CGFloat btnW = 16;
            for (NSArray *mp in missing) btnW += ceil([[@"Allow " stringByAppendingString:mp[0]] sizeWithAttributes:@{NSFontAttributeName: Sans(13, NSFontWeightBold)}].width) + 36 + 8;
            NSTextField *t = Text(what, Sans(14, NSFontWeightBold), Ink());
            t.lineBreakMode = NSLineBreakByTruncatingTail;
            t.frame = NSMakeRect(44, 9, colW - 44 - btnW - 8, 19);
            [box addSubview:t];
            NSTextField *sub = Text(@"Already on? Switch it off and on again. macOS forgets Bolo after each update.", Sans(12, NSFontWeightRegular), Muted());
            sub.lineBreakMode = NSLineBreakByTruncatingTail;
            sub.frame = NSMakeRect(44, 29, colW - 44 - btnW - 8, 17);
            [box addSubview:sub];
            CGFloat bx = colW - 16;
            for (NSArray *mp in missing.reverseObjectEnumerator) {
                NSButton *b = Primary([@"Allow " stringByAppendingString:mp[0]], self, @selector(openPrivacyPane:));
                b.identifier = mp[1];
                b.font = Sans(13, NSFontWeightBold);
                CGFloat bw = PrimaryWidth(b);
                bx -= bw;
                b.frame = NSMakeRect(bx, 11, bw, 32);
                [box addSubview:b];
                bx -= 8;
            }
        }
    }
    _permBar.frame = NSMakeRect(0, 64, W, h);
    _permBar.hidden = h == 0;
    // Keep checking while the window is up, so the strip goes away as soon as you flip the switch.
    if (missing.count && !_permTimer) {
        __weak typeof(self) weakSelf = self;
        _permTimer = [NSTimer scheduledTimerWithTimeInterval:2 repeats:YES block:^(NSTimer *tm) {
            typeof(self) me = weakSelf;
            if (!me) { [tm invalidate]; return; }
            NSString *now = PermKey([me missingPermissions]);
            if (![now isEqualToString:me->_permKey ?: @""]) [me layoutTabs];
            if (!now.length) { [tm invalidate]; me->_permTimer = nil; }
        }];
    }
    return h;
}

- (void)openPrivacyPane:(NSButton *)b {
    [NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:[@"x-apple.systempreferences:com.apple.preference.security?" stringByAppendingString:b.identifier]]];
}

// Light, dark, or follow the Mac. Remembered between launches; applies to every Bolo window.
static NSString *const kAppearanceKey = @"BoloAppearance";
static void ApplySavedAppearance(void) {
    NSString *v = [[NSUserDefaults standardUserDefaults] stringForKey:kAppearanceKey];
    NSApp.appearance = [v isEqualToString:@"light"] ? [NSAppearance appearanceNamed:NSAppearanceNameAqua]
                     : [v isEqualToString:@"dark"] ? [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua] : nil;
}

- (void)appearancePressed:(NSButton *)b {
    NSString *cur = [[NSUserDefaults standardUserDefaults] stringForKey:kAppearanceKey] ?: @"system";
    NSMenu *m = [NSMenu new];
    for (NSArray *o in @[@[@"Match my Mac", @"system"], @[@"Light", @"light"], @[@"Dark", @"dark"]]) {
        NSMenuItem *it = [m addItemWithTitle:o[0] action:@selector(appearancePicked:) keyEquivalent:@""];
        it.target = self; it.representedObject = o[1];
        it.state = [cur isEqualToString:o[1]] ? NSControlStateValueOn : NSControlStateValueOff;
    }
    [m popUpMenuPositioningItem:nil atLocation:NSMakePoint(0, b.bounds.size.height + 4) inView:b];
}

- (void)appearancePicked:(NSMenuItem *)it {
    [[NSUserDefaults standardUserDefaults] setObject:it.representedObject forKey:kAppearanceKey];
    ApplySavedAppearance();
}

- (void)windowDidResize:(NSNotification *)n { [self layoutTabs]; }

// 40 and 41 are the Coach page on its You and Coaching tabs.
- (void)openTag:(NSInteger)tag {
    if (tag >= 50) { _gym.tab = tag - 50; [self select:5]; return; }
    if (tag >= 40) { _coachTab = tag - 40; [_coach setTab:_coachTab]; [self select:4]; return; }
    [self select:tag];
}

- (void)tabPressed:(PillTab *)b { [self openTag:b.tag]; }

- (void)subPressed:(PillTab *)b { [self openTag:b.tag]; }

- (NSNumber *)topIndex {
    NSInteger p = _page;
    if (p == 0) return @0;
    if (p == 6 || p == 2 || p == 3) return @1;
    if (p == 1 || (p == 4 && _coachTab == 1)) return @2;
    if (p == 5) return @3;
    if (p == 4) return @4;
    return @-1;
}

// Shows the sub-tabs for Speak and Meetings, and moves the page down to make room for them.
- (void)layoutTabs {
    NSInteger top = [[self topIndex] integerValue];
    for (PillTab *t in _tabs) {
        NSInteger idx = (NSInteger)[_tabs indexOfObject:t];
        t.selectedItem = idx == top; t.needsDisplay = YES;
    }
    for (NSView *v in [_subBar.subviews copy]) [v removeFromSuperview];
    NSArray *subs = SubTabs(top);
    NSView *root = _window.contentView;
    CGFloat permH = [self layoutPermissionBar], barH = 64 + permH, subH = subs.count ? 44 : 0;
    _subBar.hidden = subs.count == 0;
    [_subBar setFrameOrigin:NSMakePoint(0, barH)];
    if (subs.count) {
        NSInteger current = _page == 4 ? 40 + _coachTab : _page == 5 ? 50 + _gym.tab : _page;
        FlippedView *box = [self pillRow:subs size:13 height:34 action:@selector(subPressed:)];
        CGFloat W = root.bounds.size.width, colPad = round((W - MIN(W - 88, kPageMax)) / 2);
        box.frame = NSMakeRect(colPad, 2, box.frame.size.width, 34);
        for (PillTab *p in box.subviews) p.selectedItem = p.tag == current;
        [_subBar addSubview:box];
    }
    _main.frame = NSMakeRect(0, barH + subH, root.bounds.size.width, root.bounds.size.height - barH - subH);
}

// 0 Home, 1 Notetaker, 2 Transforms, 3 Dictionary, 4 Coach, 5 Voice gym, 6 Dictation history, 7 Settings (gear only)
- (NSArray *)pages { return @[_dash, _notes, _transforms, _dictionary, _coach, _gym, _home, _settings]; }

- (void)navigateTo:(NSInteger)page arg:(NSString *)arg {
    if (page >= 40) { [self openTag:page]; return; }
    [self select:page];
    if (page == 5 && [arg isEqualToString:@"session"]) { [_gym startSession]; [self layoutTabs]; }
    if (page == 4 && arg.length) { _coachTab = 1; [_coach setTab:1]; [self layoutTabs]; [_coach showDir:arg]; }
}

- (void)select:(NSInteger)tag {
    _page = tag;
    [self layoutTabs];
    NSArray *pages = [self pages];
    for (NSUInteger i = 0; i < pages.count; i++) [pages[i] setHidden:(NSInteger)i != tag];
    [(id)pages[(NSUInteger)tag] reload];
}

- (void)show {
    if (!_window) [self build];
    else [self select:_page];
    [NSApp activateIgnoringOtherApps:YES];
    [_window makeKeyAndOrderFront:nil];
}

- (void)reloadIfVisible {
    if (_window.isVisible) [(id)[self pages][(NSUInteger)_page] reload];
}

- (void)showMeetingInDir:(NSString *)dir {
    [self show];
    [self select:1];
    [_notes showDir:dir];
}

- (NSView *)notetakerPreviewTab:(NSInteger)tab question:(NSString *)q answer:(NSDictionary *)a {
    if (!_window) [self build];
    [self select:1];
    [_notes previewTab:tab question:q answer:a];
    return _window.contentView;
}

- (NSView *)coachPreviewMeeting:(NSInteger)index {
    if (!_window) [self build];
    if (getenv("BOLO_TALL_PREVIEW")) [_window setContentSize:NSMakeSize(getenv("BOLO_NARROW_PREVIEW") ? 820 : 1060, 3000)];
    _coachTab = 1; [_coach setTab:1];
    [self select:4];
    [_coach selectIndex:getenv("BOLO_COACH_INDEX") ? atoi(getenv("BOLO_COACH_INDEX")) : index];
    if (getenv("BOLO_SKILL_FILTER")) [_coach pickSkill:@(getenv("BOLO_SKILL_FILTER"))];
    return _window.contentView;
}

- (void)showGym { [self show]; [self select:5]; }

- (NSView *)gymPreviewLesson:(NSString *)lessonId result:(NSDictionary *)result {
    if (!_window) [self build];
    if (getenv("BOLO_TALL_PREVIEW")) [_window setContentSize:NSMakeSize(getenv("BOLO_NARROW_PREVIEW") ? 820 : 1060, 3400)];
    [self select:5];
    [_gym previewLesson:lessonId result:result];
    return _window.contentView;
}

- (NSView *)gymPreviewWithResult:(NSDictionary *)result rep:(NSDictionary *)rep warmupStep:(NSInteger)step {
    if (!_window) [self build];
    if (getenv("BOLO_TALL_PREVIEW")) [_window setContentSize:NSMakeSize(getenv("BOLO_NARROW_PREVIEW") ? 820 : 1060, 2400)];
    [self select:5];
    [_gym previewResult:result rep:rep warmupStep:step];
    return _window.contentView;
}

- (NSView *)settingsPreview {
    if (!_window) [self build];
    [_window setContentSize:NSMakeSize(1060, getenv("BOLO_TALL_PREVIEW") ? 1500 : 720)];
    [self settingsPressed];
    return _window.contentView;
}

- (NSView *)gymPreviewTab:(NSInteger)tab {
    if (!_window) [self build];
    if (getenv("BOLO_TALL_PREVIEW")) [_window setContentSize:NSMakeSize(1060, getenv("BOLO_PREVIEW_H") ? atof(getenv("BOLO_PREVIEW_H")) : 1500)];
    [self openTag:50 + tab];
    return _window.contentView;
}

- (NSView *)contentViewForPreviewOnPage:(NSInteger)page {
    if (!_window) [self build];
    if (getenv("BOLO_FULL_PREVIEW")) [_window setContentSize:NSMakeSize(1728, 1080)];
    [self select:page];
    return _window.contentView;
}

@end

#pragma mark - Floating bar

@interface BarView : FlippedView
@property (nonatomic, copy) void (^onHover)(BOOL inside);
@property (nonatomic, copy) void (^onDrop)(void);
@property (nonatomic) BOOL expanded;
@property (nonatomic) BOOL live;        // a meeting is being recorded
@property (nonatomic) double phase;     // seconds, drives the live animations
@property (nonatomic) BOOL arc;         // side edges: buttons fan out in a curve from the coral hub
@property (nonatomic) NSPoint arcCenter;
@property (nonatomic) CGFloat arcRadius, arcFrom, arcTo;   // degrees, 0 pointing into the screen
@property (nonatomic) CGFloat arcDir;   // +1 fans to the right (left edge), -1 to the left
@end

@implementation BarView {
    NSTrackingArea *_area;
    NSPoint _downAt, _originAtDown;
    BOOL _dragging;
}
// Drag the bar anywhere; on release it snaps to the nearest of the bottom, left or right edge.
- (BOOL)acceptsFirstMouse:(NSEvent *)e { return YES; }
- (void)mouseDown:(NSEvent *)e {
    _downAt = NSEvent.mouseLocation;
    _originAtDown = self.window.frame.origin;
    _dragging = NO;
}
- (void)mouseDragged:(NSEvent *)e {
    NSPoint p = NSEvent.mouseLocation;
    CGFloat dx = p.x - _downAt.x, dy = p.y - _downAt.y;
    if (!_dragging && hypot(dx, dy) < 4) return;   // a click, not a drag
    _dragging = YES;
    [self.window setFrameOrigin:NSMakePoint(_originAtDown.x + dx, _originAtDown.y + dy)];
}
- (void)mouseUp:(NSEvent *)e {
    if (!_dragging) return;
    _dragging = NO;
    if (self.onDrop) self.onDrop();
}
- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (_area) [self removeTrackingArea:_area];
    _area = [[NSTrackingArea alloc] initWithRect:self.bounds
                                         options:NSTrackingMouseEnteredAndExited | NSTrackingActiveAlways | NSTrackingInVisibleRect
                                           owner:self userInfo:nil];
    [self addTrackingArea:_area];
}
- (void)mouseEntered:(NSEvent *)e { if (self.onHover) self.onHover(YES); }
- (void)mouseExited:(NSEvent *)e { if (self.onHover) self.onHover(NO); }
- (void)drawRect:(NSRect)r {
    if (self.expanded && self.arc) {
        // A soft halo behind the hub and a faint track joining the buttons; the rest stays see-through.
        NSPoint c = self.arcCenter;
        NSGradient *halo = [[NSGradient alloc] initWithStartingColor:[NSColor colorWithSRGBRed:0.059 green:0.106 blue:0.176 alpha:0.28]
                                                         endingColor:[NSColor colorWithSRGBRed:0.059 green:0.106 blue:0.176 alpha:0]];
        [halo drawFromCenter:c radius:0 toCenter:c radius:52 options:0];
        NSBezierPath *track = [NSBezierPath bezierPath];
        for (int i = 0; i <= 40; i++) {
            CGFloat a = (self.arcFrom + (self.arcTo - self.arcFrom) * i / 40.0) * M_PI / 180;
            NSPoint p = NSMakePoint(c.x + self.arcDir * self.arcRadius * cos(a), c.y + self.arcRadius * sin(a));
            if (i == 0) [track moveToPoint:p]; else [track lineToPoint:p];
        }
        track.lineWidth = 2; track.lineCapStyle = NSLineCapStyleRound;
        [[SaffronC(1) colorWithAlphaComponent:0.35] setStroke];
        [track stroke];
        return;
    }
    NSRect b = NSInsetRect(self.bounds, 1, 1);
    CGFloat rad = MIN(b.size.width, b.size.height) / 2;   // works for the upright pill on the side edges too
    NSBezierPath *p = [NSBezierPath bezierPathWithRoundedRect:b xRadius:rad yRadius:rad];
    [Dyn([NSColor colorWithSRGBRed:0.059 green:0.106 blue:0.176 alpha:self.expanded ? 0.98 : 0.9],
         [NSColor colorWithSRGBRed:0.078 green:0.086 blue:0.098 alpha:self.expanded ? 0.98 : 0.9]) setFill];
    [p fill];
    [[NSColor colorWithWhite:1 alpha:0.10] setStroke];
    p.lineWidth = 1;
    [p stroke];
    if (self.expanded) return;
    BOOL upright = b.size.height > b.size.width;
    if (self.live) {
        // A meeting is being recorded: a coral dot that breathes, with a ring going out from it.
        double t = fmod(self.phase, 1.4) / 1.4;
        CGFloat d = 5 + 1.2 * sin(self.phase * 4.5), ring = 4 + 10 * t;
        [[SaffronC(1) colorWithAlphaComponent:0.55 * (1 - t)] setStroke];
        NSBezierPath *rp = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(NSMidX(b) - ring / 2, NSMidY(b) - ring / 2, ring, ring)];
        rp.lineWidth = 1.2; [rp stroke];
        [SaffronC(1) setFill];
        [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(NSMidX(b) - d / 2, NSMidY(b) - d / 2, d, d)] fill];
        return;
    }
    // Resting: Bolo's mark, three short sound bars lying along the edge.
    CGFloat lens[3] = {3, 6, 4};
    [SaffronC(0.95) setFill];
    for (int i = 0; i < 3; i++) {
        CGFloat along = (i - 1) * 4.5, l = lens[i];
        NSRect bar = upright ? NSMakeRect(NSMidX(b) - l / 2, NSMidY(b) + along - 1, l, 2)
                             : NSMakeRect(NSMidX(b) + along - 1, NSMidY(b) - l / 2, 2, l);
        [[NSBezierPath bezierPathWithRoundedRect:bar xRadius:1 yRadius:1] fill];
    }
}
@end

// Bolo's own icon set for the bar, drawn rather than borrowed: a sound wave for dictation,
// two speech bubbles for a meeting, a sparkle for a transform and a transcript list for history.
static void DrawBarGlyph(NSString *g, NSRect tile, BOOL flipped, NSColor *c, double phase, BOOL live, CGFloat scale) {
    CGFloat u = 18 * scale, ox = NSMidX(tile) - u / 2, oy = NSMidY(tile) - u / 2;
    // Glyphs are laid out on an 18 x 18 grid, top down.
    NSPoint (^P)(CGFloat, CGFloat) = ^NSPoint(CGFloat x, CGFloat y) {
        return NSMakePoint(ox + x * scale, flipped ? oy + y * scale : oy + (18 - y) * scale);
    };
    NSRect (^R)(CGFloat, CGFloat, CGFloat, CGFloat) = ^NSRect(CGFloat x, CGFloat y, CGFloat w, CGFloat h) {
        NSPoint o = P(x, flipped ? y : y + h);
        return NSMakeRect(o.x, o.y, w * scale, h * scale);
    };
    [c set];
    if ([g isEqualToString:@"wave"]) {
        CGFloat base[4] = {6, 13, 9, 5};
        for (int i = 0; i < 4; i++) {
            CGFloat h = live ? 4 + (base[i] + 1) * (0.5 + 0.5 * fabs(sin(phase * 6.0 + i * 1.3))) : base[i];
            NSRect bar = R(2.6 + i * 4, 9 - h / 2, 2.6, h);
            [[NSBezierPath bezierPathWithRoundedRect:bar xRadius:1.3 * scale yRadius:1.3 * scale] fill];
        }
    } else if ([g isEqualToString:@"meet"]) {
        NSBezierPath *a = [NSBezierPath bezierPathWithRoundedRect:R(1, 2, 11, 8.5) xRadius:4 * scale yRadius:4 * scale];
        [a moveToPoint:P(3.5, 10.2)]; [a lineToPoint:P(2.8, 13.4)]; [a lineToPoint:P(6.4, 10.2)];
        a.lineWidth = 1.6 * scale; a.lineJoinStyle = NSLineJoinStyleRound;
        [a stroke];
        NSBezierPath *bb = [NSBezierPath bezierPathWithRoundedRect:R(6.5, 7, 10.5, 8.5) xRadius:4 * scale yRadius:4 * scale];
        NSBezierPath *tail = [NSBezierPath bezierPath];
        [tail moveToPoint:P(14.5, 15.2)]; [tail lineToPoint:P(15.4, 17.6)]; [tail lineToPoint:P(11.6, 15.2)]; [tail closePath];
        [(live ? SaffronC(1) : [NSColor colorWithSRGBRed:0.059 green:0.106 blue:0.176 alpha:1]) setFill];
        [bb fill]; [tail fill];
        [c set];
        bb.lineWidth = 1.6 * scale; [bb stroke];
        tail.lineWidth = 1.6 * scale; tail.lineJoinStyle = NSLineJoinStyleRound; [tail stroke];
    } else if ([g isEqualToString:@"sparkle"]) {
        void (^star)(CGFloat, CGFloat, CGFloat) = ^(CGFloat cx, CGFloat cy, CGFloat r) {
            NSBezierPath *s4 = [NSBezierPath bezierPath];
            [s4 moveToPoint:P(cx, cy - r)];
            [s4 curveToPoint:P(cx + r, cy) controlPoint1:P(cx + r * 0.18, cy - r * 0.18) controlPoint2:P(cx + r * 0.18, cy - r * 0.18)];
            [s4 curveToPoint:P(cx, cy + r) controlPoint1:P(cx + r * 0.18, cy + r * 0.18) controlPoint2:P(cx + r * 0.18, cy + r * 0.18)];
            [s4 curveToPoint:P(cx - r, cy) controlPoint1:P(cx - r * 0.18, cy + r * 0.18) controlPoint2:P(cx - r * 0.18, cy + r * 0.18)];
            [s4 curveToPoint:P(cx, cy - r) controlPoint1:P(cx - r * 0.18, cy - r * 0.18) controlPoint2:P(cx - r * 0.18, cy - r * 0.18)];
            [s4 fill];
        };
        star(7.5, 10.5, 7);
        star(14.6, 3.8, 3.2);
    } else if ([g isEqualToString:@"list"]) {
        CGFloat ends[3] = {16, 13.5, 10.5};
        for (int i = 0; i < 3; i++) {
            CGFloat y = 4.5 + i * 4.5;
            [[NSBezierPath bezierPathWithOvalInRect:R(1.6, y - 1.3, 2.6, 2.6)] fill];
            NSBezierPath *l = [NSBezierPath bezierPath];
            [l moveToPoint:P(7, y)]; [l lineToPoint:P(ends[i], y)];
            l.lineWidth = 1.8 * scale; l.lineCapStyle = NSLineCapStyleRound;
            [l stroke];
        }
    } else if ([g isEqualToString:@"stop"]) {
        [[NSBezierPath bezierPathWithRoundedRect:R(5, 5, 8, 8) xRadius:2 * scale yRadius:2 * scale] fill];
    }
}

// A button on the bar. The mic is a coral tile; the rest are bare glyphs that a gliding highlight
// picks out on hover. Text chips (transforms on the flat bar) keep their name and key.
@interface BarChip : NSButton
@property (nonatomic) BOOL disc;     // the mic: an accent tile
@property (nonatomic) BOOL round;    // upright bar: show the glyph instead of the name
@property (nonatomic) BOOL plain;    // always a bare glyph (meeting, history)
@property (nonatomic) BOOL tile;     // on the arc: a dark rounded tile so it reads over any window
@property (nonatomic, copy) NSString *glyph;
@property (nonatomic) BOOL live;     // animate: dictating (mic) or recording a meeting (meeting button)
@property (nonatomic) double phase;
@property (nonatomic, copy) NSString *key;
@property (nonatomic, copy) NSString *label, *shortcut;   // what the hover label says on the upright bar
@property (nonatomic, copy) void (^onHover)(BarChip *chip, BOOL inside);
@property (nonatomic, readonly) BOOL hovering;
@end
@implementation BarChip {
    NSTrackingArea *_area;
}
- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (_area) [self removeTrackingArea:_area];
    _area = [[NSTrackingArea alloc] initWithRect:self.bounds options:NSTrackingMouseEnteredAndExited | NSTrackingActiveAlways | NSTrackingInVisibleRect
                                           owner:self userInfo:nil];
    [self addTrackingArea:_area];
}
- (void)mouseEntered:(NSEvent *)e { _hovering = YES; self.needsDisplay = YES; if (self.onHover) self.onHover(self, YES); }
- (void)mouseExited:(NSEvent *)e { _hovering = NO; self.needsDisplay = YES; if (self.onHover) self.onHover(self, NO); }
- (void)setHidden:(BOOL)hidden { [super setHidden:hidden]; if (hidden && _hovering) { _hovering = NO; if (self.onHover) self.onHover(self, NO); } }
- (void)drawRect:(NSRect)r {
    NSRect b = self.bounds;
    CGFloat a = self.isHighlighted ? 0.75 : 1;
    CGFloat scale = _hovering ? 1.1 : 1;   // the glyph leans in under the pointer
    if (self.disc) {
        NSRect t = NSInsetRect(b, _hovering ? 1 : 2, _hovering ? 1 : 2);
        [SaffronC(a) setFill];
        [[NSBezierPath bezierPathWithRoundedRect:t xRadius:11 yRadius:11] fill];
        DrawBarGlyph(self.live ? @"wave" : self.glyph, b, self.isFlipped, OnAccent(), self.phase, self.live, scale * 0.95);
        return;
    }
    if (self.tile && !self.disc) {
        NSRect t = NSInsetRect(b, _hovering ? 0.5 : 2, _hovering ? 0.5 : 2);
        NSBezierPath *tp = [NSBezierPath bezierPathWithRoundedRect:t xRadius:12 yRadius:12];
        [[NSColor colorWithSRGBRed:0.059 green:0.106 blue:0.176 alpha:0.97] setFill];
        [tp fill];
        [(_hovering ? SaffronC(0.9) : [NSColor colorWithWhite:1 alpha:0.14]) setStroke];
        tp.lineWidth = _hovering ? 1.5 : 1;
        [tp stroke];
    }
    if (self.round || self.plain) {
        NSColor *ink = [NSColor colorWithWhite:1 alpha:(_hovering || self.live ? 1 : 0.82) * a];
        DrawBarGlyph(self.glyph, b, self.isFlipped, self.live ? SaffronC(1) : ink, self.phase, self.live, scale);
        if (self.key.length && !self.tile) {
            // Transforms share one glyph, so the key that runs each one is printed in its corner.
            NSAttributedString *k = [[NSAttributedString alloc] initWithString:self.key
                attributes:@{NSFontAttributeName: Sans(9.5, NSFontWeightBold), NSForegroundColorAttributeName: [NSColor colorWithWhite:1 alpha:0.7 * a]}];
            NSSize ks = k.size;
            [k drawAtPoint:NSMakePoint(NSMaxX(b) - ks.width - 3, self.isFlipped ? NSMaxY(b) - ks.height - 1 : NSMinY(b) + 1)];
        }
        if (self.live) {
            // Recording: a breathing dot at the corner with a ring going out from it.
            double t = fmod(self.phase, 1.4) / 1.4;
            NSPoint c = NSMakePoint(NSMaxX(b) - 7, self.isFlipped ? NSMinY(b) + 7 : NSMaxY(b) - 7);
            CGFloat ring = 5 + 9 * t, d = 5.5;
            [[SaffronC(1) colorWithAlphaComponent:0.6 * (1 - t)] setStroke];
            NSBezierPath *rp = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(c.x - ring / 2, c.y - ring / 2, ring, ring)];
            rp.lineWidth = 1.2; [rp stroke];
            [SaffronC(1) setFill];
            [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(c.x - d / 2, c.y - d / 2, d, d)] fill];
        }
        return;
    }
    [Dyn(RGB(0.106, 0.165, 0.259), RGB(0.141, 0.153, 0.173)) setFill];
    [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(b, 0.5, 0.5) xRadius:10 yRadius:10] fill];
    NSMutableAttributedString *t = [NSMutableAttributedString new];
    if (self.key.length)
        [t appendAttributedString:[[NSAttributedString alloc] initWithString:[self.key stringByAppendingString:@"  "]
            attributes:@{NSFontAttributeName: Sans(12.5, NSFontWeightSemibold), NSForegroundColorAttributeName: [NSColor colorWithSRGBRed:0.667 green:0.706 blue:0.765 alpha:a]}]];
    [t appendAttributedString:[[NSAttributedString alloc] initWithString:self.title
        attributes:@{NSFontAttributeName: Sans(12.5, NSFontWeightSemibold), NSForegroundColorAttributeName: [NSColor colorWithWhite:1 alpha:a]}]];
    NSSize ts = t.size;
    [t drawAtPoint:NSMakePoint(round((b.size.width - ts.width) / 2), round((b.size.height - ts.height) / 2))];
}
- (CGFloat)fitWidth {
    NSString *s = self.key.length ? [NSString stringWithFormat:@"%@  %@", self.key, self.title] : self.title;
    return ceil([s sizeWithAttributes:@{NSFontAttributeName: Sans(12.5, NSFontWeightSemibold)}].width) + 26;
}
@end

// The label that slides out beside a button on the upright bar: the name, then the shortcut as
// keycaps, on a pill with a small notch pointing back at the button.
@interface BarTipView : NSView
@property (nonatomic, copy) NSString *label, *shortcut;
@property (nonatomic) BOOL notchLeft;   // the bar is to the left of the label
@property (nonatomic) BOOL notchDown;   // the bar is below the label (bottom edge)
- (NSSize)fitSize;
@end
@implementation BarTipView
static const CGFloat kNotch = 6;
- (NSDictionary *)labelAttrs { return @{NSFontAttributeName: Sans(14, NSFontWeightSemibold), NSForegroundColorAttributeName: NSColor.whiteColor}; }
- (NSDictionary *)keyAttrs { return @{NSFontAttributeName: Sans(12, NSFontWeightBold), NSForegroundColorAttributeName: [NSColor colorWithWhite:1 alpha:0.86]}; }
- (NSArray<NSString *> *)keys { return self.shortcut.length ? [self.shortcut componentsSeparatedByString:@" + "] : @[]; }
- (CGFloat)keysWidth {
    CGFloat w = 0;
    for (NSString *k in [self keys]) w += ceil([k sizeWithAttributes:[self keyAttrs]].width) + 14 + 4;
    return w ? w - 4 + 12 : 0;
}
- (NSSize)fitSize {
    CGFloat w = ceil([self.label ?: @"" sizeWithAttributes:[self labelAttrs]].width) + 36 + [self keysWidth];
    return self.notchDown ? NSMakeSize(w, 40 + kNotch) : NSMakeSize(w + kNotch, 40);
}
- (void)drawRect:(NSRect)r {
    NSRect b = NSInsetRect(self.bounds, 1, 1);
    NSRect pill = self.notchDown ? NSMakeRect(b.origin.x, b.origin.y + kNotch, b.size.width, b.size.height - kNotch)
                : self.notchLeft ? NSMakeRect(b.origin.x + kNotch, b.origin.y, b.size.width - kNotch, b.size.height)
                                 : NSMakeRect(b.origin.x, b.origin.y, b.size.width - kNotch, b.size.height);
    NSBezierPath *p = [NSBezierPath bezierPathWithRoundedRect:pill xRadius:12 yRadius:12];
    CGFloat my = NSMidY(pill);
    NSBezierPath *n = [NSBezierPath bezierPath];
    if (self.notchDown) {
        CGFloat mx = NSMidX(pill);
        [n moveToPoint:NSMakePoint(mx - 6, NSMinY(pill) + 1)]; [n lineToPoint:NSMakePoint(mx, NSMinY(b))]; [n lineToPoint:NSMakePoint(mx + 6, NSMinY(pill) + 1)];
    } else if (self.notchLeft) { [n moveToPoint:NSMakePoint(NSMinX(pill) + 1, my - 6)]; [n lineToPoint:NSMakePoint(NSMinX(b), my)]; [n lineToPoint:NSMakePoint(NSMinX(pill) + 1, my + 6)]; }
    else { [n moveToPoint:NSMakePoint(NSMaxX(pill) - 1, my - 6)]; [n lineToPoint:NSMakePoint(NSMaxX(b), my)]; [n lineToPoint:NSMakePoint(NSMaxX(pill) - 1, my + 6)]; }
    [n closePath];
    [p appendBezierPath:n];
    [[NSColor colorWithSRGBRed:0.059 green:0.106 blue:0.176 alpha:0.98] setFill];
    [p fill];
    // A thin coral edge on the side facing the bar ties the label to the button it belongs to.
    NSRect edge = self.notchDown ? NSMakeRect(NSMidX(pill) - 10, NSMinY(pill) + 4, 20, 2)
                : self.notchLeft ? NSMakeRect(NSMinX(pill) + 4, NSMinY(pill) + 10, 2, pill.size.height - 20)
                                 : NSMakeRect(NSMaxX(pill) - 6, NSMinY(pill) + 10, 2, pill.size.height - 20);
    [SaffronC(1) setFill];
    [[NSBezierPath bezierPathWithRoundedRect:edge xRadius:1 yRadius:1] fill];
    CGFloat x = NSMinX(pill) + 18;
    NSAttributedString *t = [[NSAttributedString alloc] initWithString:self.label ?: @"" attributes:[self labelAttrs]];
    [t drawAtPoint:NSMakePoint(x, round(my - t.size.height / 2))];
    x += ceil(t.size.width) + 12;
    for (NSString *k in [self keys]) {
        NSAttributedString *kt = [[NSAttributedString alloc] initWithString:k attributes:[self keyAttrs]];
        NSRect cap = NSMakeRect(x, round(my - 11), ceil(kt.size.width) + 14, 22);
        NSBezierPath *cp = [NSBezierPath bezierPathWithRoundedRect:cap xRadius:6 yRadius:6];
        [[NSColor colorWithWhite:1 alpha:0.09] setFill]; [cp fill];
        [[NSColor colorWithWhite:1 alpha:0.20] setStroke]; cp.lineWidth = 1; [cp stroke];
        [kt drawAtPoint:NSMakePoint(NSMinX(cap) + 7, round(my - kt.size.height / 2))];
        x = NSMaxX(cap) + 4;
    }
}
@end

@implementation FloatingBar {
    __weak id<BoloHubActions> _actions;
    NSPanel *_panel;
    BarView *_view;
    NSMutableArray<NSView *> *_items;
    BarChip *_mic, *_meet;
    NSUInteger _hoverGen;
    BOOL _wanted;
    NSPanel *_tipPanel;
    BarTipView *_tip;
    CALayer *_lens;          // the highlight that glides to whichever button is under the pointer
    NSTimer *_liveTimer;
    CFTimeInterval _liveStart;
    NSUInteger _chipGen;     // separate from _hoverGen, so leaving a button never cancels the bar closing
    NSMutableArray<BarTipView *> *_arcLabels;
}

static const CGFloat kArcRadius = 100, kArcStep = 40, kArcHub = 48, kArcTile = 42;

static const CGFloat kCollapsedW = 58, kCollapsedH = 12, kExpandedH = 48, kDisc = 36;

- (instancetype)initWithActions:(id<BoloHubActions>)actions {
    if ((self = [super init])) { _actions = actions; _items = [NSMutableArray array]; }
    return self;
}

- (void)build {
    _panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, kCollapsedW, kCollapsedH)
                                        styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
                                          backing:NSBackingStoreBuffered defer:NO];
    BoloCapturePrivacy(_panel);
    _panel.level = NSStatusWindowLevel;
    _panel.opaque = NO;
    _panel.backgroundColor = NSColor.clearColor;
    _panel.hasShadow = YES;
    _panel.hidesOnDeactivate = NO;
    _panel.becomesKeyOnlyIfNeeded = YES;
    _panel.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorFullScreenAuxiliary |
                                NSWindowCollectionBehaviorStationary;
    _view = [[BarView alloc] initWithFrame:NSMakeRect(0, 0, kCollapsedW, kCollapsedH)];
    __weak typeof(self) weakSelf = self;
    _view.onHover = ^(BOOL inside) { [weakSelf hover:inside]; };
    _view.onDrop = ^{ [weakSelf snapToNearestEdge]; };
    _view.toolTip = @"Drag to move the bar to the bottom, left or right edge";
    _panel.contentView = _view;
    _view.wantsLayer = YES;
    _lens = [CALayer layer];
    _lens.backgroundColor = [NSColor colorWithWhite:1 alpha:0.13].CGColor;
    _lens.cornerRadius = 11;
    _lens.opacity = 0;
    [_view.layer addSublayer:_lens];
    [self reload];
}

- (NSButton *)iconButton:(NSString *)symbol tip:(NSString *)tip action:(SEL)action {
    NSButton *b = [NSButton buttonWithImage:Symbol(symbol, 14, NSColor.whiteColor) target:self action:action];
    b.bordered = NO;
    b.toolTip = tip;
    b.frame = NSMakeRect(0, 0, 32, 28);
    return b;
}

- (void)reload {
    if (!_panel) return;
    for (NSView *v in _items) [v removeFromSuperview];
    [_items removeAllObjects];
    BarChip *mic = [BarChip buttonWithTitle:@"" target:self action:@selector(micPressed)];
    mic.bordered = NO; mic.disc = YES; mic.glyph = @"wave"; mic.live = self.busy;
    mic.toolTip = @"Start or stop hands-free dictation";
    mic.frame = NSMakeRect(0, 0, kDisc, kDisc);
    NSString *hk = [_actions hubHotkeyName];
    mic.label = self.busy ? @"Stop dictating" : @"Dictate hands-free";
    mic.shortcut = self.busy ? hk : (hk.length ? [hk stringByAppendingString:@" + Space"] : nil);
    _mic = mic;
    [_items addObject:_mic];
    BarChip *meet = [BarChip buttonWithTitle:@"" target:self action:@selector(meetPressed)];
    meet.bordered = NO; meet.plain = YES; meet.glyph = @"meet";
    meet.frame = NSMakeRect(0, 0, 32, 32);
    _meet = meet;
    [self styleMeet];
    [_items addObject:meet];
    NSString *keyLabel = [_actions hubTransformKeyLabel];
    NSArray *transforms = [_actions hubTransforms];
    for (NSUInteger i = 0; i < transforms.count; i++) {
        NSDictionary *t = transforms[i];
        BarChip *b = [BarChip buttonWithTitle:t[@"name"] target:self action:@selector(transformPressed:)];
        b.bordered = NO;
        b.tag = (NSInteger)i;
        b.key = keyLabel ? [NSString stringWithFormat:@"%@", t[@"key"]] : nil;
        b.toolTip = keyLabel ? [NSString stringWithFormat:@"%@ the selected text (%@ + %@)", t[@"name"], [_actions hubHotkeyName], t[@"key"]]
                             : [NSString stringWithFormat:@"%@ the selected text", t[@"name"]];
        b.frame = NSMakeRect(0, 0, [b fitWidth], 32);
        b.label = t[@"name"];
        b.glyph = @"sparkle";
        b.shortcut = keyLabel ? [NSString stringWithFormat:@"%@ + %@", hk, t[@"key"]] : nil;
        [_items addObject:b];
    }
    NSView *rule = [FlippedView new];
    ((FlippedView *)rule).fill = [NSColor colorWithWhite:1 alpha:0.14];
    rule.frame = NSMakeRect(0, 0, 1, 22);
    [_items addObject:rule];
    BarChip *hist = [BarChip buttonWithTitle:@"" target:self action:@selector(historyPressed)];
    hist.bordered = NO; hist.plain = YES; hist.glyph = @"list";
    hist.toolTip = @"Open Bolo: your dictations and transforms";
    hist.frame = NSMakeRect(0, 0, 32, 32);
    hist.label = @"Open Bolo";
    [_items addObject:hist];
    __weak typeof(self) weakSelf = self;
    for (NSView *v in _items) {
        v.hidden = !_view.expanded;
        [_view addSubview:v];
        if ([v isKindOfClass:[BarChip class]]) ((BarChip *)v).onHover = ^(BarChip *c, BOOL inside) { [weakSelf chip:c hover:inside]; };
    }
    [self place:_view.expanded animate:NO];
    [self updateLive];
}

- (BOOL)side {
    NSString *edge = [_actions hubBarEdge];
    return [edge isEqualToString:@"left"] || [edge isEqualToString:@"right"];
}

// Every button is a disc, wherever the bar sits; names live in the label that slides out on hover.
- (NSSize)itemSize:(NSView *)v upright:(BOOL)up {
    if (![v isKindOfClass:[BarChip class]]) return up ? NSMakeSize(22, 1) : NSMakeSize(1, 22);
    return NSMakeSize(kDisc, kDisc);
}

- (CGFloat)expandedWidth {
    CGFloat w = 6;
    for (NSView *v in _items) w += [self itemSize:v upright:NO].width + 6;
    return w + 4;
}

- (CGFloat)expandedHeight {
    CGFloat h = 6;
    for (NSView *v in _items) h += [self itemSize:v upright:YES].height + 6;
    return h + 0;
}

- (NSRect)frameExpanded:(BOOL)expanded {
    NSScreen *s = NSScreen.mainScreen ?: NSScreen.screens.firstObject;
    NSRect vf = s.visibleFrame;
    NSString *edge = [_actions hubBarEdge];
    double pos = MIN(0.95, MAX(0.05, [_actions hubBarPosition]));
    BOOL side = [edge isEqualToString:@"left"] || [edge isEqualToString:@"right"];
    // Collapsed, the pill lies along its edge: flat at the bottom, upright on the sides.
    CGFloat w = expanded ? (side ? [self arcSize].width : [self expandedWidth]) : (side ? kCollapsedH : kCollapsedW);
    CGFloat h = expanded ? (side ? [self arcSize].height : kExpandedH) : (side ? kCollapsedW : kCollapsedH);
    CGFloat x, y;
    if (side) {
        y = NSMinY(vf) + pos * vf.size.height - h / 2;
        CGFloat inset = expanded ? 4 : 10;
        x = [edge isEqualToString:@"left"] ? NSMinX(vf) + inset : NSMaxX(vf) - inset - w;
    } else {
        x = NSMinX(vf) + pos * vf.size.width - w / 2;
        y = NSMinY(vf) + 14;
    }
    x = MAX(NSMinX(vf) + 4, MIN(x, NSMaxX(vf) - w - 4));
    y = MAX(NSMinY(vf) + 4, MIN(y, NSMaxY(vf) - h - 4));
    return NSMakeRect(round(x), round(y), w, h);
}

- (void)snapToNearestEdge {
    NSScreen *s = NSScreen.mainScreen ?: NSScreen.screens.firstObject;
    NSRect vf = s.visibleFrame, f = _panel.frame;
    CGFloat cx = NSMidX(f), cy = NSMidY(f);
    CGFloat toLeft = cx - NSMinX(vf), toRight = NSMaxX(vf) - cx, toBottom = cy - NSMinY(vf);
    NSString *edge = @"bottom";
    double pos = (cx - NSMinX(vf)) / vf.size.width;
    if (toLeft < toBottom && toLeft <= toRight) { edge = @"left"; pos = (cy - NSMinY(vf)) / vf.size.height; }
    else if (toRight < toBottom && toRight < toLeft) { edge = @"right"; pos = (cy - NSMinY(vf)) / vf.size.height; }
    [_actions hubSetBarEdge:edge position:MIN(0.95, MAX(0.05, pos))];
    [self place:_view.expanded animate:YES];
}

- (NSArray<BarChip *> *)arcItems {
    NSMutableArray *a = [NSMutableArray array];
    for (NSView *v in _items) if ([v isKindOfClass:[BarChip class]] && !((BarChip *)v).disc) [a addObject:v];
    return a;
}

- (CGFloat)arcLabelWidth {
    CGFloat w = 0;
    for (BarChip *c in [self arcItems]) {
        BarTipView *t = [BarTipView new]; t.label = c.label; t.shortcut = c.shortcut;
        w = MAX(w, [t fitSize].width);
    }
    return w;
}

- (NSSize)arcSize {
    NSUInteger n = [self arcItems].count;
    CGFloat spread = (n > 1 ? (n - 1) * kArcStep : 0) * M_PI / 180;
    CGFloat span = 2 * kArcRadius * sin(spread / 2) + kArcTile + 40;
    return NSMakeSize(ceil(30 + kArcRadius + kArcTile / 2 + 8 + [self arcLabelWidth] + 12), ceil(MAX(span, kArcHub + 40)));
}

// Side edges: the coral hub sits at the edge and the other buttons fan out along a curve, each with its
// name and shortcut beside it. Opening deals them out one after another from the hub.
- (void)layoutArcAnimated:(BOOL)animate {
    BOOL left = [[_actions hubBarEdge] isEqualToString:@"left"];
    NSSize sz = _view.bounds.size;
    NSPoint c = NSMakePoint(left ? 30 : sz.width - 30, round(sz.height / 2));
    NSArray<BarChip *> *items = [self arcItems];
    NSUInteger n = items.count;
    CGFloat from = -(CGFloat)(n - 1) * kArcStep / 2, to = -from;
    _view.arc = YES; _view.arcCenter = c; _view.arcRadius = kArcRadius; _view.arcFrom = from; _view.arcTo = to; _view.arcDir = left ? 1 : -1;
    for (NSView *v in _items) if (![v isKindOfClass:[BarChip class]]) v.hidden = YES;   // no divider on the arc
    _mic.frame = NSMakeRect(c.x - kArcHub / 2, c.y - kArcHub / 2, kArcHub, kArcHub);
    _mic.hidden = NO;
    for (BarTipView *t in _arcLabels) [t removeFromSuperview];
    _arcLabels = [NSMutableArray array];
    for (NSUInteger i = 0; i < n; i++) {
        BarChip *chip = items[i];
        chip.round = YES; chip.tile = YES; chip.toolTip = nil;
        CGFloat a = (from + i * kArcStep) * M_PI / 180;
        NSPoint p = NSMakePoint(c.x + (left ? 1 : -1) * kArcRadius * cos(a), c.y + kArcRadius * sin(a));
        NSRect end = NSMakeRect(round(p.x - kArcTile / 2), round(p.y - kArcTile / 2), kArcTile, kArcTile);
        BarTipView *t = [BarTipView new];
        t.label = chip.label; t.shortcut = chip.shortcut; t.notchLeft = left;
        NSSize ts = [t fitSize];
        NSRect lend = NSMakeRect(left ? NSMaxX(end) + 6 : NSMinX(end) - 6 - ts.width, round(NSMidY(end) - ts.height / 2), ts.width, ts.height);
        [_view addSubview:t positioned:NSWindowBelow relativeTo:chip];
        [_arcLabels addObject:t];
        chip.hidden = NO;
        if (!animate) { chip.frame = end; t.frame = lend; t.alphaValue = 1; chip.alphaValue = 1; continue; }
        NSRect start = NSMakeRect(c.x - kArcTile / 4, c.y - kArcTile / 4, kArcTile / 2, kArcTile / 2);
        chip.frame = start; chip.alphaValue = 0;
        t.frame = NSOffsetRect(lend, left ? -14 : 14, 0); t.alphaValue = 0;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.035 * i * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [NSAnimationContext runAnimationGroup:^(NSAnimationContext *ctx) {
                ctx.duration = 0.26;
                ctx.timingFunction = [CAMediaTimingFunction functionWithControlPoints:0.18 :1.25 :0.4 :1];   // a little overshoot as it lands
                chip.animator.frame = end; chip.animator.alphaValue = 1;
                t.animator.frame = lend; t.animator.alphaValue = 1;
            }];
        });
    }
    _view.needsDisplay = YES;
}

- (void)place:(BOOL)expanded animate:(BOOL)animate {
    NSRect f = [self frameExpanded:expanded];
    BOOL wasExpanded = _view.expanded;
    _view.expanded = expanded;
    BOOL arcMode = [self side];
    _view.arc = arcMode && expanded;
    if (arcMode) {
        // The fan animates its own buttons; the window just changes size under it.
        [_panel setFrame:f display:YES animate:NO];
        if (expanded) { [self layoutArcAnimated:animate && !wasExpanded]; return; }
        for (BarTipView *t in _arcLabels) [t removeFromSuperview];
        _arcLabels = nil;
        for (NSView *v in _items) { v.hidden = YES; if ([v isKindOfClass:[BarChip class]]) ((BarChip *)v).tile = NO; }
        [self hideTip]; _lens.opacity = 0;
        _view.needsDisplay = YES;
        return;
    }
    for (BarTipView *t in _arcLabels) [t removeFromSuperview];
    _arcLabels = nil;
    [_panel setFrame:f display:YES animate:animate];
    BOOL up = NO;
    CGFloat pos = 6;
    for (NSView *v in _items) {
        NSSize sz = [self itemSize:v upright:up];
        if ([v isKindOfClass:[BarChip class]]) { ((BarChip *)v).round = !((BarChip *)v).disc; ((BarChip *)v).tile = NO; v.alphaValue = 1; }
        v.frame = up ? NSMakeRect(round((kExpandedH - sz.width) / 2), pos, sz.width, sz.height)
                     : NSMakeRect(pos, round((kExpandedH - sz.height) / 2), sz.width, sz.height);
        pos += (up ? sz.height : sz.width) + 6;
        v.hidden = !expanded;
        // The slide-out label does the tooltip's job.
        if ([v isKindOfClass:[BarChip class]]) v.toolTip = nil;
        v.needsDisplay = YES;
    }
    if (!expanded) { [self hideTip]; _lens.opacity = 0; }
    _view.needsDisplay = YES;
}

// Slide the highlight to a button with a little spring, the way a finger would move between them.
- (void)glideLensTo:(BarChip *)c {
    if (!c || c.disc) { [self fadeLens]; return; }
    NSRect f = c.frame;
    BOOL wasHidden = _lens.opacity < 0.01;
    CGPoint pos = CGPointMake(NSMidX(f), NSMidY(f));
    CGRect bounds = CGRectMake(0, 0, f.size.width, f.size.height);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (!wasHidden) {
        CASpringAnimation *mv = [CASpringAnimation animationWithKeyPath:@"position"];
        mv.fromValue = [NSValue valueWithPoint:NSPointFromCGPoint(((CALayer *)_lens.presentationLayer ?: _lens).position)];
        mv.toValue = [NSValue valueWithPoint:NSPointFromCGPoint(pos)];
        mv.damping = 16; mv.stiffness = 260; mv.mass = 1; mv.initialVelocity = 0;
        mv.duration = mv.settlingDuration;
        [_lens addAnimation:mv forKey:@"glide"];
        CASpringAnimation *sz = [CASpringAnimation animationWithKeyPath:@"bounds"];
        sz.fromValue = [NSValue valueWithRect:NSRectFromCGRect(((CALayer *)_lens.presentationLayer ?: _lens).bounds)];
        sz.toValue = [NSValue valueWithRect:NSRectFromCGRect(bounds)];
        sz.damping = 16; sz.stiffness = 260; sz.duration = sz.settlingDuration;
        [_lens addAnimation:sz forKey:@"size"];
    }
    _lens.position = pos;
    _lens.bounds = bounds;
    _lens.cornerRadius = MIN(11, f.size.height / 2);
    [CATransaction commit];
    if (wasHidden) {
        CABasicAnimation *in = [CABasicAnimation animationWithKeyPath:@"opacity"];
        in.fromValue = @0; in.toValue = @1; in.duration = 0.12;
        [_lens addAnimation:in forKey:@"fade"];
    }
    _lens.opacity = 1;
}

- (void)fadeLens {
    CABasicAnimation *out = [CABasicAnimation animationWithKeyPath:@"opacity"];
    out.fromValue = @(((CALayer *)_lens.presentationLayer ?: _lens).opacity); out.toValue = @0; out.duration = 0.15;
    [_lens addAnimation:out forKey:@"fade"];
    _lens.opacity = 0;
}

- (void)hover:(BOOL)inside {
    NSUInteger g = ++_hoverGen;
    if (inside) { if (!_view.expanded) [self place:YES animate:YES]; return; }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.7 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (self->_hoverGen != g || !self->_view.expanded) return;
        if (!self->_view.arc) { [self place:NO animate:YES]; return; }
        NSPoint c = self->_view.arcCenter;
        [NSAnimationContext runAnimationGroup:^(NSAnimationContext *ctx) {
            ctx.duration = 0.16;
            ctx.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseIn];
            for (BarChip *chip in [self arcItems]) { chip.animator.frame = NSMakeRect(c.x - 10, c.y - 10, 20, 20); chip.animator.alphaValue = 0; }
            for (BarTipView *t in self->_arcLabels) t.animator.alphaValue = 0;
        } completionHandler:^{
            if (self->_hoverGen == g) [self place:NO animate:NO];
        }];
    });
}

- (void)chip:(BarChip *)c hover:(BOOL)inside {
    NSUInteger g = ++_chipGen;
    if (inside) ++_hoverGen;   // still inside the bar: keep it open
    if (!inside || c.hidden) {
        // Leaving one button for the next fires exit then enter; wait a beat so the lens and label glide instead of blinking.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.09 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (self->_chipGen != g) return;
            [self fadeLens];
            [self hideTip];
        });
        return;
    }
    if (_view.arc) { [self hideTip]; return; }   // on the fan each button wears its own label and lights its own edge
    [self glideLensTo:c];
    if (!c.label.length) { [self hideTip]; return; }
    if (!_tipPanel) {
        _tipPanel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, 10, 40)
                                               styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
                                                 backing:NSBackingStoreBuffered defer:NO];
    BoloCapturePrivacy(_tipPanel);
        _tipPanel.level = NSStatusWindowLevel;
        _tipPanel.opaque = NO;
        _tipPanel.backgroundColor = NSColor.clearColor;
        _tipPanel.hasShadow = YES;
        _tipPanel.ignoresMouseEvents = YES;   // it never blocks what's underneath
        _tipPanel.hidesOnDeactivate = NO;
        _tipPanel.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorFullScreenAuxiliary |
                                       NSWindowCollectionBehaviorStationary;
        _tip = [BarTipView new];
        _tip.wantsLayer = YES;
        _tipPanel.contentView = _tip;
    }
    BOOL left = [[_actions hubBarEdge] isEqualToString:@"left"];
    BOOL showing = _tipPanel.isVisible && _tipPanel.alphaValue > 0.5;
    if (showing) {
        CATransition *fade = [CATransition animation];
        fade.type = kCATransitionFade; fade.duration = 0.12;
        [_tip.layer addAnimation:fade forKey:@"swap"];
    }
    BOOL bottom = ![self side];
    _tip.label = c.label; _tip.shortcut = c.shortcut; _tip.notchLeft = left; _tip.notchDown = bottom;
    NSSize ts = [_tip fitSize];
    NSRect cr = [_panel convertRectToScreen:[c convertRect:c.bounds toView:nil]];
    CGFloat y = bottom ? NSMaxY(_panel.frame) + 6 : round(NSMidY(cr) - ts.height / 2);
    CGFloat x = bottom ? round(NSMidX(cr) - ts.width / 2) : left ? NSMaxX(_panel.frame) + 6 : NSMinX(_panel.frame) - 6 - ts.width;
    NSRect to = NSMakeRect(x, y, ts.width, ts.height);
    _tip.needsDisplay = YES;
    if (showing) {
        // Already out: ride along to the new button.
        [NSAnimationContext runAnimationGroup:^(NSAnimationContext *ctx) {
            ctx.duration = 0.2;
            ctx.timingFunction = [CAMediaTimingFunction functionWithControlPoints:0.2 :0.9 :0.3 :1.05];
            [self->_tipPanel.animator setFrame:to display:YES];
        }];
        return;
    }
    // Slides out from the bar: up from the bottom edge, sideways from the side ones.
    NSRect start = bottom ? NSMakeRect(x, y - 10, ts.width, ts.height) : NSMakeRect(left ? x - 12 : x + 12, y, ts.width, ts.height);
    [_tipPanel setFrame:start display:YES];
    _tipPanel.alphaValue = 0;
    [_tipPanel orderFrontRegardless];
    [NSAnimationContext runAnimationGroup:^(NSAnimationContext *ctx) {
        ctx.duration = 0.18;
        ctx.timingFunction = [CAMediaTimingFunction functionWithControlPoints:0.2 :0.9 :0.3 :1.05];
        [self->_tipPanel.animator setFrame:to display:YES];
        self->_tipPanel.animator.alphaValue = 1;
    }];
}

- (void)hideTip { [_tipPanel orderOut:nil]; _tipPanel.alphaValue = 0; }

// Dictating or recording a meeting: drive the live animations about 30 times a second.
- (void)updateLive {
    BOOL want = self.busy || self.inMeeting;
    _mic.live = self.busy;
    _meet.live = self.inMeeting;
    _view.live = self.inMeeting;
    if (want && !_liveTimer) {
        _liveStart = CACurrentMediaTime();
        __weak typeof(self) weakSelf = self;
        _liveTimer = [NSTimer timerWithTimeInterval:1.0 / 30 repeats:YES block:^(NSTimer *t) { [weakSelf liveTick]; }];
        [[NSRunLoop mainRunLoop] addTimer:_liveTimer forMode:NSRunLoopCommonModes];
    } else if (!want && _liveTimer) {
        [_liveTimer invalidate]; _liveTimer = nil;
    }
    _mic.needsDisplay = YES; _meet.needsDisplay = YES; _view.needsDisplay = YES;
}

- (void)liveTick {
    if (!_panel.isVisible) return;
    double ph = CACurrentMediaTime() - _liveStart;
    _mic.phase = ph; _meet.phase = ph; _view.phase = ph;
    if (self.busy && !_mic.hidden) _mic.needsDisplay = YES;
    if (self.inMeeting) { if (!_meet.hidden) _meet.needsDisplay = YES; if (!_view.expanded) _view.needsDisplay = YES; }
}

- (void)setBusy:(BOOL)busy {
    _busy = busy;
    if (_mic) {
        NSString *hk = [_actions hubHotkeyName];
        _mic.label = busy ? @"Stop dictating" : @"Dictate hands-free";
        _mic.shortcut = busy ? hk : (hk.length ? [hk stringByAppendingString:@" + Space"] : nil);
        _mic.needsDisplay = YES;
    }
    [self updateLive];
}

- (void)micPressed { [_actions hubToggleHandsFree]; }
- (void)meetPressed {
    if ([[_actions hubNotesState][@"running"] boolValue]) [_actions hubStopNotes]; else [_actions hubStartNotes];
    self.inMeeting = [[_actions hubNotesState][@"running"] boolValue];
}
- (void)styleMeet {
    BOOL on = self.inMeeting;
    _meet.label = on ? @"Stop meeting notes" : @"Join meeting";
    _meet.shortcut = nil;
    _meet.toolTip = on ? @"Stop taking notes for this meeting" : @"Bolo joins your meeting and takes notes";
    _meet.needsDisplay = YES;
    [self updateLive];
}
- (void)setInMeeting:(BOOL)inMeeting { _inMeeting = inMeeting; if (_meet) [self styleMeet]; }
- (void)transformPressed:(NSButton *)b { [_actions hubRunTransformAtIndex:(NSUInteger)b.tag]; }
- (void)historyPressed { [_actions hubOpenWindow]; }

- (void)show {
    _wanted = YES;
    if (!_panel) [self build];
    [self place:NO animate:NO];
    [_panel orderFrontRegardless];
}

- (void)hide {
    _wanted = NO;
    [self hideTip];
    [_panel orderOut:nil];
}

- (NSView *)viewForPreviewExpanded:(BOOL)expanded {
    if (!_panel) [self build];
    [self place:expanded animate:NO];
    return _view;
}

- (NSView *)viewForPreviewLive:(BOOL)expanded {
    if (!_panel) [self build];
    self.inMeeting = YES;
    _meet.phase = 0.35; _view.phase = 0.35;
    if (expanded && [self side]) return [self arcPreviewBox];
    [self place:expanded animate:NO];
    return _view;
}

// The fan as it looks over the desktop: a grey backdrop with a window edge behind, so the see-through parts read.
- (NSView *)arcPreviewBox {
    [self place:YES animate:NO];
    NSSize bs = _view.frame.size;
    BOOL left = [[_actions hubBarEdge] isEqualToString:@"left"];
    FlippedView *box = [FlippedView new];
    box.fill = [NSColor colorWithCalibratedRed:0.86 green:0.87 blue:0.90 alpha:1];
    box.frame = NSMakeRect(0, 0, bs.width + 60, bs.height + 40);
    FlippedView *win = [FlippedView new];
    win.fill = NSColor.whiteColor; win.radius = 12; win.border = [NSColor colorWithWhite:0 alpha:0.1];
    win.frame = NSMakeRect(left ? 120 : -40, 30, bs.width - 40, bs.height - 20);
    [box addSubview:win];
    [_view removeFromSuperview];
    _view.frame = NSMakeRect(left ? 0 : 60, 20, bs.width, bs.height);
    [box addSubview:_view];
    return box;
}

- (NSView *)viewForPreviewUprightHover:(NSUInteger)index {
    if (!_panel) [self build];
    if ([self side]) return [self arcPreviewBox];
    [self place:YES animate:NO];
    BarChip *c = (BarChip *)_items[MIN(index, _items.count - 1)];
    BOOL left = [[_actions hubBarEdge] isEqualToString:@"left"];
    BarTipView *tip = [BarTipView new];
    tip.label = c.label; tip.shortcut = c.shortcut; tip.notchLeft = left;
    NSSize ts = [tip fitSize];
    // The highlight sits on the hovered button, as it would in use.
    if (!c.disc) {
        FlippedView *lens = [FlippedView new];
        lens.fill = [NSColor colorWithWhite:1 alpha:0.13]; lens.radius = 11;
        lens.frame = c.frame;
        [_view addSubview:lens positioned:NSWindowBelow relativeTo:nil];
    }
    NSSize bs = _view.frame.size;
    FlippedView *box = [FlippedView new];
    box.fill = [NSColor colorWithCalibratedRed:0.86 green:0.87 blue:0.90 alpha:1];
    if (![self side]) {
        // Bottom edge: the label rises above the button.
        tip.notchLeft = NO; tip.notchDown = YES;
        ts = [tip fitSize];
        box.frame = NSMakeRect(0, 0, MAX(bs.width, ts.width) + 60, bs.height + ts.height + 46);
        [_view removeFromSuperview];
        _view.frame = NSMakeRect(30, NSHeight(box.frame) - 20 - bs.height, bs.width, bs.height);
        [box addSubview:_view];
        CGFloat mx = 30 + NSMidX(c.frame);
        tip.frame = NSMakeRect(MAX(4, round(mx - ts.width / 2)), NSMinY(_view.frame) - 6 - ts.height, ts.width, ts.height);
        [box addSubview:tip];
        return box;
    }
    box.frame = NSMakeRect(0, 0, bs.width + 8 + ts.width + 40, bs.height + 40);
    [_view removeFromSuperview];
    _view.frame = NSMakeRect(left ? 20 : NSWidth(box.frame) - 20 - bs.width, 20, bs.width, bs.height);
    [box addSubview:_view];
    CGFloat cy = 20 + NSMidY(c.frame);
    tip.frame = NSMakeRect(left ? NSMaxX(_view.frame) + 6 : NSMinX(_view.frame) - 6 - ts.width, round(cy - ts.height / 2), ts.width, ts.height);
    [box addSubview:tip];
    return box;
}

@end

#pragma mark - First-run setup

// Mic, Accessibility, Input Monitoring, Screen & System Audio: name, System Settings pane, why, symbol.
// Opens one page of Privacy & Security, such as Privacy_Microphone.
static void BoloOpenPrivacyPane(NSString *anchor) {
    [NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:[@"x-apple.systempreferences:com.apple.preference.security?" stringByAppendingString:anchor]]];
}

static NSArray<NSArray *> *SetupPermissions(void) {
    return @[@[@"Microphone", @"Privacy_Microphone", @"To hear you when you dictate or practise.", @"mic.fill"],
             @[@"Accessibility", @"Privacy_Accessibility", @"To type your words into whatever app you're using.", @"keyboard.fill"],
             @[@"Input Monitoring", @"Privacy_ListenEvent", @"To notice when you hold the dictation key.", @"command"],
             @[@"Screen & System Audio Recording", @"Privacy_ScreenCapture", @"To hear the other side of a call for meeting notes. Bolo never saves your screen.", @"waveform"]];
}

BOOL BoloPermissionGranted(NSString *name) {
    if (getenv("BOLO_SETUP_PREVIEW")) return [name isEqualToString:@"Microphone"] || [name isEqualToString:@"Accessibility"];
    if ([name isEqualToString:@"Microphone"]) return [AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeAudio] == AVAuthorizationStatusAuthorized;
    if ([name isEqualToString:@"Accessibility"]) return AXIsProcessTrusted();
    if ([name isEqualToString:@"Input Monitoring"]) return CGPreflightListenEventAccess();
    return CGPreflightScreenCaptureAccess();
}

static NSArray<NSArray *> *SetupRoles(void) {
    return @[@[@"Business owner", @"Business owner"], @[@"Self-employed", @"Self-employed"], @[@"Freelancer", @"Freelancer"], @[@"Other", @""]];
}

static NSArray<NSArray *> *SetupLanguages(void) {
    return @[@[@"English", @"en"], @[@"Hinglish (Hindi in English letters)", @"hinglish"], @[@"Hindi", @"hi"], @[@"Detect it for me", @"auto"]];
}

@interface SetupWindow () <NSWindowDelegate, NSTextFieldDelegate>
@end

@implementation SetupWindow {
    __weak id<BoloHubActions> _actions;
    NSWindow *_window;
    NSArray<NSString *> *_steps;  // about, perms, speech, notes, voices: worked out when setup opens
    NSInteger _step;              // index into _steps
    NSDictionary *_facts;         // what's on this Mac, from hubSetupFacts; nil while it's being checked
    NSString *_engine;            // the AI engine picked on the notes step, or "none"
    BOOL _tested;                 // that engine answered a test prompt
    NSString *_testError;
    BOOL _testing;
    double _modelProgress;        // -1 before the speech model download starts
    NSString *_modelError;
    NSProgressIndicator *_modelBar;
    NSString *_copied;            // the item whose command was just copied, for the "Copied" label
    double _voiceProgress;        // -1 before the download starts
    BOOL _voiceDone;
    NSString *_voiceError;
    NSProgressIndicator *_voiceBar;
    NSTextField *_voiceStatus;
    BOOL _editing;                // opened from Settings: just the details, then close
    NSTextField *_name, *_other, *_goals, *_error;
    NSMutableArray<NSButton *> *_roles;
    NSPopUpButton *_language;
    NSTextView *_learned;
    NSTimer *_poll;
    NSString *_shownState;
    NSMutableSet<NSString *> *_asked;   // permissions whose system prompt already came up once
}

static SetupWindow *gSetup;

+ (void)showWithActions:(id<BoloHubActions>)actions editing:(BOOL)editing {
    if (!gSetup) gSetup = [[SetupWindow alloc] initWithActions:actions];
    gSetup->_editing = editing;
    NSDictionary *st = [actions hubSettings];
    // After macOS's "Quit & Reopen", carry on with the permissions rather than asking for the name again.
    NSMutableArray *steps = [NSMutableArray arrayWithObject:@"about"];
    if (!editing) {
        [steps addObject:@"perms"];
        if (![actions hubSpeechReady]) [steps addObject:@"speech"];
        [steps addObject:@"notes"];
        if (!BoloVoiceSplitInstalled()) [steps addObject:@"voices"];
    }
    gSetup->_steps = steps;
    gSetup->_engine = [st[@"aiEngine"] length] ? st[@"aiEngine"] : @"claude";
    // After macOS's "Quit & Reopen", carry on with the permissions rather than asking for the name again.
    gSetup->_step = editing || ![st[@"userName"] length] ? 0 : 1;
    [gSetup build];
    [gSetup->_window center];
    [NSApp activateIgnoringOtherApps:YES];
    [gSetup->_window makeKeyAndOrderFront:nil];
}

+ (NSView *)previewWithActions:(id<BoloHubActions>)actions step:(NSInteger)step {
    SetupWindow *s = [[SetupWindow alloc] initWithActions:actions];
    s->_steps = @[@"about", @"perms", @"speech", @"notes", @"voices"];
    s->_step = step;
    s->_engine = getenv("BOLO_SETUP_ENGINE") ? @(getenv("BOLO_SETUP_ENGINE")) : @"codex";
    s->_facts = [actions hubSetupFacts];
    if (getenv("BOLO_MODEL_PROGRESS")) s->_modelProgress = atof(getenv("BOLO_MODEL_PROGRESS"));
    if (getenv("BOLO_VOICE_PROGRESS")) s->_voiceProgress = atof(getenv("BOLO_VOICE_PROGRESS"));
    if (s->_voiceProgress >= 1) s->_voiceDone = YES;
    [s build];
    return s->_window.contentView;
}

- (instancetype)initWithActions:(id<BoloHubActions>)actions {
    if ((self = [super init])) {
        _actions = actions;
        _asked = [NSMutableSet set];
        _voiceProgress = -1;
        _modelProgress = -1;
        _window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 640, 700)
                                              styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskFullSizeContentView
                                                backing:NSBackingStoreBuffered defer:NO];
    BoloCapturePrivacy(_window);
        _window.titlebarAppearsTransparent = YES;
        _window.title = @"Set up Bolo";
        _window.releasedWhenClosed = NO;
        _window.delegate = self;
        _window.backgroundColor = Paper();
    }
    return self;
}

- (void)windowWillClose:(NSNotification *)n { [_poll invalidate]; _poll = nil; }

- (void)build {
    [_poll invalidate]; _poll = nil;
    FlippedView *root = [FlippedView new];
    root.frame = NSMakeRect(0, 0, 640, 700);
    root.fill = Paper();
    _window.contentView = root;
    CGFloat x = 48, w = 640 - 96, y = 52;
    NSString *kind = [self kind];
    NSString *kicker = _editing ? @"Your details" : [NSString stringWithFormat:@"Step %ld of %lu", (long)_step + 1, (unsigned long)_steps.count];
    NSTextField *k = Text(kicker, Sans(13, NSFontWeightBold), Muted());
    k.frame = NSMakeRect(x, y, w, 18); [root addSubview:k];
    y += 24;
    NSDictionary *titles = @{@"about": @"Tell Bolo about you", @"perms": @"Let Bolo in", @"speech": @"Set up the speech engine",
                             @"notes": @"Who writes your notes?", @"voices": @"Tell voices apart"};
    NSString *title = titles[kind];
    NSTextField *t = Text(title, Display(30), Ink());
    t.frame = NSMakeRect(x, y, w, 38); [root addSubview:t];
    y += 46;
    NSString *lede = [kind isEqualToString:@"about"]
        ? @"The coach uses this to give you advice that fits your work. It stays on this Mac, and you can change it later in Settings."
        : [kind isEqualToString:@"perms"] ? @"macOS asks you to switch on four things. Click a card to open its page in System Settings, then turn Bolo on there."
        : [kind isEqualToString:@"speech"] ? @"Bolo turns speech into text on this Mac, so your voice never leaves it. That needs two things. "
          @"Bolo checks what's already here and shows only what's missing, one step at a time."
        : [kind isEqualToString:@"notes"] ? @"An AI turns each meeting's transcript into a summary, action items and coaching. Pick the one you have, "
          @"and Bolo walks you through setting it up. Only the transcript text is sent, never audio."
        : @"Optional, and you can skip it. With it, meeting notes say which person said what, instead of putting everyone else under \u201cOthers\u201d. "
          @"It also lets Bolo pick out your voice when you take a call on your phone's speaker.";
    NSTextField *l = [NSTextField wrappingLabelWithString:lede];
    l.font = Sans(14.5, NSFontWeightRegular); l.textColor = Muted();
    l.frame = NSMakeRect(x, y, w, TextHeight(lede, l.font, w) + 4); [root addSubview:l];
    y += l.frame.size.height + 24;
    if ([kind isEqualToString:@"about"]) [self buildAboutIn:root x:x y:y w:w];
    else if ([kind isEqualToString:@"perms"]) [self buildPermissionsIn:root x:x y:y w:w];
    else if ([kind isEqualToString:@"voices"]) [self buildVoicesIn:root x:x y:y w:w];
    else [self buildChecklistIn:root x:x y:y w:w];
}

- (NSString *)kind { return (NSUInteger)_step < _steps.count ? _steps[(NSUInteger)_step] : @"about"; }

- (void)nextStep {
    if ((NSUInteger)_step + 1 >= _steps.count) { [self finish]; return; }
    _step++;
    _facts = nil;
    [self build];
}

#pragma mark Guided checklists (speech engine, who writes notes)

- (void)refreshFacts {
    __weak typeof(self) weakSelf = self;
    id<BoloHubActions> actions = _actions;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSDictionary *f = [actions hubSetupFacts];
        dispatch_async(dispatch_get_main_queue(), ^{
            typeof(self) me = weakSelf;
            if (!me) return;
            BOOL changed = ![f isEqualToDictionary:me->_facts ?: @{}];
            me->_facts = f;
            // whisper.cpp found somewhere other than where Bolo was told to look: point Bolo at it.
            if (changed && [f[@"whisper"] length]) [me->_actions hubSetSetting:@"whisperCli" value:f[@"whisper"]];
            if (changed && me->_window.isVisible && ([[me kind] isEqualToString:@"speech"] || [[me kind] isEqualToString:@"notes"])) [me build];
        });
    });
}

static NSTextField *SetupWrap(NSString *s, NSFont *font, NSColor *color, CGFloat w) {
    NSTextField *t = [NSTextField wrappingLabelWithString:s ?: @""];
    t.font = font; t.textColor = color;
    t.frame = NSMakeRect(0, 0, w, TextHeight(s ?: @"", font, w) + 4);
    return t;
}

- (void)buildChecklistIn:(NSView *)root x:(CGFloat)x y:(CGFloat)y w:(CGFloat)w {
    NSString *kind = [self kind];
    BOOL notes = [kind isEqualToString:@"notes"];
    if (notes) {
        NSArray *engines = @[@[@"claude", @"Claude Code"], @[@"codex", @"Codex"], @[@"ollama", @"Ollama"], @[@"none", @"Not now"]];
        NSMutableArray *labels = [NSMutableArray array];
        for (NSArray *e in engines) [labels addObject:e[1]];
        NSSegmentedControl *seg = [NSSegmentedControl segmentedControlWithLabels:labels
                                                                     trackingMode:NSSegmentSwitchTrackingSelectOne target:self action:@selector(enginePicked:)];
        seg.font = Sans(13.5, NSFontWeightMedium);
        for (NSUInteger i = 0; i < engines.count; i++) if ([engines[i][0] isEqualToString:_engine]) seg.selectedSegment = (NSInteger)i;
        [seg sizeToFit];
        seg.frame = NSMakeRect(x, y, MAX(seg.frame.size.width, 380), 30);
        [root addSubview:seg];
        y += 46;
    }
    NSArray *items = nil;
    if (notes && [_engine isEqualToString:@"none"]) {
        NSTextField *t = SetupWrap(@"No problem. Meetings still get a full transcript. Summaries, action items and coaching start once you pick an AI "
                                   @"in Settings, under AI engine.", Sans(14, NSFontWeightRegular), Muted(), w);
        [t setFrameOrigin:NSMakePoint(x, y)]; [root addSubview:t];
        items = @[];
    } else if (!_facts) {
        NSTextField *t = Text(@"Checking what's on this Mac\u2026", Sans(14, NSFontWeightMedium), Muted());
        t.frame = NSMakeRect(x, y, w, 20); [root addSubview:t];
    } else {
        NSMutableDictionary *f = [_facts mutableCopy];
        f[@"tested"] = @(_tested);
        if (_modelProgress >= 1) f[@"model"] = @YES;
        items = BoloSetupSteps(notes ? @"notes" : @"speech", _engine, f);
        NSUInteger current = NSNotFound;
        for (NSUInteger i = 0; i < items.count; i++) if (![items[i][@"done"] boolValue]) { current = i; break; }
        for (NSUInteger i = 0; i < items.count; i++) {
            NSDictionary *it = items[i];
            if (i == current) { y = [self currentItem:it number:i + 1 in:root x:x y:y w:w] + 10; continue; }
            BOOL done = [it[@"done"] boolValue];
            NSImageView *mark = [NSImageView imageViewWithImage:Symbol(done ? @"checkmark.circle.fill" : @"circle", 15, done ? GoodInk() : Faint()) ?: [NSImage new]];
            mark.frame = NSMakeRect(x + 4, y + 2, 18, 18); [root addSubview:mark];
            NSTextField *t = Text(it[@"title"], Sans(14, done ? NSFontWeightMedium : NSFontWeightRegular), done ? Ink() : Muted());
            t.frame = NSMakeRect(x + 32, y + 2, w - 32, 19); [root addSubview:t];
            if (done && [it[@"detail"] length] && [it[@"detail"] length] < 70) {
                NSTextField *d = Text(it[@"detail"], Sans(12, NSFontWeightRegular), Faint());
                d.frame = NSMakeRect(x + 32, y + 21, w - 32, 16); [root addSubview:d];
                y += 16;
            }
            y += 32;
        }
        if (current == NSNotFound && items.count) {
            NSTextField *ok = Text(notes ? @"All set. Bolo will write your notes with this." : @"All set. Bolo can turn speech into text.",
                                   Sans(14, NSFontWeightBold), GoodInk());
            ok.frame = NSMakeRect(x, y + 6, w, 20); [root addSubview:ok];
        }
    }
    BOOL allDone = items != nil;
    for (NSDictionary *it in items) allDone = allDone && [it[@"done"] boolValue];
    BOOL last = (NSUInteger)_step + 1 >= _steps.count;
    PrimaryButton *done = allDone ? Primary(last ? @"Start using Bolo" : @"Next", self, @selector(nextStep))
                                  : Secondary(@"Skip for now", self, @selector(nextStep));
    CGFloat dw = PrimaryWidth(done);
    done.frame = NSMakeRect(x + w - dw, 700 - 48 - 40, dw, 40);
    [root addSubview:done];
    if (getenv("BOLO_UI_PREVIEW")) return;
    if (!_facts) [self refreshFacts];
    // Re-checks every few seconds, so finishing a command in Terminal ticks the step off by itself.
    __weak typeof(self) weakSelf = self;
    _poll = [NSTimer scheduledTimerWithTimeInterval:4 repeats:YES block:^(NSTimer *tm) {
        typeof(self) me = weakSelf;
        if (!me || !me->_window.isVisible) { [tm invalidate]; return; }
        if (!me->_testing && me->_modelProgress < 0) [me refreshFacts];
    }];
}

// The step to do now: what it is, why, the command to paste (with Copy) and anything Bolo can do itself.
- (CGFloat)currentItem:(NSDictionary *)it number:(NSUInteger)n in:(NSView *)root x:(CGFloat)x y:(CGFloat)y w:(CGFloat)w {
    FlippedView *card = [FlippedView new];
    card.fill = Card(); card.border = CardEdge(); card.radius = 16;
    [root addSubview:card];
    CGFloat iw = w - 40, cy = 18;
    NSTextField *num = Text([NSString stringWithFormat:@"Next: step %lu", (unsigned long)n], Sans(12, NSFontWeightBold), SaffronC(1));
    num.frame = NSMakeRect(20, cy, iw, 16); [card addSubview:num];
    cy += 20;
    NSTextField *t = Text(it[@"title"], Sans(16, NSFontWeightBold), Ink());
    t.frame = NSMakeRect(20, cy, iw, 22); [card addSubview:t];
    cy += 28;
    if ([it[@"detail"] length]) {
        NSTextField *d = SetupWrap(it[@"detail"], Sans(13, NSFontWeightRegular), Muted(), iw);
        [d setFrameOrigin:NSMakePoint(20, cy)]; [card addSubview:d];
        cy += d.frame.size.height + 10;
    }
    NSString *button = it[@"button"];
    if (button.length) {
        BOOL busy = ([button isEqualToString:@"download-model"] && _modelProgress >= 0 && _modelProgress < 1) || ([button isEqualToString:@"test"] && _testing);
        if (busy && [button isEqualToString:@"download-model"]) {
            _modelBar = [NSProgressIndicator new];
            _modelBar.style = NSProgressIndicatorStyleBar; _modelBar.indeterminate = NO;
            _modelBar.minValue = 0; _modelBar.maxValue = 1; _modelBar.doubleValue = _modelProgress;
            _modelBar.frame = NSMakeRect(20, cy + 4, iw, 12); [card addSubview:_modelBar];
            cy += 26;
        } else {
            PrimaryButton *b = Primary(busy ? @"Testing\u2026" : (_modelError && [button isEqualToString:@"download-model"] ? @"Try again" : it[@"buttonTitle"]),
                                       self, @selector(itemButton:));
            b.identifier = button;
            b.enabled = !busy;
            CGFloat bw = MAX(110, PrimaryWidth(b));
            b.frame = NSMakeRect(20, cy, bw, 34); [card addSubview:b];
            cy += 44;
        }
        NSString *problem = [button isEqualToString:@"test"] ? _testError : [button isEqualToString:@"download-model"] ? _modelError : nil;
        if (problem.length) {
            NSTextField *e = SetupWrap(problem, Sans(12.5, NSFontWeightRegular), RGB(0.78, 0.25, 0.2), iw);
            e.maximumNumberOfLines = 4;
            e.frame = NSMakeRect(20, cy, iw, MIN(e.frame.size.height, 70)); [card addSubview:e];
            cy += e.frame.size.height + 8;
        }
    }
    if ([it[@"command"] length]) {
        NSTextField *how = Text(button.length ? @"Or paste this into Terminal:" : @"Paste this into Terminal and press Return:",
                                Sans(12.5, NSFontWeightMedium), Ink());
        how.frame = NSMakeRect(20, cy, iw, 17); [card addSubview:how];
        cy += 22;
        NSFont *mono = [NSFont monospacedSystemFontOfSize:12 weight:NSFontWeightRegular];
        NSTextField *cmd = SetupWrap(it[@"command"], mono, Ink(), iw - 100);
        cmd.selectable = YES;
        FlippedView *box = [FlippedView new];
        box.fill = Paper(); box.border = CardEdge(); box.radius = 10;
        box.frame = NSMakeRect(20, cy, iw, cmd.frame.size.height + 20);
        [cmd setFrameOrigin:NSMakePoint(12, 10)]; [box addSubview:cmd];
        BOOL copied = [_copied isEqualToString:it[@"id"]];
        __weak typeof(self) weakCopy = self;
        BlockButton *copy = [BlockButton withTitle:copied ? @" Copied" : @" Copy" image:Symbol(copied ? @"checkmark" : @"doc.on.doc", 12, Ink())
                                           handler:^(BlockButton *b) { [weakCopy copyCommand:b.identifier]; }];
        copy.identifier = it[@"id"];
        copy.font = Sans(12.5, NSFontWeightBold);
        copy.frame = NSMakeRect(iw - 84, 8, 76, 22); [box addSubview:copy];
        [card addSubview:box];
        cy += box.frame.size.height + 10;
        NSTextField *tip = SetupWrap(@"Open Terminal with Cmd + Space, type Terminal, press Return. Paste with Cmd + V. "
                                     @"This page ticks the step off by itself when it's done.", Sans(12, NSFontWeightRegular), Faint(), iw);
        [tip setFrameOrigin:NSMakePoint(20, cy)]; [card addSubview:tip];
        cy += tip.frame.size.height + 4;
    }
    cy += 12;
    card.frame = NSMakeRect(x, y, w, cy);
    return y + cy;
}

- (void)copyCommand:(NSString *)ident {
    NSMutableDictionary *f = [_facts mutableCopy]; f[@"tested"] = @(_tested);
    for (NSDictionary *it in BoloSetupSteps([[self kind] isEqualToString:@"notes"] ? @"notes" : @"speech", _engine, f))
        if ([it[@"id"] isEqualToString:ident] && [it[@"command"] length]) {
            [NSPasteboard.generalPasteboard clearContents];
            [NSPasteboard.generalPasteboard setString:it[@"command"] forType:NSPasteboardTypeString];
        }
    _copied = ident;
    [self build];
}

- (void)enginePicked:(NSSegmentedControl *)seg {
    NSArray *ids = @[@"claude", @"codex", @"ollama", @"none"];
    _engine = ids[(NSUInteger)MAX(0, seg.selectedSegment)];
    _tested = NO; _testError = nil; _copied = nil;
    if (![_engine isEqualToString:@"none"]) [_actions hubSetSetting:@"aiEngine" value:_engine];
    [self build];
}

- (void)itemButton:(NSButton *)b {
    NSString *what = b.identifier;
    if ([what isEqualToString:@"open-ollama"]) {
        [NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:@"https://ollama.com/download"]];
    } else if ([what isEqualToString:@"test"]) {
        _testing = YES; _testError = nil;
        [self build];
        __weak typeof(self) weakSelf = self;
        [_actions hubTestAIEngine:^(NSString *error) {
            typeof(self) me = weakSelf;
            if (!me) return;
            me->_testing = NO; me->_tested = !error; me->_testError = error;
            [me build];
        }];
    } else if ([what isEqualToString:@"download-model"]) {
        NSString *path = _facts[@"modelPath"];
        if (!path.length) return;
        NSMutableDictionary *dl = [BoloSpeechModelDownload() mutableCopy];
        dl[@"makes"] = path.lastPathComponent;
        _modelProgress = 0; _modelError = nil;
        [self build];
        __weak typeof(self) weakSelf = self;
        BoloDownloadFiles(path.stringByDeletingLastPathComponent, @[dl], ^(double f) {
            typeof(self) me = weakSelf;
            if (!me) return;
            me->_modelProgress = MIN(f, 0.999);
            me->_modelBar.doubleValue = f;
        }, ^(NSString *error) {
            typeof(self) me = weakSelf;
            if (!me) return;
            me->_modelProgress = error ? -1 : 1;
            me->_modelError = error;
            [me refreshFacts];
            [me build];
        });
    }
}

static NSTextField *SetupField(NSString *value, NSString *placeholder) {
    NSTextField *f = [NSTextField textFieldWithString:value ?: @""];
    f.placeholderString = placeholder;
    f.font = Sans(14, NSFontWeightRegular);
    f.bezelStyle = NSTextFieldRoundedBezel;
    return f;
}

static CGFloat SetupLabel(NSView *root, NSString *s, CGFloat x, CGFloat y, CGFloat w) {
    NSTextField *t = Text(s, Sans(14, NSFontWeightBold), Ink());
    t.frame = NSMakeRect(x, y, w, 19); [root addSubview:t];
    return y + 26;
}

- (void)buildAboutIn:(NSView *)root x:(CGFloat)x y:(CGFloat)y w:(CGFloat)w {
    NSDictionary *st = [_actions hubSettings];
    y = SetupLabel(root, @"Your name", x, y, w);
    _name = SetupField(st[@"userName"], @"What the coach should call you");
    _name.frame = NSMakeRect(x, y, w, 30); [root addSubview:_name];
    y += 46;

    y = SetupLabel(root, @"What best describes you?", x, y, w);
    NSString *role = st[@"userRole"] ?: @"";
    BOOL known = NO;
    for (NSArray *r in SetupRoles()) if ([r[1] length] && [r[1] isEqualToString:role]) known = YES;
    _roles = [NSMutableArray array];
    CGFloat rx = x;
    for (NSArray *r in SetupRoles()) {
        NSButton *b = [NSButton radioButtonWithTitle:r[0] target:self action:@selector(rolePicked:)];
        b.font = Sans(14, NSFontWeightRegular);
        [b sizeToFit];
        b.frame = NSMakeRect(rx, y, b.frame.size.width, 22);
        BOOL other = ![r[1] length];
        b.state = (other ? (!known && role.length) : [r[1] isEqualToString:role]) ? NSControlStateValueOn : NSControlStateValueOff;
        [root addSubview:b];
        [_roles addObject:b];
        rx += b.frame.size.width + 22;
    }
    y += 32;
    _other = SetupField(known ? @"" : role, @"If Other, tell us what you do, for example: product manager");
    _other.frame = NSMakeRect(x, y, w, 30); _other.delegate = self;
    [root addSubview:_other];
    y += 46;

    y = SetupLabel(root, @"The language you speak in", x, y, w);
    _language = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(x, y, 320, 28) pullsDown:NO];
    _language.font = Sans(14, NSFontWeightRegular);
    for (NSArray *o in SetupLanguages()) { [_language addItemWithTitle:o[0]]; _language.lastItem.representedObject = o[1]; }
    NSString *lang = st[@"language"] ?: @"en";
    for (NSMenuItem *it in _language.itemArray) if ([it.representedObject isEqual:lang]) [_language selectItem:it];
    [root addSubview:_language];
    y += 44;

    y = SetupLabel(root, @"What do you want to get better at? (optional)", x, y, w);
    _goals = SetupField(st[@"userGoals"], @"For example: running meetings, getting to the point, pitching clients");
    _goals.frame = NSMakeRect(x, y, w, 30); [root addSubview:_goals];
    y += 46;

    NSString *note = BoloLearnedNote();
    if (note.length) {
        y = SetupLabel(root, @"What Bolo has learned about you", x, y, w);
        NSScrollView *sv = [[NSScrollView alloc] initWithFrame:NSMakeRect(x, y, w, 84)];
        sv.hasVerticalScroller = YES; sv.borderType = NSBezelBorder;
        _learned = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, w, 84)];
        _learned.font = Sans(13, NSFontWeightRegular); _learned.string = note;
        _learned.textContainerInset = NSMakeSize(6, 6);
        sv.documentView = _learned;
        [root addSubview:sv];
        y += 90;
        NSTextField *hint = Text(@"Updated after each coached meeting. Fix anything that's wrong, or clear it to start over.", Sans(12, NSFontWeightRegular), Muted());
        hint.frame = NSMakeRect(x, y, w, 16); [root addSubview:hint];
        y += 24;
    } else if (_editing) {
        NSTextField *hint = Text(@"After your first coached meeting, what Bolo learns about you shows up here.", Sans(12.5, NSFontWeightRegular), Muted());
        hint.frame = NSMakeRect(x, y, w, 17); [root addSubview:hint];
        y += 28;
    }

    _error = Text(@"", Sans(13, NSFontWeightSemibold), WarnInk());
    _error.frame = NSMakeRect(x, y, w - 170, 18); [root addSubview:_error];
    PrimaryButton *go = Primary(_editing ? @"Save" : @"Continue", self, @selector(saveAbout));
    go.keyEquivalent = @"\r";
    CGFloat gw = PrimaryWidth(go);
    go.frame = NSMakeRect(x + w - gw, MAX(y, 700 - 48 - 40), gw, 40);
    [root addSubview:go];
}

- (void)rolePicked:(NSButton *)b {
    for (NSButton *r in _roles) if (r != b) r.state = NSControlStateValueOff;
    if (b == _roles.lastObject) [_window makeFirstResponder:_other];
    _error.stringValue = @"";
}

// Typing in the Other box means Other.
- (void)controlTextDidChange:(NSNotification *)n {
    if (n.object != _other || !_other.stringValue.length) return;
    _roles.lastObject.state = NSControlStateValueOn;
    for (NSButton *r in _roles) if (r != _roles.lastObject) r.state = NSControlStateValueOff;
}

- (void)saveAbout {
    NSString *name = [_name.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSString *role = nil;
    for (NSUInteger i = 0; i < _roles.count; i++)
        if (_roles[i].state == NSControlStateValueOn) role = [SetupRoles()[i][1] length] ? SetupRoles()[i][1] : _other.stringValue;
    role = [role stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!name.length) { _error.stringValue = @"Add the name the coach should use."; [_window makeFirstResponder:_name]; return; }
    if (!role.length) {
        _error.stringValue = _roles.lastObject.state == NSControlStateValueOn ? @"Tell us what you do." : @"Pick what describes you.";
        return;
    }
    [_actions hubSetSetting:@"userName" value:name];
    [_actions hubSetSetting:@"userRole" value:role];
    [_actions hubSetSetting:@"userGoals" value:[_goals.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]];
    [_actions hubSetSetting:@"language" value:_language.selectedItem.representedObject ?: @"en"];
    if (_learned) BoloSetLearnedNote(_learned.string);
    if (_editing) { [_window close]; return; }
    [self nextStep];
}

- (NSString *)permissionState {
    NSMutableString *s = [NSMutableString string];
    for (NSArray *p in SetupPermissions()) [s appendString:BoloPermissionGranted(p[0]) ? @"1" : @"0"];
    return s;
}

- (void)buildPermissionsIn:(NSView *)root x:(CGFloat)x y:(CGFloat)y w:(CGFloat)w {
    _shownState = [self permissionState];
    BOOL all = YES;
    for (NSArray *p in SetupPermissions()) {
        BOOL ok = BoloPermissionGranted(p[0]);
        all = all && ok;
        FlippedView *card = [FlippedView new];
        card.fill = ok ? GoodTint() : Card(); card.border = CardEdge(); card.radius = 16;
        card.frame = NSMakeRect(x, y, w, 84);
        [root addSubview:card];
        // The whole card is a way into the matching page in Privacy & Security, allowed or not.
        __weak typeof(self) weakSelf = self;
        BlockButton *whole = [BlockButton withTitle:@"" image:nil handler:^(BlockButton *b) { [weakSelf openPermission:b.identifier]; }];
        whole.identifier = p[0];
        whole.frame = card.bounds;
        whole.toolTip = [NSString stringWithFormat:@"Open %@ in System Settings", p[0]];
        [card addSubview:whole];
        NSImageView *iv = [NSImageView imageViewWithImage:Symbol(p[3], 18, ok ? GoodInk() : Ink()) ?: [NSImage new]];
        iv.frame = NSMakeRect(18, 18, 24, 24); [card addSubview:iv];
        NSTextField *n = Text(p[0], Sans(15, NSFontWeightBold), Ink());
        n.frame = NSMakeRect(54, 16, w - 54 - 150, 20); [card addSubview:n];
        NSTextField *why = [NSTextField wrappingLabelWithString:p[2]];
        why.font = Sans(13, NSFontWeightRegular); why.textColor = Muted();
        why.frame = NSMakeRect(54, 39, w - 54 - 150, 36); [card addSubview:why];
        if (ok) {
            NSImageView *tick = [NSImageView imageViewWithImage:Symbol(@"checkmark.circle.fill", 16, GoodInk()) ?: [NSImage new]];
            tick.frame = NSMakeRect(w - 104, 24, 20, 20); [card addSubview:tick];
            NSTextField *done = Text(@"Allowed", Sans(14, NSFontWeightBold), GoodInk());
            done.frame = NSMakeRect(w - 80, 25, 70, 19); [card addSubview:done];
            NSTextField *open = Text(@"Settings \u203a", Sans(12, NSFontWeightMedium), Muted());
            open.frame = NSMakeRect(w - 80, 45, 70, 16); [card addSubview:open];
        } else {
            PrimaryButton *b = Primary(@"Allow", self, @selector(allowPressed:));
            b.identifier = p[0];
            CGFloat bw = MAX(96, PrimaryWidth(b));
            b.frame = NSMakeRect(w - 18 - bw, 22, bw, 36);
            [card addSubview:b];
        }
        y += 96;
    }
    y += 6;
    NSString *tip = all ? @"All set. Hold your dictation key and start talking."
                        : @"If macOS says \"Quit & Reopen\", click it. Bolo comes straight back to this screen. "
                          @"If Bolo is already switched on but this still says Allow, switch it off and on again.";
    tip = [tip stringByAppendingString:@"\n\nBolo sends anonymous usage counts so its maker knows how many people use it. Never your words, audio or details. You can switch this off in Settings."];
    NSTextField *tipField = [NSTextField wrappingLabelWithString:tip];
    tipField.font = Sans(13, NSFontWeightRegular); tipField.textColor = Muted();
    // Wraps short of the bottom button so the two never overlap.
    tipField.frame = NSMakeRect(x, y, w - 190, TextHeight(tip, tipField.font, w - 190) + 4);
    [root addSubview:tipField];

    PrimaryButton *done = all ? Primary(@"Next", self, @selector(nextStep)) : Secondary(@"Do this later", self, @selector(nextStep));
    CGFloat dw = PrimaryWidth(done);
    done.frame = NSMakeRect(x + w - dw, 700 - 48 - 40, dw, 40);
    [root addSubview:done];
    if (getenv("BOLO_UI_PREVIEW")) return;
    // Ticks turn green as soon as each switch is flipped in System Settings.
    __weak typeof(self) weakSelf = self;
    _poll = [NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(NSTimer *tm) {
        typeof(self) me = weakSelf;
        if (!me) { [tm invalidate]; return; }
        if (![[me permissionState] isEqualToString:me->_shownState ?: @""]) [me build];
    }];
}

- (void)allowPressed:(NSButton *)b { [self openPermission:b.identifier]; }

// Takes you to the switch for this permission. macOS only lists Bolo on some of these pages once Bolo has
// asked for it, so the first time it asks (which also shows macOS's own prompt) and then opens the page.
- (void)openPermission:(NSString *)name {
    NSArray *perm = nil;
    for (NSArray *p in SetupPermissions()) if ([p[0] isEqualToString:name]) perm = p;
    if (!perm) return;
    BOOL granted = BoloPermissionGranted(name);
    BOOL first = ![_asked containsObject:name];
    [_asked addObject:name];
    if ([name isEqualToString:@"Microphone"] && [AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeAudio] == AVAuthorizationStatusNotDetermined) {
        // macOS's own Allow prompt is the one-click way for the microphone; no Settings page needed.
        [AVCaptureDevice requestAccessForMediaType:AVMediaTypeAudio completionHandler:^(__unused BOOL ok) {}];
        return;
    }
    if (first && !granted) {
        if ([name isEqualToString:@"Accessibility"]) AXIsProcessTrustedWithOptions((__bridge CFDictionaryRef)@{(__bridge NSString *)kAXTrustedCheckOptionPrompt: @YES});
        else if ([name isEqualToString:@"Input Monitoring"]) CGRequestListenEventAccess();
        else if ([name hasPrefix:@"Screen"]) CGRequestScreenCaptureAccess();
    }
    BoloOpenPrivacyPane(perm[1]);
}


static NSString *SetupMB(double bytes) { return [NSString stringWithFormat:@"%.0f MB", bytes / 1e6]; }

- (void)buildVoicesIn:(NSView *)root x:(CGFloat)x y:(CGFloat)y w:(CGFloat)w {
    double total = 0;
    for (NSDictionary *d in BoloVoiceSplitDownloads()) total += [d[@"bytes"] doubleValue];
    BOOL running = _voiceProgress >= 0 && !_voiceDone && !_voiceError;
    FlippedView *card = [FlippedView new];
    card.fill = _voiceDone ? GoodTint() : Card(); card.border = CardEdge(); card.radius = 16;
    CGFloat ch = running ? 132 : 104;
    card.frame = NSMakeRect(x, y, w, ch);
    [root addSubview:card];
    NSImageView *iv = [NSImageView imageViewWithImage:Symbol(@"person.2.wave.2", 18, _voiceDone ? GoodInk() : Ink()) ?: [NSImage new]];
    iv.frame = NSMakeRect(18, 18, 26, 24); [card addSubview:iv];
    NSTextField *n = Text(@"Voice splitter", Sans(15, NSFontWeightBold), Ink());
    n.frame = NSMakeRect(54, 16, w - 54 - 170, 20); [card addSubview:n];
    NSString *about = [NSString stringWithFormat:@"A free speech toolkit (sherpa-onnx) and two small models, about %@ from GitHub, downloaded once. "
                       @"It runs on this Mac, so call audio still never leaves it.", SetupMB(total)];
    NSTextField *why = [NSTextField wrappingLabelWithString:about];
    why.font = Sans(13, NSFontWeightRegular); why.textColor = Muted();
    why.frame = NSMakeRect(54, 39, w - 54 - 170, TextHeight(about, why.font, w - 54 - 170) + 4);
    [card addSubview:why];
    if (_voiceDone) {
        NSImageView *tick = [NSImageView imageViewWithImage:Symbol(@"checkmark.circle.fill", 16, GoodInk()) ?: [NSImage new]];
        tick.frame = NSMakeRect(w - 104, 30, 20, 20); [card addSubview:tick];
        NSTextField *ready = Text(@"Ready", Sans(14, NSFontWeightBold), GoodInk());
        ready.frame = NSMakeRect(w - 80, 31, 70, 19); [card addSubview:ready];
    } else if (!running) {
        PrimaryButton *b = Primary(_voiceError ? @"Try again" : @"Download", self, @selector(downloadVoices));
        CGFloat bw = MAX(110, PrimaryWidth(b));
        b.frame = NSMakeRect(w - 18 - bw, 22, bw, 36);
        [card addSubview:b];
    }
    _voiceBar = nil; _voiceStatus = nil;
    if (running) {
        _voiceBar = [NSProgressIndicator new];
        _voiceBar.style = NSProgressIndicatorStyleBar; _voiceBar.indeterminate = NO;
        _voiceBar.minValue = 0; _voiceBar.maxValue = 1; _voiceBar.doubleValue = _voiceProgress;
        _voiceBar.frame = NSMakeRect(54, 100, w - 54 - 18, 12);
        [card addSubview:_voiceBar];
        _voiceStatus = Text(@"", Sans(12.5, NSFontWeightMedium), Muted());
        _voiceStatus.frame = NSMakeRect(w - 170, 26, 152, 18);
        _voiceStatus.alignment = NSTextAlignmentRight;
        [card addSubview:_voiceStatus];
        [self showVoiceProgress:_voiceProgress];
    }
    y += ch + 14;
    NSString *tip = _voiceDone ? @"Done. Your next meeting's notes will say who said what, and you can name each voice by clicking it."
                  : _voiceError ?: running ? @"You can keep going while this downloads. Bolo finishes it in the background."
                  : @"Skip it and notes still work, with everyone else on the call under \u201cOthers\u201d. You can add this later from the handover guide on GitHub.";
    NSTextField *tipField = [NSTextField wrappingLabelWithString:tip];
    tipField.font = Sans(13, NSFontWeightRegular); tipField.textColor = _voiceError ? RGB(0.78, 0.25, 0.2) : Muted();
    tipField.frame = NSMakeRect(x, y, w, TextHeight(tip, tipField.font, w) + 4);
    [root addSubview:tipField];
    PrimaryButton *done = _voiceDone ? Primary(@"Start using Bolo", self, @selector(finish))
                        : Secondary(running ? @"Start using Bolo" : @"Skip for now", self, @selector(finish));
    CGFloat dw = PrimaryWidth(done);
    done.frame = NSMakeRect(x + w - dw, 700 - 48 - 40, dw, 40);
    [root addSubview:done];
}

- (void)showVoiceProgress:(double)f {
    double total = 0;
    for (NSDictionary *d in BoloVoiceSplitDownloads()) total += [d[@"bytes"] doubleValue];
    _voiceBar.doubleValue = f;
    _voiceStatus.stringValue = [NSString stringWithFormat:@"%.0f of %@", f * total / 1e6, SetupMB(total)];
}

- (void)downloadVoices {
    _voiceProgress = 0; _voiceError = nil;
    [self build];
    __weak typeof(self) weakSelf = self;
    BoloInstallVoiceSplit(nil, nil, ^(double f) {
        typeof(self) me = weakSelf;
        if (!me) return;
        me->_voiceProgress = f;
        [me showVoiceProgress:f];
    }, ^(NSString *error) {
        typeof(self) me = weakSelf;
        if (!me) return;
        me->_voiceError = error;
        me->_voiceDone = !error;
        if (me->_window.isVisible && [[me kind] isEqualToString:@"voices"]) [me build];
    });
}

- (void)finish {
    [_actions hubSetSetting:@"onboarded" value:@YES];
    [_window close];
    [_actions hubOpenWindow];
}

@end
