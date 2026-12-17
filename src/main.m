// Bolo: hold a key, speak, let go, and the text lands at the cursor.
// Transcription runs on this Mac through whisper.cpp. Meeting notes ask first.
#import <Cocoa/Cocoa.h>
#import <AVFoundation/AVFoundation.h>
#import <ApplicationServices/ApplicationServices.h>
#import <Carbon/Carbon.h>
#import <CoreAudio/CoreAudio.h>
#import <CoreMedia/CoreMedia.h>
#import <QuartzCore/QuartzCore.h>
#import <ScreenCaptureKit/ScreenCaptureKit.h>
#import <UserNotifications/UserNotifications.h>
#import "BoloCore.h"
#import "Hub.h"

// Marks keystrokes Bolo itself posts, so its own key listener lets them through.
static const int64_t kBoloEventMarker = 0xB010;
static const double kRate = 16000;

typedef void (^SampleSink)(const float *samples, NSUInteger count, double hostTime);

#pragma mark - Microphone

// One shared microphone stream. Dictation and meeting notes can both listen at once.
@interface AudioIn : NSObject
+ (instancetype)shared;
- (NSString *)addSink:(SampleSink)sink forKey:(NSString *)key;   // returns an error message or nil
- (void)removeSinkForKey:(NSString *)key;
- (void)reconnect;
@end

static void SetNotesStage(NSString *dir, NSString *_Nullable stage);

@implementation AudioIn {
    AVAudioEngine *_engine;
    AVAudioConverter *_converter;
    AVAudioFormat *_outFormat;
    NSMutableDictionary<NSString *, SampleSink> *_sinks;
    BOOL _running;
}

+ (instancetype)shared {
    static AudioIn *s; static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [AudioIn new]; });
    return s;
}

- (instancetype)init {
    if ((self = [super init])) {
        _sinks = [NSMutableDictionary dictionary];
        _outFormat = [[AVAudioFormat alloc] initWithCommonFormat:AVAudioPCMFormatFloat32 sampleRate:kRate channels:1 interleaved:NO];
    }
    return self;
}

- (NSString *)startEngine {
    _engine = [AVAudioEngine new];
    AVAudioInputNode *input = _engine.inputNode;
    AVAudioFormat *inFmt = [input outputFormatForBus:0];
    if (inFmt.sampleRate <= 0 || inFmt.channelCount == 0) return @"No microphone found";
    _converter = [[AVAudioConverter alloc] initFromFormat:inFmt toFormat:_outFormat];
    __weak typeof(self) weakSelf = self;
    [input installTapOnBus:0 bufferSize:1024 format:inFmt block:^(AVAudioPCMBuffer *buf, __unused AVAudioTime *when) {
        [weakSelf deliver:buf];
    }];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(configChanged:)
                                                 name:AVAudioEngineConfigurationChangeNotification object:_engine];
    NSError *err = nil;
    [_engine prepare];
    if (![_engine startAndReturnError:&err]) {
        [input removeTapOnBus:0];
        return [NSString stringWithFormat:@"Microphone would not start: %@", err.localizedDescription];
    }
    _running = YES;
    return nil;
}

- (void)stopEngine {
    if (!_running) return;
    [[NSNotificationCenter defaultCenter] removeObserver:self name:AVAudioEngineConfigurationChangeNotification object:_engine];
    [_engine.inputNode removeTapOnBus:0];
    [_engine stop];
    _engine = nil;
    _running = NO;
}

// Headphones plugged in or the default mic changed: rebuild on the new device.
- (void)configChanged:(NSNotification *)n { [self reconnect]; }

- (void)reconnect {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self->_running) return;
        [self stopEngine];
        [self startEngine];
    });
}

- (void)deliver:(AVAudioPCMBuffer *)buf {
    AVAudioFrameCount cap = (AVAudioFrameCount)(buf.frameLength * kRate / buf.format.sampleRate) + 64;
    AVAudioPCMBuffer *out = [[AVAudioPCMBuffer alloc] initWithPCMFormat:_outFormat frameCapacity:cap];
    __block BOOL given = NO;
    NSError *err = nil;
    [_converter convertToBuffer:out error:&err withInputFromBlock:^AVAudioBuffer *(__unused AVAudioPacketCount n, AVAudioConverterInputStatus *st) {
        if (given) { *st = AVAudioConverterInputStatus_NoDataNow; return nil; }
        given = YES; *st = AVAudioConverterInputStatus_HaveData; return buf;
    }];
    if (err || out.frameLength == 0) return;
    NSArray<SampleSink> *sinks;
    @synchronized (_sinks) { sinks = _sinks.allValues; }
    double t = CACurrentMediaTime();
    for (SampleSink s in sinks) s(out.floatChannelData[0], out.frameLength, t);
}

- (NSString *)addSink:(SampleSink)sink forKey:(NSString *)key {
    @synchronized (_sinks) { _sinks[key] = [sink copy]; }
    if (!_running) {
        NSString *err = [self startEngine];
        if (err) { @synchronized (_sinks) { [_sinks removeObjectForKey:key]; } return err; }
    }
    return nil;
}

- (void)removeSinkForKey:(NSString *)key {
    NSUInteger left;
    @synchronized (_sinks) { [_sinks removeObjectForKey:key]; left = _sinks.count; }
    if (!left) [self stopEngine];
}

@end

#pragma mark - Streaming WAV writer (meetings can run for hours, so audio goes straight to disk)

@interface WavStream : NSObject
@property (nonatomic, readonly) NSString *path;
@property (atomic) double firstHostTime;
@property (atomic) uint64_t frames;
- (instancetype)initWithPath:(NSString *)path;
- (void)append:(const float *)samples count:(NSUInteger)count hostTime:(double)t;
- (void)close;
@end

@implementation WavStream {
    NSFileHandle *_fh;
    dispatch_queue_t _q;
}

- (instancetype)initWithPath:(NSString *)path {
    if ((self = [super init])) {
        _path = path;
        _q = dispatch_queue_create("bolo.wav", DISPATCH_QUEUE_SERIAL);
        uint8_t header[44] = {0};
        [[NSData dataWithBytes:header length:44] writeToFile:path atomically:NO];
        _fh = [NSFileHandle fileHandleForWritingAtPath:path];
        [_fh seekToEndOfFile];
        _firstHostTime = -1;
    }
    return self;
}

- (void)append:(const float *)samples count:(NSUInteger)count hostTime:(double)t {
    if (self.firstHostTime < 0) self.firstHostTime = t;
    NSMutableData *pcm = [NSMutableData dataWithLength:count * 2];
    int16_t *p = pcm.mutableBytes;
    for (NSUInteger i = 0; i < count; i++) {
        float s = fmaxf(-1.f, fminf(1.f, samples[i]));
        p[i] = (int16_t)(s < 0 ? s * 32768.f : s * 32767.f);
    }
    self.frames += count;
    dispatch_async(_q, ^{ @try { [self->_fh writeData:pcm]; } @catch (__unused NSException *e) {} });
}

- (void)close {
    dispatch_sync(_q, ^{
        uint32_t dataBytes = (uint32_t)(self.frames * 2);
        NSMutableData *h = [NSMutableData data];
        uint32_t v32; uint16_t v16;
        [h appendBytes:"RIFF" length:4]; v32 = 36 + dataBytes; [h appendBytes:&v32 length:4];
        [h appendBytes:"WAVEfmt " length:8]; v32 = 16; [h appendBytes:&v32 length:4];
        v16 = 1; [h appendBytes:&v16 length:2]; [h appendBytes:&v16 length:2];
        v32 = (uint32_t)kRate; [h appendBytes:&v32 length:4]; v32 = (uint32_t)kRate * 2; [h appendBytes:&v32 length:4];
        v16 = 2; [h appendBytes:&v16 length:2]; v16 = 16; [h appendBytes:&v16 length:2];
        [h appendBytes:"data" length:4]; [h appendBytes:&dataBytes length:4];
        [self->_fh seekToFileOffset:0];
        [self->_fh writeData:h];
        [self->_fh closeFile];
    });
}

@end

#pragma mark - Computer audio (the other people on a call)

@interface SystemAudio : NSObject <SCStreamOutput, SCStreamDelegate>
@property (nonatomic, copy) SampleSink sink;
- (void)startWithCompletion:(void (^)(NSString *_Nullable error))done;
- (void)stop;
@end

@implementation SystemAudio {
    SCStream *_stream;
    dispatch_queue_t _q;
}

- (void)startWithCompletion:(void (^)(NSString *))done {
    _q = dispatch_queue_create("bolo.systemaudio", DISPATCH_QUEUE_SERIAL);
    [SCShareableContent getShareableContentWithCompletionHandler:^(SCShareableContent *content, NSError *error) {
        if (error || !content.displays.count) {
            dispatch_async(dispatch_get_main_queue(), ^{
                done(error ? error.localizedDescription : @"No display to attach audio capture to");
            });
            return;
        }
        SCContentFilter *filter = [[SCContentFilter alloc] initWithDisplay:content.displays.firstObject excludingWindows:@[]];
        SCStreamConfiguration *cfg = [SCStreamConfiguration new];
        cfg.capturesAudio = YES;
        cfg.sampleRate = (NSInteger)kRate;
        cfg.channelCount = 1;
        cfg.excludesCurrentProcessAudio = YES;
        // Video is required by the API but unused, so keep it tiny and slow.
        cfg.width = 2; cfg.height = 2;
        cfg.minimumFrameInterval = CMTimeMake(1, 1);
        self->_stream = [[SCStream alloc] initWithFilter:filter configuration:cfg delegate:self];
        NSError *addErr = nil;
        [self->_stream addStreamOutput:self type:SCStreamOutputTypeAudio sampleHandlerQueue:self->_q error:&addErr];
        if (addErr) { dispatch_async(dispatch_get_main_queue(), ^{ done(addErr.localizedDescription); }); return; }
        [self->_stream startCaptureWithCompletionHandler:^(NSError *startErr) {
            dispatch_async(dispatch_get_main_queue(), ^{ done(startErr ? startErr.localizedDescription : nil); });
        }];
    }];
}

- (void)stop {
    if (_stream) [_stream stopCaptureWithCompletionHandler:^(__unused NSError *e) {}];
    _stream = nil;
}

- (void)stream:(SCStream *)stream didOutputSampleBuffer:(CMSampleBufferRef)sb ofType:(SCStreamOutputType)type {
    if (type != SCStreamOutputTypeAudio || !self.sink || !CMSampleBufferIsValid(sb)) return;
    CMFormatDescriptionRef fd = CMSampleBufferGetFormatDescription(sb);
    const AudioStreamBasicDescription *asbd = fd ? CMAudioFormatDescriptionGetStreamBasicDescription(fd) : NULL;
    if (!asbd || !(asbd->mFormatFlags & kAudioFormatFlagIsFloat) || asbd->mBitsPerChannel != 32) return;
    size_t needed = 0;
    CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(sb, &needed, NULL, 0, NULL, NULL, 0, NULL);
    if (!needed) return;
    AudioBufferList *abl = malloc(needed);
    CMBlockBufferRef block = NULL;
    OSStatus st = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(sb, NULL, abl, needed, NULL, NULL,
                                                                          kCMSampleBufferFlag_AudioBufferList_Assure16ByteAlignment, &block);
    if (st == noErr && abl->mNumberBuffers > 0) {
        const float *src = abl->mBuffers[0].mData;
        UInt32 ch = (asbd->mFormatFlags & kAudioFormatFlagIsNonInterleaved) ? 1 : MAX(1u, asbd->mChannelsPerFrame);
        NSUInteger frames = abl->mBuffers[0].mDataByteSize / sizeof(float) / ch;
        double rate = asbd->mSampleRate;
        NSUInteger outCount = (NSUInteger)(frames * kRate / rate);
        float *mono = malloc(MAX(outCount, 1u) * sizeof(float));
        for (NSUInteger i = 0; i < outCount; i++) {
            NSUInteger j = MIN(frames - 1, (NSUInteger)(i * rate / kRate));
            mono[i] = src[j * ch];
        }
        if (outCount) self.sink(mono, outCount, CACurrentMediaTime());
        free(mono);
    }
    if (block) CFRelease(block);
    free(abl);
}

- (void)stream:(SCStream *)stream didStopWithError:(NSError *)error {
    NSLog(@"Bolo: computer audio capture stopped: %@", error);
}

@end

#pragma mark - Floating panels

@interface BoloPanel : NSPanel
@end
@implementation BoloPanel
- (BOOL)canBecomeKeyWindow { return YES; }
@end

// Cue cards over other apps use the window's card look: white (charcoal at night), rounded, no glass.
@interface CardSurface : NSView
@end
@implementation CardSurface
- (void)drawRect:(NSRect)r {
    NSBezierPath *p = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, 0.5, 0.5) xRadius:20 yRadius:20];
    [BoloCardFill() setFill];
    [p fill];
    [BoloDynamic([NSColor colorWithWhite:0 alpha:0.07], [NSColor colorWithWhite:1 alpha:0.10]) setStroke];
    p.lineWidth = 1;
    [p stroke];
}
@end

// Pill buttons on a cue card: the first choice in the accent colour, the rest quiet.
@interface CueButton : NSButton
@property (nonatomic) BOOL primary;
@end
@implementation CueButton
- (void)drawRect:(NSRect)r {
    NSRect b = self.bounds;
    CGFloat a = self.isHighlighted ? 0.8 : 1;
    [(self.primary ? BoloAccent(a) : [BoloTrack() colorWithAlphaComponent:a]) setFill];
    [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(b, 0.5, 0.5) xRadius:b.size.height / 2 yRadius:b.size.height / 2] fill];
    NSDictionary *at = @{NSFontAttributeName: BoloSansFont(13, self.primary ? NSFontWeightBold : NSFontWeightSemibold),
                         NSForegroundColorAttributeName: self.primary ? BoloOnAccent() : BoloInk()};
    NSSize ts = [self.title sizeWithAttributes:at];
    [self.title drawAtPoint:NSMakePoint(round((b.size.width - ts.width) / 2), round((b.size.height - ts.height) / 2)) withAttributes:at];
}
- (CGFloat)fitWidth {
    return ceil([self.title sizeWithAttributes:@{NSFontAttributeName: BoloSansFont(13, NSFontWeightBold)}].width) + 32;
}
@end

static NSTextField *CueText(NSString *s, NSFont *font, NSColor *color) {
    NSTextField *t = [NSTextField wrappingLabelWithString:s ?: @""];
    t.font = font; t.textColor = color; t.selectable = NO;
    return t;
}

static NSPanel *MakePanel(NSRect frame) {
    BoloPanel *p = [[BoloPanel alloc] initWithContentRect:frame
                                                styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
                                                  backing:NSBackingStoreBuffered defer:NO];
    BoloCapturePrivacy(p);
    p.level = NSStatusWindowLevel;
    p.opaque = NO;
    p.backgroundColor = NSColor.clearColor;
    p.hasShadow = YES;
    p.hidesOnDeactivate = NO;
    p.becomesKeyOnlyIfNeeded = YES;
    p.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorFullScreenAuxiliary;
    p.contentView = [[CardSurface alloc] initWithFrame:NSMakeRect(0, 0, frame.size.width, frame.size.height)];
    return p;
}

// The pill at the bottom of the screen. While you talk, a live waveform beside the mic
// shows Bolo is hearing you; it rises and falls with your voice.
typedef NS_ENUM(int, PillMode) { PillListening, PillHandsFree, PillWorking, PillMessage };

static const CGFloat kPillH = 48;
enum { kBars = 9 };

static NSImage *TintedSymbol(NSString *name, CGFloat size, NSColor *color) {
    NSImageSymbolConfiguration *cfg = [NSImageSymbolConfiguration configurationWithPointSize:size weight:NSFontWeightSemibold];
    NSImage *s = [[NSImage imageWithSystemSymbolName:name accessibilityDescription:nil] imageWithSymbolConfiguration:cfg];
    if (!s) return nil;
    return [NSImage imageWithSize:s.size flipped:NO drawingHandler:^BOOL(NSRect r) {
        [s drawInRect:r];
        [color set];
        NSRectFillUsingOperation(r, NSCompositingOperationSourceAtop);
        return YES;
    }];
}

static NSColor *PillNavy(void) {
    return BoloDynamic([NSColor colorWithSRGBRed:0.059 green:0.106 blue:0.176 alpha:0.98], [NSColor colorWithSRGBRed:0.078 green:0.086 blue:0.098 alpha:0.98]);
}
static NSColor *PillBlue(void) { return [NSColor colorWithSRGBRed:0.184 green:0.420 blue:1.0 alpha:1]; }

@interface PillView : NSView
@property (nonatomic) PillMode mode;
@property (nonatomic) float level;
@property (nonatomic, copy) NSString *text;
@property (nonatomic, copy) NSString *hint;      // hands-free: how to stop
@property (nonatomic) double startedAt;          // CACurrentMediaTime when listening began; 0 hides the clock
- (void)tick:(double)dt;
- (CGFloat)preferredWidth;
- (void)setPhase:(double)phase shownLevel:(double)shown;   // for previews
@end

@implementation PillView {
    double _phase;
    double _shown;   // smoothed loudness, 0 to 1
    double _bars[kBars], _barClock;
    NSImage *_mic, *_lock;
}

- (instancetype)initWithFrame:(NSRect)f {
    if ((self = [super initWithFrame:f])) {
        _mic = TintedSymbol(@"mic.fill", 13, BoloOnAccent());
        _lock = TintedSymbol(@"lock.fill", 12, NSColor.whiteColor);
        _text = @"";
    }
    return self;
}

- (void)setPhase:(double)phase shownLevel:(double)shown {
    _phase = phase; _shown = shown;
    for (int i = 0; i < kBars; i++) _bars[i] = MIN(1, shown * (0.35 + 0.65 * fabs(sin(phase * 5.0 + i * 1.3))));
    self.needsDisplay = YES;
}

- (void)tick:(double)dt {
    double target = MIN(1.0, self.level * 14.0);
    _shown = target > _shown ? target : MAX(target, _shown - dt * 2.2);   // rise fast, fall gently
    _phase += dt * (self.mode == PillWorking ? 1.0 : 0.45 + 2.6 * _shown);
    _barClock += dt;
    if (_barClock >= 0.07) {   // the newest reading enters on the right and the older ones slide left
        _barClock = 0;
        memmove(_bars, _bars + 1, sizeof(double) * (kBars - 1));
        _bars[kBars - 1] = _shown;
    }
    self.needsDisplay = YES;
}

- (BOOL)dark { return self.mode == PillListening || self.mode == PillHandsFree; }

- (NSDictionary *)textAttrs {
    BOOL dark = [self dark];
    return @{NSFontAttributeName: BoloSansFont(14, dark ? NSFontWeightBold : (self.mode == PillWorking ? NSFontWeightBold : NSFontWeightSemibold)),
             NSForegroundColorAttributeName: dark ? NSColor.whiteColor : BoloInk()};
}
- (NSDictionary *)subAttrs {
    return @{NSFontAttributeName: BoloSansFont(12.5, NSFontWeightMedium),
             NSForegroundColorAttributeName: [NSColor colorWithSRGBRed:0.667 green:0.706 blue:0.765 alpha:1]};
}

- (NSString *)subText {
    if (self.mode == PillHandsFree && self.hint.length) return self.hint;
    if (self.mode == PillListening && self.startedAt > 0) {
        int sec = (int)MAX(0, CACurrentMediaTime() - self.startedAt);
        return [NSString stringWithFormat:@"%d:%02d", sec / 60, sec % 60];
    }
    return @"";
}

- (BOOL)learned { return self.mode == PillMessage && [self.text hasPrefix:@"Learned"]; }

- (CGFloat)textX {
    switch (self.mode) {
        case PillListening: case PillHandsFree: return 9 + 30 + 12 + kBars * 6 - 3 + 12;
        case PillWorking: return 14 + 3 * 7 + 2 * 4 + 12;
        case PillMessage: return [self learned] ? 9 + 30 + 12 : 20;
    }
    return 20;
}

- (CGFloat)preferredWidth {
    CGFloat w = [self textX] + [self.text sizeWithAttributes:[self textAttrs]].width + 20;
    NSString *sub = [self subText];
    if (sub.length) w += 8 + [(self.mode == PillListening ? @"0:00" : sub) sizeWithAttributes:[self subAttrs]].width;
    return ceil(w);
}

- (void)drawRect:(NSRect)dirty {
    NSRect b = NSInsetRect(self.bounds, 1, 1);
    CGFloat radius = b.size.height / 2;
    NSBezierPath *pill = [NSBezierPath bezierPathWithRoundedRect:b xRadius:radius yRadius:radius];
    [([self dark] ? PillNavy() : BoloCardFill()) setFill];
    [pill fill];
    [([self dark] ? [NSColor colorWithWhite:1 alpha:0.10] : BoloDynamic([NSColor colorWithWhite:0 alpha:0.06], [NSColor colorWithWhite:1 alpha:0.10])) setStroke];
    pill.lineWidth = 1;
    [pill stroke];
    CGFloat midY = NSMidY(b);

    if ([self dark]) {
        NSRect disc = NSMakeRect(9, round(midY - 15), 30, 30);
        [(self.mode == PillHandsFree ? PillBlue() : BoloAccent(1)) setFill];
        [[NSBezierPath bezierPathWithOvalInRect:disc] fill];
        NSImage *g = self.mode == PillHandsFree ? _lock : _mic;
        [g drawInRect:NSMakeRect(round(NSMidX(disc) - g.size.width / 2), round(NSMidY(disc) - g.size.height / 2), g.size.width, g.size.height)];
        CGFloat x = NSMaxX(disc) + 12;
        for (int i = 0; i < kBars; i++) {
            CGFloat h = round(4 + 18 * _bars[i]);
            double age = (double)i / (kBars - 1);   // older bars on the left are dimmer
            [BoloAccent(0.35 + 0.65 * age) setFill];
            [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(x + i * 6, midY - h / 2, 3, h) xRadius:1.5 yRadius:1.5] fill];
        }
    } else if (self.mode == PillWorking) {
        // Three dots taking turns, like someone finding the words before writing them down.
        for (int i = 0; i < 3; i++) {
            double s = sin(_phase * 2 * M_PI * 1.3 - i * 0.9);
            CGFloat d = 7 + 1.2 * s;
            [BoloAccent(0.35 + 0.65 * (s + 1) / 2) setFill];
            [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(14 + i * 11 + (7 - d) / 2, midY - d / 2, d, d)] fill];
        }
    } else if ([self learned]) {
        NSRect tile = NSMakeRect(9, round(midY - 15), 30, 30);
        [[NSColor colorWithSRGBRed:0.122 green:0.616 blue:0.333 alpha:1] setFill];
        [[NSBezierPath bezierPathWithRoundedRect:tile xRadius:10 yRadius:10] fill];
        NSImage *ck = TintedSymbol(@"checkmark", 12, NSColor.whiteColor);
        [ck drawInRect:NSMakeRect(round(NSMidX(tile) - ck.size.width / 2), round(NSMidY(tile) - ck.size.height / 2), ck.size.width, ck.size.height)];
    }

    NSDictionary *attrs = [self textAttrs];
    NSSize ts = [self.text sizeWithAttributes:attrs];
    CGFloat x = [self textX];
    [self.text drawAtPoint:NSMakePoint(x, round(midY - ts.height / 2)) withAttributes:attrs];
    NSString *sub = [self subText];
    if (sub.length) {
        NSSize ss = [sub sizeWithAttributes:[self subAttrs]];
        [sub drawAtPoint:NSMakePoint(x + ts.width + 8, round(midY - ss.height / 2)) withAttributes:[self subAttrs]];
    }
}

@end

@interface HUD : NSObject
@property (nonatomic, copy) NSString *hotkeyName;
- (void)showListening:(BOOL)handsFree;
- (void)setLevel:(float)level;
- (void)showMessage:(NSString *)msg for:(double)seconds;
- (void)showWorking:(NSString *)msg;
- (void)hide;
@end

@implementation HUD {
    NSPanel *_panel;
    PillView *_pill;
    NSTimer *_timer;
    double _lastTick;
    NSUInteger _gen;
}

- (void)ensure {
    if (_panel) return;
    _panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, 200, kPillH)
                                        styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
                                          backing:NSBackingStoreBuffered defer:NO];
    BoloCapturePrivacy(_panel);
    _panel.level = NSStatusWindowLevel;
    _panel.opaque = NO;
    _panel.backgroundColor = NSColor.clearColor;
    _panel.hasShadow = YES;
    _panel.hidesOnDeactivate = NO;
    _panel.ignoresMouseEvents = YES;
    _panel.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorFullScreenAuxiliary;
    _pill = [[PillView alloc] initWithFrame:NSMakeRect(0, 0, 200, kPillH)];
    _panel.contentView = _pill;
}

- (void)present:(PillMode)mode text:(NSString *)text {
    [self ensure];
    _gen++;
    _pill.mode = mode;
    _pill.text = text;
    CGFloat w = [_pill preferredWidth], h = kPillH;
    NSScreen *s = NSScreen.mainScreen ?: NSScreen.screens.firstObject;
    NSRect vf = s.visibleFrame;
    [_panel setFrame:NSMakeRect(round(NSMidX(vf) - w / 2), NSMinY(vf) + 64, w, h) display:YES];
    _pill.needsDisplay = YES;
    if (!_panel.isVisible || _panel.alphaValue < 1) {
        _panel.alphaValue = 0;
        [_panel orderFrontRegardless];
        [NSAnimationContext runAnimationGroup:^(NSAnimationContext *ctx) {
            ctx.duration = 0.14;
            self->_panel.animator.alphaValue = 1;
        }];
    }
    if (mode == PillMessage) { [_timer invalidate]; _timer = nil; return; }
    if (!_timer) {
        _lastTick = CACurrentMediaTime();
        __weak typeof(self) weakSelf = self;
        _timer = [NSTimer timerWithTimeInterval:1.0 / 60 repeats:YES block:^(__unused NSTimer *t) { [weakSelf step]; }];
        [[NSRunLoop mainRunLoop] addTimer:_timer forMode:NSRunLoopCommonModes];
    }
}

- (void)step {
    double now = CACurrentMediaTime();
    [_pill tick:MIN(0.1, now - _lastTick)];
    _lastTick = now;
}

- (void)showListening:(BOOL)handsFree {
    BOOL already = _panel.isVisible && (_pill.mode == PillListening || _pill.mode == PillHandsFree);
    if (!already) _pill.startedAt = CACurrentMediaTime();
    _pill.hint = [NSString stringWithFormat:@"press %@ to stop", self.hotkeyName.length ? self.hotkeyName : @"the hotkey"];
    [self present:handsFree ? PillHandsFree : PillListening text:handsFree ? @"Hands-free" : @"Listening"];
}

- (void)setLevel:(float)level { _pill.level = level; }

- (void)showWorking:(NSString *)msg { _pill.level = 0; [self present:PillWorking text:msg]; }

- (void)showMessage:(NSString *)msg for:(double)seconds {
    [self present:PillMessage text:msg];
    NSUInteger g = _gen;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(seconds * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (self->_gen == g) [self hide];
    });
}

- (void)hide {
    NSUInteger g = ++_gen;
    [_timer invalidate]; _timer = nil;
    [NSAnimationContext runAnimationGroup:^(NSAnimationContext *ctx) {
        ctx.duration = 0.18;
        self->_panel.animator.alphaValue = 0;
    } completionHandler:^{
        if (self->_gen == g) [self->_panel orderOut:nil];
    }];
}

@end

// A card in the top-right corner with a message and buttons. Used for
// "Meeting detected", "Stop notes?", "Couldn't type it here" and "Notes ready".
@interface Card : NSObject
+ (Card *)showTitle:(NSString *)title body:(NSString *)body note:(NSString *)note text:(NSString *)text
            buttons:(NSArray<NSString *> *)buttons timeout:(double)timeout timeoutChoice:(NSInteger)timeoutChoice
            handler:(void (^)(NSInteger choice))handler;
- (void)dismiss;
- (NSView *)surface;   // for previews
@end

static NSMutableArray<Card *> *gCards;

@implementation Card {
    NSPanel *_panel;
    void (^_handler)(NSInteger);
    BOOL _done;
}

+ (Card *)showTitle:(NSString *)title body:(NSString *)body note:(NSString *)note text:(NSString *)text
            buttons:(NSArray<NSString *> *)buttons timeout:(double)timeout timeoutChoice:(NSInteger)timeoutChoice
            handler:(void (^)(NSInteger))handler {
    Card *c = [Card new];
    c->_handler = [handler copy];
    CGFloat W = 400, pad = 20, inner = W - 2 * pad;
    NSTextField *t = CueText(title, BoloDisplayFont(19), BoloInk());
    NSTextField *b = body.length ? CueText(body, BoloSansFont(14, NSFontWeightRegular), BoloInk()) : nil;
    NSTextField *n = note.length ? CueText(note, BoloSansFont(12.5, NSFontWeightMedium), BoloMuted()) : nil;
    for (NSTextField *f in @[t, b ?: t, n ?: t]) f.preferredMaxLayoutWidth = inner;
    CGFloat th = [t sizeThatFits:NSMakeSize(inner, 1000)].height;
    CGFloat bh = b ? [b sizeThatFits:NSMakeSize(inner, 1000)].height : 0;
    CGFloat nh = n ? [n sizeThatFits:NSMakeSize(inner, 1000)].height : 0;
    CGFloat textH = text ? 84 : 0;
    CGFloat btnH = 34;
    CGFloat H = pad + th + (b ? 8 + bh : 0) + (n ? 8 + nh : 0) + (text ? 12 + textH : 0) + 16 + btnH + pad;
    c->_panel = MakePanel(NSMakeRect(0, 0, W, H));
    NSView *v = c->_panel.contentView;
    CGFloat y = H - pad - th;
    t.frame = NSMakeRect(pad, y, inner, th); [v addSubview:t];
    if (b) { y -= 8 + bh; b.frame = NSMakeRect(pad, y, inner, bh); [v addSubview:b]; }
    if (n) { y -= 8 + nh; n.frame = NSMakeRect(pad, y, inner, nh); [v addSubview:n]; }
    if (text) {
        y -= 12 + textH;
        NSBox *well = [[NSBox alloc] initWithFrame:NSMakeRect(pad, y, inner, textH)];
        well.boxType = NSBoxCustom; well.borderWidth = 0; well.cornerRadius = 12; well.fillColor = BoloTrack();
        [v addSubview:well];
        NSScrollView *sv = [[NSScrollView alloc] initWithFrame:NSMakeRect(pad + 10, y + 6, inner - 20, textH - 12)];
        sv.hasVerticalScroller = YES;
        sv.borderType = NSNoBorder;
        sv.drawsBackground = NO;
        NSTextView *tv = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, inner, textH)];
        tv.string = text;
        tv.editable = NO;
        tv.selectable = YES;
        tv.drawsBackground = NO;
        tv.textColor = BoloInk();
        tv.font = BoloSansFont(13, NSFontWeightRegular);
        tv.textContainer.widthTracksTextView = YES;
        sv.documentView = tv;
        [v addSubview:sv];
    }
    CGFloat x = pad;
    for (NSUInteger i = 0; i < buttons.count; i++) {
        CueButton *btn = [CueButton buttonWithTitle:buttons[i] target:c action:@selector(clicked:)];
        btn.tag = (NSInteger)i;
        btn.bordered = NO;
        btn.primary = i == 0;
        if (i == 0) btn.keyEquivalent = @"\r";
        CGFloat bw = MIN([btn fitWidth], W - pad - x);
        btn.frame = NSMakeRect(x, pad, bw, btnH);
        x += bw + 8;
        [v addSubview:btn];
    }
    NSScreen *s = NSScreen.mainScreen ?: NSScreen.screens.firstObject;
    NSRect vf = s.visibleFrame;
    CGFloat top = NSMaxY(vf) - 12;
    for (Card *other in gCards) top = MIN(top, NSMinY(other->_panel.frame) - 10);
    [c->_panel setFrameOrigin:NSMakePoint(NSMaxX(vf) - W - 12, top - H)];
    [c->_panel orderFrontRegardless];
    if (!gCards) gCards = [NSMutableArray array];
    [gCards addObject:c];
    if (timeout > 0) {
        __weak Card *weak = c;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(timeout * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [weak finish:timeoutChoice];
        });
    }
    return c;
}

- (void)clicked:(NSButton *)sender { [self finish:sender.tag]; }

- (void)finish:(NSInteger)choice {
    if (_done) return;
    _done = YES;
    [_panel orderOut:nil];
    [gCards removeObject:self];
    if (_handler) _handler(choice);
}

- (void)dismiss { [self finish:-1]; }
- (NSView *)surface { return _panel.contentView; }

@end

#pragma mark - Who is using the microphone (Core Audio process list, macOS 14.4+)

static NSArray<NSDictionary *> *MicHolders(void) {
    AudioObjectPropertyAddress addr = {kAudioHardwarePropertyProcessObjectList, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain};
    UInt32 size = 0;
    if (AudioObjectGetPropertyDataSize(kAudioObjectSystemObject, &addr, 0, NULL, &size) != noErr || !size) return @[];
    AudioObjectID *ids = malloc(size);
    if (AudioObjectGetPropertyData(kAudioObjectSystemObject, &addr, 0, NULL, &size, ids) != noErr) { free(ids); return @[]; }
    UInt32 n = size / sizeof(AudioObjectID);
    NSMutableArray *res = [NSMutableArray array];
    pid_t me = getpid();
    for (UInt32 i = 0; i < n; i++) {
        AudioObjectPropertyAddress a = {kAudioProcessPropertyIsRunningInput, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain};
        UInt32 running = 0, sz = sizeof(running);
        if (AudioObjectGetPropertyData(ids[i], &a, 0, NULL, &sz, &running) != noErr || !running) continue;
        pid_t pid = 0; sz = sizeof(pid);
        a.mSelector = kAudioProcessPropertyPID;
        AudioObjectGetPropertyData(ids[i], &a, 0, NULL, &sz, &pid);
        if (pid == me) continue;
        CFStringRef bid = NULL; sz = sizeof(bid);
        a.mSelector = kAudioProcessPropertyBundleID;
        NSString *bundle = @"";
        if (AudioObjectGetPropertyData(ids[i], &a, 0, NULL, &sz, &bid) == noErr && bid) bundle = (__bridge_transfer NSString *)bid;
        if (!bundle.length) bundle = [NSRunningApplication runningApplicationWithProcessIdentifier:pid].bundleIdentifier ?: @"";
        [res addObject:@{@"pid": @(pid), @"bundle": bundle}];
    }
    free(ids);
    return res;
}

#pragma mark - App

static NSString *ShellQuote(NSString *s) {
    return [NSString stringWithFormat:@"'%@'", [s stringByReplacingOccurrencesOfString:@"'" withString:@"'\\''"]];
}

// Granola-style notes: summary.json drives the Notetaker page; summary.md is the same notes as plain text.
static NSString *WriteStructuredSummary(BoloConfig *cfg, NSString *dir, NSString *transcriptMd, NSString **errOut) {
    // Your own notes ride along, so the summary leans on what you thought mattered.
    NSString *mine = BoloMyNotesInDir(dir);
    if (mine.length)
        transcriptMd = [transcriptMd stringByAppendingFormat:@"\n\n---\nNOTES THE PERSON WROTE THEMSELVES (not part of the conversation). "
                        @"Use them to decide what matters most, and include any point or action they add:\n%@\n", mine];
    NSDictionary *summary = BoloSummarizeStructured(cfg, transcriptMd, BoloMeetingFolders([dir stringByDeletingLastPathComponent]), errOut);
    if (!summary) return nil;
    // A folder suggestion is only offered; the meeting moves when you accept it on the Notetaker page.
    NSString *suggested = summary[@"folder_suggestion"];
    BOOL filed = [BoloMeetingInfo(dir)[@"folder"] length] > 0;
    BoloSetMeetingInfo(dir, @"suggestedFolder", filed || ![suggested length] ? nil : suggested);
    NSData *json = [NSJSONSerialization dataWithJSONObject:summary options:NSJSONWritingPrettyPrinted error:nil];
    [json writeToFile:[dir stringByAppendingPathComponent:@"summary.json"] atomically:YES];
    NSString *mdPath = [dir stringByAppendingPathComponent:@"summary.md"];
    [BoloSummaryMarkdown(summary) writeToFile:mdPath atomically:YES encoding:NSUTF8StringEncoding error:nil];
    return mdPath;
}

// coach.json drives the Coach page; coach.md is the same report as plain text.
static BOOL WriteCoachReport(BoloConfig *cfg, NSString *dir, NSString *transcriptMd, NSString *type, NSString **errOut) {
    NSString *resolved = BoloResolveWebinarType(type, transcriptMd);
    if (![resolved isEqualToString:type]) { BoloSetMeetingTypeInDir(dir, resolved); type = resolved; }
    NSDictionary *voice = BoloVoiceMetrics(dir);
    if (voice) [[NSJSONSerialization dataWithJSONObject:voice options:NSJSONWritingPrettyPrinted error:nil]
                writeToFile:[dir stringByAppendingPathComponent:@"voice.json"] atomically:YES];
    NSDictionary *report = BoloCoachMeeting(cfg, transcriptMd, type, voice, errOut);
    if (!report) return NO;
    NSData *json = [NSJSONSerialization dataWithJSONObject:report options:NSJSONWritingPrettyPrinted error:nil];
    [json writeToFile:[dir stringByAppendingPathComponent:@"coach.json"] atomically:YES];
    [BoloCoachMarkdown(report) writeToFile:[dir stringByAppendingPathComponent:@"coach.md"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
    return YES;
}

typedef NS_ENUM(int, KeyState) { KSIdle, KSPending, KSRecording, KSLocked, KSWaitRelease };

@interface BoloApp : NSObject <NSApplicationDelegate, NSMenuDelegate, NSPasteboardItemDataProvider, BoloHubActions, UNUserNotificationCenterDelegate>
@end

static CFMachPortRef gTap;
static BoloApp *gApp;
static NSArray *DropQuiet(NSArray<NSDictionary *> *segs, NSString *wavPath);
static void PasteLog(NSString *line);

// Room mode needs to know your voice through this Mac's microphone, and dictation is exactly that. The newest
// twelve clips are kept, on this Mac only, and nothing else in the dictation is stored.
static void KeepVoiceClip(NSData *audio, NSUInteger count) {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        NSString *dir = BoloVoiceClipsDir();
        NSFileManager *fm = [NSFileManager defaultManager];
        [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
        NSRange speech = BoloSpeechRange(audio.bytes, count, (int)kRate);
        NSUInteger n = MIN(speech.length, (NSUInteger)(kRate * 15));
        BoloWriteWav([dir stringByAppendingPathComponent:[NSString stringWithFormat:@"%.0f.wav", [NSDate date].timeIntervalSince1970]],
                     (const float *)audio.bytes + speech.location, n, (int)kRate);
        NSArray *clips = [[fm contentsOfDirectoryAtPath:dir error:nil] sortedArrayUsingSelector:@selector(compare:)];
        for (NSUInteger i = 0; i + 12 < clips.count; i++) [fm removeItemAtPath:[dir stringByAppendingPathComponent:clips[i]] error:nil];
    });
}

static CGEventRef TapCallback(CGEventTapProxy proxy, CGEventType type, CGEventRef ev, void *refcon);

@implementation BoloApp {
    BoloConfig *_cfg;
    NSStatusItem *_status;
    HUD *_hud;

    // hotkey
    KeyState _ks;
    uint64_t _pendingGen;
    CGEventFlags _savedFlags;
    double _modDownAt;
    BOOL _swallowSpaceUp, _swallowEscUp, _spaceHeld;
    CGKeyCode _hotKeyCode;
    CGEventFlags _modMask;
    BOOL _modifierMode;
    CGEventFlags _comboMask;      // Fn for "fn+r": R only counts while Fn is held
    BOOL _permissionCardShown;
    Card *_permissionCard;

    // dictation
    BOOL _dictating;
    NSMutableData *_dictBuf;
    double _dictStart;
    volatile float _level;
    NSTimer *_levelTimer;
    NSString *_lastTranscript;
    uint64_t _dictGen;

    // paste
    NSString *_pasteText;
    BOOL _pasteRequested;
    double _pastePostedAt;
    NSInteger _pasteChangeCount;
    NSArray<NSDictionary<NSString *, NSData *> *> *_savedClipboard;

    // meetings
    NSTimer *_meetingTimer;
    NSMutableDictionary<NSString *, NSDate *> *_firstSeen, *_lastSeen;
    NSMutableSet<NSString *> *_answered;
    Card *_meetingCard, *_endCard;
    NSString *_notesApp;          // nil when notes were started by hand
    BOOL _notesRunning;
    NSDate *_notesStart, *_notesReleasedSince;
    NSString *_notesDir;
    WavStream *_micWav, *_sysWav, *_repWav;
    NSString *_repDir;
    BoloLiveMeter *_repMeter;   // live readings for the gym while a rep records
    NSTimer *_gymTimer;
    SystemAudio *_sysAudio;
    NSTimer *_notesCapTimer;
    BOOL _micWarned;

    // window, floating bar, transforms
    HubWindow *_hub;
    FloatingBar *_bar;
    BOOL _transforming;

    // live transcription: Whisper loaded only while dictating
    BoloWhisperServer *_server;
    BoloLiveSession *_live;
    NSUInteger _serverIdleGen;
    NSUInteger _notesTranscribing;   // meetings still being transcribed; Whisper stays loaded for them
    BoloMeetingChunker *_micChunker, *_sysChunker;   // transcribe the meeting as it goes
    NSTimer *_chunkTimer;
    BOOL _chunkBusy;
    NotesChip *_chip;
    NSString *_notesTitle;

    // learning from edits
    NSString *_learnPending;
    AXUIElementRef _watchEl;
    NSString *_watchDictated, *_watchBefore, *_watchLast;
    NSDate *_watchStart, *_watchChanged;
    NSTimer *_watchTimer;
}

#pragma mark Launch

- (void)applicationDidFinishLaunching:(NSNotification *)n {
    gApp = self;
    _cfg = [BoloConfig load];
    BoloHideFromCapture = _cfg.hideFromScreenShare;
    if (![[NSFileManager defaultManager] isExecutableFileAtPath:[_cfg expand:_cfg.whisperCli]]) {
        // whisper.cpp may be installed somewhere other than Homebrew's folder (built by hand into ~/.local/bin, say).
        BoloConfig *cfg = _cfg;
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            NSString *found = BoloFindWhisper(cfg);
            if (found) dispatch_async(dispatch_get_main_queue(), ^{ cfg.whisperCli = found; [cfg save]; });
        });
    }
    [BoloWhisperServer stopLeftoverServer];
    _hud = [HUD new];
    _firstSeen = [NSMutableDictionary dictionary];
    _lastSeen = [NSMutableDictionary dictionary];
    _answered = [NSMutableSet set];
    _lastTranscript = [self loadLastTranscript];
    [self applyHotkeyConfig];

    _status = [NSStatusBar.systemStatusBar statusItemWithLength:NSVariableStatusItemLength];
    NSMenu *menu = [NSMenu new];
    menu.delegate = self;
    menu.autoenablesItems = NO;
    _status.menu = menu;
    [self refreshStatusIcon];

    // A first launch gets the setup window, which asks for each permission one at a time with a reason,
    // instead of four macOS prompts landing at once.
    if (_cfg.onboarded) {
        [AVCaptureDevice requestAccessForMediaType:AVMediaTypeAudio completionHandler:^(__unused BOOL granted) {}];
        NSDictionary *opts = @{(__bridge NSString *)kAXTrustedCheckOptionPrompt: @YES};
        AXIsProcessTrustedWithOptions((__bridge CFDictionaryRef)opts);
        if (!CGPreflightListenEventAccess()) CGRequestListenEventAccess();
    }
    [self installTap];

    _meetingTimer = [NSTimer scheduledTimerWithTimeInterval:2 target:self selector:@selector(meetingTick) userInfo:nil repeats:YES];
    [self setUpGymReminder];

    [self installMainMenu];
    _hub = [[HubWindow alloc] initWithActions:self];
    _bar = [[FloatingBar alloc] initWithActions:self];
    _chip = [NotesChip new];
    if (_cfg.showFloatingBar) [_bar show];
    BoloTrackEvent(_cfg, @"app_opened", nil);
    if (_cfg.onboarded) [_hub show];   // like Wispr Flow, launching Bolo opens its window
    else [SetupWindow showWithActions:self editing:NO];
    [self recoverUnfinishedNotes];
}

// Opening Bolo.app again while it is running brings the window back.
- (BOOL)applicationShouldHandleReopen:(NSApplication *)app hasVisibleWindows:(BOOL)visible {
    [_hub show];
    return NO;
}

// A menu-bar app has no menus of its own, so Cmd+C / Cmd+A / Cmd+W need one to work in the window.
- (void)installMainMenu {
    NSMenu *main = [NSMenu new];
    NSMenuItem *appItem = [NSMenuItem new];
    NSMenu *appMenu = [NSMenu new];
    [appMenu addItemWithTitle:@"Quit Bolo" action:@selector(quit) keyEquivalent:@"q"].target = self;
    appItem.submenu = appMenu;
    [main addItem:appItem];
    NSMenuItem *editItem = [NSMenuItem new];
    NSMenu *edit = [[NSMenu alloc] initWithTitle:@"Edit"];
    [edit addItemWithTitle:@"Copy" action:@selector(copy:) keyEquivalent:@"c"];
    [edit addItemWithTitle:@"Select All" action:@selector(selectAll:) keyEquivalent:@"a"];
    editItem.submenu = edit;
    [main addItem:editItem];
    NSMenuItem *winItem = [NSMenuItem new];
    NSMenu *win = [[NSMenu alloc] initWithTitle:@"Window"];
    [win addItemWithTitle:@"Close" action:@selector(performClose:) keyEquivalent:@"w"];
    winItem.submenu = win;
    [main addItem:winItem];
    NSApp.mainMenu = main;
}

- (void)applyHotkeyConfig {
    NSString *h = [_cfg.hotkey.lowercaseString stringByReplacingOccurrencesOfString:@" " withString:@""];
    _modifierMode = YES;
    _comboMask = 0;
    if ([h isEqualToString:@"fn"]) { _hotKeyCode = kVK_Function; _modMask = kCGEventFlagMaskSecondaryFn; }
    else if ([h isEqualToString:@"right_option"]) { _hotKeyCode = kVK_RightOption; _modMask = kCGEventFlagMaskAlternate; }
    else if ([h isEqualToString:@"right_command"]) { _hotKeyCode = kVK_RightCommand; _modMask = kCGEventFlagMaskCommand; }
    else if ([h isEqualToString:@"fn+r"]) { _modifierMode = NO; _hotKeyCode = kVK_ANSI_R; _modMask = 0; _comboMask = kCGEventFlagMaskSecondaryFn; }
    else { _modifierMode = NO; _hotKeyCode = kVK_ANSI_R; _modMask = 0; }
}

- (NSString *)hotkeyName {
    NSDictionary *names = @{@"fn": @"Fn", @"right_option": @"Right Option", @"right_command": @"Right Command", @"fn+r": @"Fn + R"};
    NSString *h = [_cfg.hotkey.lowercaseString stringByReplacingOccurrencesOfString:@" " withString:@""];
    return names[h] ?: @"R";
}

// Records whether the key listener is live, so problems can be diagnosed without guessing.
- (void)writeStatus {
    NSDictionary *s = @{@"keyListenerActive": @(gTap != NULL), @"accessibility": @(AXIsProcessTrusted()),
                        @"inputMonitoring": @(CGPreflightListenEventAccess()), @"hotkey": _cfg.hotkey ?: @"",
                        @"updated": [[NSISO8601DateFormatter new] stringFromDate:[NSDate date]]};
    NSData *d = [NSJSONSerialization dataWithJSONObject:s options:NSJSONWritingPrettyPrinted error:nil];
    [d writeToFile:[[BoloConfig supportDir] stringByAppendingPathComponent:@"status.json"] atomically:YES];
}

- (void)showPermissionCard {
    if (_permissionCardShown || !_cfg.onboarded) return;   // the setup window covers this until it's finished
    _permissionCardShown = YES;
    _permissionCard = [Card showTitle:@"Bolo can't hear the hotkey yet"
               body:[NSString stringWithFormat:@"Turn Bolo on in System Settings > Privacy & Security, under both Accessibility and Input Monitoring. If Bolo is already on, switch it off and on again. Until then, %@ just types normally.", [self hotkeyName]]
               note:@"macOS asks again each time Bolo is rebuilt."
               text:nil buttons:@[@"Open Accessibility", @"Open Input Monitoring", @"Later"] timeout:0 timeoutChoice:2
            handler:^(NSInteger choice) {
        NSString *pane = choice == 0 ? @"Privacy_Accessibility" : choice == 1 ? @"Privacy_ListenEvent" : nil;
        if (pane) [NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:
            [@"x-apple.systempreferences:com.apple.preference.security?" stringByAppendingString:pane]]];
        self->_permissionCard = nil;
        if (choice == 0 || choice == 1) self->_permissionCardShown = NO;   // allow it to come back if still missing
    }];
}

// Retries until macOS grants Accessibility and Input Monitoring.
- (void)installTap {
    if (gTap) return;
    CGEventMask mask = CGEventMaskBit(kCGEventKeyDown) | CGEventMaskBit(kCGEventKeyUp) | CGEventMaskBit(kCGEventFlagsChanged);
    gTap = CGEventTapCreate(kCGSessionEventTap, kCGHeadInsertEventTap, kCGEventTapOptionDefault, mask, TapCallback, NULL);
    if (!gTap) {
        [self refreshStatusIcon];
        [self writeStatus];
        // Give the system prompts a moment before explaining what is missing.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 4 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            if (!gTap) [self showPermissionCard];
        });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ [self installTap]; });
        return;
    }
    [_permissionCard dismiss];   // permission granted: clear the reminder
    _permissionCard = nil;
    _permissionCardShown = YES;
    [self writeStatus];
    [_hud showMessage:[NSString stringWithFormat:@"Bolo is ready. Hold %@ to dictate", [self hotkeyName]] for:3];
    CFRunLoopSourceRef src = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, gTap, 0);
    CFRunLoopAddSource(CFRunLoopGetMain(), src, kCFRunLoopCommonModes);
    CFRelease(src);
    CGEventTapEnable(gTap, true);
    [self refreshStatusIcon];
}

#pragma mark Hotkey

static void PostKey(CGEventTapProxy proxy, CGKeyCode key, CGEventFlags flags) {
    for (int down = 1; down >= 0; down--) {
        CGEventRef e = CGEventCreateKeyboardEvent(NULL, key, down);
        CGEventSetFlags(e, flags);
        CGEventSetIntegerValueField(e, kCGEventSourceUserData, kBoloEventMarker);
        CGEventTapPostEvent(proxy, e);
        CFRelease(e);
    }
}

static void OnMain(dispatch_block_t b) { dispatch_async(dispatch_get_main_queue(), b); }

- (CGEventRef)handle:(CGEventRef)ev type:(CGEventType)type proxy:(CGEventTapProxy)proxy {
    CGKeyCode key = (CGKeyCode)CGEventGetIntegerValueField(ev, kCGKeyboardEventKeycode);
    CGEventFlags fl = CGEventGetFlags(ev);
    BOOL cmd = (fl & kCGEventFlagMaskCommand) != 0, ctrl = (fl & kCGEventFlagMaskControl) != 0;
    BOOL opt = (fl & kCGEventFlagMaskAlternate) != 0, shift = (fl & kCGEventFlagMaskShift) != 0;
    BOOL repeat = CGEventGetIntegerValueField(ev, kCGKeyboardEventAutorepeat) != 0;
    BOOL listening = _ks == KSRecording || _ks == KSLocked;

    // Ctrl + Cmd + V pastes the last transcript again.
    if (type == kCGEventKeyDown && key == kVK_ANSI_V && cmd && ctrl && !opt) {
        if (!repeat) OnMain(^{ [self pasteLast]; });
        return NULL;
    }

    // The notes shortcut (Option + M, or Control + Option + M): starts notes, or stops them.
    if (type == kCGEventKeyDown && key == kVK_ANSI_M && [self notesShortcutMatchesFlags:fl]) {
        if (!repeat) {
            // With Right Option as the dictation key, Option went down first and started dictation: drop it.
            if (_ks == KSRecording) { _ks = KSWaitRelease; OnMain(^{ [self finishDictation:NO]; }); }
            OnMain(^{ [self toggleNotesFromShortcut]; });
        }
        return NULL;
    }

    if (type == kCGEventKeyDown && key == kVK_Escape && listening) {
        _ks = (_ks == KSLocked) ? KSIdle : KSWaitRelease;
        _swallowEscUp = YES;
        OnMain(^{ [self finishDictation:NO]; });
        return NULL;
    }
    if (type == kCGEventKeyUp && key == kVK_Escape && _swallowEscUp) { _swallowEscUp = NO; return NULL; }

    // Whether Space is physically down, so Space then hotkey works as well as hotkey then Space.
    if (key == kVK_Space && type == kCGEventKeyDown) _spaceHeld = YES;
    if (key == kVK_Space && type == kCGEventKeyUp) _spaceHeld = NO;
    // Space held down keeps repeating; none of those repeats should type spaces.
    if (type == kCGEventKeyDown && key == kVK_Space && _swallowSpaceUp) return NULL;
    // Hotkey + Space to stop hands-free: the hotkey already stopped it, so eat the Space.
    if (type == kCGEventKeyDown && key == kVK_Space && _ks == KSWaitRelease && _modifierMode && (fl & _modMask)) {
        _swallowSpaceUp = YES;
        return NULL;
    }
    // Hotkey + Space starts hands-free (constant listening until the hotkey is pressed again).
    if (type == kCGEventKeyDown && key == kVK_Space && _ks == KSRecording) {
        _ks = KSLocked;   // a repeat counts too: it means Space was already held when the hotkey went down
        OnMain(^{ self->_hud.hotkeyName = [self hotkeyName]; [self->_hud showListening:YES]; });
        _swallowSpaceUp = YES;
        return NULL;
    }
    if (type == kCGEventKeyUp && key == kVK_Space && _swallowSpaceUp) { _swallowSpaceUp = NO; return NULL; }

    if (_modifierMode) return [self handleModifier:ev type:type key:key flags:fl];

    if ((type == kCGEventKeyDown || type == kCGEventKeyUp) && key == _hotKeyCode) {
        if (type == kCGEventKeyDown) {
            switch (_ks) {
                case KSIdle: {
                    // Cmd+R, Shift+R (capital R) and other shortcuts keep working.
                    if (cmd || ctrl || opt || shift || repeat) return ev;
                    if (_comboMask) {
                        // Fn + R: R alone is just a letter; with Fn held it starts at once.
                        if (!(fl & _comboMask)) return ev;
                        _ks = KSRecording;
                        OnMain(^{ [self startDictation]; });
                        return NULL;
                    }
                    _ks = KSPending;
                    _savedFlags = fl;
                    uint64_t g = ++_pendingGen;
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(_cfg.holdThresholdMs * NSEC_PER_MSEC)),
                                   dispatch_get_main_queue(), ^{
                        if (self->_ks == KSPending && self->_pendingGen == g) {
                            self->_ks = KSRecording;
                            [self startDictation];
                        }
                    });
                    return NULL;
                }
                case KSLocked: {
                    if (repeat) return NULL;
                    _ks = KSWaitRelease;
                    OnMain(^{ [self finishDictation:YES]; });
                    return NULL;
                }
                default:
                    return NULL; // key repeats while held
            }
        } else {
            switch (_ks) {
                case KSPending:   // a quick tap: type the letter after all
                    _ks = KSIdle;
                    PostKey(proxy, _hotKeyCode, _savedFlags);
                    return NULL;
                case KSRecording: {
                    _ks = KSIdle;
                    OnMain(^{ [self finishDictation:YES]; });
                    return NULL;
                }
                case KSLocked:
                    return NULL;
                case KSWaitRelease:
                    _ks = KSIdle;
                    return NULL;
                case KSIdle:
                    return ev;
            }
        }
    }
    // Typing fast ("rest"): another key arrives before R is released, so R was a letter.
    if (type == kCGEventKeyDown && _ks == KSPending) {
        _pendingGen++;
        PostKey(proxy, _hotKeyCode, _savedFlags);
        _ks = KSWaitRelease;
    }
    return ev;
}

- (CGEventRef)handleModifier:(CGEventRef)ev type:(CGEventType)type key:(CGKeyCode)key flags:(CGEventFlags)fl {
    if (type == kCGEventFlagsChanged && key == _hotKeyCode) {
        BOOL down = (fl & _modMask) != 0;
        if (down) {
            if (_ks == KSIdle) {
                _ks = KSRecording;
                if (_spaceHeld) { _ks = KSLocked; _swallowSpaceUp = YES; }   // Space first, then the hotkey
                _modDownAt = CACurrentMediaTime();
                OnMain(^{ [self startDictation]; });
            } else if (_ks == KSLocked) {
                _ks = KSWaitRelease;
                OnMain(^{ [self finishDictation:YES]; });
            }
        } else {
            if (_ks == KSRecording) {
                _ks = KSIdle;
                BOOL longEnough = (CACurrentMediaTime() - _modDownAt) * 1000 >= _cfg.minDictationMs;
                OnMain(^{ [self finishDictation:longEnough]; });
            } else if (_ks == KSWaitRelease) {
                _ks = KSIdle;
            }
        }
        return ev;
    }
    // Hotkey + a number runs that transform on the selected text.
    if (type == kCGEventKeyDown && _ks == KSRecording) {
        NSInteger idx = [self transformIndexForKeycode:key];
        if (idx >= 0) {
            _ks = KSWaitRelease;
            OnMain(^{
                [self finishDictation:NO];
                [self runTransformAtIndex:(NSUInteger)idx];
            });
            return NULL;
        }
    }
    // Fn + arrow and similar shortcuts: the user wanted the shortcut, not dictation.
    if (type == kCGEventKeyDown && _ks == KSRecording) {
        _ks = KSWaitRelease;
        OnMain(^{ [self finishDictation:NO]; });
    }
    return ev;
}

#pragma mark Dictation

- (void)playSound:(NSString *)name {
    if (_cfg.sounds) [[NSSound soundNamed:name] play];
}

#pragma mark Screen context

// Text from the window you're dictating into: its title, the box you're typing in, and the
// labels and text around it, read once when the hotkey goes down. It only picks the names and
// terms Whisper is hinted with for this one dictation, and is never saved.
static void AppendAXString(AXUIElementRef el, CFStringRef attr, NSMutableString *out) {
    CFTypeRef v = NULL;
    if (AXUIElementCopyAttributeValue(el, attr, &v) == kAXErrorSuccess && v) {
        if (CFGetTypeID(v) == CFStringGetTypeID() && CFStringGetLength(v) > 0) {
            NSString *t = (__bridge NSString *)v;
            [out appendString:t.length > 3000 ? [t substringFromIndex:t.length - 3000] : t];
            [out appendString:@"\n"];
        }
        CFRelease(v);
    }
}

static void WalkAX(AXUIElementRef el, int depth, int *budget, CFAbsoluteTime deadline, NSMutableString *out) {
    if (depth > 14 || *budget <= 0 || out.length > 8000 || CFAbsoluteTimeGetCurrent() > deadline) return;
    (*budget)--;
    CFTypeRef role = NULL;
    NSString *r = nil;
    if (AXUIElementCopyAttributeValue(el, kAXRoleAttribute, &role) == kAXErrorSuccess && role) {
        if (CFGetTypeID(role) == CFStringGetTypeID()) r = [(__bridge NSString *)role copy];
        CFRelease(role);
    }
    if ([r isEqualToString:@"AXSecureTextField"]) return;   // never touch password boxes
    if ([@[@"AXStaticText", @"AXTextField", @"AXTextArea", @"AXHeading", @"AXLink", @"AXCell", @"AXRow"] containsObject:r ?: @""]) {
        AppendAXString(el, kAXValueAttribute, out);
        AppendAXString(el, kAXTitleAttribute, out);
    }
    CFTypeRef kids = NULL;
    if (AXUIElementCopyAttributeValue(el, kAXChildrenAttribute, &kids) == kAXErrorSuccess && kids) {
        if (CFGetTypeID(kids) == CFArrayGetTypeID())
            for (CFIndex i = 0; i < CFArrayGetCount(kids) && *budget > 0; i++)
                WalkAX((AXUIElementRef)CFArrayGetValueAtIndex(kids, i), depth + 1, budget, deadline, out);
        CFRelease(kids);
    }
}

static NSString *FocusedWindowText(void) {
    if (!AXIsProcessTrusted()) return nil;
    if ([NSWorkspace.sharedWorkspace.frontmostApplication.bundleIdentifier isEqualToString:NSBundle.mainBundle.bundleIdentifier]) return nil;
    AXUIElementRef sys = AXUIElementCreateSystemWide();
    AXUIElementSetMessagingTimeout(sys, 0.25);
    NSMutableString *out = [NSMutableString string];
    CFTypeRef focused = NULL;
    if (AXUIElementCopyAttributeValue(sys, kAXFocusedUIElementAttribute, &focused) == kAXErrorSuccess && focused) {
        CFTypeRef role = NULL;
        BOOL secure = NO;
        if (AXUIElementCopyAttributeValue(focused, kAXRoleAttribute, &role) == kAXErrorSuccess && role) {
            secure = CFGetTypeID(role) == CFStringGetTypeID() && [(__bridge NSString *)role isEqualToString:@"AXSecureTextField"];
            CFRelease(role);
        }
        if (!secure) AppendAXString(focused, kAXValueAttribute, out);
        CFRelease(focused);
    }
    CFTypeRef app = NULL;
    if (AXUIElementCopyAttributeValue(sys, kAXFocusedApplicationAttribute, &app) == kAXErrorSuccess && app) {
        AXUIElementSetMessagingTimeout(app, 0.25);
        CFTypeRef win = NULL;
        if (AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute, &win) == kAXErrorSuccess && win) {
            AppendAXString(win, kAXTitleAttribute, out);
            int budget = 500;
            WalkAX(win, 0, &budget, CFAbsoluteTimeGetCurrent() + 0.25, out);
            CFRelease(win);
        }
        CFRelease(app);
    }
    CFRelease(sys);
    return out.length ? out : nil;
}

- (void)startDictation {
    if (_dictating) return;
    [self finishWatching];   // a new dictation ends the watch on the previous one
    _dictating = YES;
    _dictGen++;
    _dictBuf = [NSMutableData data];
    _dictStart = CACurrentMediaTime();
    _level = 0;
    _cfg.contextText = nil;
    if (_cfg.screenContext) {
        uint64_t cg = _dictGen;
        BoloConfig *ccfg = _cfg;
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            NSString *t = FocusedWindowText();
            dispatch_async(dispatch_get_main_queue(), ^{ if (self->_dictGen == cg) ccfg.contextText = t; });
        });
    }
    [self playSound:@"Tink"];
    NSMutableData *buf = _dictBuf;
    __weak typeof(self) weakSelf = self;
    // Live transcription: Whisper starts loading now (about 0.4 s, while you say your first
    // words) and each finished sentence is transcribed while you keep talking.
    BoloLiveSession *live = nil;
    if (_cfg.liveTranscription) {
        if (!_server) _server = [[BoloWhisperServer alloc] initWithConfig:_cfg];
        _serverIdleGen++;
        [_server startIfNeeded];
        live = [[BoloLiveSession alloc] initWithConfig:_cfg server:_server language:_cfg.language];
    }
    _live = live;
    NSString *err = [[AudioIn shared] addSink:^(const float *s, NSUInteger count, __unused double t) {
        @synchronized (buf) { [buf appendBytes:s length:count * sizeof(float)]; }
        [live appendSamples:s count:count];
        typeof(self) strong = weakSelf;
        if (strong) strong->_level = BoloRMS(s, count);
    } forKey:@"dictation"];
    if (err) {
        _dictating = NO;
        [_live cancel];
        _live = nil;
        // Still holding the key: swallow its release. Hands-free: nothing is held.
        if (_ks == KSRecording) _ks = KSWaitRelease;
        else if (_ks == KSLocked) _ks = KSIdle;
        [_hud showMessage:err for:3];
        return;
    }
    _hud.hotkeyName = [self hotkeyName];
    [_hud showListening:_ks == KSLocked];
    _bar.busy = YES;
    _levelTimer = [NSTimer scheduledTimerWithTimeInterval:0.05 repeats:YES block:^(__unused NSTimer *t) {
        [weakSelf tickLevel];
    }];
    [self refreshStatusIcon];
    uint64_t g = _dictGen;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(_cfg.maxDictationSec * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (self->_dictating && self->_dictGen == g) {
            self->_ks = self->_ks == KSLocked ? KSIdle : KSWaitRelease;
            [self finishDictation:YES];
        }
    });
}

- (void)tickLevel {
    [_hud setLevel:_level];
}

- (void)finishDictation:(BOOL)commit {
    if (!_dictating) return;
    _dictating = NO;
    _bar.busy = NO;
    [_levelTimer invalidate]; _levelTimer = nil;
    [[AudioIn shared] removeSinkForKey:@"dictation"];
    [self refreshStatusIcon];
    NSData *audio;
    @synchronized (_dictBuf) { audio = [_dictBuf copy]; }
    _dictBuf = nil;
    BoloLiveSession *live = _live;
    _live = nil;
    if (!commit) { _cfg.contextText = nil; [live cancel]; [_hud hide]; [self scheduleServerUnload]; return; }
    [self playSound:@"Pop"];
    NSUInteger count = audio.length / sizeof(float);
    double ms = count / kRate * 1000;
    float rms = BoloRMS(audio.bytes, count);
    if (ms < _cfg.minDictationMs) { [live cancel]; [_hud hide]; [self scheduleServerUnload]; return; }
    if (rms < 0.002) { [live cancel]; [_hud showMessage:@"No speech heard. Check your microphone." for:2]; [self scheduleServerUnload]; return; }
    // Room noise alone makes Whisper invent words ("Thank you."), so don't send a recording with no real speech in it.
    double voiced = BoloVoicedSeconds(audio.bytes, count, (int)kRate);
    if (voiced < 0.2) { [live cancel]; [_hud showMessage:@"Didn't hear any speech" for:2]; [self scheduleServerUnload]; return; }

    [_hud showWorking:@"Writing it down"];
    if (voiced >= 3 && BoloVoiceSplitInstalled()) KeepVoiceClip(audio, count);
    NSRunningApplication *target = NSWorkspace.sharedWorkspace.frontmostApplication;
    BoloConfig *cfg = _cfg;
    if (live) {
        [live finishWithCompletion:^(NSString *text, NSString *error, NSDictionary *stats) {
            PasteLog([NSString stringWithFormat:@"transcribed: %.1f s of audio, %@ live pieces, waited %.0f ms after release%@",
                      ms / 1000.0, stats[@"chunks"], [stats[@"waitMs"] doubleValue], [stats[@"live"] boolValue] ? @"" : @" (fell back to one pass)"]);
            [self deliverTranscript:text error:error target:target seconds:ms / 1000.0 voiced:voiced];
            [self scheduleServerUnload];
        }];
        return;
    }
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSString *wav = [NSTemporaryDirectory() stringByAppendingPathComponent:
                         [NSString stringWithFormat:@"bolo-%@.wav", NSUUID.UUID.UUIDString]];
        // Drop the quiet before and after speech: less audio, a smaller Whisper window, faster.
        NSRange speech = BoloSpeechRange(audio.bytes, count, (int)kRate);
        BoloWriteWav(wav, (const float *)audio.bytes + speech.location, speech.length, (int)kRate);
        NSString *err = nil;
        NSString *text = BoloTranscribeFile(cfg, wav, cfg.language, &err);
        [[NSFileManager defaultManager] removeItemAtPath:wav error:nil];
        dispatch_async(dispatch_get_main_queue(), ^{
            [self deliverTranscript:text error:err target:target seconds:ms / 1000.0 voiced:voiced];
        });
    });
}

- (void)deliverTranscript:(NSString *)text error:(NSString *)err target:(NSRunningApplication *)target seconds:(double)seconds voiced:(double)voiced {
    _cfg.contextText = nil;   // screen text is for this one dictation only
    if (!text) { [_hud showMessage:err ?: @"Transcription failed" for:4]; return; }
    // A stock silence phrase from a recording with barely any speech is Whisper guessing, not you talking.
    if (text.length && voiced < 0.35 && BoloIsSilencePhrase(text)) {
        PasteLog([NSString stringWithFormat:@"dropped \"%@\": only %.2f s of speech", text, voiced]);
        text = @"";
    }
    if (!text.length) { [_hud showMessage:@"Didn't catch any words" for:2]; return; }
    [_hud hide];
    _lastTranscript = text;
    _learnPending = text;
    [self appendHistory:text app:target.localizedName seconds:seconds];
    [_hub reloadIfVisible];
    [self pasteText:text];
}

// Whisper stays loaded for a few minutes after a dictation, then frees its memory.
- (void)scheduleServerUnload {
    if (!_server) return;
    NSUInteger g = ++_serverIdleGen;
    double minutes = MAX(0.5, _cfg.liveIdleMinutes);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(minutes * 60 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (self->_serverIdleGen == g && !self->_dictating && !self->_notesTranscribing && !self->_notesRunning) [self->_server stop];
    });
}

- (void)applicationWillTerminate:(NSNotification *)n { [_server stop]; }

- (NSString *)historyPath { return [[BoloConfig supportDir] stringByAppendingPathComponent:@"history.jsonl"]; }

- (void)appendHistory:(NSString *)text app:(NSString *)app seconds:(double)seconds {
    NSDictionary *row = @{@"time": [[NSISO8601DateFormatter new] stringFromDate:[NSDate date]], @"app": app ?: @"", @"text": text,
                          @"words": @(BoloWordCount(text)), @"seconds": @(round(seconds * 10) / 10)};
    NSMutableData *line = [[NSJSONSerialization dataWithJSONObject:row options:0 error:nil] mutableCopy];
    [line appendBytes:"\n" length:1];
    NSString *p = [self historyPath];
    if (![[NSFileManager defaultManager] fileExistsAtPath:p]) [[NSData data] writeToFile:p atomically:YES];
    NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:p];
    [fh seekToEndOfFile]; [fh writeData:line]; [fh closeFile];
    BoloTrackFeature(_cfg, @"dictation");
}

- (NSString *)hubDeleteDictationAt:(NSDate *)time text:(NSString *)text {
    NSString *p = [self historyPath];
    NSString *all = [NSString stringWithContentsOfFile:p encoding:NSUTF8StringEncoding error:nil];
    if (!all) return @"Couldn't read your dictation history.";
    NSMutableArray *lines = [[all componentsSeparatedByString:@"\n"] mutableCopy];
    NSISO8601DateFormatter *iso = [NSISO8601DateFormatter new];
    for (NSInteger i = (NSInteger)lines.count - 1; i >= 0; i--) {   // newest first, and only one line
        NSString *l = lines[(NSUInteger)i];
        if (!l.length) continue;
        NSDictionary *d = [NSJSONSerialization JSONObjectWithData:[l dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
        if (![d isKindOfClass:[NSDictionary class]] || ![d[@"text"] isEqual:text]) continue;
        NSDate *t = [d[@"time"] isKindOfClass:[NSString class]] ? [iso dateFromString:d[@"time"]] : nil;
        if (!t || fabs([t timeIntervalSinceDate:time]) > 1) continue;
        [lines removeObjectAtIndex:(NSUInteger)i];
        NSError *e = nil;
        if (![[lines componentsJoinedByString:@"\n"] writeToFile:p atomically:YES encoding:NSUTF8StringEncoding error:&e]) return e.localizedDescription;
        if ([_lastTranscript isEqualToString:text]) _lastTranscript = [self loadLastTranscript];
        return nil;
    }
    return @"That dictation wasn't found. It may already be gone.";
}

- (NSString *)hubTrashMeetingInDir:(NSString *)dir {
    if (_notesRunning && [[_notesDir stringByStandardizingPath] isEqualToString:[dir stringByStandardizingPath]])
        return @"These notes are still recording. Stop them first.";
    NSError *e = nil;
    if (![[NSFileManager defaultManager] trashItemAtURL:[NSURL fileURLWithPath:dir] resultingItemURL:nil error:&e]) return e.localizedDescription;
    return nil;
}

- (NSString *)loadLastTranscript {
    NSString *all = [NSString stringWithContentsOfFile:[self historyPath] encoding:NSUTF8StringEncoding error:nil];
    NSArray *lines = [all componentsSeparatedByString:@"\n"];
    for (NSString *l in lines.reverseObjectEnumerator) {
        if (!l.length) continue;
        NSDictionary *d = [NSJSONSerialization JSONObjectWithData:[l dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
        if ([d isKindOfClass:[NSDictionary class]] && [d[@"text"] length]) return d[@"text"];
    }
    return nil;
}

#pragma mark Paste at the cursor

// A short diary of paste attempts, so a failed paste can be explained afterwards.
static void PasteLog(NSString *line) {
    NSString *path = [[BoloConfig supportDir] stringByAppendingPathComponent:@"paste.log"];
    NSDictionary *attrs = [[NSFileManager defaultManager] attributesOfItemAtPath:path error:nil];
    if ([attrs fileSize] > 512 * 1024) [[NSFileManager defaultManager] removeItemAtPath:path error:nil];
    if (![[NSFileManager defaultManager] fileExistsAtPath:path]) [[NSData data] writeToFile:path atomically:YES];
    NSString *row = [NSString stringWithFormat:@"%@  %@\n", [[NSISO8601DateFormatter new] stringFromDate:[NSDate date]], line];
    NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:path];
    [fh seekToEndOfFile];
    [fh writeData:[row dataUsingEncoding:NSUTF8StringEncoding]];
    [fh closeFile];
}

// Electron apps (Claude, Slack, Notion, VS Code) keep their text boxes hidden from other
// apps until asked. Asking makes focus checks and edit-learning work in them.
- (void)exposeTextFieldsOf:(NSRunningApplication *)app {
    if (!app || !AXIsProcessTrusted()) return;
    AXUIElementRef el = AXUIElementCreateApplication(app.processIdentifier);
    AXUIElementSetAttributeValue(el, CFSTR("AXManualAccessibility"), kCFBooleanTrue);
    CFRelease(el);
}

- (AXError)focusedFieldError {
    if (!AXIsProcessTrusted()) return kAXErrorAPIDisabled;
    AXUIElementRef sys = AXUIElementCreateSystemWide();
    CFTypeRef focused = NULL;
    AXError e = AXUIElementCopyAttributeValue(sys, kAXFocusedUIElementAttribute, &focused);
    CFRelease(sys);
    if (focused) CFRelease(focused);
    return e;
}

- (void)pasteText:(NSString *)text {
    NSRunningApplication *front = NSWorkspace.sharedWorkspace.frontmostApplication;
    [self exposeTextFieldsOf:front];
    // Always try the paste. The "is a text box focused" check is only logged: many apps
    // answer "no" while you are typing in them, and trusting it blocked real pastes.
    PasteLog([NSString stringWithFormat:@"paste start: app=%@ (%@) focusCheck=%d chars=%lu",
              front.localizedName, front.bundleIdentifier, (int)[self focusedFieldError], (unsigned long)text.length]);
    NSPasteboard *pb = NSPasteboard.generalPasteboard;
    NSMutableArray *saved = [NSMutableArray array];
    for (NSPasteboardItem *item in pb.pasteboardItems) {
        NSMutableDictionary *d = [NSMutableDictionary dictionary];
        for (NSPasteboardType t in item.types) { NSData *data = [item dataForType:t]; if (data) d[t] = data; }
        [saved addObject:d];
    }
    _savedClipboard = saved;
    _pasteText = text;
    _pasteRequested = NO;
    _pastePostedAt = DBL_MAX;

    // The transcript is handed over lazily, so Bolo learns whether the app
    // actually took it. Marked concealed so clipboard managers skip it.
    NSPasteboardItem *item = [NSPasteboardItem new];
    [item setDataProvider:self forTypes:@[NSPasteboardTypeString]];
    [item setData:[NSData data] forType:@"org.nspasteboard.ConcealedType"];
    [item setData:[NSData data] forType:@"org.nspasteboard.TransientType"];
    [pb clearContents];
    [pb writeObjects:@[item]];
    _pasteChangeCount = pb.changeCount;

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 40 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        self->_pastePostedAt = CACurrentMediaTime();
        CGEventSourceRef src = CGEventSourceCreate(kCGEventSourceStateHIDSystemState);
        for (int down = 1; down >= 0; down--) {
            CGEventRef e = CGEventCreateKeyboardEvent(src, kVK_ANSI_V, down);
            CGEventSetFlags(e, kCGEventFlagMaskCommand);
            CGEventSetIntegerValueField(e, kCGEventSourceUserData, kBoloEventMarker);
            CGEventPost(kCGHIDEventTap, e);
            CFRelease(e);
        }
        if (src) CFRelease(src);
        // Check at 1.2 s; a busy app gets until 2.5 s before Bolo calls the paste failed.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 1200 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
            if (self->_pasteRequested) { [self finishPaste:text]; return; }
            PasteLog(@"paste: not taken after 1.2 s, waiting a little longer");
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 1300 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
                [self finishPaste:text];
            });
        });
    });
}

- (void)pasteboard:(NSPasteboard *)pb item:(NSPasteboardItem *)item provideDataForType:(NSPasteboardType)type {
    double now = CACurrentMediaTime();
    if (now >= _pastePostedAt) {
        if (!_pasteRequested) PasteLog([NSString stringWithFormat:@"paste: app took the text after %.0f ms", (now - _pastePostedAt) * 1000]);
        _pasteRequested = YES;
    } else {
        PasteLog(@"paste: clipboard read before Cmd+V (likely a clipboard manager)");
    }
    [item setString:_pasteText ?: @"" forType:type];
}

- (void)pasteboardFinishedWithDataProvider:(NSPasteboard *)pb {}

- (void)finishPaste:(NSString *)text {
    NSPasteboard *pb = NSPasteboard.generalPasteboard;
    if (_pasteRequested) {
        // Put back whatever was on the clipboard, unless the user copied something new meanwhile.
        if (pb.changeCount == _pasteChangeCount) {
            [pb clearContents];
            NSMutableArray *items = [NSMutableArray array];
            for (NSDictionary *d in _savedClipboard) {
                NSPasteboardItem *it = [NSPasteboardItem new];
                for (NSPasteboardType t in d) [it setData:d[t] forType:t];
                [items addObject:it];
            }
            if (items.count) [pb writeObjects:items];
        }
        NSString *learn = _learnPending;
        _learnPending = nil;
        if (learn) [self startWatchingEditsOf:learn];
        return;
    }
    _learnPending = nil;
    PasteLog([NSString stringWithFormat:@"paste FAILED: front app now %@, showing copy card", NSWorkspace.sharedWorkspace.frontmostApplication.localizedName]);
    [self showCopyFallback:text reason:@"The app didn't accept the paste. The text is on your clipboard, so Cmd+V will work."];
}

#pragma mark Learning from edits

// Reads the text of whatever text box has focus. The caller releases *elementOut.
- (NSString *)focusedValue:(AXUIElementRef *)elementOut {
    AXUIElementRef sys = AXUIElementCreateSystemWide();
    CFTypeRef focused = NULL;
    NSString *value = nil;
    if (AXUIElementCopyAttributeValue(sys, kAXFocusedUIElementAttribute, &focused) == kAXErrorSuccess && focused) {
        CFTypeRef v = NULL;
        if (AXUIElementCopyAttributeValue((AXUIElementRef)focused, kAXValueAttribute, &v) == kAXErrorSuccess && v) {
            if (CFGetTypeID(v) == CFStringGetTypeID()) value = [(__bridge NSString *)v copy];
            CFRelease(v);
        }
        if (elementOut) *elementOut = (AXUIElementRef)focused; else CFRelease(focused);
    }
    CFRelease(sys);
    return value;
}

// After a dictation lands, keep an eye on that text box for up to two minutes. If you
// fix a misheard word there, Bolo remembers the fix.
- (void)startWatchingEditsOf:(NSString *)dictated {
    [self finishWatching];
    if (!_cfg.learnEdits || !AXIsProcessTrusted()) return;
    AXUIElementRef el = NULL;
    NSString *value = [self focusedValue:&el];
    // Apps that don't expose their text (some Electron and web apps) can't be watched.
    if (!value || [value rangeOfString:dictated].location == NSNotFound) { if (el) CFRelease(el); return; }
    _watchEl = el;
    _watchDictated = dictated;
    _watchBefore = value;
    _watchLast = value;
    _watchStart = _watchChanged = [NSDate date];
    __weak typeof(self) weakSelf = self;
    _watchTimer = [NSTimer scheduledTimerWithTimeInterval:2 repeats:YES block:^(__unused NSTimer *t) { [weakSelf watchTick]; }];
}

- (void)watchTick {
    AXUIElementRef el = NULL;
    NSString *value = [self focusedValue:&el];
    BOOL same = el && _watchEl && CFEqual(el, _watchEl);
    if (el) CFRelease(el);
    if (!same) { [self finishWatching]; return; }   // you moved on: judge the edits made so far
    // The box was sent or cleared (Slack, Messages): keep the last version you were editing.
    if (!value || value.length < _watchBefore.length / 2) { [self finishWatching]; return; }
    NSDate *now = [NSDate date];
    if (![value isEqualToString:_watchLast]) { _watchLast = value; _watchChanged = now; }
    BOOL settled = ![_watchLast isEqualToString:_watchBefore] && [now timeIntervalSinceDate:_watchChanged] > 8;
    if (settled || [now timeIntervalSinceDate:_watchStart] > 120) [self finishWatching];
}

- (void)finishWatching {
    if (!_watchTimer && !_watchEl) return;
    [_watchTimer invalidate]; _watchTimer = nil;
    if (_watchEl) { CFRelease(_watchEl); _watchEl = NULL; }
    NSString *dictated = _watchDictated, *before = _watchBefore, *after = _watchLast;
    _watchDictated = _watchBefore = _watchLast = nil;
    if (!dictated || !before || !after || [after isEqualToString:before]) return;
    NSArray *pairs = BoloLearnCorrections(dictated, before, after);
    if (!pairs.count) return;
    NSMutableDictionary *rep = [_cfg.replacements mutableCopy] ?: [NSMutableDictionary dictionary];
    NSMutableArray *words = [_cfg.dictionary mutableCopy] ?: [NSMutableArray array];
    NSMutableArray *hints = [_cfg.contextOnlyWords mutableCopy] ?: [NSMutableArray array];
    NSMutableArray *kept = [NSMutableArray array];
    for (NSDictionary *p in pairs) {
        NSString *verdict = BoloCorrectionVerdict(p[@"from"], p[@"to"]);
        PasteLog([NSString stringWithFormat:@"learn: %@ to %@ -> %@", p[@"from"], p[@"to"], verdict]);
        if ([verdict isEqualToString:@"learn"]) {
            rep[[p[@"from"] lowercaseString]] = p[@"to"];
            if (![words containsObject:p[@"to"]] && words.count < 200) [words addObject:p[@"to"]];
            [kept addObject:p];
        } else if ([verdict isEqualToString:@"hint"]) {
            if (![hints containsObject:p[@"to"]] && hints.count < 200) [hints addObject:p[@"to"]];
            [kept addObject:p];
        }
    }
    if (!kept.count) return;
    _cfg.replacements = rep;
    _cfg.dictionary = words;
    _cfg.contextOnlyWords = hints;
    [_cfg save];
    NSDictionary *first = kept.firstObject;
    NSString *more = kept.count > 1 ? [NSString stringWithFormat:@" (and %lu more)", (unsigned long)kept.count - 1] : @"";
    BOOL hintOnly = [BoloCorrectionVerdict(first[@"from"], first[@"to"]) isEqualToString:@"hint"];
    [_hud showMessage:hintOnly ? [NSString stringWithFormat:@"Learned %@, used when it's on screen%@", first[@"to"], more]
                               : [NSString stringWithFormat:@"Learned: %@ to %@%@", first[@"from"], first[@"to"], more] for:3];
    [_hub reloadIfVisible];
}

// The safety net: the words are never lost, even when typing fails.
- (void)showCopyFallback:(NSString *)text reason:(NSString *)reason {
    NSPasteboard *pb = NSPasteboard.generalPasteboard;
    [pb clearContents];
    [pb setString:text forType:NSPasteboardTypeString];
    [Card showTitle:@"Couldn't type it here" body:reason note:nil text:text
            buttons:@[@"Copy", @"Close"] timeout:60 timeoutChoice:1
            handler:^(NSInteger choice) {
        if (choice == 0) {
            [NSPasteboard.generalPasteboard clearContents];
            [NSPasteboard.generalPasteboard setString:text forType:NSPasteboardTypeString];
            [self->_hud showMessage:@"Copied" for:1.2];
        }
    }];
}

- (void)pasteLast {
    if (!_lastTranscript.length) { [_hud showMessage:@"Nothing dictated yet" for:1.5]; return; }
    [self pasteText:_lastTranscript];
}

- (void)copyLast {
    if (!_lastTranscript.length) { [_hud showMessage:@"Nothing dictated yet" for:1.5]; return; }
    [NSPasteboard.generalPasteboard clearContents];
    [NSPasteboard.generalPasteboard setString:_lastTranscript forType:NSPasteboardTypeString];
    [_hud showMessage:@"Last transcript copied" for:1.5];
}

#pragma mark Transforms

- (NSInteger)transformIndexForKeycode:(CGKeyCode)key {
    NSDictionary *digits = @{@(kVK_ANSI_1): @"1", @(kVK_ANSI_2): @"2", @(kVK_ANSI_3): @"3", @(kVK_ANSI_4): @"4",
                             @(kVK_ANSI_5): @"5", @(kVK_ANSI_6): @"6", @(kVK_ANSI_7): @"7", @(kVK_ANSI_8): @"8", @(kVK_ANSI_9): @"9"};
    NSString *d = digits[@(key)];
    if (!d) return -1;
    NSArray *ts = _cfg.transforms;
    for (NSUInteger i = 0; i < ts.count; i++)
        if ([[ts[i][@"key"] description] isEqualToString:d]) return (NSInteger)i;
    return -1;
}

static void PostCommandKey(CGKeyCode key) {
    CGEventSourceRef src = CGEventSourceCreate(kCGEventSourceStateHIDSystemState);
    for (int down = 1; down >= 0; down--) {
        CGEventRef e = CGEventCreateKeyboardEvent(src, key, down);
        CGEventSetFlags(e, kCGEventFlagMaskCommand);
        CGEventSetIntegerValueField(e, kCGEventSourceUserData, kBoloEventMarker);
        CGEventPost(kCGHIDEventTap, e);
        CFRelease(e);
    }
    if (src) CFRelease(src);
}

- (NSString *)selectedTextViaAX {
    if (!AXIsProcessTrusted()) return nil;
    AXUIElementRef sys = AXUIElementCreateSystemWide();
    CFTypeRef focused = NULL;
    NSString *result = nil;
    if (AXUIElementCopyAttributeValue(sys, kAXFocusedUIElementAttribute, &focused) == kAXErrorSuccess && focused) {
        CFTypeRef sel = NULL;
        if (AXUIElementCopyAttributeValue((AXUIElementRef)focused, kAXSelectedTextAttribute, &sel) == kAXErrorSuccess && sel) {
            if (CFGetTypeID(sel) == CFStringGetTypeID()) result = [(__bridge NSString *)sel copy];
            CFRelease(sel);
        }
        CFRelease(focused);
    }
    CFRelease(sys);
    return result;
}

// Browsers and Electron apps often hide the selection from accessibility, so fall
// back to copying it with Cmd+C and then putting the clipboard back as it was.
- (void)selectedTextWithCompletion:(void (^)(NSString *text))done {
    NSString *ax = [self selectedTextViaAX];
    if (ax.length) { done(ax); return; }
    NSPasteboard *pb = NSPasteboard.generalPasteboard;
    NSMutableArray *saved = [NSMutableArray array];
    for (NSPasteboardItem *item in pb.pasteboardItems) {
        NSMutableDictionary *d = [NSMutableDictionary dictionary];
        for (NSPasteboardType t in item.types) { NSData *data = [item dataForType:t]; if (data) d[t] = data; }
        [saved addObject:d];
    }
    NSInteger before = pb.changeCount;
    PostCommandKey(kVK_ANSI_C);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 300 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        NSString *copied = pb.changeCount != before ? [pb stringForType:NSPasteboardTypeString] : nil;
        if (pb.changeCount != before) {
            [pb clearContents];
            NSMutableArray *items = [NSMutableArray array];
            for (NSDictionary *d in saved) {
                NSPasteboardItem *it = [NSPasteboardItem new];
                for (NSPasteboardType t in d) [it setData:d[t] forType:t];
                [items addObject:it];
            }
            if (items.count) [pb writeObjects:items];
        }
        done(copied);
    });
}

- (void)runTransformAtIndex:(NSUInteger)i {
    if (_transforming || i >= _cfg.transforms.count) return;
    NSDictionary *t = _cfg.transforms[i];
    NSString *name = t[@"name"] ?: @"Transform";
    if (_dictating) { _ks = KSIdle; [self finishDictation:NO]; }
    _transforming = YES;
    BoloConfig *cfg = _cfg;
    [self selectedTextWithCompletion:^(NSString *selected) {
        NSString *text = [selected stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (!text.length) {
            self->_transforming = NO;
            [self->_hud showMessage:[NSString stringWithFormat:@"Select some text first, then run %@", name] for:2.5];
            return;
        }
        [self->_hud showWorking:name];
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            NSString *err = nil;
            NSString *out = BoloTransformText(cfg, text, t[@"prompt"] ?: @"Improve this text.", t[@"model"] ?: cfg.transformModel, &err);
            dispatch_async(dispatch_get_main_queue(), ^{
                self->_transforming = NO;
                [self->_hud hide];
                if (!out.length) {
                    [Card showTitle:[NSString stringWithFormat:@"%@ didn't run", name] body:err ?: @"No result came back."
                               note:nil text:nil buttons:@[@"OK"] timeout:20 timeoutChoice:0 handler:nil];
                    return;
                }
                self->_lastTranscript = out;   // so "paste last" and "copy last" offer the result too
                [self pasteText:out];          // the selection is still active, so this replaces it
            });
        });
    }];
}

#pragma mark Window and floating bar

- (NSArray<NSDictionary *> *)hubHistoryRows { return BoloLoadHistory([self historyPath], 2000); }
- (NSArray<NSDictionary *> *)hubTransforms { return _cfg.transforms ?: @[]; }
- (NSString *)hubTransformKeyLabel {
    if (!_modifierMode) return nil;
    NSDictionary *m = @{@"fn": @"fn", @"right_option": @"⌥ Right", @"right_command": @"⌘ Right"};
    return m[_cfg.hotkey.lowercaseString];
}
- (NSString *)hubHotkeyName { return [self hotkeyName]; }
- (void)hubCopyText:(NSString *)text {
    [NSPasteboard.generalPasteboard clearContents];
    [NSPasteboard.generalPasteboard setString:text forType:NSPasteboardTypeString];
    [_hud showMessage:@"Copied" for:1.2];
}
- (void)hubRunTransformAtIndex:(NSUInteger)index { [self runTransformAtIndex:index]; }
- (void)hubToggleHandsFree {
    if (_dictating) { _ks = KSIdle; [self finishDictation:YES]; return; }
    _ks = KSLocked;
    [self startDictation];
}
- (void)hubOpenWindow { [_hub show]; }
- (void)hubOpenSettings { [self openSettings]; }
- (void)hubSetModel:(NSString *)model forTransformAtIndex:(NSUInteger)i {
    NSMutableArray *ts = [_cfg.transforms mutableCopy];
    if (i >= ts.count) return;
    NSMutableDictionary *t = [ts[i] mutableCopy];
    t[@"model"] = model;
    ts[i] = t;
    _cfg.transforms = ts;
    [_cfg save];
}
- (NSString *)hubSummaryModel { return _cfg.claudeModel; }
- (void)hubSetSummaryModel:(NSString *)model { _cfg.claudeModel = model; [_cfg save]; }
- (NSDictionary *)hubNotesState {
    return @{@"running": @(_notesRunning), @"title": _notesTitle ?: @"Meeting", @"start": _notesStart ?: [NSDate date], @"dir": _notesRunning && _notesDir ? _notesDir : @""};
}
- (void)hubStartNotes { [self startNotesManually]; }
- (void)hubStopNotes { [self stopNotes]; }
- (NSString *)hubNotesFolder { return [_cfg expand:_cfg.notesFolder]; }
- (BOOL)hubMeetingDetection { return _cfg.meetingDetection; }
- (void)hubSetMeetingDetection:(BOOL)on { _cfg.meetingDetection = on; [_cfg save]; }
- (NSDictionary<NSString *, NSString *> *)hubCorrections { return _cfg.replacements ?: @{}; }
- (NSArray<NSString *> *)hubDictionaryWords { return _cfg.dictionary ?: @[]; }
- (void)hubRemoveCorrection:(NSString *)from {
    NSMutableDictionary *rep = [_cfg.replacements mutableCopy];
    [rep removeObjectForKey:from];
    _cfg.replacements = rep;
    [_cfg save];
}
- (void)hubRegenerateSummaryInDir:(NSString *)dir completion:(void (^)(NSString *))done {
    BoloConfig *cfg = _cfg;
    SetNotesStage(dir, @"notes");
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSString *md = [NSString stringWithContentsOfFile:[dir stringByAppendingPathComponent:@"transcript.md"] encoding:NSUTF8StringEncoding error:nil];
        NSString *err = nil;
        if (!md.length) err = @"This meeting has no transcript yet.";
        else if (!WriteStructuredSummary(cfg, dir, md, &err) && !err) err = @"No summary came back.";
        SetNotesStage(dir, nil);
        dispatch_async(dispatch_get_main_queue(), ^{ if (!err) [self hubPathUnlocks]; done(err); });
    });
}
- (void)hubOrganiseMeetings:(NSArray<NSDictionary *> *)meetings folders:(NSArray<NSString *> *)folders
                 completion:(void (^)(NSArray<NSDictionary *> *, NSString *))done {
    BoloConfig *cfg = _cfg;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSMutableArray *items = [NSMutableArray array];
        for (NSDictionary *m in meetings) {
            NSData *js = [NSData dataWithContentsOfFile:[m[@"dir"] stringByAppendingPathComponent:@"summary.json"]];
            NSDictionary *sum = js ? [NSJSONSerialization JSONObjectWithData:js options:0 error:nil] : nil;
            NSString *overview = [sum isKindOfClass:[NSDictionary class]] && [sum[@"overview"] isKindOfClass:[NSString class]] ? sum[@"overview"] : @"";
            [items addObject:@{@"dir": m[@"dir"], @"title": m[@"title"] ?: @"", @"date": m[@"date"] ?: [NSDate date], @"overview": overview}];
        }
        NSString *err = nil;
        NSArray *plan = BoloOrganiseMeetings(cfg, items, folders, &err);
        dispatch_async(dispatch_get_main_queue(), ^{ done(plan, err); });
    });
}
- (void)hubAsk:(NSString *)question meetings:(NSArray<NSDictionary *> *)meetings completion:(void (^)(NSDictionary *, NSString *))done {
    BoloConfig *cfg = _cfg;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSString *err = nil;
        NSDictionary *result = BoloAskMeetings(cfg, question, meetings, &err);
        dispatch_async(dispatch_get_main_queue(), ^{ done(result, err); });
    });
}
#pragma mark Voice gym

- (NSString *)hubStartRep {
    if (_repWav) return @"Already recording.";
    NSDateFormatter *f = [NSDateFormatter new]; f.dateFormat = @"yyyyMMdd-HHmmss";
    _repDir = [[[BoloConfig supportDir] stringByAppendingPathComponent:@"gym"] stringByAppendingPathComponent:[f stringFromDate:[NSDate date]]];
    [[NSFileManager defaultManager] createDirectoryAtPath:_repDir withIntermediateDirectories:YES attributes:nil error:nil];
    WavStream *w = [[WavStream alloc] initWithPath:[_repDir stringByAppendingPathComponent:@"me.wav"]];
    BoloLiveMeter *meter = [BoloLiveMeter new];
    NSString *err = [[AudioIn shared] addSink:^(const float *s, NSUInteger n, double t) { [w append:s count:n hostTime:t]; [meter appendSamples:s count:n]; } forKey:@"rep"];
    if (err) { [[NSFileManager defaultManager] removeItemAtPath:_repDir error:nil]; _repDir = nil; return err; }
    _repWav = w;
    _repMeter = meter;
    return nil;
}

- (NSDictionary *)hubLiveRepSnapshot { return [_repMeter snapshot]; }

- (WavStream *)endRepRecording {
    [[AudioIn shared] removeSinkForKey:@"rep"];
    WavStream *w = _repWav;
    _repWav = nil;
    _repMeter = nil;
    [w close];
    return w;
}

- (void)hubCancelRep {
    if (!_repWav) return;
    [self endRepRecording];
    [[NSFileManager defaultManager] removeItemAtPath:_repDir error:nil];
    _repDir = nil;
}

- (void)hubFinishRep:(NSDictionary *)rep completion:(void (^)(NSDictionary *, NSString *))done {
    if (!_repWav) { done(nil, @"Nothing was recording."); return; }
    WavStream *w = [self endRepRecording];
    NSString *dir = _repDir;
    _repDir = nil;
    BoloConfig *cfg = _cfg;
    double seconds = w.frames / (double)kRate;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSString *err = nil;
        NSMutableDictionary *result = nil;
        if (seconds < 3) err = @"That was too short to measure. Try again and speak for at least a few seconds.";
        else {
            // Breath drills ("ahh", hums) have no words: skip Whisper and measure the whole recording as one stretch of voice.
            BOOL transcribe = !rep[@"transcribe"] || [rep[@"transcribe"] boolValue];
            NSArray *segs = transcribe ? (BoloTranscribeSegments(cfg, w.path, cfg.language, &err) ?: @[]) : @[];
            if (!transcribe) segs = @[@{@"start": @0, @"end": @(seconds * 1000), @"text": @""}];
            NSMutableArray *mine = [NSMutableArray array], *words = [NSMutableArray array];
            for (NSDictionary *sg in segs) {
                [mine addObject:@{@"start": sg[@"start"], @"end": sg[@"end"], @"text": sg[@"text"], @"speaker": @"Me"}];
                [words addObject:sg[@"text"]];
            }
            NSString *transcript = [words componentsJoinedByString:@" "];
            if (!transcript.length && transcribe && !err) err = @"Bolo didn't catch any speech. Check the microphone and try again.";
            if (transcript.length || !transcribe) {
                err = nil;
                [[NSJSONSerialization dataWithJSONObject:mine options:0 error:nil] writeToFile:[dir stringByAppendingPathComponent:@"segments.json"] atomically:YES];
                NSDictionary *voice = BoloVoiceMetrics(dir);
                BOOL lesson = [rep[@"lessonId"] length] > 0;
                // Pause lessons check each number or sentence, so they need a time for every word.
                NSString *beats = rep[@"targets"][@"beats"];
                if (lesson && [beats length] && transcribe) {
                    NSArray *wordTimes = BoloTranscribeWords(cfg, w.path, cfg.language, nil);
                    if (wordTimes.count) {
                        NSMutableDictionary *mv = [voice mutableCopy] ?: [NSMutableDictionary dictionary];
                        mv[@"beatCheck"] = BoloBeatCheck(w.path, wordTimes, beats);
                        voice = mv;
                    }
                }
                NSArray *targets = lesson ? BoloTargetsFromSpec(rep[@"targets"], voice, transcript, seconds, [rep[@"limit"] doubleValue])
                                          : BoloGymTargets(rep[@"skill"], voice, transcript, seconds, [rep[@"limit"] doubleValue]);
                result = [@{@"transcript": transcript, @"seconds": @(seconds), @"targets": targets} mutableCopy];
                if (voice) result[@"voice"] = voice;
                if (voice[@"beatCheck"]) result[@"beatCheck"] = voice[@"beatCheck"];
                if ([rep[@"needsClaude"] boolValue] && BoloWordCount(transcript) >= 5) {
                    NSString *cerr = nil;
                    NSDictionary *fb = BoloCoachRep(cfg, rep, transcript, voice ? BoloVoiceSummaryLine(voice) : nil, &cerr);
                    if (fb) result[@"feedback"] = fb; else result[@"feedbackError"] = cerr ?: @"No feedback came back.";
                }
                NSUInteger met = 0;
                for (NSDictionary *t in targets) if ([t[@"met"] boolValue]) met++;
                NSMutableDictionary *entry = [@{@"date": [NSDate date], @"kind": @"rep", @"skill": rep[@"skill"], @"title": rep[@"title"],
                                                @"prompt": rep[@"prompt"], @"seconds": @(round(seconds)), @"transcript": transcript,
                                                @"targetsMet": @(met), @"targetsTotal": @(targets.count)} mutableCopy];
                if ([result[@"feedback"][@"score"] isKindOfClass:[NSNumber class]]) entry[@"score"] = result[@"feedback"][@"score"];
                if ([rep[@"fromCall"] length]) entry[@"fromCall"] = rep[@"fromCall"];
                if (voice[@"me"][@"wpm"]) entry[@"wpm"] = voice[@"me"][@"wpm"];
                if (voice[@"me"][@"pitchRangeSt"]) entry[@"pitchRangeSt"] = voice[@"me"][@"pitchRangeSt"];
                if (voice[@"me"][@"pausesPerMin"]) entry[@"pausesPerMin"] = voice[@"me"][@"pausesPerMin"];
                if (transcript.length) entry[@"hedges"] = BoloTranscriptStats([@"**[00:00:00] Me:** " stringByAppendingString:transcript])[@"hedges"];
                if (lesson) {
                    BOOL passed = BoloLessonPassed(rep, targets, result[@"feedback"]);
                    entry[@"lessonId"] = rep[@"lessonId"];
                    entry[@"passed"] = @(passed);
                    result[@"passed"] = @(passed);
                }
                result[@"xp"] = @(BoloGymEntryXP(entry));
                BoloAppendGymLog(entry, nil);
                BoloTrackFeature(cfg, lesson ? @"gym_lesson" : @"gym_rep");
            }
        }
        // The recording was only needed for measuring; the log keeps the words and numbers.
        [[NSFileManager defaultManager] removeItemAtPath:dir error:nil];
        dispatch_async(dispatch_get_main_queue(), ^{ done(result, result ? nil : err); });
    });
}

- (void)hubLogWarmup { BoloAppendGymLog(@{@"date": [NSDate date], @"kind": @"warmup"}, nil); }
- (void)hubLogBonus { BoloAppendGymLog(@{@"date": [NSDate date], @"kind": @"bonus"}, nil); }
- (NSDictionary *)hubGymSettings {
    return @{@"path": _cfg.gymPath ?: @"", @"goal": @(_cfg.dailyGoalXP), @"reminder": @(_cfg.gymReminder), @"time": _cfg.gymReminderTime ?: @"18:30"};
}
- (void)hubSetGymPath:(NSString *)path { _cfg.gymPath = path; [_cfg save]; }

- (NSDictionary *)unlockState {
    return @{@"recommended": _cfg.gymRecommended ?: @"", @"unlocked": _cfg.gymUnlocked ?: @[], @"choice": _cfg.gymUnlockChoice ?: @"",
             @"since": [NSDate dateWithTimeIntervalSince1970:_cfg.gymUnlockSince]};
}

static NSString *PathName(NSString *pid) {
    for (NSDictionary *p in BoloGymPaths()) if ([p[@"id"] isEqualToString:pid]) return p[@"name"];
    return pid;
}

// Works out which paths are open and saves any that just opened, so an unlock never goes back.
- (NSDictionary *)hubPathUnlocks {
    NSArray *history = BoloLoadCoachHistory([_cfg expand:_cfg.notesFolder]);
    NSDictionary *u = BoloPathUnlocks(history, [self unlockState]);
    NSString *msg = nil;
    if (!_cfg.gymRecommended.length && [u[@"recommended"] length]) {
        _cfg.gymRecommended = u[@"recommended"];
        msg = [NSString stringWithFormat:@"Your meetings unlocked a path: %@", PathName(u[@"recommended"])];
    }
    if ([u[@"choiceDone"] boolValue]) {
        _cfg.gymUnlocked = [(_cfg.gymUnlocked ?: @[]) arrayByAddingObject:u[@"choice"]];
        msg = [NSString stringWithFormat:@"Unlocked: %@", PathName(u[@"choice"])];
        _cfg.gymUnlockChoice = @"";
    }
    if (!msg) return u;
    [_cfg save];
    [_hud showMessage:msg for:4];
    return BoloPathUnlocks(history, [self unlockState]);
}

- (void)hubChooseUnlock:(NSString *)pathId {
    _cfg.gymUnlockChoice = pathId ?: @"";
    _cfg.gymUnlockSince = [[NSDate date] timeIntervalSince1970];
    [_cfg save];
}

- (NSDictionary *)hubSetupFacts { return BoloSetupFacts(_cfg); }
- (BOOL)hubSpeechReady {
    NSFileManager *fm = [NSFileManager defaultManager];
    return [fm isExecutableFileAtPath:[_cfg expand:_cfg.whisperCli]] && [fm fileExistsAtPath:[_cfg expand:_cfg.model]];
}
- (void)hubTestAIEngine:(void (^)(NSString *))done {
    BoloConfig *cfg = _cfg;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSString *err = BoloTestAIEngine(cfg);
        dispatch_async(dispatch_get_main_queue(), ^{ done(err); });
    });
}
- (NSDictionary *)hubSettings {
    NSString *h = [_cfg.hotkey.lowercaseString stringByReplacingOccurrencesOfString:@" " withString:@""] ?: @"r";
    return @{@"hotkey": h, @"language": _cfg.language ?: @"auto", @"goal": @((NSInteger)_cfg.dailyGoalXP),
             @"reminder": @(_cfg.gymReminder), @"time": _cfg.gymReminderTime ?: @"18:30",
             @"coachModel": _cfg.coachModel ?: @"", @"summaryModel": _cfg.claudeModel ?: @"",
             @"detect": @(_cfg.meetingDetection), @"learn": @(_cfg.learnEdits), @"autoCoach": @(_cfg.autoCoach),
             @"screenContext": @(_cfg.screenContext), @"sounds": @(_cfg.sounds), @"floatingBar": @(_cfg.showFloatingBar),
             @"aiEngine": _cfg.aiEngine ?: @"claude", @"aiProblem": BoloAIEngineProblem(_cfg) ?: @"",
             @"ollamaModel": _cfg.ollamaModel ?: @"",
             @"ollamaModels": [_cfg.aiEngine isEqualToString:@"ollama"] ? BoloOllamaModels(_cfg) : @[],
             @"codexModel": _cfg.codexModel ?: @"", @"codexModels": BoloCodexModels(),
             @"userName": _cfg.userName ?: @"", @"userRole": _cfg.userRole ?: @"", @"userGoals": _cfg.userGoals ?: @"",
             @"onboarded": @(_cfg.onboarded), @"analytics": @(_cfg.analytics),
             @"autoStart": @(_cfg.autoStartNotes), @"endAction": _cfg.meetingEndAction ?: @"ask",
             @"maxHours": @((NSInteger)round(_cfg.meetingMaxHours)), @"openNotes": @(_cfg.openNotesWhenReady),
             @"notesShortcut": _cfg.meetingShortcut ?: @"", @"hideCapture": @(_cfg.hideFromScreenShare),
             @"neverAsk": _cfg.neverAskApps ?: @[], @"notesFolder": [[_cfg expand:_cfg.notesFolder] stringByAbbreviatingWithTildeInPath]};
}

- (void)hubSetSetting:(NSString *)key value:(id)value {
    BOOL on = [value respondsToSelector:@selector(boolValue)] && [value boolValue];
    NSString *str = [value isKindOfClass:[NSString class]] ? value : @"";
    if ([key isEqualToString:@"hotkey"] && str.length) {
        _cfg.hotkey = str; [_cfg save];
        _ks = KSIdle;
        [self applyHotkeyConfig];
        [_bar reload];
        [_hud showMessage:[NSString stringWithFormat:@"Hold %@ to dictate", [self hotkeyName]] for:2];
    } else if ([key isEqualToString:@"language"] && str.length) {
        _cfg.language = str; [_cfg save];
        [_server stop]; _server = nil;   // the next dictation starts Whisper with the new language
    } else if ([key isEqualToString:@"goal"]) {
        _cfg.dailyGoalXP = [value doubleValue]; [_cfg save];
    } else if ([key isEqualToString:@"reminder"]) {
        [self hubSetGymReminder:on time:_cfg.gymReminderTime ?: @"18:30"];
    } else if ([key isEqualToString:@"time"] && str.length) {
        [self hubSetGymReminder:_cfg.gymReminder time:str];
    } else if ([key isEqualToString:@"aiEngine"] && ([str isEqualToString:@"claude"] || [str isEqualToString:@"codex"] || [str isEqualToString:@"ollama"])) {
        _cfg.aiEngine = str; [_cfg save];
    } else if ([key isEqualToString:@"ollamaModel"]) {
        _cfg.ollamaModel = str; [_cfg save];
    } else if ([key isEqualToString:@"codexModel"]) {
        _cfg.codexModel = str; [_cfg save];
    } else if ([key isEqualToString:@"whisperCli"] && [[NSFileManager defaultManager] isExecutableFileAtPath:str]) {
        _cfg.whisperCli = str; [_cfg save];
        [_server stop]; _server = nil;
    } else if ([key isEqualToString:@"coachModel"] && str.length) {
        [self hubSetCoachModel:str];
    } else if ([key isEqualToString:@"summaryModel"] && str.length) {
        [self hubSetSummaryModel:str];
    } else if ([key isEqualToString:@"detect"]) {
        [self hubSetMeetingDetection:on];
    } else if ([key isEqualToString:@"learn"]) {
        [self hubSetLearnEdits:on];
    } else if ([key isEqualToString:@"autoCoach"]) {
        _cfg.autoCoach = on; [_cfg save];
    } else if ([key isEqualToString:@"screenContext"]) {
        _cfg.screenContext = on; [_cfg save];
    } else if ([key isEqualToString:@"sounds"]) {
        _cfg.sounds = on; [_cfg save];
    } else if ([key isEqualToString:@"userName"]) {
        NSString *old = _cfg.userName ?: @"";
        _cfg.userName = str;
        // Whisper should spell your own name right from day one.
        NSMutableArray *words = [(_cfg.dictionary ?: @[]) mutableCopy];
        if (old.length && ![old isEqualToString:str]) [words removeObject:old];
        if (str.length && ![words containsObject:str]) [words insertObject:str atIndex:0];
        _cfg.dictionary = words;
        [_cfg save];
    } else if ([key isEqualToString:@"userRole"]) {
        _cfg.userRole = str; [_cfg save];
    } else if ([key isEqualToString:@"userGoals"]) {
        _cfg.userGoals = str; [_cfg save];
    } else if ([key isEqualToString:@"analytics"]) {
        _cfg.analytics = on; [_cfg save];
    } else if ([key isEqualToString:@"onboarded"]) {
        if (on && !_cfg.onboarded) BoloTrackEvent(_cfg, @"setup_completed", nil);
        _cfg.onboarded = on; [_cfg save];
        if (on) {
            [self installTap];
            [_hub reloadIfVisible];
        }
    } else if ([key isEqualToString:@"autoStart"]) {
        _cfg.autoStartNotes = on; [_cfg save];
    } else if ([key isEqualToString:@"endAction"] && ([str isEqualToString:@"ask"] || [str isEqualToString:@"stop"] || [str isEqualToString:@"keep"])) {
        _cfg.meetingEndAction = str; [_cfg save];
    } else if ([key isEqualToString:@"maxHours"] && [value doubleValue] >= 1) {
        _cfg.meetingMaxHours = [value doubleValue]; [_cfg save];   // applies from the next meeting
    } else if ([key isEqualToString:@"openNotes"]) {
        _cfg.openNotesWhenReady = on; [_cfg save];
    } else if ([key isEqualToString:@"notesShortcut"] && ([str isEqualToString:@""] || [str isEqualToString:@"opt+m"] || [str isEqualToString:@"ctrl+opt+m"])) {
        _cfg.meetingShortcut = str; [_cfg save];
        if (str.length) [_hud showMessage:[NSString stringWithFormat:@"Press %@ to start or stop notes", [str isEqualToString:@"opt+m"] ? @"Option + M" : @"Control + Option + M"] for:2];
    } else if ([key isEqualToString:@"hideCapture"]) {
        _cfg.hideFromScreenShare = on; [_cfg save];
        BoloHideFromCapture = on;
        BoloApplyCapturePrivacy();
    } else if ([key isEqualToString:@"askAgain"] && str.length) {
        NSMutableArray *apps = [(_cfg.neverAskApps ?: @[]) mutableCopy];
        [apps removeObject:str];
        _cfg.neverAskApps = apps; [_cfg save];
    } else if ([key isEqualToString:@"notesFolder"] && str.length) {
        _cfg.notesFolder = [str stringByAbbreviatingWithTildeInPath]; [_cfg save];
        [_hub reloadIfVisible];
    } else if ([key isEqualToString:@"floatingBar"]) {
        _cfg.showFloatingBar = on; [_cfg save];
        if (on) [_bar show]; else [_bar hide];
    }
}
- (void)hubSetGymReminder:(BOOL)on time:(NSString *)time {
    _cfg.gymReminder = on; _cfg.gymReminderTime = time; [_cfg save];
    if (on) [self requestNotificationPermission];
}

#pragma mark Practice reminder

// One nudge a day, at the chosen time, only if you haven't practised yet. Never while meeting notes are recording.
- (void)setUpGymReminder {
    UNUserNotificationCenter.currentNotificationCenter.delegate = self;
    if (_cfg.gymReminder) [self requestNotificationPermission];
    _gymTimer = [NSTimer scheduledTimerWithTimeInterval:60 target:self selector:@selector(gymReminderTick) userInfo:nil repeats:YES];
}

- (void)requestNotificationPermission {
    [UNUserNotificationCenter.currentNotificationCenter requestAuthorizationWithOptions:UNAuthorizationOptionAlert | UNAuthorizationOptionSound
                                                                      completionHandler:^(__unused BOOL granted, __unused NSError *e) {}];
}

static NSString *ReminderStampPath(void) { return [[BoloConfig supportDir] stringByAppendingPathComponent:@"gym-reminded.txt"]; }

- (void)gymReminderTick {
    if (!_cfg.gymReminder || _notesRunning) return;
    NSDateFormatter *df = [NSDateFormatter new]; df.dateFormat = @"yyyy-MM-dd";
    NSString *today = [df stringFromDate:[NSDate date]];
    NSString *last = [NSString stringWithContentsOfFile:ReminderStampPath() encoding:NSUTF8StringEncoding error:nil];
    if ([last isEqualToString:today]) return;
    NSArray *hm = [_cfg.gymReminderTime componentsSeparatedByString:@":"];
    if (hm.count != 2) return;
    NSDateComponents *now = [[NSCalendar currentCalendar] components:NSCalendarUnitHour | NSCalendarUnitMinute fromDate:[NSDate date]];
    if (now.hour * 60 + now.minute < [hm[0] integerValue] * 60 + [hm[1] integerValue]) return;
    [today writeToFile:ReminderStampPath() atomically:YES encoding:NSUTF8StringEncoding error:nil];
    NSArray *history = BoloLoadCoachHistory([_cfg expand:_cfg.notesFolder]);
    NSDictionary *game = BoloGymGame(BoloLoadGymLog(nil), history, _cfg.gymPath, @[], (NSUInteger)_cfg.dailyGoalXP, [NSDate date]);
    if ([game[@"activeToday"] boolValue]) return;
    NSUInteger streak = [game[@"streak"] unsignedIntegerValue];
    NSString *title = streak ? [NSString stringWithFormat:@"Your %lu-day streak is waiting", (unsigned long)streak] : @"Five minutes of voice practice?";
    NSString *body = streak ? @"One short session keeps it going." : @"Today's session is ready in the Voice gym.";
    __weak typeof(self) weakSelf = self;
    [UNUserNotificationCenter.currentNotificationCenter getNotificationSettingsWithCompletionHandler:^(UNNotificationSettings *st) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (st.authorizationStatus == UNAuthorizationStatusAuthorized || st.authorizationStatus == UNAuthorizationStatusProvisional) {
                UNMutableNotificationContent *c = [UNMutableNotificationContent new];
                c.title = title; c.body = body; c.sound = UNNotificationSound.defaultSound;
                [UNUserNotificationCenter.currentNotificationCenter addNotificationRequest:
                    [UNNotificationRequest requestWithIdentifier:@"bolo.gym.reminder" content:c trigger:nil] withCompletionHandler:nil];
            } else {
                // Notifications are off for Bolo: use Bolo's own card instead.
                [Card showTitle:title body:body note:nil text:nil buttons:@[@"Open gym", @"Later"] timeout:60 timeoutChoice:1 handler:^(NSInteger choice) {
                    if (choice == 0) [weakSelf openGym];
                }];
            }
        });
    }];
}

- (void)openGym { [_hub showGym]; }

- (void)userNotificationCenter:(UNUserNotificationCenter *)center didReceiveNotificationResponse:(UNNotificationResponse *)response
         withCompletionHandler:(void (^)(void))completionHandler {
    dispatch_async(dispatch_get_main_queue(), ^{ [self openGym]; });
    completionHandler();
}

- (void)userNotificationCenter:(UNUserNotificationCenter *)center willPresentNotification:(UNNotification *)notification
         withCompletionHandler:(void (^)(UNNotificationPresentationOptions))completionHandler {
    completionHandler(UNNotificationPresentationOptionBanner | UNNotificationPresentationOptionSound);
}
- (void)hubPlaySound:(NSString *)name { if (_cfg.sounds) [[NSSound soundNamed:name] play]; }

- (NSString *)hubCoachModel { return _cfg.coachModel; }
- (void)hubSetCoachModel:(NSString *)model { _cfg.coachModel = model; [_cfg save]; }
- (void)hubCoachMeetingInDir:(NSString *)dir completion:(void (^)(NSString *))done {
    BoloConfig *cfg = _cfg;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSString *md = [NSString stringWithContentsOfFile:[dir stringByAppendingPathComponent:@"transcript.md"] encoding:NSUTF8StringEncoding error:nil];
        NSString *err = nil;
        if (!md.length) err = @"This meeting has no transcript yet.";
        else if (!WriteCoachReport(cfg, dir, md, BoloMeetingTypeInDir(dir, nil), &err) && !err) err = @"No coaching came back.";
        dispatch_async(dispatch_get_main_queue(), ^{ done(err); });
    });
}
- (void)hubWriteRecapInDir:(NSString *)dir fresh:(BOOL)fresh completion:(void (^)(NSDictionary *, NSString *))done {
    BoloConfig *cfg = _cfg;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSString *saved = [dir stringByAppendingPathComponent:@"recap.json"];
        NSData *old = fresh ? nil : [NSData dataWithContentsOfFile:saved];
        id cached = old ? [NSJSONSerialization JSONObjectWithData:old options:0 error:nil] : nil;
        NSDictionary *out = [cached isKindOfClass:[NSDictionary class]] && [cached[@"body"] length] ? cached : nil;
        NSString *err = nil;
        if (!out) {
            NSString *md = [NSString stringWithContentsOfFile:[dir stringByAppendingPathComponent:@"transcript.md"] encoding:NSUTF8StringEncoding error:nil];
            NSData *sd = [NSData dataWithContentsOfFile:[dir stringByAppendingPathComponent:@"summary.json"]];
            id summary = sd ? [NSJSONSerialization JSONObjectWithData:sd options:0 error:nil] : nil;
            out = BoloWriteRecap(cfg, [summary isKindOfClass:[NSDictionary class]] ? summary : nil, md, &err);
            if (out) {
                [[NSJSONSerialization dataWithJSONObject:out options:NSJSONWritingPrettyPrinted error:nil] writeToFile:saved atomically:YES];
                [[NSString stringWithFormat:@"Subject: %@\n\n%@\n", out[@"subject"], out[@"body"]] writeToFile:[dir stringByAppendingPathComponent:@"recap.md"]
                                                                                                      atomically:YES encoding:NSUTF8StringEncoding error:nil];
            }
        }
        dispatch_async(dispatch_get_main_queue(), ^{ done(out, out ? nil : (err ?: @"No recap came back.")); });
    });
}
- (void)hubFindMomentsForSkill:(NSString *)skill inDir:(NSString *)dir completion:(void (^)(NSString *))done {
    BoloConfig *cfg = _cfg;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSString *md = [NSString stringWithContentsOfFile:[dir stringByAppendingPathComponent:@"transcript.md"] encoding:NSUTF8StringEncoding error:nil];
        NSString *path = [dir stringByAppendingPathComponent:@"coach.json"];
        NSData *data = [NSData dataWithContentsOfFile:path];
        NSDictionary *report = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        NSString *err = nil;
        if (!md.length || ![report isKindOfClass:[NSDictionary class]]) err = @"This meeting has no coaching to add to.";
        else {
            NSDictionary *out = BoloFindSkillMoments(cfg, md, report, skill, &err);
            if (out) {
                [[NSJSONSerialization dataWithJSONObject:out options:NSJSONWritingPrettyPrinted error:nil] writeToFile:path atomically:YES];
                [BoloCoachMarkdown(out) writeToFile:[dir stringByAppendingPathComponent:@"coach.md"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
            } else if (!err) err = @"No rewrites came back.";
        }
        dispatch_async(dispatch_get_main_queue(), ^{ done(err); });
    });
}
- (NSString *)hubBarEdge { return _cfg.barEdge ?: @"bottom"; }
- (double)hubBarPosition { return _cfg.barPosition; }
- (void)hubSetBarEdge:(NSString *)edge position:(double)position {
    _cfg.barEdge = edge;
    _cfg.barPosition = position;
    [_cfg save];
}
- (BOOL)hubLearnEdits { return _cfg.learnEdits; }
- (void)hubSetLearnEdits:(BOOL)on { _cfg.learnEdits = on; [_cfg save]; if (!on) [self finishWatching]; }
- (void)openHub { [_hub show]; }
- (void)toggleBar {
    _cfg.showFloatingBar = !_cfg.showFloatingBar;
    [_cfg save];
    if (_cfg.showFloatingBar) [_bar show]; else [_bar hide];
}

#pragma mark Meeting detection

- (void)meetingTick {
    NSDate *now = [NSDate date];
    NSMutableSet<NSString *> *holders = [NSMutableSet set];
    for (NSDictionary *h in MicHolders()) {
        NSString *name = BoloMeetingAppName(h[@"bundle"], NULL);
        if (name) [holders addObject:name];
    }
    for (NSString *app in holders) { if (!_firstSeen[app]) _firstSeen[app] = now; _lastSeen[app] = now; }
    for (NSString *app in _firstSeen.allKeys) if (![holders containsObject:app]) [_firstSeen removeObjectForKey:app];
    // An answer ("not this one") lasts for that call only: forget it a minute after the call ends.
    for (NSString *app in _answered.allObjects) {
        NSDate *last = _lastSeen[app];
        if (![holders containsObject:app] && (!last || [now timeIntervalSinceDate:last] > 60)) [_answered removeObject:app];
    }

    if (_notesRunning) {
        if (_notesApp && !_endCard) {
            if ([holders containsObject:_notesApp]) _notesReleasedSince = nil;
            else {
                if (!_notesReleasedSince) _notesReleasedSince = now;
                if ([now timeIntervalSinceDate:_notesReleasedSince] >= _cfg.meetingEndGraceSec) {
                    if ([_cfg.meetingEndAction isEqualToString:@"stop"]) [self stopNotes];
                    else if ([_cfg.meetingEndAction isEqualToString:@"keep"]) _notesReleasedSince = nil;
                    else [self askToStopNotes];
                }
            }
        }
        return;
    }
    if (!_cfg.meetingDetection || _meetingCard) return;
    for (NSString *app in holders) {
        if ([_answered containsObject:app] || [_cfg.neverAskApps containsObject:app]) continue;
        if ([now timeIntervalSinceDate:_firstSeen[app]] < _cfg.meetingAskAfterSec) continue;
        if (_cfg.autoStartNotes) [self startNotesForApp:app];
        else [self askToTakeNotes:app];
        break;
    }
}

// Ask first. Nothing is recorded unless the user says yes.
- (void)askToTakeNotes:(NSString *)app {
    BOOL browser = NO;
    for (NSDictionary *h in MicHolders()) if ([BoloMeetingAppName(h[@"bundle"], &browser) isEqualToString:app]) break;
    NSString *title = browser ? [NSString stringWithFormat:@"%@ is using your microphone", app]
                              : [NSString stringWithFormat:@"Meeting detected in %@", app];
    NSString *body = browser ? @"This might be a call. Take notes for it?" : @"Take notes for this call?";
    _meetingCard = [Card showTitle:title body:body note:@"If you record, let the others on the call know."
                              text:nil buttons:@[@"Take notes", @"Not this one", [NSString stringWithFormat:@"Never for %@", app]]
                           timeout:_cfg.meetingCardTimeoutSec timeoutChoice:1 handler:^(NSInteger choice) {
        self->_meetingCard = nil;
        if (choice == 0) [self startNotesForApp:app];
        else if (choice == 2) {
            self->_cfg.neverAskApps = [self->_cfg.neverAskApps arrayByAddingObject:app];
            [self->_cfg save];
        } else [self->_answered addObject:app];
    }];
}

- (void)askToStopNotes {
    NSString *app = _notesApp;
    _endCard = [Card showTitle:[NSString stringWithFormat:@"%@ seems to have ended", app]
                          body:@"Stop taking notes? Bolo will stop on its own in 30 seconds."
                          note:nil text:nil buttons:@[@"Stop notes", @"Keep recording"] timeout:30 timeoutChoice:0
                       handler:^(NSInteger choice) {
        self->_endCard = nil;
        if (choice == 1) { self->_notesApp = nil; return; }   // keep going; stop by hand later
        [self stopNotes];
    }];
}

- (BOOL)notesShortcutMatchesFlags:(CGEventFlags)fl {
    NSString *sc = _cfg.meetingShortcut ?: @"";
    if (!sc.length) return NO;
    BOOL cmd = (fl & kCGEventFlagMaskCommand) != 0, ctrl = (fl & kCGEventFlagMaskControl) != 0;
    BOOL opt = (fl & kCGEventFlagMaskAlternate) != 0, shift = (fl & kCGEventFlagMaskShift) != 0;
    if (!opt || cmd || shift) return NO;
    return [sc isEqualToString:@"ctrl+opt+m"] ? ctrl : ([sc isEqualToString:@"opt+m"] && !ctrl);
}

- (void)toggleNotesFromShortcut {
    if (_notesRunning) { [self stopNotes]; return; }
    NSString *app = nil;
    for (NSDictionary *h in MicHolders()) { app = BoloMeetingAppName(h[@"bundle"], NULL); if (app) break; }
    [_meetingCard dismiss]; _meetingCard = nil;
    [self startNotesForApp:app];
}

#pragma mark Meeting notes

- (void)startNotesForApp:(NSString *)app { [self startNotesForApp:app room:NO]; }

// A call on your phone, on speaker beside the Mac: only the microphone is recorded, since the Mac isn't playing the call.
- (void)startRoomNotes { [_meetingCard dismiss]; _meetingCard = nil; [self startNotesForApp:@"Phone" room:YES]; }
- (void)hubStartRoomNotes { [self startRoomNotes]; }

- (void)startNotesForApp:(NSString *)app room:(BOOL)room {
    if (_notesRunning) return;
    NSString *folder = [_cfg expand:_cfg.notesFolder];
    NSDateFormatter *f = [NSDateFormatter new]; f.dateFormat = @"yyyy-MM-dd HHmm";
    _notesDir = [folder stringByAppendingPathComponent:[NSString stringWithFormat:@"%@ %@", [f stringFromDate:[NSDate date]], app ?: @"Notes"]];
    [[NSFileManager defaultManager] createDirectoryAtPath:_notesDir withIntermediateDirectories:YES attributes:nil error:nil];
    NSMutableDictionary *startInfo = [@{@"type": BoloDefaultMeetingType(app), @"source": @"app"} mutableCopy];
    if (room) startInfo[@"room"] = @YES;
    NSData *typeJson = [NSJSONSerialization dataWithJSONObject:startInfo options:NSJSONWritingPrettyPrinted error:nil];
    [typeJson writeToFile:[_notesDir stringByAppendingPathComponent:@"meeting.json"] atomically:YES];
    _micWav = [[WavStream alloc] initWithPath:[_notesDir stringByAppendingPathComponent:@"me.wav"]];
    _sysWav = room ? nil : [[WavStream alloc] initWithPath:[_notesDir stringByAppendingPathComponent:@"others.wav"]];
    WavStream *mic = _micWav, *sys = _sysWav;
    _micWarned = NO;
    __weak typeof(self) weakApp = self;
    __block NSUInteger zeroRun = 0;
    NSString *err = [[AudioIn shared] addSink:^(const float *s, NSUInteger n, double t) {
        [mic append:s count:n hostTime:t];
        // Another app can hold the mic so that Bolo gets only zeros: a WhatsApp call with a second recorder
        // running lost 12 minutes of one side that way, with no sign until the transcript. Reconnect once at
        // 10 s; if it's still blank at 15 s, say so while there's time to fix it.
        NSUInteger before = zeroRun;
        zeroRun = BoloSilentRun(s, n, zeroRun);
        if (before < kRate * 10 && zeroRun >= kRate * 10) [[AudioIn shared] reconnect];
        if (before < kRate * 15 && zeroRun >= kRate * 15) dispatch_async(dispatch_get_main_queue(), ^{ [weakApp warnSilentMic]; });
    } forKey:@"meeting"];
    if (err) { [_hud showMessage:err for:3]; return; }
    _notesRunning = YES;
    _bar.inMeeting = YES;
    _notesApp = app;
    _notesTitle = room ? @"Phone on speaker" : app ?: @"Meeting";
    _notesStart = [NSDate date];
    _notesReleasedSince = nil;
    if (!room) {
    _sysAudio = [SystemAudio new];
    _sysAudio.sink = ^(const float *s, NSUInteger n, double t) { [sys append:s count:n hostTime:t]; };
    [_sysAudio startWithCompletion:^(NSString *sysErr) {
        if (sysErr) {
            [Card showTitle:@"Recording your microphone only"
                       body:@"Bolo couldn't capture the computer's audio, so other people on the call won't be in the notes. Allow Bolo under System Settings > Privacy & Security > Screen & System Audio Recording, then start notes again."
                       note:sysErr text:nil buttons:@[@"OK"] timeout:20 timeoutChoice:0 handler:nil];
        }
    }];
    }
    __weak typeof(self) weakSelf = self;
    // Whisper stays loaded for the whole call and hears it in pieces as it goes, so the transcript is
    // nearly done by the time you stop. Dictation goes first whenever you use it mid-call.
    if (!_server) _server = [[BoloWhisperServer alloc] initWithConfig:_cfg];
    _serverIdleGen++;
    [_server startIfNeeded];
    NSString *lang = [_cfg effectiveMeetingLanguage];
    _micChunker = [[BoloMeetingChunker alloc] initWithConfig:_cfg server:_server wavPath:mic.path language:lang];
    _sysChunker = sys ? [[BoloMeetingChunker alloc] initWithConfig:_cfg server:_server wavPath:sys.path language:lang] : nil;
    BOOL (^yield)(void) = ^BOOL { typeof(self) me = weakSelf; return me ? me->_dictating : NO; };
    _micChunker.shouldYield = yield; _sysChunker.shouldYield = yield;
    _chunkTimer = [NSTimer scheduledTimerWithTimeInterval:30 repeats:YES block:^(__unused NSTimer *t) { [weakSelf catchUpMeeting]; }];
    _notesCapTimer = [NSTimer scheduledTimerWithTimeInterval:_cfg.meetingMaxHours * 3600 repeats:NO block:^(__unused NSTimer *t) {
        [weakSelf stopNotes];
    }];
    [self refreshStatusIcon];
    [_hud showMessage:room ? @"Taking notes. Keep the phone on speaker near the Mac" : [NSString stringWithFormat:@"Taking notes%@", app ? [@" for " stringByAppendingString:app] : @""] for:2];
    [_chip showTitle:_notesTitle start:_notesStart onStop:^{ [weakSelf stopNotes]; }];
    [_hub reloadIfVisible];
    [self showCueCardForApp:app];
}

// A few lines to read as the call starts: what this kind of meeting needs from you, your focus skills, and last time's tip.
// The type can be corrected right here; otherwise it stays the guess (contributing, or personal for WhatsApp and FaceTime).
- (void)showCueCardForApp:(NSString *)app {
    NSString *dir = _notesDir, *type = BoloMeetingTypeInDir(dir, app);
    NSArray *history = BoloLoadCoachHistory([_cfg expand:_cfg.notesFolder]);
    NSDictionary *cue = BoloCueCard(type, BoloAdvanceCoachPath(history, [NSDate date]), history);
    if (!cue) return;
    NSMutableArray *buttons = [NSMutableArray arrayWithObject:@"Got it"];
    NSMutableArray *switchTo = [NSMutableArray arrayWithObject:@""];
    if (![type isEqualToString:@"leading"]) { [buttons addObject:@"I'm leading"]; [switchTo addObject:@"leading"]; }
    if (![type isEqualToString:@"listening"]) { [buttons addObject:@"Just listening"]; [switchTo addObject:@"listening"]; }
    NSString *tip = [cue[@"lastTip"] length] ? [@"Last time: " stringByAppendingString:cue[@"lastTip"]] : nil;
    [Card showTitle:cue[@"title"] body:[cue[@"lines"] componentsJoinedByString:@"\n\n"] note:tip text:nil
            buttons:buttons timeout:40 timeoutChoice:0 handler:^(NSInteger choice) {
        if (choice <= 0 || choice >= (NSInteger)switchTo.count) return;
        BoloSetMeetingTypeInDir(dir, switchTo[(NSUInteger)choice]);
        [self->_hud showMessage:[NSString stringWithFormat:@"Coaching this as %@", BoloMeetingTypeLabel(switchTo[(NSUInteger)choice])] for:2];
        [self showCueCardForApp:app];   // the cues change with the type
    }];
}

- (void)warnSilentMic {
    if (!_notesRunning || _micWarned) return;
    _micWarned = YES;
    [Card showTitle:@"Bolo can't hear your microphone"
               body:@"Your microphone has sent only silence for 15 seconds. Another app may be holding it, such as a second recorder running on this call. Until that stops, what you say won't be in the notes."
               note:nil text:nil buttons:@[@"OK"] timeout:30 timeoutChoice:0 handler:nil];
}

- (void)catchUpMeeting {
    if (_chunkBusy || _dictating || !_notesRunning) return;
    _chunkBusy = YES;
    BoloMeetingChunker *mic = _micChunker, *sys = _sysChunker;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        [mic catchUp];
        [sys catchUp];
        dispatch_async(dispatch_get_main_queue(), ^{ self->_chunkBusy = NO; });
    });
}

- (void)stopNotes {
    if (!_notesRunning) return;
    _notesRunning = NO;
    [_chunkTimer invalidate]; _chunkTimer = nil;
    BoloMeetingChunker *micChunker = _micChunker, *sysChunker = _sysChunker;
    _micChunker = _sysChunker = nil;
    _bar.inMeeting = NO;
    [_notesCapTimer invalidate]; _notesCapTimer = nil;
    [_endCard dismiss]; _endCard = nil;
    [[AudioIn shared] removeSinkForKey:@"meeting"];
    _sysAudio.sink = nil;
    [_sysAudio stop]; _sysAudio = nil;
    WavStream *mic = _micWav, *sys = _sysWav;
    _micWav = _sysWav = nil;
    [mic close]; [sys close];
    if (_notesApp) [_answered addObject:_notesApp];
    NSString *dir = _notesDir, *app = _notesApp;
    NSDate *start = _notesStart, *end = [NSDate date];
    _notesApp = nil;
    [self refreshStatusIcon];
    [_hud showMessage:@"Notes stopped. Transcribing in the background" for:3];
    [_chip hide];
    [_hub reloadIfVisible];

    double offsetMs = (sys && mic.firstHostTime >= 0 && sys.firstHostTime >= 0) ? (sys.firstHostTime - mic.firstHostTime) * 1000 : 0;
    [self transcribeNotesInDir:dir app:app start:start end:end micPath:mic.path sysPath:sys.path
                     micFrames:mic.frames sysFrames:sys.frames offsetMs:offsetMs recovered:NO
                    micChunker:micChunker sysChunker:sysChunker];
}

// Which step of making the notes a meeting is on, so the Notes page can show it. The process id marks it
// as live: a stage left behind by a Bolo that quit halfway is ignored.
static void SetNotesStage(NSString *dir, NSString *_Nullable stage) {
    BoloSetMeetingInfo(dir, @"stage", stage);
    BoloSetMeetingInfo(dir, @"stagePid", stage ? @(getpid()) : nil);
    BoloSetMeetingInfo(dir, @"stageAt", stage ? @([NSDate date].timeIntervalSince1970) : nil);
}

// Shared by a meeting that just ended and one recovered after Bolo stopped mid-meeting.
- (void)transcribeNotesInDir:(NSString *)dir app:(NSString *)app start:(NSDate *)start end:(NSDate *)end
                     micPath:(NSString *)micPath sysPath:(NSString *)sysPath micFrames:(NSUInteger)micFrames
                   sysFrames:(NSUInteger)sysFrames offsetMs:(double)offsetMs recovered:(BOOL)recovered
                  micChunker:(BoloMeetingChunker *)micChunker sysChunker:(BoloMeetingChunker *)sysChunker {
    BoloConfig *cfg = _cfg;
    // Uses the same background Whisper as dictation, kept loaded until every meeting in the queue is done.
    if (!_server) _server = [[BoloWhisperServer alloc] initWithConfig:_cfg];
    _serverIdleGen++;
    [_server startIfNeeded];
    _notesTranscribing++;
    BoloWhisperServer *server = _server;
    SetNotesStage(dir, @"transcript");
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        NSString *lang = [cfg effectiveMeetingLanguage];
        double t0 = NSProcessInfo.processInfo.systemUptime;
        __block NSString *e1 = nil, *e2 = nil;
        __block NSArray *meSegs = @[], *otherSegs = @[];
        // Both sides at once. Most of each is already heard; a chunker that lost Whisper mid-call
        // returns nil and that side is done from the whole file instead.
        dispatch_group_t g = dispatch_group_create();
        dispatch_queue_t q = dispatch_get_global_queue(QOS_CLASS_UTILITY, 0);
        if (micFrames > kRate) dispatch_group_async(g, q, ^{
            NSString *e = nil;
            meSegs = [micChunker finish] ?: BoloTranscribeMeetingAudio(cfg, server, micPath, lang, &e);
            e1 = e;
        });
        if (sysFrames > kRate) dispatch_group_async(g, q, ^{
            NSString *e = nil;
            otherSegs = [sysChunker finish] ?: BoloTranscribeMeetingAudio(cfg, server, sysPath, lang, &e);
            e2 = e;
        });
        // Meanwhile, tell the other side's voices apart, so the transcript can say Others 1, Others 2.
        // In room mode everyone is on the microphone, so that's the track to split.
        BOOL room = [BoloMeetingInfo(dir)[@"room"] boolValue];
        __block NSArray *voiceTurns = nil, *roomTurns = nil;
        if (room && micFrames > kRate * 10 && BoloVoiceSplitInstalled()) dispatch_group_async(g, q, ^{
            NSString *e = nil;
            roomTurns = BoloVoiceTurns(micPath, &e);
            if (e) PasteLog([@"room voice split: " stringByAppendingString:e]);
        });
        if (!room && sysFrames > kRate * 10 && BoloVoiceSplitInstalled()) dispatch_group_async(g, q, ^{
            NSString *e = nil;
            // One caller's voice shifts as they move the phone, and 0.7 cut a 1:1 WhatsApp call into two or more
            // voices. 0.85 kept that caller as one, and still found the same four people on a group call.
            BOOL call = [app isEqualToString:@"WhatsApp"] || [app isEqualToString:@"FaceTime"];
            voiceTurns = BoloVoiceTurnsAt(sysPath, call ? 0.85 : 0.7, &e);
            if (e) PasteLog([@"voice split: " stringByAppendingString:e]);
        });
        dispatch_group_wait(g, DISPATCH_TIME_FOREVER);
        NSArray *merged;
        NSString *roomMe = nil;
        double roomScore = 0;
        if (room) {
            // Which voice is you: the one whose voiceprint is closest to recordings Bolo knows are you.
            // The phone is quieter than you are, so quiet lines are kept rather than dropped as bleed.
            NSNumber *mine = nil;
            NSString *helper = [[NSBundle mainBundle] pathForAuxiliaryExecutable:@"bolo-voiceprint"];
            NSString *ref = [NSTemporaryDirectory() stringByAppendingPathComponent:@"bolo-my-voice.wav"];
            if (roomTurns.count && helper &&
                BoloBuildVoiceReference([cfg expand:cfg.notesFolder], BoloVoiceClipsDir(), ref, 60) > 0) {
                NSString *e = nil;
                NSArray *me = BoloVoiceprints(helper, ref, nil, &e)[@"all"];
                NSDictionary *prints = me ? BoloVoiceprints(helper, micPath, BoloVoiceGroups(roomTurns, 60000), &e) : nil;
                NSString *pick = prints ? BoloPickMyVoice(prints, me, &roomScore) : nil;
                if (pick) mine = @([[pick substringFromIndex:1] integerValue]);
                if (e) PasteLog([@"room voiceprints: " stringByAppendingString:e]);
                [[NSFileManager defaultManager] removeItemAtPath:ref error:nil];
            }
            roomMe = mine ? @"found" : roomTurns.count ? @"unsure" : @"unsplit";
            merged = BoloRoomSegments(meSegs ?: @[], roomTurns, mine);
            PasteLog([NSString stringWithFormat:@"room notes: %lu voices, you %@ (best match %.2f)", (unsigned long)[BoloVoiceGroups(roomTurns ?: @[], 0) count], roomMe, roomScore]);
        } else {
            otherSegs = BoloAssignVoices(otherSegs ?: @[], voiceTurns);
            meSegs = DropQuiet(meSegs ?: @[], micPath);
            otherSegs = DropQuiet(otherSegs ?: @[], sysPath);
            merged = BoloMergeSegments(meSegs, otherSegs, offsetMs);
        }
        double transcriptWait = NSProcessInfo.processInfo.systemUptime - t0;
        // Kept for voice measurements: exact speaking times and how far the two recordings are apart.
        [[NSJSONSerialization dataWithJSONObject:merged options:0 error:nil] writeToFile:[dir stringByAppendingPathComponent:@"segments.json"] atomically:YES];
        NSMutableDictionary *info = [@{@"type": BoloMeetingTypeInDir(dir, app), @"source": @"app"} mutableCopy];
        NSData *old = [NSData dataWithContentsOfFile:[dir stringByAppendingPathComponent:@"meeting.json"]];
        NSDictionary *prev = old ? [NSJSONSerialization JSONObjectWithData:old options:0 error:nil] : nil;
        if ([prev isKindOfClass:[NSDictionary class]]) [info addEntriesFromDictionary:prev];
        info[@"othersOffsetMs"] = @(offsetMs);
        if (roomMe) { info[@"roomMe"] = roomMe; info[@"roomMatch"] = @(round(roomScore * 100) / 100); }
        info[@"transcriptWaitSec"] = @(round(transcriptWait * 10) / 10);   // time from stop to transcript, to see what chunking saves
        [[NSJSONSerialization dataWithJSONObject:info options:NSJSONWritingPrettyPrinted error:nil] writeToFile:[dir stringByAppendingPathComponent:@"meeting.json"] atomically:YES];
        NSString *title = app ? [NSString stringWithFormat:@"%@ call", app] : @"Meeting notes";
        NSString *md = BoloTranscriptMarkdown(title, start, end, merged);
        NSString *transcriptPath = [dir stringByAppendingPathComponent:@"transcript.md"];
        [md writeToFile:transcriptPath atomically:YES encoding:NSUTF8StringEncoding error:nil];
        SetNotesStage(dir, merged.count ? @"notes" : nil);
        // The summary and the coaching are separate Claude calls that don't need each other, so they run side by side.
        __block NSString *summaryPath = nil, *summaryErr = nil, *coachErr = nil;
        __block BOOL coached = NO;
        // Personal calls get notes only. Everything else is coached as its type (contributing unless changed later).
        NSString *type = BoloMeetingTypeInDir(dir, app);
        dispatch_group_t notes = dispatch_group_create();
        if (cfg.summarizeWithClaude && merged.count) dispatch_group_async(notes, q, ^{
            NSString *e = nil;
            summaryPath = WriteStructuredSummary(cfg, dir, md, &e);
            summaryErr = e;
        });
        BOOL knowsMe = !room || [roomMe isEqualToString:@"found"];   // coaching is about your lines, so it needs to know which they are
        if (cfg.autoCoach && knowsMe && BoloMeetingTypeIsCoached(type) && merged.count) dispatch_group_async(notes, q, ^{
            NSString *e = nil;
            coached = WriteCoachReport(cfg, dir, md, type, &e);
            coachErr = e;
        });
        dispatch_group_wait(notes, DISPATCH_TIME_FOREVER);
        SetNotesStage(dir, nil);
        if (merged.count) BoloTrackFeature(cfg, @"meeting_notes");
        if (coached) BoloTrackFeature(cfg, @"meeting_coached");
        dispatch_async(dispatch_get_main_queue(), ^{
            self->_notesTranscribing--;
            [self scheduleServerUnload];
            if (coached) [self hubPathUnlocks];
            NSMutableArray *problems = [NSMutableArray array];
            if (e1) [problems addObject:e1];
            if (e2) [problems addObject:e2];
            if (summaryErr) [problems addObject:[@"Summary skipped: " stringByAppendingString:summaryErr]];
            if (coachErr) [problems addObject:[@"Coaching skipped: " stringByAppendingString:coachErr]];
            NSString *body = recovered ? @"Bolo stopped before this meeting was saved. The recording was recovered and transcribed." : coached ? @"Transcript, summary and coaching are saved."
                           : summaryPath ? @"Transcript and summary are saved." : @"Transcript is saved.";
            [self->_hub reloadIfVisible];
            if (cfg.openNotesWhenReady && !recovered) {
                [self->_hub showMeetingInDir:dir];
                if (!problems.count) return;   // the page is already open, so the card would only repeat it
            }
            [Card showTitle:[NSString stringWithFormat:@"Notes ready: %@", title] body:body
                       note:problems.count ? [problems componentsJoinedByString:@"\n"] : nil text:nil
                    buttons:@[@"Open", @"Close"] timeout:0 timeoutChoice:1 handler:^(NSInteger choice) {
                if (choice == 0) [self->_hub showMeetingInDir:dir];
            }];
        });
    });
}

// A meeting whose recording was never closed (Bolo quit or was reinstalled mid-call) has no header and no
// transcript. Give the files their header back and transcribe them.
- (void)recoverUnfinishedNotes {
    NSString *folder = [_cfg expand:_cfg.notesFolder];
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *name in [fm contentsOfDirectoryAtPath:folder error:nil]) {
        NSString *dir = [folder stringByAppendingPathComponent:name];
        if ([fm fileExistsAtPath:[dir stringByAppendingPathComponent:@"transcript.md"]]) continue;
        NSString *mic = [dir stringByAppendingPathComponent:@"me.wav"], *sys = [dir stringByAppendingPathComponent:@"others.wav"];
        BOOL fixed = BoloRepairWav(mic, (int)kRate);
        fixed = BoloRepairWav(sys, (int)kRate) || fixed;
        if (!fixed) continue;
        [self transcribeSavedMeetingInDir:dir recovered:YES];
    }
}

// A meeting folder whose recordings are on disk but were never turned into notes.
- (void)transcribeSavedMeetingInDir:(NSString *)dir recovered:(BOOL)recovered {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSDateFormatter *f = [NSDateFormatter new]; f.dateFormat = @"yyyy-MM-dd HHmm";
    NSString *name = dir.lastPathComponent;
    NSString *mic = [dir stringByAppendingPathComponent:@"me.wav"], *sys = [dir stringByAppendingPathComponent:@"others.wav"];
    {
        unsigned long long mb = [[fm attributesOfItemAtPath:mic error:nil] fileSize], sb = [[fm attributesOfItemAtPath:sys error:nil] fileSize];
        NSDate *start = name.length >= 15 ? [f dateFromString:[name substringToIndex:15]] : nil;
        NSDate *end = [[fm attributesOfItemAtPath:mic error:nil] fileModificationDate] ?: [NSDate date];
        NSString *app = name.length > 16 ? [name substringFromIndex:16] : nil;
        if ([app isEqualToString:@"Notes"]) app = nil;
        [self transcribeNotesInDir:dir app:app start:start ?: end end:end micPath:mic sysPath:sys
                         micFrames:mb > 44 ? (NSUInteger)((mb - 44) / 2) : 0 sysFrames:sb > 44 ? (NSUInteger)((sb - 44) / 2) : 0
                          offsetMs:0 recovered:recovered
                        micChunker:nil sysChunker:nil];
    }
}

- (void)hubTranscribeMeetingInDir:(NSString *)dir {
    if (_notesRunning && [[_notesDir stringByStandardizingPath] isEqualToString:[dir stringByStandardizingPath]]) return;
    NSDictionary *info = BoloMeetingInfo(dir);
    if ([info[@"stage"] isKindOfClass:[NSString class]] && [info[@"stagePid"] intValue] == getpid()) return;   // already on it
    BoloRepairWav([dir stringByAppendingPathComponent:@"me.wav"], (int)kRate);
    BoloRepairWav([dir stringByAppendingPathComponent:@"others.wav"], (int)kRate);
    [self transcribeSavedMeetingInDir:dir recovered:NO];
}

// Whisper invents short phrases ("Thank you.") over silence; drop those.
static NSArray *DropQuiet(NSArray<NSDictionary *> *segs, NSString *wavPath) {
    NSData *wav = [NSData dataWithContentsOfFile:wavPath options:NSDataReadingMappedIfSafe error:nil];
    if (wav.length <= 44) return segs;
    const int16_t *pcm = (const int16_t *)((const uint8_t *)wav.bytes + 44);
    NSUInteger total = (wav.length - 44) / 2;
    NSMutableArray *kept = [NSMutableArray array];
    for (NSDictionary *s in segs) {
        NSUInteger a = MIN(total, (NSUInteger)([s[@"start"] doubleValue] * kRate / 1000));
        NSUInteger b = MIN(total, (NSUInteger)([s[@"end"] doubleValue] * kRate / 1000));
        double acc = 0;
        for (NSUInteger i = a; i < b; i++) { double v = pcm[i] / 32768.0; acc += v * v; }
        double rms = b > a ? sqrt(acc / (b - a)) : 0;
        NSUInteger words = [[s[@"text"] componentsSeparatedByString:@" "] count];
        if (rms < 0.003 && words <= 5) continue;
        [kept addObject:s];
    }
    return kept;
}

#pragma mark Menu bar

- (void)refreshStatusIcon {
    NSString *symbol = _notesRunning ? @"record.circle" : (_dictating ? @"mic.fill" : @"mic");
    NSImage *img = [NSImage imageWithSystemSymbolName:symbol accessibilityDescription:@"Bolo"];
    img.template = !_notesRunning;
    _status.button.image = img;
    if (_notesRunning) {
        _status.button.attributedTitle = [[NSAttributedString alloc] initWithString:@" Notes"
                                                                         attributes:@{NSForegroundColorAttributeName: NSColor.systemRedColor,
                                                                                      NSFontAttributeName: [NSFont menuBarFontOfSize:0]}];
        _status.button.imagePosition = NSImageLeft;
    } else {
        _status.button.title = gTap ? @"" : @" !";
    }
}

static NSString *LangName(NSString *code) {
    NSDictionary *m = @{@"en": @"English", @"hi": @"Hindi", @"hinglish": @"Hinglish", @"auto": @"Auto-detect"};
    return m[code] ?: code;
}

- (NSMenuItem *)item:(NSString *)title action:(SEL)action {
    NSMenuItem *i = [[NSMenuItem alloc] initWithTitle:title action:action keyEquivalent:@""];
    i.target = self;
    return i;
}

- (void)menuNeedsUpdate:(NSMenu *)menu {
    [menu removeAllItems];
    NSString *head = gTap ? [NSString stringWithFormat:@"Hold %@ to dictate, add Space for hands-free", [self hotkeyName]]
                          : @"Waiting for Accessibility and Input Monitoring permission";
    NSMenuItem *h = [self item:head action:nil]; h.enabled = NO; [menu addItem:h];
    if ([AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeAudio] != AVAuthorizationStatusAuthorized) {
        NSMenuItem *m = [self item:@"Microphone permission is missing" action:nil]; m.enabled = NO; [menu addItem:m];
    }
    [menu addItem:NSMenuItem.separatorItem];
    [menu addItem:[self item:@"Open Bolo" action:@selector(openHub)]];
    [menu addItem:[self item:@"Copy last transcript" action:@selector(copyLast)]];
    [menu addItem:[self item:@"Paste last transcript   (Ctrl+Cmd+V)" action:@selector(pasteLast)]];
    [menu addItem:NSMenuItem.separatorItem];
    if (_notesRunning) [menu addItem:[self item:@"Stop notes" action:@selector(stopNotes)]];
    else {
        [menu addItem:[self item:@"Start notes now" action:@selector(startNotesManually)]];
        [menu addItem:[self item:@"Start notes for a phone on speaker" action:@selector(startRoomNotes)]];
    }
    NSMenuItem *detect = [self item:@"Detect meetings and ask" action:@selector(toggleDetection)];
    detect.state = _cfg.meetingDetection ? NSControlStateValueOn : NSControlStateValueOff;
    [menu addItem:detect];
    NSMenuItem *claude = [self item:@"Summarise notes with Claude Code" action:@selector(toggleClaude)];
    claude.state = _cfg.summarizeWithClaude ? NSControlStateValueOn : NSControlStateValueOff;
    [menu addItem:claude];
    NSMenuItem *bar = [self item:@"Show floating bar" action:@selector(toggleBar)];
    bar.state = _cfg.showFloatingBar ? NSControlStateValueOn : NSControlStateValueOff;
    [menu addItem:bar];
    [menu addItem:NSMenuItem.separatorItem];
    NSMenuItem *langItem = [self item:[NSString stringWithFormat:@"Language: %@", LangName(_cfg.language)] action:nil];
    NSMenu *sub = [NSMenu new];
    for (NSString *code in @[@"en", @"hi", @"hinglish", @"auto"]) {
        NSMenuItem *li = [self item:LangName(code) action:@selector(setLanguage:)];
        li.representedObject = code;
        li.state = [_cfg.language isEqualToString:code] ? NSControlStateValueOn : NSControlStateValueOff;
        [sub addItem:li];
    }
    langItem.submenu = sub;
    [menu addItem:langItem];
    [menu addItem:NSMenuItem.separatorItem];
    [menu addItem:[self item:@"Open notes folder" action:@selector(openNotes)]];
    [menu addItem:[self item:@"Reload settings" action:@selector(reloadSettings)]];
    [menu addItem:NSMenuItem.separatorItem];
    [menu addItem:[self item:@"Quit Bolo" action:@selector(quit)]];
}

- (void)startNotesManually { [_meetingCard dismiss]; _meetingCard = nil; [self startNotesForApp:nil]; }
- (void)toggleDetection { _cfg.meetingDetection = !_cfg.meetingDetection; [_cfg save]; }
- (void)toggleClaude { _cfg.summarizeWithClaude = !_cfg.summarizeWithClaude; [_cfg save]; }
- (void)setLanguage:(NSMenuItem *)i { _cfg.language = i.representedObject; [_cfg save]; }
- (void)openNotes {
    NSString *f = [_cfg expand:_cfg.notesFolder];
    [[NSFileManager defaultManager] createDirectoryAtPath:f withIntermediateDirectories:YES attributes:nil error:nil];
    [NSWorkspace.sharedWorkspace openURL:[NSURL fileURLWithPath:f]];
}
// The one way into Bolo's settings: Claude Code in Terminal, started in Bolo's settings folder.
// Bolo never opens its files in whatever editor the Mac has set as default (that was Antigravity IDE).
- (void)openSettings {
    NSString *script = [self writeClaudeSettingsScript];
    if (!script) { [_hud showMessage:@"Couldn't prepare Claude Code" for:3]; return; }
    NSURL *terminal = [NSWorkspace.sharedWorkspace URLForApplicationWithBundleIdentifier:@"com.apple.Terminal"];
    if (!terminal) { [_hud showMessage:@"Terminal isn't available on this Mac" for:3]; return; }
    [NSWorkspace.sharedWorkspace openURLs:@[[NSURL fileURLWithPath:script]] withApplicationAtURL:terminal
                            configuration:[NSWorkspaceOpenConfiguration configuration] completionHandler:nil];
}

// Writes the small Terminal script that starts Claude Code in Bolo's settings folder.
- (NSString *)writeClaudeSettingsScript {
    if (!_cfg) _cfg = [BoloConfig load];
    NSString *dir = [BoloConfig supportDir];
    NSString *script = [dir stringByAppendingPathComponent:@"Open Bolo settings in Claude Code.command"];
    NSString *guide = @"You are helping the user change settings for Bolo, their Mac dictation app. Its settings are in config.json in "
                      @"this folder. Explain options in plain English, make only the change they ask for, keep the file valid JSON, "
                      @"and when you are done tell them to choose Reload settings from Bolo's menu bar icon.";
    NSString *body = [NSString stringWithFormat:@"#!/bin/zsh\ncd %@ || exit 1\nclear\necho 'Bolo settings: tell Claude what you want to change, e.g. \"use Fn as my hotkey\".'\necho\nexec %@ --append-system-prompt %@\n",
                      ShellQuote(dir), ShellQuote([_cfg expand:_cfg.claudePath]), ShellQuote(guide)];
    if (![body writeToFile:script atomically:YES encoding:NSUTF8StringEncoding error:nil]) return nil;
    [[NSFileManager defaultManager] setAttributes:@{NSFilePosixPermissions: @0755} ofItemAtPath:script error:nil];
    return script;
}
- (void)reloadSettings {
    [_server stop];
    _server = nil;   // picks up a changed model or language next dictation
    _cfg = [BoloConfig load];
    _ks = KSIdle;
    [self applyHotkeyConfig];
    [_bar reload];
    if (_cfg.showFloatingBar) [_bar show]; else [_bar hide];
    [_hub reloadIfVisible];
    [_hud showMessage:[NSString stringWithFormat:@"Settings reloaded. Hotkey: %@", [self hotkeyName]] for:2];
}
- (void)quit {
    if (_notesRunning) [self stopNotes];
    [NSApp terminate:nil];
}

@end

static CGEventRef TapCallback(CGEventTapProxy proxy, CGEventType type, CGEventRef ev, void *refcon) {
    if (type == kCGEventTapDisabledByTimeout || type == kCGEventTapDisabledByUserInput) {
        if (gTap) CGEventTapEnable(gTap, true);
        return ev;
    }
    if (CGEventGetIntegerValueField(ev, kCGEventSourceUserData) == kBoloEventMarker) return ev;
    return gApp ? [gApp handle:ev type:type proxy:proxy] : ev;
}

#ifdef BOLO_PREVIEW
// Renders the pill to PNG frames (build/pill-preview) so the design can be checked without running Bolo.
static void RenderPill(PillView *v, NSString *path, NSColor *bg) {
    CGFloat w = [v preferredWidth] + 40, h = kPillH + 40;
    v.frame = NSMakeRect(20, 20, [v preferredWidth], kPillH);
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:(NSInteger)(w * 2) pixelsHigh:(NSInteger)(h * 2)
                                                                 bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO
                                                                colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
    rep.size = NSMakeSize(w, h);
    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithBitmapImageRep:rep];
    if (bg) { [bg setFill]; NSRectFill(NSMakeRect(0, 0, w, h)); }
    NSAffineTransform *t = [NSAffineTransform transform]; [t translateXBy:20 yBy:20]; [t concat];
    [NSApp.effectiveAppearance performAsCurrentDrawingAppearance:^{ [v drawRect:v.bounds]; }];
    [NSGraphicsContext restoreGraphicsState];
    [[rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:path atomically:YES];
}

@interface PreviewActions : NSObject <BoloHubActions>
@property (nonatomic) BOOL emptyMode;
@property (nonatomic, copy) NSString *edge;
@property (nonatomic) BOOL idle;   // no recording banner
@property (nonatomic, copy) NSString *gymPath;
@property (nonatomic, copy) NSDictionary *liveSnapshot;
@property (nonatomic, copy) NSDictionary *unlockPreview;   // state for BoloPathUnlocks
@end
@implementation PreviewActions
- (NSArray *)hubHistoryRows { return self.emptyMode ? @[] : BoloLoadHistory([[BoloConfig supportDir] stringByAppendingPathComponent:@"history.jsonl"], 200); }
- (NSArray *)hubTransforms { return [BoloConfig new].transforms; }
- (NSString *)hubTransformKeyLabel { return @"⌥ Right"; }
- (NSString *)hubHotkeyName { return @"Right Option"; }
- (void)hubCopyText:(NSString *)t {}
- (void)hubRunTransformAtIndex:(NSUInteger)i {}
- (void)hubToggleHandsFree {}
- (void)hubOpenWindow {}
- (void)hubOpenSettings {}
- (void)hubSetModel:(NSString *)m forTransformAtIndex:(NSUInteger)i {}
- (NSString *)hubSummaryModel { return @"sonnet"; }
- (void)hubSetSummaryModel:(NSString *)m {}
- (NSDictionary *)hubNotesState { return @{@"running": @(!self.emptyMode && !self.idle && !getenv("BOLO_NOTES_IDLE")), @"title": @"Zoom", @"start": [NSDate dateWithTimeIntervalSinceNow:-754]}; }
- (void)hubStartNotes {}
- (void)hubStopNotes {}
- (NSString *)hubNotesFolder { return self.emptyMode ? @"build/pill-preview/no-notes" : @"build/pill-preview/sample-notes"; }
- (BOOL)hubMeetingDetection { return YES; }
- (void)hubSetMeetingDetection:(BOOL)on {}
- (NSDictionary *)hubCorrections { return @{@"baada": @"bata", @"phil": @"phir", @"whisper flow": @"Wispr Flow"}; }
- (NSArray *)hubDictionaryWords { return @[@"Asha", @"Wispr Flow", @"Claude", @"bata", @"phir"]; }
- (void)hubRemoveCorrection:(NSString *)f {}
- (BOOL)hubLearnEdits { return YES; }
- (void)hubSetLearnEdits:(BOOL)on {}
- (NSString *)hubBarEdge { return self.edge ?: @"bottom"; }
- (double)hubBarPosition { return 0.5; }
- (void)hubSetBarEdge:(NSString *)edge position:(double)position {}
- (void)hubRegenerateSummaryInDir:(NSString *)dir completion:(void (^)(NSString *))done { done(nil); }
- (void)hubAsk:(NSString *)q meetings:(NSArray *)m completion:(void (^)(NSDictionary *, NSString *))done { done(nil, nil); }
- (void)hubOrganiseMeetings:(NSArray *)m folders:(NSArray *)f completion:(void (^)(NSArray<NSDictionary *> *_Nullable, NSString *_Nullable))done { done(@[], nil); }
- (NSString *)hubCoachModel { return @"sonnet"; }
- (void)hubSetCoachModel:(NSString *)m {}
- (NSString *)hubStartRep { return nil; }
- (NSDictionary *)hubLiveRepSnapshot { return self.liveSnapshot; }
- (void)hubCancelRep {}
- (void)hubFinishRep:(NSDictionary *)rep completion:(void (^)(NSDictionary *, NSString *))done { done(nil, nil); }
- (void)hubLogWarmup {}
- (void)hubPlaySound:(NSString *)name {}
- (NSDictionary *)hubGymSettings { return @{@"path": self.gymPath ?: @"", @"goal": @40, @"reminder": @YES, @"time": @"18:30"}; }
- (void)hubSetGymPath:(NSString *)path {}
- (NSDictionary *)hubPathUnlocks {
    // Fake meetings: three with weak composure, then two more after picking a path four days ago.
    NSDate *now = [NSDate date];
    NSMutableArray *h = [NSMutableArray array];
    NSUInteger n = self.emptyMode ? 0 : [self.unlockPreview[@"meetings"] ?: @5 unsignedIntegerValue];
    for (NSUInteger i = 0; i < n; i++)
        [h addObject:@{@"date": [now dateByAddingTimeInterval:-(double)(n - i) * 2 * 86400], @"type": i == 1 ? @"hosting" : @"contributing",
                       @"report": @{@"skills": @[@{@"key": @"composure", @"score": @(4 + (i % 2))}, @{@"key": @"structure", @"score": @7}, @{@"key": @"pace", @"score": @6}]}}];
    NSDictionary *st = self.unlockPreview[@"state"] ?: @{@"choice": @"camera", @"since": [now dateByAddingTimeInterval:-5 * 86400]};
    return BoloPathUnlocks(h, st);
}
- (void)hubChooseUnlock:(NSString *)pathId {}
- (void)hubLogBonus {}
- (void)hubSetGymReminder:(BOOL)on time:(NSString *)time {}
- (NSDictionary *)hubSettings {
    return @{@"hotkey": @"right_option", @"language": getenv("BOLO_SETUP_PREVIEW") ? @"en" : @"hinglish", @"goal": @40, @"reminder": @YES, @"time": @"18:30",
             @"coachModel": @"sonnet", @"summaryModel": @"sonnet", @"detect": @YES, @"learn": @YES, @"autoCoach": @YES,
             @"screenContext": @YES, @"sounds": @YES, @"floatingBar": @YES,
             @"aiEngine": getenv("BOLO_ENGINE") ? @(getenv("BOLO_ENGINE")) : @"claude", @"aiProblem": @"",
             @"ollamaModel": @"", @"ollamaModels": @[@"llama3.2:3b", @"qwen2.5:7b"], @"codexModel": @"", @"codexModels": @[@"gpt-5-codex"],
             @"userName": getenv("BOLO_SETUP_PREVIEW") ? @"" : @"Asha", @"userRole": getenv("BOLO_SETUP_PREVIEW") ? @"" : @"Freelancer",
             @"userGoals": @"", @"onboarded": @YES, @"analytics": @YES,
             @"autoStart": @NO, @"endAction": @"ask", @"maxHours": @2, @"openNotes": @NO, @"notesShortcut": @"opt+m",
             @"hideCapture": @NO, @"neverAsk": @[@"WhatsApp", @"FaceTime"], @"notesFolder": @"~/Documents/Bolo Notes"};
}
- (void)hubSetSetting:(NSString *)key value:(id)value {}
- (NSDictionary *)hubSetupFacts {
    // A bare Mac, or one with Homebrew, so the setup previews show the checklists part-way through.
    BOOL brew = getenv("BOLO_SETUP_BREW") != NULL;
    return @{@"clt": @(brew), @"brew": brew ? @"/opt/homebrew/bin/brew" : @"", @"whisper": @"", @"model": @NO,
             @"modelPath": [@"~/models/whisper-ggml/ggml-large-v3-turbo-q5_0.bin" stringByExpandingTildeInPath],
             @"claude": @"", @"npm": @"", @"codex": @"", @"ollamaApp": @NO, @"ollama": @"", @"ollamaRunning": @NO, @"ollamaModels": @0, @"memoryGB": @8};
}
- (BOOL)hubSpeechReady { return NO; }
- (void)hubTestAIEngine:(void (^)(NSString *))done { done(nil); }
- (NSString *)hubDeleteDictationAt:(NSDate *)time text:(NSString *)text { return nil; }
- (NSString *)hubTrashMeetingInDir:(NSString *)dir { return nil; }
- (void)hubTranscribeMeetingInDir:(NSString *)dir {}
- (void)hubStartRoomNotes {}
- (void)hubCoachMeetingInDir:(NSString *)dir completion:(void (^)(NSString *))done { done(nil); }
- (void)hubFindMomentsForSkill:(NSString *)skill inDir:(NSString *)dir completion:(void (^)(NSString *))done { done(nil); }
- (void)hubWriteRecapInDir:(NSString *)dir fresh:(BOOL)fresh completion:(void (^)(NSDictionary *, NSString *))done { done(@{@"subject": @"Recap", @"body": @"Hi,\n\nThanks for the time today."}, nil); }
@end

static void SaveView(NSView *v, NSString *path) {
    [v layoutSubtreeIfNeeded];
    NSBitmapImageRep *rep = [v bitmapImageRepForCachingDisplayInRect:v.bounds];
    [v cacheDisplayInRect:v.bounds toBitmapImageRep:rep];
    [[rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:path atomically:YES];
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSApp.applicationIconImage = [[NSImage alloc] initWithContentsOfFile:@"icon/bolo-icon-1024.png"];
        PreviewActions *pa = [PreviewActions new];
        HubWindow *hub = [[HubWindow alloc] initWithActions:pa];
        SaveView([hub contentViewForPreviewOnPage:0], @"build/pill-preview/hub-home.png");
        SaveView([hub contentViewForPreviewOnPage:1], @"build/pill-preview/hub-notetaker.png");
        SaveView([hub contentViewForPreviewOnPage:2], @"build/pill-preview/hub-transforms.png");
        SaveView([hub contentViewForPreviewOnPage:3], @"build/pill-preview/hub-dictionary.png");
        SaveView([hub notetakerPreviewTab:1 question:nil answer:nil], @"build/pill-preview/notes-actions.png");
        {
            HubWindow *g0 = [[HubWindow alloc] initWithActions:pa];
            SaveView([g0 gymPreviewWithResult:nil rep:nil warmupStep:-1], @"build/pill-preview/gym-choose.png");
            PreviewActions *pv = [PreviewActions new];
            pv.gymPath = @"voice";
            HubWindow *g1 = [[HubWindow alloc] initWithActions:pv];
            SaveView([g1 gymPreviewWithResult:nil rep:nil warmupStep:-1], @"build/pill-preview/gym-path.png");
            HubWindow *g2 = [[HubWindow alloc] initWithActions:pv];
            NSDictionary *lres = @{@"transcript": @"", @"seconds": @14, @"passed": @YES, @"xp": @21,
                                   @"targets": BoloTargetsFromSpec(BoloGymLesson(@"v1.1")[@"targets"], @{@"me": @{@"longestRunSec": @11.2, @"loudnessRangeDb": @6}}, @"", 14, 30)};
            SaveView([g2 gymPreviewLesson:@"v1.1" result:lres], @"build/pill-preview/gym-lesson.png");
        }
        {
            HubWindow *gh = [[HubWindow alloc] initWithActions:pa];
            SaveView([gh gymPreviewWithResult:nil rep:nil warmupStep:-1], @"build/pill-preview/gym-idle.png");
            SaveView([gh gymPreviewWithResult:nil rep:nil warmupStep:2], @"build/pill-preview/gym-warmup.png");
            NSMutableDictionary *rep = [BoloGymRep(@"structure", @[], 0) mutableCopy];
            rep[@"prompt"] = @"So what's the plan if the vendor slips again?"; rep[@"source"] = @"Asked in your meetings";
            NSDictionary *res = @{@"transcript": @"So, I think it kind of depends. The vendor has been slipping, and we've talked about it a lot, and I guess there are a few options. Like maybe we could look at a second vendor, or we could just push the date, and finance probably has views too. So yeah, I think we should maybe discuss it more next week.",
                @"seconds": @20, @"targets": BoloGymTargets(@"structure", nil, @"I think it kind of depends, I guess maybe we could just, probably, I think maybe", 20, 60),
                @"feedback": @{@"score": @3, @"worked": @"You named the real options (second vendor, push the date, finance's view), so the content is there.",
                               @"fix": @"Lead with one clear answer instead of 'it depends', then give a reason and a next step with a date.",
                               @"better": @"If the vendor slips again, we move to a second vendor. Another delay puts the launch date and finance's numbers at risk. This week I'll get quotes, and by [day] we decide."}};
            SaveView([gh gymPreviewWithResult:res rep:rep warmupStep:-1], @"build/pill-preview/gym-result.png");
        }
        SaveView([hub coachPreviewMeeting:0], @"build/pill-preview/coach-voice.png");
        if (getenv("BOLO_UI_PREVIEW")) {
            // The redesigned pages, light then dark, at a normal window size.
            for (NSString *mode in @[@"light", @"dark"]) {
                NSApp.appearance = [NSAppearance appearanceNamed:[mode isEqualToString:@"dark"] ? NSAppearanceNameDarkAqua : NSAppearanceNameAqua];
                PreviewActions *ua = [PreviewActions new];
                ua.gymPath = @"career";
                HubWindow *uh = [[HubWindow alloc] initWithActions:ua];
                SaveView([uh contentViewForPreviewOnPage:0], [NSString stringWithFormat:@"build/pill-preview/ui-home-%@.png", mode]);
                SaveView([uh contentViewForPreviewOnPage:4], [NSString stringWithFormat:@"build/pill-preview/ui-coach-you-%@.png", mode]);
                SaveView([uh contentViewForPreviewOnPage:5], [NSString stringWithFormat:@"build/pill-preview/ui-gym-%@.png", mode]);
                SaveView([uh contentViewForPreviewOnPage:1], [NSString stringWithFormat:@"build/pill-preview/ui-notes-%@.png", mode]);
                SaveView([uh contentViewForPreviewOnPage:6], [NSString stringWithFormat:@"build/pill-preview/ui-dictation-%@.png", mode]);
                if (getenv("BOLO_FULL_PREVIEW")) {
                    for (NSNumber *pg in @[@0, @1, @4, @5, @6, @3, @2])
                        SaveView([uh contentViewForPreviewOnPage:pg.integerValue], [NSString stringWithFormat:@"build/pill-preview/full-%@-%@.png", pg, mode]);
                }
                SaveView(BoloFigureSheet(), [NSString stringWithFormat:@"build/pill-preview/figures-%@.png", mode]);
                SaveView([uh gymPreviewWithResult:nil rep:nil warmupStep:1], [NSString stringWithFormat:@"build/pill-preview/fig-warmup-%@.png", mode]);
                SaveView([uh gymPreviewLesson:@"v5.2" result:nil], [NSString stringWithFormat:@"build/pill-preview/fig-lesson-%@.png", mode]);
                SaveView([uh gymPreviewLesson:@"c2.3" result:nil], [NSString stringWithFormat:@"build/pill-preview/bbg-lesson-%@.png", mode]);
                SaveView([uh gymPreviewLesson:@"v2.2" result:nil], [NSString stringWithFormat:@"build/pill-preview/cue-beat-%@.png", mode]);
                SaveView([uh gymPreviewLesson:@"g3.1" result:nil], [NSString stringWithFormat:@"build/pill-preview/cue-stress-%@.png", mode]);
                for (int gt = 0; gt < 3; gt++) SaveView([uh gymPreviewTab:gt], [NSString stringWithFormat:@"build/pill-preview/gymtab-%d-%@.png", gt, mode]);
                SaveView([uh gymPreviewLesson:@"v1.1" result:nil], [NSString stringWithFormat:@"build/pill-preview/live-before-%@.png", mode]);
                ua.liveSnapshot = @{@"levelDb": @-22, @"activeNow": @YES, @"pitchHzNow": @131, @"currentRunSec": @6.4, @"longestRunSec": @6.4,
                                    @"loudnessRangeDb": @13, @"seconds": @11};
                SaveView([uh gymPreviewLesson:@"v1.1" result:@{@"recording": @YES}], [NSString stringWithFormat:@"build/pill-preview/live-during-%@.png", mode]);
                ua.liveSnapshot = @{@"levelDb": @-24, @"activeNow": @YES, @"pitchHzNow": @142, @"loudnessRangeDb": @11, @"pitchRangeSt": @4.2,
                                    @"fadingNowDb": @7, @"checkedEndings": @2, @"trailedEndings": @0, @"pauses": @1, @"pausesPerMin": @1.4, @"seconds": @24};
                SaveView([uh gymPreviewLesson:@"v3.4" result:@{@"recording": @YES}], [NSString stringWithFormat:@"build/pill-preview/live-melody-%@.png", mode]);
                ua.liveSnapshot = nil;
            }
            NSApp.appearance = nil;
        }
        SaveView([hub coachPreviewMeeting:2], @"build/pill-preview/coach-report.png");
        SaveView([hub coachPreviewMeeting:3], @"build/pill-preview/coach-personal.png");
        NSDictionary *ans = @{@"answer": @"Enterprise pricing was set at 40 dollars a seat per month, with a 10 percent discount for annual plans. "
                                         @"Priya still has to confirm the discount with finance before it goes on the website.",
                              @"sources": @[@{@"dir": @"build/pill-preview/sample-notes/2026-11-14 1030 Zoom", @"title": @"Beta launch and pricing",
                                              @"date": [NSDate dateWithTimeIntervalSinceNow:-2 * 86400], @"at": @"00:04:12",
                                              @"quote": @"Let's lock enterprise at forty a seat, ten percent off annual."}]};
        SaveView([hub notetakerPreviewTab:0 question:@"What did we decide about enterprise pricing?" answer:ans], @"build/pill-preview/notes-ask.png");
        SaveView([hub notetakerPreviewTab:0 question:nil answer:nil], @"build/pill-preview/notes-summary.png");
        SaveView([hub notetakerPreviewTab:3 question:nil answer:nil], @"build/pill-preview/notes-mine.png");
        for (NSString *edge in @[@"left", @"right", @"bottom"]) {
            PreviewActions *pe = [PreviewActions new];
            pe.edge = edge;
            FloatingBar *eb = [[FloatingBar alloc] initWithActions:pe];
            SaveView([eb viewForPreviewExpanded:NO], [NSString stringWithFormat:@"build/pill-preview/bar-%@-collapsed.png", edge]);
            SaveView([[[FloatingBar alloc] initWithActions:pe] viewForPreviewExpanded:YES], [NSString stringWithFormat:@"build/pill-preview/bar-%@-expanded.png", edge]);
            SaveView([[[FloatingBar alloc] initWithActions:pe] viewForPreviewUprightHover:0], [NSString stringWithFormat:@"build/pill-preview/bar-%@-hover-mic.png", edge]);
            SaveView([[[FloatingBar alloc] initWithActions:pe] viewForPreviewUprightHover:1], [NSString stringWithFormat:@"build/pill-preview/bar-%@-hover-meet.png", edge]);
            SaveView([[[FloatingBar alloc] initWithActions:pe] viewForPreviewUprightHover:2], [NSString stringWithFormat:@"build/pill-preview/bar-%@-hover-polish.png", edge]);
            SaveView([[[FloatingBar alloc] initWithActions:pe] viewForPreviewLive:YES], [NSString stringWithFormat:@"build/pill-preview/bar-%@-live.png", edge]);
            SaveView([[[FloatingBar alloc] initWithActions:pe] viewForPreviewLive:NO], [NSString stringWithFormat:@"build/pill-preview/bar-%@-live-collapsed.png", edge]);
        }
        printf("settings script: %s\n", [[BoloApp new] writeClaudeSettingsScript].UTF8String);
        if (getenv("BOLO_VIDEO_ASSETS")) {
            NSString *vd = @"build/video-assets";
            [[NSFileManager defaultManager] createDirectoryAtPath:vd withIntermediateDirectories:YES attributes:nil error:nil];
            PillView *pv = [[PillView alloc] initWithFrame:NSMakeRect(0, 0, 200, 44)];
            pv.mode = PillListening; pv.text = @"Listening";
            double ph = 0;
            for (int f = 0; f < 120; f++) {   // 4 s of listening: quiet, then a spoken phrase
                double t = f / 30.0;
                double speech = (t > 0.35 && t < 3.6) ? 0.5 + 0.5 * fabs(sin(t * 7.3)) * fabs(sin(t * 2.3 + 0.4)) : 0.06;
                ph += (1.0 / 30) * (0.45 + 2.6 * speech);
                [pv setPhase:ph shownLevel:speech];
                RenderPill(pv, [vd stringByAppendingFormat:@"/listen-%03d.png", f], nil);
            }
            pv.mode = PillWorking; pv.text = @"Transcribing";
            for (int f = 0; f < 30; f++) { [pv setPhase:f / 30.0 shownLevel:0]; RenderPill(pv, [vd stringByAppendingFormat:@"/working-%03d.png", f], nil); }
            pv.text = @"Polish";
            for (int f = 0; f < 30; f++) { [pv setPhase:f / 30.0 shownLevel:0]; RenderPill(pv, [vd stringByAppendingFormat:@"/polish-%03d.png", f], nil); }
            PreviewActions *idle = [PreviewActions new];
            idle.idle = YES;
            HubWindow *h3 = [[HubWindow alloc] initWithActions:idle];
            SaveView([h3 notetakerPreviewTab:0 question:nil answer:nil], [vd stringByAppendingString:@"/notes-summary.png"]);
            SaveView([h3 notetakerPreviewTab:1 question:nil answer:nil], [vd stringByAppendingString:@"/notes-actions.png"]);
            FloatingBar *vb = [[FloatingBar alloc] initWithActions:idle];
            SaveView([vb viewForPreviewExpanded:YES], [vd stringByAppendingString:@"/bar-expanded.png"]);
        }
        PreviewActions *empty = [PreviewActions new];
        empty.emptyMode = YES;
        HubWindow *hub2 = [[HubWindow alloc] initWithActions:empty];
        SaveView([hub2 contentViewForPreviewOnPage:1], @"build/pill-preview/notes-empty.png");
        FloatingBar *bar = [[FloatingBar alloc] initWithActions:pa];
        SaveView([bar viewForPreviewExpanded:NO], @"build/pill-preview/bar-collapsed.png");
        SaveView([bar viewForPreviewExpanded:YES], @"build/pill-preview/bar-expanded.png");
        NSString *dir = @"build/pill-preview";
        [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
        for (NSString *mode in @[@"light", @"dark"]) {
            NSApp.appearance = [NSAppearance appearanceNamed:[mode isEqualToString:@"dark"] ? NSAppearanceNameDarkAqua : NSAppearanceNameAqua];
            Card *cue = [Card showTitle:@"Before you start: contributing"
                                   body:@"Make one strong point with a number behind it.\n\nAssertive language: drop \"I think\", \"just\" and \"maybe\"."
                                   note:@"Closes in 40 s" text:nil buttons:@[@"I'm leading", @"Just listening"] timeout:0 timeoutChoice:0 handler:nil];
            SaveView([cue surface], [NSString stringWithFormat:@"%@/cue-%@.png", dir, mode]);
            [cue dismiss];
            Card *cant = [Card showTitle:@"Couldn't type it here" body:@"This app doesn't accept typed text. The dictation is below and on your clipboard."
                                    note:nil text:@"Three things today: launch, pricing, onboarding. The one I need decided before we leave is pricing."
                                 buttons:@[@"Copy", @"Close"] timeout:0 timeoutChoice:0 handler:nil];
            SaveView([cant surface], [NSString stringWithFormat:@"%@/cue-text-%@.png", dir, mode]);
            [cant dismiss];
            FloatingBar *fb = [[FloatingBar alloc] initWithActions:pa];
            SaveView([fb viewForPreviewExpanded:YES], [NSString stringWithFormat:@"%@/bar-expanded-%@.png", dir, mode]);
            PillView *pv2 = [[PillView alloc] initWithFrame:NSMakeRect(0, 0, 200, kPillH)];
            pv2.hint = @"press Right Option to stop";
            pv2.mode = PillListening; pv2.text = @"Listening"; pv2.startedAt = CACurrentMediaTime() - 4; [pv2 setPhase:0.55 shownLevel:0.9];
            RenderPill(pv2, [NSString stringWithFormat:@"%@/pill-listen-%@.png", dir, mode], [mode isEqualToString:@"dark"] ? [NSColor colorWithWhite:0.12 alpha:1] : [NSColor colorWithCalibratedRed:0.86 green:0.87 blue:0.90 alpha:1]);
            pv2.mode = PillWorking; pv2.text = @"Writing it down";
            RenderPill(pv2, [NSString stringWithFormat:@"%@/pill-work-%@.png", dir, mode], [mode isEqualToString:@"dark"] ? [NSColor colorWithWhite:0.12 alpha:1] : [NSColor colorWithCalibratedRed:0.86 green:0.87 blue:0.90 alpha:1]);
            PreviewActions *ea = [PreviewActions new]; ea.emptyMode = YES;
            HubWindow *eh = [[HubWindow alloc] initWithActions:ea];
            SaveView([eh contentViewForPreviewOnPage:1], [NSString stringWithFormat:@"%@/empty-notes-%@.png", dir, mode]);
            SaveView([eh contentViewForPreviewOnPage:4], [NSString stringWithFormat:@"%@/empty-you-%@.png", dir, mode]);
            HubWindow *ch = [[HubWindow alloc] initWithActions:pa];
            SaveView([ch gymPreviewTab:1], [NSString stringWithFormat:@"%@/chooser-%@.png", dir, mode]);
            PreviewActions *early = [PreviewActions new]; early.unlockPreview = @{@"meetings": @1, @"state": @{}};
            SaveView([[[HubWindow alloc] initWithActions:early] gymPreviewTab:1], [NSString stringWithFormat:@"%@/chooser-early-%@.png", dir, mode]);
            PreviewActions *picked = [PreviewActions new]; picked.unlockPreview = @{@"meetings": @3, @"state": @{}};
            SaveView([[[HubWindow alloc] initWithActions:picked] gymPreviewTab:1], [NSString stringWithFormat:@"%@/chooser-unlocked-%@.png", dir, mode]);
            SaveView([eh coachPreviewMeeting:-1], [NSString stringWithFormat:@"%@/empty-coach-%@.png", dir, mode]);
            SaveView([eh contentViewForPreviewOnPage:6], [NSString stringWithFormat:@"%@/empty-dictation-%@.png", dir, mode]);
            SaveView([ch settingsPreview], [NSString stringWithFormat:@"%@/settings-%@.png", dir, mode]);
            if (getenv("BOLO_SETUP_PREVIEW"))
                for (NSInteger st = 0; st < 5; st++)
                    SaveView([SetupWindow previewWithActions:pa step:st], [NSString stringWithFormat:@"%@/setup-%ld-%@.png", dir, (long)st, mode]);
        }
        NSApp.appearance = nil;
        NSColor *desk = [NSColor colorWithCalibratedRed:0.86 green:0.87 blue:0.90 alpha:1];
        PillView *v = [[PillView alloc] initWithFrame:NSMakeRect(0, 0, 200, 44)];
        struct { PillMode m; const char *text; double phase, level; const char *name; } stills[] = {
            {PillListening, "Listening", 0.15, 0.15, "1-listening-quiet"},
            {PillListening, "Listening", 0.55, 0.95, "2-listening-speaking"},
            {PillHandsFree, "Hands-free", 0.35, 0.6, "3-hands-free"},
            {PillWorking, "Writing it down", 0.2, 0, "4-transcribing"},
            {PillMessage, "Bolo is ready. Hold Right Option to dictate", 0, 0, "5-message"},
            {PillMessage, "Learned Paige, used when it's on screen", 0, 0, "6-learned"},
        };
        for (size_t i = 0; i < sizeof stills / sizeof stills[0]; i++) {
            v.mode = stills[i].m; v.text = @(stills[i].text);
            v.hint = @"press Right Option to stop";
            v.startedAt = stills[i].m == PillListening ? CACurrentMediaTime() - 4 : 0;
            [v setPhase:stills[i].phase shownLevel:stills[i].level];
            RenderPill(v, [dir stringByAppendingFormat:@"/%s.png", stills[i].name], desk);
        }
        // Animation frames: quiet, then a spoken phrase, then quiet again.
        v.mode = PillListening; v.text = @"Listening";
        double phase = 0;
        for (int f = 0; f < 90; f++) {
            double t = f / 30.0;
            double speech = (t > 0.6 && t < 2.4) ? 0.55 + 0.45 * fabs(sin(t * 7.3)) * fabs(sin(t * 2.1 + 0.4)) : 0.05;
            phase += (1.0 / 30) * (0.45 + 2.6 * speech);
            [v setPhase:phase shownLevel:speech];
            RenderPill(v, [dir stringByAppendingFormat:@"/frame-%03d.png", f], desk);
        }
    }
    return 0;
}
#else
int main(int argc, const char *argv[]) {
    @autoreleasepool {
        NSApplication *app = NSApplication.sharedApplication;
        // A regular app gets a Dock icon, which is what lets you right-click it and choose Keep in Dock.
        app.activationPolicy = NSApplicationActivationPolicyRegular;
        BoloApp *delegate = [BoloApp new];
        app.delegate = delegate;
        [app run];
    }
    return 0;
}
#endif
