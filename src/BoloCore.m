#import "BoloCore.h"
#import <NaturalLanguage/NaturalLanguage.h>
#import <sys/sysctl.h>

#pragma mark - Config

@implementation BoloConfig

+ (NSString *)supportDir {
    NSString *dir = [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/Bolo"];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    return dir;
}

+ (NSString *)configPath {
    return [[self supportDir] stringByAppendingPathComponent:@"config.json"];
}

- (instancetype)init {
    if ((self = [super init])) {
        _hotkey = @"fn+r";
        _holdThresholdMs = 300;
        _minDictationMs = 500;
        _maxDictationSec = 600;
        _language = @"en";
        _meetingLanguage = @"same";
        _whisperCli = @"/opt/homebrew/bin/whisper-cli";
        _model = @"~/models/whisper-ggml/ggml-large-v3-turbo-q5_0.bin";
        _threads = 6;
        _dictionary = @[@"Claude"];
        _replacements = @{};
        _sounds = YES;
        _meetingDetection = YES;
        _meetingAskAfterSec = 6;
        _meetingCardTimeoutSec = 45;
        _meetingEndGraceSec = 20;
        _meetingMaxHours = 2;
        _meetingEndAction = @"ask";
        _autoStartNotes = NO;
        _openNotesWhenReady = NO;
        _meetingShortcut = @"";
        _hideFromScreenShare = NO;
        _neverAskApps = @[];
        _summarizeWithClaude = YES;
        _claudePath = @"~/.local/bin/claude";
        _claudeModel = @"sonnet";
        _aiEngine = @"claude";
        _codexPath = @"";
        _codexModel = @"";
        _ollamaURL = @"http://localhost:11434";
        _ollamaModel = @"";
        _notesFolder = @"~/Documents/Bolo Notes";
        _transforms = @[
            @{@"name": @"Polish", @"description": @"Improve clarity and conciseness", @"key": @"1",
              @"prompt": @"Improve the clarity and conciseness of this text. Fix grammar, spelling and punctuation. "
                         @"Keep the meaning, the tone and the language it is written in (keep Hinglish as Hinglish in Latin letters). "
                         @"Do not add new information."}];
        _transformModel = @"haiku";
        _showFloatingBar = YES;
        _learnEdits = YES;
        _barEdge = @"bottom";
        _barPosition = 0.5;
        _liveTranscription = YES;
        _whisperServer = @"/opt/homebrew/bin/whisper-server";
        _liveIdleMinutes = 3;
        _coachModel = @"sonnet";
        _autoCoach = YES;
        _gymPath = @"";
        _gymRecommended = @"";
        _gymUnlocked = @[];
        _gymUnlockChoice = @"";
        _dailyGoalXP = 40;
        _gymReminder = YES;
        _gymReminderTime = @"18:30";
        _contextOnlyWords = @[];
        _screenContext = YES;
        _userName = @"";
        _userRole = @"";
        _userGoals = @"";
        _onboarded = NO;
        _analytics = YES;
        _analyticsId = @"";
    }
    return self;
}

static NSArray<NSString *> *ConfigKeys(void) {
    return @[@"hotkey", @"holdThresholdMs", @"minDictationMs", @"maxDictationSec", @"language",
             @"meetingLanguage", @"whisperCli", @"model", @"threads", @"dictionary", @"replacements",
             @"sounds", @"meetingDetection", @"meetingAskAfterSec", @"meetingCardTimeoutSec",
             @"meetingEndGraceSec", @"meetingMaxHours", @"meetingEndAction", @"autoStartNotes", @"openNotesWhenReady", @"meetingShortcut", @"hideFromScreenShare", @"neverAskApps", @"summarizeWithClaude",
             @"claudePath", @"claudeModel", @"aiEngine", @"codexPath", @"codexModel", @"ollamaURL", @"ollamaModel", @"notesFolder", @"transforms", @"transformModel", @"showFloatingBar", @"learnEdits", @"barEdge", @"barPosition", @"liveTranscription", @"whisperServer", @"liveIdleMinutes", @"coachModel", @"autoCoach", @"gymPath", @"gymRecommended", @"gymUnlocked", @"gymUnlockChoice", @"gymUnlockSince", @"dailyGoalXP", @"gymReminder", @"gymReminderTime", @"contextOnlyWords", @"screenContext", @"userName", @"userRole", @"userGoals", @"onboarded", @"analytics", @"analyticsId"];
}

+ (instancetype)load {
    BoloConfig *cfg = [BoloConfig new];
    NSData *data = [NSData dataWithContentsOfFile:[self configPath]];
    NSDictionary *json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    if ([json isKindOfClass:[NSDictionary class]]) {
        for (NSString *key in ConfigKeys()) {
            id v = json[key];
            if (v && v != [NSNull null]) {
                @try { [cfg setValue:v forKey:key]; } @catch (__unused NSException *e) {}
            }
        }
    }
    // A random ID made on this Mac, only for counting installs. It isn't tied to the person in any way.
    if (!cfg.analyticsId.length) cfg.analyticsId = NSUUID.UUID.UUIDString.lowercaseString;
    // Rewrite so new keys from later versions show up in the file.
    [cfg save];
    return cfg;
}

- (void)save {
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    for (NSString *key in ConfigKeys()) d[key] = [self valueForKey:key] ?: [NSNull null];
    NSData *data = [NSJSONSerialization dataWithJSONObject:d
                                                   options:NSJSONWritingPrettyPrinted | NSJSONWritingSortedKeys
                                                     error:nil];
    [data writeToFile:[BoloConfig configPath] atomically:YES];
}

- (NSString *)expand:(NSString *)path { return [path stringByExpandingTildeInPath]; }

- (NSString *)effectiveMeetingLanguage {
    return [self.meetingLanguage isEqualToString:@"same"] ? self.language : self.meetingLanguage;
}

@end

#pragma mark - Hinglish romanizer

typedef NS_ENUM(int, VowelKind) { VInherent, VNone, VExplicit };

@interface RomUnit : NSObject
@property (nonatomic, copy) NSString *cons;   // "" for a standalone vowel
@property (nonatomic) VowelKind kind;
@property (nonatomic, copy) NSString *vowel;  // short form
@property (nonatomic, copy) NSString *longVowel; // used when the syllable is closed (kaam, theek, doodh)
@property (nonatomic) BOOL nasal;
@property (nonatomic) BOOL visarga;
@end
@implementation RomUnit @end

BOOL BoloHasDevanagari(NSString *text) {
    for (NSUInteger i = 0; i < text.length; i++) {
        unichar c = [text characterAtIndex:i];
        if (c >= 0x0900 && c <= 0x097F) return YES;
    }
    return NO;
}

static NSDictionary<NSNumber *, NSString *> *Consonants(void) {
    static NSDictionary *m;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        m = @{@0x0915:@"k", @0x0916:@"kh", @0x0917:@"g", @0x0918:@"gh", @0x0919:@"n",
              @0x091A:@"ch", @0x091B:@"chh", @0x091C:@"j", @0x091D:@"jh", @0x091E:@"n",
              @0x091F:@"t", @0x0920:@"th", @0x0921:@"d", @0x0922:@"dh", @0x0923:@"n",
              @0x0924:@"t", @0x0925:@"th", @0x0926:@"d", @0x0927:@"dh", @0x0928:@"n",
              @0x092A:@"p", @0x092B:@"ph", @0x092C:@"b", @0x092D:@"bh", @0x092E:@"m",
              @0x092F:@"y", @0x0930:@"r", @0x0932:@"l", @0x0933:@"l", @0x0935:@"v",
              @0x0936:@"sh", @0x0937:@"sh", @0x0938:@"s", @0x0939:@"h",
              @0x0958:@"q", @0x0959:@"kh", @0x095A:@"gh", @0x095B:@"z", @0x095C:@"d",
              @0x095D:@"dh", @0x095E:@"f", @0x095F:@"y"};
    });
    return m;
}

// short form, long form (closed syllable)
static NSArray<NSString *> *Matra(unichar c) {
    switch (c) {
        case 0x093E: return @[@"a", @"aa"];
        case 0x093F: return @[@"i", @"i"];
        case 0x0940: return @[@"i", @"ee"];
        case 0x0941: return @[@"u", @"u"];
        case 0x0942: return @[@"u", @"oo"];
        case 0x0943: return @[@"ri", @"ri"];
        case 0x0945: case 0x0947: return @[@"e", @"e"];
        case 0x0948: return @[@"ai", @"ai"];
        case 0x0949: case 0x094B: return @[@"o", @"o"];
        case 0x094C: return @[@"au", @"au"];
    }
    return nil;
}

static NSString *IndependentVowel(unichar c) {
    switch (c) {
        case 0x0905: return @"a";
        case 0x0906: return @"aa";
        case 0x0907: return @"i";
        case 0x0908: return @"ee";
        case 0x0909: return @"u";
        case 0x090A: return @"oo";
        case 0x090B: return @"ri";
        case 0x090D: case 0x090F: return @"e";
        case 0x0910: return @"ai";
        case 0x0911: case 0x0913: return @"o";
        case 0x0914: return @"au";
    }
    return nil;
}

static NSString *RomanizeWord(NSString *word) {
    NSDictionary *cons = Consonants();
    NSMutableArray<RomUnit *> *u = [NSMutableArray array];
    for (NSUInteger i = 0; i < word.length; i++) {
        unichar c = [word characterAtIndex:i];
        NSString *k = cons[@(c)];
        if (k) {
            RomUnit *r = [RomUnit new]; r.cons = k; r.kind = VInherent; r.vowel = @"a"; r.longVowel = @"a";
            [u addObject:r];
            continue;
        }
        RomUnit *last = u.lastObject;
        if (c == 0x093C && last) { // nukta changes the consonant before it
            NSDictionary *nuk = @{@"k":@"q", @"j":@"z", @"ph":@"f", @"kh":@"kh", @"g":@"gh", @"d":@"d", @"dh":@"dh"};
            if (nuk[last.cons]) last.cons = nuk[last.cons];
            continue;
        }
        if (c == 0x094D && last) { last.kind = VNone; continue; }
        NSArray *m = Matra(c);
        if (m && last) { last.kind = VExplicit; last.vowel = m[0]; last.longVowel = m[1]; continue; }
        NSString *iv = IndependentVowel(c);
        if (iv) {
            RomUnit *r = [RomUnit new]; r.cons = @""; r.kind = VExplicit; r.vowel = iv; r.longVowel = iv;
            [u addObject:r];
            continue;
        }
        if ((c == 0x0902 || c == 0x0901) && last) { last.nasal = YES; continue; }
        if (c == 0x0903 && last) { last.visarga = YES; continue; }
    }
    NSUInteger n = u.count;
    if (n == 0) return @"";

    // Schwa deletion: Hindi drops the silent "a" at the end of a word (kal, ghar)
    // and in the middle when a vowel sits on both sides (karna, bolta).
    if (n > 1) {
        RomUnit *f = u[n - 1];
        BOOL clusterBefore = u[n - 2].kind == VNone;
        if (f.kind == VInherent && f.cons.length && !f.nasal && !clusterBefore) f.kind = VNone;
    }
    for (NSInteger i = (NSInteger)n - 2; i >= 1; i--) {
        RomUnit *cur = u[i], *prev = u[i - 1], *next = u[i + 1];
        if (cur.kind != VInherent || cur.nasal || !cur.cons.length) continue;
        BOOL prevHasVowel = prev.kind != VNone;
        BOOL nextHasVowel = next.cons.length && next.kind != VNone;
        if (prevHasVowel && nextHasVowel) cur.kind = VNone;
    }

    NSMutableString *out = [NSMutableString string];
    for (NSUInteger i = 0; i < n; i++) {
        RomUnit *r = u[i];
        NSString *c = r.cons;
        // "achchha" reads oddly; Hinglish writers use "accha".
        if ([c isEqualToString:@"ch"] && r.kind == VNone && i + 1 < n && [u[i + 1].cons isEqualToString:@"chh"]) c = @"c";
        if ([c isEqualToString:@"chh"] && i > 0 && u[i - 1].kind == VNone && [u[i - 1].cons isEqualToString:@"ch"]) c = @"ch";
        [out appendString:c];
        if (r.kind == VNone) continue;
        BOOL lastUnit = i == n - 1;
        BOOL closedByFinal = (i == n - 2) && u[n - 1].kind == VNone && u[n - 1].cons.length;
        NSString *v = r.vowel;
        if (r.kind == VExplicit && (closedByFinal || (lastUnit && r.nasal && ([r.longVowel isEqualToString:@"aa"] || [r.longVowel isEqualToString:@"oo"])))) {
            v = r.longVowel;
        }
        if (lastUnit && r.nasal && [v isEqualToString:@"e"]) v = @"ei"; // में -> mein
        [out appendString:v];
        if (r.nasal) {
            NSString *nextCons = i + 1 < n ? u[i + 1].cons : @"";
            BOOL labial = [@[@"p", @"ph", @"b", @"bh", @"m"] containsObject:nextCons];
            [out appendString:labial ? @"m" : @"n"];
        }
        if (r.visarga) [out appendString:@"h"];
    }
    return out;
}

NSString *BoloRomanize(NSString *text) {
    if (!BoloHasDevanagari(text)) return text;
    NSMutableString *out = [NSMutableString string];
    NSMutableString *word = [NSMutableString string];
    void (^flush)(void) = ^{
        if (word.length) { [out appendString:RomanizeWord(word)]; [word setString:@""]; }
    };
    for (NSUInteger i = 0; i < text.length; i++) {
        unichar c = [text characterAtIndex:i];
        if (c >= 0x0966 && c <= 0x096F) { flush(); [out appendFormat:@"%d", c - 0x0966]; continue; }
        if (c == 0x0964 || c == 0x0965) { flush(); [out appendString:@"."]; continue; }
        if (c == 0x0950) { flush(); [out appendString:@"om"]; continue; }
        if (c >= 0x0900 && c <= 0x097F) { [word appendFormat:@"%C", c]; continue; }
        flush();
        [out appendFormat:@"%C", c];
    }
    flush();
    return out;
}

#pragma mark - Clean-up

static NSString *RegexReplace(NSString *s, NSString *pattern, NSString *tmpl) {
    NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:pattern
                                                                        options:NSRegularExpressionCaseInsensitive
                                                                          error:nil];
    return [re stringByReplacingMatchesInString:s options:0 range:NSMakeRange(0, s.length) withTemplate:tmpl];
}

NSString *BoloCleanTranscript(NSString *text, NSDictionary<NSString *, NSString *> *replacements) {
    NSString *s = text ?: @"";
    s = RegexReplace(s, @"\\[[^\\]]*\\]", @"");
    s = RegexReplace(s, @"\\((?:[^)]*(?:music|applause|laugh|foreign|inaudible|silence|noise|speaking)[^)]*)\\)", @"");
    s = RegexReplace(s, @"\\*[^*]*\\*", @"");
    s = RegexReplace(s, @"(^|[\\s,.])(?:u+m+|u+h+|e+r+m+|h+m+)(?=[\\s,.!?]|$)[,]?", @"$1");
    s = RegexReplace(s, @"\\s+", @" ");
    s = RegexReplace(s, @"\\s+([,.!?;:])", @"$1");
    s = RegexReplace(s, @"^[,.\\s]+", @"");
    s = [s stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    // Whisper can also get stuck on one word or short phrase ("factory, factory, factory, factory"); four or more in a row is a loop, keep one.
    s = RegexReplace(s, @"(?<![\\p{L}\\p{N}])([\\p{L}\\p{M}\\p{N}'-]+(?:\\s+[\\p{L}\\p{M}\\p{N}'-]+){0,2})(?:[,.]?\\s+\\1(?![\\p{L}\\p{N}])){3,}", @"$1");
    // A longer phrase said twice back to back ("as I have not given any credits. I have not given any credits.") is a loop too.
    s = RegexReplace(s, @"(?<![\\p{L}\\p{N}])((?:[\\p{L}\\p{M}\\p{N}'-]+[,.]?\\s+){3,11}[\\p{L}\\p{M}\\p{N}'-]+)[,.!?]?\\s+\\1(?![\\p{L}\\p{N}])", @"$1");
    // Whisper sometimes loops and writes the same sentence twice in a row; keep one.
    NSRegularExpression *sentRe = [NSRegularExpression regularExpressionWithPattern:@"[^.!?।]+[.!?।]*" options:0 error:nil];
    NSMutableArray<NSString *> *sentences = [NSMutableArray array];
    NSString *prevKey = nil;
    for (NSTextCheckingResult *m in [sentRe matchesInString:s options:0 range:NSMakeRange(0, s.length)]) {
        NSString *sent = [[s substringWithRange:m.range] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        if (!sent.length) continue;
        NSString *key = [[sent lowercaseString] stringByTrimmingCharactersInSet:[NSCharacterSet punctuationCharacterSet]];
        if (prevKey && [key isEqualToString:prevKey]) continue;
        prevKey = key;
        [sentences addObject:sent];
    }
    if (sentences.count) s = [sentences componentsJoinedByString:@" "];
    for (NSString *from in replacements) {
        NSString *pattern = [NSString stringWithFormat:@"\\b%@\\b", [NSRegularExpression escapedPatternForString:from]];
        s = RegexReplace(s, pattern, [NSRegularExpression escapedTemplateForString:replacements[from]]);
    }
    if (s.length) {
        s = [[[s substringToIndex:1] uppercaseString] stringByAppendingString:[s substringFromIndex:1]];
    }
    return s;
}

#pragma mark - Whisper

NSString *BoloWhisperLanguage(NSString *language) {
    if ([language isEqualToString:@"en"]) return @"en";
    if ([language isEqualToString:@"hi"] || [language isEqualToString:@"hinglish"]) return @"hi";
    return @"auto";
}

NSString *BoloWhisperPrompt(NSString *language, NSArray<NSString *> *dictionary) {
    NSString *lead = @"";
    // Whisper copies the script and style of its prompt, so a Latin-letter
    // Hinglish sample pushes it towards Hinglish instead of Devanagari.
    if ([language isEqualToString:@"hinglish"]) lead = @"Haan theek hai, main kal office jaunga. Meeting ke baad call karte hain, okay?";
    else if ([language isEqualToString:@"hi"]) lead = @"हाँ ठीक है, मैं कल ऑफिस जाऊँगा।";
    else if ([language isEqualToString:@"en"]) lead = @"Okay, here is a quick note.";
    NSString *dict = dictionary.count ? [dictionary componentsJoinedByString:@", "] : @"";
    if (lead.length && dict.length) return [NSString stringWithFormat:@"%@ %@.", lead, dict];
    return lead.length ? lead : dict;
}

static void PutLE32(NSMutableData *d, uint32_t v) { [d appendBytes:&v length:4]; }
static void PutLE16(NSMutableData *d, uint16_t v) { [d appendBytes:&v length:2]; }

BOOL BoloWriteWav(NSString *path, const float *samples, NSUInteger count, int sampleRate) {
    NSMutableData *d = [NSMutableData dataWithCapacity:44 + count * 2];
    uint32_t dataBytes = (uint32_t)(count * 2);
    [d appendBytes:"RIFF" length:4]; PutLE32(d, 36 + dataBytes);
    [d appendBytes:"WAVEfmt " length:8]; PutLE32(d, 16);
    PutLE16(d, 1); PutLE16(d, 1); PutLE32(d, (uint32_t)sampleRate); PutLE32(d, (uint32_t)sampleRate * 2);
    PutLE16(d, 2); PutLE16(d, 16);
    [d appendBytes:"data" length:4]; PutLE32(d, dataBytes);
    int16_t *pcm = malloc(count * 2);
    for (NSUInteger i = 0; i < count; i++) {
        float s = fmaxf(-1.f, fminf(1.f, samples[i]));
        pcm[i] = (int16_t)(s < 0 ? s * 32768.f : s * 32767.f);
    }
    [d appendBytes:pcm length:count * 2];
    free(pcm);
    return [d writeToFile:path atomically:YES];
}

float BoloRMS(const float *samples, NSUInteger count) {
    if (!count) return 0;
    double acc = 0;
    for (NSUInteger i = 0; i < count; i++) acc += (double)samples[i] * samples[i];
    return (float)sqrt(acc / count);
}

int BoloRun(NSString *launchPath, NSArray<NSString *> *args, NSString *stdinText, NSString *cwd,
            double timeoutSec, NSString **outText, NSString **errText) {
    NSTask *task = [NSTask new];
    task.executableURL = [NSURL fileURLWithPath:launchPath];
    task.arguments = args;
    if (cwd) task.currentDirectoryURL = [NSURL fileURLWithPath:cwd];
    NSMutableDictionary *env = [[[NSProcessInfo processInfo] environment] mutableCopy];
    // Apps started from Finder get a bare PATH; whisper and claude need Homebrew and ~/.local/bin.
    NSString *extra = [NSString stringWithFormat:@"/opt/homebrew/bin:/usr/local/bin:%@/.local/bin:/usr/bin:/bin:/usr/sbin:/sbin",
                       NSHomeDirectory()];
    env[@"PATH"] = env[@"PATH"] ? [NSString stringWithFormat:@"%@:%@", extra, env[@"PATH"]] : extra;
    // The voiceprint helper is built without a fixed library path, because the speech library lives in
    // each user's own Application Support folder.
    if ([launchPath.lastPathComponent isEqualToString:@"bolo-voiceprint"])
        env[@"DYLD_FALLBACK_LIBRARY_PATH"] = [[BoloConfig supportDir] stringByAppendingPathComponent:@"speakers/sherpa-onnx-v2.0.4-osx-arm64-shared/lib"];
    task.environment = env;
    NSPipe *outPipe = [NSPipe pipe], *errPipe = [NSPipe pipe], *inPipe = [NSPipe pipe];
    task.standardOutput = outPipe;
    task.standardError = errPipe;
    task.standardInput = stdinText ? inPipe : [NSFileHandle fileHandleWithNullDevice];
    NSMutableData *outData = [NSMutableData data], *errData = [NSMutableData data];
    outPipe.fileHandleForReading.readabilityHandler = ^(NSFileHandle *h) {
        NSData *chunk = h.availableData;
        @synchronized (outData) { [outData appendData:chunk]; }
    };
    errPipe.fileHandleForReading.readabilityHandler = ^(NSFileHandle *h) {
        NSData *chunk = h.availableData;
        @synchronized (errData) { [errData appendData:chunk]; }
    };
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    task.terminationHandler = ^(__unused NSTask *t) { dispatch_semaphore_signal(done); };
    NSError *err = nil;
    if (![task launchAndReturnError:&err]) {
        if (errText) *errText = err.localizedDescription ?: @"could not start";
        return -1;
    }
    if (stdinText) {
        NSFileHandle *w = inPipe.fileHandleForWriting;
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            @try { [w writeData:[stdinText dataUsingEncoding:NSUTF8StringEncoding]]; } @catch (__unused NSException *e) {}
            @try { [w closeFile]; } @catch (__unused NSException *e) {}
        });
    }
    long timedOut = dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(timeoutSec * NSEC_PER_SEC)));
    if (timedOut) {
        [task terminate];
        dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC));
    }
    outPipe.fileHandleForReading.readabilityHandler = nil;
    errPipe.fileHandleForReading.readabilityHandler = nil;
    NSData *restOut = [outPipe.fileHandleForReading readDataToEndOfFile];
    NSData *restErr = [errPipe.fileHandleForReading readDataToEndOfFile];
    @synchronized (outData) { [outData appendData:restOut]; }
    @synchronized (errData) { [errData appendData:restErr]; }
    if (outText) *outText = [[NSString alloc] initWithData:outData encoding:NSUTF8StringEncoding] ?: @"";
    if (errText) *errText = timedOut ? @"timed out" : ([[NSString alloc] initWithData:errData encoding:NSUTF8StringEncoding] ?: @"");
    return timedOut ? -2 : task.terminationStatus;
}

// The words Whisper is hinted with for this transcription: short, and picked for what's on screen.
NSArray<NSString *> *BoloPromptWords(BoloConfig *cfg) {
    return BoloBiasList(cfg.dictionary ?: @[], cfg.contextOnlyWords ?: @[], cfg.screenContext ? cfg.contextText : nil, 500);
}

static NSMutableArray<NSString *> *WhisperArgs(BoloConfig *cfg, NSString *wav, NSString *language) {
    NSMutableArray *a = [@[@"-m", [cfg expand:cfg.model], @"-f", wav,
                           @"-l", BoloWhisperLanguage(language),
                           @"-t", [NSString stringWithFormat:@"%d", cfg.threads], @"-np"] mutableCopy];
    NSString *prompt = BoloWhisperPrompt(language, BoloPromptWords(cfg));
    if (prompt.length) [a addObjectsFromArray:@[@"--prompt", prompt]];
    return a;
}

// Over the breath and key click after your last word, Whisper tacks on stock endings ("I'm sorry", "kar do").
// Only a tail that stands on its own after the last sentence goes; "Sorry, cancel this." stays.
NSString *BoloTrimDictationTail(NSString *text) {
    NSString *junk = @"(?:(?:i'?m|i am)\\s+(?:so\\s+)?sorry|kar\\s*do|karo|कर दो|you)";
    NSString *s = RegexReplace(text ?: @"", [NSString stringWithFormat:@"(?<=[.!?।])(?:\\s*-)?\\s*(?:%@[,.!?।]*\\s*)+$", junk], @"");
    return [s stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

// A letter that is neither Latin nor Devanagari: in English, Hindi or Hinglish it can only be Whisper guessing.
static BOOL IsForeignLetter(unichar c) {
    if (c < 0x0250 || (c >= 0x1E00 && c <= 0x1EFF) || (c >= 0x0900 && c <= 0x097F) || (c >= 0xA8E0 && c <= 0xA8FF)) return NO;
    return [[NSCharacterSet letterCharacterSet] characterIsMember:c];
}

static BOOL HasForeignScript(NSString *text) {
    for (NSUInteger i = 0; i < text.length; i++) if (IsForeignLetter([text characterAtIndex:i])) return YES;
    return NO;
}

// Drops words in another script ("хотелось" in a Hinglish dictation). Auto-detect keeps everything.
NSString *BoloDropForeignScript(NSString *text, NSString *language) {
    if (!text.length || ![@[@"en", @"hi", @"hinglish"] containsObject:language ?: @""] || !HasForeignScript(text)) return text;
    NSMutableArray *kept = [NSMutableArray array];
    for (NSString *w in [text componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]])
        if (w.length && !HasForeignScript(w)) [kept addObject:w];
    return [kept componentsJoinedByString:@" "];
}

NSString *BoloPostProcess(NSString *raw, NSString *language, BoloConfig *cfg) {
    NSString *s = raw;
    if ([language isEqualToString:@"hinglish"]) s = BoloRomanize(s);
    s = BoloDropForeignScript(s, language);
    return BoloCleanTranscript(s, cfg.replacements);
}

static NSString *CheckWhisperSetup(BoloConfig *cfg) {
    NSFileManager *fm = [NSFileManager defaultManager];
    if (![fm isExecutableFileAtPath:[cfg expand:cfg.whisperCli]])
        return [NSString stringWithFormat:@"whisper-cli not found at %@", cfg.whisperCli];
    if (![fm fileExistsAtPath:[cfg expand:cfg.model]])
        return [NSString stringWithFormat:@"Whisper model not found at %@", cfg.model];
    return nil;
}

static NSString *RunWhisperText(BoloConfig *cfg, NSArray *args, NSString **errorOut) {
    NSString *out = nil, *err = nil;
    int code = BoloRun([cfg expand:cfg.whisperCli], args, nil, nil, 180, &out, &err);
    if (code != 0) { if (errorOut) *errorOut = [NSString stringWithFormat:@"whisper-cli failed (%d): %@", code, err]; return nil; }
    NSMutableArray *kept = [NSMutableArray array];
    for (NSString *l in [out componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]]) {
        NSString *t = [l stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        if (t.length) [kept addObject:t];
    }
    return [kept componentsJoinedByString:@" "];
}

// Letters from another script (Urdu, Cyrillic...) are a sign the small window confused the language: redo with the full one.
static BOOL LooksOff(NSString *raw, NSString *language) {
    return HasBackToBackRepeat(raw) || ([@[@"en", @"hi", @"hinglish"] containsObject:language ?: @""] && HasForeignScript(raw));
}

BOOL HasBackToBackRepeat(NSString *text) {
    NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:@"[^.!?।]+[.!?।]*" options:0 error:nil];
    NSString *prev = nil;
    for (NSTextCheckingResult *m in [re matchesInString:text options:0 range:NSMakeRange(0, text.length)]) {
        NSString *s = [[[text substringWithRange:m.range] lowercaseString]
                       stringByTrimmingCharactersInSet:[[NSCharacterSet alphanumericCharacterSet] invertedSet]];
        if (s.length < 4) continue;
        if (prev && [s isEqualToString:prev]) return YES;
        prev = s;
    }
    return NO;
}

NSRange BoloSpeechRange(const float *samples, NSUInteger count, int sampleRate) {
    NSUInteger frame = (NSUInteger)sampleRate / 50;   // 20 ms
    if (!samples || count < frame * 3) return NSMakeRange(0, count);
    const float threshold = 0.0056f;                 // about -45 dB, the level that worked in testing
    NSInteger first = -1, last = -1;
    for (NSUInteger i = 0; i + frame <= count; i += frame) {
        if (BoloRMS(samples + i, frame) >= threshold) {
            if (first < 0) first = (NSInteger)i;
            last = (NSInteger)(i + frame);
        }
    }
    if (first < 0) return NSMakeRange(0, count);
    // Keep 150 ms before and 300 ms after, so soft first sounds and trailing words survive.
    NSUInteger start = (NSUInteger)MAX(0, first - (NSInteger)(sampleRate * 0.15));
    NSUInteger end = MIN(count, (NSUInteger)last + (NSUInteger)(sampleRate * 0.30));
    return NSMakeRange(start, end - start);
}

// How much of a recording is someone actually talking: 20 ms frames clearly louder than the room.
// The bar adapts to the room (about 10 dB over its quietest fifth), so a fan or hum doesn't count as speech.
double BoloVoicedSeconds(const float *samples, NSUInteger count, int sampleRate) {
    NSUInteger frame = (NSUInteger)sampleRate / 50, n = frame ? count / frame : 0;
    if (!samples || n < 3) return 0;
    float *rms = malloc(n * sizeof(float));
    for (NSUInteger f = 0; f < n; f++) rms[f] = BoloRMS(samples + f * frame, frame);
    float *sorted = malloc(n * sizeof(float));
    memcpy(sorted, rms, n * sizeof(float));
    qsort_b(sorted, n, sizeof(float), ^int(const void *a, const void *b) { float x = *(const float *)a, y = *(const float *)b; return x < y ? -1 : x > y; });
    float floorLevel = sorted[n / 5];
    float bar = MAX(0.0056f, floorLevel * 3.2f);
    NSUInteger voiced = 0;
    for (NSUInteger f = 0; f < n; f++) if (rms[f] >= bar) voiced++;
    free(rms); free(sorted);
    return voiced * 0.02;
}

// Whisper's stock phrases when it hears nothing: it was trained on subtitles, which end with these.
BOOL BoloIsSilencePhrase(NSString *text) {
    NSString *t = [[text lowercaseString] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    t = RegexReplace(t, @"[^\\p{L}\\p{M}\\p{N} ]+", @"");
    t = [RegexReplace(t, @"\\s+", @" ") stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    if (!t.length) return YES;
    static NSSet *phrases;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        phrases = [NSSet setWithArray:@[@"thank you", @"thank you very much", @"thank you so much", @"thanks", @"thanks for watching",
                                        @"thank you for watching", @"thanks for watching bye", @"thank you for watching bye",
                                        @"please subscribe", @"like and subscribe", @"bye", @"bye bye", @"you", @"the end",
                                        @"subtitles by the amaraorg community", @"dhanyavad", @"dhanyavaad", @"shukriya",
                                        @"धन्यवाद", @"शुक्रिया"]];
    });
    return [phrases containsObject:t];
}

int BoloAudioWindow(double seconds) {
    int w = (int)(ceil((seconds + 1.5) / 30.0 * 1500 / 64.0) * 64);
    return MIN(1500, MAX(768, w));
}

NSString *BoloTranscribeFile(BoloConfig *cfg, NSString *wavPath, NSString *language, NSString **errorOut) {
    NSString *setup = CheckWhisperSetup(cfg);
    if (setup) { if (errorOut) *errorOut = setup; return nil; }
    NSMutableArray *args = WhisperArgs(cfg, wavPath, language);
    [args addObject:@"-nt"];
    // Size Whisper's listening window to the clip (16 kHz, 16-bit mono after a 44-byte header).
    unsigned long long bytes = [[[NSFileManager defaultManager] attributesOfItemAtPath:wavPath error:nil] fileSize];
    double seconds = bytes > 44 ? (bytes - 44) / 32000.0 : 0;
    int window = BoloAudioWindow(seconds);
    // Auto-detect has to guess the language first, and a small window made it slower and drop words.
    BOOL small = window < 1500 && ![language isEqualToString:@"auto"];
    NSMutableArray *fast = [args mutableCopy];
    if (small) [fast addObjectsFromArray:@[@"-ac", [NSString stringWithFormat:@"%d", window]]];
    NSString *err = nil;
    NSString *raw = RunWhisperText(cfg, fast, &err);
    // Safety net: a small window occasionally makes Whisper repeat itself. If that happens,
    // redo this one clip with the full window rather than risk worse text.
    if (raw && small && LooksOff(raw, language)) raw = RunWhisperText(cfg, args, &err);
    if (!raw) { if (errorOut) *errorOut = err; return nil; }
    return BoloTrimDictationTail(BoloPostProcess(raw, language, cfg));
}

NSArray<NSDictionary *> *BoloTranscribeSegments(BoloConfig *cfg, NSString *wavPath, NSString *language, NSString **errorOut) {
    NSString *setup = CheckWhisperSetup(cfg);
    if (setup) { if (errorOut) *errorOut = setup; return nil; }
    NSString *base = [wavPath stringByDeletingPathExtension];
    NSMutableArray *args = WhisperArgs(cfg, wavPath, language);
    // -mc 0: each stretch is heard fresh, so one misheard line can't loop through the rest of a long meeting.
    [args addObjectsFromArray:@[@"-mc", @"0", @"-oj", @"-of", base]];
    NSString *err = nil;
    int code = BoloRun([cfg expand:cfg.whisperCli], args, nil, nil, 3 * 3600, nil, &err);
    if (code != 0) { if (errorOut) *errorOut = [NSString stringWithFormat:@"whisper-cli failed (%d): %@", code, err]; return nil; }
    NSString *jsonPath = [base stringByAppendingPathExtension:@"json"];
    NSData *data = [NSData dataWithContentsOfFile:jsonPath];
    NSDictionary *json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    [[NSFileManager defaultManager] removeItemAtPath:jsonPath error:nil];
    if (![json isKindOfClass:[NSDictionary class]]) { if (errorOut) *errorOut = @"whisper JSON missing"; return nil; }
    NSMutableArray *segs = [NSMutableArray array];
    for (NSDictionary *seg in json[@"transcription"]) {
        NSString *text = BoloPostProcess(seg[@"text"] ?: @"", language, cfg);
        if (!text.length) continue;
        [segs addObject:@{@"start": seg[@"offsets"][@"from"] ?: @0, @"end": seg[@"offsets"][@"to"] ?: @0, @"text": text}];
    }
    return segs;
}

// One entry per word with its time, for checking where the pauses fell. Words stay as Whisper wrote them.
NSArray<NSDictionary *> *BoloTranscribeWords(BoloConfig *cfg, NSString *wavPath, NSString *language, NSString **errorOut) {
    NSString *setup = CheckWhisperSetup(cfg);
    if (setup) { if (errorOut) *errorOut = setup; return nil; }
    NSString *base = [[wavPath stringByDeletingPathExtension] stringByAppendingString:@"-words"];
    NSMutableArray *args = WhisperArgs(cfg, wavPath, language);
    [args addObjectsFromArray:@[@"-ml", @"1", @"-sow", @"-oj", @"-of", base]];
    NSString *err = nil;
    int code = BoloRun([cfg expand:cfg.whisperCli], args, nil, nil, 600, nil, &err);
    if (code != 0) { if (errorOut) *errorOut = [NSString stringWithFormat:@"whisper-cli failed (%d): %@", code, err]; return nil; }
    NSString *jsonPath = [base stringByAppendingPathExtension:@"json"];
    NSData *data = [NSData dataWithContentsOfFile:jsonPath];
    NSDictionary *json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    [[NSFileManager defaultManager] removeItemAtPath:jsonPath error:nil];
    if (![json isKindOfClass:[NSDictionary class]]) { if (errorOut) *errorOut = @"whisper JSON missing"; return nil; }
    NSMutableArray *words = [NSMutableArray array];
    for (NSDictionary *seg in json[@"transcription"]) {
        NSString *t = [seg[@"text"] isKindOfClass:[NSString class]] ? [seg[@"text"] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] : @"";
        if (!t.length || [t hasPrefix:@"["]) continue;
        [words addObject:@{@"start": seg[@"offsets"][@"from"] ?: @0, @"end": seg[@"offsets"][@"to"] ?: @0, @"text": t}];
    }
    return words;
}

#pragma mark - Meeting transcript

static NSSet<NSString *> *WordSet(NSString *s) {
    NSMutableSet *set = [NSMutableSet set];
    for (NSString *w in [[s lowercaseString] componentsSeparatedByCharactersInSet:[[NSCharacterSet alphanumericCharacterSet] invertedSet]])
        if (w.length > 1) [set addObject:w];
    return set;
}

NSArray<NSDictionary *> *BoloMergeSegments(NSArray<NSDictionary *> *me, NSArray<NSDictionary *> *others, double othersOffsetMs) {
    NSMutableArray *shifted = [NSMutableArray array];
    for (NSDictionary *s in others) {
        [shifted addObject:@{@"start": @([s[@"start"] doubleValue] + othersOffsetMs),
                             @"end": @([s[@"end"] doubleValue] + othersOffsetMs),
                             @"text": s[@"text"], @"speaker": @"Others", @"voice": s[@"voice"] ?: @0}];
    }
    NSMutableArray *all = [shifted mutableCopy];
    for (NSDictionary *m in me) {
        double ms = [m[@"start"] doubleValue], me_ = [m[@"end"] doubleValue];
        NSSet *mw = WordSet(m[@"text"]);
        BOOL echo = NO;
        for (NSDictionary *o in shifted) {
            double os = [o[@"start"] doubleValue] - 1500, oe = [o[@"end"] doubleValue] + 1500;
            if (oe < ms || os > me_) continue;
            NSSet *ow = WordSet(o[@"text"]);
            NSMutableSet *inter = [mw mutableCopy]; [inter intersectSet:ow];
            NSUInteger smaller = MIN(mw.count, ow.count);
            if (smaller && (double)inter.count / smaller >= 0.6) { echo = YES; break; }
        }
        if (!echo) [all addObject:@{@"start": m[@"start"], @"end": m[@"end"], @"text": m[@"text"], @"speaker": @"Me"}];
    }
    [all sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        return [a[@"start"] compare:b[@"start"]];
    }];
    return all;
}

NSString *BoloTranscriptMarkdown(NSString *title, NSDate *start, NSDate *end, NSArray<NSDictionary *> *merged) {
    NSDateFormatter *day = [NSDateFormatter new]; day.dateFormat = @"d MMM yyyy";
    NSDateFormatter *hm = [NSDateFormatter new]; hm.dateFormat = @"HH:mm";
    NSMutableString *md = [NSMutableString stringWithFormat:@"# %@\n\n%@, %@ to %@\n\n## Transcript\n\n",
                           title, [day stringFromDate:start], [hm stringFromDate:start], [hm stringFromDate:end]];
    if (!merged.count) { [md appendString:@"No speech was picked up.\n"]; return md; }
    __block NSString *speaker = nil;
    __block NSMutableString *para = nil;
    __block double paraStart = 0;
    double lastEnd = -1e9;
    void (^flush)(void) = ^{
        if (!para) return;
        int sec = (int)(paraStart / 1000);
        [md appendFormat:@"**[%02d:%02d:%02d] %@:** %@\n\n", sec / 3600, (sec / 60) % 60, sec % 60, speaker, para];
    };
    for (NSDictionary *s in merged) {
        double st = [s[@"start"] doubleValue];
        NSInteger voice = [s[@"voice"] integerValue];
        NSString *label = voice > 0 ? [NSString stringWithFormat:@"%@ %ld", s[@"speaker"], (long)voice] : s[@"speaker"];
        if (para && [label isEqualToString:speaker] && st - lastEnd < 2500) {
            [para appendFormat:@" %@", s[@"text"]];
        } else {
            flush();
            speaker = label; para = [s[@"text"] mutableCopy]; paraStart = st;
        }
        lastEnd = [s[@"end"] doubleValue];
    }
    flush();
    return md;
}

static NSString *AskClaude(BoloConfig *cfg, NSString *model, NSString *prompt, NSString *input, double timeout, NSString **errorOut);

NSString *BoloSummarizeWithClaude(BoloConfig *cfg, NSString *transcriptMarkdown, NSString **errorOut) {
    NSString *prompt =
        @"Below is a meeting transcript (it arrives on standard input). 'Me' is the person who recorded it; "
        @"'Others' is everyone else on the call ('Others 1', 'Others 2' and so on when Bolo told their voices apart). Parts may be in Hindi, English or Hinglish. "
        @"Write meeting notes in English as Markdown with these sections: Summary (3 to 6 sentences), "
        @"Key points by topic, Decisions, Action items (owner if stated, otherwise 'unassigned'), Open questions. "
        @"Use only what the transcript says. Do not invent names, numbers or dates. If a section has nothing, write 'None'. "
        @"Reply with the notes only.";
    prompt = [prompt stringByAppendingString:BoloHumanStyle()];
    NSString *result = AskClaude(cfg, cfg.claudeModel, prompt, transcriptMarkdown, 600, errorOut);
    return result ? BoloHumanizeText(result) : nil;
}

#pragma mark - House style for Claude's replies

// Gourav's humanizer rules, condensed. Claude Code can't load a skill from a one-shot
// `claude -p` call, so every prompt that writes text he reads carries this block.
NSString *BoloHumanStyle(void) {
    return @"\n\nHow to write every piece of text in your reply (house style; the JSON shape above still applies):\n"
           @"- Plain, direct, concrete English. Point at the specific turn, phrase or number. Mix short and longer sentences.\n"
           @"- Never use em dashes or en dashes. Use a comma, a full stop or brackets instead.\n"
           @"- No contrast framing that knocks down something nobody said: no \"it's not X, it's Y\", \"not just X but Y\" or \"X rather than Y\" for effect.\n"
           @"- No staged questions answered straight away (\"The fix? ...\"), no \"No X. No Y. Just Z.\" fragments, no one-line closers that repeat the point.\n"
           @"- Don't group things in threes for rhythm. Two items is fine, so is four.\n"
           @"- No flattery or cheerleading (\"Great job!\", \"Amazing\", \"You nailed it\"). Praise only something specific and say what it was.\n"
           @"- Avoid these words: crucial, pivotal, key (as an adjective), leverage, robust, seamless, delve, showcase, highlight (verb), underscore, foster, "
           @"enhance, landscape, testament, vibrant, truly, genuinely, profoundly, additionally, moreover, furthermore, notably, nuanced, multifaceted, powerful.\n"
           @"- No filler openers such as \"It's worth noting\", \"Here's the thing\", \"When it comes to\", \"At the end of the day\", \"Overall\", \"In summary\".\n"
           @"- Say \"is\" or \"has\", not \"serves as\", \"stands as\" or \"boasts\". Don't tack on -ing clauses that add fake meaning (\", showing real confidence\").\n"
           @"- Titles and headings in sentence case: capitalise only the first word and names.\n"
           @"- Never claim what \"most people\" do or what \"research shows\". Never invent names, numbers, dates or quotes.\n"
           @"- Straight quotes only. No emoji.";
}

// Safety net for the two tells models still slip in despite the rules: dashes and curly quotes.
NSString *BoloHumanizeText(NSString *t) {
    if (![t isKindOfClass:[NSString class]] || !t.length) return t;
    NSMutableString *m = [t mutableCopy];
    NSRegularExpression *(^rx)(NSString *) = ^(NSString *p) { return [NSRegularExpression regularExpressionWithPattern:p options:0 error:nil]; };
    void (^sub)(NSString *, NSString *) = ^(NSString *p, NSString *r) {
        [rx(p) replaceMatchesInString:m options:0 range:NSMakeRange(0, m.length) withTemplate:r];
    };
    sub(@"(\\d)\\s*\u2013\\s*(\\d)", @"$1 to $2");          // 21–25 reads as "21 to 25"
    sub(@"(\\w)\u2013(\\w)", @"$1-$2");                     // joined words keep a hyphen
    sub(@"\\s*[\u2014\u2013]\\s*", @", ");                   // any other dash becomes a comma
    sub(@",\\s*([,.;:!?)])", @"$1");                       // tidy ", ." left by a dash at a clause end
    sub(@"^,\\s*", @"");
    sub(@"[\u201C\u201D\u201E]", @"\"");
    sub(@"[\u2018\u2019]", @"'");
    return m;
}

id BoloHumanize(id obj) {
    if ([obj isKindOfClass:[NSString class]]) return BoloHumanizeText(obj);
    if ([obj isKindOfClass:[NSArray class]]) {
        NSMutableArray *a = [NSMutableArray arrayWithCapacity:[obj count]];
        for (id x in obj) [a addObject:BoloHumanize(x)];
        return a;
    }
    if ([obj isKindOfClass:[NSDictionary class]]) {
        NSMutableDictionary *d = [NSMutableDictionary dictionaryWithCapacity:[obj count]];
        [obj enumerateKeysAndObjectsUsingBlock:^(id k, id v, BOOL *stop) { d[k] = BoloHumanize(v); }];
        return d;
    }
    return obj;
}

#pragma mark - Context hints and the wrong-swap guard

// Ideas borrowed from Wispr's Canto-2 write-up: hint the recogniser with a short list chosen
// for this moment (their recall fell as the list grew), use what's on screen, and never let
// a hint turn an ordinary word into a name ("a new page" must not become "a new Paige").

// Lower-case entries of the Mac's built-in word list. Names there are capitalised, so this
// tells real English words ("page") apart from names and terms ("Paige", "Priya").
static NSSet<NSString *> *EnglishWords(void) {
    static NSSet *set;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *all = [NSString stringWithContentsOfFile:@"/usr/share/dict/words" encoding:NSUTF8StringEncoding error:nil] ?: @"";
        NSMutableSet *m = [NSMutableSet setWithCapacity:240000];
        [all enumerateLinesUsingBlock:^(NSString *line, BOOL *stop) {
            if (line.length && [[NSCharacterSet lowercaseLetterCharacterSet] characterIsMember:[line characterAtIndex:0]]) [m addObject:line];
        }];
        // Common words the list leaves out (contractions and modern words).
        [m addObjectsFromArray:@[@"i", @"i'm", @"it's", @"don't", @"can't", @"won't", @"i've", @"i'll", @"we're", @"you're", @"that's",
                                 @"ok", @"okay", @"email", @"online", @"app", @"apps", @"website", @"internet",
                                 @"monday", @"tuesday", @"wednesday", @"thursday", @"friday", @"saturday", @"sunday",
                                 @"january", @"february", @"march", @"april", @"may", @"june", @"july", @"august",
                                 @"september", @"october", @"november", @"december", @"english"]];
        set = m;
    });
    return set;
}

// The list has no word endings, so try the plain form too: pricing -> price, meetings -> meeting.
static BOOL KnownWord(NSString *w) {
    NSSet *E = EnglishWords();
    if ([E containsObject:w]) return YES;
    NSUInteger n = w.length;
    for (NSArray *rule in @[@[@"s", @""], @[@"es", @""], @[@"ies", @"y"], @[@"ing", @""], @[@"ing", @"e"], @[@"ed", @""], @[@"ed", @"e"],
                            @[@"ied", @"y"], @[@"ly", @""], @[@"er", @""], @[@"ers", @""], @[@"'s", @""]]) {
        NSString *suf = rule[0];
        if (n <= [suf length] + 2 || ![w hasSuffix:suf]) continue;
        NSString *stem = [[w substringToIndex:n - [suf length]] stringByAppendingString:rule[1]];
        if ([E containsObject:stem]) return YES;
        // running -> run, stopped -> stop
        if (stem.length > 3 && [stem characterAtIndex:stem.length - 1] == [stem characterAtIndex:stem.length - 2] &&
            [E containsObject:[stem substringToIndex:stem.length - 1]]) return YES;
    }
    return NO;
}

BOOL BoloIsEnglishWord(NSString *word) {
    NSArray *parts = [word.lowercaseString componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    NSUInteger n = 0;
    for (NSString *p in parts) {
        if (!p.length) continue;
        n++;
        NSString *w = [p stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@".,!?;:\"()"]];
        if (!KnownWord(w)) return NO;
    }
    return n > 0;
}

NSArray<NSString *> *BoloContextTerms(NSString *text, NSUInteger max) {
    if (!text.length) return @[];
    if (text.length > 6000) text = [text substringToIndex:6000];
    NSCharacterSet *edge = [NSCharacterSet characterSetWithCharactersInString:@".,;:!?()[]{}<>\"'`*#|=+~"];
    NSMutableDictionary<NSString *, NSNumber *> *count = [NSMutableDictionary dictionary];
    NSMutableArray *firstSeen = [NSMutableArray array];
    for (NSString *raw in [text componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]) {
        NSString *t = [raw stringByTrimmingCharactersInSet:edge];
        if ([t containsString:@"@"] || [t containsString:@"://"]) continue;
        if ([t containsString:@"/"]) t = [[t lastPathComponent] stringByTrimmingCharactersInSet:edge];
        if (t.length < 3 || t.length > 40) continue;
        unichar c0 = [t characterAtIndex:0];
        if (![NSCharacterSet.letterCharacterSet characterIsMember:c0]) continue;
        BOOL inner = NO;   // camelCase, digits, file names and snake_case are terms whatever their case
        for (NSUInteger i = 1; i < t.length; i++) {
            unichar c = [t characterAtIndex:i];
            if ([NSCharacterSet.uppercaseLetterCharacterSet characterIsMember:c] || [NSCharacterSet.decimalDigitCharacterSet characterIsMember:c] || c == '_' || c == '.') { inner = YES; break; }
        }
        BOOL capital = [NSCharacterSet.uppercaseLetterCharacterSet characterIsMember:c0];
        if (!inner && !(capital && !BoloIsEnglishWord(t))) continue;
        if (!count[t]) [firstSeen addObject:t];
        count[t] = @([count[t] integerValue] + 1);
    }
    // Apple's on-device name finder catches names that happen to be words too ("Arjun" is a tree).
    NLTagger *tagger = [[NLTagger alloc] initWithTagSchemes:@[NLTagSchemeNameType]];
    tagger.string = text;
    [tagger enumerateTagsInRange:NSMakeRange(0, text.length) unit:NLTokenUnitWord scheme:NLTagSchemeNameType
                         options:NLTaggerOmitPunctuation | NLTaggerOmitWhitespace | NLTaggerJoinNames
                      usingBlock:^(NLTag tag, NSRange r, BOOL *stop) {
        if (![tag isEqualToString:NLTagPersonalName] && ![tag isEqualToString:NLTagOrganizationName] && ![tag isEqualToString:NLTagPlaceName]) return;
        NSString *t = [text substringWithRange:r];
        if (t.length < 3 || t.length > 40 || BoloIsEnglishWord(t)) {
            // A real word the tagger calls a name is kept only as a person's name, capitalised mid-sentence.
            if (t.length < 3 || [t containsString:@" "] || r.location == 0 || ![tag isEqualToString:NLTagPersonalName]) return;
            unichar before = [text characterAtIndex:r.location - 1];
            if (before == '\n' || r.location < 2 || [@".!?:" containsString:[text substringWithRange:NSMakeRange(r.location - 2, 1)]]) return;
            if (![NSCharacterSet.uppercaseLetterCharacterSet characterIsMember:[t characterAtIndex:0]]) return;
        }
        if (!count[t]) [firstSeen addObject:t];
        count[t] = @([count[t] integerValue] + 1);
    }];
    NSArray *ranked = [firstSeen sortedArrayWithOptions:NSSortStable usingComparator:^NSComparisonResult(NSString *a, NSString *b) {
        return [count[b] compare:count[a]];
    }];
    return ranked.count > max ? [ranked subarrayWithRange:NSMakeRange(0, max)] : ranked;
}

NSArray<NSString *> *BoloBiasList(NSArray<NSString *> *dictionary, NSArray<NSString *> *contextOnly, NSString *contextText, NSUInteger maxChars) {
    NSMutableArray *out = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    __block NSUInteger chars = 0;
    BOOL (^add)(NSString *) = ^BOOL(NSString *w) {
        if (![w isKindOfClass:[NSString class]] || !w.length || [seen containsObject:w.lowercaseString]) return YES;
        if (out.count >= 30 || chars + w.length + 2 > maxChars) return NO;
        [seen addObject:w.lowercaseString]; [out addObject:w]; chars += w.length + 2;
        return YES;
    };
    BOOL (^onScreen)(NSString *) = ^BOOL(NSString *w) {
        if (!contextText.length || !w.length) return NO;
        NSString *p = [NSString stringWithFormat:@"(?<![A-Za-z0-9])%@(?![A-Za-z0-9])", [NSRegularExpression escapedPatternForString:w]];
        return [contextText rangeOfString:p options:NSRegularExpressionSearch | NSCaseInsensitiveSearch].location != NSNotFound;
    };
    for (NSString *w in dictionary) if (onScreen(w)) add(w);
    for (NSString *w in contextOnly) if (onScreen(w)) add(w);
    for (NSString *w in BoloContextTerms(contextText, 20)) if (!add(w)) break;
    for (NSString *w in dictionary.reverseObjectEnumerator) if (!add(w)) break;   // newest first
    return out;
}

NSString *BoloCorrectionVerdict(NSString *from, NSString *to) {
    if (!from.length || !to.length || [from caseInsensitiveCompare:to] == NSOrderedSame) return @"skip";   // only the capitals changed
    BOOL fromReal = BoloIsEnglishWord(from), toReal = BoloIsEnglishWord(to);
    if (fromReal && toReal) return @"skip";   // "these" to "this" is an edit, not a mishearing
    if (fromReal) return @"hint";             // "page" to "Paige": hint the name only when it's on screen, never swap
    return @"learn";                          // "baada" to "bata": a real mishearing, safe to fix every time
}

#pragma mark - Transforms

// Shared by summaries and transforms: run claude -p with no tools and read its JSON reply.
static NSString *AskClaudeCode(BoloConfig *cfg, NSString *model, NSString *prompt, NSString *input, double timeout, NSString **errorOut) {
    NSString *claude = [cfg expand:cfg.claudePath];
    if (![[NSFileManager defaultManager] isExecutableFileAtPath:claude]) {
        if (errorOut) *errorOut = [NSString stringWithFormat:@"Claude Code not found at %@", cfg.claudePath];
        return nil;
    }
    NSArray *args = @[@"-p", prompt, @"--model", model, @"--tools", @"", @"--no-session-persistence", @"--output-format", @"json"];
    NSString *out = nil, *err = nil;
    int code = BoloRun(claude, args, input, NSTemporaryDirectory(), timeout, &out, &err);
    NSString *trimmed = [out stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSDictionary *json = nil;
    NSRange brace = [trimmed rangeOfString:@"{"];
    if (brace.location != NSNotFound) {
        json = [NSJSONSerialization JSONObjectWithData:[[trimmed substringFromIndex:brace.location] dataUsingEncoding:NSUTF8StringEncoding]
                                               options:0 error:nil];
    }
    NSString *result = [json isKindOfClass:[NSDictionary class]] ? json[@"result"] : nil;
    BOOL bad = ![json isKindOfClass:[NSDictionary class]] || [json[@"is_error"] boolValue] || ![result isKindOfClass:[NSString class]] || !result.length;
    if (code != 0 || bad) {
        NSString *why = [result isKindOfClass:[NSString class]] && result.length ? result : (trimmed.length ? trimmed : err);
        if ([why rangeOfString:@"authenticate" options:NSCaseInsensitiveSearch].location != NSNotFound ||
            [why rangeOfString:@"login" options:NSCaseInsensitiveSearch].location != NSNotFound)
            why = [NSString stringWithFormat:@"Claude Code needs you to sign in again (run claude in Terminal, then /login). Details: %@", why];
        if (errorOut) *errorOut = why.length ? why : [NSString stringWithFormat:@"claude exited %d", code];
        return nil;
    }
    return [result stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

#pragma mark - AI engines

NSArray<NSArray<NSString *> *> *BoloAIEngines(void) {
    return @[@[@"claude", @"Claude Code"], @[@"codex", @"Codex"], @[@"ollama", @"Ollama, on this Mac"]];
}

static NSString *FindCodex(BoloConfig *cfg) {
    NSFileManager *fm = [NSFileManager defaultManager];
    if (cfg.codexPath.length && [fm isExecutableFileAtPath:[cfg expand:cfg.codexPath]]) return [cfg expand:cfg.codexPath];
    for (NSString *p in @[@"~/.local/bin/codex", @"/opt/homebrew/bin/codex", @"/usr/local/bin/codex", @"~/.npm-global/bin/codex", @"~/.bun/bin/codex"])
        if ([fm isExecutableFileAtPath:[p stringByExpandingTildeInPath]]) return [p stringByExpandingTildeInPath];
    return nil;
}

// A blocking request to Ollama's local server. Only ever called off the main thread, like the CLI engines.
static NSDictionary *OllamaRequest(BoloConfig *cfg, NSString *path, NSDictionary *body, double timeout, NSString **errorOut) {
    NSString *base = cfg.ollamaURL.length ? cfg.ollamaURL : @"http://localhost:11434";
    NSURL *url = [NSURL URLWithString:[base stringByAppendingString:path]];
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:timeout];
    if (body) {
        req.HTTPMethod = @"POST";
        [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
        req.HTTPBody = [NSJSONSerialization dataWithJSONObject:body options:0 error:nil];
    }
    __block NSData *data = nil; __block NSError *err = nil; __block NSInteger status = 0;
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    [[[NSURLSession sharedSession] dataTaskWithRequest:req completionHandler:^(NSData *d, NSURLResponse *r, NSError *e) {
        data = d; err = e; status = [(NSHTTPURLResponse *)r statusCode]; dispatch_semaphore_signal(done);
    }] resume];
    dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, (int64_t)((timeout + 2) * NSEC_PER_SEC)));
    if (err || !data) {
        if (errorOut) *errorOut = @"Ollama isn't running. Open the Ollama app, then try again.";
        return nil;
    }
    id json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if (status >= 400 || ![json isKindOfClass:[NSDictionary class]]) {
        NSString *why = [json isKindOfClass:[NSDictionary class]] ? json[@"error"] : nil;
        if (errorOut) *errorOut = [NSString stringWithFormat:@"Ollama returned an error%@", why.length ? [@": " stringByAppendingString:why] : @"."];
        return nil;
    }
    return json;
}

NSArray<NSString *> *BoloOllamaModels(BoloConfig *cfg) {
    NSDictionary *tags = OllamaRequest(cfg, @"/api/tags", nil, 2, nil);
    NSMutableArray *names = [NSMutableArray array];
    for (id m in ([tags[@"models"] isKindOfClass:[NSArray class]] ? tags[@"models"] : @[]))
        if ([m isKindOfClass:[NSDictionary class]] && [m[@"name"] length]) [names addObject:m[@"name"]];
    return names;
}

NSArray<NSString *> *BoloCodexModels(void) {
    NSString *toml = [NSString stringWithContentsOfFile:[NSHomeDirectory() stringByAppendingPathComponent:@".codex/config.toml"] encoding:NSUTF8StringEncoding error:nil];
    NSMutableOrderedSet *names = [NSMutableOrderedSet orderedSet];
    NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:@"(?m)^\\s*model\\s*=\\s*\"([^\"]+)\"" options:0 error:nil];
    for (NSTextCheckingResult *r in [re matchesInString:toml ?: @"" options:0 range:NSMakeRange(0, toml.length)])
        [names addObject:[toml substringWithRange:[r rangeAtIndex:1]]];
    return names.array;
}

static NSString *OllamaModel(BoloConfig *cfg) {
    if (cfg.ollamaModel.length) return cfg.ollamaModel;
    return BoloOllamaModels(cfg).firstObject;
}

NSString *BoloAIEngineProblem(BoloConfig *cfg) {
    if ([cfg.aiEngine isEqualToString:@"codex"])
        return FindCodex(cfg) ? nil : @"Codex isn't installed. Install the Codex CLI, sign in with codex login, then come back.";
    if ([cfg.aiEngine isEqualToString:@"ollama"]) {
        NSString *err = nil;
        NSDictionary *tags = OllamaRequest(cfg, @"/api/tags", nil, 2, &err);
        if (!tags) return err;
        if (![tags[@"models"] isKindOfClass:[NSArray class]] || ![tags[@"models"] count])
            return [NSString stringWithFormat:@"Ollama has no models yet. In Terminal, run: ollama pull %@",
                    BoloOllamaSuggestedModel((double)NSProcessInfo.processInfo.physicalMemory / 1073741824.0)];
        return nil;
    }
    return [[NSFileManager defaultManager] isExecutableFileAtPath:[cfg expand:cfg.claudePath]] ? nil
         : [NSString stringWithFormat:@"Claude Code not found at %@", cfg.claudePath];
}

static NSString *AskCodex(BoloConfig *cfg, NSString *prompt, NSString *input, double timeout, NSString **errorOut) {
    NSString *codex = FindCodex(cfg);
    if (!codex) { if (errorOut) *errorOut = BoloAIEngineProblem(cfg); return nil; }
    // Read-only sandbox, no git repo needed; the transcript is piped in as context and only the
    // final answer is written to a file, so tool chatter on stdout never leaks into notes.
    NSString *outFile = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"bolo-codex-%@.txt", [NSUUID UUID].UUIDString]];
    NSMutableArray *args = [@[@"exec", @"--skip-git-repo-check", @"--sandbox", @"read-only", @"-o", outFile] mutableCopy];
    if (cfg.codexModel.length) [args addObjectsFromArray:@[@"-m", cfg.codexModel]];
    [args addObject:prompt];
    NSString *out = nil, *err = nil;
    int code = BoloRun(codex, args, input, NSTemporaryDirectory(), timeout, &out, &err);
    NSString *result = [NSString stringWithContentsOfFile:outFile encoding:NSUTF8StringEncoding error:nil];
    [[NSFileManager defaultManager] removeItemAtPath:outFile error:nil];
    result = [result stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (code != 0 || !result.length) {
        NSString *why = err.length ? err : out;
        if ([why rangeOfString:@"login" options:NSCaseInsensitiveSearch].location != NSNotFound ||
            [why rangeOfString:@"auth" options:NSCaseInsensitiveSearch].location != NSNotFound)
            why = [NSString stringWithFormat:@"Codex needs you to sign in (run codex login in Terminal). Details: %@", why];
        if (errorOut) *errorOut = why.length ? why : [NSString stringWithFormat:@"codex exited %d", code];
        return nil;
    }
    return result;
}

NSInteger BoloOllamaContextSize(NSUInteger characters) {
    // Ollama's default window is a few thousand tokens and it drops the start of anything longer without saying so,
    // so a long meeting would be summarised from its last few minutes. Roughly 3 characters a token for mixed
    // Hindi and English, plus room for the reply, rounded up to a 4k step.
    NSInteger tokens = (NSInteger)(characters / 3) + 3000;
    NSInteger size = ((tokens + 4095) / 4096) * 4096;
    return MAX(8192, MIN(size, 65536));
}

NSString *BoloOllamaSuggestedModel(double memoryGB) { return memoryGB < 15 ? @"llama3.2:3b" : @"qwen2.5:7b"; }

static NSString *AskOllama(BoloConfig *cfg, NSString *prompt, NSString *input, double timeout, NSString **errorOut) {
    NSString *model = OllamaModel(cfg);
    if (!model) { if (errorOut) *errorOut = BoloAIEngineProblem(cfg) ?: @"Ollama has no models yet."; return nil; }
    NSInteger ctx = BoloOllamaContextSize(prompt.length + input.length);
    NSMutableDictionary *body = [@{@"model": model, @"stream": @NO, @"options": @{@"temperature": @0.3, @"num_ctx": @(ctx)},
                                   @"messages": @[@{@"role": @"system", @"content": prompt}, @{@"role": @"user", @"content": input ?: @""}]} mutableCopy];
    // Small local models often wrap JSON in chatter; Ollama's JSON mode makes them reply with the object alone.
    BOOL wantsJSON = [prompt rangeOfString:@"JSON object only"].location != NSNotFound;
    if (wantsJSON) body[@"format"] = @"json";
    // Local models are slower than the cloud ones, and the first call also loads the model into memory.
    timeout *= 3;
    NSDictionary *json = OllamaRequest(cfg, @"/api/chat", body, timeout, errorOut);
    NSString *text = [json[@"message"] isKindOfClass:[NSDictionary class]] ? json[@"message"][@"content"] : nil;
    if (wantsJSON && json && (![text isKindOfClass:[NSString class]] || [text rangeOfString:@"{"].location == NSNotFound)) {
        // Some models answer JSON mode with an empty object or nothing; ask once more the ordinary way.
        [body removeObjectForKey:@"format"];
        json = OllamaRequest(cfg, @"/api/chat", body, timeout, errorOut);
        text = [json[@"message"] isKindOfClass:[NSDictionary class]] ? json[@"message"][@"content"] : nil;
    }
    if (![text isKindOfClass:[NSString class]] || !text.length) {
        if (errorOut && json) *errorOut = @"Ollama sent back an empty answer.";
        return nil;
    }
    // Reasoning models wrap their thinking in <think> tags; only the answer belongs in notes.
    NSRange close = [text rangeOfString:@"</think>"];
    if (close.location != NSNotFound) text = [text substringFromIndex:NSMaxRange(close)];
    return [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

// Every AI call in Bolo goes through here. The model names (haiku, sonnet, opus) only apply to
// Claude Code; Codex uses its own default and Ollama uses the chosen local model.
static NSString *AskClaude(BoloConfig *cfg, NSString *model, NSString *prompt, NSString *input, double timeout, NSString **errorOut) {
    if ([cfg.aiEngine isEqualToString:@"codex"]) return AskCodex(cfg, prompt, input, timeout, errorOut);
    if ([cfg.aiEngine isEqualToString:@"ollama"]) return AskOllama(cfg, prompt, input, timeout, errorOut);
    return AskClaudeCode(cfg, model, prompt, input, timeout, errorOut);
}

NSString *BoloTransformText(BoloConfig *cfg, NSString *text, NSString *instruction, NSString *model, NSString **errorOut) {
    NSString *prompt = [NSString stringWithFormat:
        @"You rewrite text. The text arrives on standard input. Instruction: %@\n"
        @"Reply with the rewritten text only: no preamble, no quotes, no explanation, no Markdown fences.", instruction];
    return AskClaude(cfg, model.length ? model : cfg.transformModel, prompt, text, 120, errorOut);
}

NSArray<NSArray<NSString *> *> *BoloClaudeModels(void) {
    return @[@[@"haiku", @"Haiku 5.5 (fastest)"], @[@"sonnet", @"Sonnet 5.5 (balanced)"], @[@"opus", @"Opus 5.5 (most capable)"]];
}

#pragma mark - Learning from edits

static NSString *NormWord(NSString *w) {
    NSString *t = [w stringByTrimmingCharactersInSet:[[NSCharacterSet alphanumericCharacterSet] invertedSet]];
    return t.lowercaseString;
}

static NSUInteger Levenshtein(NSString *a, NSString *b) {
    NSUInteger n = a.length, m = b.length;
    NSUInteger *prev = calloc(m + 1, sizeof(NSUInteger)), *cur = calloc(m + 1, sizeof(NSUInteger));
    for (NSUInteger j = 0; j <= m; j++) prev[j] = j;
    for (NSUInteger i = 1; i <= n; i++) {
        cur[0] = i;
        unichar ca = [a characterAtIndex:i - 1];
        for (NSUInteger j = 1; j <= m; j++) {
            NSUInteger cost = ca == [b characterAtIndex:j - 1] ? 0 : 1;
            cur[j] = MIN(MIN(prev[j] + 1, cur[j - 1] + 1), prev[j - 1] + cost);
        }
        NSUInteger *t = prev; prev = cur; cur = t;
    }
    NSUInteger d = prev[m];
    free(prev); free(cur);
    return d;
}

static NSArray<NSString *> *Words(NSString *s) {
    NSMutableArray *out = [NSMutableArray array];
    for (NSString *w in [s componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]])
        if (NormWord(w).length) [out addObject:w];
    return out;
}

static NSString *CleanPhrase(NSArray<NSString *> *words) {
    NSMutableArray *t = [NSMutableArray array];
    for (NSString *w in words)
        [t addObject:[w stringByTrimmingCharactersInSet:[[NSCharacterSet alphanumericCharacterSet] invertedSet]]];
    return [t componentsJoinedByString:@" "];
}

// A fix is worth learning when it looks like a mishearing (close spelling), not a rewrite.
static BOOL LooksLikeMishearing(NSString *from, NSString *to) {
    NSString *a = from.lowercaseString, *b = to.lowercaseString;
    if (!a.length || !b.length) return NO;
    if ([a isEqualToString:b]) return ![from isEqualToString:to] && ![to isEqualToString:b];   // only capitals changed

    if (a.length < 4 && ![to isEqualToString:to.lowercaseString]) return YES;   // short names: "ravi" -> "Ravi" style fixes
    if (a.length < 4) return NO;                                                // too risky: "hai", "the" appear everywhere
    double d = (double)Levenshtein(a, b) / MAX(a.length, b.length);
    return d <= 0.5;
}

NSArray<NSDictionary<NSString *, NSString *> *> *BoloLearnCorrections(NSString *dictated, NSString *before, NSString *after) {
    if (!dictated.length || !before.length || !after || [before isEqualToString:after]) return @[];
    NSRange r = [before rangeOfString:dictated options:NSBackwardsSearch];
    if (r.location == NSNotFound) return @[];
    // Only edits inside the dictated text count; anything outside it is ignored.
    NSUInteger p = 0, s = 0, l0 = before.length, l1 = after.length;
    while (p < l0 && p < l1 && [before characterAtIndex:p] == [after characterAtIndex:p]) p++;
    while (s < l0 - p && s < l1 - p && [before characterAtIndex:l0 - 1 - s] == [after characterAtIndex:l1 - 1 - s]) s++;
    if (p < r.location || l0 - s > NSMaxRange(r)) return @[];
    NSInteger delta = (NSInteger)l1 - (NSInteger)l0;
    if ((NSInteger)r.length + delta <= 0) return @[];
    NSString *edited = [after substringWithRange:NSMakeRange(r.location, (NSUInteger)((NSInteger)r.length + delta))];

    NSArray<NSString *> *A = Words(dictated), *B = Words(edited);
    NSUInteger n = A.count, m = B.count;
    if (!n || !m || n > 400 || m > 400) return @[];
    // Longest common subsequence of words (case-insensitive) to line the two versions up.
    NSUInteger *L = calloc((n + 1) * (m + 1), sizeof(NSUInteger));
    #define LCS(i, j) L[(i) * (m + 1) + (j)]
    for (NSInteger i = (NSInteger)n - 1; i >= 0; i--)
        for (NSInteger j = (NSInteger)m - 1; j >= 0; j--)
            LCS(i, j) = [NormWord(A[i]) isEqualToString:NormWord(B[j])] ? LCS(i + 1, j + 1) + 1 : MAX(LCS(i + 1, j), LCS(i, j + 1));
    NSMutableArray *pairs = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    void (^consider)(NSArray *, NSArray *) = ^(NSArray *oldW, NSArray *newW) {
        if (!oldW.count || !newW.count || oldW.count > 3 || newW.count > 3) return;
        NSString *from = CleanPhrase(oldW), *to = CleanPhrase(newW);
        if (!LooksLikeMishearing(from, to) || [seen containsObject:from.lowercaseString]) return;
        [seen addObject:from.lowercaseString];
        [pairs addObject:@{@"from": from, @"to": to}];
    };
    NSUInteger i = 0, j = 0;
    NSMutableArray *oldBlock = [NSMutableArray array], *newBlock = [NSMutableArray array];
    while (i < n || j < m) {
        if (i < n && j < m && [NormWord(A[i]) isEqualToString:NormWord(B[j])]) {
            consider(oldBlock, newBlock);
            [oldBlock removeAllObjects]; [newBlock removeAllObjects];
            NSString *a = CleanPhrase(@[A[i]]), *b = CleanPhrase(@[B[j]]);
            // Same word, new capitals: worth learning for names ("gourav" -> "Gourav").
            if (![a isEqualToString:b] && ![b isEqualToString:b.lowercaseString] && a.length >= 3) consider(@[A[i]], @[B[j]]);
            i++; j++;
        } else if (j < m && (i >= n || LCS(i, j + 1) >= LCS(i + 1, j))) {
            [newBlock addObject:B[j++]];
        } else {
            [oldBlock addObject:A[i++]];
        }
    }
    consider(oldBlock, newBlock);
    #undef LCS
    free(L);
    return pairs;
}

#pragma mark - History

NSUInteger BoloWordCount(NSString *text) {
    // Split on spaces so "re-open" counts as one word, the way people count.
    NSUInteger n = 0;
    NSCharacterSet *wordChars = [NSCharacterSet alphanumericCharacterSet];
    for (NSString *w in [text componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]])
        if ([w rangeOfCharacterFromSet:wordChars].location != NSNotFound) n++;
    return n;
}

NSArray<NSDictionary *> *BoloLoadHistory(NSString *path, NSUInteger limit) {
    NSString *all = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil] ?: @"";
    NSISO8601DateFormatter *iso = [NSISO8601DateFormatter new];
    NSMutableArray *rows = [NSMutableArray array];
    for (NSString *line in [all componentsSeparatedByString:@"\n"].reverseObjectEnumerator) {
        if (!line.length) continue;
        NSDictionary *d = [NSJSONSerialization JSONObjectWithData:[line dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
        if (![d isKindOfClass:[NSDictionary class]] || ![d[@"text"] isKindOfClass:[NSString class]]) continue;
        NSDate *t = [d[@"time"] isKindOfClass:[NSString class]] ? [iso dateFromString:d[@"time"]] : nil;
        if (!t) continue;
        NSUInteger words = [d[@"words"] respondsToSelector:@selector(unsignedIntegerValue)] ? [d[@"words"] unsignedIntegerValue] : BoloWordCount(d[@"text"]);
        [rows addObject:@{@"time": t, @"app": d[@"app"] ?: @"", @"text": d[@"text"], @"words": @(words),
                          @"seconds": [d[@"seconds"] respondsToSelector:@selector(doubleValue)] ? d[@"seconds"] : @0}];
        if (limit && rows.count >= limit) break;
    }
    return rows;
}

NSDictionary<NSString *, NSNumber *> *BoloHistoryStats(NSArray<NSDictionary *> *rows, NSDate *now) {
    NSUInteger total = 0, timedWords = 0;
    double seconds = 0;
    NSCalendar *cal = [NSCalendar currentCalendar];
    NSMutableSet<NSDate *> *days = [NSMutableSet set];
    for (NSDictionary *r in rows) {
        NSUInteger w = [r[@"words"] unsignedIntegerValue];
        total += w;
        double s = [r[@"seconds"] doubleValue];
        if (s > 0.5) { timedWords += w; seconds += s; }
        [days addObject:[cal startOfDayForDate:r[@"time"]]];
    }
    // Streak counts back from today; a day with no dictation yet today doesn't break it.
    NSDate *day = [cal startOfDayForDate:now];
    if (![days containsObject:day]) day = [cal dateByAddingUnit:NSCalendarUnitDay value:-1 toDate:day options:0];
    NSUInteger streak = 0;
    while ([days containsObject:day]) {
        streak++;
        day = [cal dateByAddingUnit:NSCalendarUnitDay value:-1 toDate:day options:0];
    }
    NSUInteger wpm = seconds > 0 ? (NSUInteger)llround(timedWords / seconds * 60) : 0;
    return @{@"totalWords": @(total), @"wpm": @(wpm), @"streak": @(streak)};
}

// One Monday-to-Sunday week of the home card: practice days, and that week's dictation numbers.
// offset 0 is this week, -1 last week, and so on back to the week of your first practice or dictation.
NSDictionary *BoloWeekView(NSArray<NSDictionary *> *gymLog, NSArray<NSDictionary *> *rows, NSDate *now, NSInteger offset) {
    NSCalendar *cal = [[NSCalendar currentCalendar] copy];
    cal.firstWeekday = 2;
    NSDate *thisWeek = nil;
    [cal rangeOfUnit:NSCalendarUnitWeekOfYear startDate:&thisWeek interval:NULL forDate:now];
    thisWeek = [cal startOfDayForDate:thisWeek];
    NSDate *first = nil;
    for (NSDictionary *e in gymLog) if ([e[@"date"] isKindOfClass:[NSDate class]] && (!first || [e[@"date"] compare:first] == NSOrderedAscending)) first = e[@"date"];
    for (NSDictionary *r in rows) if ([r[@"time"] isKindOfClass:[NSDate class]] && (!first || [r[@"time"] compare:first] == NSOrderedAscending)) first = r[@"time"];
    NSInteger earliest = 0;
    if (first) {
        NSDate *fw = nil;
        [cal rangeOfUnit:NSCalendarUnitWeekOfYear startDate:&fw interval:NULL forDate:first];
        earliest = -[cal components:NSCalendarUnitWeekOfYear fromDate:[cal startOfDayForDate:fw] toDate:thisWeek options:0].weekOfYear;
    }
    offset = MAX(earliest, MIN(0, offset));
    NSDate *start = [cal dateByAddingUnit:NSCalendarUnitWeekOfYear value:offset toDate:thisWeek options:0];
    NSDate *end = [cal dateByAddingUnit:NSCalendarUnitDay value:7 toDate:start options:0];
    NSMutableSet *practised = [NSMutableSet set];
    for (NSDictionary *e in gymLog) if ([e[@"date"] isKindOfClass:[NSDate class]]) [practised addObject:[cal startOfDayForDate:e[@"date"]]];
    NSMutableArray *inWeek = [NSMutableArray array];
    NSMutableSet *dictDays = [NSMutableSet set];
    for (NSDictionary *r in rows) {
        NSDate *t = r[@"time"];
        if (![t isKindOfClass:[NSDate class]] || [t compare:start] == NSOrderedAscending || [t compare:end] != NSOrderedAscending) continue;
        [inWeek addObject:r]; [dictDays addObject:[cal startOfDayForDate:t]];
    }
    // A day lights up if you used Bolo at all: dictated, or practised in the Voice gym.
    NSMutableArray *days = [NSMutableArray array], *dayKinds = [NSMutableArray array];
    for (NSInteger i = 0; i < 7; i++) {
        NSDate *d = [cal startOfDayForDate:[cal dateByAddingUnit:NSCalendarUnitDay value:i toDate:start options:0]];
        BOOL p = [practised containsObject:d], dict = [dictDays containsObject:d];
        [days addObject:@(p || dict)];
        [dayKinds addObject:p && dict ? @"Dictated and practised" : p ? @"Practised" : dict ? @"Dictated" : @""];
    }
    NSDictionary *st = BoloHistoryStats(inWeek, now);
    NSString *label = offset == 0 ? @"This week" : offset == -1 ? @"Last week" : nil;
    if (!label) {
        NSDateFormatter *df = [NSDateFormatter new];
        df.locale = [NSLocale localeWithLocaleIdentifier:@"en_GB"];
        NSDate *last = [cal dateByAddingUnit:NSCalendarUnitDay value:6 toDate:start options:0];
        BOOL sameMonth = [cal component:NSCalendarUnitMonth fromDate:start] == [cal component:NSCalendarUnitMonth fromDate:last];
        df.dateFormat = sameMonth ? @"d" : @"d MMM";
        NSString *a = [df stringFromDate:start];
        df.dateFormat = @"d MMM";
        label = [NSString stringWithFormat:@"%@ to %@", a, [df stringFromDate:last]];
    }
    return @{@"offset": @(offset), @"earliest": @(earliest), @"start": start, @"label": label, @"days": days, @"dayKinds": dayKinds,
             @"words": st[@"totalWords"], @"wpm": st[@"wpm"], @"dictDays": @(dictDays.count)};
}

#pragma mark - Granola-style notes

double BoloTimestampSeconds(NSString *stamp) {
    if (![stamp isKindOfClass:[NSString class]] || !stamp.length) return -1;
    NSArray *parts = [[stamp stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"[] "]]
                      componentsSeparatedByString:@":"];
    if (parts.count < 2 || parts.count > 3) return -1;
    double total = 0;
    for (NSString *p in parts) {
        NSScanner *sc = [NSScanner scannerWithString:p];
        NSInteger v = 0;
        if (![sc scanInteger:&v] || !sc.isAtEnd || v < 0) return -1;
        total = total * 60 + v;
    }
    return total;
}

static NSString *Str(id v) { return [v isKindOfClass:[NSString class]] ? [v stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] : @""; }
static NSString *FolderName(id v);

static NSString *Stamp(id v) {
    double s = BoloTimestampSeconds(Str(v));
    if (s < 0) return @"";
    int t = (int)s;
    return [NSString stringWithFormat:@"%02d:%02d:%02d", t / 3600, (t / 60) % 60, t % 60];
}

static NSArray *TidyBullets(id list, int depth) {
    NSMutableArray *out = [NSMutableArray array];
    if (![list isKindOfClass:[NSArray class]]) return out;
    for (id b in list) {
        NSString *text = [b isKindOfClass:[NSString class]] ? Str(b) : Str([b isKindOfClass:[NSDictionary class]] ? b[@"text"] : nil);
        if (!text.length) continue;
        NSMutableDictionary *d = [@{@"text": text, @"at": Stamp([b isKindOfClass:[NSDictionary class]] ? b[@"at"] : nil)} mutableCopy];
        if (depth < 2 && [b isKindOfClass:[NSDictionary class]]) d[@"children"] = TidyBullets(b[@"children"], depth + 1);
        else d[@"children"] = @[];
        [out addObject:d];
    }
    return out;
}

NSDictionary *BoloParseSummaryJSON(NSString *reply) {
    if (!reply.length) return nil;
    NSRange open = [reply rangeOfString:@"{"], close = [reply rangeOfString:@"}" options:NSBackwardsSearch];
    if (open.location == NSNotFound || close.location == NSNotFound || close.location < open.location) return nil;
    NSString *body = [reply substringWithRange:NSMakeRange(open.location, close.location - open.location + 1)];
    id json = [NSJSONSerialization JSONObjectWithData:[body dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
    if (![json isKindOfClass:[NSDictionary class]]) return nil;
    NSMutableArray *sections = [NSMutableArray array];
    for (id s in ([json[@"sections"] isKindOfClass:[NSArray class]] ? json[@"sections"] : @[])) {
        if (![s isKindOfClass:[NSDictionary class]] || !Str(s[@"heading"]).length) continue;
        [sections addObject:@{@"heading": Str(s[@"heading"]), @"bullets": TidyBullets(s[@"bullets"], 0)}];
    }
    NSMutableArray *decisions = [NSMutableArray array];
    for (NSDictionary *d in TidyBullets(json[@"decisions"], 2)) [decisions addObject:@{@"text": d[@"text"], @"at": d[@"at"]}];
    NSMutableArray *actions = [NSMutableArray array];
    for (id a in ([json[@"action_items"] isKindOfClass:[NSArray class]] ? json[@"action_items"] : @[])) {
        if (![a isKindOfClass:[NSDictionary class]] || !Str(a[@"text"]).length) continue;
        NSString *kind = [Str(a[@"kind"]).lowercaseString isEqualToString:@"inferred"] ? @"inferred" : @"todo";
        NSString *owner = Str(a[@"owner"]);
        // A due date only counts as a real calendar date; anything else stays as the words that were said.
        NSString *dueDate = Str(a[@"due_date"]);
        NSDateFormatter *iso = [NSDateFormatter new]; iso.dateFormat = @"yyyy-MM-dd"; iso.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
        if (![iso dateFromString:dueDate]) dueDate = @"";
        [actions addObject:[@{@"text": Str(a[@"text"]), @"owner": owner.length ? owner : @"Unassigned", @"kind": kind,
                              @"at": Stamp(a[@"at"]), @"done": @([a[@"done"] boolValue]),
                              @"due": Str(a[@"due"]), @"due_date": dueDate, @"topic": Str(a[@"topic"])} mutableCopy]];
    }
    if (!sections.count && !Str(json[@"overview"]).length) return nil;
    return BoloHumanize(@{@"title": Str(json[@"title"]), @"overview": Str(json[@"overview"]), @"sections": sections,
             @"decisions": decisions, @"action_items": actions, @"folder_suggestion": FolderName(json[@"folder"])});
}

static void AppendBullets(NSMutableString *md, NSArray *bullets, int depth) {
    for (NSDictionary *b in bullets) {
        NSString *pad = [@"" stringByPaddingToLength:depth * 2 withString:@" " startingAtIndex:0];
        NSString *at = [b[@"at"] length] ? [NSString stringWithFormat:@" (%@)", b[@"at"]] : @"";
        [md appendFormat:@"%@- %@%@\n", pad, b[@"text"], at];
        AppendBullets(md, b[@"children"], depth + 1);
    }
}

#pragma mark Meeting details and export

NSDictionary *BoloMeetingInfo(NSString *dir) {
    NSData *d = [NSData dataWithContentsOfFile:[dir stringByAppendingPathComponent:@"meeting.json"]];
    id j = d ? [NSJSONSerialization JSONObjectWithData:d options:0 error:nil] : nil;
    return [j isKindOfClass:[NSDictionary class]] ? j : @{};
}

// Merges one value into meeting.json (nil or "" removes it), keeping type, source and offsets.
void BoloSetMeetingInfo(NSString *dir, NSString *key, id value) {
    NSMutableDictionary *info = [BoloMeetingInfo(dir) mutableCopy];
    if (!value || ([value isKindOfClass:[NSString class]] && ![value length])) [info removeObjectForKey:key]; else info[key] = value;
    [[NSJSONSerialization dataWithJSONObject:info options:NSJSONWritingPrettyPrinted error:nil]
        writeToFile:[dir stringByAppendingPathComponent:@"meeting.json"] atomically:YES];
}

NSString *BoloMyNotesInDir(NSString *dir) {
    NSString *t = [NSString stringWithContentsOfFile:[dir stringByAppendingPathComponent:@"my-notes.md"] encoding:NSUTF8StringEncoding error:nil];
    return [t stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] ?: @"";
}

void BoloSaveMyNotes(NSString *dir, NSString *text) {
    NSString *path = [dir stringByAppendingPathComponent:@"my-notes.md"];
    if (![text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]].length) {
        [[NSFileManager defaultManager] removeItemAtPath:path error:nil];
        return;
    }
    [text writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil];
}

// Reading time at about 230 words a minute, never less than one minute.
NSUInteger BoloReadMinutes(NSString *text) {
    NSUInteger w = BoloWordCount(text ?: @"");
    return w ? MAX(1, (w + 229) / 230) : 0;
}

// The transcript as people read it: no bold marks, and "Others" named if you've named them.
NSString *BoloReadableTranscript(NSString *transcript, NSDictionary<NSString *, NSString *> *names) {
    NSString *t = [transcript ?: @"" stringByReplacingOccurrencesOfString:@"**" withString:@""];
    for (NSString *label in names) {
        NSString *name = names[label];
        if (![name isKindOfClass:[NSString class]] || !name.length) continue;
        t = RegexReplace(t, [NSString stringWithFormat:@"(?m)^(\\[\\d\\d:\\d\\d:\\d\\d\\] )%@:", [NSRegularExpression escapedPatternForString:label]],
                         [NSString stringWithFormat:@"$1%@:", [NSRegularExpression escapedTemplateForString:name]]);
    }
    return t;
}

NSString *BoloApplySpeakerNames(NSString *text, NSDictionary<NSString *, NSString *> *names) {
    NSString *t = text ?: @"";
    for (NSString *label in names) {
        if (![label hasPrefix:@"Others"] || ![names[label] length]) continue;
        // "Others 1" must not catch "Others 13".
        t = RegexReplace(t, [NSString stringWithFormat:@"\\b%@\\b(?! ?\\d)", [NSRegularExpression escapedPatternForString:label]],
                         [NSRegularExpression escapedTemplateForString:names[label]]);
    }
    return t;
}

BOOL BoloNotesOutOfStep(NSString *notesText, NSString *transcript) {
    if (!notesText.length || !transcript.length) return NO;
    NSRegularExpression *inNotes = [NSRegularExpression regularExpressionWithPattern:@"\\bOthers \\d+\\b" options:0 error:nil];
    NSRegularExpression *inTranscript = [NSRegularExpression regularExpressionWithPattern:@"(?m)^(?:\\*\\*)?\\[\\d\\d:\\d\\d:\\d\\d\\] (Others \\d+):" options:0 error:nil];
    NSMutableSet *spoken = [NSMutableSet set];
    for (NSTextCheckingResult *r in [inTranscript matchesInString:transcript options:0 range:NSMakeRange(0, transcript.length)])
        [spoken addObject:[transcript substringWithRange:[r rangeAtIndex:1]]];
    for (NSTextCheckingResult *r in [inNotes matchesInString:notesText options:0 range:NSMakeRange(0, notesText.length)])
        if (![spoken containsObject:[notesText substringWithRange:r.range]]) return YES;
    return NO;
}

NSArray<NSDictionary *> *BoloActionGroups(NSArray<NSDictionary *> *items, NSString *mode, NSDate *today, NSArray<NSString *> *topics,
                                          NSDictionary<NSString *, NSString *> *names, BOOL justMine) {
    NSMutableArray<NSString *> *order = [NSMutableArray array];
    NSMutableDictionary<NSString *, NSMutableArray *> *byKey = [NSMutableDictionary dictionary];
    NSMutableDictionary *subs = [NSMutableDictionary dictionary];
    NSCalendar *cal = NSCalendar.currentCalendar;
    NSDate *day0 = [cal startOfDayForDate:today];
    NSDateFormatter *iso = [NSDateFormatter new]; iso.dateFormat = @"yyyy-MM-dd"; iso.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    for (NSUInteger i = 0; i < items.count; i++) {
        NSDictionary *a = items[i];
        NSString *owner = a[@"owner"] ?: @"Unassigned";
        BOOL mine = [owner isEqualToString:@"Me"];
        if (justMine && !mine) continue;
        NSString *key;
        if ([mode isEqualToString:@"when"]) {
            NSDate *d = [a[@"due_date"] length] ? [iso dateFromString:a[@"due_date"]] : nil;
            NSInteger days = d ? [cal components:NSCalendarUnitDay fromDate:day0 toDate:[cal startOfDayForDate:d] options:0].day : NSIntegerMax;
            key = !d ? @"No date said" : days < 0 ? ([a[@"done"] boolValue] ? @"Earlier" : @"Overdue") : days == 0 ? @"Today"
                : days <= 7 ? @"Next 7 days" : @"Later";
        } else if ([mode isEqualToString:@"topic"]) {
            key = [topics containsObject:a[@"topic"] ?: @""] ? a[@"topic"] : @"Other";
        } else if ([mode isEqualToString:@"type"]) {
            key = [a[@"kind"] isEqualToString:@"inferred"] ? @"Inferred" : @"To do";
            subs[key] = [key isEqualToString:@"To do"] ? @"Someone explicitly took these on, or was asked to."
                                                       : @"Follow-ups the conversation implies, but nobody claimed yet.";
        } else {
            key = mine ? @"Mine" : [owner isEqualToString:@"Unassigned"] ? @"Nobody yet" : BoloApplySpeakerNames(owner, names);
        }
        if (!byKey[key]) { byKey[key] = [NSMutableArray array]; [order addObject:key]; }
        [byKey[key] addObject:@(i)];
    }
    // Groups in a fixed, useful order; within a mode's own buckets, as listed here, then everything else as it came.
    NSArray *fixed = [mode isEqualToString:@"when"] ? @[@"Overdue", @"Today", @"Next 7 days", @"Later", @"No date said", @"Earlier"]
                   : [mode isEqualToString:@"topic"] ? [(topics ?: @[]) arrayByAddingObject:@"Other"]
                   : [mode isEqualToString:@"type"] ? @[@"To do", @"Inferred"] : @[@"Mine"];
    NSMutableArray *keys = [NSMutableArray array];
    for (NSString *k in fixed) if (byKey[k]) [keys addObject:k];
    for (NSString *k in order) if (![keys containsObject:k] && ![k isEqualToString:@"Nobody yet"]) [keys addObject:k];
    if (byKey[@"Nobody yet"] && ![keys containsObject:@"Nobody yet"]) [keys addObject:@"Nobody yet"];
    NSMutableArray *out = [NSMutableArray array];
    for (NSString *k in keys) [out addObject:@{@"title": k, @"sub": subs[k] ?: @"", @"items": byKey[k]}];
    return out;
}

NSDictionary<NSString *, NSString *> *BoloSpeakerNames(NSDictionary *info) {
    NSMutableDictionary *out = [NSMutableDictionary dictionary];
    if ([info[@"othersName"] isKindOfClass:[NSString class]] && [info[@"othersName"] length]) out[@"Others"] = info[@"othersName"];
    if ([info[@"voiceNames"] isKindOfClass:[NSDictionary class]])
        for (NSString *k in info[@"voiceNames"]) if ([info[@"voiceNames"][k] isKindOfClass:[NSString class]] && [info[@"voiceNames"][k] length]) out[k] = info[@"voiceNames"][k];
    return out;
}

#pragma mark - Telling voices apart

static NSString *VoiceSplitDir(void) { return [[BoloConfig supportDir] stringByAppendingPathComponent:@"speakers"]; }
static NSString *VoiceSplitBin(void) {
    return [VoiceSplitDir() stringByAppendingPathComponent:@"sherpa-onnx-v2.0.4-osx-arm64-shared/bin/sherpa-onnx-offline-speaker-diarization"];
}
static NSString *VoiceSegModel(void) { return [VoiceSplitDir() stringByAppendingPathComponent:@"sherpa-onnx-pyannote-segmentation-3-0/model.onnx"]; }
static NSString *VoiceEmbedModel(void) { return [VoiceSplitDir() stringByAppendingPathComponent:@"wespeaker_en_voxceleb_resnet34.onnx"]; }

static BOOL BoloVoiceSplitInstalledIn(NSString *dir) {
    NSFileManager *fm = [NSFileManager defaultManager];
    return [fm isExecutableFileAtPath:[dir stringByAppendingPathComponent:@"sherpa-onnx-v2.0.4-osx-arm64-shared/bin/sherpa-onnx-offline-speaker-diarization"]]
        && [fm fileExistsAtPath:[dir stringByAppendingPathComponent:@"sherpa-onnx-pyannote-segmentation-3-0/model.onnx"]]
        && [fm fileExistsAtPath:[dir stringByAppendingPathComponent:@"wespeaker_en_voxceleb_resnet34.onnx"]];
}

BOOL BoloVoiceSplitInstalled(void) { return BoloVoiceSplitInstalledIn(VoiceSplitDir()); }

NSArray<NSDictionary *> *BoloVoiceSplitDownloads(void) {
    NSString *base = @"https://github.com/k2-fsa/sherpa-onnx/releases/download/";
    return @[
        @{@"url": [base stringByAppendingString:@"v2.0.4/sherpa-onnx-v2.0.4-osx-arm64-shared.tar.bz2"], @"bytes": @32212661,
          @"unpack": @YES, @"makes": @"sherpa-onnx-v2.0.4-osx-arm64-shared"},
        @{@"url": [base stringByAppendingString:@"speaker-segmentation-models/sherpa-onnx-pyannote-segmentation-3-0.tar.bz2"], @"bytes": @6958444,
          @"unpack": @YES, @"makes": @"sherpa-onnx-pyannote-segmentation-3-0"},
        // "recongition" is how sherpa-onnx spells this release tag.
        @{@"url": [base stringByAppendingString:@"speaker-recongition-models/wespeaker_en_voxceleb_resnet34.onnx"], @"bytes": @26534404,
          @"unpack": @NO, @"makes": @"wespeaker_en_voxceleb_resnet34.onnx"},
    ];
}

@interface BoloVoiceSplitInstaller : NSObject <NSURLSessionDownloadDelegate>
@end

@implementation BoloVoiceSplitInstaller {
    NSString *_dir;
    NSArray<NSDictionary *> *_todo;
    NSUInteger _index;
    double _total, _finished;
    @public BOOL _voiceSplit;   // check the speech library is complete at the end
    NSURLSession *_session;
    void (^_progress)(double);
    void (^_done)(NSString *);
}

static NSMutableSet *gVoiceSplitInstallers;   // keeps each install alive until it finishes

- (instancetype)initWithDir:(NSString *)dir downloads:(NSArray *)downloads progress:(void (^)(double))progress done:(void (^)(NSString *))done {
    if ((self = [super init])) {
        _dir = dir; _progress = progress; _done = done;
        NSMutableArray *todo = [NSMutableArray array];
        for (NSDictionary *d in downloads)
            if (![[NSFileManager defaultManager] fileExistsAtPath:[dir stringByAppendingPathComponent:d[@"makes"]]]) [todo addObject:d];
        _todo = todo;
        for (NSDictionary *d in todo) _total += [d[@"bytes"] doubleValue];
    }
    return self;
}

- (void)start {
    @synchronized (NSNull.class) { if (!gVoiceSplitInstallers) gVoiceSplitInstallers = [NSMutableSet set]; [gVoiceSplitInstallers addObject:self]; }
    [[NSFileManager defaultManager] createDirectoryAtPath:_dir withIntermediateDirectories:YES attributes:nil error:nil];
    _session = [NSURLSession sessionWithConfiguration:NSURLSessionConfiguration.defaultSessionConfiguration delegate:self delegateQueue:nil];
    [self next];
}

- (void)next {
    if (_index >= _todo.count) { [self finish:nil]; return; }
    [[_session downloadTaskWithURL:[NSURL URLWithString:_todo[_index][@"url"]]] resume];
}

- (void)report:(double)bytes {
    double f = _total > 0 ? MIN(1, bytes / _total) : 1;
    void (^p)(double) = _progress;
    dispatch_async(dispatch_get_main_queue(), ^{ p(f); });
}

- (void)finish:(NSString *)error {
    [_session finishTasksAndInvalidate];
    if (!error && _voiceSplit && !BoloVoiceSplitInstalledIn(_dir)) error = @"The files downloaded but something is missing. Try again.";
    if (!error) [self report:_total];
    void (^d)(NSString *) = _done;
    dispatch_async(dispatch_get_main_queue(), ^{ d(error); });
    @synchronized (NSNull.class) { [gVoiceSplitInstallers removeObject:self]; }
}

- (void)URLSession:(NSURLSession *)session downloadTask:(NSURLSessionDownloadTask *)task didWriteData:(int64_t)written
 totalBytesWritten:(int64_t)soFar totalBytesExpectedToWrite:(int64_t)expected {
    [self report:_finished + soFar];
}

- (void)URLSession:(NSURLSession *)session downloadTask:(NSURLSessionDownloadTask *)task didFinishDownloadingToURL:(NSURL *)location {
    NSDictionary *d = _todo[_index];
    NSHTTPURLResponse *r = (NSHTTPURLResponse *)task.response;
    if ([r isKindOfClass:[NSHTTPURLResponse class]] && r.statusCode >= 400) { [task cancel]; return; }
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *name = [d[@"url"] lastPathComponent];
    BOOL ok;
    if ([d[@"unpack"] boolValue]) {
        // The file at location vanishes when this method returns, so unpack it now.
        NSString *err = nil;
        ok = BoloRun(@"/usr/bin/tar", @[@"-xjf", location.path, @"-C", _dir], nil, nil, 600, nil, &err) == 0
             && [fm fileExistsAtPath:[_dir stringByAppendingPathComponent:d[@"makes"]]];
    } else {
        NSString *dest = [_dir stringByAppendingPathComponent:name];
        [fm removeItemAtPath:dest error:nil];
        ok = [fm moveItemAtURL:location toURL:[NSURL fileURLWithPath:dest] error:nil];
    }
    if (!ok) { [self finish:[NSString stringWithFormat:@"Couldn't unpack %@. Try again.", name]]; return; }
    _finished += [d[@"bytes"] doubleValue];
    _index++;
    [self next];
}

- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    NSHTTPURLResponse *r = (NSHTTPURLResponse *)task.response;
    BOOL refused = [r isKindOfClass:[NSHTTPURLResponse class]] && r.statusCode >= 400;
    if (_index < _todo.count && (error || refused)) {
        if (refused) [self finish:@"The download server said no. Try again in a while."];
        else [self finish:@"The download stopped. Check your internet connection and try again."];
    }
}
@end

void BoloInstallVoiceSplit(NSString *dir, NSArray<NSDictionary *> *downloads, void (^progress)(double), void (^done)(NSString *)) {
    BoloVoiceSplitInstaller *i = [[BoloVoiceSplitInstaller alloc] initWithDir:dir ?: VoiceSplitDir() downloads:downloads ?: BoloVoiceSplitDownloads() progress:progress done:done];
    i->_voiceSplit = YES;
    [i start];
}

void BoloDownloadFiles(NSString *dir, NSArray<NSDictionary *> *downloads, void (^progress)(double), void (^done)(NSString *)) {
    [[[BoloVoiceSplitInstaller alloc] initWithDir:dir downloads:downloads progress:progress done:done] start];
}

#pragma mark - Guided setup

NSString *BoloFindTool(NSString *name, NSArray<NSString *> *places) {
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *p in places) {
        NSString *full = [p stringByExpandingTildeInPath];
        if ([fm isExecutableFileAtPath:full]) return full;
    }
    // A login shell reads ~/.zprofile, so it sees what Homebrew's and npm's installers added to PATH.
    NSString *out = nil;
    int code = BoloRun(@"/bin/zsh", @[@"-lc", [NSString stringWithFormat:@"command -v %@", name]], nil, nil, 5, &out, nil);
    NSString *path = [out stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return code == 0 && [path hasPrefix:@"/"] && [fm isExecutableFileAtPath:path] ? path : nil;
}

NSString *BoloFindWhisper(BoloConfig *cfg) {
    return BoloFindTool(@"whisper-cli", @[cfg.whisperCli ?: @"", @"/opt/homebrew/bin/whisper-cli", @"/usr/local/bin/whisper-cli", @"~/.local/bin/whisper-cli"]);
}

NSDictionary *BoloSpeechModelDownload(void) {
    return @{@"url": @"https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-large-v3-turbo-q5_0.bin",
             @"bytes": @574041195, @"unpack": @NO, @"makes": @"ggml-large-v3-turbo-q5_0.bin"};
}

static NSString *Tilde(NSString *path) { return [path stringByAbbreviatingWithTildeInPath]; }

// Quotes a path for pasting into Terminal, leaving a leading ~ outside the quotes so it still expands.
static NSString *ShellPath(NSString *path) {
    NSString *p = Tilde(path);
    if ([p rangeOfString:@" "].location == NSNotFound) return p;
    if ([p hasPrefix:@"~/"]) return [@"~/" stringByAppendingFormat:@"\"%@\"", [p substringFromIndex:2]];
    return [NSString stringWithFormat:@"\"%@\"", p];
}

NSDictionary *BoloSetupFacts(BoloConfig *cfg) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSMutableDictionary *f = [NSMutableDictionary dictionary];
    f[@"clt"] = @(BoloRun(@"/usr/bin/xcode-select", @[@"-p"], nil, nil, 5, nil, nil) == 0);
    f[@"brew"] = BoloFindTool(@"brew", @[@"/opt/homebrew/bin/brew", @"/usr/local/bin/brew"]) ?: @"";
    f[@"whisper"] = BoloFindWhisper(cfg) ?: @"";
    NSString *model = [cfg expand:cfg.model];
    NSDictionary *attrs = [fm attributesOfItemAtPath:model error:nil];
    // A half-finished download leaves a smaller file behind; the real model is well over 100 MB.
    f[@"model"] = @([attrs[NSFileSize] longLongValue] > 100000000);
    f[@"modelPath"] = model;
    f[@"claude"] = BoloFindTool(@"claude", @[[cfg expand:cfg.claudePath], @"~/.local/bin/claude", @"/opt/homebrew/bin/claude"]) ?: @"";
    NSString *npm = BoloFindTool(@"npm", @[@"/opt/homebrew/bin/npm", @"/usr/local/bin/npm"]) ?: @"";
    f[@"npm"] = npm;
    if (npm.length) {
        NSString *prefix = nil;
        BoloRun(npm, @[@"prefix", @"-g"], nil, nil, 10, &prefix, nil);
        prefix = [prefix stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        // npm installs into <prefix>/lib/node_modules; if that isn't ours to write, "npm install -g" fails with EACCES.
        NSString *lib = [prefix stringByAppendingPathComponent:@"lib"];
        f[@"npmWritable"] = @(prefix.length && [fm isWritableFileAtPath:([fm fileExistsAtPath:lib] ? lib : prefix)]);
        if (prefix.length) f[@"npmBin"] = [prefix stringByAppendingPathComponent:@"bin"];
    }
    NSString *codex = FindCodex(cfg);
    if (!codex && [f[@"npmBin"] length] && [fm isExecutableFileAtPath:[f[@"npmBin"] stringByAppendingPathComponent:@"codex"]])
        codex = [f[@"npmBin"] stringByAppendingPathComponent:@"codex"];
    f[@"codex"] = codex ?: BoloFindTool(@"codex", nil) ?: @"";
    f[@"ollamaApp"] = @([fm fileExistsAtPath:@"/Applications/Ollama.app"] || [fm fileExistsAtPath:[@"~/Applications/Ollama.app" stringByExpandingTildeInPath]]);
    f[@"ollama"] = BoloFindTool(@"ollama", @[@"/usr/local/bin/ollama", @"/opt/homebrew/bin/ollama", @"/Applications/Ollama.app/Contents/Resources/ollama"]) ?: @"";
    NSDictionary *tags = OllamaRequest(cfg, @"/api/tags", nil, 1.5, nil);
    f[@"ollamaRunning"] = @(tags != nil);
    f[@"ollamaModels"] = @([tags[@"models"] isKindOfClass:[NSArray class]] ? [tags[@"models"] count] : 0);
    f[@"memoryGB"] = @((double)NSProcessInfo.processInfo.physicalMemory / 1073741824.0);
    return f;
}

static NSDictionary *SetupItem(NSString *ident, NSString *title, NSString *detail, BOOL done, NSString *command) {
    NSMutableDictionary *d = [@{@"id": ident, @"title": title, @"detail": detail ?: @"", @"done": @(done)} mutableCopy];
    if (command.length) d[@"command"] = command;
    return d;
}

static void AddHomebrew(NSMutableArray *items, NSDictionary *f, NSString *why) {
    if ([f[@"brew"] length]) return;
    [items addObject:SetupItem(@"clt", @"Install Apple's developer tools",
        @"Homebrew needs these. A window pops up: click Install, agree, and wait until it says the software was installed. "
        @"It can take 5 to 20 minutes.", [f[@"clt"] boolValue], @"xcode-select --install")];
    [items addObject:SetupItem(@"brew", @"Install Homebrew",
        [NSString stringWithFormat:@"Homebrew is a free, widely used installer for Mac tools. %@ It asks for your Mac password: "
         @"type it and press Return (nothing shows while you type, that's normal), then press Return again when it asks. "
         @"Ignore the \u201cNext steps\u201d it prints at the end; Bolo's commands don't need them.", why],
        NO, @"/bin/bash -c \"$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)\"")];
}

static NSString *Brew(NSDictionary *f) { return [f[@"brew"] length] ? f[@"brew"] : @"/opt/homebrew/bin/brew"; }

NSArray<NSDictionary *> *BoloSetupSteps(NSString *kind, NSString *engine, NSDictionary *f) {
    NSMutableArray *items = [NSMutableArray array];
    if ([kind isEqualToString:@"speech"]) {
        if (![f[@"whisper"] length]) {
            AddHomebrew(items, f, @"Bolo uses it to install its speech engine.");
            [items addObject:SetupItem(@"whisper", @"Install the speech engine (whisper.cpp)",
                @"This turns your voice into text, on this Mac. It takes a minute or two.", NO,
                [NSString stringWithFormat:@"%@ install whisper-cpp", Brew(f)])];
        } else {
            [items addObject:SetupItem(@"whisper", @"Speech engine (whisper.cpp) is installed", Tilde(f[@"whisper"]), YES, nil)];
        }
        NSString *path = f[@"modelPath"] ?: @"~/models/whisper-ggml/ggml-large-v3-turbo-q5_0.bin";
        NSDictionary *dl = BoloSpeechModelDownload();
        NSMutableDictionary *model = [SetupItem(@"model", [f[@"model"] boolValue] ? @"Speech model is downloaded" : @"Download the speech model",
            [f[@"model"] boolValue] ? Tilde(path)
            : [NSString stringWithFormat:@"The file that knows how speech sounds, about %.0f MB. Click Download and Bolo fetches it, "
               @"or paste the command into Terminal instead.", [dl[@"bytes"] doubleValue] / 1e6],
            [f[@"model"] boolValue],
            [NSString stringWithFormat:@"mkdir -p %@ && curl -L --progress-bar -o %@ %@",
             ShellPath([path stringByDeletingLastPathComponent]), ShellPath(path), dl[@"url"]]) mutableCopy];
        model[@"button"] = @"download-model"; model[@"buttonTitle"] = @"Download";
        [items addObject:model];
    } else if ([engine isEqualToString:@"claude"]) {
        NSString *claude = [f[@"claude"] length] ? f[@"claude"] : @"~/.local/bin/claude";
        [items addObject:SetupItem(@"claude", [f[@"claude"] length] ? @"Claude Code is installed" : @"Install Claude Code",
            [f[@"claude"] length] ? Tilde(f[@"claude"]) : @"Claude, in Terminal. It needs a paid Claude plan (Pro or Max).",
            [f[@"claude"] length] > 0, @"curl -fsSL https://claude.ai/install.sh | bash")];
        NSMutableDictionary *sign = [SetupItem(@"signin", @"Sign in to Claude Code",
            @"Paste this, press Return and follow the sign-in in your browser. When Claude Code is ready, type /exit and press Return. "
            @"Then click Test so Bolo can check it works.", [f[@"tested"] boolValue], Tilde(claude)) mutableCopy];
        sign[@"button"] = @"test"; sign[@"buttonTitle"] = @"Test";
        [items addObject:sign];
    } else if ([engine isEqualToString:@"codex"]) {
        if (![f[@"codex"] length]) {
            if (![f[@"npm"] length]) {
                AddHomebrew(items, f, @"Bolo uses it to install Node, which Codex needs.");
                [items addObject:SetupItem(@"node", @"Install Node", @"Codex is installed with npm, which comes with Node.", NO,
                    [NSString stringWithFormat:@"%@ install node", Brew(f)])];
            }
            NSString *npm = [f[@"npm"] length] ? f[@"npm"] : @"/opt/homebrew/bin/npm";
            BOOL writable = ![f[@"npm"] length] || [f[@"npmWritable"] boolValue];
            [items addObject:SetupItem(@"codex", @"Install Codex",
                writable ? @"OpenAI's Codex, in Terminal. It needs a ChatGPT plan that includes Codex."
                         : @"OpenAI's Codex, in Terminal. npm can't write to its usual folder on this Mac, so this puts Codex in your home folder instead.",
                NO, writable ? [NSString stringWithFormat:@"%@ install -g @openai/codex", npm]
                             : [NSString stringWithFormat:@"mkdir -p ~/.npm-global && %@ config set prefix ~/.npm-global && %@ install -g @openai/codex", npm, npm])];
        } else {
            [items addObject:SetupItem(@"codex", @"Codex is installed", Tilde(f[@"codex"]), YES, nil)];
        }
        NSString *codex = [f[@"codex"] length] ? f[@"codex"] : [f[@"npmBin"] length] ? [f[@"npmBin"] stringByAppendingPathComponent:@"codex"] : @"codex";
        NSMutableDictionary *sign = [SetupItem(@"signin", @"Sign in to Codex",
            @"Paste this, press Return and sign in with your ChatGPT account in the browser. Then click Test so Bolo can check it works.",
            [f[@"tested"] boolValue], [Tilde(codex) stringByAppendingString:@" login"]) mutableCopy];
        sign[@"button"] = @"test"; sign[@"buttonTitle"] = @"Test";
        [items addObject:sign];
    } else if ([engine isEqualToString:@"ollama"]) {
        BOOL app = [f[@"ollamaApp"] boolValue] || [f[@"ollama"] length];
        NSMutableDictionary *get = [SetupItem(@"ollama-app", app ? @"Ollama is installed" : @"Install Ollama",
            app ? @"" : @"Ollama runs AI models on this Mac, so transcripts never leave it. Download it, open the file, drag Ollama into "
                        @"Applications, then open it once.", app, nil) mutableCopy];
        if (!app) { get[@"button"] = @"open-ollama"; get[@"buttonTitle"] = @"Open download page"; }
        [items addObject:get];
        [items addObject:SetupItem(@"ollama-run", [f[@"ollamaRunning"] boolValue] ? @"Ollama is running" : @"Start Ollama",
            [f[@"ollamaRunning"] boolValue] ? @"" : @"Ollama has to be open for Bolo to use it. It sits in the menu bar.",
            [f[@"ollamaRunning"] boolValue], @"open -a Ollama")];
        BOOL small = [f[@"memoryGB"] doubleValue] < 15;
        NSString *ollama = [f[@"ollama"] length] ? Tilde(f[@"ollama"]) : @"ollama";
        [items addObject:SetupItem(@"ollama-model", [f[@"ollamaModels"] integerValue] ? @"A model is downloaded" : @"Download a model",
            [f[@"ollamaModels"] integerValue] ? @""
            : small ? @"This Mac has 8 GB of memory or less, so this picks a small model that runs alongside the speech engine. "
                      @"It's a few GB. Small models write simpler notes than Claude or Codex."
                    : @"A mid-sized model that writes decent notes. It's a few GB, so give it a few minutes.",
            [f[@"ollamaModels"] integerValue] > 0,
            [NSString stringWithFormat:@"%@ pull %@", ollama, BoloOllamaSuggestedModel([f[@"memoryGB"] doubleValue])])];
        NSMutableDictionary *test = [SetupItem(@"signin", @"Check it works", @"Click Test to send Ollama a one-line question.",
            [f[@"tested"] boolValue], nil) mutableCopy];
        test[@"button"] = @"test"; test[@"buttonTitle"] = @"Test";
        [items addObject:test];
    }
    return items;
}

NSString *BoloTestAIEngine(BoloConfig *cfg) {
    NSString *problem = BoloAIEngineProblem(cfg);
    if (problem) return problem;
    NSString *err = nil;
    NSString *reply = AskClaude(cfg, @"haiku", @"Reply with the single word: ready", @"ready?", 120, &err);
    return reply.length ? nil : (err.length ? err : @"No answer came back.");
}

NSArray<NSDictionary *> *BoloParseVoiceTurns(NSString *output) {
    NSMutableArray *out = [NSMutableArray array];
    NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:@"(?m)^\\s*([\\d.]+)\\s+--\\s+([\\d.]+)\\s+speaker_(\\d+)\\s*$" options:0 error:nil];
    for (NSTextCheckingResult *m in [re matchesInString:output ?: @"" options:0 range:NSMakeRange(0, output.length)]) {
        [out addObject:@{@"start": @(lround([[output substringWithRange:[m rangeAtIndex:1]] doubleValue] * 1000)),
                         @"end": @(lround([[output substringWithRange:[m rangeAtIndex:2]] doubleValue] * 1000)),
                         @"voice": @([[output substringWithRange:[m rangeAtIndex:3]] integerValue])}];
    }
    return out;
}

NSArray<NSDictionary *> *BoloVoiceTurns(NSString *wavPath, NSString **errorOut) { return BoloVoiceTurnsAt(wavPath, 0.7, errorOut); }

NSArray<NSDictionary *> *BoloVoiceTurnsAt(NSString *wavPath, double threshold, NSString **errorOut) {
    if (!BoloVoiceSplitInstalled()) { if (errorOut) *errorOut = @"the voice splitter isn't installed"; return nil; }
    NSDictionary *attrs = [[NSFileManager defaultManager] attributesOfItemAtPath:wavPath error:nil];
    double seconds = attrs ? (attrs.fileSize - 44) / 32000.0 : 0;
    // A coarse scan (half-window steps) on 4 cores: about 0.04 s of work per second of audio, with the same
    // answers as the fine scan on test calls. Threshold 0.7: on a real 48-minute Zoom call, 0.4 cut about four
    // people into 46 voices and 0.5 into 24; 0.7 gave four main voices plus a few scraps, which
    // BoloTidyVoiceTurns folds away. Mac test voices split fine at 0.4, so real call audio is the guide here.
    // Run in its own process so a crash there can't take Bolo down.
    NSArray *args = @[@"--segmentation.num-threads=4", @"--embedding.num-threads=4", @"--segmentation.pyannote-window-shift-ratio=0.5",
                      [NSString stringWithFormat:@"--clustering.cluster-threshold=%.2f", threshold],
                      [@"--segmentation.pyannote-model=" stringByAppendingString:VoiceSegModel()],
                      [@"--embedding.model=" stringByAppendingString:VoiceEmbedModel()], wavPath];
    NSString *out = nil, *err = nil;
    int code = BoloRun(VoiceSplitBin(), args, nil, nil, 120 + seconds * 0.3, &out, &err);
    if (code != 0) { if (errorOut) *errorOut = [NSString stringWithFormat:@"the voice splitter stopped (%d)", code]; return nil; }
    return BoloTidyVoiceTurns(BoloParseVoiceTurns([NSString stringWithFormat:@"%@\n%@", out ?: @"", err ?: @""]));
}

NSArray<NSDictionary *> *BoloTidyVoiceTurns(NSArray<NSDictionary *> *turns) {
    NSMutableDictionary *talk = [NSMutableDictionary dictionary];
    double total = 0;
    for (NSDictionary *t in turns) {
        double d = [t[@"end"] doubleValue] - [t[@"start"] doubleValue];
        talk[t[@"voice"]] = @([talk[t[@"voice"]] doubleValue] + d);
        total += d;
    }
    // A voice heard for under 30 s and under 3% of the talk is almost always a scrap of someone else
    // (a cough, a laugh, crosstalk), so its turns go to whoever spoke nearest in time.
    NSMutableSet *small = [NSMutableSet set];
    for (NSNumber *v in talk) if ([talk[v] doubleValue] < 30000 && [talk[v] doubleValue] < total * 0.03) [small addObject:v];
    if (small.count == talk.count) return turns;
    NSMutableArray *out = [NSMutableArray array];
    for (NSDictionary *t in turns) {
        if (![small containsObject:t[@"voice"]]) { [out addObject:t]; continue; }
        double mid = ([t[@"start"] doubleValue] + [t[@"end"] doubleValue]) / 2, best = 1e18;
        NSNumber *to = nil;
        for (NSDictionary *o in turns) {
            if ([small containsObject:o[@"voice"]]) continue;
            double gap = MAX(0, MAX([o[@"start"] doubleValue] - mid, mid - [o[@"end"] doubleValue]));
            if (gap < best) { best = gap; to = o[@"voice"]; }
        }
        [out addObject:@{@"start": t[@"start"], @"end": t[@"end"], @"voice": to}];
    }
    return out;
}

// The splitter's voice for one line: the turn it overlaps most, or the nearest within 2 s.
static NSNumber *RawVoiceFor(NSDictionary *s, NSArray<NSDictionary *> *turns) {
    double a = [s[@"start"] doubleValue], b = [s[@"end"] doubleValue];
    NSNumber *best = nil; double bestOverlap = 0, bestGap = 2000;
    for (NSDictionary *t in turns) {
        double ta = [t[@"start"] doubleValue], tb = [t[@"end"] doubleValue];
        double overlap = MIN(b, tb) - MAX(a, ta);
        if (overlap > bestOverlap) { bestOverlap = overlap; best = t[@"voice"]; }
        else if (bestOverlap <= 0) {
            // Sentence times inside a piece are estimates, so a line just outside a turn still counts.
            double gap = overlap < 0 ? -overlap : 0;
            if (gap < bestGap) { bestGap = gap; best = t[@"voice"]; }
        }
    }
    return best;
}

NSArray<NSDictionary *> *BoloAssignVoices(NSArray<NSDictionary *> *segments, NSArray<NSDictionary *> *turns) {
    if (!turns.count || !segments.count) return segments;
    NSMutableArray *voices = [NSMutableArray array];   // splitter's voice ids, in order of first speaking
    NSMutableArray *out = [NSMutableArray array];
    for (NSDictionary *s in segments) {
        NSNumber *best = RawVoiceFor(s, turns);
        NSMutableDictionary *m = [s mutableCopy];
        if (best) {
            if (![voices containsObject:best]) [voices addObject:best];
            m[@"voice"] = @([voices indexOfObject:best] + 1);
        }
        [out addObject:m];
    }
    return voices.count >= 2 ? out : segments;
}

#pragma mark - Room mode

NSString *BoloVoiceprintModel(void) { return VoiceEmbedModel(); }
NSString *BoloVoiceClipsDir(void) { return [VoiceSplitDir() stringByAppendingPathComponent:@"my-voice"]; }

NSDictionary<NSString *, NSArray<NSNumber *> *> *BoloParseVoiceprints(NSString *output) {
    NSMutableDictionary *out = [NSMutableDictionary dictionary];
    for (NSString *line in [output componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]) {
        NSArray *parts = [[line stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet] componentsSeparatedByString:@" "];
        if (parts.count < 9) continue;   // a label and a real vector, not a log line
        NSMutableArray *v = [NSMutableArray array];
        BOOL ok = YES;
        for (NSUInteger i = 1; i < parts.count; i++) {
            NSScanner *sc = [NSScanner scannerWithString:parts[i]];
            double d;
            if (![sc scanDouble:&d] || !sc.atEnd) { ok = NO; break; }
            [v addObject:@(d)];
        }
        if (ok) out[parts[0]] = v;
    }
    return out;
}

double BoloCosine(NSArray<NSNumber *> *a, NSArray<NSNumber *> *b) {
    if (!a.count || a.count != b.count) return 0;
    double dot = 0, na = 0, nb = 0;
    for (NSUInteger i = 0; i < a.count; i++) { double x = a[i].doubleValue, y = b[i].doubleValue; dot += x * y; na += x * x; nb += y * y; }
    return na > 0 && nb > 0 ? dot / sqrt(na * nb) : 0;
}

NSDictionary *BoloVoiceprints(NSString *helper, NSString *wavPath, NSDictionary<NSString *, NSArray<NSArray<NSNumber *> *> *> *groups, NSString **errorOut) {
    if (![[NSFileManager defaultManager] isExecutableFileAtPath:helper]) { if (errorOut) *errorOut = @"the voiceprint helper isn't built"; return nil; }
    NSMutableArray *args = [NSMutableArray arrayWithObjects:BoloVoiceprintModel(), wavPath, nil];
    for (NSString *label in groups) {
        NSMutableArray *r = [NSMutableArray array];
        for (NSArray *se in groups[label]) [r addObject:[NSString stringWithFormat:@"%.0f-%.0f", [se[0] doubleValue], [se[1] doubleValue]]];
        if (r.count) [args addObject:[NSString stringWithFormat:@"%@:%@", label, [r componentsJoinedByString:@","]]];
    }
    NSString *out = nil, *err = nil;
    int code = BoloRun(helper, args, nil, nil, 180, &out, &err);
    if (code != 0) { if (errorOut) *errorOut = [NSString stringWithFormat:@"the voiceprint helper stopped (%d)", code]; return nil; }
    return BoloParseVoiceprints(out ?: @"");
}

NSDictionary *BoloVoiceGroups(NSArray<NSDictionary *> *turns, double capMs) {
    NSMutableDictionary *byVoice = [NSMutableDictionary dictionary];
    for (NSDictionary *t in turns) {
        NSString *k = [NSString stringWithFormat:@"v%@", t[@"voice"]];
        if (!byVoice[k]) byVoice[k] = [NSMutableArray array];
        [byVoice[k] addObject:t];
    }
    NSMutableDictionary *out = [NSMutableDictionary dictionary];
    for (NSString *k in byVoice) {
        NSArray *sorted = [byVoice[k] sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
            double da = [a[@"end"] doubleValue] - [a[@"start"] doubleValue], db = [b[@"end"] doubleValue] - [b[@"start"] doubleValue];
            return da > db ? NSOrderedAscending : da < db ? NSOrderedDescending : NSOrderedSame;
        }];
        NSMutableArray *ranges = [NSMutableArray array];
        double total = 0;
        for (NSDictionary *t in sorted) {
            if (total >= capMs) break;
            [ranges addObject:@[t[@"start"], t[@"end"]]];
            total += [t[@"end"] doubleValue] - [t[@"start"] doubleValue];
        }
        out[k] = ranges;
    }
    return out;
}

NSString *BoloPickMyVoice(NSDictionary<NSString *, NSArray<NSNumber *> *> *prints, NSArray<NSNumber *> *mine, double *scoreOut) {
    // On a real call your own voice scored 0.80 to 0.93 against your reference and the other people 0.23 to 0.64,
    // so 0.6 with a clear lead over the next voice keeps a stranger from being labelled as you.
    NSString *best = nil; double top = -1, second = -1;
    for (NSString *k in prints) {
        double c = BoloCosine(prints[k], mine);
        if (c > top) { second = top; top = c; best = k; } else if (c > second) second = c;
    }
    if (scoreOut) *scoreOut = top;
    return best && top >= 0.6 && top - MAX(second, 0) >= 0.1 ? best : nil;
}

static NSData *ReadWavSlice(NSFileHandle *fh, unsigned long long fileSize, double startMs, double endMs) {
    unsigned long long a = 44 + (unsigned long long)(MAX(0, startMs) * 32) / 2 * 2, b = 44 + (unsigned long long)(MAX(0, endMs) * 32) / 2 * 2;
    if (b > fileSize) b = fileSize;
    if (a >= b) return nil;
    [fh seekToFileOffset:a];
    return [fh readDataOfLength:(NSUInteger)(b - a)];
}

double BoloBuildVoiceReference(NSString *notesFolder, NSString *clipsDir, NSString *outPath, double maxSeconds) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSMutableData *pcm = [NSMutableData data];
    double cap = maxSeconds * 32000;
    // Dictation clips first: they come through the same microphone a room recording does.
    NSArray *clips = [[fm contentsOfDirectoryAtPath:clipsDir error:nil] sortedArrayUsingSelector:@selector(compare:)];
    for (NSString *name in clips.reverseObjectEnumerator) {
        if (pcm.length >= cap / 2 || ![name hasSuffix:@".wav"]) continue;   // leave half for calls, which have more varied speech
        NSData *d = [NSData dataWithContentsOfFile:[clipsDir stringByAppendingPathComponent:name]];
        if (d.length > 44) [pcm appendData:[d subdataWithRange:NSMakeRange(44, (d.length - 44) / 2 * 2)]];
    }
    // Then the Me side of recent calls taken on the Mac (not room recordings, where Me is only a guess).
    NSArray *dirs = [[fm contentsOfDirectoryAtPath:notesFolder error:nil] sortedArrayUsingSelector:@selector(compare:)];
    NSUInteger used = 0;
    for (NSString *name in dirs.reverseObjectEnumerator) {
        if (pcm.length >= cap || used >= 8) break;
        NSString *dir = [notesFolder stringByAppendingPathComponent:name];
        if ([BoloMeetingInfo(dir)[@"room"] boolValue]) continue;
        NSData *js = [NSData dataWithContentsOfFile:[dir stringByAppendingPathComponent:@"segments.json"]];
        NSArray *segs = js ? [NSJSONSerialization JSONObjectWithData:js options:0 error:nil] : nil;
        NSString *wav = [dir stringByAppendingPathComponent:@"me.wav"];
        NSFileHandle *fh = [NSFileHandle fileHandleForReadingAtPath:wav];
        if (![segs isKindOfClass:[NSArray class]] || !fh) continue;
        unsigned long long size = [[fm attributesOfItemAtPath:wav error:nil] fileSize];
        used++;
        double fromThis = 0;
        for (NSDictionary *g in segs) {
            if (![g isKindOfClass:[NSDictionary class]] || ![g[@"speaker"] isEqual:@"Me"]) continue;
            double a = [g[@"start"] doubleValue], b = [g[@"end"] doubleValue];
            if (b - a < 2000 || b - a > 20000) continue;   // long lines are more likely to run into someone else
            NSData *slice = ReadWavSlice(fh, size, a, b);
            if (slice) { [pcm appendData:slice]; fromThis += slice.length; }
            if (pcm.length >= cap || fromThis >= cap / 3) break;   // a spread across calls, not one call's mic
        }
        [fh closeFile];
    }
    if (pcm.length < 32000 * 5) return 0;   // under 5 s isn't enough to know a voice
    NSUInteger n = pcm.length / 2;
    float *f = malloc(sizeof(float) * n);
    const int16_t *s = pcm.bytes;
    for (NSUInteger i = 0; i < n; i++) f[i] = s[i] / 32768.0f;
    BOOL ok = BoloWriteWav(outPath, f, n, 16000);
    free(f);
    return ok ? n / 16000.0 : 0;
}

NSArray<NSDictionary *> *BoloRoomSegments(NSArray<NSDictionary *> *segments, NSArray<NSDictionary *> *turns, NSNumber *myVoice) {
    NSMutableArray *others = [NSMutableArray array];   // the splitter's ids for other people, in order of first speaking
    NSMutableArray *raw = [NSMutableArray array];
    for (NSDictionary *s in segments) {
        NSNumber *v = turns.count ? RawVoiceFor(s, turns) : nil;
        [raw addObject:v ?: [NSNull null]];
        if (v && ![v isEqual:myVoice] && ![others containsObject:v]) [others addObject:v];
    }
    NSMutableArray *out = [NSMutableArray array];
    for (NSUInteger i = 0; i < segments.count; i++) {
        NSDictionary *s = segments[i];
        id v = raw[i];
        BOOL me = myVoice && [v isEqual:myVoice];
        NSInteger n = !me && others.count >= 2 && v != [NSNull null] ? (NSInteger)[others indexOfObject:v] + 1 : 0;
        NSMutableDictionary *m = [@{@"start": s[@"start"] ?: @0, @"end": s[@"end"] ?: @0, @"text": s[@"text"] ?: @"",
                                    @"speaker": me ? @"Me" : @"Others"} mutableCopy];
        if (!me) m[@"voice"] = @(n);
        [out addObject:m];
    }
    [out sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        return [a[@"start"] compare:b[@"start"]];
    }];
    return out;
}

NSString *BoloActionChecklist(NSDictionary *summary) {
    NSMutableString *md = [NSMutableString string];
    for (NSDictionary *a in summary[@"action_items"]) {
        NSString *owner = Str(a[@"owner"]);
        [md appendFormat:@"- [%@] %@%@\n", [a[@"done"] boolValue] ? @"x" : @" ", Str(a[@"text"]),
                         owner.length && ![owner isEqualToString:@"Unassigned"] ? [NSString stringWithFormat:@" (%@)", owner] : @""];
    }
    return md;
}

// The whole meeting as one Markdown document: title, when, summary, your notes, and optionally the transcript.
NSString *BoloMeetingMarkdown(NSString *title, NSString *when, NSDictionary *summary, NSString *summaryPlain,
                              NSString *myNotes, NSString *transcript, NSDictionary<NSString *, NSString *> *names) {
    NSMutableString *md = [NSMutableString string];
    [md appendFormat:@"# %@\n\n", title.length ? title : @"Meeting notes"];
    if (when.length) [md appendFormat:@"_%@_\n\n", when];
    NSString *body = summary ? BoloSummaryMarkdown(summary) : (summaryPlain ?: @"");
    // The summary repeats the title as its own heading; keep just one.
    body = RegexReplace(body, @"\\A# [^\\n]*\\n+", @"");
    if (body.length) [md appendString:body];
    if (myNotes.length) [md appendFormat:@"## My notes\n\n%@\n\n", myNotes];
    if (transcript.length) [md appendFormat:@"## Transcript\n\n%@\n", BoloReadableTranscript(transcript, names)];
    return [md stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

// Markdown to plain text for pasting where Markdown shows as symbols.
NSString *BoloMarkdownToPlain(NSString *md) {
    NSString *t = md ?: @"";
    t = RegexReplace(t, @"(?m)^#{1,6}\\s*", @"");
    t = RegexReplace(t, @"(?m)^(\\s*)- \\[[ x]\\] ", @"$1- ");
    t = [t stringByReplacingOccurrencesOfString:@"**" withString:@""];
    t = RegexReplace(t, @"(?m)^_(.*)_$", @"$1");
    return t;
}

NSString *BoloSummaryMarkdown(NSDictionary *s) {
    NSMutableString *md = [NSMutableString string];
    if ([s[@"title"] length]) [md appendFormat:@"# %@\n\n", s[@"title"]];
    if ([s[@"overview"] length]) [md appendFormat:@"%@\n\n", s[@"overview"]];
    for (NSDictionary *sec in s[@"sections"]) {
        [md appendFormat:@"## %@\n\n", sec[@"heading"]];
        AppendBullets(md, sec[@"bullets"], 0);
        [md appendString:@"\n"];
    }
    if ([s[@"decisions"] count]) {
        [md appendString:@"## Decisions\n\n"];
        AppendBullets(md, s[@"decisions"], 0);
        [md appendString:@"\n"];
    }
    for (NSString *kind in @[@"todo", @"inferred"]) {
        NSArray *items = [s[@"action_items"] filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"kind == %@", kind]];
        if (!items.count) continue;
        [md appendFormat:@"## %@\n\n", [kind isEqualToString:@"todo"] ? @"Action items: to do" : @"Action items: inferred"];
        for (NSDictionary *a in items)
            [md appendFormat:@"- [%@] %@ (%@)%@\n", [a[@"done"] boolValue] ? @"x" : @" ", a[@"text"], a[@"owner"],
                             [a[@"at"] length] ? [NSString stringWithFormat:@" (%@)", a[@"at"]] : @""];
        [md appendString:@"\n"];
    }
    return md;
}

NSDictionary *BoloSummaryShape(NSString *transcript) {
    NSUInteger len = transcript.length;
    double secs = 0;
    NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:@"\\[(\\d{1,2}):(\\d{2}):(\\d{2})\\]" options:0 error:nil];
    NSTextCheckingResult *last = [re matchesInString:transcript ?: @"" options:0 range:NSMakeRange(0, len)].lastObject;
    if (last) {
        NSString *(^g)(NSUInteger) = ^(NSUInteger i) { return [transcript substringWithRange:[last rangeAtIndex:i]]; };
        secs = g(1).doubleValue * 3600 + g(2).doubleValue * 60 + g(3).doubleValue;
    }
    // No timestamps: about 900 characters of transcript per minute of talk.
    double minutes = secs > 0 ? secs / 60 : len / 900.0;
    // Longer transcripts also get room for more topics, within a cap.
    NSUInteger byLength = len < 8000 ? 4 : len < 20000 ? 5 : MIN(8, len / 10000 + 1);
    if (minutes < 15)
        return @{@"tier": @"short", @"minutes": @(minutes), @"sectionsMin": @1, @"sectionsMax": @3, @"bulletsMin": @1, @"bulletsMax": @4,
                 @"overview": @"1 to 2 sentences", @"detail": @"This was a short meeting, so keep it a quick recap. Use children only when a point would be unclear without them."};
    if (minutes < 45)
        return @{@"tier": @"medium", @"minutes": @(minutes), @"sectionsMin": @2, @"sectionsMax": @(MAX(4, byLength)), @"bulletsMin": @2, @"bulletsMax": @6,
                 @"overview": @"2 to 4 sentences", @"detail": @"Use children only for useful detail."};
    return @{@"tier": @"long", @"minutes": @(minutes), @"sectionsMin": @3, @"sectionsMax": @(MIN(8, MAX(6, byLength))), @"bulletsMin": @3, @"bulletsMax": @8,
             @"overview": @"3 to 5 sentences", @"detail": @"This was a long meeting, so capture more of the detail. Use children for the owners, numbers, dates and follow-ups behind a point."};
}

// Folder names are short labels: trimmed, no slashes (they're not paths), at most 40 characters.
static NSString *FolderName(id v) {
    NSString *s = [Str(v) stringByReplacingOccurrencesOfString:@"/" withString:@" "];
    s = [s stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@" \t\n\"'."]];
    return s.length > 40 ? [s substringToIndex:40] : s;
}

NSArray<NSString *> *BoloMeetingFolders(NSString *notesFolder) {
    NSMutableSet *set = [NSMutableSet set];
    for (NSString *name in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:notesFolder error:nil]) {
        NSString *f = BoloMeetingInfo([notesFolder stringByAppendingPathComponent:name])[@"folder"];
        if ([f isKindOfClass:[NSString class]] && f.length) [set addObject:f];
    }
    return [set.allObjects sortedArrayUsingSelector:@selector(localizedCaseInsensitiveCompare:)];
}

static NSString *FolderListForPrompt(NSArray<NSString *> *folders) {
    if (!folders.count) return @"(none yet)";
    NSMutableArray *q = [NSMutableArray array];
    for (NSString *f in folders) [q addObject:[NSString stringWithFormat:@"\"%@\"", f]];
    return [q componentsJoinedByString:@", "];
}

NSDictionary *BoloSummarizeStructured(BoloConfig *cfg, NSString *transcript, NSArray<NSString *> *folders, NSString **errorOut) {
    NSDictionary *shape = BoloSummaryShape(transcript);
    NSString *prompt = [NSString stringWithFormat:
        @"The meeting transcript arrives on standard input. Each paragraph starts with [HH:MM:SS] and a speaker: 'Me' is the "
        @"person who recorded it, 'Others' is everyone else ('Others 1', 'Others 2' and so on are different people, told apart by voice; "
        @"use those labels as owners when no name is said). It may mix Hindi, English and Hinglish.\n"
        @"Write meeting notes in English and reply with ONE JSON object only (no prose, no code fences):\n"
        @"{\"title\": \"short meeting title, max 8 words\",\n"
        @" \"overview\": \"%@ on what the meeting was about and where it landed\",\n"
        @" \"sections\": [{\"heading\": \"topic\", \"bullets\": [{\"text\": \"key point\", \"at\": \"HH:MM:SS\", \"children\": [{\"text\": \"supporting detail\", \"at\": \"HH:MM:SS\"}]}]}],\n"
        @" \"decisions\": [{\"text\": \"decision made\", \"at\": \"HH:MM:SS\"}],\n"
        @" \"action_items\": [{\"text\": \"task, starting with a verb\", \"owner\": \"Me, a name, or Unassigned\", \"kind\": \"todo or inferred\", \"at\": \"HH:MM:SS\", "
        @"\"due\": \"the deadline in the words used, e.g. by Thursday, or empty\", \"due_date\": \"YYYY-MM-DD, or empty\", "
        @"\"topic\": \"the heading of the section this belongs to\"}],\n"
        @" \"folder\": \"the client, project or team this meeting belongs to\"}\n"
        @"Rules: %@ to %@ sections, grouped by topic in the order they came up. %@ to %@ bullets per section. %@ "
        @"For action items: fill due only when a deadline or date was actually said, and due_date only when that date can be worked out "
        @"from the meeting date at the top of the transcript; never guess one. topic must be one of your section headings, spelled the same. "
        @"For \"folder\": the user's folders are %@. Use one of them, spelled exactly, if the meeting clearly belongs there. "
        @"If none fits but the transcript clearly names one client, project or team, give a new name of 1 to 3 words. Otherwise use \"\". "
        @"\"at\" is the [HH:MM:SS] of the paragraph the point comes from, copied exactly. "
        @"\"todo\" means someone explicitly took on or was given the task; \"inferred\" means a follow-up the conversation implies but nobody claimed. "
        @"Use only what the transcript says; never invent names, numbers or dates. Keep bullets short and plain. Do not use em dashes. "
        @"Use empty lists when there is nothing to report.%@", shape[@"overview"], shape[@"sectionsMin"], shape[@"sectionsMax"],
        shape[@"bulletsMin"], shape[@"bulletsMax"], shape[@"detail"], FolderListForPrompt(folders ?: @[]), BoloHumanStyle()];
    NSString *err = nil;
    for (int attempt = 0; attempt < 2; attempt++) {
        NSString *reply = AskClaude(cfg, cfg.claudeModel, prompt, transcript, 600, &err);
        if (!reply) break;
        NSDictionary *parsed = BoloParseSummaryJSON(reply);
        if (parsed) return parsed;
        err = @"Claude's reply wasn't in the expected format";
    }
    if (errorOut) *errorOut = err;
    return nil;
}

#pragma mark - Organise into folders

NSArray<NSDictionary *> *BoloParseFolderPlan(NSString *reply, NSArray<NSDictionary *> *meetings) {
    NSRange open = [reply ?: @"" rangeOfString:@"{"], close = [reply ?: @"" rangeOfString:@"}" options:NSBackwardsSearch];
    if (open.location == NSNotFound || close.location == NSNotFound || close.location < open.location) return nil;
    id json = [NSJSONSerialization JSONObjectWithData:[[reply substringWithRange:NSMakeRange(open.location, close.location - open.location + 1)]
                                                          dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
    if (![json isKindOfClass:[NSDictionary class]] || ![json[@"assignments"] isKindOfClass:[NSArray class]]) return nil;
    NSMutableArray *out = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    for (id a in json[@"assignments"]) {
        if (![a isKindOfClass:[NSDictionary class]]) continue;
        NSInteger i = [a[@"meeting"] respondsToSelector:@selector(integerValue)] ? [a[@"meeting"] integerValue] : -1;
        NSString *folder = BoloHumanizeText(FolderName(a[@"folder"]));
        if (i < 1 || i > (NSInteger)meetings.count || !folder.length || [seen containsObject:@(i)]) continue;
        [seen addObject:@(i)];
        NSDictionary *m = meetings[(NSUInteger)i - 1];
        [out addObject:@{@"dir": m[@"dir"] ?: @"", @"title": m[@"title"] ?: @"", @"folder": folder}];
    }
    return out;
}

NSArray<NSDictionary *> *BoloOrganiseMeetings(BoloConfig *cfg, NSArray<NSDictionary *> *meetings, NSArray<NSString *> *folders, NSString **errorOut) {
    if (!meetings.count) { if (errorOut) *errorOut = @"Every meeting is already in a folder."; return nil; }
    NSMutableString *list = [NSMutableString string];
    NSDateFormatter *f = [NSDateFormatter new]; f.dateFormat = @"d MMM yyyy";
    [meetings enumerateObjectsUsingBlock:^(NSDictionary *m, NSUInteger i, BOOL *stop) {
        NSString *when = [m[@"date"] isKindOfClass:[NSDate class]] ? [f stringFromDate:m[@"date"]] : @"";
        [list appendFormat:@"=== MEETING %lu (%@)\nTitle: %@\n%@\n\n", (unsigned long)i + 1, when, m[@"title"] ?: @"", Str(m[@"overview"])];
    }];
    NSString *prompt = [NSString stringWithFormat:
        @"The user's meeting notes arrive on standard input, each starting with '=== MEETING n'. Sort them into folders by client, "
        @"project or team. The user's existing folders are %@; reuse them, spelled exactly, wherever they fit. "
        @"Make a new folder only when at least two meetings share a client, project or team that no existing folder covers, "
        @"and name it in 1 to 3 words. Leave a meeting out when its notes don't make the folder clear: a wrong folder is worse than none. "
        @"Reply with ONE JSON object only (no prose, no code fences): {\"assignments\": [{\"meeting\": n, \"folder\": \"name\"}]}. "
        @"Use only what the notes say; never invent client or project names.", FolderListForPrompt(folders ?: @[])];
    NSString *err = nil;
    for (int attempt = 0; attempt < 2; attempt++) {
        NSString *reply = AskClaude(cfg, cfg.claudeModel, prompt, list, 300, &err);
        if (!reply) break;
        NSArray *plan = BoloParseFolderPlan(reply, meetings);
        if (plan) return plan;
        err = @"Claude's reply wasn't in the expected format";
    }
    if (errorOut) *errorOut = err;
    return nil;
}

#pragma mark - Ask across meetings

static NSSet<NSString *> *Stopwords(void) {
    static NSSet *s;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        s = [NSSet setWithArray:@[@"the", @"and", @"for", @"was", @"were", @"what", @"when", @"who", @"why", @"how", @"did", @"does",
                                  @"with", @"this", @"that", @"from", @"have", @"has", @"had", @"about", @"which", @"there", @"their",
                                  @"they", @"them", @"are", @"you", @"your", @"our", @"all", @"any", @"can", @"could", @"would", @"should",
                                  @"tell", @"say", @"said", @"meeting", @"meetings", @"call", @"calls", @"discuss", @"discussed", @"into",
                                  @"over", @"last", @"week", @"today", @"yesterday", @"anything", @"something", @"give", @"list", @"mention", @"mentioned"]];
    });
    return s;
}

static NSArray<NSString *> *QueryTerms(NSString *q) {
    NSMutableArray *terms = [NSMutableArray array];
    for (NSString *w in [q.lowercaseString componentsSeparatedByCharactersInSet:[[NSCharacterSet alphanumericCharacterSet] invertedSet]])
        if (w.length >= 3 && ![Stopwords() containsObject:w] && ![terms containsObject:w]) [terms addObject:w];
    return terms;
}

static NSUInteger CountOccurrences(NSString *haystack, NSString *needle) {
    NSUInteger n = 0;
    NSRange r = NSMakeRange(0, haystack.length);
    while (YES) {
        NSRange f = [haystack rangeOfString:needle options:NSCaseInsensitiveSearch range:r];
        if (f.location == NSNotFound) break;
        n++;
        r = NSMakeRange(NSMaxRange(f), haystack.length - NSMaxRange(f));
    }
    return n;
}

NSString *BoloMeetingContext(NSArray<NSDictionary *> *meetings, NSString *question, NSArray<NSDictionary *> **usedOut) {
    NSArray *terms = QueryTerms(question);
    NSMutableArray *scored = [NSMutableArray array];
    for (NSDictionary *m in meetings) {
        NSString *t = [NSString stringWithContentsOfFile:[m[@"dir"] stringByAppendingPathComponent:@"transcript.md"] encoding:NSUTF8StringEncoding error:nil] ?: @"";
        NSString *s = [NSString stringWithContentsOfFile:[m[@"dir"] stringByAppendingPathComponent:@"summary.md"] encoding:NSUTF8StringEncoding error:nil] ?: @"";
        NSString *mine = BoloMyNotesInDir(m[@"dir"]);
        if (mine.length) s = [s stringByAppendingFormat:@"\n\n## My own notes\n\n%@\n", mine];
        if (!t.length && !s.length) continue;
        double score = 0;
        for (NSString *term in terms) score += 3.0 * CountOccurrences(s, term) + CountOccurrences(t, term) + 2.0 * CountOccurrences(m[@"title"] ?: @"", term);
        [scored addObject:@{@"m": m, @"t": t, @"s": s, @"score": @(score)}];
    }
    // Best matches first; with no keyword hits ("what did I do this week?"), fall back to the most recent meetings.
    BOOL anyHit = NO;
    for (NSDictionary *x in scored) if ([x[@"score"] doubleValue] > 0) anyHit = YES;
    [scored sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        if (anyHit && [a[@"score"] doubleValue] != [b[@"score"] doubleValue]) return [b[@"score"] compare:a[@"score"]];
        return [b[@"m"][@"date"] compare:a[@"m"][@"date"]];
    }];
    NSMutableArray *used = [NSMutableArray array];
    NSMutableString *ctx = [NSMutableString string];
    NSDateFormatter *f = [NSDateFormatter new];
    f.dateFormat = @"EEEE d MMMM yyyy, h:mm a";
    NSUInteger budget = 60000;
    for (NSDictionary *x in scored) {
        if (used.count >= 6 || ctx.length >= budget) break;
        if (anyHit && [x[@"score"] doubleValue] == 0) break;
        NSDictionary *m = x[@"m"];
        NSMutableString *block = [NSMutableString stringWithFormat:@"=== MEETING %lu: %@ (%@)\n", (unsigned long)used.count + 1, m[@"title"], [f stringFromDate:m[@"date"]]];
        if ([x[@"s"] length]) [block appendFormat:@"--- Summary\n%@\n", [x[@"s"] length] > 6000 ? [x[@"s"] substringToIndex:6000] : x[@"s"]];
        NSString *t = x[@"t"];
        if (t.length <= 12000) {
            [block appendFormat:@"--- Transcript\n%@\n", t];
        } else {
            // Long transcript: keep only the paragraphs that mention the question's words, with a neighbour each side.
            NSArray *paras = [t componentsSeparatedByString:@"\n\n"];
            NSMutableIndexSet *keep = [NSMutableIndexSet indexSet];
            for (NSUInteger i = 0; i < paras.count; i++)
                for (NSString *term in terms)
                    if ([paras[i] rangeOfString:term options:NSCaseInsensitiveSearch].location != NSNotFound) {
                        [keep addIndexesInRange:NSMakeRange(i > 0 ? i - 1 : 0, MIN(3, paras.count - (i > 0 ? i - 1 : 0)))];
                        break;
                    }
            NSMutableString *ex = [NSMutableString string];
            [keep enumerateIndexesUsingBlock:^(NSUInteger i, BOOL *stop) {
                if (ex.length > 12000) { *stop = YES; return; }
                [ex appendFormat:@"%@\n\n", paras[i]];
            }];
            if (!ex.length) [ex appendString:[t substringToIndex:MIN(t.length, (NSUInteger)6000)]];
            [block appendFormat:@"--- Transcript excerpts\n%@\n", ex];
        }
        [ctx appendString:block];
        [used addObject:m];
    }
    if (usedOut) *usedOut = used;
    return ctx;
}

#pragma mark - Recap email

NSDictionary *BoloParseRecap(NSString *reply) {
    NSRange open = [reply rangeOfString:@"{"], close = [reply rangeOfString:@"}" options:NSBackwardsSearch];
    if (open.location == NSNotFound || close.location == NSNotFound || close.location <= open.location) return nil;
    id json = [NSJSONSerialization JSONObjectWithData:[[reply substringWithRange:NSMakeRange(open.location, close.location - open.location + 1)]
                                                       dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
    if (![json isKindOfClass:[NSDictionary class]]) return nil;
    NSCharacterSet *ws = NSCharacterSet.whitespaceAndNewlineCharacterSet;
    NSString *subject = [BoloHumanizeText(Str(json[@"subject"])) stringByTrimmingCharactersInSet:ws];
    NSString *body = [BoloHumanizeText(Str(json[@"body"])) stringByTrimmingCharactersInSet:ws];
    if (!subject.length || !body.length) return nil;
    return @{@"subject": subject, @"body": body};
}

NSDictionary *BoloWriteRecap(BoloConfig *cfg, NSDictionary *summary, NSString *transcript, NSString **errorOut) {
    NSMutableString *notes = [NSMutableString string];
    if ([summary[@"overview"] length]) [notes appendFormat:@"Summary: %@\n\n", summary[@"overview"]];
    if ([summary[@"decisions"] count]) {
        [notes appendString:@"Decisions:\n"];
        for (NSDictionary *d in summary[@"decisions"]) [notes appendFormat:@"- %@\n", d[@"text"]];
        [notes appendString:@"\n"];
    }
    if ([summary[@"action_items"] count]) [notes appendFormat:@"Action items:\n%@\n\n", BoloActionChecklist(summary)];
    // A very long transcript is cut at the end: the notes above already carry the whole meeting.
    NSString *t = transcript.length > 90000 ? [transcript substringToIndex:90000] : (transcript ?: @"");
    if (!notes.length && !t.length) { if (errorOut) *errorOut = @"This meeting has no notes or transcript yet."; return nil; }
    NSString *me = cfg.userName.length ? [NSString stringWithFormat:@" The user is called %@.", cfg.userName] : @"";
    NSString *prompt = [NSString stringWithFormat:
        @"You write the follow-up email the user sends to the other people after a meeting.%@ 'Me' in the transcript is the user. "
        @"The notes (summary, decisions, action items) and then the transcript arrive on standard input.\n"
        @"Reply with ONE JSON object only (no prose, no code fences): {\"subject\": \"...\", \"body\": \"...\"}\n"
        @"Write as the user, in first person, to the people on the other side. The subject names the topic in under eight words. "
        @"The body is plain text, no markdown, under 150 words: a short greeting, two to four lines on what was agreed, "
        @"what the user promised (with a date only where one was said), what the user needs from them, then a sign-off with the user's first name. "
        @"Use a short list only when there are three or more separate promises.\n"
        @"State only what was said in the meeting. Never promise anything the user did not promise, and never add dates, prices or names "
        @"that are not in the notes or transcript. Leave out small talk and anything private or sensitive.%@",
        me, BoloHumanStyle()];
    NSString *input = [NSString stringWithFormat:@"%@=== TRANSCRIPT ===\n%@", notes, t];
    NSString *err = nil;
    NSString *reply = AskClaude(cfg, cfg.claudeModel, prompt, input, 300, &err);
    if (!reply) { if (errorOut) *errorOut = err; return nil; }
    NSDictionary *out = BoloParseRecap(reply);
    if (!out && errorOut) *errorOut = @"The recap came back in a shape Bolo could not read. Try again.";
    return out;
}

NSDictionary *BoloAskMeetings(BoloConfig *cfg, NSString *question, NSArray<NSDictionary *> *meetings, NSString **errorOut) {
    NSArray *used = nil;
    NSString *ctx = BoloMeetingContext(meetings, question, &used);
    if (!used.count) { if (errorOut) *errorOut = @"There are no meeting transcripts to search yet."; return nil; }
    NSString *prompt = [NSString stringWithFormat:
        @"You answer questions about the user's own meetings. Meeting notes and transcripts arrive on standard input, "
        @"each starting with '=== MEETING n'. 'Me' is the user. Question: %@\n"
        @"Reply with ONE JSON object only (no prose, no code fences):\n"
        @"{\"answer\": \"a direct, plain-English answer in short paragraphs or bullets\", "
        @"\"sources\": [{\"meeting\": n, \"at\": \"HH:MM:SS\", \"quote\": \"short supporting quote, max 20 words\"}]}\n"
        @"Use only what the meetings say. If they don't answer it, say so plainly. Never invent names, numbers or dates. "
        @"Give 1 to 5 sources, each pointing at the [HH:MM:SS] paragraph it came from.%@", question, BoloHumanStyle()];
    NSString *err = nil;
    NSString *reply = AskClaude(cfg, cfg.claudeModel, prompt, ctx, 300, &err);
    if (!reply) { if (errorOut) *errorOut = err; return nil; }
    NSRange open = [reply rangeOfString:@"{"], close = [reply rangeOfString:@"}" options:NSBackwardsSearch];
    NSDictionary *json = nil;
    if (open.location != NSNotFound && close.location != NSNotFound && close.location > open.location)
        json = [NSJSONSerialization JSONObjectWithData:[[reply substringWithRange:NSMakeRange(open.location, close.location - open.location + 1)]
                                                        dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
    if (![json isKindOfClass:[NSDictionary class]] || !Str(json[@"answer"]).length)
        return @{@"answer": BoloHumanizeText(reply), @"sources": @[]};   // still useful as plain text
    NSMutableArray *sources = [NSMutableArray array];
    for (id s in ([json[@"sources"] isKindOfClass:[NSArray class]] ? json[@"sources"] : @[])) {
        if (![s isKindOfClass:[NSDictionary class]]) continue;
        NSInteger n = [s[@"meeting"] integerValue];
        if (n < 1 || n > (NSInteger)used.count) continue;
        NSDictionary *m = used[(NSUInteger)n - 1];
        [sources addObject:@{@"dir": m[@"dir"], @"title": m[@"title"], @"date": m[@"date"], @"at": Stamp(s[@"at"]), @"quote": Str(s[@"quote"])}];
    }
    return @{@"answer": BoloHumanizeText(Str(json[@"answer"])), @"sources": sources};
}

#pragma mark - Meeting apps

NSString *BoloMeetingAppName(NSString *bundleId, BOOL *isBrowser) {
    static NSArray<NSArray<NSString *> *> *apps, *browsers;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        apps = @[@[@"us.zoom", @"Zoom"], @[@"com.microsoft.teams", @"Microsoft Teams"],
                 @[@"com.apple.FaceTime", @"FaceTime"], @[@"com.apple.avconferenced", @"FaceTime"],
                 @[@"net.whatsapp", @"WhatsApp"], @[@"desktop.WhatsApp", @"WhatsApp"],
                 @[@"com.tinyspeck.slackmacgap", @"Slack"], @[@"com.hnc.Discord", @"Discord"],
                 @[@"Cisco-Systems.Spark", @"Webex"], @[@"com.cisco.webex", @"Webex"],
                 @[@"com.skype", @"Skype"], @[@"com.apple.TelephonyUtilities", @"Phone call"]];
        browsers = @[@[@"com.google.Chrome", @"Google Chrome"], @[@"company.thebrowser", @"Arc"],
                     @[@"com.apple.Safari", @"Safari"], @[@"com.apple.WebKit", @"Safari"],
                     @[@"com.brave.Browser", @"Brave"], @[@"com.microsoft.edgemac", @"Microsoft Edge"],
                     @[@"org.mozilla.firefox", @"Firefox"], @[@"ai.perplexity.comet", @"Comet"],
                     @[@"com.vivaldi", @"Vivaldi"], @[@"com.operasoftware", @"Opera"]];
    });
    if (isBrowser) *isBrowser = NO;
    for (NSArray *a in apps) if ([bundleId hasPrefix:a[0]]) return a[1];
    for (NSArray *b in browsers) if ([bundleId hasPrefix:b[0]]) { if (isBrowser) *isBrowser = YES; return b[1]; }
    return nil;
}

#pragma mark - Live transcription

BOOL BoloHasSpeech(const float *samples, NSUInteger count, int sampleRate) {
    NSUInteger frame = (NSUInteger)sampleRate / 50;
    if (!samples || count < frame) return NO;
    for (NSUInteger i = 0; i + frame <= count; i += frame)
        if (BoloRMS(samples + i, frame) >= 0.0056f) return YES;
    return NO;
}

static NSString *ServerPidPath(void) { return [[BoloConfig supportDir] stringByAppendingPathComponent:@"whisper-server.pid"]; }

@implementation BoloWhisperServer {
    BoloConfig *_cfg;
    NSTask *_task;
    int _port;
    BOOL _ready, _warm;
    NSObject *_lock;
}

- (instancetype)initWithConfig:(BoloConfig *)cfg {
    if ((self = [super init])) { _cfg = cfg; _lock = [NSObject new]; }
    return self;
}

- (BOOL)running { @synchronized (_lock) { return _task.isRunning; } }

+ (void)stopLeftoverServer {
    NSString *pid = [NSString stringWithContentsOfFile:ServerPidPath() encoding:NSUTF8StringEncoding error:nil];
    if (pid.intValue > 0) {
        // Only stop it if that process really is a whisper-server, not something that reused the number.
        NSString *out = nil;
        BoloRun(@"/bin/ps", @[@"-p", pid, @"-o", @"comm="], nil, nil, 5, &out, nil);
        if ([out containsString:@"whisper-server"]) kill(pid.intValue, SIGTERM);
    }
    [[NSFileManager defaultManager] removeItemAtPath:ServerPidPath() error:nil];
}

- (void)startIfNeeded {
    @synchronized (_lock) {
        if (_task.isRunning) return;
        _ready = NO;
        NSString *bin = [_cfg expand:_cfg.whisperServer];
        if (![[NSFileManager defaultManager] isExecutableFileAtPath:bin]) return;
        _port = 18200 + (int)arc4random_uniform(700);
        NSTask *t = [NSTask new];
        t.executableURL = [NSURL fileURLWithPath:bin];
        // Listens on this Mac only (127.0.0.1); nothing is reachable from the network.
        t.arguments = @[@"-m", [_cfg expand:_cfg.model], @"--host", @"127.0.0.1", @"--port", [NSString stringWithFormat:@"%d", _port],
                        @"-t", [NSString stringWithFormat:@"%d", _cfg.threads], @"-sns"];   // -sns: no words for breaths and clicks
        t.standardOutput = [NSFileHandle fileHandleWithNullDevice];
        t.standardError = [NSFileHandle fileHandleWithNullDevice];
        if (![t launchAndReturnError:nil]) return;
        _task = t;
        [[NSString stringWithFormat:@"%d", t.processIdentifier] writeToFile:ServerPidPath() atomically:YES encoding:NSUTF8StringEncoding error:nil];
    }
}

- (NSURL *)url:(NSString *)path { return [NSURL URLWithString:[NSString stringWithFormat:@"http://127.0.0.1:%d%@", _port, path]]; }

- (BOOL)waitUntilReady:(double)timeoutSec {
    NSDate *until = [NSDate dateWithTimeIntervalSinceNow:timeoutSec];
    while ([until timeIntervalSinceNow] > 0) {
        NSTask *t; @synchronized (_lock) { t = _task; if (_ready && t.isRunning) return YES; }
        if (!t.isRunning) return NO;
        NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:[self url:@"/"]];
        req.timeoutInterval = 0.5;
        __block BOOL ok = NO;
        dispatch_semaphore_t sem = dispatch_semaphore_create(0);
        [[[NSURLSession sharedSession] dataTaskWithRequest:req completionHandler:^(NSData *d, NSURLResponse *r, NSError *e) {
            ok = r != nil && e == nil; dispatch_semaphore_signal(sem);
        }] resume];
        dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1 * NSEC_PER_SEC)));
        if (ok) { @synchronized (_lock) { _ready = YES; } return YES; }
        [NSThread sleepForTimeInterval:0.05];
    }
    return NO;
}

static void AddField(NSMutableData *body, NSString *boundary, NSString *name, NSString *value) {
    [body appendData:[[NSString stringWithFormat:@"--%@\r\nContent-Disposition: form-data; name=\"%@\"\r\n\r\n%@\r\n", boundary, name, value]
                      dataUsingEncoding:NSUTF8StringEncoding]];
}

- (NSString *)transcribeWav:(NSString *)path language:(NSString *)language prompt:(NSString *)prompt audioCtx:(int)audioCtx error:(NSString **)errorOut {
    NSData *wav = [NSData dataWithContentsOfFile:path];
    if (!wav) { if (errorOut) *errorOut = @"no audio file"; return nil; }
    NSString *boundary = [NSString stringWithFormat:@"bolo-%@", NSUUID.UUID.UUIDString];
    NSMutableData *body = [NSMutableData data];
    [body appendData:[[NSString stringWithFormat:@"--%@\r\nContent-Disposition: form-data; name=\"file\"; filename=\"clip.wav\"\r\nContent-Type: audio/wav\r\n\r\n", boundary]
                      dataUsingEncoding:NSUTF8StringEncoding]];
    [body appendData:wav];
    [body appendData:[@"\r\n" dataUsingEncoding:NSUTF8StringEncoding]];
    AddField(body, boundary, @"language", BoloWhisperLanguage(language));
    AddField(body, boundary, @"response_format", @"text");
    AddField(body, boundary, @"audio_ctx", [NSString stringWithFormat:@"%d", audioCtx]);
    if (prompt.length) AddField(body, boundary, @"prompt", prompt);
    [body appendData:[[NSString stringWithFormat:@"--%@--\r\n", boundary] dataUsingEncoding:NSUTF8StringEncoding]];
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:[self url:@"/inference"]];
    req.HTTPMethod = @"POST";
    req.HTTPBody = body;
    req.timeoutInterval = 60;
    [req setValue:[@"multipart/form-data; boundary=" stringByAppendingString:boundary] forHTTPHeaderField:@"Content-Type"];
    __block NSString *text = nil, *err = nil;
    dispatch_semaphore_t sem = dispatch_semaphore_create(0);
    [[[NSURLSession sharedSession] dataTaskWithRequest:req completionHandler:^(NSData *d, NSURLResponse *r, NSError *e) {
        NSInteger status = [(NSHTTPURLResponse *)r statusCode];
        if (e || status != 200 || !d) err = e.localizedDescription ?: [NSString stringWithFormat:@"server answered %ld", (long)status];
        else text = [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding];
        dispatch_semaphore_signal(sem);
    }] resume];
    dispatch_semaphore_wait(sem, DISPATCH_TIME_FOREVER);
    if (!text) { if (errorOut) *errorOut = err ?: @"no answer"; return nil; }
    NSMutableArray *kept = [NSMutableArray array];
    for (NSString *l in [text componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]]) {
        NSString *t = [l stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        if (t.length) [kept addObject:t];
    }
    return [kept componentsJoinedByString:@" "];
}

// The first job after loading pays for setting up the GPU. Doing that on a second of silence
// while you are still talking keeps it out of the wait after you let go.
- (void)warmUpWithLanguage:(NSString *)language {
    @synchronized (_lock) { if (_warm) return; }
    if (![self waitUntilReady:6]) return;
    NSString *wav = [NSTemporaryDirectory() stringByAppendingPathComponent:@"bolo-warmup.wav"];
    float quiet[16000] = {0};
    BoloWriteWav(wav, quiet, 16000, 16000);
    BOOL autoLang = [language isEqualToString:@"auto"];
    [self transcribeWav:wav language:language prompt:@"" audioCtx:autoLang ? 0 : 768 error:nil];
    [[NSFileManager defaultManager] removeItemAtPath:wav error:nil];
    @synchronized (_lock) { _warm = YES; }
}

- (void)stop {
    @synchronized (_lock) {
        if (_task.isRunning) [_task terminate];
        _task = nil;
        _ready = NO;
        _warm = NO;
    }
    [[NSFileManager defaultManager] removeItemAtPath:ServerPidPath() error:nil];
}

- (void)dealloc { [self stop]; }

@end

@implementation BoloLiveChunker {
    int _sr;
    NSUInteger _frame, _total, _speech, _quiet, _sinceCut;
    double _minSpeech;
    float *_pending;      // part of a 20 ms frame carried over to the next feed
    NSUInteger _pendingCount;
}

- (instancetype)initWithSampleRate:(int)sampleRate minSpeechSec:(double)minSpeech {
    if ((self = [super init])) {
        _sr = sampleRate; _frame = (NSUInteger)sampleRate / 50; _minSpeech = minSpeech;
        _pending = calloc(_frame, sizeof(float));
    }
    return self;
}

- (void)dealloc { free(_pending); }

- (NSInteger)feed:(const float *)samples count:(NSUInteger)count {
    NSInteger cut = -1;
    NSUInteger i = 0;
    while (i < count) {
        NSUInteger take = MIN(_frame - _pendingCount, count - i);
        memcpy(_pending + _pendingCount, samples + i, take * sizeof(float));
        _pendingCount += take; i += take;
        if (_pendingCount < _frame) break;
        _pendingCount = 0;
        _total += _frame; _sinceCut += _frame;
        if (BoloRMS(_pending, _frame) >= 0.0056f) { _speech += _frame; _quiet = 0; }
        else _quiet += _frame;
        BOOL pause = _quiet >= (NSUInteger)(_sr * 0.4) && _speech >= (NSUInteger)(_sr * _minSpeech);
        // Never let a piece pass 25 s, so it always fits Whisper's 30-second window.
        BOOL tooLong = _sinceCut >= (NSUInteger)(_sr * 25);
        if (pause || tooLong) {
            NSUInteger at = pause ? _total - (NSUInteger)(_sr * 0.2) : _total;   // middle of the pause
            cut = (NSInteger)at;
            _speech = 0; _quiet = 0; _sinceCut = _total - at;
        }
    }
    return cut;
}

@end

@implementation BoloLiveSession {
    BoloConfig *_cfg;
    BoloWhisperServer *_server;
    NSString *_language;
    BoloLiveChunker *_chunker;
    NSMutableData *_audio;
    NSUInteger _lastCut;
    dispatch_queue_t _q;
    NSMutableArray<NSString *> *_texts;
    BOOL _failed, _cancelled, _finishing;
    NSUInteger _chunks;
}

- (instancetype)initWithConfig:(BoloConfig *)cfg server:(BoloWhisperServer *)server language:(NSString *)language {
    if ((self = [super init])) {
        _cfg = cfg; _server = server; _language = language;
        _chunker = [[BoloLiveChunker alloc] initWithSampleRate:16000 minSpeechSec:4.0];
        _audio = [NSMutableData data];
        _texts = [NSMutableArray array];
        _q = dispatch_queue_create("bolo.live", DISPATCH_QUEUE_SERIAL);
        BoloWhisperServer *srv = server;
        NSString *lang = language;
        dispatch_async(_q, ^{ [srv warmUpWithLanguage:lang]; });
    }
    return self;
}

- (void)appendSamples:(const float *)samples count:(NSUInteger)count {
    NSUInteger from = 0, to = 0;
    @synchronized (_audio) {
        if (_finishing || _cancelled) return;
        [_audio appendBytes:samples length:count * sizeof(float)];
        NSInteger cut = [_chunker feed:samples count:count];
        if (cut > (NSInteger)_lastCut) { from = _lastCut; to = (NSUInteger)cut; _lastCut = to; }
    }
    if (to > from) dispatch_async(_q, ^{ [self transcribeFrom:from to:to tail:NO]; });
}

// Only your word list, never the previous piece's text: given that, Whisper copied it back on short or
// mumbled pieces ("I have not given any credits. I have not given any credits.").
- (NSString *)promptWithContext {
    return BoloWhisperPrompt(_language, BoloPromptWords(_cfg));
}

- (void)transcribeFrom:(NSUInteger)from to:(NSUInteger)to tail:(BOOL)tail {
    if (_failed || _cancelled) return;
    NSData *piece;
    @synchronized (_audio) {
        NSUInteger total = _audio.length / sizeof(float);
        to = MIN(to, total);
        if (to <= from) return;
        piece = [_audio subdataWithRange:NSMakeRange(from * sizeof(float), (to - from) * sizeof(float))];
    }
    const float *s = piece.bytes;
    NSUInteger n = piece.length / sizeof(float);
    // A leftover with no speech in it is where Whisper invents words; skip it.
    if (!BoloHasSpeech(s, n, 16000)) return;
    NSRange speech = BoloSpeechRange(s, n, 16000);
    NSString *wav = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"bolo-live-%@.wav", NSUUID.UUID.UUIDString]];
    BoloWriteWav(wav, s + speech.location, speech.length, 16000);
    if (![_server waitUntilReady:6]) { _failed = YES; [[NSFileManager defaultManager] removeItemAtPath:wav error:nil]; return; }
    BOOL autoLang = [_language isEqualToString:@"auto"];
    int ctx = autoLang ? 0 : BoloAudioWindow(speech.length / 16000.0);
    if (ctx >= 1500) ctx = 0;
    NSString *err = nil;
    NSString *prompt = [self promptWithContext];
    NSString *raw = [_server transcribeWav:wav language:_language prompt:prompt audioCtx:ctx error:&err];
    if (raw && ctx && LooksOff(raw, _language)) raw = [_server transcribeWav:wav language:_language prompt:prompt audioCtx:0 error:&err];
    if (getenv("BOLO_LIVE_DEBUG")) [[NSFileManager defaultManager] copyItemAtPath:wav toPath:[NSTemporaryDirectory() stringByAppendingPathComponent:
        [NSString stringWithFormat:@"bolo-piece-%lu.wav", (unsigned long)_chunks]] error:nil];
    if (getenv("BOLO_LIVE_DEBUG")) fprintf(stderr, "   [piece %lu: %.2f-%.2f s, window %d] %s\n", (unsigned long)_chunks,
                                            from / 16000.0, (from + n) / 16000.0, ctx, (raw ?: err ?: @"").UTF8String);
    [[NSFileManager defaultManager] removeItemAtPath:wav error:nil];
    if (!raw) { _failed = YES; return; }
    _chunks++;
    if (raw.length) [_texts addObject:raw];
}

- (void)finishWithCompletion:(void (^)(NSString *, NSString *, NSDictionary *))done {
    double t0 = NSProcessInfo.processInfo.systemUptime;
    NSUInteger from;
    @synchronized (_audio) { _finishing = YES; from = _lastCut; }
    dispatch_async(_q, ^{
        [self transcribeFrom:from to:NSUIntegerMax tail:YES];
        NSString *text = nil, *error = nil;
        BOOL live = !self->_failed;
        if (live) {
            text = BoloTrimDictationTail(BoloPostProcess([self->_texts componentsJoinedByString:@" "], self->_language, self->_cfg));
        } else {
            // Something went wrong with the live route: transcribe the whole recording the old way.
            NSData *all;
            @synchronized (self->_audio) { all = [self->_audio copy]; }
            const float *s = all.bytes;
            NSUInteger n = all.length / sizeof(float);
            NSRange speech = BoloSpeechRange(s, n, 16000);
            NSString *wav = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"bolo-%@.wav", NSUUID.UUID.UUIDString]];
            BoloWriteWav(wav, s + speech.location, speech.length, 16000);
            text = BoloTranscribeFile(self->_cfg, wav, self->_language, &error);
            [[NSFileManager defaultManager] removeItemAtPath:wav error:nil];
        }
        NSDictionary *stats = @{@"chunks": @(self->_chunks), @"waitMs": @((NSProcessInfo.processInfo.systemUptime - t0) * 1000), @"live": @(live)};
        dispatch_async(dispatch_get_main_queue(), ^{ if (!self->_cancelled) done(text, error, stats); });
    });
}

- (void)cancel {
    @synchronized (_audio) { _cancelled = YES; }
}

@end

#pragma mark - Meetings, transcribed like dictation

static NSData *ReadWavFloatsAt(NSString *path);

NSUInteger BoloSilentRun(const float *samples, NSUInteger count, NSUInteger run) {
    // Below one step of 16-bit audio, so rounding in the sample-rate converter can't hide a blank mic.
    for (NSUInteger i = 0; i < count; i++) run = fabsf(samples[i]) < 1e-5f ? run + 1 : 0;
    return run;
}

NSArray<NSArray<NSNumber *> *> *BoloMeetingPieces(const float *s, NSUInteger n, int sr) {
    NSUInteger frame = (NSUInteger)sr / 50, speech = 0, quiet = 0, start = 0, total = 0;
    NSMutableArray *out = [NSMutableArray array];
    // A piece goes to Whisper only with 0.3 s of real voice (over -40 dBFS). One stray bump over the dictation bar
    // isn't enough: on near-silent test recordings Whisper turned a few clicks into "Hei, I'm a man".
    BOOL (^voiced)(NSUInteger, NSUInteger) = ^BOOL(NSUInteger a, NSUInteger b) {
        NSUInteger loud = 0;
        for (NSUInteger i = a; i + frame <= b; i += frame) if (BoloRMS(s + i, frame) >= 0.01f && ++loud >= 15) return YES;
        return NO;
    };
    void (^emit)(NSUInteger, NSUInteger) = ^(NSUInteger a, NSUInteger b) {
        if (b > a && voiced(a, b)) {
            NSRange r = BoloSpeechRange(s + a, b - a, sr);
            [out addObject:[NSValue valueWithRange:NSMakeRange(a + r.location, r.length)]];
        }
    };
    for (NSUInteger i = 0; i + frame <= n; i += frame) {
        total = i + frame;
        if (BoloRMS(s + i, frame) >= 0.0056f) { speech += frame; quiet = 0; } else quiet += frame;
        // Same cut as dictation (a 0.4 s pause after 4 s of speech), plus any 1 s pause, so a short "yes"
        // isn't glued to whatever you say a minute later and its time stays right.
        BOOL pause = (quiet >= (NSUInteger)(sr * 0.4) && speech >= (NSUInteger)(sr * 4)) || (quiet >= (NSUInteger)sr && speech);
        BOOL tooLong = total - start >= (NSUInteger)(sr * 25);
        if (pause || tooLong) {
            NSUInteger at = pause ? total - MIN(quiet / 2, (NSUInteger)(sr * 0.2)) : total;
            emit(start, at);
            start = at; speech = 0; quiet = 0;
        } else if (!speech && quiet >= (NSUInteger)(sr * 2)) {
            start = total;   // long silence before anyone speaks: skip ahead
            quiet = 0;
        }
    }
    emit(start, n);
    // Pieces of a few seconds left Whisper guessing the language: on a Hinglish WhatsApp call it wrote English
    // translations and Czech. Joining neighbours into pieces of up to 25 s cut wrong words from 73% to 55%.
    // A gap over 5 s still splits, so a short "yes" isn't timed as part of an answer much later.
    NSMutableArray *ranges = [NSMutableArray array];
    NSUInteger maxLen = (NSUInteger)sr * 25, maxGap = (NSUInteger)sr * 5;
    for (NSValue *v in out) {
        NSRange r = v.rangeValue;
        NSArray *last = ranges.lastObject;
        NSUInteger ls = [last[0] unsignedIntegerValue], le = ls + [last[1] unsignedIntegerValue];
        if (last && r.location >= le && r.location - le <= maxGap && NSMaxRange(r) - ls <= maxLen)
            ranges[ranges.count - 1] = @[@(ls), @(NSMaxRange(r) - ls)];
        else
            [ranges addObject:@[@(r.location), @(r.length)]];
    }
    return ranges;
}

// Hears one piece of a meeting (samples s, already cut) and adds its sentences to segs, timed from offsetMs.
// NO if the background Whisper didn't answer.
static BOOL TranscribeMeetingPiece(BoloConfig *cfg, BoloWhisperServer *server, const float *s, NSUInteger a, NSUInteger len,
                                   double offsetMs, NSString *language, NSString *prompt, NSMutableArray *segs) {
    NSString *tmp = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"bolo-meeting-%@.wav", NSUUID.UUID.UUIDString]];
    BoloWriteWav(tmp, s + a, len, 16000);
    // Always the full listening window: the shrunken one that speeds up dictation made a call loop ("Happy May" eight times).
    NSString *err = nil;
    NSString *raw = [server transcribeWav:tmp language:language prompt:prompt audioCtx:0 error:&err];
    [[NSFileManager defaultManager] removeItemAtPath:tmp error:nil];
    if (!raw) return NO;
    {
        NSString *text = BoloPostProcess(raw, language, cfg);
        if (!text.length) return YES;
        if (BoloIsSilencePhrase(text) && BoloVoicedSeconds(s + a, len, 16000) < 0.35) return YES;
        // One line per sentence, as before; times shared out by length, since a piece has no word times.
        NSRegularExpression *sentRe = [NSRegularExpression regularExpressionWithPattern:@"[^.!?।]+[.!?।]*" options:0 error:nil];
        NSMutableArray<NSString *> *sents = [NSMutableArray array];
        for (NSTextCheckingResult *m in [sentRe matchesInString:text options:0 range:NSMakeRange(0, text.length)]) {
            NSString *t = [[text substringWithRange:m.range] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
            if (t.length) [sents addObject:t];
        }
        NSUInteger chars = 0; for (NSString *t in sents) chars += t.length;
        double t0 = offsetMs + a / 16.0, span = len / 16.0, done = 0;
        for (NSString *t in sents) {
            double from = t0 + span * done / MAX(chars, 1);
            done += t.length;
            [segs addObject:@{@"start": @(lround(from)), @"end": @(lround(t0 + span * done / MAX(chars, 1))), @"text": t}];
        }
    }
    return YES;
}

NSArray<NSDictionary *> *BoloTranscribeMeetingAudio(BoloConfig *cfg, BoloWhisperServer *server, NSString *wavPath, NSString *language, NSString **errorOut) {
    NSData *pcm = ReadWavFloatsAt(wavPath);
    if (!pcm.length) { if (errorOut) *errorOut = @"the recording couldn't be read"; return nil; }
    if (!server || ![server waitUntilReady:30]) return BoloTranscribeSegments(cfg, wavPath, language, errorOut);
    const float *s = pcm.bytes;
    NSString *prompt = BoloWhisperPrompt(language, BoloPromptWords(cfg));
    NSMutableArray *segs = [NSMutableArray array];
    for (NSArray *p in BoloMeetingPieces(s, pcm.length / sizeof(float), 16000)) {
        // The background Whisper went away mid-way: do the whole file the slower way instead.
        if (!TranscribeMeetingPiece(cfg, server, s, [p[0] unsignedIntegerValue], [p[1] unsignedIntegerValue], 0, language, prompt, segs))
            return BoloTranscribeSegments(cfg, wavPath, language, errorOut);
    }
    return segs;
}

@implementation BoloMeetingChunker {
    BoloConfig *_cfg;
    BoloWhisperServer *_server;
    NSString *_path, *_language, *_prompt;
    NSUInteger _done;          // samples already heard
    NSMutableArray *_segs;
    BOOL _failed;
}

- (instancetype)initWithConfig:(BoloConfig *)cfg server:(BoloWhisperServer *)server wavPath:(NSString *)wavPath language:(NSString *)language {
    if ((self = [super init])) {
        _cfg = cfg; _server = server; _path = wavPath; _language = language;
        _prompt = BoloWhisperPrompt(language, BoloPromptWords(cfg));
        _segs = [NSMutableArray array];
    }
    return self;
}

- (double)secondsDone { @synchronized (self) { return _done / 16000.0; } }

// The recording from _done to what's on disk now. The header is written only at the end, so the samples start at byte 44.
- (NSData *)tail {
    NSFileHandle *fh = [NSFileHandle fileHandleForReadingAtPath:_path];
    if (!fh) return nil;
    [fh seekToFileOffset:44 + (unsigned long long)_done * 2];
    NSData *raw = [fh readDataToEndOfFile];
    [fh closeFile];
    NSUInteger n = raw.length / 2;
    NSMutableData *out = [NSMutableData dataWithLength:n * sizeof(float)];
    const int16_t *p = raw.bytes;
    float *f = out.mutableBytes;
    for (NSUInteger i = 0; i < n; i++) f[i] = p[i] / 32768.f;
    return out;
}

- (void)hear:(BOOL)final {
    if (_failed || ![_server waitUntilReady:final ? 30 : 1]) { if (final) _failed = YES; return; }
    NSData *pcm = [self tail];
    NSUInteger n = pcm.length / sizeof(float);
    if (!n) return;
    const float *s = pcm.bytes;
    NSArray *pieces = BoloMeetingPieces(s, n, 16000);
    // The last piece may still be going, so it waits for the next round, unless this is the end.
    NSUInteger use = final ? pieces.count : (pieces.count ? pieces.count - 1 : 0), base = _done;
    for (NSUInteger i = 0; i < use; i++) {
        if (!final && self.shouldYield && self.shouldYield()) return;
        NSUInteger a = [pieces[i][0] unsignedIntegerValue], len = [pieces[i][1] unsignedIntegerValue];
        if (!TranscribeMeetingPiece(_cfg, _server, s, a, len, base / 16.0, _language, _prompt, _segs)) { _failed = YES; return; }
        // Next round starts where the following piece starts (or after this one, at the end).
        _done = base + (i + 1 < pieces.count ? [pieces[i + 1][0] unsignedIntegerValue] : a + len);
    }
    // A long quiet stretch has no pieces: skip over it, keeping the last 5 s in case someone is starting to talk.
    if (!final && !pieces.count && n > 16000 * 60) _done = base + n - 16000 * 5;
}

- (void)catchUp { @synchronized (self) { [self hear:NO]; } }

- (NSArray<NSDictionary *> *)finish {
    @synchronized (self) {
        [self hear:YES];
        return _failed ? nil : [_segs copy];
    }
}

@end

BOOL BoloRepairWav(NSString *path, int sampleRate) {
    NSFileHandle *fh = [NSFileHandle fileHandleForUpdatingAtPath:path];
    if (!fh) return NO;
    NSData *head = [fh readDataOfLength:4];
    unsigned long long size = [fh seekToEndOfFile];
    if (size <= 44 || [head isEqualToData:[NSData dataWithBytes:"RIFF" length:4]]) { [fh closeFile]; return NO; }
    uint32_t dataBytes = (uint32_t)((size - 44) & ~1ULL);
    NSMutableData *h = [NSMutableData data];
    [h appendBytes:"RIFF" length:4]; PutLE32(h, 36 + dataBytes);
    [h appendBytes:"WAVEfmt " length:8]; PutLE32(h, 16);
    PutLE16(h, 1); PutLE16(h, 1); PutLE32(h, (uint32_t)sampleRate); PutLE32(h, (uint32_t)sampleRate * 2);
    PutLE16(h, 2); PutLE16(h, 16);
    [h appendBytes:"data" length:4]; PutLE32(h, dataBytes);
    [fh seekToFileOffset:0];
    [fh writeData:h];
    [fh closeFile];
    return YES;
}

#pragma mark - Meeting coach

NSArray<NSArray<NSString *> *> *BoloMeetingTypes(void) {
    return @[@[@"leading", @"Leading", @"You run it: set the agenda, steer, land decisions, close with a recap and owners."],
             @[@"contributing", @"Contributing", @"Make a few points that count, build on what others say, and be clear about what you need."],
             @[@"listening", @"Listening", @"Mostly listen; one or two sharp, well-timed questions."],
             @[@"hosting", @"Hosting a webinar", @"You run it and do most of the talking: a strong open, clear structure, an easy pace for a big audience, a clear close."],
             @[@"webinar", @"Attending a webinar", @"One-way session. Nothing is expected of you out loud beyond a Q&A question."],
             @[@"personal", @"Personal", @"Friends and family: private notes, never coached."]];
}

NSString *BoloMeetingTypeLabel(NSString *type) {
    for (NSArray *t in BoloMeetingTypes()) if ([t[0] isEqualToString:type]) return t[1];
    return @"Contributing";
}

NSArray<NSArray<NSString *> *> *BoloCoachSkills(void) {
    return @[@[@"voice", @"Voice and resonance"], @[@"pace", @"Pace and pauses"], @[@"structure", @"Structure on the spot"],
             @[@"assertive", @"Assertive language"], @[@"warmth", @"Warmth and competence"], @[@"rapport", @"Rapport"],
             @[@"story", @"Storytelling"], @[@"composure", @"Composure"]];
}

NSString *BoloDefaultMeetingType(NSString *app) {
    for (NSString *p in @[@"WhatsApp", @"FaceTime", @"Phone call"]) if ([app isEqualToString:p]) return @"personal";
    return @"contributing";
}

static BOOL KnownType(NSString *t) {
    for (NSArray *k in BoloMeetingTypes()) if ([k[0] isEqualToString:t]) return YES;
    return NO;
}

NSString *BoloMeetingTypeInDir(NSString *dir, NSString *app) {
    NSData *d = [NSData dataWithContentsOfFile:[dir stringByAppendingPathComponent:@"meeting.json"]];
    NSDictionary *j = d ? [NSJSONSerialization JSONObjectWithData:d options:0 error:nil] : nil;
    NSString *t = [j isKindOfClass:[NSDictionary class]] ? Str(j[@"type"]) : @"";
    return KnownType(t) ? t : BoloDefaultMeetingType(app);
}

void BoloSetMeetingTypeInDir(NSString *dir, NSString *type) {
    if (!KnownType(type)) return;
    NSString *path = [dir stringByAppendingPathComponent:@"meeting.json"];
    NSData *old = [NSData dataWithContentsOfFile:path];
    id prev = old ? [NSJSONSerialization JSONObjectWithData:old options:0 error:nil] : nil;
    NSMutableDictionary *info = [prev isKindOfClass:[NSDictionary class]] ? [prev mutableCopy] : [NSMutableDictionary dictionary];
    info[@"type"] = type; info[@"source"] = @"you";   // keeps othersOffsetMs, which voice measurements need
    [[NSJSONSerialization dataWithJSONObject:info options:NSJSONWritingPrettyPrinted error:nil] writeToFile:path atomically:YES];
}

BOOL BoloMeetingTypeIsCoached(NSString *type) { return ![type isEqualToString:@"personal"]; }

static NSUInteger CountPhrase(NSString *text, NSString *phrase) {
    NSString *pat = [NSString stringWithFormat:@"\\b%@\\b", [NSRegularExpression escapedPatternForString:phrase]];
    NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:pat options:NSRegularExpressionCaseInsensitive error:nil];
    return [re numberOfMatchesInString:text options:0 range:NSMakeRange(0, text.length)];
}

NSDictionary<NSString *, NSNumber *> *BoloTranscriptStats(NSString *md) {
    NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:@"(?m)^\\*{0,2}\\[(\\d\\d:\\d\\d:\\d\\d)\\] (Me|Others):\\*{0,2} (.+)$"
                                                                        options:0 error:nil];
    NSUInteger mine = 0, others = 0, turns = 0, longest = 0, questions = 0, hedges = 0;
    // Hedges that soften a point before it lands (Van Edwards' low-confidence cues), plus common Hinglish ones.
    NSArray *hedgeWords = @[@"i think", @"i guess", @"maybe", @"kind of", @"sort of", @"probably", @"i feel like", @"just",
                            @"i'm not sure", @"perhaps", @"a little bit", @"shayad", @"i mean"];
    for (NSTextCheckingResult *m in [re matchesInString:md ?: @"" options:0 range:NSMakeRange(0, md.length)]) {
        NSString *who = [md substringWithRange:[m rangeAtIndex:2]];
        NSString *text = [md substringWithRange:[m rangeAtIndex:3]];
        NSUInteger w = BoloWordCount(text);
        if ([who isEqualToString:@"Me"]) {
            mine += w; turns++; longest = MAX(longest, w);
            if ([text containsString:@"?"]) questions++;
            for (NSString *h in hedgeWords) hedges += CountPhrase(text, h);
        } else others += w;
    }
    double share = mine + others ? (double)mine / (mine + others) : 0;
    return @{@"myWords": @(mine), @"othersWords": @(others), @"talkShare": @(share), @"myTurns": @(turns),
             @"longestTurnWords": @(longest), @"hedges": @(hedges),
             @"hedgesPer100": @(mine ? round(hedges * 1000.0 / mine) / 10 : 0), @"myQuestions": @(questions)};
}


#pragma mark - Usage counts

// Anonymous usage counts sent to PostHog: a random install ID, the event name, and app, macOS and
// chip details. Never words, audio, transcripts, names or setup answers. The project key lives in
// Info.plist (BoloPostHogKey); with no key, or with the Settings switch off, nothing is sent.
static NSString *HardwareString(const char *name) {
    char buf[256] = {0}; size_t len = sizeof(buf);
    return sysctlbyname(name, buf, &len, NULL, 0) == 0 ? @(buf) : @"";
}

NSDictionary *BoloAnalyticsBase(void) {
    uint64_t mem = 0; size_t len = sizeof(mem);
    sysctlbyname("hw.memsize", &mem, &len, NULL, 0);
    NSOperatingSystemVersion v = NSProcessInfo.processInfo.operatingSystemVersion;
    return @{@"app_version": [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"dev",
             @"os_version": [NSString stringWithFormat:@"%ld.%ld", (long)v.majorVersion, (long)v.minorVersion],
             @"chip": HardwareString("machdep.cpu.brand_string"),
             @"ram_gb": @((NSInteger)round(mem / 1073741824.0)),
             @"$lib": @"bolo-mac",
             @"$process_person_profile": @NO};
}

NSDictionary *_Nullable BoloAnalyticsPayload(BoloConfig *cfg, NSString *event, NSDictionary *props, NSString *key) {
    if (!cfg.analytics || !key.length || !cfg.analyticsId.length || !event.length) return nil;
    NSMutableDictionary *p = [BoloAnalyticsBase() mutableCopy];
    [p addEntriesFromDictionary:props ?: @{}];
    return @{@"api_key": key, @"event": event, @"distinct_id": cfg.analyticsId, @"properties": p,
             @"timestamp": [[NSISO8601DateFormatter new] stringFromDate:[NSDate date]]};
}

void BoloTrackEvent(BoloConfig *cfg, NSString *event, NSDictionary *props) {
    if (getenv("BOLO_UI_PREVIEW")) return;
    NSString *key = [NSBundle.mainBundle objectForInfoDictionaryKey:@"BoloPostHogKey"];
    NSDictionary *payload = BoloAnalyticsPayload(cfg, event, props, [key isKindOfClass:[NSString class]] ? key : @"");
    if (!payload) return;
    NSString *host = [NSBundle.mainBundle objectForInfoDictionaryKey:@"BoloPostHogHost"] ?: @"https://us.i.posthog.com";
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:[host stringByAppendingString:@"/i/v0/e/"]]];
    req.HTTPMethod = @"POST";
    req.timeoutInterval = 15;
    [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    req.HTTPBody = [NSJSONSerialization dataWithJSONObject:payload options:0 error:nil];
    // Fire and forget: a failed count must never get in the way of the app.
    [[NSURLSession.sharedSession dataTaskWithRequest:req] resume];
}

// One "feature_used" per feature per day is enough to see what people use, without a stream of events.
void BoloTrackFeature(BoloConfig *cfg, NSString *feature) {
    NSDateFormatter *f = [NSDateFormatter new]; f.dateFormat = @"yyyy-MM-dd";
    NSString *today = [f stringFromDate:[NSDate date]];
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    NSMutableDictionary *seen = [[d dictionaryForKey:@"BoloAnalyticsDays"] ?: @{} mutableCopy];
    if ([seen[feature] isEqual:today]) return;
    seen[feature] = today;
    [d setObject:seen forKey:@"BoloAnalyticsDays"];
    BoloTrackEvent(cfg, @"feature_used", @{@"feature": feature});
}

#pragma mark - About you

// What Bolo learns about you from coached meetings. Its own file, not config.json, because coaching
// runs off the main thread and the app saves its in-memory config over the file whenever settings change.
NSString *BoloLearnedPath(void) { return [[BoloConfig supportDir] stringByAppendingPathComponent:@"about-you-learned.txt"]; }

NSString *BoloLearnedNote(void) {
    NSString *s = [NSString stringWithContentsOfFile:BoloLearnedPath() encoding:NSUTF8StringEncoding error:nil];
    return [s ?: @"" stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}

void BoloSetLearnedNote(NSString *note) {
    NSString *t = [note ?: @"" stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    // A runaway reply shouldn't swell every later prompt.
    if (t.length > 900) t = [t substringToIndex:900];
    [t writeToFile:BoloLearnedPath() atomically:YES encoding:NSUTF8StringEncoding error:nil];
}

NSString *BoloLearnedFromReply(NSString *reply) {
    NSRange o = [reply rangeOfString:@"{"], c = [reply rangeOfString:@"}" options:NSBackwardsSearch];
    if (o.location == NSNotFound || c.location == NSNotFound || c.location < o.location) return nil;
    id j = [NSJSONSerialization JSONObjectWithData:[[reply substringWithRange:NSMakeRange(o.location, c.location - o.location + 1)]
                                                    dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
    id l = [j isKindOfClass:[NSDictionary class]] ? j[@"learned"] : nil;
    return [l isKindOfClass:[NSString class]] ? BoloHumanizeText(l) : nil;
}

NSString *BoloAboutYou(BoloConfig *cfg) {
    NSMutableString *s = [NSMutableString string];
    NSString *name = [cfg.userName stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    NSString *role = [cfg.userRole stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    NSString *goals = [cfg.userGoals stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    if (role.length) [s appendFormat:@"About %@: %@.\n", name.length ? name : @"them", role];
    if (goals.length) [s appendFormat:@"What they want to get better at, in their words: %@\n", goals];
    NSString *learned = BoloLearnedNote();
    if (learned.length) [s appendFormat:@"Earlier note from past coaching (patterns, not facts about this meeting): %@\n", learned];
    if (s.length) [s appendString:@"Use this to choose what to focus on, but judge only what this transcript shows.\n"];
    return s;
}

NSString *BoloPersonalize(BoloConfig *cfg, NSString *prompt) {
    NSString *name = [cfg.userName stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    BOOL mixed = [cfg.language isEqualToString:@"hinglish"] || [cfg.language isEqualToString:@"hi"] || [cfg.language isEqualToString:@"auto"];
    NSString *out = [prompt stringByReplacingOccurrencesOfString:@"{ABOUT}" withString:BoloAboutYou(cfg)];
    out = [out stringByReplacingOccurrencesOfString:@"{LANG}" withString:mixed ? @"It may mix Hindi, English and Hinglish. " : @"It is mostly English. "];
    out = [out stringByReplacingOccurrencesOfString:@"{MIX}" withString:mixed ? @" (a Hinglish word is fine if they would use it)" : @""];
    return [out stringByReplacingOccurrencesOfString:@"{NAME}" withString:name.length ? name : @"the speaker"];
}

static NSString *TypeBrief(NSString *type) {
    if ([type isEqualToString:@"leading"])
        return @"{NAME} LED this meeting. Judge them on: a clear opening (purpose and wanted outcome early), steering the agenda, "
               @"bringing quieter people in, landing decisions, and closing with a recap that names owners and dates. "
               @"Talk share around 35 to 60 percent is normal for a leader.";
    if ([type isEqualToString:@"listening"])
        return @"{NAME} was mostly LISTENING (someone else's meeting or a large group). Do not mark them down for speaking little. "
               @"Judge the quality and timing of anything they did say, especially questions: specific, tied to what someone said, open rather than yes/no. "
               @"Score only skills their few turns give real evidence for.";
    if ([type isEqualToString:@"hosting"])
        return @"{NAME} HOSTED this webinar and did most of the talking to an audience. Judge them as a presenter: a hook and a clear purpose in the first minute, "
               @"signposted structure, an easy pace with pauses for a large audience, energy that holds, handling of audience questions, "
               @"and a clear close with one call to action. A high talk share is expected.";
    if ([type isEqualToString:@"webinar"])
        return @"This was a WEBINAR: one-way, nothing was expected of {NAME} out loud. Set every skill score to null. "
               @"Focus on the three sharpest questions they could have asked in Q&A, and one point they could share afterwards to show depth.";
    return @"{NAME} was CONTRIBUTING (a peer or cross-team meeting they did not run). Judge them on a few high-value points rather than airtime: "
           @"depth (specifics, numbers, trade-offs), building on what others said, clear asks, coming in at the right moments, no hedging before the point.";
}

// A webinar where you did most of the talking was one you ran, so it is coached (and counted) as hosting.
NSString *BoloResolveWebinarType(NSString *type, NSString *transcript) {
    if (![type isEqualToString:@"webinar"]) return type;
    return [BoloTranscriptStats(transcript)[@"talkShare"] doubleValue] > 0.5 ? @"hosting" : type;
}

static NSDictionary *CoachSkillDefs(BOOL audio) {
    return @{
        @"voice": audio ? @"Voice and resonance, from the audio measurements: pitch variety (under about 4 semitones sounds flat, 6 or more sounds lively; these are rough guides), "
                          @"a steady but not flat volume, and not trailing off at the ends of turns. Do not judge how deep their voice is."
                        : @"Voice and resonance. Needs audio, which you do not have: ALWAYS null.",
        @"pace": audio ? @"Pace and pauses, from the audio measurements: speaking rate (roughly 130 to 170 words per minute is easy to follow in a meeting; this is a rough guide), "
                         @"rushing in the fastest turn, and whether they use deliberate pauses. Also use the text: run-on turns that never land."
                       : @"Pace and pauses: signs of rushing, run-on turns that never land, or a pause before a key point. Text gives weak evidence; null unless clear.",
        @"structure": @"Structure on the spot: does each turn lead with the point, then why it matters, then the next step (What / So what / Now what)? Rambling or a buried ask scores low.",
        @"assertive": @"Assertive language: hedges ('I think', 'just', 'maybe', 'kind of'), apologising, asking permission to speak, trailing off. Fewer is better.",
        @"warmth": @"Warmth and competence: acknowledging people and using names AND being specific with numbers, decisions and owners. Both are needed.",
        @"rapport": @"Rapport: building on what others said, matching the room's pace and energy (compare their pace with the others' if measured), not talking over people, curiosity over cleverness.",
        @"story": @"Storytelling: specific examples and moments instead of vague updates; relive rather than report; end on the lesson.",
        @"composure": @"Composure: staying clear under pushback or a hard question; no defensive over-explaining. Null if nothing tested them."};;
}

NSDictionary *BoloCoachMeeting(BoloConfig *cfg, NSString *transcript, NSString *type, NSDictionary *voice, NSString **errorOut) {
    if (!BoloMeetingTypeIsCoached(type)) {
        if (errorOut) *errorOut = @"Personal meetings are never coached.";
        return nil;
    }
    NSMutableDictionary *stats = [BoloTranscriptStats(transcript) mutableCopy];
    NSString *voiceLine = voice ? BoloVoiceSummaryLine(voice) : @"";
    if (voiceLine.length) stats[@"voice"] = voice;
    if ([stats[@"myWords"] unsignedIntegerValue] + [stats[@"othersWords"] unsignedIntegerValue] < 20) {
        if (errorOut) *errorOut = @"The transcript is too short to coach.";
        return nil;
    }
    NSMutableString *skills = [NSMutableString string];
    BOOL audio = voiceLine.length > 0;
    NSDictionary *defs = CoachSkillDefs(audio);
    for (NSArray *s in BoloCoachSkills()) [skills appendFormat:@"- \"%@\": %@\n", s[0], defs[s[0]]];
    NSString *prompt = [NSString stringWithFormat:
        @"You are an executive communication coach for {NAME}. A meeting transcript arrives on standard input.\n{ABOUT}"
        @"Each paragraph starts with [HH:MM:SS] and a speaker: 'Me' is {NAME}, 'Others' is everyone else ('Others 1', 'Others 2' and so on when their voices were told apart). "
        @"{LANG}Transcription errors are possible, so never coach them on a word that looks misheard.\n\n"
        @"Meeting type: %@\n\n"
        @"Counted from the transcript: {NAME} spoke %@ words in %@ turns (%.0f%% of all words), longest turn %@ words, "
        @"%@ hedges (%@ per 100 words), %@ turns with a question.\n%@\n"
        @"Score each skill from 1 to 10 (5 = typical professional, 8 = clearly strong, 10 = exceptional), or null when the transcript does not give real evidence:\n%@\n"
        @"Reply with ONE JSON object only (no prose, no code fences):\n"
        @"{\"headline\": \"one plain sentence: how they came across and the single biggest lever\",\n"
        @" \"skills\": [{\"key\": \"structure\", \"score\": 6, \"note\": \"one short sentence of evidence\", \"at\": \"HH:MM:SS of the clearest example or empty\"}],\n"
        @" \"moments\": [{\"at\": \"HH:MM:SS\", \"said\": \"what {NAME} said, quoted closely from a Me paragraph\", \"better\": \"how they could have said it, ready to speak aloud\", \"why\": \"one short sentence\", \"skill\": \"skill key\"}],\n"
        @" \"closing\": \"the closing recap they should have given, as they would say it, or empty\",\n"
        @" \"questions\": [{\"text\": \"a sharp question they could have asked\", \"why\": \"what it would have shown\"}],\n"
        @" \"share\": \"one point they could share afterwards to show depth, or empty\",\n"
        @" \"did_well\": [\"one or two specific things that worked\"],\n"
        @" \"next_time\": \"one concrete thing to try in the next meeting like this\",\n"
        @" \"learned\": \"the updated note on {NAME} described below\",\n"
        @" \"bbg\": [{\"at\": \"HH:MM:SS\", \"kind\": \"ask|answer|update\", \"said\": \"what {NAME} said, quoted closely\", \"brief\": \"yes|partly|no\", \"brilliant\": \"yes|partly|no\", \"gone\": \"yes|partly|no\", \"note\": \"one short sentence on the part to fix\", \"rewrite\": \"a version they could say in about 30 seconds\"}]}\n"
        @"Rules: include all 8 skills in that order. Moments: one for each scored skill below 8 (except voice, which a rewrite can't fix), "
        @"lowest scores first, each tagged with that skill's key, using the Me paragraph that shows it most clearly; skip a skill only when no Me paragraph shows it, "
        @"and never stretch a moment to fit. Moments must come from Me paragraphs. Rewrites keep their facts and intent: never invent numbers, names, dates or commitments; where a specific is "
        @"needed but unknown, write it as [number] or [date]. Keep rewrites short enough to say in one breath or two, in natural spoken English{MIX}. "
        @"Write every note, headline and tip TO {NAME} in the second person ('you opened with...'), never about them. 'closing' is required when they led; otherwise only if a recap from them would have helped. "
        @"'questions': up to 3, required for listening and webinar meetings. 'share' only for webinars. "
        @"'bbg' scores up to 3 moments against Yue Zhao's 'Be brief. Be brilliant. Be gone.': only Me paragraphs where {NAME} made an ask, answered a direct question, "
        @"or gave a status update. Brief = the takeaway or ask came first, from the listener's view, not a chronology. Brilliant = tied to what the listener cares about most. "
        @"Gone = they stopped once it landed or a decision was made, without tacking on detail. For an update the rewrite follows what changed, why it matters, what I need; "
        @"for an ask, why it matters to them first, then the ask; for an answer, one takeaway then stop. Same rules as moments: their facts only, [slots] for unknowns. "
        @"Use an empty list for webinars, and when listening only count direct questions put to them. Be direct and specific, and skip the flattery.\n"
        @"'learned' is a private note Bolo keeps so later coaching fits {NAME} better: take the earlier note (if any, above), "
        @"add what this meeting showed (recurring strengths, recurring habits to work on, the kinds of meetings and people they deal with), "
        @"drop anything this meeting contradicts, and return the whole note in at most 80 words, written to them as 'you'. "
        @"Only patterns and context: no quotes, names of other people, numbers or confidential details from the meeting.%@",
        TypeBrief(type), stats[@"myWords"], stats[@"myTurns"], [stats[@"talkShare"] doubleValue] * 100, stats[@"longestTurnWords"],
        stats[@"hedges"], stats[@"hedgesPer100"], stats[@"myQuestions"],
        audio ? [NSString stringWithFormat:@"Measured from the audio ({NAME}'s microphone only, so loudness is relative, not absolute): %@. "
                 @"When you cite these, say them plainly.\n", voiceLine] : @"", skills, BoloHumanStyle()];
    prompt = BoloPersonalize(cfg, prompt);
    NSString *err = nil;
    NSString *model = cfg.coachModel.length ? cfg.coachModel : cfg.claudeModel;
    for (int attempt = 0; attempt < 2; attempt++) {
        NSString *reply = AskClaude(cfg, model, prompt, transcript, 600, &err);
        if (!reply) break;
        NSMutableDictionary *report = [BoloParseCoachJSON(reply, type, stats) mutableCopy];
        if (report) {
            NSISO8601DateFormatter *iso = [NSISO8601DateFormatter new];
            report[@"model"] = model;
            report[@"created"] = [iso stringFromDate:[NSDate date]];
            NSString *learned = BoloLearnedFromReply(reply);
            if (learned.length) BoloSetLearnedNote(learned);
            return report;
        }
        err = @"Claude's reply wasn't in the expected format";
    }
    if (errorOut) *errorOut = err;
    return nil;
}

static NSMutableArray *CoachMoments(id list, NSString *skill) {
    NSMutableArray *moments = [NSMutableArray array];
    for (id m in ([list isKindOfClass:[NSArray class]] ? list : @[])) {
        if (![m isKindOfClass:[NSDictionary class]] || !Str(m[@"better"]).length) continue;
        [moments addObject:@{@"at": Stamp(m[@"at"]), @"said": Str(m[@"said"]), @"better": Str(m[@"better"]),
                             @"why": Str(m[@"why"]), @"skill": skill ?: Str(m[@"skill"])}];
    }
    return moments;
}

NSDictionary *BoloAddSkillMoments(NSDictionary *report, NSString *skill, NSString *reply) {
    NSMutableDictionary *out = [report mutableCopy];
    NSRange open = [reply ?: @"" rangeOfString:@"{"], close = [reply ?: @"" rangeOfString:@"}" options:NSBackwardsSearch];
    id json = open.location != NSNotFound && close.location != NSNotFound && close.location > open.location
        ? [NSJSONSerialization JSONObjectWithData:[[reply substringWithRange:NSMakeRange(open.location, close.location - open.location + 1)]
                                                  dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil] : nil;
    if (![json isKindOfClass:[NSDictionary class]]) return nil;
    NSMutableArray *found = CoachMoments(json[@"moments"], skill);
    NSMutableArray *all = [([report[@"moments"] isKindOfClass:[NSArray class]] ? report[@"moments"] : @[]) mutableCopy];
    NSMutableSet *have = [NSMutableSet set];
    for (NSDictionary *m in all) [have addObject:[NSString stringWithFormat:@"%@|%@", m[@"at"], m[@"skill"]]];
    for (NSDictionary *m in found) {
        NSString *k = [NSString stringWithFormat:@"%@|%@", m[@"at"], skill];
        if ([have containsObject:k]) continue;
        [have addObject:k];
        [all addObject:BoloHumanize(m)];
    }
    out[@"moments"] = all;
    // Remember the skill was looked at, so an empty search isn't offered again.
    NSMutableOrderedSet *searched = [NSMutableOrderedSet orderedSetWithArray:[report[@"searchedSkills"] isKindOfClass:[NSArray class]] ? report[@"searchedSkills"] : @[]];
    [searched addObject:skill];
    out[@"searchedSkills"] = searched.array;
    return out;
}

NSDictionary *BoloFindSkillMoments(BoloConfig *cfg, NSString *transcript, NSDictionary *report, NSString *skill, NSString **errorOut) {
    NSDictionary *note = nil;
    for (NSDictionary *s in report[@"skills"]) if ([s[@"key"] isEqualToString:skill]) note = s;
    NSMutableArray *taken = [NSMutableArray array];
    for (NSDictionary *m in report[@"moments"]) if ([m[@"skill"] isEqualToString:skill] && [m[@"at"] length]) [taken addObject:m[@"at"]];
    BOOL audio = [report[@"stats"][@"voice"] isKindOfClass:[NSDictionary class]];
    NSString *prompt = [NSString stringWithFormat:
        @"You are an executive communication coach for {NAME}. A meeting transcript arrives on standard input.\n{ABOUT}"
        @"Each paragraph starts with [HH:MM:SS] and a speaker: 'Me' is {NAME}, 'Others' is everyone else. "
        @"{LANG}Transcription errors are possible, so never coach them on a word that looks misheard.\n\n"
        @"Focus on one skill only: %@\n%@%@"
        @"Find up to 2 Me paragraphs where this skill could have been stronger, and rewrite them.\n"
        @"Reply with ONE JSON object only (no prose, no code fences):\n"
        @"{\"moments\": [{\"at\": \"HH:MM:SS\", \"said\": \"what {NAME} said, quoted closely from a Me paragraph\", "
        @"\"better\": \"how they could have said it, ready to speak aloud\", \"why\": \"one short sentence\"}]}\n"
        @"Rules: moments must come from Me paragraphs. Rewrites keep their facts and intent: never invent numbers, names, dates or commitments; "
        @"where a specific is needed but unknown, write it as [number] or [date]. Keep rewrites short enough to say in one breath or two, "
        @"in natural spoken English{MIX}. Write 'why' TO {NAME} in the second person. If no Me paragraph really shows this skill, reply {\"moments\": []} "
        @"rather than stretching one to fit.%@",
        CoachSkillDefs(audio)[skill] ?: skill,
        [note[@"note"] length] ? [NSString stringWithFormat:@"Your earlier note on this skill: %@\n", note[@"note"]] : @"",
        taken.count ? [NSString stringWithFormat:@"Already covered, so pick other moments: %@\n", [taken componentsJoinedByString:@", "]] : @"",
        BoloHumanStyle()];
    prompt = BoloPersonalize(cfg, prompt);
    NSString *err = nil;
    NSString *model = cfg.coachModel.length ? cfg.coachModel : cfg.claudeModel;
    for (int attempt = 0; attempt < 2; attempt++) {
        NSString *reply = AskClaude(cfg, model, prompt, transcript, 300, &err);
        if (!reply) break;
        NSDictionary *out = BoloAddSkillMoments(report, skill, reply);
        if (out) return out;
        err = @"The reply wasn't in the expected format";
    }
    if (errorOut) *errorOut = err;
    return nil;
}

NSDictionary *BoloParseCoachJSON(NSString *reply, NSString *type, NSDictionary *stats) {
    if (!reply.length) return nil;
    NSRange open = [reply rangeOfString:@"{"], close = [reply rangeOfString:@"}" options:NSBackwardsSearch];
    if (open.location == NSNotFound || close.location == NSNotFound || close.location < open.location) return nil;
    id json = [NSJSONSerialization JSONObjectWithData:[[reply substringWithRange:NSMakeRange(open.location, close.location - open.location + 1)]
                                                      dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
    if (![json isKindOfClass:[NSDictionary class]]) return nil;
    BOOL webinar = [type isEqualToString:@"webinar"];
    NSMutableDictionary *byKey = [NSMutableDictionary dictionary];
    for (id s in ([json[@"skills"] isKindOfClass:[NSArray class]] ? json[@"skills"] : @[]))
        if ([s isKindOfClass:[NSDictionary class]] && Str(s[@"key"]).length) byKey[Str(s[@"key"])] = s;
    NSMutableArray *skills = [NSMutableArray array];
    for (NSArray *k in BoloCoachSkills()) {
        NSDictionary *s = byKey[k[0]];
        id score = s[@"score"];
        double v = [score isKindOfClass:[NSNumber class]] ? [score doubleValue] : 0;
        // Voice needs audio, which this phase doesn't analyse; webinars aren't scored at all.
        BOOL audio = [stats[@"voice"] isKindOfClass:[NSDictionary class]];
        BOOL isVoice = [k[0] isEqualToString:@"voice"];
        BOOL usable = v >= 1 && v <= 10 && (!isVoice || audio) && !webinar;
        [skills addObject:@{@"key": k[0], @"score": usable ? @(round(v)) : [NSNull null],
                            @"note": usable ? Str(s[@"note"]) : (isVoice && !audio ? @"Needs this meeting's audio." : Str(s[@"note"])),
                            @"at": Stamp(s[@"at"])}];
    }
    NSMutableArray *moments = CoachMoments(json[@"moments"], nil);
    NSMutableArray *questions = [NSMutableArray array];
    for (id q in ([json[@"questions"] isKindOfClass:[NSArray class]] ? json[@"questions"] : @[])) {
        NSString *t = [q isKindOfClass:[NSString class]] ? Str(q) : Str([q isKindOfClass:[NSDictionary class]] ? q[@"text"] : nil);
        if (t.length) [questions addObject:@{@"text": t, @"why": [q isKindOfClass:[NSDictionary class]] ? Str(q[@"why"]) : @""}];
    }
    NSMutableArray *bbg = [NSMutableArray array];
    NSSet *grades = [NSSet setWithArray:@[@"yes", @"partly", @"no"]], *kinds = [NSSet setWithArray:@[@"ask", @"answer", @"update"]];
    for (id b in ([json[@"bbg"] isKindOfClass:[NSArray class]] ? json[@"bbg"] : @[])) {
        if (webinar || ![b isKindOfClass:[NSDictionary class]] || !Str(b[@"said"]).length || bbg.count >= 3) continue;
        NSString *kind = [Str(b[@"kind"]) lowercaseString];
        NSMutableDictionary *e = [@{@"at": Stamp(b[@"at"]), @"kind": [kinds containsObject:kind] ? kind : @"answer", @"said": Str(b[@"said"]),
                                    @"note": Str(b[@"note"]), @"rewrite": Str(b[@"rewrite"])} mutableCopy];
        for (NSString *part in @[@"brief", @"brilliant", @"gone"]) {
            NSString *g = [Str(b[part]) lowercaseString];
            e[part] = [grades containsObject:g] ? g : @"partly";
        }
        [bbg addObject:e];
    }
    NSMutableArray *good = [NSMutableArray array];
    for (id g in ([json[@"did_well"] isKindOfClass:[NSArray class]] ? json[@"did_well"] : @[])) if (Str(g).length) [good addObject:Str(g)];
    NSString *headline = Str(json[@"headline"]);
    if (!headline.length && !moments.count && !questions.count) return nil;
    NSMutableDictionary *out = BoloHumanize(@{@"type": type, @"headline": headline, @"skills": skills, @"moments": moments, @"closing": Str(json[@"closing"]),
             @"questions": questions, @"share": Str(json[@"share"]), @"did_well": good, @"next_time": Str(json[@"next_time"]), @"bbg": bbg});
    out[@"stats"] = stats ?: @{};   // measurements, not prose
    return out;
}

NSString *BoloBBGKindLabel(NSString *kind) {
    return [kind isEqualToString:@"ask"] ? @"An ask" : [kind isEqualToString:@"update"] ? @"An update" : @"An answer";
}

// The part of brief, brilliant, gone that slipped in at least two of your last three coached meetings, with the latest example.
NSDictionary *BoloBBGRepeatSlip(NSArray<NSDictionary *> *history) {
    NSMutableDictionary *count = [NSMutableDictionary dictionary], *latest = [NSMutableDictionary dictionary];
    NSUInteger seen = 0;
    for (NSDictionary *h in history.reverseObjectEnumerator) {
        if (!BoloMeetingTypeIsCoached(Str(h[@"type"])) || [h[@"type"] isEqualToString:@"webinar"]) continue;
        if (++seen > 3) break;
        NSArray *items = [h[@"report"][@"bbg"] isKindOfClass:[NSArray class]] ? h[@"report"][@"bbg"] : @[];
        for (NSString *part in @[@"brief", @"brilliant", @"gone"]) {
            for (NSDictionary *b in items) if ([b[part] isEqualToString:@"no"]) {
                count[part] = @([count[part] intValue] + 1);
                if (!latest[part]) latest[part] = @{@"item": b, @"seen": @(seen)};
                break;
            }
        }
    }
    for (NSString *part in @[@"gone", @"brief", @"brilliant"])
        if ([count[part] intValue] >= 2 && [latest[part][@"seen"] intValue] == 1) return @{@"part": part, @"item": latest[part][@"item"]};
    return nil;
}

NSString *BoloCoachMarkdown(NSDictionary *r) {
    NSMutableString *md = [NSMutableString stringWithFormat:@"# Coaching (%@)\n\n", BoloMeetingTypeLabel(r[@"type"])];
    if ([r[@"headline"] length]) [md appendFormat:@"%@\n\n", r[@"headline"]];
    [md appendString:@"## Skills\n\n"];
    NSMutableDictionary *labels = [NSMutableDictionary dictionary];
    for (NSArray *k in BoloCoachSkills()) labels[k[0]] = k[1];
    for (NSDictionary *s in r[@"skills"]) {
        NSString *score = [s[@"score"] isKindOfClass:[NSNumber class]] ? [NSString stringWithFormat:@"%@/10", s[@"score"]] : @"not scored";
        [md appendFormat:@"- %@: %@%@\n", labels[s[@"key"]], score, [s[@"note"] length] ? [@". " stringByAppendingString:s[@"note"]] : @""];
    }
    NSDictionary *voice = r[@"stats"][@"voice"];
    if ([voice isKindOfClass:[NSDictionary class]] && BoloVoiceSummaryLine(voice).length)
    {
        NSString *line = BoloVoiceSummaryLine(voice);
        for (NSArray *swap in @[@[@" his ", @" your "], @[@"he started", @"you started"], @[@"over him", @"over you"]])
            line = [line stringByReplacingOccurrencesOfString:swap[0] withString:swap[1]];
        [md appendFormat:@"\n## Your voice (measured)\n\n%@\n", line];
    }
    if ([r[@"moments"] count]) {
        [md appendString:@"\n## Moments to rewrite\n\n"];
        for (NSDictionary *m in r[@"moments"])
            [md appendFormat:@"- [%@] You said: \"%@\"\n  Stronger: \"%@\"\n  Why: %@\n", m[@"at"], m[@"said"], m[@"better"], m[@"why"]];
    }
    if ([r[@"bbg"] count]) {
        [md appendString:@"\n## Brief, brilliant, gone\n\n"];
        for (NSDictionary *b in r[@"bbg"])
            [md appendFormat:@"- [%@] %@. Brief: %@, brilliant: %@, gone: %@. %@\n  You said: \"%@\"\n  In 30 seconds: \"%@\"\n",
             b[@"at"], BoloBBGKindLabel(b[@"kind"]), b[@"brief"], b[@"brilliant"], b[@"gone"], b[@"note"], b[@"said"], b[@"rewrite"]];
    }
    if ([r[@"closing"] length]) [md appendFormat:@"\n## The closing you could have given\n\n%@\n", r[@"closing"]];
    if ([r[@"questions"] count]) {
        [md appendString:@"\n## Questions you could have asked\n\n"];
        for (NSDictionary *q in r[@"questions"]) [md appendFormat:@"- %@%@\n", q[@"text"], [q[@"why"] length] ? [NSString stringWithFormat:@" (%@)", q[@"why"]] : @""];
    }
    if ([r[@"share"] length]) [md appendFormat:@"\n## A point to share afterwards\n\n%@\n", r[@"share"]];
    if ([r[@"did_well"] count]) {
        [md appendString:@"\n## What worked\n\n"];
        for (NSString *g in r[@"did_well"]) [md appendFormat:@"- %@\n", g];
    }
    if ([r[@"next_time"] length]) [md appendFormat:@"\n## Try next time\n\n%@\n", r[@"next_time"]];
    return md;
}

NSDictionary *BoloCoachProfile(NSArray<NSDictionary *> *reports) {
    NSMutableDictionary *sum = [NSMutableDictionary dictionary], *count = [NSMutableDictionary dictionary];
    NSUInteger meetings = 0;
    for (NSDictionary *r in reports) {
        if (!BoloMeetingTypeIsCoached(Str(r[@"type"])) || [r[@"type"] isEqualToString:@"webinar"]) continue;
        meetings++;
        for (NSDictionary *s in r[@"skills"]) {
            if (![s[@"score"] isKindOfClass:[NSNumber class]]) continue;
            sum[s[@"key"]] = @([sum[s[@"key"]] doubleValue] + [s[@"score"] doubleValue]);
            count[s[@"key"]] = @([count[s[@"key"]] integerValue] + 1);
        }
    }
    NSMutableDictionary *avg = [NSMutableDictionary dictionary];
    for (NSString *k in sum) avg[k] = @(round([sum[k] doubleValue] / [count[k] doubleValue] * 10) / 10);
    // Focus on the two weakest skills (Vinh's advice: work on one or two at a time). Ties go to the one seen more often.
    NSArray *keys = [avg.allKeys sortedArrayUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
        NSComparisonResult c = [avg[a] compare:avg[b]];
        return c != NSOrderedSame ? c : [count[b] compare:count[a]];
    }];
    return @{@"meetings": @(meetings), @"scores": avg, @"counts": count,
             @"focus": [keys subarrayWithRange:NSMakeRange(0, MIN(2, keys.count))]};
}

#pragma mark - Voice measurements

static const int kVF = 320;   // 20 ms frames of 16 kHz audio

static NSData *ReadWavFloatsAt(NSString *path) {
    NSData *d = [NSData dataWithContentsOfFile:path options:NSDataReadingMappedIfSafe error:nil];
    if (d.length < 12) return nil;
    const uint8_t *b = d.bytes; NSUInteger i = 12;
    while (i + 8 <= d.length) {
        uint32_t size; memcpy(&size, b + i + 4, 4);
        if (!memcmp(b + i, "data", 4)) {
            // A recording that never closed has size 0 in its header; read to the end of the file instead.
            NSUInteger avail = d.length - i - 8, bytes = size && size <= avail ? size : avail;
            NSUInteger n = bytes / 2;
            NSMutableData *out = [NSMutableData dataWithLength:n * sizeof(float)];
            float *f = out.mutableBytes; const int16_t *p = (const int16_t *)(b + i + 8);
            for (NSUInteger k = 0; k < n; k++) f[k] = p[k] / 32768.f;
            return out;
        }
        i += 8 + size + (size & 1);
    }
    return nil;
}

static float *FrameDb(NSData *pcm, NSUInteger *countOut) {
    NSUInteger n = pcm.length / sizeof(float), frames = n / kVF;
    *countOut = frames;
    if (!frames) return NULL;
    float *db = malloc(frames * sizeof(float));
    const float *s = pcm.bytes;
    for (NSUInteger f = 0; f < frames; f++) db[f] = 20 * log10f(BoloRMS(s + f * kVF, kVF) + 1e-7f);
    return db;
}

static int CmpFloat(const void *a, const void *b) { float x = *(const float *)a, y = *(const float *)b; return x < y ? -1 : x > y; }

static double Percentile(NSMutableData *vals, double p) {
    NSUInteger n = vals.length / sizeof(float);
    if (!n) return 0;
    float *v = vals.mutableBytes;
    qsort(v, n, sizeof(float), CmpFloat);
    return v[MIN(n - 1, (NSUInteger)(p * (n - 1) + 0.5))];
}

static double MedianD(NSArray<NSNumber *> *a) {
    if (!a.count) return 0;
    NSArray *s = [a sortedArrayUsingSelector:@selector(compare:)];
    return [s[s.count / 2] doubleValue];
}

// Pitch of one 40 ms window by autocorrelation at 8 kHz, or 0 when it isn't clearly voiced.
// Speech threshold: 12 dB over the room's noise, read from the quietest half second. A percentile
// of all frames failed on breath drills, where a hum fills nearly the whole clip and looked like the room.
// Frames under -90 dBFS are skipped: the mic writes a burst of pure digital zero as it starts, and reading
// that as the room put the line under the real hum, so every pause looked like speech (seen on Gourav's mic).
// Capped at -40 dBFS so a recording with no quiet moment at all still hears the voice.
static double SpeechThreshold(const float *db, NSUInteger n) {
    float *live = malloc(MAX(n, 1) * sizeof(float));
    NSUInteger m = 0;
    for (NSUInteger f = 0; f < n; f++) if (db[f] > -90) live[m++] = db[f];
    double floorDb = 0;
    if (m >= 25) {
        double sum = 0, best = 1e9;
        for (NSUInteger f = 0; f < m; f++) {
            sum += live[f];
            if (f >= 25) sum -= live[f - 25];
            if (f >= 24) best = MIN(best, sum / 25);
        }
        floorDb = best;
    } else if (m) { for (NSUInteger f = 0; f < m; f++) floorDb += live[f] / m; }
    else floorDb = -70;
    free(live);
    return MAX(-55.0, MIN(floorDb + 12, -40.0));
}

static float PitchHz(const float *x16) {
    float x[320], mean = 0;
    for (int i = 0; i < 320; i++) { x[i] = 0.5f * (x16[2 * i] + x16[2 * i + 1]); mean += x[i]; }
    mean /= 320;
    for (int i = 0; i < 320; i++) x[i] -= mean;
    float r[116] = {0}, best = 0;
    for (int lag = 20; lag <= 114; lag++) {   // 400 Hz down to 70 Hz
        double xy = 0, xx = 0, yy = 0;
        for (int i = 0; i + lag < 320; i++) { xy += x[i] * x[i + lag]; xx += x[i] * x[i]; yy += x[i + lag] * x[i + lag]; }
        r[lag] = xx > 1e-9 && yy > 1e-9 ? (float)(xy / sqrt(xx * yy)) : 0;
        if (r[lag] > best) best = r[lag];
    }
    if (best < 0.6f) return 0;
    // The first strong peak, not the strongest: picking a later one halves the pitch (an octave error).
    for (int lag = 21; lag < 114; lag++)
        if (r[lag] >= 0.9f * best && r[lag] >= r[lag - 1] && r[lag] >= r[lag + 1]) return 8000.f / lag;
    return 0;
}

// Speaking windows on the microphone's timeline: [{start, end, speaker, words}] in ms.
static NSArray<NSDictionary *> *VoiceWindows(NSString *dir, double audioMs) {
    NSData *js = [NSData dataWithContentsOfFile:[dir stringByAppendingPathComponent:@"segments.json"]];
    id segs = js ? [NSJSONSerialization JSONObjectWithData:js options:0 error:nil] : nil;
    NSMutableArray *out = [NSMutableArray array];
    if ([segs isKindOfClass:[NSArray class]] && [segs count]) {
        for (NSDictionary *s in segs)
            [out addObject:@{@"start": s[@"start"], @"end": s[@"end"], @"speaker": s[@"speaker"], @"words": @(BoloWordCount(s[@"text"]))}];
        return out;
    }
    // Older meetings only have transcript paragraphs, which give a start time; each runs until the next one starts.
    NSString *md = [NSString stringWithContentsOfFile:[dir stringByAppendingPathComponent:@"transcript.md"] encoding:NSUTF8StringEncoding error:nil];
    NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:@"(?m)^\\*{0,2}\\[(\\d\\d:\\d\\d:\\d\\d)\\] (Me|Others):\\*{0,2} (.+)$" options:0 error:nil];
    NSArray *ms = md ? [re matchesInString:md options:0 range:NSMakeRange(0, md.length)] : @[];
    for (NSUInteger i = 0; i < ms.count; i++) {
        NSTextCheckingResult *m = ms[i];
        double st = BoloTimestampSeconds([md substringWithRange:[m rangeAtIndex:1]]) * 1000;
        NSUInteger words = BoloWordCount([md substringWithRange:[m rangeAtIndex:3]]);
        double next = i + 1 < ms.count ? BoloTimestampSeconds([md substringWithRange:[ms[i + 1] rangeAtIndex:1]]) * 1000 : audioMs;
        double end = MIN(next, st + (words * 0.6 + 4) * 1000);
        [out addObject:@{@"start": @(st), @"end": @(MAX(st + 500, end)), @"speaker": [md substringWithRange:[m rangeAtIndex:2]], @"words": @(words)}];
    }
    return out;
}

// Groups one speaker's windows into turns: gaps under 1.5 s don't end a turn.
static NSArray<NSDictionary *> *Turns(NSArray<NSDictionary *> *windows, NSString *speaker) {
    NSMutableArray *turns = [NSMutableArray array];
    NSMutableDictionary *cur = nil;
    for (NSDictionary *w in windows) {
        if (![w[@"speaker"] isEqualToString:speaker]) continue;
        double s = [w[@"start"] doubleValue], e = [w[@"end"] doubleValue];
        if (cur && s - [cur[@"end"] doubleValue] < 1500) {
            cur[@"end"] = @(MAX(e, [cur[@"end"] doubleValue]));
            cur[@"words"] = @([cur[@"words"] integerValue] + [w[@"words"] integerValue]);
        } else {
            cur = [@{@"start": @(s), @"end": @(e), @"words": w[@"words"]} mutableCopy];
            [turns addObject:cur];
        }
    }
    return turns;
}

typedef struct { double speakingSec, pauseCount, pauseSec; NSUInteger first, last; BOOL any; } TurnScan;

// Within one turn: voiced span, and the silences of 0.5 to 3 s inside it (deliberate pauses, not gaps between thoughts).
static TurnScan ScanTurn(const float *db, NSUInteger frames, NSUInteger f0, NSUInteger f1, float thr) {
    TurnScan t = {0};
    f1 = MIN(f1, frames);
    NSUInteger silent = 0;
    double longSilences = 0;
    for (NSUInteger f = f0; f < f1; f++) {
        if (db[f] > thr) {
            // Pauses of up to 3 s are part of how you speak and stay in the time, as pace is usually measured,
            // so pausing well doesn't make you look faster. Only a longer stall (lost your place) is taken out.
            if (t.any && silent >= 25) {
                if (silent > 150) longSilences += silent * 0.02;
                else { t.pauseCount++; t.pauseSec += silent * 0.02; }
            }
            if (!t.any) t.first = f;
            t.any = YES; t.last = f; silent = 0;
        } else if (t.any) silent++;
    }
    if (t.any) t.speakingSec = MAX(0, (t.last - t.first + 1) * 0.02 - longSilences);
    return t;
}

#pragma mark - Delivery cues

static NSSet<NSString *> *NumberWords(void) {
    static NSSet *w; static dispatch_once_t once;
    dispatch_once(&once, ^{
        w = [NSSet setWithArray:@[@"zero", @"one", @"two", @"three", @"four", @"five", @"six", @"seven", @"eight", @"nine", @"ten",
                                  @"eleven", @"twelve", @"thirteen", @"fourteen", @"fifteen", @"sixteen", @"seventeen", @"eighteen", @"nineteen",
                                  @"twenty", @"thirty", @"forty", @"fifty", @"sixty", @"seventy", @"eighty", @"ninety", @"hundred", @"thousand",
                                  @"million", @"billion", @"half", @"dozen"]];
    });
    return w;
}

static NSString *BareWord(NSString *w) {
    return [[w lowercaseString] stringByTrimmingCharactersInSet:[[NSCharacterSet alphanumericCharacterSet] invertedSet]];
}

BOOL BoloIsNumberWord(NSString *word) {
    NSString *b = BareWord(word ?: @"");
    if (!b.length) return NO;
    if ([b rangeOfCharacterFromSet:[NSCharacterSet decimalDigitCharacterSet]].location != NSNotFound) return YES;
    for (NSString *part in [b componentsSeparatedByString:@"-"]) if ([NumberWords() containsObject:part]) return YES;
    return NO;
}

// "one change" is not a number to pause for; "one hundred" is.
static BOOL IsNumberAt(NSArray *words, NSUInteger i, NSString *(^text)(id)) {
    NSString *w = text(words[i]);
    if (!BoloIsNumberWord(w)) return NO;
    if (![BareWord(w) isEqualToString:@"one"]) return YES;
    if (i + 1 >= words.count) return NO;
    NSString *next = BareWord(text(words[i + 1]));
    return [@[@"hundred", @"thousand", @"million", @"billion"] containsObject:next];
}

static BOOL EndsSentence(NSString *w) {
    NSString *t = [w stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    return [t hasSuffix:@"."] || [t hasSuffix:@"?"] || [t hasSuffix:@"!"];
}

// The script as tokens, each {"t": word with its spacing, "mark": "beat" (pause before), "pause" (pause after), "stress", "line"}.
// Numbers that run on ("forty orders", "nine fields") get one beat, before the first number word.
NSArray<NSDictionary *> *BoloScriptCues(NSString *text, NSString *cue) {
    NSMutableArray *out = [NSMutableArray array];
    NSArray *raw = [text ?: @"" componentsSeparatedByString:@" "];
    NSMutableArray *words = [NSMutableArray array];
    for (NSString *w in raw) if (w.length) [words addObject:w];
    // Sentence index per word, for line and stress cues.
    NSMutableArray *sent = [NSMutableArray array]; NSUInteger si = 0;
    for (NSString *w in words) { [sent addObject:@(si)]; if (EndsSentence(w)) si++; }
    NSUInteger sentences = si + (words.count && !EndsSentence(words.lastObject) ? 1 : 0);
    // One key word per sentence: its first number, else its longest word.
    NSMutableDictionary *key = [NSMutableDictionary dictionary];
    if ([cue isEqualToString:@"stressWords"]) {
        for (NSUInteger i = 0; i < words.count; i++) {
            NSNumber *k = sent[i];
            NSString *b = BareWord(words[i]);
            NSUInteger cur = key[k] ? [key[k] unsignedIntegerValue] : NSNotFound;
            BOOL num = IsNumberAt(words, i, ^NSString *(id x) { return x; });
            BOOL curNum = cur != NSNotFound && IsNumberAt(words, cur, ^NSString *(id x) { return x; });
            if (cur == NSNotFound || (num && !curNum) || (!curNum && !num && b.length > BareWord(words[cur]).length)) key[k] = @(i);
        }
    }
    NSUInteger lastSentence = sentences ? sentences - 1 : 0;
    for (NSUInteger i = 0; i < words.count; i++) {
        NSString *w = words[i];
        NSMutableDictionary *tok = [@{@"t": w} mutableCopy];
        NSString *(^plainText)(id) = ^NSString *(id x) { return x; };
        BOOL num = IsNumberAt(words, i, plainText), prevNum = i > 0 && IsNumberAt(words, i - 1, plainText) && !EndsSentence(words[i - 1]);
        if ([cue isEqualToString:@"beatNumbers"] && num && !prevNum && i > 0) tok[@"mark"] = @"beat";
        else if (([cue isEqualToString:@"pauseSentences"] || [cue isEqualToString:@"pauseSections"]) && EndsSentence(w) && i + 1 < words.count) tok[@"mark"] = @"pause";
        else if ([cue isEqualToString:@"pauseKeyLine"] && i > 0 && [sent[i] unsignedIntegerValue] == lastSentence && [sent[i - 1] unsignedIntegerValue] != lastSentence) tok[@"mark"] = @"beat";
        else if ([cue isEqualToString:@"stressWords"] && [key[sent[i]] unsignedIntegerValue] == i) tok[@"mark"] = @"stress";
        else if ([cue isEqualToString:@"stressNames"] && (num || (i > 0 && !EndsSentence(words[i - 1]) && BareWord(w).length > 1
                 && [[NSCharacterSet uppercaseLetterCharacterSet] characterIsMember:[w characterAtIndex:0]] && ![BareWord(w) isEqualToString:@"i"]))) tok[@"mark"] = @"stress";
        else if (([cue isEqualToString:@"lastLine"] || [cue isEqualToString:@"liftLine"]) && [sent[i] unsignedIntegerValue] == ([cue isEqualToString:@"lastLine"] ? lastSentence : 1)) tok[@"mark"] = @"line";
        [out addObject:tok];
    }
    return out;
}

// One line under the script saying what the marks mean.
NSString *BoloCueLegend(NSString *cue) {
    if ([cue isEqualToString:@"beatNumbers"]) return @"‖ marks a beat: stop for about one second (count \"one-and\") before the number.";
    if ([cue isEqualToString:@"pauseKeyLine"]) return @"‖ marks one deliberate pause, about one second, before the line that matters most.";
    if ([cue isEqualToString:@"pauseSentences"]) return @"‖ marks a pause: about one second of silence after each sentence.";
    if ([cue isEqualToString:@"pauseSections"]) return @"‖ marks a pause: a full two seconds where a new idea starts.";
    if ([cue isEqualToString:@"stressWords"]) return @"Underlined: a suggested key word. Say it a little louder and longer than the rest.";
    if ([cue isEqualToString:@"stressNames"]) return @"Underlined: every name and number. Lift each one so it can't be missed.";
    if ([cue isEqualToString:@"liftLine"]) return @"Highlighted: the line to lift. Higher, louder and slower than the rest.";
    if ([cue isEqualToString:@"lastLine"]) return @"Highlighted: the last line. Slower, lower, and land the final word.";
    return nil;
}

// Where the pauses really were, from word times and the audio. mode "numbers": silence before each number;
// "sentences" / "sections": silence after each sentence. A beat is 0.6 s or more (the target says about one second).
NSDictionary *BoloBeatCheck(NSString *wavPath, NSArray<NSDictionary *> *words, NSString *mode) {
    NSData *pcm = ReadWavFloatsAt(wavPath);
    NSUInteger n = 0;
    float *db = pcm ? FrameDb(pcm, &n) : NULL;
    if (!db || !words.count) { free(db); return @{@"items": @[], @"hits": @0, @"total": @0, @"tokens": @[]}; }
    float thr = (float)SpeechThreshold(db, n);
    double need = [mode isEqualToString:@"sections"] ? 1.5 : 0.6;
    // The longest quiet stretch inside [a, b] milliseconds.
    double (^quiet)(double, double) = ^double(double a, double b) {
        long f0 = MAX(0, lround(a / 20)), f1 = MIN((long)n - 1, lround(b / 20));
        long best = 0, run = 0;
        for (long f = f0; f <= f1; f++) { if (db[f] <= thr) { run++; best = MAX(best, run); } else run = 0; }
        return best * 0.02;
    };
    NSMutableArray *items = [NSMutableArray array], *tokens = [NSMutableArray array];
    NSUInteger hits = 0;
    BOOL numbers = [mode isEqualToString:@"numbers"];
    for (NSUInteger i = 0; i < words.count; i++) {
        NSDictionary *w = words[i];
        NSString *t = [Str(w[@"text"]) stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        if (!t.length) continue;
        NSMutableDictionary *tok = [@{@"t": t} mutableCopy];
        double start = [w[@"start"] doubleValue], end = [w[@"end"] doubleValue];
        BOOL check = NO; double sec = 0;
        NSString *(^wordText)(id) = ^NSString *(id x) { return [x[@"text"] isKindOfClass:[NSString class]] ? x[@"text"] : @""; };
        if (numbers && i > 0 && IsNumberAt(words, i, wordText) && !IsNumberAt(words, i - 1, wordText)) {
            // Whisper's word times drift, and it sometimes writes a stray word into a silence, so look at the audio just before the number.
            // Whisper often stretches the number's start back over the pause, so look inside the word too.
            sec = quiet(start - 1500, start + MAX(250, MIN(end - start, 1200)));
            check = YES; tok[@"mark"] = @"beat";
        } else if (!numbers && i + 1 < words.count && EndsSentence(t)) {
            double nextStart = [words[i + 1][@"start"] doubleValue];
            sec = quiet(end - 400, MAX(end, nextStart) + 200);
            check = YES; tok[@"mark"] = @"pause";
        }
        if (check) {
            BOOL hit = sec >= need;
            if (hit) hits++;
            [items addObject:@{@"word": t, @"at": @(start), @"silence": @(round(sec * 10) / 10), @"hit": @(hit)}];
            tok[@"hit"] = @(hit); tok[@"silence"] = @(round(sec * 10) / 10);
        }
        [tokens addObject:tok];
    }
    free(db);
    return @{@"items": items, @"hits": @(hits), @"total": @(items.count), @"tokens": tokens, @"mode": mode ?: @""};
}

NSDictionary *BoloVoiceMetrics(NSString *dir) {
    NSData *mePcm = ReadWavFloatsAt([dir stringByAppendingPathComponent:@"me.wav"]);
    NSUInteger meFrames = 0;
    float *meDb = mePcm ? FrameDb(mePcm, &meFrames) : NULL;
    if (meFrames < 250) { free(meDb); return nil; }   // under 5 s of audio
    NSData *otPcm = ReadWavFloatsAt([dir stringByAppendingPathComponent:@"others.wav"]);
    NSUInteger otFrames = 0;
    float *otDb = otPcm ? FrameDb(otPcm, &otFrames) : NULL;
    NSDictionary *meeting = nil;
    NSData *mj = [NSData dataWithContentsOfFile:[dir stringByAppendingPathComponent:@"meeting.json"]];
    if (mj) meeting = [NSJSONSerialization JSONObjectWithData:mj options:0 error:nil];
    long offFrames = [meeting isKindOfClass:[NSDictionary class]] ? lround([meeting[@"othersOffsetMs"] doubleValue] / 20) : 0;
    NSArray *windows = VoiceWindows(dir, meFrames * 20.0);

    // Speech threshold: 12 dB above the room's noise floor, so a quiet mic and a loud one are treated alike.
    NSMutableData *all = [NSMutableData dataWithBytes:meDb length:meFrames * sizeof(float)];
    float meThr = (float)SpeechThreshold(meDb, meFrames);
    (void)all;
    float otThr = -55.f;
    if (otFrames) { NSMutableData *oa = [NSMutableData dataWithBytes:otDb length:otFrames * sizeof(float)]; otThr = MAX(-60.f, (float)Percentile(oa, 0.15) + 12); }

    // Me
    NSArray *myTurns = Turns(windows, @"Me");
    double words = 0, speaking = 0, pauses = 0, pauseSec = 0;
    NSUInteger trailed = 0, trailChecked = 0;
    NSMutableArray *turnWpm = [NSMutableArray array];
    NSMutableData *loud = [NSMutableData data], *pitches = [NSMutableData data];
    NSMutableArray *myStarts = [NSMutableArray array];
    BOOL *meActive = calloc(meFrames, sizeof(BOOL));
    const float *ms = mePcm.bytes;
    for (NSDictionary *t in myTurns) {
        NSUInteger f0 = (NSUInteger)([t[@"start"] doubleValue] / 20), f1 = (NSUInteger)([t[@"end"] doubleValue] / 20) + 25;
        TurnScan sc = ScanTurn(meDb, meFrames, f0, f1, meThr);
        if (!sc.any) continue;
        [myStarts addObject:@(sc.first)];
        words += [t[@"words"] doubleValue]; speaking += sc.speakingSec; pauses += sc.pauseCount; pauseSec += sc.pauseSec;
        if (sc.speakingSec >= 4 && [t[@"words"] doubleValue] >= 8) [turnWpm addObject:@([t[@"words"] doubleValue] * 60 / sc.speakingSec)];
        NSMutableData *turnLoud = [NSMutableData data];
        for (NSUInteger f = sc.first; f <= sc.last; f++) {
            if (meDb[f] <= meThr) continue;
            meActive[f] = YES;
            [loud appendBytes:&meDb[f] length:sizeof(float)];
            [turnLoud appendBytes:&meDb[f] length:sizeof(float)];
            if ((f + 2) * kVF <= mePcm.length / sizeof(float)) {
                float hz = PitchHz(ms + f * kVF);
                if (hz > 0) [pitches appendBytes:&hz length:sizeof(float)];
            }
        }
        // Trailing off: the last 0.8 s of speech in a longer turn is 6 dB or more below that turn's typical level.
        NSUInteger tn = turnLoud.length / sizeof(float);
        if (sc.speakingSec >= 3 && tn >= 80) {
            const float *tl = turnLoud.bytes;
            double tail = 0; for (NSUInteger k = tn - 40; k < tn; k++) tail += tl[k];
            tail /= 40;
            NSMutableData *copy = [turnLoud mutableCopy];
            trailChecked++;
            if (Percentile(copy, 0.5) - tail >= 6) trailed++;
        }
    }
    NSMutableDictionary *me = [NSMutableDictionary dictionary];
    me[@"speakingSec"] = @(round(speaking));
    me[@"words"] = @(words);
    me[@"turns"] = @(myStarts.count);
    if (speaking >= 10) {
        me[@"wpm"] = @(lround(words * 60 / speaking));
        me[@"pausesPerMin"] = @(round(pauses / (speaking / 60) * 10) / 10);
        me[@"avgPauseSec"] = @(pauses ? round(pauseSec / pauses * 10) / 10 : 0);
    }
    if (turnWpm.count >= 2) me[@"fastestTurnWpm"] = @(lround([[turnWpm valueForKeyPath:@"@max.doubleValue"] doubleValue]));
    if (loud.length / sizeof(float) >= 50) {
        me[@"loudnessDb"] = @(lround(Percentile(loud, 0.5)));
        me[@"loudnessRangeDb"] = @(lround(Percentile(loud, 0.9) - Percentile(loud, 0.1)));
    }
    if (pitches.length / sizeof(float) >= 50) {
        double p10 = Percentile(pitches, 0.1), p50 = Percentile(pitches, 0.5), p90 = Percentile(pitches, 0.9);
        me[@"pitchHz"] = @(lround(p50));
        me[@"pitchRangeSt"] = @(round(12 * log2(p90 / p10) * 10) / 10);
    }
    if (trailChecked) { me[@"trailedTurns"] = @(trailed); me[@"checkedTurns"] = @(trailChecked); }
    // Longest sound held on one breath: voiced frames with gaps of 0.3 s or less (for breath drills like a sustained "ahh").
    {
        NSUInteger best = 0, runStart = 0, lastOn = 0; BOOL in = NO;
        for (NSUInteger f = 0; f < meFrames; f++) {
            if (!meActive[f]) continue;
            if (!in || f - lastOn > 15) { runStart = f; in = YES; }
            lastOn = f;
            best = MAX(best, lastOn - runStart + 1);
        }
        me[@"longestRunSec"] = @(round(best * 0.02 * 10) / 10);
    }

    NSMutableDictionary *result = [@{@"me": me, @"source": [[NSFileManager defaultManager] fileExistsAtPath:[dir stringByAppendingPathComponent:@"segments.json"]] ? @"segments" : @"paragraphs"} mutableCopy];

    // Others and how the two of you fit together
    if (otFrames) {
        BOOL *otActive = calloc(meFrames, sizeof(BOOL));   // on the mic's timeline
        for (NSUInteger f = 0; f < meFrames; f++) {
            long g = (long)f - offFrames;
            otActive[f] = g >= 0 && (NSUInteger)g < otFrames && otDb[g] > otThr;
        }
        double oWords = 0, oSpeaking = 0;
        NSMutableArray *theirStarts = [NSMutableArray array];
        for (NSDictionary *t in Turns(windows, @"Others")) {
            long g0 = lround([t[@"start"] doubleValue] / 20) - offFrames, g1 = lround([t[@"end"] doubleValue] / 20) + 25 - offFrames;
            if (g1 <= 0) continue;
            TurnScan sc = ScanTurn(otDb, otFrames, (NSUInteger)MAX(0, g0), (NSUInteger)MAX(0, g1), otThr);
            if (!sc.any) continue;
            oWords += [t[@"words"] doubleValue]; oSpeaking += sc.speakingSec;
            [theirStarts addObject:@((long)sc.first + offFrames)];
        }
        NSMutableDictionary *others = [@{@"speakingSec": @(round(oSpeaking)), @"words": @(oWords)} mutableCopy];
        if (oSpeaking >= 10) others[@"wpm"] = @(lround(oWords * 60 / oSpeaking));
        result[@"others"] = others;

        // You cut in: you start while they were talking in the previous 0.2 s and they keep going for at least 0.3 s more.
        NSUInteger cutIn = 0, cutOff = 0;
        NSMutableArray *gaps = [NSMutableArray array];
        for (NSNumber *n in myStarts) {
            NSUInteger f = n.unsignedIntegerValue;
            BOOL before = NO; NSUInteger after = 0;
            for (NSUInteger k = f >= 10 ? f - 10 : 0; k < f; k++) if (otActive[k]) before = YES;
            for (NSUInteger k = f; k < MIN(meFrames, f + 25); k++) if (otActive[k]) after++;
            if (before && after >= 15) { cutIn++; continue; }
            // How long you took to answer: their last sound within 3 s before you started.
            for (NSUInteger k = f; k > 0 && f - k < 150; k--) if (otActive[k - 1]) { [gaps addObject:@((f - k) * 0.02)]; break; }
        }
        for (NSNumber *n in theirStarts) {
            long f = n.longValue;
            if (f < 0 || (NSUInteger)f >= meFrames) continue;
            BOOL before = NO; NSUInteger after = 0;
            for (long k = MAX(0, f - 10); k < f; k++) if (meActive[k]) before = YES;
            for (long k = f; k < MIN((long)meFrames, f + 25); k++) if (meActive[k]) after++;
            if (before && after >= 15) cutOff++;
        }
        NSMutableDictionary *rapport = [@{@"youCutIn": @(cutIn), @"theyCutIn": @(cutOff)} mutableCopy];
        if (gaps.count >= 3) rapport[@"responseSec"] = @(round(MedianD(gaps) * 10) / 10);
        if (me[@"wpm"] && others[@"wpm"]) rapport[@"paceRatio"] = @(round([me[@"wpm"] doubleValue] / [others[@"wpm"] doubleValue] * 100) / 100);
        result[@"rapport"] = rapport;
        free(otActive);
    }
    free(meActive); free(meDb); free(otDb);
    return result;
}

// One line for Claude, using only what was measured.
NSString *BoloVoiceSummaryLine(NSDictionary *v) {
    NSDictionary *me = v[@"me"], *ot = v[@"others"], *ra = v[@"rapport"];
    NSMutableArray *parts = [NSMutableArray array];
    if (me[@"wpm"]) [parts addObject:[NSString stringWithFormat:@"pace %@ words per minute while speaking%@%@", me[@"wpm"],
                                      ot[@"wpm"] ? [NSString stringWithFormat:@" (the others: %@)", ot[@"wpm"]] : @"",
                                      me[@"fastestTurnWpm"] ? [NSString stringWithFormat:@", fastest turn %@", me[@"fastestTurnWpm"]] : @""]];
    if (me[@"pausesPerMin"]) [parts addObject:[NSString stringWithFormat:@"%@ deliberate pauses (0.5 to 3 s) per speaking minute, average %@ s", me[@"pausesPerMin"], me[@"avgPauseSec"]]];
    if (me[@"pitchRangeSt"]) [parts addObject:[NSString stringWithFormat:@"pitch variety %@ semitones between his low and high (median %@ Hz)", me[@"pitchRangeSt"], me[@"pitchHz"]]];
    if (me[@"loudnessRangeDb"]) [parts addObject:[NSString stringWithFormat:@"volume range %@ dB", me[@"loudnessRangeDb"]]];
    if (me[@"checkedTurns"]) [parts addObject:[NSString stringWithFormat:@"trailed off in volume at the end of %@ of %@ longer turns", me[@"trailedTurns"], me[@"checkedTurns"]]];
    if (ra) [parts addObject:[NSString stringWithFormat:@"he started talking over others %@ times, others talked over him %@ times%@", ra[@"youCutIn"], ra[@"theyCutIn"],
                              ra[@"responseSec"] ? [NSString stringWithFormat:@", median %@ s before answering", ra[@"responseSec"]] : @""]];
    return [parts componentsJoinedByString:@"; "];
}

#pragma mark - Coaching path

static const NSUInteger kBaselineMeetings = 3, kGraduateStreak = 3;
static const double kGraduateScore = 7;

static NSDate *FolderDate(NSString *name) {
    if (name.length < 15) return nil;
    NSDateFormatter *f = [NSDateFormatter new]; f.dateFormat = @"yyyy-MM-dd HHmm";
    f.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    return [f dateFromString:[name substringToIndex:15]];
}

NSArray<NSDictionary *> *BoloLoadCoachHistory(NSString *notesFolder) {
    NSMutableArray *out = [NSMutableArray array];
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *name in [fm contentsOfDirectoryAtPath:notesFolder error:nil]) {
        NSDate *date = FolderDate(name);
        if (!date) continue;
        NSString *dir = [notesFolder stringByAppendingPathComponent:name];
        NSString *app = [[name substringFromIndex:15] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        NSString *type = BoloMeetingTypeInDir(dir, app);
        NSData *d = [NSData dataWithContentsOfFile:[dir stringByAppendingPathComponent:@"coach.json"]];
        id r = d ? [NSJSONSerialization JSONObjectWithData:d options:0 error:nil] : nil;
        if (![r isKindOfClass:[NSDictionary class]]) continue;
        [out addObject:@{@"dir": dir, @"date": date, @"type": type, @"report": r}];
    }
    [out sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) { return [a[@"date"] compare:b[@"date"]]; }];
    return out;
}

static NSNumber *ScoreIn(NSDictionary *report, NSString *key) {
    for (NSDictionary *s in report[@"skills"])
        if ([s[@"key"] isEqualToString:key] && [s[@"score"] isKindOfClass:[NSNumber class]]) return s[@"score"];
    return nil;
}

static double Avg(NSArray<NSNumber *> *a) { return a.count ? [[a valueForKeyPath:@"@avg.doubleValue"] doubleValue] : 0; }
static NSNumber *Round1(double v) { return @(round(v * 10) / 10); }

NSDictionary *BoloAdvanceCoachPath(NSArray<NSDictionary *> *history, NSDate *now) {
    // Only meetings that count toward your skills: coached, as a type that's scored.
    NSMutableArray *rows = [NSMutableArray array];
    for (NSDictionary *h in history) {
        NSString *type = h[@"type"];
        if (!BoloMeetingTypeIsCoached(type) || [type isEqualToString:@"webinar"]) continue;
        [rows addObject:h];
    }
    NSMutableDictionary<NSString *, NSMutableArray *> *all = [NSMutableDictionary dictionary];   // every score so far, per skill
    NSMutableArray *focus = [NSMutableArray array], *graduated = [NSMutableArray array];

    // The weakest skill not yet worked on, judged on skills scored at least twice when possible.
    NSString *(^pickNext)(void) = ^NSString *{
        NSMutableSet *taken = [NSMutableSet set];
        for (NSDictionary *f in focus) [taken addObject:f[@"skill"]];
        for (NSDictionary *g in graduated) [taken addObject:g[@"skill"]];
        for (NSUInteger minCount = 2; minCount >= 1; minCount--) {
            NSString *best = nil; double bestAvg = 99;
            for (NSArray *k in BoloCoachSkills()) {
                NSArray *sc = all[k[0]];
                if ([taken containsObject:k[0]] || sc.count < minCount) continue;
                if (Avg(sc) < bestAvg) { bestAvg = Avg(sc); best = k[0]; }
            }
            if (best) return best;
        }
        return nil;
    };

    NSUInteger seen = 0;
    for (NSDictionary *row in rows) {
        NSDictionary *report = row[@"report"];
        seen++;
        // Scores for the current focus skills count toward graduating them.
        for (NSMutableDictionary *f in focus) {
            NSNumber *sc = ScoreIn(report, f[@"skill"]);
            if (sc) [f[@"scores"] addObject:sc];
        }
        for (NSArray *k in BoloCoachSkills()) {
            NSNumber *sc = ScoreIn(report, k[0]);
            if (!sc) continue;
            if (!all[k[0]]) all[k[0]] = [NSMutableArray array];
            [all[k[0]] addObject:sc];
        }
        // A skill graduates after three scored meetings in a row at 7 or above while it was a focus.
        for (NSMutableDictionary *f in [focus copy]) {
            NSArray *sc = f[@"scores"];
            if (sc.count < kGraduateStreak) continue;
            NSArray *last = [sc subarrayWithRange:NSMakeRange(sc.count - kGraduateStreak, kGraduateStreak)];
            if ([[last valueForKeyPath:@"@min.doubleValue"] doubleValue] >= kGraduateScore) {
                [graduated addObject:@{@"skill": f[@"skill"], @"on": row[@"date"], @"from": f[@"startScore"], @"to": Round1(Avg(last))}];
                [focus removeObject:f];
            }
        }
        // Your baseline is set after three coached meetings; from then on there are always up to two focus skills.
        if (seen >= kBaselineMeetings) {
            while (focus.count < 2) {
                NSString *next = pickNext();
                if (!next) break;
                [focus addObject:[@{@"skill": next, @"since": row[@"date"], @"startScore": Round1(Avg(all[next])),
                                    @"scores": [NSMutableArray array]} mutableCopy]];
            }
        }
    }

    // Weekly check: the last 7 days against everything before, for each focus skill.
    NSDate *weekAgo = [now dateByAddingTimeInterval:-7 * 86400];
    NSUInteger weekMeetings = 0;
    for (NSDictionary *row in rows) if ([row[@"date"] compare:weekAgo] != NSOrderedAscending) weekMeetings++;
    NSMutableArray *weekSkills = [NSMutableArray array];
    for (NSDictionary *f in focus) {
        NSMutableArray *thisWeek = [NSMutableArray array], *before = [NSMutableArray array];
        for (NSDictionary *row in rows) {
            NSNumber *sc = ScoreIn(row[@"report"], f[@"skill"]);
            if (!sc) continue;
            [([row[@"date"] compare:weekAgo] != NSOrderedAscending ? thisWeek : before) addObject:sc];
        }
        NSMutableDictionary *w = [@{@"skill": f[@"skill"], @"thisWeekCount": @(thisWeek.count)} mutableCopy];
        if (thisWeek.count) w[@"thisWeek"] = Round1(Avg(thisWeek));
        if (before.count) w[@"before"] = Round1(Avg(before));
        [weekSkills addObject:w];
    }

    NSMutableArray *focusOut = [NSMutableArray array];
    for (NSDictionary *f in focus) {
        NSArray *sc = f[@"scores"];
        NSUInteger streak = 0;
        for (NSNumber *n in sc.reverseObjectEnumerator) { if (n.doubleValue >= kGraduateScore) streak++; else break; }
        NSUInteger days = (NSUInteger)MAX(0, [now timeIntervalSinceDate:f[@"since"]] / 86400);
        [focusOut addObject:@{@"skill": f[@"skill"], @"since": f[@"since"], @"days": @(days), @"startScore": f[@"startScore"],
                              @"scores": [sc copy], @"latest": sc.lastObject ?: f[@"startScore"], @"streak": @(streak), @"needed": @(kGraduateStreak)}];
    }
    return @{@"stage": seen >= kBaselineMeetings ? @"focus" : @"baseline", @"coached": @(seen), @"baselineNeeded": @(kBaselineMeetings),
             @"focus": focusOut, @"graduated": graduated, @"week": @{@"meetings": @(weekMeetings), @"skills": weekSkills},
             @"graduateScore": @(kGraduateScore)};
}

#pragma mark - Cue cards

// One-line cues drawn from the coaches in Bolo's plan (Abrahams, Van Edwards, Giang, Love, Treasure).
NSString *BoloSkillCue(NSString *skill) {
    NSDictionary *cues = @{
        @"voice": @"Breathe low before you start, and say the last words of each sentence at full volume.",
        @"pace": @"Slow down, and pause one beat before your key point or number.",
        @"structure": @"Point first: what it is, why it matters, what happens next.",
        @"assertive": @"Drop \"I think\", \"just\" and \"maybe\". State the ask plainly.",
        @"warmth": @"Use one person's name, and back one point with a specific number.",
        @"rapport": @"Match the room's pace and energy first, then lift it.",
        @"story": @"Give one specific example instead of a summary.",
        @"composure": @"When pushed, pause, breathe, then answer the question that was asked."};
    return cues[skill] ?: @"";
}

NSString *BoloTypeCue(NSString *type) {
    NSDictionary *cues = @{
        @"leading": @"Say the outcome you want in the first 30 seconds. Close with owners and dates.",
        @"contributing": @"Make one strong point with a number behind it, and build on someone by name.",
        @"listening": @"Note one claim worth a sharp question, and ask it when there's an opening.",
        @"hosting": @"Open with why it matters to them, number your points, and end on one clear ask.",
        @"webinar": @"Write down the one question you'd ask the speaker in Q&A."};
    return cues[type] ?: @"";
}

NSDictionary *BoloCueCard(NSString *type, NSDictionary *path, NSArray<NSDictionary *> *history) {
    if (!BoloMeetingTypeIsCoached(type)) return nil;
    NSMutableArray *lines = [NSMutableArray arrayWithObject:BoloTypeCue(type)];
    if (![type isEqualToString:@"webinar"])
        for (NSDictionary *f in path[@"focus"]) {
            NSString *label = f[@"skill"];
            for (NSArray *k in BoloCoachSkills()) if ([k[0] isEqualToString:f[@"skill"]]) label = k[1];
            [lines addObject:[NSString stringWithFormat:@"%@: %@", label, BoloSkillCue(f[@"skill"])]];
        }
    // The tip from your last meeting of this type, if there was one.
    NSString *lastTip = nil;
    for (NSDictionary *h in history.reverseObjectEnumerator)
        if ([h[@"type"] isEqualToString:type] && [h[@"report"][@"next_time"] length]) { lastTip = h[@"report"][@"next_time"]; break; }
    return @{@"title": [NSString stringWithFormat:@"Before you start: %@", BoloMeetingTypeLabel(type)], @"lines": lines,
             @"lastTip": lastTip ?: @""};
}

#pragma mark - Voice gym

// The warm-up keeps the same seven exercises every day. What changes is the theme (by weekday), which
// version of each exercise you get, the line you read, and the counts, which build through the week
// and reset on Monday. Everything is picked from the date, so a day's warm-up is the same all day.
static NSUInteger DayNumber(NSDate *date) {
    return (NSUInteger)floor([[[NSCalendar currentCalendar] startOfDayForDate:date] timeIntervalSince1970] / 86400.0 + 0.5);
}

static NSUInteger WeekdayIndex(NSDate *date) {   // 0 = Monday
    return ([[NSCalendar currentCalendar] component:NSCalendarUnitWeekday fromDate:date] + 5) % 7;
}

NSDictionary *BoloWarmupTheme(NSDate *date) {
    NSArray *t = @[@{@"id": @"boardroom", @"name": @"Boardroom Monday", @"line": @"Clear, calm, point first. Today's voice is for decisions."},
                   @{@"id": @"story", @"name": @"Storyteller Tuesday", @"line": @"Warm and vivid. Today's voice paints the picture."},
                   @{@"id": @"pitch", @"name": @"Pitch Wednesday", @"line": @"Energy with control. Today's voice sells the idea."},
                   @{@"id": @"calm", @"name": @"Calm Thursday", @"line": @"Low, slow, steady. Today's voice settles the room."},
                   @{@"id": @"bigroom", @"name": @"Big Room Friday", @"line": @"Full voice, every ending landing. Today you fill the room."},
                   @{@"id": @"play", @"name": @"Playful Saturday", @"line": @"Loose and fun. Today you stretch your range."},
                   @{@"id": @"reset", @"name": @"Reset Sunday", @"line": @"Easy and unhurried. Today you reset for the week."}];
    return t[WeekdayIndex(date)];
}

// Counts build through the week: Monday and Tuesday at the base, then a step up, then another.
static NSUInteger WeekStep(NSDate *date) { NSUInteger d = WeekdayIndex(date); return d < 2 ? 0 : d < 4 ? 1 : 2; }

static NSArray<NSString *> *ThreeWaysLines(void) {
    return @[@"Here's what I'm asking for today. Two engineers for six weeks, and we fix the checkout bug for good.",
             @"We hit our number this quarter, and we did it with half the budget we asked for.",
             @"I don't think we should launch on Friday. Here's why, and here's what I'd do instead.",
             @"The customer called back. They want to double the order.",
             @"This is the third time the date has moved, and I want to talk about why.",
             @"Our sign-ups doubled in a week, and nobody on the team saw it coming.",
             @"If we do nothing, we lose the account. If we act today, we keep it.",
             @"Let's start with the one decision we need to make before we leave this room.",
             @"I made a mistake on the forecast, and here is how I'm fixing it.",
             @"Thank you all for staying late. This launch happened because of you.",
             @"We can have it fast, or we can have it right. Today I'm choosing right.",
             @"Three things went well, one thing didn't, and I'll start with the one that didn't.",
             @"The data says one thing. The customers are telling us another.",
             @"I need a yes or a no by Thursday, and I'd like it to be a yes.",
             @"Two years ago this team was four people. Today we're forty.",
             @"Before we argue about the solution, can we agree on the problem?",
             @"Our biggest risk isn't the competition. It's how slowly we decide.",
             @"I'll keep this short: we're on track, under budget, and one week early.",
             @"Here's the honest answer. I don't know yet, and I'll find out by Monday.",
             @"The pilot worked. Now we need to decide if we're brave enough to scale it.",
             @"Every minute we save on support is a minute we give back to the customer.",
             @"I'm not asking for more money. I'm asking for a clearer priority.",
             @"This isn't a crisis. It's a deadline, and we know how to meet deadlines.",
             @"Let me tell you about the call that changed my mind.",
             @"We said no to five good ideas this month so we could say yes to one great one.",
             @"If you remember one thing from today, remember this: the customer comes first.",
             @"The plan is simple. Ship it small, learn fast, and then make it big.",
             @"I'd like to hear from someone who hasn't spoken yet.",
             @"We're not behind. We're exactly where a team doing something hard should be.",
             @"Today we celebrate, and tomorrow we start on the next one."];
}

NSArray<NSDictionary *> *BoloGymWarmupForDate(NSDate *date) {
    NSUInteger day = DayNumber(date), step = WeekStep(date);
    NSUInteger beIns[3] = {4, 4, 5}, beOuts[3] = {6, 7, 8};
    NSUInteger beIn = beIns[step], beOut = beOuts[step];
    NSUInteger box = 4 + step;
    NSString *(^pick)(NSArray *, NSUInteger) = ^NSString *(NSArray *v, NSUInteger i) { return v[(day + i) % v.count]; };
    // The coach voice has one clip per version (and per count level for the two breathing steps).
    NSString *(^voice)(NSString *, NSUInteger, BOOL) = ^NSString *(NSString *k, NSUInteger i, BOOL counted) {
        return counted ? [NSString stringWithFormat:@"%@-v%lu-c%lu", k, (unsigned long)((day + i) % 3), (unsigned long)step]
                       : [NSString stringWithFormat:@"%@-v%lu", k, (unsigned long)((day + i) % 3)];
    };
    NSArray *shake = @[@"Stand up and roll your shoulders. Then arms up overhead, a deep breath in, and let it all out in a big sigh. Twice. Let your jaw hang loose.",
                       @"Stand tall. Shrug your shoulders up to your ears, hold, and drop them. Then arms up, a big breath in, and sigh it all out. Twice.",
                       @"Shake out your hands and arms for ten seconds and roll your neck gently each way. Then arms up, breathe in, and sigh it all out."];
    NSArray *belly = @[[NSString stringWithFormat:@"One hand on your stomach. Breathe in through your nose for %lu so the hand moves out, then out slowly for %lu. Your shoulders stay still.", (unsigned long)beIn, (unsigned long)beOut],
                       [NSString stringWithFormat:@"Picture a balloon low in your belly. In through your nose for %lu to fill it, out through soft lips for %lu to empty it. Shoulders stay down.", (unsigned long)beIn, (unsigned long)beOut],
                       [NSString stringWithFormat:@"One hand on your stomach, one on your chest. In for %lu: only the lower hand moves. Out for %lu on a quiet \"sss\".", (unsigned long)beIn, (unsigned long)beOut]];
    NSArray *boxV = @[[NSString stringWithFormat:@"In for %lu, hold for %lu, out for %lu, hold for %lu. Three rounds. This is the one to use when you're nervous before a big call.", (unsigned long)box, (unsigned long)box, (unsigned long)box, (unsigned long)box],
                      [NSString stringWithFormat:@"Trace a square with your finger as you go: in for %lu along the top, hold for %lu down the side, out for %lu along the bottom, hold for %lu back up. Three rounds.", (unsigned long)box, (unsigned long)box, (unsigned long)box, (unsigned long)box],
                      [NSString stringWithFormat:@"In %lu, hold %lu, out %lu, hold %lu. Three rounds, eyes closed if you can. Picture the start of your next call going calmly.", (unsigned long)box, (unsigned long)box, (unsigned long)box, (unsigned long)box]];
    NSArray *lips = @[@"Buzz your lips like a motorboat, \"brrr\", the way you did as a kid. Then wake up your tongue with an exaggerated \"la-la-la-la\". Finish by rolling an \"rrr\".",
                      @"Motorboat lips while sliding up and down in pitch. Then a crisp \"ta-ka-ta-ka\" ten times. Finish with a rolled \"rrr\", or one more lip buzz.",
                      @"Buzz your lips to a tune you know. Then exaggerate \"la-la-la, ma-ma-ma\" with a big, loose jaw. Finish by rolling an \"rrr\"."];
    NSArray *siren = @[@"Start high on a soft \"wee\" and slide all the way down to a low \"or\": \"weeeee-orrr\". Three or four slow slides.",
                       @"Siren on a gentle \"ng\", as in \"sing\": glide from high to low and back up, like a slow fire engine. Three or four slides.",
                       @"Siren on \"weee-orrr\", then try the same slide on a long \"ooo\". Make each slide a little slower than the last."];
    NSArray *hum = @[@"Hum \"mmm\" at a comfortable low pitch until you feel the buzz in your lips and chest. Then open it out: \"mmm-ah, mmm-ah\".",
                     @"Hum \"mmm\" until you feel the buzz, then open it into words: \"mmm-morning, mmm-money, mmm-many\".",
                     @"Hum a few notes of any song you like, keeping the buzz in your lips and chest. End on an open \"mmm-ah\"."];
    NSArray *lines = ThreeWaysLines();
    NSString *line = lines[day % lines.count];
    return @[
        @{@"name": @"Shake out", @"figure": @"stretch", @"seconds": @30, @"from": @"Julian Treasure", @"how": pick(shake, 0), @"voice": voice(@"shake", 0, NO)},
        @{@"name": @"Belly breathing", @"figure": @"belly", @"seconds": @60, @"from": @"Roger Love", @"how": pick(belly, 1), @"in": @(beIn), @"out": @(beOut), @"voice": voice(@"belly", 1, YES)},
        @{@"name": @"Box breathing", @"figure": @"box", @"seconds": @(box * 4 * 3), @"from": @"Vinh Giang", @"how": pick(boxV, 2), @"count": @(box), @"voice": voice(@"box", 2, YES)},
        @{@"name": @"Lips and tongue", @"figure": @"trill", @"seconds": @30, @"from": @"Julian Treasure", @"how": pick(lips, 0), @"voice": voice(@"lips", 0, NO)},
        @{@"name": @"Siren", @"figure": @"siren", @"seconds": @30, @"from": @"Julian Treasure", @"how": pick(siren, 1), @"voice": voice(@"siren", 1, NO)},
        @{@"name": @"Hum to resonate", @"figure": @"open", @"seconds": @45, @"from": @"", @"how": pick(hum, 2), @"voice": voice(@"hum", 2, NO)},
        @{@"name": @"Say it three ways", @"figure": @"three", @"seconds": @60, @"from": @"", @"voice": @"three",
          @"how": [NSString stringWithFormat:@"Read this aloud three times: flat like a robot, then wildly over the top, then somewhere in between. The last one is your meeting voice.\n\n\"%@\"", line]}];
}

NSArray<NSDictionary *> *BoloGymWarmup(void) { return BoloGymWarmupForDate([NSDate date]); }

// What's different today, in one line for the warm-up card.
NSString *BoloWarmupTwist(NSDate *date) {
    NSUInteger step = WeekStep(date);
    NSString *counts = step == 0 ? @"base counts (Monday resets the week)" : step == 1 ? @"counts one step up" : @"the week's longest counts";
    return [NSString stringWithFormat:@"Today: %@, new versions of each exercise, and a fresh line to read.", counts];
}

// A 30-second optional extra after the warm-up, different each day.
NSDictionary *BoloWarmupBonus(NSDate *date) {
    NSArray *b = @[@{@"title": @"Tongue twister", @"how": @"Say \"Red lorry, yellow lorry\" five times, a little faster each time, with every sound still clean."},
                   @{@"title": @"One-breath count", @"how": @"One deep belly breath, then count out loud as far as you can at an even volume. Remember your number for next time."},
                   @{@"title": @"Three moods", @"how": @"Read \"We moved the launch to Friday\" three times: excited, then worried, then bored."},
                   @{@"title": @"The power pause", @"how": @"Say \"The answer is... yes.\" five times, making the pause a little longer each time."},
                   @{@"title": @"Bad line", @"how": @"Read your phone number slowly, pausing between the groups, as if the line is bad."},
                   @{@"title": @"Moving stress", @"how": @"Say \"I never said she took the money\" seven times, stressing a different word each time."},
                   @{@"title": @"Whisper to full", @"how": @"Say \"Good morning, everyone\" five times, starting as a whisper and growing to full voice."},
                   @{@"title": @"Slow motion", @"how": @"Introduce yourself in one sentence at half your normal speed, every word fully formed."},
                   @{@"title": @"Smile test", @"how": @"Say \"Thanks for joining\" without smiling, then with a big smile. Listen for the difference."},
                   @{@"title": @"Lower and slower", @"how": @"Say \"Let's begin\" three times, each a little lower and slower than the last."},
                   @{@"title": @"Two languages", @"how": @"Say your plan for today in one sentence of Hindi and one of English, at the same calm pace."},
                   @{@"title": @"Borrow a voice", @"how": @"Pick a line from a speaker you admire and say it the way they would."},
                   @{@"title": @"Thirty-second update", @"how": @"Update an imaginary boss on your day: what changed, why it matters, what you need. Thirty seconds, then stop on the last word."}];
    NSUInteger i = (DayNumber(date) * 7 + 3) % b.count;
    NSMutableDictionary *o = [b[i] mutableCopy];
    o[@"voice"] = [NSString stringWithFormat:@"bonus-%lu", (unsigned long)i];
    return o;
}

// A tip card turned over at the end of each warm-up. Normal cards follow the day; rare ones come with streaks.
static NSArray<NSDictionary *> *CardDeck(void) {
    return @[@{@"title": @"Point first", @"body": @"Lead with the answer, then the reason. People listen harder once they know where you're going."},
             @{@"title": @"Land the last word", @"body": @"Most voices drop off at the end of a sentence. Keep the final word as strong as the first."},
             @{@"title": @"Pause before numbers", @"body": @"A beat of silence before a number makes people lean in and remember it."},
             @{@"title": @"Breathe low", @"body": @"A breath into your belly gives you a steadier voice than one into your chest."},
             @{@"title": @"Slow is strong", @"body": @"When you're nervous you speed up. Slowing down sounds more confident than you feel."},
             @{@"title": @"Drop the hedge", @"body": @"\"I think maybe we should\" becomes \"We should\". Same idea, twice the weight."},
             @{@"title": @"Name them", @"body": @"Using someone's name when you build on their point makes them feel heard, and makes you sound sure."},
             @{@"title": @"One idea per sentence", @"body": @"Long chains of \"and\" lose people. Finish the thought, stop, start the next one."},
             @{@"title": @"Questions down, statements down", @"body": @"Ending a statement on a rising note makes it sound like a question. Bring it down to land it."},
             @{@"title": @"Stories beat summaries", @"body": @"\"A customer called on Tuesday\" holds a room better than \"customers are unhappy\"."},
             @{@"title": @"Warm up before big calls", @"body": @"Two minutes of humming and sirens before a meeting wakes your voice up, like stretching before a run."},
             @{@"title": @"Silence is allowed", @"body": @"A three-second pause feels long to you and thoughtful to everyone else."},
             @{@"title": @"Match, then lead", @"body": @"Start at the room's pace and energy, then lift it. Jumping in at full volume pushes people away."},
             @{@"title": @"Say the ask", @"body": @"If you need something, say it in the first thirty seconds. Don't make people guess."},
             @{@"title": @"Smile in your voice", @"body": @"People can hear a smile on a call even when they can't see it."},
             @{@"title": @"Water, not coffee", @"body": @"A sip of water before speaking helps your voice more than another coffee."},
             @{@"title": @"Stress the key word", @"body": @"In every sentence one word matters most. Give it a little more weight and the meaning gets clearer."},
             @{@"title": @"Own the mistake", @"body": @"\"I got this wrong, here's the fix\" earns more trust than a long explanation."},
             @{@"title": @"Close with owners", @"body": @"End meetings by saying who does what by when. It's the line people remember."},
             @{@"title": @"Lower your pitch a touch", @"body": @"Speaking from the bottom of your comfortable range sounds calmer, not fake."},
             @{@"title": @"Three is a pattern", @"body": @"Group points in threes. It's easy to follow and easy to remember."},
             @{@"title": @"Answer, then stop", @"body": @"After you answer a question, stop talking. Over-explaining sounds like doubt."},
             @{@"title": @"Your opening line", @"body": @"Plan the first sentence of every important call. The rest flows easier once you've started well."},
             @{@"title": @"Listen to yourself", @"body": @"Record one minute of a call each week and listen back. It's the fastest way to improve."}];
}

static NSArray<NSDictionary *> *RareCards(void) {
    return @[@{@"title": @"Rare: the seven-day voice", @"body": @"A week in a row. Your voice is a muscle, and you've trained it every day. This is how habits start.", @"streak": @7},
             @{@"title": @"Rare: two weeks strong", @"body": @"Fourteen days. Most people never get here. Your warm-up is now part of who you are.", @"streak": @14},
             @{@"title": @"Rare: the thirty-day speaker", @"body": @"A month without a break. Listen to a call from your first week and hear how far you've come.", @"streak": @30}];
}

NSDictionary *BoloWarmupCard(NSDate *date, NSUInteger streak) {
    for (NSDictionary *r in RareCards()) if (streak == [r[@"streak"] unsignedIntegerValue]) return [r dictionaryWithValuesForKeys:@[@"title", @"body"]];
    NSArray *deck = CardDeck();
    return deck[(DayNumber(date) * 5 + 1) % deck.count];
}

// How many of the deck's cards you've turned over, from the days you warmed up.
NSDictionary *BoloWarmupCollection(NSArray<NSDictionary *> *log) {
    NSMutableSet *seen = [NSMutableSet set], *days = [NSMutableSet set];
    NSUInteger n = CardDeck().count;
    for (NSDictionary *e in log) {
        if (![e[@"kind"] isEqualToString:@"warmup"] || ![e[@"date"] isKindOfClass:[NSDate class]]) continue;
        NSUInteger d = DayNumber(e[@"date"]);
        if ([days containsObject:@(d)]) continue;
        [days addObject:@(d)];
        [seen addObject:@((d * 5 + 1) % n)];
    }
    return @{@"collected": @(seen.count), @"total": @(n)};
}

// Bolo's own practice passages and prompts (written for Bolo, not quoted from anyone).
static NSArray *ReadPassages(void) {
    return @[[@"Last quarter we grew active users by eighteen percent. Most of that came from one change: we cut the sign-up form from nine fields to three. "
              stringByAppendingString:@"Every step we remove brings more people in, so this quarter we're going after the next three steps."],
             [@"Here's what I'm asking for today. Two engineers for six weeks. In return, we fix the checkout bug that costs us about forty orders a day. "
              stringByAppendingString:@"That's money we're leaving on the table, and it's fixable."],
             [@"Three things happened this week. The beta went out on time. Two customers asked for a refund, and we learned why. "
              stringByAppendingString:@"And we found the one screen where most people give up. Next week, we fix that screen."]];
}

static NSArray *FallbackQuestions(void) {
    return @[@"Why should we prioritise this over everything else on the roadmap this quarter?",
             @"What's the biggest risk in this plan, and what are we doing about it?",
             @"Can you give us a quick update on where the launch stands?",
             @"If we had half the time, what would you cut?",
             @"How do we know customers actually want this?"];
}

static NSArray *FallbackHedges(void) {
    return @[@"I think maybe we could possibly look at moving the launch, if that's okay with everyone?",
             @"I just feel like the pricing might be kind of high, but I'm not really sure.",
             @"Sorry, this might be a silly question, but should we maybe test this first?"];
}

// Questions other people asked in your recent meetings: real practice material. Personal calls are skipped.
static NSArray<NSString *> *MeetingQuestions(NSArray<NSDictionary *> *history) {
    NSMutableArray *qs = [NSMutableArray array];
    NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:@"(?m)^\\*{0,2}\\[\\d\\d:\\d\\d:\\d\\d\\] Others:\\*{0,2} (.+)$" options:0 error:nil];
    NSRegularExpression *qre = [NSRegularExpression regularExpressionWithPattern:@"[^.!?]+\\?" options:0 error:nil];   // each question on its own
    for (NSDictionary *h in history.reverseObjectEnumerator) {
        if (!BoloMeetingTypeIsCoached(h[@"type"])) continue;
        NSString *md = [NSString stringWithContentsOfFile:[h[@"dir"] stringByAppendingPathComponent:@"transcript.md"] encoding:NSUTF8StringEncoding error:nil];
        for (NSTextCheckingResult *m in [re matchesInString:md ?: @"" options:0 range:NSMakeRange(0, md.length)]) {
            NSString *para = [md substringWithRange:[m rangeAtIndex:1]];
            for (NSTextCheckingResult *q in [qre matchesInString:para options:0 range:NSMakeRange(0, para.length)]) {
                NSString *t = [[para substringWithRange:q.range] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
                if ([t hasSuffix:@"?"] && BoloWordCount(t) >= 5 && ![qs containsObject:t]) [qs addObject:t];
            }
        }
        if (qs.count >= 12) break;
    }
    return qs;
}

static NSArray<NSString *> *HedgedLinesFromReports(NSArray<NSDictionary *> *history) {
    NSMutableArray *out = [NSMutableArray array];
    for (NSDictionary *h in history.reverseObjectEnumerator)
        for (NSDictionary *m in h[@"report"][@"moments"])
            if ([m[@"skill"] isEqualToString:@"assertive"] && [m[@"said"] length] && ![out containsObject:m[@"said"]]) [out addObject:m[@"said"]];
    return out;
}

NSDictionary *BoloGymRep(NSString *skill, NSArray<NSDictionary *> *history, NSUInteger index) {
    NSArray *passages = ReadPassages();
    NSString *passage = passages[index % passages.count];
    if ([skill isEqualToString:@"pace"])
        return @{@"skill": skill, @"title": @"Read at a steady pace", @"limit": @60, @"needsClaude": @NO, @"source": @"Bolo passage",
                 @"how": @"Read this aloud as if presenting it. Aim for an easy pace, and pause for a beat before each number.", @"prompt": passage};
    if ([skill isEqualToString:@"voice"])
        return @{@"skill": skill, @"title": @"Melody read", @"limit": @60, @"needsClaude": @NO, @"source": @"Bolo passage",
                 @"how": @"Read this aloud with more rise and fall than feels natural, and land the last word of every sentence at full volume.", @"prompt": passage};
    if ([skill isEqualToString:@"assertive"]) {
        NSArray *real = HedgedLinesFromReports(history);
        NSArray *pool = real.count ? real : FallbackHedges();
        return @{@"skill": skill, @"title": @"Say it without the hedges", @"limit": @30, @"needsClaude": @YES,
                 @"source": real.count ? @"From your meetings" : @"Bolo example",
                 @"how": @"Here's a hedged line. Say what it means again, out loud, as one plain sentence with no \"I think\", \"just\", \"maybe\" or apology.",
                 @"prompt": pool[index % pool.count]};
    }
    if ([skill isEqualToString:@"warmth"])
        return @{@"skill": skill, @"title": @"Acknowledge and get specific", @"limit": @45, @"needsClaude": @YES, @"source": @"Bolo scenario",
                 @"how": @"Respond out loud. Name the person, say what they did well, and add one specific number or next step.",
                 @"prompt": @[@"Priya just shared that her test cut support tickets from 120 a week to 80.",
                              @"Arjun stayed late to get the release out after two failed builds.",
                              @"The design team's new onboarding flow raised completion from 40 percent to 55 percent."][index % 3]};
    if ([skill isEqualToString:@"rapport"])
        return @{@"skill": skill, @"title": @"Build on what they said", @"limit": @45, @"needsClaude": @YES, @"source": @"Bolo scenario",
                 @"how": @"Respond out loud. First reflect their point back in your own words, then build on it, then add your view.",
                 @"prompt": @[@"A colleague says: \"I'm worried we're moving too fast and quality will slip.\"",
                              @"Sales says: \"Customers keep asking for the export feature, and we keep pushing it out.\"",
                              @"An engineer says: \"Honestly, the deadline was set before anyone looked at the work.\""][index % 3]};
    if ([skill isEqualToString:@"story"])
        return @{@"skill": skill, @"title": @"Sixty-second story", @"limit": @75, @"needsClaude": @YES, @"source": @"Bolo prompt",
                 @"how": @"Tell it out loud. One specific moment, what you saw and felt, and end on the lesson. Tell it as if you are back in that moment.",
                 @"prompt": @[@"A time a product decision surprised you.", @"A customer conversation that changed your mind.",
                              @"A launch that went wrong, and what you'd do differently."][index % 3]};
    if ([skill isEqualToString:@"composure"])
        return @{@"skill": skill, @"title": @"Handle the pushback", @"limit": @45, @"needsClaude": @YES, @"source": @"Bolo scenario",
                 @"how": @"Breathe once, then answer calmly. Acknowledge the concern, give your evidence, and say what you'll do next.",
                 @"prompt": @[@"Someone senior says: \"I don't buy these numbers. Where did they come from?\"",
                              @"A stakeholder says: \"This is the third delay. Why should I believe this date?\"",
                              @"Finance says: \"We can't justify this spend. Convince me.\""][index % 3]};
    // structure, and the default
    NSArray *real = MeetingQuestions(history);
    NSArray *pool = real.count ? real : FallbackQuestions();
    return @{@"skill": @"structure", @"title": @"Answer on the spot", @"limit": @60, @"needsClaude": @YES,
             @"source": real.count ? @"Asked in your meetings" : @"Bolo question",
             @"how": @"Answer out loud in under a minute: what your answer is, why it matters, and what happens next.",
             @"prompt": pool[index % pool.count]};
}

NSArray<NSDictionary *> *BoloGymTargets(NSString *skill, NSDictionary *voice, NSString *transcript, double seconds, double limit) {
    NSDictionary *me = voice[@"me"];
    NSMutableArray *t = [NSMutableArray array];
    if ([skill isEqualToString:@"pace"] && me[@"wpm"]) {
        double w = [me[@"wpm"] doubleValue];
        [t addObject:@{@"label": @"Pace", @"value": [NSString stringWithFormat:@"%.0f wpm", w], @"target": @"130 to 170", @"met": @(w >= 130 && w <= 170)}];
    }
    if (([skill isEqualToString:@"pace"] || [skill isEqualToString:@"composure"]) && me[@"pausesPerMin"]) {
        double p = [me[@"pausesPerMin"] doubleValue];
        [t addObject:@{@"label": @"Pauses", @"value": [NSString stringWithFormat:@"%.1f / min", p], @"target": @"2 or more", @"met": @(p >= 2)}];
    }
    if ([skill isEqualToString:@"voice"] && me[@"pitchRangeSt"]) {
        double st = [me[@"pitchRangeSt"] doubleValue];
        [t addObject:@{@"label": @"Pitch variety", @"value": [NSString stringWithFormat:@"%.1f semitones", st], @"target": @"6 or more", @"met": @(st >= 6)}];
    }
    if ([skill isEqualToString:@"voice"] && me[@"checkedTurns"]) {
        int tr = [me[@"trailedTurns"] intValue];
        [t addObject:@{@"label": @"Trailing off", @"value": tr ? @"yes" : @"no", @"target": @"no", @"met": @(tr == 0)}];
    }
    if (transcript.length) {
        NSUInteger h = [BoloTranscriptStats([NSString stringWithFormat:@"**[00:00:00] Me:** %@", transcript])[@"hedges"] unsignedIntegerValue];
        [t addObject:@{@"label": @"Hedges", @"value": [NSString stringWithFormat:@"%lu", (unsigned long)h], @"target": @"0", @"met": @(h == 0)}];
    }
    if (limit > 0) [t addObject:@{@"label": @"Time", @"value": [NSString stringWithFormat:@"%.0f s", seconds],
                                  @"target": [NSString stringWithFormat:@"under %.0f s", limit], @"met": @(seconds <= limit + 2)}];
    return t;
}

NSString *BoloBBGRubric(void) {
    return @"This exercise uses Yue Zhao's 'Be brief. Be brilliant. Be gone.' Brief: one takeaway or ask up front, from the listener's point of view, "
           @"no chronology or narrating what they did. Brilliant: tied to what the listener cares about most (the so-what of the so-what), and for an ask, "
           @"widened to what a leader weighs: other teams, the longer term, customers. Gone: stops cleanly once the point lands, with a next step; no "
           @"details tacked on after the answer. For an update, the shape is what changed, why it matters, what I need, about 30 seconds. "
           @"Score against this and name which of the three parts to fix.\n";
}

NSDictionary *BoloCoachRep(BoloConfig *cfg, NSDictionary *rep, NSString *transcript, NSString *measured, NSString **errorOut) {
    NSString *skillName = rep[@"skill"];
    for (NSArray *k in BoloCoachSkills()) if ([k[0] isEqualToString:rep[@"skill"]]) skillName = k[1];
    NSString *prompt = [NSString stringWithFormat:
        @"You are {NAME}'s executive communication coach. They just did a short spoken practice rep; their words (transcribed, possibly "
        @"with small errors) arrive on standard input.\n{ABOUT}{LANG}"
        @"Skill being practised: %@.\nExercise: %@. Instructions they were given: %@\nPrompt: %@\n%@\n"
        @"Reply with ONE JSON object only: {\"score\": 1-10 for this skill in this rep (5 typical, 8 clearly strong), "
        @"\"worked\": \"one short sentence on what worked\", \"fix\": \"one short sentence on the single biggest fix\", "
        @"\"better\": \"a stronger version they could say, in their own content, short enough to say in under %@ seconds\"}. "
        @"Build 'better' only from the options, facts and opinions they actually said: never invent numbers, names, actions or commitments. "
        @"Where the answer needs something they didn't give, leave a slot like [number], [next step] or [date]. Speak to them as 'you'.%@",
        skillName, rep[@"title"], rep[@"how"], rep[@"prompt"],
        [([rep[@"framework"] isEqualToString:@"bbg"] ? BoloBBGRubric() : @"") stringByAppendingString:measured.length ? [@"Measured from their audio: " stringByAppendingString:measured] : @""],
        rep[@"limit"], BoloHumanStyle()];
    prompt = BoloPersonalize(cfg, prompt);
    NSString *reply = AskClaude(cfg, cfg.coachModel.length ? cfg.coachModel : cfg.claudeModel, prompt, transcript, 180, errorOut);
    if (!reply) return nil;
    NSRange o = [reply rangeOfString:@"{"], c = [reply rangeOfString:@"}" options:NSBackwardsSearch];
    if (o.location == NSNotFound || c.location == NSNotFound || c.location < o.location) { if (errorOut) *errorOut = @"Claude's reply wasn't in the expected format"; return nil; }
    id j = [NSJSONSerialization JSONObjectWithData:[[reply substringWithRange:NSMakeRange(o.location, c.location - o.location + 1)] dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
    if (![j isKindOfClass:[NSDictionary class]]) { if (errorOut) *errorOut = @"Claude's reply wasn't in the expected format"; return nil; }
    double sc = [j[@"score"] isKindOfClass:[NSNumber class]] ? [j[@"score"] doubleValue] : 0;
    return @{@"score": sc >= 1 && sc <= 10 ? @(round(sc)) : [NSNull null], @"worked": BoloHumanizeText(Str(j[@"worked"])), @"fix": BoloHumanizeText(Str(j[@"fix"])), @"better": BoloHumanizeText(Str(j[@"better"]))};
}

#pragma mark Gym log

static NSString *GymLogPath(void) { return [[BoloConfig supportDir] stringByAppendingPathComponent:@"gym.jsonl"]; }

void BoloAppendGymLog(NSDictionary *entry, NSString *path) {
    NSMutableDictionary *e = [entry mutableCopy];
    if ([e[@"date"] isKindOfClass:[NSDate class]]) e[@"date"] = [[NSISO8601DateFormatter new] stringFromDate:e[@"date"]];
    NSData *line = [NSJSONSerialization dataWithJSONObject:e options:0 error:nil];
    if (!line) return;
    NSString *p = path ?: GymLogPath();
    if (![[NSFileManager defaultManager] fileExistsAtPath:p]) [[NSData data] writeToFile:p atomically:YES];
    NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:p];
    [fh seekToEndOfFile];
    [fh writeData:line];
    [fh writeData:[@"\n" dataUsingEncoding:NSUTF8StringEncoding]];
    [fh closeFile];
}

NSArray<NSDictionary *> *BoloLoadGymLog(NSString *path) {
    NSString *text = [NSString stringWithContentsOfFile:path ?: GymLogPath() encoding:NSUTF8StringEncoding error:nil];
    NSISO8601DateFormatter *iso = [NSISO8601DateFormatter new];
    NSMutableArray *out = [NSMutableArray array];
    for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
        if (!line.length) continue;
        id j = [NSJSONSerialization JSONObjectWithData:[line dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
        if (![j isKindOfClass:[NSDictionary class]]) continue;
        NSDate *d = [iso dateFromString:Str(j[@"date"])];
        if (!d) continue;
        NSMutableDictionary *e = [j mutableCopy];
        e[@"date"] = d;
        [out addObject:e];
    }
    return out;
}

NSDictionary *BoloGymProgress(NSArray<NSDictionary *> *log, NSDate *now) {
    NSCalendar *cal = [NSCalendar currentCalendar];
    NSDate *today = [cal startOfDayForDate:now];
    NSMutableSet *warmDays = [NSMutableSet set];
    NSMutableDictionary<NSString *, NSMutableArray *> *reps = [NSMutableDictionary dictionary];
    NSUInteger repsThisWeek = 0;
    for (NSDictionary *e in log) {
        NSDate *day = [cal startOfDayForDate:e[@"date"]];
        if ([e[@"kind"] isEqualToString:@"warmup"]) [warmDays addObject:day];
        if ([e[@"kind"] isEqualToString:@"rep"] && Str(e[@"skill"]).length) {
            if (!reps[e[@"skill"]]) reps[e[@"skill"]] = [NSMutableArray array];
            [reps[e[@"skill"]] addObject:e];
            if ([now timeIntervalSinceDate:e[@"date"]] < 7 * 86400) repsThisWeek++;
        }
    }
    // Streak: consecutive days with a warm-up, counting back from today (or yesterday, if today isn't done yet).
    NSUInteger streak = 0;
    NSDate *d = [warmDays containsObject:today] ? today : [cal dateByAddingUnit:NSCalendarUnitDay value:-1 toDate:today options:0];
    while ([warmDays containsObject:d]) { streak++; d = [cal dateByAddingUnit:NSCalendarUnitDay value:-1 toDate:d options:0]; }
    NSMutableArray *week = [NSMutableArray array];   // oldest first, ending today
    for (NSInteger i = 6; i >= 0; i--) [week addObject:@([warmDays containsObject:[cal dateByAddingUnit:NSCalendarUnitDay value:-i toDate:today options:0]])];
    return @{@"streak": @(streak), @"warmupToday": @([warmDays containsObject:today]), @"warmupWeek": week,
             @"repsThisWeek": @(repsThisWeek), @"reps": reps};
}

#pragma mark - Gym paths

// Lesson: {"id", "title", "skill", "how", "prompts": [..], "limit", "needsClaude", "transcribe", "targets": spec, "pass": {"minTargets"} or {"minScore"}, "checkpoint"}
// Target spec keys: wpm [lo, hi], pauses (min per min), pitch (min semitones), noTrail, held (min s on one breath),
// steady (max dB volume range), varied (min dB volume range), hedges (max).
static NSDictionary *L(NSString *ident, NSString *title, NSString *skill, NSString *how, NSArray *prompts, int limit,
                       BOOL claude, NSDictionary *targets, NSDictionary *pass) {
    return @{@"id": ident, @"title": title, @"skill": skill, @"how": how, @"prompts": prompts, @"limit": @(limit),
             @"needsClaude": @(claude), @"transcribe": @YES, @"targets": targets ?: @{}, @"pass": pass, @"checkpoint": @NO};
}
static NSDictionary *Hum(NSDictionary *lesson) { NSMutableDictionary *m = [lesson mutableCopy]; m[@"transcribe"] = @NO; return m; }
static NSDictionary *CP(NSDictionary *lesson) { NSMutableDictionary *m = [lesson mutableCopy]; m[@"checkpoint"] = @YES; return m; }
// A delivery cue drawn on the script: where to pause or what to stress (see BoloScriptCues).
static NSDictionary *Cue(NSDictionary *lesson, NSString *cue) { NSMutableDictionary *m = [lesson mutableCopy]; m[@"cue"] = cue; return m; }
// Lessons built on Yue Zhao's "Be brief. Be brilliant. Be gone." The coach scores them against it.
static NSDictionary *BBG(NSDictionary *lesson) { NSMutableDictionary *m = [lesson mutableCopy]; m[@"framework"] = @"bbg"; return m; }
// The timed ones also fail on time and check for a clean finish: running long or trailing into "so yeah" is the opposite of "be gone".
static NSDictionary *BBGTimed(NSDictionary *lesson) {
    NSMutableDictionary *m = [BBG(lesson) mutableCopy];
    m[@"strictTime"] = @YES;
    NSMutableDictionary *t = [m[@"targets"] mutableCopy] ?: [NSMutableDictionary dictionary];
    t[@"cleanExit"] = @YES; m[@"targets"] = t;
    return m;
}

// The paths that open up from your meetings. Same lesson shape as voice and career:
// measured lessons (claude NO) check the audio, coached ones (claude YES) are scored by Claude.
static NSArray *LockedPaths(NSArray *pas, NSString *talk1, NSString *talk2, NSString *talk3) {
    NSDictionary *pass2 = @{@"minTargets": @2}, *passAll = @{@"minTargets": @99}, *pass3 = @{@"minTargets": @3};
    NSDictionary *s6 = @{@"minScore": @6}, *s7 = @{@"minScore": @7};
    NSDictionary *h2 = @{@"hedges": @2};
    NSArray *presenting = @[
        @{@"id": @"p1", @"name": @"Open strong", @"lessons": @[
            L(@"p1.1", @"The first sentence", @"structure", @"Open with one sentence that says why the room should care. No thank-yous, no agenda.",
              @[@"Open a five-minute update on your team's quarter.", @"Open a demo of something you built.", @"Open a talk at a team offsite."], 45, YES, h2, s6),
            L(@"p1.2", @"Open with a question", @"structure", @"Open with a question the room actually wants answered, then promise the answer.",
              @[@"Open a talk about why a project slipped.", @"Open a pitch for a new tool."], 45, YES, h2, s6),
            L(@"p1.3", @"Open with a moment", @"story", @"Open with one specific moment: where you were and what happened. Then give the point.",
              @[@"Open a talk about a customer problem you solved.", @"Open a talk about a lesson from a launch."], 60, YES, h2, s6),
            L(@"p1.4", @"Say what's coming", @"structure", @"After your opening line, give a three-part map in one sentence, then start part one.",
              @[@"A talk on your plan for next quarter.", @"A talk on how your team works."], 60, YES, h2, s6),
            CP(L(@"p1.cp", @"Checkpoint: the first minute", @"structure", @"The first minute of a talk you might really give: hook, why it matters, the map.",
                 @[@"The opening of your next big presentation."], 75, YES, h2, s7))]},
        @{@"id": @"p2", @"name": @"Signposts and flow", @"lessons": @[
            L(@"p2.1", @"Number your points", @"structure", @"Make three points and number them out loud: first, second, finally.",
              @[@"Three things that went well this month.", @"Three reasons to pick your plan."], 60, YES, h2, s6),
            L(@"p2.2", @"Bridges, not \"next slide\"", @"structure", @"Move between two ideas with one sentence that links them. Never say \"next slide\".",
              @[@"From last quarter's results to this quarter's plan.", @"From the problem to your solution."], 60, YES, h2, s6),
            L(@"p2.3", @"One idea per slide", @"structure", @"Talk through one slide: the headline in your first sentence, one supporting detail, then stop.",
              @[@"A slide showing sign-ups by month.", @"A slide with your team's three priorities."], 45, YES, h2, s6),
            Cue(L(@"p2.4", @"Pause between sections", @"pace", @"Read this as a talk. Take a full two-second pause wherever a new idea starts.",
              @[pas[0]], 60, NO, @{@"wpm": @[@120, @160], @"beats": @"sections"}, pass2), @"pauseSections"),
            CP(L(@"p2.cp", @"Checkpoint: a ninety-second talk", @"structure", @"Ninety seconds: a hook, three numbered points with bridges, and a one-line close.",
                 @[@"Why your team's work matters this year."], 100, YES, h2, s7))]},
        @{@"id": @"p3", @"name": @"A voice for the room", @"lessons": @[
            L(@"p3.1", @"Fill the room", @"voice", @"Read as if to the back row: full voice, every ending intact.", @[pas[1]], 60, NO, @{@"noTrail": @YES, @"varied": @12}, passAll),
            Cue(L(@"p3.2", @"Slow for the big idea", @"pace", @"Read it slower than feels natural, with a pause after each sentence.", @[pas[2]], 60, NO, @{@"wpm": @[@120, @150], @"beats": @"sentences"}, pass2), @"pauseSentences"),
            Cue(L(@"p3.3", @"Lift the key line", @"voice", @"Read it and lift the one line that matters most: higher, louder, slower.", @[pas[0]], 60, NO, @{@"pitch": @6, @"varied": @14, @"punch": @6}, pass2), @"liftLine"),
            L(@"p3.4", @"Room voice, no script", @"voice", @"Speak freely in your presenting voice: full, varied, endings landing.", @[talk1], 60, NO, @{@"noTrail": @YES, @"pitch": @5, @"wpm": @[@120, @170]}, pass2),
            CP(L(@"p3.cp", @"Checkpoint: a minute on stage", @"voice", @"A minute unscripted, as if on a stage: easy pace, real pauses, a voice that moves.",
                 @[talk3], 75, NO, @{@"wpm": @[@120, @165], @"pauses": @2, @"pitch": @6, @"noTrail": @YES}, pass3))]},
        @{@"id": @"p4", @"name": @"Handling Q&A", @"lessons": @[
            BBG(L(@"p4.1", @"Repeat, then answer", @"composure", @"Repeat the question in a few words so the room hears it, answer point first, then stop. Breathe and scan the room before you add anything.",
              @[@"Someone asks: \"How long will this take?\"", @"Someone asks: \"What does this cost us?\""], 45, YES, h2, s6)),
            L(@"p4.2", @"The one you can't answer", @"composure", @"Say what you know, say what you don't, and when you'll come back. No bluffing.",
              @[@"Someone asks: \"What's the churn rate for enterprise customers in Europe?\""], 45, YES, h2, s6),
            L(@"p4.3", @"The hostile question", @"composure", @"Stay level. Acknowledge the concern in one line, answer it, and move on.",
              @[@"Someone says: \"Didn't we try this two years ago and fail?\""], 45, YES, h2, s6),
            L(@"p4.4", @"Bring it back", @"structure", @"Answer a side question in two sentences, then steer back to your main point.",
              @[@"Mid-talk, someone asks about a different team's project."], 45, YES, h2, s6),
            CP(L(@"p4.cp", @"Checkpoint: three questions", @"composure", @"Answer all three, one after the other, each in under thirty seconds.",
                 @[@"\"Why now?\" Then: \"What if it fails?\" Then: \"Who else did you consider?\""], 100, YES, h2, s7))]},
        @{@"id": @"p6", @"name": @"Persuade the room", @"lessons": @[
            L(@"p6.1", @"What is, what could be", @"story", @"Go back and forth: how things are today, then how they could be. Two or three swings, ending on the better future.",
              @[@"Pitch a new way of running weekly reviews.", @"Make the case for a new tool to your team."], 60, YES, h2, s6),
            L(@"p6.2", @"Name the villain", @"story", @"Make the problem the enemy, not a person: give it a name the room can rally against together.",
              @[@"A talk about why projects keep slipping.", @"A talk about too many meetings."], 45, YES, h2, s6),
            L(@"p6.3", @"Answer the doubt first", @"composure", @"Raise the strongest objection yourself, before anyone else can, and answer it. The room trusts you more for it.",
              @[@"Propose a bigger budget for your team.", @"Propose changing a process everyone is used to."], 60, YES, h2, s6),
            L(@"p6.4", @"A line they'll repeat", @"structure", @"Make one short, memorable line your key point and say it three times: early, in the middle, and at the close.",
              @[@"A talk asking teams to write things down before meetings."], 75, YES, h2, s6),
            CP(L(@"p6.cp", @"Checkpoint: the persuasive talk", @"story", @"Two minutes: name the villain, swing between today and tomorrow, answer the doubt first, and repeat your line.",
                 @[@"Convince leadership to back a project you believe in."], 130, YES, h2, s7))]},
        @{@"id": @"p5", @"name": @"Close and call to action", @"lessons": @[
            L(@"p5.1", @"Summarise in one line", @"structure", @"Close a talk by saying the whole point in one sentence.",
              @[@"Close your quarterly update.", @"Close a talk on a new process."], 30, YES, h2, s6),
            L(@"p5.2", @"Ask for something", @"assertive", @"End with one clear ask: who should do what, by when.",
              @[@"Close a pitch for budget.", @"Close a talk asking teams to adopt a tool."], 45, YES, h2, s6),
            L(@"p5.3", @"End on a story", @"story", @"Close with a short moment that shows why it matters, then your last line.",
              @[@"Close a talk about a customer-first change."], 60, YES, h2, s6),
            Cue(L(@"p5.4", @"Land the last line", @"voice", @"Read it, and give the final sentence the most weight: slower, lower, no trailing off.",
              @[pas[1]], 45, NO, @{@"noTrail": @YES, @"pauses": @2}, passAll), @"lastLine"),
            CP(L(@"p5.cp", @"Final checkpoint: a three-minute talk", @"structure", @"A full talk: hook, map, three points with bridges, a close and one ask.",
                 @[@"A topic you know well, for a room of fifty people."], 190, YES, h2, s7))]}];

    NSArray *composure = @[
        @{@"id": @"k1", @"name": @"Breathe before you speak", @"lessons": @[
            L(@"k1.1", @"Breathe, then answer", @"composure", @"Take one slow breath before you start. Then answer in three sentences.",
              @[@"\"Why is this late?\"", @"\"Can you walk us through the numbers?\""], 45, YES, h2, s6),
            L(@"k1.2", @"A slow start", @"pace", @"Answer at an easy pace, with a real pause after your first sentence.", @[talk2], 45, NO, @{@"wpm": @[@120, @155], @"pauses": @2}, pass2),
            L(@"k1.3", @"A steady first line", @"voice", @"Read it with a steady volume and every ending landing, as if you were calm.", @[pas[0]], 45, NO, @{@"steady": @12, @"noTrail": @YES}, passAll),
            L(@"k1.4", @"Nervous, but clear", @"composure", @"The CEO just joined the call. Give your update anyway, point first.",
              @[@"Your current project, with the CEO listening."], 60, YES, h2, s6),
            CP(L(@"k1.cp", @"Checkpoint: the calm minute", @"composure", @"A minute on a hard question. Breathe first, stay level, end on what you'll do.",
                 @[@"\"Honestly, why should we keep funding this?\""], 75, YES, h2, s7))]},
        @{@"id": @"k2", @"name": @"When you lose the thread", @"lessons": @[
            L(@"k2.1", @"Buy a beat", @"composure", @"Halfway through, pretend you've lost the thread. Say \"Let me put that simply\" and restart with the point.",
              @[@"Explain why a metric dropped."], 45, YES, h2, s6),
            L(@"k2.2", @"Pause instead of filler", @"pace", @"Speak freely. Where you'd say \"um\" or \"basically\", pause instead.", @[talk1], 60, NO, @{@"pauses": @3, @"hedges": @2}, pass2),
            L(@"k2.3", @"Back to the point", @"structure", @"Start with a detail, notice it, then say \"The point is...\" and land it.",
              @[@"Explain a decision your team made."], 45, YES, h2, s6),
            L(@"k2.4", @"The interruption", @"composure", @"Someone cuts in. Let them finish, thank them in a word, then finish your point.",
              @[@"Mid-answer, someone says: \"Sorry, but that's not what the data shows.\""], 45, YES, h2, s6),
            CP(L(@"k2.cp", @"Checkpoint: recover and land", @"composure", @"Answer, recover from one stumble on purpose, and still end clearly.",
                 @[@"\"What's the one thing you'd change about how we work?\""], 75, YES, h2, s7))]},
        @{@"id": @"k3", @"name": @"Steady under pushback", @"lessons": @[
            L(@"k3.1", @"Agree with what's true", @"composure", @"Agree with the part of the criticism that's fair, then give your view.",
              @[@"\"Your team keeps missing dates.\""], 45, YES, h2, s6),
            L(@"k3.2", @"Don't over-explain", @"composure", @"Answer the challenge in under thirty seconds. One reason, then stop.",
              @[@"\"Why did you pick that vendor?\""], 30, YES, h2, s6),
            L(@"k3.3", @"Hold your position", @"assertive", @"They push twice. Stay polite and keep your recommendation.",
              @[@"\"Are you sure? I really think we should wait.\""], 45, YES, h2, s6),
            L(@"k3.4", @"Pushback in a group", @"composure", @"Three people doubt you at once. Answer the strongest point, not all of them.",
              @[@"\"This won't scale, it's too expensive, and nobody asked for it.\""], 60, YES, h2, s6),
            CP(L(@"k3.cp", @"Checkpoint: the sceptic", @"composure", @"Handle it in under a minute, calm and specific.",
                 @[@"\"I've seen a dozen plans like this. Why is yours different?\""], 75, YES, h2, s7))]},
        @{@"id": @"k4", @"name": @"Put on the spot", @"lessons": @[
            BBG(L(@"k4.1", @"The surprise question", @"structure", @"A leader asks you out of nowhere. Give one takeaway in your first sentence, then hold two seconds of silence instead of adding more.",
              @[@"\"You've been quiet. What do you think?\"", @"\"Quick one: are we on track?\""], 45, YES, @{@"hedges": @2, @"cleanExit": @YES}, s6)),
            L(@"k4.2", @"Give a view", @"assertive", @"Say what you think, plainly, with one reason. No \"it depends\".",
              @[@"\"Should we hire or use contractors?\""], 45, YES, h2, s6),
            L(@"k4.3", @"Speak up uninvited", @"assertive", @"Nobody asked you. Come in with one useful point anyway.",
              @[@"The room is deciding a launch date you think is too early."], 45, YES, h2, s6),
            L(@"k4.4", @"\"I don't know\", well", @"composure", @"Say you don't know without apologising, and say how you'll find out.",
              @[@"\"What will this cost at ten times the users?\""], 30, YES, h2, s6),
            CP(L(@"k4.cp", @"Checkpoint: cold call from the CEO", @"composure", @"A minute, unprepared, clear and calm.",
                 @[@"\"Tell me in a minute what your team is doing and why it matters.\""], 75, YES, h2, s7))]},
        @{@"id": @"k5", @"name": @"High-stakes moments", @"lessons": @[
            L(@"k5.1", @"Giving bad news", @"composure", @"Say the bad news in your first sentence, then what it means and what you'll do.",
              @[@"The launch is slipping by a month."], 60, YES, h2, s6),
            L(@"k5.2", @"Owning a mistake", @"composure", @"Own it plainly, no excuses, and say what changes.",
              @[@"A bug you shipped took the site down for an hour."], 60, YES, h2, s6),
            L(@"k5.3", @"The big opener", @"composure", @"Open the most important talk of your year, calm and clear.",
              @[@"Your opening for a board meeting."], 45, YES, h2, s6),
            L(@"k5.4", @"A calm close", @"voice", @"Read it as if the stakes are high but you are steady: level volume, slow, endings landing.",
              @[pas[2]], 60, NO, @{@"steady": @12, @"wpm": @[@120, @155], @"noTrail": @YES}, pass2),
            CP(L(@"k5.cp", @"Final checkpoint: the hard room", @"composure", @"Two minutes: bad news, a challenge, and your plan, without losing your footing.",
                 @[@"Tell leadership a key customer is leaving, then answer: \"How did we miss this?\""], 130, YES, h2, s7))]}];

    NSArray *clarity = @[
        @{@"id": @"g1", @"name": @"Pace for every ear", @"lessons": @[
            L(@"g1.1", @"Slower than you think", @"pace", @"Read at a pace someone on a bad line, in their second language, could follow.", @[pas[0]], 60, NO, @{@"wpm": @[@115, @150], @"pauses": @2}, pass2),
            Cue(L(@"g1.2", @"Pause between ideas", @"pace", @"Read it with a clear pause at the end of every sentence.", @[pas[1]], 60, NO, @{@"beats": @"sentences", @"wpm": @[@115, @155]}, pass2), @"pauseSentences"),
            L(@"g1.3", @"One idea per sentence", @"structure", @"Explain it in short sentences, one idea each. No long chains of \"and\".",
              @[@"Explain how your product makes money.", @"Explain what your team does."], 60, YES, h2, s6),
            L(@"g1.4", @"Clear pace, no script", @"pace", @"Speak freely at the same clear pace, with pauses.", @[talk1], 60, NO, @{@"wpm": @[@115, @155], @"pauses": @2}, pass2),
            CP(L(@"g1.cp", @"Checkpoint: a minute anyone can follow", @"pace", @"A minute unscripted, clear pace, real pauses.", @[talk2], 75, NO, @{@"wpm": @[@115, @155], @"pauses": @2, @"noTrail": @YES}, pass2))]},
        @{@"id": @"g2", @"name": @"Land your endings", @"lessons": @[
            L(@"g2.1", @"Finish every word", @"voice", @"Read it and say the last sound of every word, especially at the end of a sentence.", @[pas[1]], 60, NO, @{@"noTrail": @YES}, passAll),
            L(@"g2.2", @"The last word counts", @"voice", @"Read it and say each sentence's final word as clearly as its first.", @[pas[2]], 60, NO, @{@"noTrail": @YES, @"steady": @14}, passAll),
            Cue(L(@"g2.3", @"Numbers, clearly", @"pace", @"Read it with a beat of silence before every number (about one second), and say each number slowly.", @[pas[0]], 60, NO, @{@"beats": @"numbers", @"wpm": @[@115, @155]}, pass2), @"beatNumbers"),
            L(@"g2.4", @"Endings, no script", @"voice", @"Speak freely and finish every sentence clearly.", @[talk3], 60, NO, @{@"noTrail": @YES}, passAll),
            CP(L(@"g2.cp", @"Checkpoint: every ending", @"voice", @"A minute unscripted, every sentence landing.", @[talk1], 75, NO, @{@"noTrail": @YES, @"wpm": @[@115, @160], @"pauses": @2}, pass2))]},
        @{@"id": @"g3", @"name": @"Stress the right word", @"lessons": @[
            Cue(L(@"g3.1", @"One key word", @"voice", @"Read it and make one key word in each sentence a little louder and longer.", @[pas[1]], 60, NO, @{@"varied": @14, @"punch": @6}, passAll), @"stressWords"),
            Hum(L(@"g3.2", @"Stress changes meaning", @"voice", @"Say this line five times, stressing a different word each time: \"I didn't say we'd launch on Friday.\"",
                  @[@"\"I didn't say we'd launch on Friday.\""], 45, NO, @{@"pitch": @5, @"varied": @12}, pass2)),
            Cue(L(@"g3.3", @"Names and numbers stand out", @"voice", @"Read it and lift every name and number so it can't be missed.", @[pas[0]], 60, NO, @{@"pitch": @5, @"varied": @12, @"punch": @6}, pass2), @"stressNames"),
            L(@"g3.4", @"Stress, no script", @"voice", @"Speak freely and let the important words stand out.", @[talk2], 60, NO, @{@"pitch": @5, @"varied": @12}, pass2),
            CP(L(@"g3.cp", @"Checkpoint: a lively, clear minute", @"voice", @"A minute unscripted: clear pace, endings landing, key words standing out.",
                 @[talk3], 75, NO, @{@"wpm": @[@115, @160], @"noTrail": @YES, @"pitch": @5}, pass2))]},
        @{@"id": @"g4", @"name": @"Say it plainly", @"lessons": @[
            L(@"g4.1", @"Swap the idiom", @"structure", @"Explain it without idioms or local slang, so anyone in the world could follow.",
              @[@"Explain why the project is delayed.", @"Explain why a deal fell through."], 45, YES, h2, s6),
            L(@"g4.2", @"Check they followed", @"rapport", @"Explain a plan, then check understanding with one specific question, not \"Does that make sense?\"",
              @[@"Explain a new process to a team in another country."], 60, YES, h2, s6),
            L(@"g4.3", @"Spell out the acronym", @"structure", @"Explain something from your work. Say every acronym in full the first time.",
              @[@"Explain your team's main metric to a new partner."], 45, YES, h2, s6),
            BBG(L(@"g4.4", @"The plain summary", @"structure", @"Summarise a long discussion in three short sentences: what we decided, who does what, when. End with what you need from them.",
              @[@"Summarise a planning meeting for people who missed it."], 45, YES, h2, s6)),
            CP(L(@"g4.cp", @"Checkpoint: explain it to anyone", @"structure", @"Explain your work so a smart stranger in another country gets it the first time.",
                 @[@"What you do and why it matters."], 75, YES, h2, s7))]},
        @{@"id": @"g5", @"name": @"Calls across time zones", @"lessons": @[
            L(@"g5.1", @"The clear opener", @"structure", @"Open a call: why we're here, what we need to decide, and how long it'll take.",
              @[@"Open a call with a partner team in another country."], 45, YES, h2, s6),
            L(@"g5.2", @"Confirm next steps", @"structure", @"Close a call by saying each next step, its owner and its date out loud.",
              @[@"Close a call with a client abroad."], 45, YES, h2, s6),
            L(@"g5.3", @"\"Sorry, can you repeat that?\"", @"composure", @"Say it again more simply and more slowly, not louder.",
              @[@"Explain your pricing. Then someone says: \"Sorry, can you repeat that?\""], 60, YES, h2, s6),
            L(@"g5.4", @"Clarity read", @"pace", @"Read it with everything: clear pace, pauses, endings landing.", @[pas[2]], 60, NO, @{@"wpm": @[@115, @155], @"pauses": @2, @"noTrail": @YES}, pass3),
            CP(L(@"g5.cp", @"Final checkpoint: the global update", @"pace", @"Ninety seconds, unscripted: an update for a team spread across countries.",
                 @[@"Your current project, for colleagues in three countries."], 100, NO, @{@"wpm": @[@115, @155], @"pauses": @2, @"noTrail": @YES, @"pitch": @5}, pass3))]}];

    NSArray *sales = @[
        @{@"id": @"s1", @"name": @"Discovery questions", @"lessons": @[
            L(@"s1.1", @"Open questions", @"rapport", @"Ask three open questions about their problem. No yes-or-no questions, no pitching yet.",
              @[@"A first call with a company that might need your product."], 45, YES, h2, s6),
            L(@"s1.2", @"Follow the pain", @"rapport", @"They mention a problem. Ask two follow-ups that dig into it before you say anything about you.",
              @[@"The client says: \"Our reports take forever to put together.\""], 45, YES, h2, s6),
            L(@"s1.3", @"Play it back", @"rapport", @"Sum up what they told you in their own words, and check you got it right.",
              @[@"They said their team wastes Mondays on manual reporting and the boss is unhappy."], 45, YES, h2, s6),
            L(@"s1.4", @"Ask about impact", @"structure", @"Ask what the problem costs them: time, money or people.",
              @[@"The client says their onboarding is \"a bit slow\"."], 45, YES, h2, s6),
            CP(L(@"s1.cp", @"Checkpoint: the discovery call", @"rapport", @"Run the first minute of a discovery call: open, dig, play it back.",
                 @[@"A first call with a prospect who runs a sales team of twenty."], 75, YES, h2, s7))]},
        @{@"id": @"s2", @"name": @"Value in a sentence", @"lessons": @[
            L(@"s2.1", @"The one-line value", @"structure", @"Say what you offer in one sentence: who it's for, what it fixes, the result.",
              @[@"Your product or service."], 30, YES, h2, s6),
            L(@"s2.2", @"Use their words", @"rapport", @"Pitch using the exact problem they described, not your feature list.",
              @[@"They said: \"We lose deals because follow-ups slip.\""], 45, YES, h2, s6),
            L(@"s2.3", @"Proof, not adjectives", @"story", @"Back up one claim with a real result or customer story. No \"best-in-class\".",
              @[@"Why should they believe your product works?"], 60, YES, h2, s6),
            L(@"s2.4", @"Thirty-second pitch", @"structure", @"Problem, who has it, what you do, one proof point.",
              @[@"Pitch to someone you meet at an event."], 30, YES, h2, s6),
            CP(L(@"s2.cp", @"Checkpoint: the value pitch", @"structure", @"A one-minute pitch built on what the client told you.",
                 @[@"They told you renewals are falling and their team is stretched."], 75, YES, h2, s7))]},
        @{@"id": @"s3", @"name": @"Handling objections", @"lessons": @[
            L(@"s3.1", @"\"It's too expensive\"", @"composure", @"Acknowledge it, ask what they're comparing against, then talk about value.",
              @[@"\"Honestly, this is more than we budgeted.\""], 45, YES, h2, s6),
            L(@"s3.2", @"\"We already use something\"", @"composure", @"Be curious about what they use, then name one thing you do differently.",
              @[@"\"We're happy with our current tool.\""], 45, YES, h2, s6),
            L(@"s3.3", @"\"Not right now\"", @"assertive", @"Find out what changes later, and agree a specific next step.",
              @[@"\"Let's revisit this next quarter.\""], 45, YES, h2, s6),
            L(@"s3.4", @"\"I need to check with my boss\"", @"assertive", @"Offer to help them make the case, and ask what their boss will care about.",
              @[@"\"I like it, but I'll need to run it by my manager.\""], 45, YES, h2, s6),
            CP(L(@"s3.cp", @"Checkpoint: two objections", @"composure", @"Handle both, one after the other, calm and curious.",
                 @[@"\"It's too expensive. And we're not sure we need it yet.\""], 90, YES, h2, s7))]},
        @{@"id": @"s4", @"name": @"Talking about price", @"lessons": @[
            L(@"s4.1", @"Say the number", @"assertive", @"State your price plainly and then stop talking. No apology, no rush to justify.",
              @[@"\"So what does this cost?\""], 30, YES, h2, s6),
            L(@"s4.2", @"Hold the price", @"assertive", @"They ask for a discount. Hold it politely and restate the value.",
              @[@"\"Can you do twenty percent off?\""], 45, YES, h2, s6),
            L(@"s4.3", @"Trade, don't give", @"assertive", @"If you move on price, ask for something back: a longer term, a case study, a faster decision.",
              @[@"\"We'd sign today if you can come down a bit.\""], 45, YES, h2, s6),
            L(@"s4.4", @"Anchor on value", @"structure", @"Before the number, remind them what the problem costs them today.",
              @[@"Present your price for a yearly plan."], 60, YES, h2, s6),
            CP(L(@"s4.cp", @"Checkpoint: the price talk", @"assertive", @"Give the price, handle one push for a discount, and agree a next step.",
                 @[@"A client who likes the product but has a tight budget."], 90, YES, h2, s7))]},
        @{@"id": @"s6", @"name": @"Read the room", @"lessons": @[
            L(@"s6.1", @"Label the feeling", @"rapport", @"Name what they seem to feel, starting \"It sounds like...\" or \"It seems like...\". Then stop and let them answer.",
              @[@"\"We got burned by the last vendor and my team doesn't trust new tools.\""], 45, YES, h2, s6),
            L(@"s6.2", @"Mirror their last words", @"rapport", @"Repeat their last two or three words as a gentle question, then wait. They will tell you more.",
              @[@"\"Our real problem is the handover between teams.\""], 30, YES, h2, s6),
            L(@"s6.3", @"Ask \"how\" and \"what\"", @"rapport", @"Answer a demand with a question that starts with how or what, so they solve the problem with you. No \"why\", it sounds like blame.",
              @[@"\"We need all of this live in two weeks.\"", @"\"Just send me your best price.\""], 45, YES, h2, s6),
            L(@"s6.4", @"A question they can say no to", @"rapport", @"Ask for the next step as a question where \"no\" means yes, like \"Would it be a bad idea to...?\" People feel safe saying no.",
              @[@"You want a thirty-minute demo with their whole team."], 30, YES, h2, s6),
            CP(L(@"s6.cp", @"Checkpoint: the guarded buyer", @"rapport", @"A minute with a buyer who is wary: label the feeling, mirror once, ask one how or what question.",
                 @[@"\"Honestly, I've sat through five of these calls this month and they're all the same.\""], 75, YES, h2, s7))]},
        @{@"id": @"s7", @"name": @"Framing the offer", @"lessons": @[
            L(@"s7.1", @"Show who else said yes", @"story", @"Name a customer like them and the result they got, in one or two sentences. Only real ones.",
              @[@"A mid-size retailer is unsure your product fits their size."], 45, YES, h2, s6),
            L(@"s7.2", @"The cost of waiting", @"structure", @"Put what they lose each month they wait in their own numbers, then ask how they want to handle it. Only urgency that is true.",
              @[@"They lose about ten hours a week to manual reports and want to \"think about it\"."], 45, YES, h2, s6),
            L(@"s7.3", @"Three options", @"structure", @"Offer three packages, start with the biggest, and say which one you'd pick for them and why.",
              @[@"Present a basic, a standard and a premium plan."], 60, YES, h2, s6),
            L(@"s7.4", @"A small yes first", @"assertive", @"Ask for a small, easy commitment before the big one: a trial, a pilot team, a second call with the decision maker.",
              @[@"They like it but won't sign a yearly contract yet."], 45, YES, h2, s6),
            CP(L(@"s7.cp", @"Checkpoint: the framed pitch", @"structure", @"Ninety seconds: proof from a similar customer, the cost of waiting, three options, and a small first yes.",
                 @[@"A founder with a ten-person team who keeps putting off the decision."], 100, YES, h2, s7))]},
        @{@"id": @"s5", @"name": @"Closing and next steps", @"lessons": @[
            L(@"s5.1", @"Ask for the next step", @"assertive", @"End the call by asking for a specific next step with a date.",
              @[@"A good first call is wrapping up."], 30, YES, h2, s6),
            L(@"s5.2", @"Summarise and confirm", @"structure", @"Recap what they need, what you'll do, and confirm they agree.",
              @[@"The end of a demo that went well."], 45, YES, h2, s6),
            L(@"s5.3", @"The voicemail", @"structure", @"Leave a twenty-second voicemail: who you are, one reason to call back, how to reach you.",
              @[@"Follow up with a prospect who went quiet."], 30, YES, h2, s6),
            BBG(L(@"s5.4", @"Ask for the deal", @"assertive", @"Ask directly if they're ready to go ahead. Then stop and wait. If they say yes, confirm the next step and end the call; don't keep selling.",
              @[@"The last call before a decision."], 30, YES, h2, s6)),
            CP(L(@"s5.cp", @"Final checkpoint: the full call", @"structure", @"Two minutes: discovery, value, one objection, and a clear close.",
                 @[@"A prospect who runs a twenty-person support team and is unhappy with their current tool."], 130, YES, h2, s7))]}];

    NSArray *leading = @[
        @{@"id": @"l1", @"name": @"Running the meeting", @"lessons": @[
            L(@"l1.1", @"Open with purpose", @"structure", @"Open a meeting: why we're here, what we'll decide, and when we'll finish.",
              @[@"Your weekly team meeting.", @"A planning session for next quarter."], 45, YES, h2, s6),
            L(@"l1.2", @"Bring in the quiet ones", @"rapport", @"Invite a quiet person in by name, with a specific question.",
              @[@"A new team member hasn't spoken all meeting."], 30, YES, h2, s6),
            L(@"l1.3", @"Land the decision", @"structure", @"The discussion is going round in circles. Name the options and call the decision.",
              @[@"The team can't agree between two launch plans."], 60, YES, h2, s6),
            L(@"l1.4", @"Close with owners", @"structure", @"Close with a recap: each action, its owner, and its date.",
              @[@"The end of your team meeting."], 45, YES, h2, s6),
            BBG(L(@"l1.5", @"End it when it's decided", @"structure", @"The decision has landed and people are talking about next steps. Sum up the decision in one line, say you'll send the next steps, and end early. Don't open a new topic.",
              @[@"Your team just agreed which launch plan to go with, with fifteen minutes left."], 30, YES, @{@"hedges": @2, @"cleanExit": @YES}, s6)),
            CP(L(@"l1.cp", @"Checkpoint: the meeting in a minute", @"structure", @"Open with purpose, call one decision, close with owners.",
                 @[@"A meeting to decide what to cut from this sprint."], 90, YES, h2, s7))]},
        @{@"id": @"l2", @"name": @"Feedback that helps", @"lessons": @[
            L(@"l2.1", @"Specific praise", @"warmth", @"Praise one thing someone did: what exactly, and the difference it made.",
              @[@"A teammate handled a difficult client well."], 45, YES, h2, s6),
            L(@"l2.2", @"What happened, the effect, what's next", @"structure", @"Give feedback on one moment: what happened, the effect it had, what you'd like next time.",
              @[@"A teammate interrupted others in a review."], 60, YES, h2, s6),
            L(@"l2.3", @"Redirect the work", @"warmth", @"The work isn't right. Be kind and clear about what needs to change.",
              @[@"A report is late and missing the key numbers."], 60, YES, h2, s6),
            L(@"l2.4", @"Feedback upward", @"assertive", @"Give your manager honest feedback, respectfully and specifically.",
              @[@"Your manager changes priorities every week."], 60, YES, h2, s6),
            CP(L(@"l2.cp", @"Checkpoint: the feedback 1:1", @"warmth", @"One piece of praise and one thing to change, in the same conversation.",
                 @[@"A strong performer who misses deadlines."], 90, YES, h2, s7))]},
        @{@"id": @"l3", @"name": @"Saying no", @"lessons": @[
            L(@"l3.1", @"No to a request", @"assertive", @"Say no clearly, give the reason in one line, and don't over-apologise.",
              @[@"Another team asks for two of your people for a month."], 45, YES, h2, s6),
            L(@"l3.2", @"No, and here's what I can do", @"assertive", @"Decline, then offer a smaller alternative.",
              @[@"A stakeholder wants a feature by Friday."], 45, YES, h2, s6),
            L(@"l3.3", @"Push back on priorities", @"assertive", @"Say what you'd drop to take this on, and ask them to choose.",
              @[@"Leadership adds a fourth top priority."], 60, YES, h2, s6),
            L(@"l3.4", @"No to your boss", @"assertive", @"Disagree with your manager's request, respectfully, with a better option.",
              @[@"Your manager wants the team to work the weekend."], 60, YES, h2, s6),
            CP(L(@"l3.cp", @"Checkpoint: protect the team", @"assertive", @"Say no to a senior leader and keep the relationship.",
                 @[@"A VP asks your team to drop everything for their project."], 75, YES, h2, s7))]},
        @{@"id": @"l4", @"name": @"Hard conversations", @"lessons": @[
            L(@"l4.1", @"A performance concern", @"composure", @"Raise it directly, with examples, and ask for their view.",
              @[@"A teammate's work has slipped for a month."], 75, YES, h2, s6),
            L(@"l4.2", @"An unpopular decision", @"composure", @"Share the decision, the reason, and what it means for them. Don't hide behind \"they decided\".",
              @[@"The team's project is being cancelled."], 60, YES, h2, s6),
            L(@"l4.3", @"Two people in conflict", @"rapport", @"Bring two teammates together: name the issue, hear both, agree a way forward.",
              @[@"Two senior people keep clashing in meetings."], 75, YES, h2, s6),
            L(@"l4.4", @"When someone gets upset", @"composure", @"Acknowledge how they feel, stay calm, and don't rush to fix it.",
              @[@"A teammate is upset they didn't get promoted."], 60, YES, h2, s6),
            CP(L(@"l4.cp", @"Checkpoint: the hard 1:1", @"composure", @"Two minutes: a hard message, delivered with care and clarity.",
                 @[@"Tell a well-liked teammate their role is changing."], 130, YES, h2, s7))]},
        @{@"id": @"l5", @"name": @"Setting direction", @"lessons": @[
            L(@"l5.1", @"Why this matters", @"story", @"Tell the team why their work matters, with one real example.",
              @[@"Kick off a new project."], 60, YES, h2, s6),
            L(@"l5.2", @"The plan in a minute", @"structure", @"Where we are, where we're going, and the three steps to get there.",
              @[@"Your team's plan for the next six months."], 60, YES, h2, s6),
            L(@"l5.3", @"After a setback", @"composure", @"Name what went wrong, own your part, and say what happens next.",
              @[@"The team just missed a big launch."], 75, YES, h2, s6),
            L(@"l5.4", @"Thank the team", @"warmth", @"Recognise the team's work, naming people and specific things they did.",
              @[@"The end of a hard quarter."], 60, YES, h2, s6),
            CP(L(@"l5.cp", @"Final checkpoint: the all-hands", @"story", @"Three minutes to your whole team: the story so far, where we're going, what you need from them.",
                 @[@"Your team's year so far and what comes next."], 190, YES, h2, s7))]}];

    NSArray *camera = @[
        @{@"id": @"o1", @"name": @"The first five seconds", @"lessons": @[
            L(@"o1.1", @"Hook with a claim", @"structure", @"Open a video with one bold, true claim. No \"Hi everyone, welcome back\".",
              @[@"A video about a mistake people make in meetings.", @"A video about a tool you use every day."], 30, YES, h2, s6),
            L(@"o1.2", @"Hook with a question", @"structure", @"Open with a question your viewer is already asking themselves.",
              @[@"A video on how to ask for a raise."], 30, YES, h2, s6),
            L(@"o1.3", @"Hook with a moment", @"story", @"Open in the middle of a moment, then explain.",
              @[@"A video about the worst presentation you ever gave."], 45, YES, h2, s6),
            L(@"o1.4", @"Hook, then deliver", @"structure", @"Hook in one line, then give the first real point straight away.",
              @[@"A video with one tip for better emails."], 45, YES, h2, s6),
            CP(L(@"o1.cp", @"Checkpoint: the first fifteen seconds", @"structure", @"Fifteen seconds that make someone keep watching.",
                 @[@"A topic you know better than most people."], 30, YES, h2, s7))]},
        @{@"id": @"o2", @"name": @"Energy on camera", @"lessons": @[
            L(@"o2.1", @"Lift the energy", @"voice", @"Read it with more rise and fall than feels natural. Camera flattens you.", @[pas[2]], 60, NO, @{@"pitch": @7}, passAll),
            L(@"o2.2", @"Vary the volume", @"voice", @"Read it with some lines bigger and some quieter.", @[pas[0]], 60, NO, @{@"varied": @14}, passAll),
            L(@"o2.3", @"Smile in your voice", @"warmth", @"Talk to the camera as if to a friend you're glad to see.",
              @[@"Tell your viewer about something you learned this week."], 45, YES, h2, s6),
            L(@"o2.4", @"Energy, no script", @"voice", @"Speak freely with real energy: a voice that moves, endings that land.", @[talk3], 60, NO, @{@"pitch": @6, @"noTrail": @YES}, pass2),
            CP(L(@"o2.cp", @"Checkpoint: a lively minute", @"voice", @"A minute to camera, unscripted, full of life.", @[talk1], 75, NO, @{@"pitch": @6, @"varied": @12, @"noTrail": @YES}, pass2))]},
        @{@"id": @"o3", @"name": @"Pace for video", @"lessons": @[
            L(@"o3.1", @"Tighter than a meeting", @"pace", @"Read it a little faster than you would in a meeting, but clear.", @[pas[1]], 60, NO, @{@"wpm": @[@150, @185]}, passAll),
            Cue(L(@"o3.2", @"Pause for emphasis", @"pace", @"Read it with one deliberate pause before the most important line.", @[pas[0]], 60, NO, @{@"pauses": @1, @"wpm": @[@140, @180]}, pass2), @"pauseKeyLine"),
            L(@"o3.3", @"Cut the filler", @"assertive", @"Speak freely with no \"so\", \"basically\" or \"just\". Pause instead.", @[talk2], 60, NO, @{@"hedges": @1, @"pauses": @2}, pass2),
            L(@"o3.4", @"Sixty clean seconds", @"pace", @"A minute unscripted: brisk, clear, no filler.", @[talk1], 60, NO, @{@"wpm": @[@145, @185], @"hedges": @2}, pass2),
            CP(L(@"o3.cp", @"Checkpoint: the one-take minute", @"pace", @"One take, a minute, ready to post.", @[talk3], 75, NO, @{@"wpm": @[@140, @185], @"hedges": @2, @"noTrail": @YES}, pass2))]},
        @{@"id": @"o4", @"name": @"Talking to one person", @"lessons": @[
            L(@"o4.1", @"Say \"you\"", @"warmth", @"Talk to one viewer, not \"everyone\". Use \"you\" and speak to their problem.",
              @[@"A video for people dreading their first presentation."], 45, YES, h2, s6),
            L(@"o4.2", @"Teach one thing", @"structure", @"Teach a single useful idea: what it is, an example, how to try it today.",
              @[@"One thing you know that would help a junior colleague."], 60, YES, h2, s6),
            L(@"o4.3", @"Share a mistake", @"story", @"Tell a real mistake you made and what it taught you.",
              @[@"A mistake from early in your career."], 75, YES, h2, s6),
            L(@"o4.4", @"Like a friend", @"warmth", @"Explain it the way you would to a friend over coffee.",
              @[@"Why your field is more interesting than people think."], 60, YES, h2, s6),
            CP(L(@"o4.cp", @"Checkpoint: the lesson video", @"structure", @"Ninety seconds: hook, one idea taught clearly, and a closing line.",
                 @[@"The best advice you've ever been given."], 100, YES, h2, s7))]},
        @{@"id": @"o6", @"name": @"Hold their attention", @"lessons": @[
            L(@"o6.1", @"Open a loop", @"structure", @"Promise something early (\"the third one surprised me\") and only pay it off near the end, so they stay to hear it.",
              @[@"A video with three lessons from a failed project."], 60, YES, h2, s6),
            L(@"o6.2", @"Raise the stakes", @"structure", @"In your first lines, say what the viewer loses if they don't know this.",
              @[@"A video on a mistake people make in salary talks."], 30, YES, h2, s6),
            L(@"o6.3", @"Be specific", @"story", @"Swap every vague word for a number, a name or a detail. \"Seven hours\", not \"ages\".",
              @[@"A video on how you cut your meeting time."], 45, YES, h2, s6),
            L(@"o6.4", @"Break the pattern", @"voice", @"Halfway through, change gear on purpose: drop quieter, or hit one line harder, so a drifting viewer looks up.",
              @[pas[2]], 60, NO, @{@"varied": @15, @"pitch": @6}, pass2),
            CP(L(@"o6.cp", @"Checkpoint: the minute they finish", @"structure", @"A minute with stakes up front, specific detail, and one open loop you close at the end.",
                 @[@"Three things you wish you'd known in your first job."], 75, YES, h2, s7))]},
        @{@"id": @"o7", @"name": @"Trust and action", @"lessons": @[
            L(@"o7.1", @"Show your proof", @"story", @"Back your main claim with something the viewer can check: a result, a number, a source.",
              @[@"A video claiming a simple habit made you a better speaker."], 45, YES, h2, s6),
            L(@"o7.2", @"Admit a flaw", @"warmth", @"Share one small, real weakness or slip. People trust a capable person more after a small flaw.",
              @[@"A video on what you're good at, as a product manager."], 45, YES, h2, s6),
            L(@"o7.3", @"Paint the after", @"story", @"Describe the viewer's life a week after they try your idea, so they can picture it.",
              @[@"A video teaching a five-minute daily speaking warm-up."], 45, YES, h2, s6),
            L(@"o7.4", @"Ask with \"because\"", @"assertive", @"Make one ask and give the reason with it: \"Follow, because next week I'll show...\"",
              @[@"The end of a video in a series."], 30, YES, h2, s6),
            CP(L(@"o7.cp", @"Checkpoint: the video they act on", @"structure", @"Ninety seconds: a claim with proof, one honest flaw, the picture of after, and an ask with a reason.",
                 @[@"A video selling your idea of a better way to run meetings."], 100, YES, h2, s7))]},
        @{@"id": @"o5", @"name": @"Recorded updates and webinars", @"lessons": @[
            BBG(L(@"o5.1", @"The async update", @"structure", @"A recorded update in a minute: what changed, why it matters to the viewer, what you need from them.",
              @[@"Your project, for people who'll watch later."], 60, YES, h2, s6)),
            L(@"o5.2", @"Welcome a webinar", @"warmth", @"Welcome the audience, say what they'll get, and why it matters to them.",
              @[@"The start of a webinar you're hosting."], 45, YES, h2, s6),
            L(@"o5.3", @"Talk through a chart", @"structure", @"Say what the chart shows in one line, then the one thing to notice.",
              @[@"A chart of monthly sign-ups that jumps in March."], 45, YES, h2, s6),
            L(@"o5.4", @"The call to action", @"assertive", @"End with one clear thing for the viewer to do next.",
              @[@"The end of your webinar."], 30, YES, h2, s6),
            CP(L(@"o5.cp", @"Final checkpoint: a two-minute video", @"structure", @"Hook, one clear idea, an example, and a call to action.",
                 @[@"A video you'd actually post about your work."], 130, YES, h2, s7))]}];

    return @[@{@"id": @"presenting", @"name": @"Presenting", @"symbol": @"person.wave.2.fill",
               @"blurb": @"Openings, flow, a voice for the room, Q&A, persuading the room and a clear close, for talks, demos and all-hands.", @"units": presenting},
             @{@"id": @"composure", @"name": @"Composure under pressure", @"symbol": @"wind",
               @"blurb": @"Staying clear and steady when you're nervous, challenged or put on the spot.", @"units": composure},
             @{@"id": @"clarity", @"name": @"Clear global English", @"symbol": @"globe",
               @"blurb": @"Being understood the first time on international calls: pace, endings, stress and plain words. About clarity, not your accent.", @"units": clarity},
             @{@"id": @"sales", @"name": @"Sales conversations", @"symbol": @"bubble.left.and.bubble.right.fill",
               @"blurb": @"Discovery, reading the buyer, framing the offer, objections, price and the close, for client calls and pitches.", @"units": sales},
             @{@"id": @"leading", @"name": @"Leading people", @"symbol": @"person.3.fill",
               @"blurb": @"Running meetings, giving feedback, saying no and the hard conversations.", @"units": leading},
             @{@"id": @"camera", @"name": @"On camera", @"symbol": @"video.fill",
               @"blurb": @"Hooks, holding attention, energy, trust and a clear ask, for videos, reels and webinars you host.", @"units": camera}];
}

NSArray<NSDictionary *> *BoloGymPaths(void) {
    static NSArray *paths;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSArray *pas = ReadPassages();
        NSString *talk1 = @"Talk about what you're working on this week, as if a senior colleague just asked.";
        NSString *talk2 = @"Explain one decision you made recently and why.";
        NSString *talk3 = @"Describe the product you're most proud of to someone who has never seen it.";
        NSDictionary *pass2 = @{@"minTargets": @2}, *passAll = @{@"minTargets": @99};
        NSArray *voice = @[
            @{@"id": @"v1", @"name": @"Breath and support", @"lessons": @[
                Hum(L(@"v1.1", @"Hold a steady ahh", @"voice", @"Take a low belly breath, then hold an easy \"ahh\" at one comfortable note, as steady as you can, until the breath runs out.",
                      @[@"Ahh, on one breath."], 30, NO, @{@"held": @8, @"steady": @10}, passAll)),
                Hum(L(@"v1.2", @"Longer and steadier", @"voice", @"Same again: one low breath, one steady \"ahh\". Keep the volume level from start to finish.",
                      @[@"Ahh, on one breath, a little longer."], 35, NO, @{@"held": @12, @"steady": @9}, passAll)),
                L(@"v1.3", @"Count on one breath", @"voice", @"Breathe low, then count out loud from one, evenly and at the same volume, as far as you can on that breath.",
                  @[@"One, two, three, four..."], 40, NO, @{@"held": @12, @"steady": @12}, passAll),
                Hum(L(@"v1.4", @"The long hold", @"voice", @"One breath, one steady \"ahh\" or hum. Aim for sixteen seconds without wobbling.",
                      @[@"Ahh or mmm, on one breath."], 40, NO, @{@"held": @16, @"steady": @9}, passAll)),
                CP(L(@"v1.cp", @"Checkpoint: a sentence on one breath", @"voice", @"Read this aloud, taking a breath only at the full stops, and land every sentence at full volume.",
                     @[pas[0]], 60, NO, @{@"noTrail": @YES, @"steady": @14}, pass2))]},
            @{@"id": @"v2", @"name": @"Pace", @"lessons": @[
                L(@"v2.1", @"Read at an easy pace", @"pace", @"Read this aloud as if presenting it. Easy to follow, not rushed.", @[pas[1]], 60, NO, @{@"wpm": @[@130, @170], @"pauses": @1}, pass2),
                Cue(L(@"v2.2", @"Pause before the number", @"pace", @"Read it again, and take a full beat of silence before every number. A beat is about one second: count \"one-and\" in your head.", @[pas[0]], 60, NO, @{@"wpm": @[@130, @170], @"beats": @"numbers"}, pass2), @"beatNumbers"),
                Cue(L(@"v2.3", @"Slow is strong", @"pace", @"Read slower than feels natural, with a pause after every sentence.", @[pas[2]], 60, NO, @{@"wpm": @[@120, @160], @"beats": @"sentences"}, pass2), @"pauseSentences"),
                L(@"v2.4", @"Speak it without a script", @"pace", @"No script this time. Answer out loud at the same easy pace, with pauses.", @[talk1], 60, NO, @{@"wpm": @[@130, @170], @"pauses": @2}, pass2),
                CP(L(@"v2.cp", @"Checkpoint: one minute, your pace", @"pace", @"A full minute, unscripted. Easy pace, real pauses.", @[talk2], 75, NO, @{@"wpm": @[@130, @170], @"pauses": @2}, pass2))]},
            @{@"id": @"v3", @"name": @"Pitch and melody", @"lessons": @[
                L(@"v3.1", @"Wake up the melody", @"voice", @"Read this with more rise and fall than feels natural.", @[pas[2]], 60, NO, @{@"pitch": @5}, passAll),
                L(@"v3.2", @"Three ways", @"voice", @"Read it flat, then wildly over the top, then somewhere in between, in one recording.", @[pas[1]], 90, NO, @{@"pitch": @7}, passAll),
                L(@"v3.3", @"Questions and statements", @"voice", @"Read each line twice: once as a question, once as a firm statement.",
                  @[@"We're shipping on Friday. We're shipping on Friday? This is the right price. This is the right price?"], 45, NO, @{@"pitch": @6}, passAll),
                L(@"v3.4", @"Melody without a script", @"voice", @"Speak freely, and let your voice move with what matters.", @[talk3], 60, NO, @{@"pitch": @6, @"noTrail": @YES}, pass2),
                CP(L(@"v3.cp", @"Checkpoint: a lively minute", @"voice", @"A minute unscripted, with your voice moving and every ending landing.", @[talk1], 75, NO, @{@"pitch": @6, @"noTrail": @YES, @"wpm": @[@120, @180]}, pass2))]},
            @{@"id": @"v4", @"name": @"Volume and endings", @"lessons": @[
                L(@"v4.1", @"Land the last word", @"voice", @"Read it and say the final word of every sentence as clearly as the first.", @[pas[0]], 60, NO, @{@"noTrail": @YES}, passAll),
                Cue(L(@"v4.2", @"Stress the key word", @"voice", @"Read it and punch one key word in each sentence a little louder.", @[pas[1]], 60, NO, @{@"varied": @14, @"punch": @6}, passAll), @"stressWords"),
                L(@"v4.3", @"Loud enough to lead", @"voice", @"Read as if to the back of a room: full voice, endings intact.", @[pas[2]], 60, NO, @{@"noTrail": @YES, @"varied": @12}, passAll),
                L(@"v4.4", @"Endings, unscripted", @"voice", @"Speak freely and finish every sentence strong.", @[talk2], 60, NO, @{@"noTrail": @YES}, passAll),
                CP(L(@"v4.cp", @"Checkpoint: full voice", @"voice", @"A minute unscripted at full voice, without trailing off.", @[talk3], 75, NO, @{@"noTrail": @YES, @"varied": @12, @"pitch": @5}, pass2))]},
            @{@"id": @"v5", @"name": @"Resonance and presence", @"lessons": @[
                Hum(L(@"v5.1", @"Hum to the chest", @"voice", @"Hum \"mmm\" at a comfortable low note until you feel the buzz in your lips and chest. Keep it steady.",
                      @[@"Mmm, on one breath."], 30, NO, @{@"held": @10, @"steady": @8}, passAll)),
                L(@"v5.2", @"Mmm into words", @"voice", @"Start with \"mmm\", open into the sentence, and keep that buzz under every word.", @[pas[1]], 60, NO, @{@"steady": @14, @"noTrail": @YES}, passAll),
                Cue(L(@"v5.3", @"Deliberate delivery", @"pace", @"Read slowly, deliberately, with a pause after each sentence.", @[pas[0]], 60, NO, @{@"wpm": @[@120, @150], @"beats": @"sentences"}, pass2), @"pauseSentences"),
                L(@"v5.4", @"Everything together", @"voice", @"Speak freely: easy pace, pauses, melody, strong endings.", @[talk1], 75, NO, @{@"wpm": @[@130, @170], @"pauses": @2, @"pitch": @6}, pass2),
                CP(L(@"v5.cp", @"Final checkpoint: ninety seconds", @"voice", @"Ninety seconds, unscripted, on something you care about, using everything from this path.",
                     @[talk3], 100, NO, @{@"wpm": @[@130, @170], @"pauses": @2, @"pitch": @6, @"noTrail": @YES}, @{@"minTargets": @3}))]}];

        NSDictionary *s6 = @{@"minScore": @6}, *s7 = @{@"minScore": @7};
        NSDictionary *h2 = @{@"hedges": @2};
        NSArray *career = @[
            @{@"id": @"c1", @"name": @"Answering on the spot", @"lessons": @[
                BBG(L(@"c1.1", @"One takeaway", @"structure", @"Give one takeaway in your first sentence, the thing the asker cares about most. Tie it to what's on their mind right now, then stop. No list of considerations.", FallbackQuestions(), 60, YES, h2, s6)),
                BBG(L(@"c1.2", @"Shorter", @"structure", @"Same shape in forty-five seconds: one takeaway, why it matters to them, then stop.", @[@"What's one thing we should stop doing?", @"Is this feature worth building?", @"What did we learn from the last launch?"], 45, YES, h2, s6)),
                BBGTimed(L(@"c1.3", @"Thirty seconds", @"structure", @"Thirty seconds: one takeaway, why it matters to them, then stop and let it land. No \"so yeah\" at the end.", @[@"Should we delay the launch?", @"Why are users churning?", @"What's your priority this quarter?"], 30, YES, h2, s6)),
                BBG(L(@"c1.4", @"The curveball", @"structure", @"Answer, then the follow-up: \"And what if that doesn't work?\" If you have no good answer, say so and say when you'll come back with one.",
                  @[@"How will we hit the growth target?", @"How do we fix onboarding?", @"How do we win this customer back?"], 75, YES, h2, s6)),
                CP(BBG(L(@"c1.cp", @"Checkpoint: two questions back to back", @"structure", @"Answer both, one after the other: one takeaway each, then a clean stop.",
                     @[@"Why should we fund this? And what's the biggest risk?", @"What's going wrong with retention? And what would you do about it?"], 90, YES, h2, s7)))]},
            @{@"id": @"c2", @"name": @"Status updates that land", @"lessons": @[
                BBG(L(@"c2.1", @"Three questions", @"structure", @"Answer three questions, one or two sentences each: what changed, why it matters to them, what you need. Don't tell it in order of what happened.", @[@"Your current project, for your manager."], 60, YES, h2, s6)),
                BBG(L(@"c2.2", @"Lead with what changed", @"structure", @"Your first sentence is what changed, with one number. Don't narrate what you did to get there.", @[@"Your current project, for a cross-team meeting."], 45, YES, h2, s6)),
                BBGTimed(L(@"c2.3", @"Thirty seconds", @"structure", @"The three questions in thirty seconds. End on a clear next step, even if it's \"no action needed\".", @[@"Your current project, for a busy executive."], 30, YES, h2, s6)),
                BBG(L(@"c2.4", @"When it's going badly", @"composure", @"Update on something behind schedule. Own the delay, say plainly why it matters so they don't have to guess, then give the plan.", @[@"A project that's slipping, for your manager."], 60, YES, h2, s6)),
                CP(BBG(L(@"c2.cp", @"Checkpoint: update for the CEO", @"structure", @"Sixty seconds for your CEO: what changed, why it matters to them, what you need, and a next step.", @[@"Your most important project, for the CEO."], 75, YES, h2, s7)))]},
            @{@"id": @"c3", @"name": @"Making the ask", @"lessons": @[
                BBG(L(@"c3.1", @"Why it matters to them", @"assertive", @"Open with what the outcome means for the person you're asking, then what you need and by when. Your team's history comes later, if at all.", @[@"Ask for budget for a tool your team needs."], 45, YES, h2, s6)),
                BBG(L(@"c3.2", @"Make it bigger than your team", @"assertive", @"Ask for headcount, framed the way a leader weighs it: other teams, the longer term, customers. More reach per word, not fewer words.", @[@"Ask for one more engineer for the next quarter."], 60, YES, h2, s6)),
                BBG(L(@"c3.3", @"Ask for a decision", @"assertive", @"Give the options and your recommendation. Once they decide, thank them, say you'll send the next steps, and stop.", @[@"Ask your manager to choose between two launch dates."], 60, YES, h2, s6)),
                L(@"c3.4", @"When the answer is probably no", @"assertive", @"Make the ask anyway, without apologising, and offer a smaller first step.", @[@"Ask to move a deadline that leadership set."], 60, YES, h2, s6),
                CP(BBG(L(@"c3.cp", @"Checkpoint: the big ask", @"assertive", @"Under a minute: why it matters to them, the wider gain, the ask, and a clean close once they answer.", @[@"The most important thing you need from leadership."], 75, YES, h2, s7)))]},
            @{@"id": @"c4", @"name": @"Handling pushback", @"lessons": @[
                L(@"c4.1", @"Acknowledge, then answer", @"composure", @"Breathe once. Acknowledge the concern, give your evidence, say what you'll do next.", @[@"Someone senior says: \"I don't buy these numbers. Where did they come from?\""], 45, YES, h2, s6),
                L(@"c4.2", @"Third delay", @"composure", @"Stay calm and specific.", @[@"A stakeholder says: \"This is the third delay. Why should I believe this date?\""], 45, YES, h2, s6),
                L(@"c4.3", @"Convince me", @"composure", @"Give one strong reason and one piece of evidence, then stop.", @[@"Finance says: \"We can't justify this spend. Convince me.\""], 45, YES, h2, s6),
                L(@"c4.4", @"Disagree with the boss", @"composure", @"Disagree respectfully and clearly, and propose a way to test it.", @[@"Your manager says: \"I think we should just copy what the competitor did.\""], 60, YES, h2, s6),
                CP(L(@"c4.cp", @"Checkpoint: the hard room", @"composure", @"Handle it in under a minute.", @[@"The CEO says: \"Honestly, I'm not sure this team can deliver. Change my mind.\""], 75, YES, h2, s7))]},
            @{@"id": @"c5", @"name": @"The story behind the numbers", @"lessons": @[
                L(@"c5.1", @"One number, one story", @"story", @"Tell the story behind this made-up number: what happened, one specific moment, what it means.", @[@"Sign-ups doubled in a week."], 60, YES, h2, s6),
                L(@"c5.2", @"Bad news as a story", @"story", @"Same, with bad news. Be specific, and end on what you'll do.", @[@"Retention fell from 42 percent to 35 percent."], 60, YES, h2, s6),
                L(@"c5.3", @"A customer moment", @"story", @"Relive one real customer conversation and the lesson in it.", @[@"A customer conversation that changed your mind."], 75, YES, h2, s6),
                L(@"c5.4", @"Make them feel it", @"story", @"Pick a real result of yours. Make the listener see the moment before you give the number.", @[@"Your proudest result this year."], 75, YES, h2, s6),
                CP(L(@"c5.cp", @"Checkpoint: the quarter in a story", @"story", @"Tell the story of your last quarter in ninety seconds.", @[@"Your last quarter."], 100, YES, h2, s7))]},
            @{@"id": @"c6", @"name": @"Interview and pitch answers", @"lessons": @[
                L(@"c6.1", @"Tell me about yourself", @"structure", @"Ninety seconds: who you are, the thread through your career, what you want next.", @[@"\"Tell me about yourself.\""], 90, YES, h2, s6),
                L(@"c6.2", @"Why this product?", @"warmth", @"Say what draws you to it, and one specific thing you have noticed about it.", @[@"\"Why do you want to work on this product?\""], 60, YES, h2, s6),
                L(@"c6.3", @"Your biggest failure", @"story", @"A real failure, owned, with what you changed afterwards.", @[@"\"Tell me about a time you failed.\""], 90, YES, h2, s6),
                L(@"c6.4", @"The thirty-second pitch", @"structure", @"Pitch something you're building: the problem, who has it, why you win.", @[@"Pitch your product or idea."], 30, YES, h2, s6),
                CP(L(@"c6.cp", @"Final checkpoint: three-minute stakeholder update", @"structure", @"A full stakeholder update: headline, progress with numbers, risks, your ask.",
                     @[@"Your most important work, for a room of senior stakeholders."], 190, YES, h2, s7))]}];
        paths = [@[@{@"id": @"voice", @"name": @"Voice modulation", @"symbol": @"waveform", @"free": @YES,
                     @"blurb": @"Breath, pace, melody, volume and resonance, measured on your Mac.", @"units": voice},
                   @{@"id": @"career", @"name": @"Career communication", @"symbol": @"briefcase.fill", @"free": @YES,
                     @"blurb": @"Answering on the spot, updates, asks, pushback, stories, interviews. Coached by Claude.", @"units": career}]
                 arrayByAddingObjectsFromArray:LockedPaths(pas, talk1, talk2, talk3)];
    });
    return paths;
}

#pragma mark Path unlocks

// Voice and career are open from day one. The rest open from real meetings: your first three
// counted meetings unlock the path that fits your weakest skill, and any other path opens after
// five more counted meetings once you've picked it. Only meetings you lead or contribute to, and webinars
// you host, count: listening, attended webinars and personal calls never do.
static const NSUInteger kFirstUnlockMeetings = 3, kChoiceUnlockMeetings = 5;

BOOL BoloMeetingCountsForUnlock(NSString *type) {
    return [type isEqualToString:@"leading"] || [type isEqualToString:@"contributing"] || [type isEqualToString:@"hosting"];
}

NSDictionary *BoloRecommendPath(NSArray<NSDictionary *> *history) {
    NSMutableArray *first = [NSMutableArray array];
    for (NSDictionary *m in history) {
        if (BoloMeetingCountsForUnlock(Str(m[@"type"]))) [first addObject:m];
        if (first.count == kFirstUnlockMeetings) break;
    }
    if (first.count < kFirstUnlockMeetings) return nil;
    NSMutableDictionary *sum = [NSMutableDictionary dictionary], *count = [NSMutableDictionary dictionary], *low = [NSMutableDictionary dictionary];
    NSUInteger leadingN = 0;
    for (NSDictionary *m in first) {
        if ([m[@"type"] isEqualToString:@"leading"]) leadingN++;
        for (NSArray *k in BoloCoachSkills()) {
            NSNumber *sc = ScoreIn(m[@"report"], k[0]);
            if (!sc) continue;
            sum[k[0]] = @([sum[k[0]] doubleValue] + sc.doubleValue);
            count[k[0]] = @([count[k[0]] integerValue] + 1);
            if (sc.doubleValue <= 5) low[k[0]] = @([low[k[0]] integerValue] + 1);
        }
    }
    NSString *weak = nil; double weakAvg = 99;
    for (NSArray *k in BoloCoachSkills()) {   // fixed order breaks any remaining tie
        if (!count[k[0]]) continue;
        double a = [sum[k[0]] doubleValue] / [count[k[0]] doubleValue];
        BOOL better = !weak || a < weakAvg - 1e-9 ||
            (fabs(a - weakAvg) < 1e-9 && ([low[k[0]] integerValue] > [low[weak] integerValue] ||
                                          ([low[k[0]] integerValue] == [low[weak] integerValue] && [count[k[0]] integerValue] > [count[weak] integerValue])));
        if (better) { weak = k[0]; weakAvg = a; }
    }
    NSString *path = @"presenting";
    if ([weak isEqualToString:@"composure"]) path = @"composure";
    else if ([weak isEqualToString:@"pace"] || [weak isEqualToString:@"voice"]) path = @"clarity";
    else if ([weak isEqualToString:@"assertive"] || [weak isEqualToString:@"rapport"]) path = @"sales";
    else if ([weak isEqualToString:@"warmth"]) path = @"leading";
    else if ([weak isEqualToString:@"structure"]) path = leadingN * 2 > first.count ? @"leading" : @"presenting";
    NSMutableDictionary *r = [@{@"path": path, @"skill": weak ?: @"", @"meetings": @(first.count)} mutableCopy];
    if (weak) { r[@"score"] = @(round(weakAvg * 10) / 10); r[@"lowIn"] = low[weak] ?: @0; }
    return r;
}

NSDictionary *BoloPathUnlocks(NSArray<NSDictionary *> *history, NSDictionary *state) {
    NSUInteger counted = 0, sinceChoice = 0;
    NSString *choice = Str(state[@"choice"]);
    NSDate *since = [state[@"since"] isKindOfClass:[NSDate class]] ? state[@"since"] : nil;
    for (NSDictionary *m in history) {
        if (!BoloMeetingCountsForUnlock(Str(m[@"type"]))) continue;
        counted++;
        if (choice.length && since && [m[@"date"] compare:since] == NSOrderedDescending) sinceChoice++;
    }
    NSDictionary *rec = BoloRecommendPath(history);
    NSString *recPath = Str(state[@"recommended"]).length ? Str(state[@"recommended"]) : Str(rec[@"path"]);
    NSArray *unlocked = [state[@"unlocked"] isKindOfClass:[NSArray class]] ? state[@"unlocked"] : @[];
    BOOL choiceDone = choice.length && sinceChoice >= kChoiceUnlockMeetings;
    NSMutableDictionary *status = [NSMutableDictionary dictionary];
    for (NSDictionary *p in BoloGymPaths()) {
        NSString *pid = p[@"id"];
        status[pid] = [p[@"free"] boolValue] || [unlocked containsObject:pid] || (choiceDone && [choice isEqualToString:pid]) ? @"open"
                    : [recPath isEqualToString:pid] ? @"recommended"
                    : [choice isEqualToString:pid] ? @"progress" : @"locked";
    }
    NSMutableDictionary *o = [@{@"counted": @(counted), @"firstNeeded": @(kFirstUnlockMeetings), @"choice": choice,
                                @"choiceCount": @(MIN(sinceChoice, kChoiceUnlockMeetings)), @"choiceNeeded": @(kChoiceUnlockMeetings),
                                @"choiceDone": @(choiceDone), @"recommended": recPath, @"status": status} mutableCopy];
    if (rec && [rec[@"path"] isEqualToString:recPath]) o[@"reason"] = rec;
    return o;
}

#pragma mark From your last call

// The newest coached call from the last two days, turned into one thing to practise: its weakest
// skill, the line where it showed, and the lesson that trains it (on your path first, then any
// path you've opened), or else that line as a free rep. Attended webinars and personal calls don't count.
NSDictionary *BoloCallSuggestion(NSArray<NSDictionary *> *history, NSString *pathId, NSArray<NSString *> *openPaths,
                                 NSArray<NSDictionary *> *log, NSDate *now) {
    NSDictionary *m = nil;
    for (NSDictionary *h in history.reverseObjectEnumerator) {
        if (!BoloMeetingTypeIsCoached(Str(h[@"type"])) || [h[@"type"] isEqualToString:@"webinar"]) continue;
        if ([now timeIntervalSinceDate:h[@"date"]] > 2 * 86400 || [now timeIntervalSinceDate:h[@"date"]] < 0) break;
        m = h; break;
    }
    if (!m) return nil;
    NSDictionary *report = m[@"report"];
    NSString *skill = nil; double low = 99;
    for (NSArray *k in BoloCoachSkills()) {
        NSNumber *sc = ScoreIn(report, k[0]);
        if (sc && sc.doubleValue < low) { low = sc.doubleValue; skill = k[0]; }
    }
    NSArray *moments = [report[@"moments"] isKindOfClass:[NSArray class]] ? report[@"moments"] : @[];
    NSDictionary *moment = nil;
    for (NSDictionary *mo in moments) if (skill && [mo[@"skill"] isEqualToString:skill]) { moment = mo; break; }
    if (low > 6) { skill = nil; moment = nil; }   // nothing weak enough to be worth a card
    if (!skill && moments.count && Str(moments[0][@"skill"]).length) { moment = moments[0]; skill = moment[@"skill"]; }
    if (!skill) return nil;

    NSString *dir = Str(m[@"dir"]);
    NSString *title = nil;
    NSData *sd = [NSData dataWithContentsOfFile:[dir stringByAppendingPathComponent:@"summary.json"]];
    id sum = sd ? [NSJSONSerialization JSONObjectWithData:sd options:0 error:nil] : nil;
    if ([sum isKindOfClass:[NSDictionary class]] && Str(sum[@"title"]).length) title = Str(sum[@"title"]);
    if (!title) {
        NSString *name = dir.lastPathComponent;
        NSString *app = name.length > 15 ? [[name substringFromIndex:15] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]] : @"";
        title = !app.length || [app isEqualToString:@"Notes"] ? @"Your meeting" : [app stringByAppendingString:@" call"];
    }
    NSMutableDictionary *o = [@{@"dir": dir, @"title": title, @"date": m[@"date"], @"skill": skill} mutableCopy];
    if (low < 99 && ScoreIn(report, skill)) o[@"score"] = ScoreIn(report, skill);
    if (moment) {
        o[@"at"] = Str(moment[@"at"]); o[@"said"] = Str(moment[@"said"]);
        o[@"better"] = Str(moment[@"better"]); o[@"why"] = Str(moment[@"why"]);
    }
    for (NSDictionary *e in log) if ([e[@"kind"] isEqualToString:@"rep"] && [Str(e[@"fromCall"]) isEqualToString:dir]) { o[@"done"] = @YES; break; }

    // A brief, brilliant, gone part that keeps slipping beats the lowest skill: send you to the career lesson for that kind of moment.
    NSDictionary *slip = BoloBBGRepeatSlip(history);
    if (slip) {
        NSDictionary *b = slip[@"item"];
        NSString *lid = [b[@"kind"] isEqualToString:@"ask"] ? @"c3.1" : [b[@"kind"] isEqualToString:@"update"] ? @"c2.1" : @"c1.1";
        NSDictionary *l = BoloGymLesson(lid);
        NSDictionary *career = nil;
        for (NSDictionary *p in BoloGymPaths()) if ([p[@"id"] isEqualToString:@"career"]) career = p;
        if (l && career) {
            o[@"skill"] = l[@"skill"]; [o removeObjectForKey:@"score"];
            o[@"bbgPart"] = [@{@"brief": @"Be brief", @"brilliant": @"Be brilliant", @"gone": @"Be gone"} objectForKey:slip[@"part"]];
            o[@"at"] = Str(b[@"at"]); o[@"said"] = Str(b[@"said"]); o[@"better"] = Str(b[@"rewrite"]); o[@"why"] = Str(b[@"note"]);
            o[@"lessonId"] = lid; o[@"lessonTitle"] = l[@"title"]; o[@"pathId"] = @"career"; o[@"pathName"] = career[@"name"];
            o[@"onYourPath"] = @([pathId isEqualToString:@"career"]);
            return o;
        }
    }

    // The lesson: the first unfinished one for this skill on your path, then on another open path.
    NSMutableArray *order = [NSMutableArray array];
    if (pathId.length) [order addObject:pathId];
    for (NSString *pid in openPaths) if (![order containsObject:pid]) [order addObject:pid];
    for (NSString *pid in order) {
        NSDictionary *st = BoloGymPathState(pid, log);
        for (NSDictionary *u in st[@"units"]) for (NSDictionary *nd in u[@"nodes"]) {
            if ([nd[@"status"] isEqualToString:@"done"] || [nd[@"checkpoint"] boolValue]) continue;
            NSDictionary *l = BoloGymLesson(nd[@"id"]);
            if (![l[@"skill"] isEqualToString:skill]) continue;
            o[@"lessonId"] = l[@"id"]; o[@"lessonTitle"] = l[@"title"];
            o[@"pathId"] = pid; o[@"pathName"] = st[@"name"];
            o[@"onYourPath"] = @([pid isEqualToString:pathId]);
            return o;
        }
    }
    return o;
}

BOOL BoloPathIsOpen(NSDictionary *unlocks, NSString *pathId) {
    NSString *s = unlocks[@"status"][pathId];
    return [s isEqualToString:@"open"] || [s isEqualToString:@"recommended"];
}

NSDictionary *BoloGymLesson(NSString *lessonId) {
    for (NSDictionary *p in BoloGymPaths()) for (NSDictionary *u in p[@"units"]) for (NSDictionary *l in u[@"lessons"])
        if ([l[@"id"] isEqualToString:lessonId]) return l;
    return nil;
}

// A short real-person demo for each drawing. The clip lives in Bolo's data folder (it is
// someone else's video, so it is never bundled with the app); the YouTube link and
// timestamps are kept so the app can fall back to opening the source.
NSDictionary *BoloDemoForFigure(NSString *kind) {
    NSDictionary *ted = @{@"title": @"How to Speak So That People Want to Listen", @"channel": @"Julian Treasure, TED", @"id": @"eIho2S0ZahI"};
    NSDictionary *m = @{
        @"stretch": @[ted, @"stretch", @481, @491],
        @"trill":   @[ted, @"trill", @499, @519],
        @"siren":   @[ted, @"siren", @520, @534],
        @"belly":   @[@{@"title": @"Diaphragmatic breathing", @"channel": @"NewYork-Presbyterian Hospital", @"id": @"Mg2ar-7_HfA"}, @"belly", @32, @63],
        @"box":     @[@{@"title": @"NEVER Feel Anxiety Again When Giving A Speech", @"channel": @"Vinh Giang", @"id": @"Edg54WnYqkE"}, @"box", @103, @134],
        @"hum":     @[@{@"title": @"60 Second Singing Tip: Chest Resonance", @"channel": @"Arden Kaywin Vocal Studio", @"id": @"iKbU7E3W7u8"}, @"hum", @17, @45]};
    NSString *k = [kind isEqualToString:@"sustain"] ? @"belly" : [kind isEqualToString:@"open"] ? @"hum" : kind;
    // Bolo's own clips, made to match the warm-up step word for word (the TED excerpts showed
    // mostly the audience). One ships in the app only once it passes review; until then the
    // step keeps its YouTube excerpt.
    if ([@[@"stretch", @"trill", @"siren"] containsObject:k ?: @""]) {
        NSString *res = [[NSBundle mainBundle] resourcePath];
        for (NSString *f in @[res ? [res stringByAppendingFormat:@"/Demos/%@.mp4", k] : @"", [NSString stringWithFormat:@"demos/%@.mp4", k]])
            if (f.length && [[NSFileManager defaultManager] fileExistsAtPath:f])
                return @{@"own": @YES, @"start": @0, @"file": f};
    }
    NSArray *d = k ? m[k] : nil;
    if (!d) return nil;
    NSDictionary *src = d[0];
    NSString *file = [[[BoloConfig supportDir] stringByAppendingPathComponent:@"demos"] stringByAppendingPathComponent:[d[1] stringByAppendingString:@".mp4"]];
    return @{@"title": src[@"title"], @"channel": src[@"channel"], @"start": d[2], @"end": d[3], @"file": file,
             @"url": [NSString stringWithFormat:@"https://www.youtube.com/watch?v=%@&t=%@s", src[@"id"], d[2]]};
}

// Lessons where the body or mouth does something specific get a line drawing: @[kind, caption].
NSArray<NSString *> *BoloLessonFigure(NSString *lessonId) {
    NSDictionary *m = @{@"v1.1": @[@"sustain", @"Ahh, steady"], @"v1.2": @[@"sustain", @"Ahh, level volume"],
                        @"v1.3": @[@"sustain", @"Count evenly"], @"v1.4": @[@"sustain", @"Ahh or mmm, steady"],
                        @"v5.1": @[@"hum", @"mmm, feel the buzz"], @"v5.2": @[@"open", @""]};
    return lessonId ? m[lessonId] : nil;
}

// A lesson as a rep the recorder understands; index picks the prompt.
NSDictionary *BoloLessonRep(NSDictionary *lesson, NSUInteger index) {
    NSArray *prompts = lesson[@"prompts"];
    NSMutableDictionary *r = [lesson mutableCopy];
    r[@"prompt"] = prompts.count ? prompts[index % prompts.count] : @"";
    r[@"lessonId"] = lesson[@"id"];
    r[@"source"] = [lesson[@"checkpoint"] boolValue] ? @"Checkpoint" : @"Lesson";
    NSArray *fig = BoloLessonFigure(lesson[@"id"]);
    if (fig) { r[@"figure"] = fig[0]; r[@"figureCaption"] = fig[1]; }
    return r;
}

#pragma mark Live meter

// The same measurements as BoloVoiceMetrics (20 ms frames, speech = 12 dB over the noise floor,
// gaps of 0.3 s or less don't break a breath), worked out while you speak so you can correct mid-rep.
@implementation BoloLiveMeter {
    NSMutableData *_pcm, *_db, *_pitch;
}

- (instancetype)init {
    if ((self = [super init])) { _pcm = [NSMutableData data]; _db = [NSMutableData data]; _pitch = [NSMutableData data]; }
    return self;
}

- (void)appendSamples:(const float *)s count:(NSUInteger)n {
    @synchronized (self) {
        [_pcm appendBytes:s length:n * sizeof(float)];
        NSUInteger total = _pcm.length / sizeof(float);
        const float *all = _pcm.bytes;
        while ((_db.length / sizeof(float) + 1) * kVF <= total) {
            NSUInteger f = _db.length / sizeof(float);
            float db = 20 * log10f(BoloRMS(all + f * kVF, kVF) + 1e-7f);
            [_db appendBytes:&db length:sizeof(float)];
        }
        // Pitch needs two frames of audio, so it trails the level by one frame.
        while ((_pitch.length / sizeof(float) + 2) * kVF <= total) {
            NSUInteger f = _pitch.length / sizeof(float);
            float hz = PitchHz(all + f * kVF);
            [_pitch appendBytes:&hz length:sizeof(float)];
        }
    }
}

static double PercentileOf(NSMutableArray<NSNumber *> *v, double p) {
    if (!v.count) return 0;
    [v sortUsingSelector:@selector(compare:)];
    return [v[(NSUInteger)MIN(v.count - 1, (NSUInteger)floor(p * (v.count - 1) + 0.5))] doubleValue];
}

- (NSDictionary *)snapshot {
    NSData *dbData, *pitchData;
    @synchronized (self) { dbData = [_db copy]; pitchData = [_pitch copy]; }
    NSUInteger n = dbData.length / sizeof(float), np = pitchData.length / sizeof(float);
    const float *db = dbData.bytes, *pz = pitchData.bytes;
    NSMutableDictionary *o = [NSMutableDictionary dictionary];
    o[@"seconds"] = @(n * 0.02);
    if (n < 25) { o[@"warming"] = @YES; return o; }
    NSMutableArray *all = [NSMutableArray arrayWithCapacity:n];
    for (NSUInteger f = 0; f < n; f++) [all addObject:@(db[f])];
    double thr = SpeechThreshold(db, n);
    (void)all;
    BOOL *on = calloc(n, sizeof(BOOL));
    NSMutableArray *loud = [NSMutableArray array], *pit = [NSMutableArray array];
    for (NSUInteger f = 0; f < n; f++) if (db[f] > thr) {
        on[f] = YES;
        [loud addObject:@(db[f])];
        if (f < np && pz[f] > 0) [pit addObject:@(pz[f])];
    }
    // Level right now, and whether you're sounding.
    double now = 0; for (NSUInteger f = n - 5; f < n; f++) now += db[f];
    o[@"levelDb"] = @(round(now / 5));
    BOOL activeNow = NO; for (NSUInteger f = n - 8; f < n; f++) if (on[f]) activeNow = YES;
    o[@"activeNow"] = @(activeNow);

    // Breath: the current unbroken sound and the longest one.
    NSUInteger best = 0, runStart = 0, lastOn = 0; BOOL in = NO;
    for (NSUInteger f = 0; f < n; f++) {
        if (!on[f]) continue;
        if (!in || f - lastOn > 15) { runStart = f; in = YES; }
        lastOn = f;
        best = MAX(best, lastOn - runStart + 1);
    }
    o[@"longestRunSec"] = @(round(best * 0.02 * 10) / 10);
    o[@"currentRunSec"] = @(in && n - 1 - lastOn <= 15 ? round((lastOn - runStart + 1) * 0.02 * 10) / 10 : 0);

    if (loud.count >= 50) o[@"loudnessRangeDb"] = @(lround(PercentileOf([loud mutableCopy], 0.9) - PercentileOf([loud mutableCopy], 0.1)));
    if (pit.count >= 50) {
        double p10 = PercentileOf([pit mutableCopy], 0.1), p90 = PercentileOf([pit mutableCopy], 0.9);
        o[@"pitchRangeSt"] = @(round(12 * log2(p90 / p10) * 10) / 10);
    }
    for (NSInteger f = (NSInteger)MIN(np, n) - 1; f >= (NSInteger)MIN(np, n) - 10 && f >= 0; f--) if (on[f] && pz[f] > 0) { o[@"pitchHzNow"] = @(lround(pz[f])); break; }

    // Pauses of 0.5 to 3 s between sounds, per speaking minute (same rule as after the rep).
    NSUInteger silent = 0, pauses = 0; double longSil = 0; BOOL any = NO; NSUInteger first = 0, last = 0;
    for (NSUInteger f = 0; f < n; f++) {
        if (on[f]) {
            if (any && silent >= 25) { if (silent > 150) longSil += silent * 0.02; else pauses++; }
            if (!any) first = f;
            any = YES; last = f; silent = 0;
        } else if (any) silent++;
    }
    double speaking = any ? MAX(0, (last - first + 1) * 0.02 - longSil) : 0;
    o[@"speakingSec"] = @(round(speaking));
    o[@"pauses"] = @(pauses);
    if (speaking >= 5) o[@"pausesPerMin"] = @(round(pauses / (speaking / 60) * 10) / 10);

    // Trailing off: each finished stretch of 3 s or more, its last 0.8 s against its typical level.
    // While you're still talking, the last 0.4 s against this stretch's typical level, so a fade shows as it happens.
    __block NSUInteger checked = 0, trailed = 0; __block BOOL lastTrailed = NO;
    NSMutableArray *turn = [NSMutableArray array]; NSUInteger gap = 0;
    void (^close)(void) = ^{
        if (turn.count >= 150) {
            double tail = 0; for (NSUInteger k = turn.count - 40; k < turn.count; k++) tail += [turn[k] doubleValue];
            tail /= 40;
            double med = PercentileOf([turn mutableCopy], 0.5);
            checked++;
            BOOL t = med - tail >= 6;
            if (t) trailed++;
            lastTrailed = t;
        }
        [turn removeAllObjects];
    };
    for (NSUInteger f = 0; f < n; f++) {
        if (on[f]) { [turn addObject:@(db[f])]; gap = 0; }
        else if (turn.count && ++gap >= 25) close();
    }
    if (turn.count >= 60 && activeNow) {
        double tail = 0; NSUInteger k0 = turn.count - 20; for (NSUInteger k = k0; k < turn.count; k++) tail += [turn[k] doubleValue];
        tail /= 20;
        o[@"fadingNowDb"] = @(lround(PercentileOf([turn mutableCopy], 0.5) - tail));
    }
    o[@"checkedEndings"] = @(checked); o[@"trailedEndings"] = @(trailed); o[@"lastEndingTrailed"] = @(lastTrailed);

    // The silence going on right now (the beat meter), and how many beats of 0.7 to 1.5 s so far.
    if (any) {
        NSUInteger tail = 0; for (NSInteger f = (NSInteger)n - 1; f >= 0 && !on[f]; f--) tail++;
        o[@"silentNowSec"] = @(round(tail * 0.02 * 10) / 10);
        NSUInteger beats = 0, sil = 0; BOOL started = NO;
        for (NSUInteger f = 0; f < n; f++) {
            if (on[f]) { if (started && sil >= 35 && sil <= 75) beats++; started = YES; sil = 0; }
            else if (started) sil++;
        }
        o[@"beatsSoFar"] = @(beats);
    }
    // A rough live pace: syllable peaks in the loudness, about 1.5 syllables to a word. The real figure comes after, from the words.
    if (speaking >= 5) {
        NSUInteger syl = 0; long lastPeak = -10;
        for (NSUInteger f = 2; f + 1 < n; f++) {
            if (!on[f] || db[f] < db[f - 1] || db[f] < db[f + 1]) continue;
            double dip = MIN(db[f - 1], db[f - 2]);
            for (NSUInteger k = (f >= 6 ? f - 6 : 0); k < f; k++) dip = MIN(dip, db[k]);
            if (db[f] - dip >= 3 && (long)f - lastPeak >= 6) { syl++; lastPeak = (long)f; }
        }
        o[@"wpmLive"] = @(lround(syl / 1.5 / (speaking / 60)));
    }
    // A punch: the loudest moment of the last 1.5 s against your typical speaking level.
    if (loud.count >= 50 && n >= 75) {
        double med = PercentileOf([loud mutableCopy], 0.5), peak = -120;
        for (NSUInteger f = n - 75; f < n; f++) if (on[f]) peak = MAX(peak, db[f]);
        if (peak > -120) o[@"punchDb"] = @(lround(peak - med));
        double best = -120; for (NSUInteger f = 0; f < n; f++) if (on[f]) best = MAX(best, db[f]);
        o[@"bestPunchDb"] = @(lround(best - med));
    }
    free(on);
    return o;
}
@end

NSArray<NSDictionary *> *BoloLiveTargets(NSDictionary *spec, NSDictionary *live) {
    NSMutableArray *t = [NSMutableArray array];
    BOOL warming = [live[@"warming"] boolValue];
    // state: ok (in range), low or high (outside, with which way to go), wait (not enough sound yet), after (needs the words)
    if (spec[@"held"]) {
        double goal = [spec[@"held"] doubleValue], cur = [live[@"currentRunSec"] doubleValue], best = [live[@"longestRunSec"] doubleValue];
        [t addObject:@{@"key": @"held", @"label": @"Breath hold", @"hint": @"One unbroken sound. Tiny gaps under 0.3 s still count.",
                       @"value": [NSString stringWithFormat:@"%.1f s now · best %.1f s", cur, best], @"target": [NSString stringWithFormat:@"%.0f s or more", goal],
                       @"state": best >= goal ? @"ok" : warming || best == 0 ? @"wait" : @"low", @"frac": @(MIN(1.0, MAX(cur, best) / goal)),
                       @"tip": best >= goal ? @"Held. Keep going or stop when you like." : cur > 0 ? @"Keep the sound going, let the air out slowly." : @"Breathe low, then start the sound."}];
    }
    NSNumber *range = live[@"loudnessRangeDb"];
    if (spec[@"steady"]) {
        double goal = [spec[@"steady"] doubleValue], r = [range doubleValue];
        [t addObject:@{@"key": @"steady", @"label": @"Steady volume", @"hint": @"How much your loudness swings, quietest to loudest.",
                       @"value": range ? [NSString stringWithFormat:@"%.0f dB swing", r] : @"listening", @"target": [NSString stringWithFormat:@"%.0f dB or less", goal],
                       @"state": !range ? @"wait" : r <= goal ? @"ok" : @"high", @"frac": @(range ? MIN(1.0, r / (goal * 2)) : 0), @"mark": @0.5,
                       @"tip": !range ? @"Keep sounding." : r <= goal ? @"Nice and level." : @"Too much swing. Keep the same volume from start to end."}];
    }
    if (spec[@"varied"]) {
        double goal = [spec[@"varied"] doubleValue], r = [range doubleValue];
        [t addObject:@{@"key": @"varied", @"label": @"Volume contrast", @"hint": @"Difference between your quiet and strong words.",
                       @"value": range ? [NSString stringWithFormat:@"%.0f dB swing", r] : @"listening", @"target": [NSString stringWithFormat:@"%.0f dB or more", goal],
                       @"state": !range ? @"wait" : r >= goal ? @"ok" : @"low", @"frac": @(range ? MIN(1.0, r / (goal * 1.5)) : 0), @"mark": @(1 / 1.5),
                       @"tip": !range ? @"Keep reading." : r >= goal ? @"Good contrast." : @"Punch the key word louder than the rest."}];
    }
    if (spec[@"pitch"]) {
        double goal = [spec[@"pitch"] doubleValue]; NSNumber *st = live[@"pitchRangeSt"];
        [t addObject:@{@"key": @"pitch", @"label": @"Pitch variety", @"hint": @"Distance between your low and high notes, in semitones.",
                       @"value": st ? [NSString stringWithFormat:@"%.1f semitones", st.doubleValue] : @"listening", @"target": [NSString stringWithFormat:@"%.0f or more", goal],
                       @"state": !st ? @"wait" : st.doubleValue >= goal ? @"ok" : @"low", @"frac": @(st ? MIN(1.0, st.doubleValue / (goal * 1.5)) : 0), @"mark": @(1 / 1.5),
                       @"tip": !st ? @"Keep talking." : st.doubleValue >= goal ? @"Lively. Keep that movement." : @"Too flat. Let the voice rise on key words and fall at the end."}];
    }
    if (spec[@"pauses"]) {
        double goal = [spec[@"pauses"] doubleValue]; NSNumber *pm = live[@"pausesPerMin"];
        [t addObject:@{@"key": @"pauses", @"label": @"Pauses", @"hint": @"Silences of half a second to 3 seconds, per minute of talking.",
                       @"value": pm ? [NSString stringWithFormat:@"%.1f a minute (%@ so far)", pm.doubleValue, live[@"pauses"]] : [NSString stringWithFormat:@"%@ so far", live[@"pauses"] ?: @0],
                       @"target": [NSString stringWithFormat:@"%.0f or more a minute", goal],
                       @"state": !pm ? @"wait" : pm.doubleValue >= goal ? @"ok" : @"low", @"frac": @(pm ? MIN(1.0, pm.doubleValue / (goal * 1.5)) : 0), @"mark": @(1 / 1.5),
                       @"tip": !pm ? @"Keep going." : pm.doubleValue >= goal ? @"Good use of silence." : @"Stop for a full beat after a sentence or before a number."}];
    }
    if ([spec[@"noTrail"] boolValue]) {
        NSInteger fading = [live[@"fadingNowDb"] integerValue], trailed = [live[@"trailedEndings"] integerValue], checked = [live[@"checkedEndings"] integerValue];
        NSString *state = fading >= 6 ? @"high" : trailed > 0 ? @"high" : checked ? @"ok" : @"wait";
        [t addObject:@{@"key": @"noTrail", @"label": @"Strong endings", @"hint": @"The end of each sentence as loud as the rest.",
                       @"value": fading >= 6 ? @"fading right now" : checked ? [NSString stringWithFormat:@"%ld of %ld endings faded", (long)trailed, (long)checked] : @"listening",
                       @"target": @"no fading", @"state": state, @"frac": @(fading >= 6 ? 0.25 : checked ? 1.0 - (double)trailed / checked : 0),
                       @"tip": fading >= 6 ? @"Lift it: finish the sentence at full volume." : trailed ? @"An ending faded. Land the last word." : @"Keep the last word as strong as the first."}];
    }
    if (spec[@"beats"]) {
        BOOL numbers = [spec[@"beats"] isEqualToString:@"numbers"], sections = [spec[@"beats"] isEqualToString:@"sections"];
        double lo = sections ? 1.5 : 0.7, hi = sections ? 3.0 : 1.5, top = sections ? 4.0 : 2.5;
        NSNumber *sn = live[@"silentNowSec"];
        double cur = [sn doubleValue];
        BOOL quietNow = sn && cur >= 0.2;
        NSString *state = !quietNow ? @"wait" : cur > hi + 0.5 ? @"high" : cur >= lo ? @"ok" : @"wait";
        [t addObject:@{@"key": @"beat", @"label": numbers ? @"Beat before numbers" : @"Pause after sentences",
                       @"hint": numbers ? @"About one second of silence just before each number. Checked number by number when you stop."
                                        : sections ? @"Two seconds of silence where a new idea starts. Checked sentence by sentence when you stop."
                                                   : @"About one second of silence after each sentence. Checked sentence by sentence when you stop.",
                       @"value": quietNow ? [NSString stringWithFormat:@"%.1f s of silence", cur] : [NSString stringWithFormat:@"%@ so far", live[@"beatsSoFar"] ?: @0],
                       @"target": sections ? @"about 2 s" : @"about 1 s", @"state": state,
                       @"frac": @(quietNow ? MIN(1.0, cur / top) : 0), @"bandLo": @(lo / top), @"bandHi": @(hi / top),
                       @"tip": !quietNow ? (numbers ? @"Before each number, stop and count \"one-and\"." : @"At each full stop, stop and count \"one-and\".")
                             : cur > hi + 0.5 ? @"That's long. Carry on." : cur >= lo ? @"That's a beat. Carry on." : @"Hold it a moment longer."}];
    }
    if (spec[@"punch"]) {
        double goal = [spec[@"punch"] doubleValue]; NSNumber *pn = live[@"punchDb"], *best = live[@"bestPunchDb"];
        BOOL hit = best && best.doubleValue >= goal;
        [t addObject:@{@"key": @"punch", @"label": @"Key word punch", @"hint": @"How far your strongest word rises above your usual level.",
                       @"value": pn ? [NSString stringWithFormat:@"%+.0f dB now · best %+.0f dB", pn.doubleValue, best.doubleValue] : @"listening",
                       @"target": [NSString stringWithFormat:@"%.0f dB above your usual", goal],
                       @"state": !pn ? @"wait" : hit ? @"ok" : @"low", @"frac": @(pn ? MAX(0, MIN(1.0, pn.doubleValue / (goal * 1.6))) : 0), @"mark": @(1 / 1.6),
                       @"tip": !pn ? @"Keep reading." : hit ? @"That word stood out." : @"Give the key word more weight than its neighbours."}];
    }
    if (spec[@"wpm"]) {
        NSArray *w = spec[@"wpm"];
        double lo = [w[0] doubleValue], hi = [w[1] doubleValue], top = hi * 1.4;
        NSNumber *est = live[@"wpmLive"];
        if (est) {
            double v = est.doubleValue;
            [t addObject:@{@"key": @"wpm", @"label": @"Pace", @"hint": @"Words a minute.",
                           @"value": [NSString stringWithFormat:@"about %.0f wpm", v], @"target": [NSString stringWithFormat:@"%@ to %@ wpm", w[0], w[1]],
                           @"state": v < lo ? @"low" : v > hi ? @"high" : @"ok", @"frac": @(MIN(1.0, v / top)), @"bandLo": @(lo / top), @"bandHi": @(hi / top),
                           @"tip": v < lo ? @"A touch slow. Keep it moving." : v > hi ? @"Too fast. Slow down and let the pauses in." : @"Good pace. The exact figure comes when you stop."}];
        } else
            [t addObject:@{@"key": @"wpm", @"label": @"Pace", @"hint": @"Words a minute. A live estimate after a few seconds, the exact figure when you stop.",
                           @"value": @"after a few seconds", @"target": [NSString stringWithFormat:@"%@ to %@ wpm", w[0], w[1]], @"state": @"after", @"frac": @0,
                           @"tip": @"Aim for an easy, unhurried pace."}];
    }
    return t;
}

// A finish that trails into filler ("so yeah", "anyway", "does that make sense?") instead of stopping on the point.
NSString *BoloMessyExit(NSString *transcript) {
    NSString *t = [[transcript ?: @"" lowercaseString] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:
        @"(so yeah|yeah so|so that's it|that's it|that's all|anyway|anyways|does that make sense|you know|i guess|so basically|okay so|ok so|and stuff|and all that)[\\s,.?!]*$" options:0 error:nil];
    NSTextCheckingResult *m = [re firstMatchInString:t options:0 range:NSMakeRange(0, t.length)];
    if (!m) return nil;
    // Only count it when it is tacked on after the point, not the whole answer.
    if (m.range.location < 12) return nil;
    return [t substringWithRange:[m rangeAtIndex:1]];
}

NSArray<NSDictionary *> *BoloTargetsFromSpec(NSDictionary *spec, NSDictionary *voice, NSString *transcript, double seconds, double limit) {
    NSDictionary *me = voice[@"me"];
    NSMutableArray *t = [NSMutableArray array];
    NSArray *wpm = spec[@"wpm"];
    if (wpm && me[@"wpm"]) {
        double w = [me[@"wpm"] doubleValue];
        [t addObject:@{@"label": @"Pace", @"value": [NSString stringWithFormat:@"%.0f wpm", w], @"target": [NSString stringWithFormat:@"%@ to %@", wpm[0], wpm[1]],
                       @"met": @(w >= [wpm[0] doubleValue] && w <= [wpm[1] doubleValue])}];
    } else if (wpm) [t addObject:@{@"label": @"Pace", @"value": @"too short", @"target": [NSString stringWithFormat:@"%@ to %@", wpm[0], wpm[1]], @"met": @NO}];
    if (spec[@"pauses"]) {
        double p = [me[@"pausesPerMin"] doubleValue];
        [t addObject:@{@"label": @"Pauses", @"value": [NSString stringWithFormat:@"%.1f / min", p], @"target": [NSString stringWithFormat:@"%@ or more", spec[@"pauses"]],
                       @"met": @(me[@"pausesPerMin"] && p >= [spec[@"pauses"] doubleValue])}];
    }
    if (spec[@"pitch"]) {
        double st = [me[@"pitchRangeSt"] doubleValue];
        [t addObject:@{@"label": @"Pitch variety", @"value": me[@"pitchRangeSt"] ? [NSString stringWithFormat:@"%.1f semitones", st] : @"too little speech to measure",
                       @"target": [NSString stringWithFormat:@"%@ or more", spec[@"pitch"]], @"met": @(me[@"pitchRangeSt"] && st >= [spec[@"pitch"] doubleValue])}];
    }
    if ([spec[@"noTrail"] boolValue]) {
        BOOL checked = me[@"checkedTurns"] != nil, trailed = [me[@"trailedTurns"] intValue] > 0;
        [t addObject:@{@"label": @"Trailing off", @"value": !checked ? @"not measured" : trailed ? @"yes" : @"no", @"target": @"no", @"met": @(checked && !trailed)}];
    }
    if (spec[@"held"]) {
        double h = [me[@"longestRunSec"] doubleValue];
        [t addObject:@{@"label": @"Breath hold", @"value": [NSString stringWithFormat:@"%.1f s", h], @"target": [NSString stringWithFormat:@"%@ s or more", spec[@"held"]],
                       @"met": @(h >= [spec[@"held"] doubleValue])}];
    }
    if (spec[@"steady"]) {
        double r = [me[@"loudnessRangeDb"] doubleValue];
        [t addObject:@{@"label": @"Steady volume", @"value": me[@"loudnessRangeDb"] ? [NSString stringWithFormat:@"%.0f dB range", r] : @"not measured",
                       @"target": [NSString stringWithFormat:@"%@ dB or less", spec[@"steady"]], @"met": @(me[@"loudnessRangeDb"] && r <= [spec[@"steady"] doubleValue])}];
    }
    if (spec[@"varied"]) {
        double r = [me[@"loudnessRangeDb"] doubleValue];
        [t addObject:@{@"label": @"Volume contrast", @"value": me[@"loudnessRangeDb"] ? [NSString stringWithFormat:@"%.0f dB range", r] : @"not measured",
                       @"target": [NSString stringWithFormat:@"%@ dB or more", spec[@"varied"]], @"met": @(me[@"loudnessRangeDb"] && r >= [spec[@"varied"] doubleValue])}];
    }
    if (spec[@"hedges"] && transcript.length) {
        NSUInteger h = [BoloTranscriptStats([NSString stringWithFormat:@"**[00:00:00] Me:** %@", transcript])[@"hedges"] unsignedIntegerValue];
        [t addObject:@{@"label": @"Hedges", @"value": [NSString stringWithFormat:@"%lu", (unsigned long)h], @"target": [NSString stringWithFormat:@"%@ or fewer", spec[@"hedges"]],
                       @"met": @(h <= [spec[@"hedges"] unsignedIntegerValue])}];
    }
    if (spec[@"beats"]) {
        NSDictionary *bc = voice[@"beatCheck"];
        NSUInteger hits = [bc[@"hits"] unsignedIntegerValue], total = [bc[@"total"] unsignedIntegerValue];
        BOOL numbers = [spec[@"beats"] isEqualToString:@"numbers"];
        NSString *what = numbers ? @"numbers" : @"sentences";
        [t addObject:@{@"label": numbers ? @"Beats before numbers" : @"Pauses after sentences",
                       @"value": !bc ? @"not measured" : total ? [NSString stringWithFormat:@"%lu of %lu", (unsigned long)hits, (unsigned long)total] : [NSString stringWithFormat:@"no %@ heard", what],
                       @"target": @"at least 4 in 5", @"met": @(total > 0 && hits * 5 >= total * 4)}];
    }
    if ([spec[@"cleanExit"] boolValue] && transcript.length) {
        NSString *tail = BoloMessyExit(transcript);
        [t addObject:@{@"label": @"Clean exit", @"value": tail ? [NSString stringWithFormat:@"ended on \u201C%@\u201D", tail] : @"stopped on the point",
                       @"target": @"stop on the point", @"met": @(tail == nil)}];
    }
    if (limit > 0) [t addObject:@{@"label": @"Time", @"value": [NSString stringWithFormat:@"%.0f s", seconds],
                                  @"target": [NSString stringWithFormat:@"under %.0f s", limit], @"met": @(seconds <= limit + 2)}];
    return t;
}

BOOL BoloLessonPassed(NSDictionary *lesson, NSArray<NSDictionary *> *targets, NSDictionary *feedback) {
    NSDictionary *pass = lesson[@"pass"];
    if ([lesson[@"strictTime"] boolValue])
        for (NSDictionary *t in targets) if ([t[@"label"] isEqualToString:@"Time"] && ![t[@"met"] boolValue]) return NO;
    if (pass[@"minScore"]) {
        id sc = feedback[@"score"];
        return [sc isKindOfClass:[NSNumber class]] && [sc doubleValue] >= [pass[@"minScore"] doubleValue];
    }
    // Time isn't a skill target, so it doesn't count toward passing; everything else does.
    NSUInteger met = 0, total = 0;
    for (NSDictionary *t in targets) {
        if ([t[@"label"] isEqualToString:@"Time"]) continue;
        total++;
        if ([t[@"met"] boolValue]) met++;
    }
    NSUInteger need = MIN(total, [pass[@"minTargets"] unsignedIntegerValue] ?: total);
    return total > 0 && met >= need;
}

#pragma mark - Gym game

NSDictionary *BoloGymPathState(NSString *pathId, NSArray<NSDictionary *> *log);

NSUInteger BoloGymEntryXP(NSDictionary *e) {
    if ([e[@"kind"] isEqualToString:@"warmup"]) return 10;
    if ([e[@"kind"] isEqualToString:@"bonus"]) return 5;
    if (![e[@"kind"] isEqualToString:@"rep"]) return 0;
    NSUInteger xp = 5 + MIN(10, 3 * [e[@"targetsMet"] unsignedIntegerValue]);
    if ([e[@"passed"] boolValue]) xp += 10;
    if (Str(e[@"fromCall"]).length) xp += 10;   // practised straight from a call
    return xp;
}

static NSArray *QuestPool(void) {
    return @[@{@"id": @"warmup", @"title": @"Finish the daily warm-up"},
             @{@"id": @"reps2", @"title": @"Do 2 practice reps"},
             @{@"id": @"lesson", @"title": @"Pass a lesson on your path"},
             @{@"id": @"nohedge", @"title": @"Do a rep with zero hedges"},
             @{@"id": @"pauses", @"title": @"Hit 2 pauses a minute in a rep"},
             @{@"id": @"pitch", @"title": @"Reach 6 semitones of pitch variety"},
             @{@"id": @"goal", @"title": @"Reach your daily goal"}];
}

// Three quests a day, the same all day: one habit, one tied to your weakest focus skill, one to keep moving on your path.
NSArray<NSDictionary *> *BoloGymQuestsForDay(NSDate *day, NSArray<NSString *> *focusSkills) {
    NSInteger n = (NSInteger)floor([day timeIntervalSince1970] / 86400);
    NSString *habit = n % 2 ? @"warmup" : @"reps2";
    NSString *skill = @"nohedge";
    NSString *f = focusSkills.firstObject;
    if ([f isEqualToString:@"pace"]) skill = @"pauses";
    else if ([f isEqualToString:@"voice"]) skill = @"pitch";
    else if (!f) skill = @[@"nohedge", @"pauses", @"pitch"][(NSUInteger)(n % 3)];
    NSString *third = n % 3 == 0 ? @"goal" : @"lesson";
    NSMutableArray *out = [NSMutableArray array];
    for (NSString *ident in @[habit, skill, third])
        for (NSDictionary *q in QuestPool()) if ([q[@"id"] isEqualToString:ident]) [out addObject:q];
    return out;
}

static NSArray *LeagueNames(void) { return @[@"Bronze", @"Silver", @"Gold", @"Platinum", @"Diamond"]; }

NSDictionary *BoloGymGame(NSArray<NSDictionary *> *log, NSArray<NSDictionary *> *coachHistory, NSString *pathId,
                          NSArray<NSString *> *focusSkills, NSUInteger dailyGoal, NSDate *now) {
    NSCalendar *cal = [NSCalendar currentCalendar];
    NSDate *today = [cal startOfDayForDate:now];
    // XP and activity per day. Coached meetings earn XP too, but only practice keeps the streak.
    NSMutableDictionary<NSDate *, NSNumber *> *xpByDay = [NSMutableDictionary dictionary];
    NSMutableSet *activeDays = [NSMutableSet set];
    NSMutableArray *todays = [NSMutableArray array];
    for (NSDictionary *e in log) {
        NSDate *d = [cal startOfDayForDate:e[@"date"]];
        xpByDay[d] = @([xpByDay[d] unsignedIntegerValue] + BoloGymEntryXP(e));
        [activeDays addObject:d];
        if ([d isEqualToDate:today]) [todays addObject:e];
    }
    for (NSDictionary *h in coachHistory) {
        if (!BoloMeetingTypeIsCoached(h[@"type"])) continue;
        NSDate *d = [cal startOfDayForDate:h[@"date"]];
        xpByDay[d] = @([xpByDay[d] unsignedIntegerValue] + 15);
    }

    // Quests and the chest (all three done) add to today's XP.
    NSUInteger xpToday = [xpByDay[today] unsignedIntegerValue];
    NSArray *quests = BoloGymQuestsForDay(today, focusSkills);
    NSMutableArray *questOut = [NSMutableArray array];
    NSUInteger reps = 0, passed = 0; BOOL warm = NO, nohedge = NO, pauses = NO, pitch = NO;
    for (NSDictionary *e in todays) {
        if ([e[@"kind"] isEqualToString:@"warmup"]) warm = YES;
        if (![e[@"kind"] isEqualToString:@"rep"]) continue;
        reps++;
        if ([e[@"passed"] boolValue]) passed++;
        if (e[@"hedges"] && [e[@"hedges"] intValue] == 0 && [e[@"transcript"] length]) nohedge = YES;
        if ([e[@"pausesPerMin"] doubleValue] >= 2) pauses = YES;
        if ([e[@"pitchRangeSt"] doubleValue] >= 6) pitch = YES;
    }
    NSUInteger doneCount = 0;
    for (NSDictionary *q in quests) {
        NSString *ident = q[@"id"];
        BOOL done = [ident isEqualToString:@"warmup"] ? warm : [ident isEqualToString:@"reps2"] ? reps >= 2 : [ident isEqualToString:@"lesson"] ? passed > 0
                  : [ident isEqualToString:@"nohedge"] ? nohedge : [ident isEqualToString:@"pauses"] ? pauses : [ident isEqualToString:@"pitch"] ? pitch
                  : xpToday >= dailyGoal;
        NSString *progress = [ident isEqualToString:@"reps2"] ? [NSString stringWithFormat:@"%lu of 2", (unsigned long)MIN(reps, 2)]
                           : [ident isEqualToString:@"goal"] ? [NSString stringWithFormat:@"%lu of %lu XP", (unsigned long)MIN(xpToday, dailyGoal), (unsigned long)dailyGoal] : (done ? @"Done" : @"");
        if (done) doneCount++;
        [questOut addObject:@{@"id": ident, @"title": q[@"title"], @"done": @(done), @"progress": progress}];
    }
    BOOL chest = doneCount == quests.count;
    xpToday += doneCount * 5 + (chest ? 15 : 0);
    xpByDay[today] = @(xpToday);

    // Streak with freezes: practise any day to keep it; every 7 days in a row earns a freeze (up to 2),
    // and a freeze covers one missed day automatically. Today only breaks the streak once it's over.
    NSUInteger streak = 0, freezes = 0;
    NSMutableArray *frozenDays = [NSMutableArray array];
    NSDate *first = nil;
    for (NSDate *d in activeDays) if (!first || [d compare:first] == NSOrderedAscending) first = d;
    for (NSDate *d = first; d && [d compare:today] != NSOrderedDescending; d = [cal dateByAddingUnit:NSCalendarUnitDay value:1 toDate:d options:0]) {
        if ([activeDays containsObject:d]) {
            streak++;
            if (streak % 7 == 0) freezes = MIN(2, freezes + 1);
        } else if ([d isEqualToDate:today]) {
            break;
        } else if (freezes > 0 && streak > 0) {
            freezes--; [frozenDays addObject:d];
        } else streak = 0;
    }
    BOOL activeToday = [activeDays containsObject:today];
    NSUInteger milestone = 0;
    for (NSNumber *m in @[@7, @30, @100, @365]) if (activeToday && streak == m.unsignedIntegerValue) milestone = streak;

    // League: this week's XP against your own usual week (the average of the previous four weeks you practised).
    NSDate *weekStart = nil;
    [cal rangeOfUnit:NSCalendarUnitWeekOfYear startDate:&weekStart interval:NULL forDate:now];
    NSUInteger weekXP = 0;
    NSMutableArray *prior = [NSMutableArray array];
    for (NSInteger w = 1; w <= 4; w++) {
        NSDate *ws = [cal dateByAddingUnit:NSCalendarUnitWeekOfYear value:-w toDate:weekStart options:0];
        NSDate *we = [cal dateByAddingUnit:NSCalendarUnitWeekOfYear value:1 toDate:ws options:0];
        NSUInteger sum = 0;
        for (NSDate *d in xpByDay) if ([d compare:ws] != NSOrderedAscending && [d compare:we] == NSOrderedAscending) sum += [xpByDay[d] unsignedIntegerValue];
        if (sum) [prior addObject:@(sum)];
    }
    for (NSDate *d in xpByDay) if ([d compare:weekStart] != NSOrderedAscending) weekXP += [xpByDay[d] unsignedIntegerValue];
    double usual = prior.count >= 2 ? Avg(prior) : dailyGoal * 5.0;   // until there's history: five goal days a week
    double ratio = usual > 0 ? weekXP / usual : 0;
    NSUInteger tier = ratio >= 1.5 ? 4 : ratio >= 1.2 ? 3 : ratio >= 0.9 ? 2 : ratio >= 0.6 ? 1 : 0;
    const double bands[] = {0.6, 0.9, 1.2, 1.5};
    NSUInteger nextAt = tier < 4 ? (NSUInteger)ceil(usual * bands[tier]) : 0;

    // This week, Monday first: which days had any practice (Today's week strip).
    NSCalendar *wc = [cal copy];
    wc.firstWeekday = 2;
    NSDate *stripStart = nil;
    [wc rangeOfUnit:NSCalendarUnitWeekOfYear startDate:&stripStart interval:NULL forDate:today];
    NSMutableArray *weekDays = [NSMutableArray array];
    for (NSInteger i = 0; i < 7; i++) {
        NSDate *d = [cal startOfDayForDate:[cal dateByAddingUnit:NSCalendarUnitDay value:i toDate:stripStart options:0]];
        [weekDays addObject:@([activeDays containsObject:d])];
    }

    return @{@"xpToday": @(xpToday), @"goal": @(dailyGoal), @"goalMet": @(xpToday >= dailyGoal), @"activeToday": @(activeToday), @"weekDays": weekDays,
             @"streak": @(streak), @"freezes": @(freezes), @"frozenDays": frozenDays, @"milestone": @(milestone),
             @"quests": questOut, @"chest": @(chest),
             @"weekXP": @(weekXP), @"usualWeekXP": @(lround(usual)), @"league": LeagueNames()[tier], @"leagueTier": @(tier),
             @"nextLeague": tier < 4 ? LeagueNames()[tier + 1] : @"", @"nextLeagueAt": @(nextAt),
             @"path": pathId.length ? BoloGymPathState(pathId, log) : @{}};
}

NSDictionary *BoloGymPathState(NSString *pathId, NSArray<NSDictionary *> *log) {
    NSDictionary *path = nil;
    for (NSDictionary *p in BoloGymPaths()) if ([p[@"id"] isEqualToString:pathId]) path = p;
    if (!path) return @{};
    NSMutableSet *passed = [NSMutableSet set];
    for (NSDictionary *e in log) if ([e[@"passed"] boolValue] && Str(e[@"lessonId"]).length) [passed addObject:e[@"lessonId"]];
    NSMutableArray *units = [NSMutableArray array];
    NSString *current = nil;
    NSUInteger done = 0, total = 0;
    for (NSDictionary *u in path[@"units"]) {
        // Passing a unit's checkpoint completes the whole unit (testing out, as Duolingo allows).
        BOOL unitDone = NO;
        for (NSDictionary *l in u[@"lessons"]) if ([l[@"checkpoint"] boolValue] && [passed containsObject:l[@"id"]]) unitDone = YES;
        NSMutableArray *nodes = [NSMutableArray array];
        for (NSDictionary *l in u[@"lessons"]) {
            total++;
            BOOL isDone = unitDone || [passed containsObject:l[@"id"]];
            NSString *status = isDone ? @"done" : (!current ? @"current" : @"locked");
            if (isDone) done++;
            if (!isDone && !current) current = l[@"id"];
            [nodes addObject:@{@"id": l[@"id"], @"title": l[@"title"], @"status": status, @"checkpoint": l[@"checkpoint"]}];
        }
        [units addObject:@{@"id": u[@"id"], @"name": u[@"name"], @"nodes": nodes, @"done": @(unitDone)}];
    }
    return @{@"id": pathId, @"name": path[@"name"], @"units": units, @"current": current ?: @"", @"done": @(done), @"total": @(total)};
}
