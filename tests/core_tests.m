// Tests the parts of Bolo that don't need the screen, keyboard or microphone.
// Usage: build/core_tests [--whisper] [--claude]
#import <Foundation/Foundation.h>
#import "BoloCore.h"

static int failures = 0;

static void Check(NSString *name, NSString *got, NSString *want) {
    BOOL ok = [got isEqualToString:want];
    if (!ok) failures++;
    printf("%s  %s: got \"%s\"%s\n", ok ? "PASS" : "FAIL", name.UTF8String, got.UTF8String,
           ok ? "" : [NSString stringWithFormat:@", wanted \"%@\"", want].UTF8String);
}

static void CheckTrue(NSString *name, BOOL cond) {
    if (!cond) failures++;
    printf("%s  %s\n", cond ? "PASS" : "FAIL", name.UTF8String);
}

static NSString *Say(NSString *voice, NSString *text, NSString *name) {
    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:name];
    BoloRun(@"/usr/bin/say", @[@"-v", voice, @"-o", path, @"--data-format=LEI16@16000", text], nil, nil, 60, nil, nil);
    return path;
}


// Reads a 16-bit mono WAV (skipping extra chunks like JUNK) into floats.
static NSData *ReadWavFloats(NSString *path) {
    NSData *d = [NSData dataWithContentsOfFile:path];
    const uint8_t *b = d.bytes; NSUInteger i = 12;
    while (i + 8 <= d.length) {
        uint32_t size; memcpy(&size, b + i + 4, 4);
        if (!memcmp(b + i, "data", 4)) {
            NSUInteger n = MIN(size, d.length - i - 8) / 2;
            NSMutableData *out = [NSMutableData dataWithLength:n * sizeof(float)];
            float *f = out.mutableBytes; const int16_t *p = (const int16_t *)(b + i + 8);
            for (NSUInteger k = 0; k < n; k++) f[k] = p[k] / 32768.f;
            return out;
        }
        i += 8 + size + (size & 1);
    }
    return nil;
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        NSArray *args = [[NSProcessInfo processInfo] arguments];

        printf("-- Hinglish romanizer\n");
        NSDictionary *rom = @{@"क्या": @"kya", @"है": @"hai", @"कल": @"kal", @"करना": @"karna", @"काम": @"kaam",
                              @"नहीं": @"nahin", @"मैं": @"main", @"हाँ": @"haan", @"ठीक": @"theek", @"अच्छा": @"accha",
                              @"में": @"mein", @"हूँ": @"hoon", @"बोलता": @"bolta", @"समझना": @"samajhna", @"समय": @"samay",
                              @"बात": @"baat", @"घर": @"ghar"};
        for (NSString *k in rom) Check(k, BoloRomanize(k), rom[k]);
        Check(@"sentence", BoloRomanize(@"क्या हाल है? मैं ठीक हूँ।"), @"kya haal hai? main theek hoon.");
        Check(@"mixed script", BoloRomanize(@"Meeting के बाद call करना"), @"Meeting ke baad call karna");

        printf("-- Clean-up\n");
        Check(@"noise tags and fillers", BoloCleanTranscript(@" um, so [BLANK_AUDIO] this is  a test . ", @{}), @"So this is a test.");
        Check(@"replacements", BoloCleanTranscript(@"I use whisper flow daily", @{@"whisper flow": @"Wispr Flow"}), @"I use Wispr Flow daily");
        Check(@"repeated sentence removed", BoloCleanTranscript(@"How are you doing here? How are you doing here?", @{}), @"How are you doing here?");
        Check(@"different sentences kept", BoloCleanTranscript(@"Can you re-open the ticket? And tell me what to do.", @{}), @"Can you re-open the ticket? And tell me what to do.");
        Check(@"keeps real words", BoloCleanTranscript(@"umbrella and human", @{}), @"Umbrella and human");
        Check(@"word loop collapsed", BoloCleanTranscript(@"I have plot code, factory, factory, factory, factory, factory, factory. cursor", @{}), @"I have plot code, factory. cursor");
        Check(@"short repeats kept", BoloCleanTranscript(@"no no no, that works", @{}), @"No no no, that works");
        Check(@"tail sorry dropped", BoloTrimDictationTail(@"Optimize the usage. - I'm sorry."), @"Optimize the usage.");
        Check(@"tail kar do dropped", BoloTrimDictationTail(@"Other coding agents? kar do"), @"Other coding agents?");
        Check(@"tail pair dropped", BoloTrimDictationTail(@"Look into it. Kardo, I am sorry."), @"Look into it.");
        Check(@"real sorry kept", BoloTrimDictationTail(@"Where did I start the work? Sorry, cancel this."), @"Where did I start the work? Sorry, cancel this.");
        Check(@"hinglish kar do kept", BoloTrimDictationTail(@"Isko fix kar do"), @"Isko fix kar do");
        Check(@"thanks kept", BoloTrimDictationTail(@"Send the file? Thanks."), @"Send the file? Thanks.");

        printf("-- Silence guard\n");
        {
            int rate = 16000; NSUInteger n = rate * 3;
            float *a = malloc(n * sizeof(float));
            srand48(7);
            // A noisy room: steady hiss well above dead silence (about -38 dB), nobody talking.
            for (NSUInteger i = 0; i < n; i++) a[i] = (float)((drand48() - 0.5) * 0.04);
            double room = BoloVoicedSeconds(a, n, rate);
            // Same room, plus one second of a voice-like tone ten times louder.
            for (NSUInteger i = rate; i < 2 * rate; i++) a[i] += 0.2f * sinf(2 * M_PI * 180 * i / rate);
            double talk = BoloVoicedSeconds(a, n, rate);
            free(a);
            CheckTrue([NSString stringWithFormat:@"room noise alone isn't speech (%.2f s); a second of voice is (%.2f s)", room, talk], room < 0.2 && talk > 0.8);
            CheckTrue(@"Whisper's silence phrases are spotted, real sentences aren't",
                      BoloIsSilencePhrase(@"Thank you.") && BoloIsSilencePhrase(@" thanks for watching! ") && BoloIsSilencePhrase(@"धन्यवाद।")
                      && !BoloIsSilencePhrase(@"Thank you for the update on pricing.") && !BoloIsSilencePhrase(@"Send it today"));
        }
        printf("-- Meeting notes export\n");
        {
            NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:@"bolo-test-meeting"];
            [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
            BoloSetMeetingTypeInDir(dir, @"leading");
            BoloSetMeetingInfo(dir, @"title", @"Pricing review");
            BoloSetMeetingInfo(dir, @"othersName", @"Priya");
            BoloSaveMyNotes(dir, @"  Push for annual plans.  ");
            NSDictionary *info = BoloMeetingInfo(dir);
            CheckTrue(@"meeting details merge without losing the type; notes save trimmed",
                      [info[@"type"] isEqualToString:@"leading"] && [info[@"title"] isEqualToString:@"Pricing review"]
                      && [BoloMyNotesInDir(dir) isEqualToString:@"Push for annual plans."]);
            BoloSaveMyNotes(dir, @"   ");
            BoloSetMeetingInfo(dir, @"title", @"");
            CheckTrue(@"empty notes remove the file; an empty title clears the rename",
                      !BoloMyNotesInDir(dir).length && !BoloMeetingInfo(dir)[@"title"]);
            NSDictionary *sum = @{@"title": @"Pricing review", @"overview": @"We agreed enterprise pricing.", @"sections": @[],
                                  @"decisions": @[@{@"text": @"Forty a seat"}],
                                  @"action_items": @[@{@"text": @"Send the deck", @"owner": @"Me", @"kind": @"todo"},
                                                     @{@"text": @"Check finance", @"owner": @"Unassigned", @"kind": @"inferred"}]};
            NSString *tr = @"**[00:00:05] Others:** Let's do forty a seat.\n\n**[00:00:09] Me:** Agreed.\n";
            NSString *md = BoloMeetingMarkdown(@"Pricing review", @"Monday", sum, nil, @"Push for annual plans.", tr, @{@"Others": @"Priya"});
            CheckTrue(@"Markdown has one title, the summary, my notes and a named transcript",
                      [md hasPrefix:@"# Pricing review\n\n_Monday_"] && [md componentsSeparatedByString:@"# Pricing review"].count == 2
                      && [md containsString:@"## My notes\n\nPush for annual plans."] && [md containsString:@"[00:00:05] Priya: Let's do forty"]
                      && ![md containsString:@"**"]);
            Check(@"checklist skips Unassigned owners", BoloActionChecklist(sum), @"- [ ] Send the deck (Me)\n- [ ] Check finance\n");
            NSString *plain = BoloMarkdownToPlain(md);
            CheckTrue(@"plain text drops the Markdown marks", ![plain containsString:@"# "] && ![plain containsString:@"[ ]"] && [plain hasPrefix:@"Pricing review"]);
            CheckTrue([NSString stringWithFormat:@"read time: 460 words is 2 min, 10 words is 1 (%lu, %lu)",
                       (unsigned long)BoloReadMinutes([@"" stringByPaddingToLength:460 * 5 withString:@"word " startingAtIndex:0]), (unsigned long)BoloReadMinutes(@"a b c d e f g h i j")],
                      BoloReadMinutes([@"" stringByPaddingToLength:460 * 5 withString:@"word " startingAtIndex:0]) == 2 && BoloReadMinutes(@"a b c d e f g h i j") == 1 && BoloReadMinutes(@"") == 0);
            for (NSString *f in @[@"meeting.json", @"my-notes.md"]) [[NSFileManager defaultManager] removeItemAtPath:[dir stringByAppendingPathComponent:f] error:nil];
            [[NSFileManager defaultManager] removeItemAtPath:dir error:nil];
        }
        printf("-- Whisper settings\n");
        Check(@"hinglish uses hi", BoloWhisperLanguage(@"hinglish"), @"hi");
        Check(@"auto", BoloWhisperLanguage(@"auto"), @"auto");
        CheckTrue(@"hinglish prompt is Latin script", !BoloHasDevanagari(BoloWhisperPrompt(@"hinglish", @[@"Gourav"])));

        printf("-- Meeting apps\n");
        BOOL browser = NO;
        Check(@"zoom", BoloMeetingAppName(@"us.zoom.xos", &browser) ?: @"nil", @"Zoom");
        CheckTrue(@"zoom is not a browser", !browser);
        Check(@"chrome helper", BoloMeetingAppName(@"com.google.Chrome.helper", &browser) ?: @"nil", @"Google Chrome");
        CheckTrue(@"chrome is a browser", browser);
        Check(@"unknown app ignored", BoloMeetingAppName(@"com.apple.VoiceMemos", &browser) ?: @"nil", @"nil");

        printf("-- Merging Me and Others\n");
        NSArray *me = @[@{@"start": @0, @"end": @2000, @"text": @"Hi everyone, can you hear me?"},
                        @{@"start": @5200, @"end": @7000, @"text": @"Yes we should ship on Friday"}];
        NSArray *others = @[@{@"start": @4000, @"end": @6000, @"text": @"Yes, we should ship on Friday."}];
        NSArray *merged = BoloMergeSegments(me, others, 1000);
        CheckTrue(@"echo of the other side dropped from Me", merged.count == 2);
        Check(@"first speaker", merged.firstObject[@"speaker"], @"Me");
        Check(@"second speaker", merged.lastObject[@"speaker"], @"Others");
        NSString *md = BoloTranscriptMarkdown(@"Zoom call", [NSDate date], [NSDate date], merged);
        CheckTrue(@"markdown has timestamps", [md containsString:@"**[00:00:05] Others:**"]);

        printf("-- History and stats\n");
        CheckTrue(@"word count", BoloWordCount(@"Can you re-open the ticket? Haan, kal karte hain.") == 9);
        NSString *hist = [NSTemporaryDirectory() stringByAppendingPathComponent:@"bolo-history-test.jsonl"];
        NSISO8601DateFormatter *iso = [NSISO8601DateFormatter new];
        NSDate *now = [NSDate date];
        NSDate *yday = [now dateByAddingTimeInterval:-86400], *old = [now dateByAddingTimeInterval:-4 * 86400];
        NSString *lines = [NSString stringWithFormat:
            @"{\"time\":\"%@\",\"app\":\"Notes\",\"text\":\"one two three four\"}\n"
            @"{\"time\":\"%@\",\"app\":\"Notes\",\"text\":\"five six\",\"words\":2,\"seconds\":1.5}\n"
            @"not json\n"
            @"{\"time\":\"%@\",\"app\":\"Slack\",\"text\":\"seven eight nine ten\",\"words\":4,\"seconds\":2.5}\n",
            [iso stringFromDate:old], [iso stringFromDate:yday], [iso stringFromDate:now]];
        [lines writeToFile:hist atomically:YES encoding:NSUTF8StringEncoding error:nil];
        NSArray *rows = BoloLoadHistory(hist, 0);
        CheckTrue(@"bad lines skipped, newest first", rows.count == 3 && [rows[0][@"text"] isEqualToString:@"seven eight nine ten"]);
        CheckTrue(@"old rows get a word count", [rows[2][@"words"] integerValue] == 4);
        NSDictionary *st = BoloHistoryStats(rows, now);
        CheckTrue(@"total words", [st[@"totalWords"] integerValue] == 10);
        CheckTrue(@"words per minute from timed rows only (6 words in 4 s = 90)", [st[@"wpm"] integerValue] == 90);
        CheckTrue(@"streak is today + yesterday", [st[@"streak"] integerValue] == 2);
        CheckTrue(@"default transforms: Polish only", [BoloConfig new].transforms.count == 1);
        {   // Notetaker settings start cautious: ask first, never record without a yes, nothing hidden or bound.
            BoloConfig *nc = [BoloConfig new];
            Check(@"notetaker: call end asks first", nc.meetingEndAction, @"ask");
            CheckTrue(@"notetaker: no auto start, no auto open, not hidden",
                      !nc.autoStartNotes && !nc.openNotesWhenReady && !nc.hideFromScreenShare);
            Check(@"notetaker: shortcut off", nc.meetingShortcut, @"");
            CheckTrue(@"notetaker: two hour cap", nc.meetingMaxHours == 2);
        }

        printf("-- Learning from edits\n");
        NSString *dict = @"Can you re-open the ticket? And mujhe baada sakte ho ki kya karna hai phil?";
        NSString *before = [NSString stringWithFormat:@"Hi team, %@ Thanks", dict];
        NSString *after = [before stringByReplacingOccurrencesOfString:@"baada" withString:@"bata"];
        after = [after stringByReplacingOccurrencesOfString:@"phil?" withString:@"phir?"];
        NSArray *learned = BoloLearnCorrections(dict, before, after);
        CheckTrue([NSString stringWithFormat:@"two misheard words learned (%@)", learned], learned.count == 2 &&
                  [learned[0][@"from"] isEqualToString:@"baada"] && [learned[0][@"to"] isEqualToString:@"bata"] &&
                  [learned[1][@"to"] isEqualToString:@"phir"]);
        CheckTrue(@"rewrites are not learned", BoloLearnCorrections(dict, before,
                  [before stringByReplacingOccurrencesOfString:@"re-open the ticket" withString:@"close the bug"]).count == 0);
        CheckTrue(@"edits outside the dictation are ignored", BoloLearnCorrections(dict, before,
                  [before stringByReplacingOccurrencesOfString:@"Hi team" withString:@"Hello folks"]).count == 0);
        CheckTrue(@"names get their capitals", [[BoloLearnCorrections(@"thanks gourav for this", @"thanks gourav for this",
                  @"thanks Gourav for this") firstObject][@"to"] isEqualToString:@"Gourav"]);
        CheckTrue(@"short common words are left alone", BoloLearnCorrections(@"yeh kaam hai", @"yeh kaam hai", @"yeh kaam hain").count == 0);

        printf("-- Granola-style summary\n");
        CheckTrue(@"timestamp parsing", BoloTimestampSeconds(@"00:12:30") == 750 && BoloTimestampSeconds(@"[01:00:05]") == 3605 &&
                  BoloTimestampSeconds(@"12:30") == 750 && BoloTimestampSeconds(@"soon") < 0);
        NSString *reply = @"Sure, here you go:\n```json\n{\"title\": \"Beta launch sync\", \"overview\": \"We agreed to ship the beta.\", "
            @"\"sections\": [{\"heading\": \"Launch timing\", \"bullets\": [{\"text\": \"Ship the beta on Friday\", \"at\": \"0:01:05\", "
            @"\"children\": [{\"text\": \"Pricing still open\", \"at\": \"00:02:10\"}]}, \"A plain string bullet\"]}, {\"heading\": \"\"}], "
            @"\"decisions\": [{\"text\": \"Beta ships Friday\", \"at\": \"00:01:05\"}], "
            @"\"action_items\": [{\"text\": \"Write release notes\", \"owner\": \"Priya\", \"kind\": \"todo\", \"at\": \"00:01:09\"}, "
            @"{\"text\": \"Decide pricing\", \"kind\": \"Inferred\"}, {\"text\": \"\"}]}\n```\nHope that helps.";
        NSDictionary *sum = BoloParseSummaryJSON(reply);
        CheckTrue(@"JSON found inside fences and prose", sum != nil);
        CheckTrue(@"empty section dropped, string bullet kept", [sum[@"sections"] count] == 1 && [sum[@"sections"][0][@"bullets"] count] == 2);
        Check(@"timestamps normalised", sum[@"sections"][0][@"bullets"][0][@"at"], @"00:01:05");
        CheckTrue(@"nested bullet kept", [sum[@"sections"][0][@"bullets"][0][@"children"] count] == 1);
        CheckTrue(@"action items: empty dropped, kinds and owners tidied", [sum[@"action_items"] count] == 2 &&
                  [sum[@"action_items"][1][@"kind"] isEqualToString:@"inferred"] && [sum[@"action_items"][1][@"owner"] isEqualToString:@"Unassigned"]);
        NSString *smd = BoloSummaryMarkdown(sum);
        CheckTrue(@"markdown has headings, nested bullets and to-dos", [smd containsString:@"## Launch timing"] &&
                  [smd containsString:@"  - Pricing still open (00:02:10)"] && [smd containsString:@"- [ ] Write release notes (Priya) (00:01:09)"]);
        CheckTrue(@"garbage reply rejected", BoloParseSummaryJSON(@"I couldn't do that.") == nil);
        {   // Room mode: one mic, voiceprints decide which voice is you.
            NSMutableString *line = [NSMutableString stringWithString:@"v1"];
            for (int i = 0; i < 10; i++) [line appendFormat:@" %d.5", i];
            NSDictionary *vp = BoloParseVoiceprints([NSString stringWithFormat:@"loading model...\n%@\nv2 1 2 3\n", line]);
            CheckTrue(@"voiceprints parsed, log lines skipped", vp.count == 1 && [vp[@"v1"] count] == 10 && [vp[@"v1"][3] doubleValue] == 3.5);
            CheckTrue(@"cosine of a vector with itself is 1", fabs(BoloCosine(@[@1, @2, @3], @[@2, @4, @6]) - 1) < 1e-9 && BoloCosine(@[@1, @0], @[@0, @1]) == 0);
            NSArray *mine = @[@1, @0, @0];
            double score = 0;
            NSString *pick = BoloPickMyVoice(@{@"v0": @[@0.1, @1, @0], @"v1": @[@0.95, @0.2, @0.1], @"v2": @[@0.3, @0.2, @1]}, mine, &score);
            CheckTrue(@"the closest voice is you", [pick isEqualToString:@"v1"] && score > 0.9);
            CheckTrue(@"no voice close enough: nobody is you", BoloPickMyVoice(@{@"v0": @[@0.5, @1, @0], @"v1": @[@0.4, @0.2, @1]}, mine, NULL) == nil);
            CheckTrue(@"two voices equally close: not sure, nobody is you", BoloPickMyVoice(@{@"v0": @[@1, @0.1, @0], @"v1": @[@1, @0, @0.1]}, mine, NULL) == nil);
            NSArray *turns = @[@{@"start": @0, @"end": @5000, @"voice": @3}, @{@"start": @5000, @"end": @9000, @"voice": @1},
                               @{@"start": @9000, @"end": @20000, @"voice": @3}, @{@"start": @20000, @"end": @25000, @"voice": @2}];
            NSDictionary *groups = BoloVoiceGroups(turns, 8000);
            CheckTrue(@"each voice's longest turns, up to the cap", [groups[@"v3"] count] == 1 && [groups[@"v3"][0][0] integerValue] == 9000 && [groups[@"v1"] count] == 1);
            NSArray *segs = @[@{@"start": @500, @"end": @4000, @"text": @"Hi, it's me."}, @{@"start": @6000, @"end": @8000, @"text": @"Hello from the phone."},
                              @{@"start": @10000, @"end": @15000, @"text": @"Great."}, @{@"start": @21000, @"end": @24000, @"text": @"Second caller here."}];
            NSArray *room = BoloRoomSegments(segs, turns, @3);
            CheckTrue(@"room: your voice is Me, two callers are Others 1 and 2", [room[0][@"speaker"] isEqualToString:@"Me"] && [room[2][@"speaker"] isEqualToString:@"Me"] &&
                      [room[1][@"voice"] integerValue] == 1 && [room[3][@"voice"] integerValue] == 2 && [room[3][@"speaker"] isEqualToString:@"Others"]);
            NSArray *oneCaller = BoloRoomSegments([segs subarrayWithRange:NSMakeRange(0, 3)], turns, @3);
            CheckTrue(@"room: a single caller is just Others", [oneCaller[1][@"voice"] integerValue] == 0 && [oneCaller[1][@"speaker"] isEqualToString:@"Others"]);
            NSArray *unknown = BoloRoomSegments(segs, turns, nil);
            CheckTrue(@"room: when you can't be recognised, every voice is numbered", [unknown[0][@"speaker"] isEqualToString:@"Others"] && [unknown[0][@"voice"] integerValue] == 1 &&
                      [unknown[3][@"voice"] integerValue] == 3);
            NSString *md = BoloTranscriptMarkdown(@"T", [NSDate date], [NSDate date], room);
            CheckTrue(@"room transcript reads Me and Others N", [md containsString:@"Me:** Hi, it's me."] && [md containsString:@"Others 2:** Second caller here."]);
        }
        {   // Others 1, Others 2: the splitter's turns become numbered voices on the transcript.
            NSArray *turns = BoloParseVoiceTurns(@"Started\n0.031 -- 6.545 speaker_01\n6.815 -- 13.160 speaker_00\n13.312 -- 19.994 speaker_01\nDuration : 20 s\n");
            CheckTrue(@"voice turns parsed", turns.count == 3 && [turns[1][@"start"] integerValue] == 6815 && [turns[2][@"voice"] integerValue] == 1);
            NSArray *segs = @[@{@"start": @200, @"end": @6000, @"text": @"Hello all."}, @{@"start": @7000, @"end": @12500, @"text": @"Hi there."},
                              @{@"start": @14000, @"end": @19000, @"text": @"Back to me."}, @{@"start": @20500, @"end": @21000, @"text": @"Okay."}];
            NSArray *v = BoloAssignVoices(segs, turns);
            CheckTrue(@"voices numbered by first speaking, near-miss line kept", [v[0][@"voice"] integerValue] == 1 && [v[1][@"voice"] integerValue] == 2 &&
                      [v[2][@"voice"] integerValue] == 1 && [v[3][@"voice"] integerValue] == 1);
            CheckTrue(@"one voice only: left as Others", BoloAssignVoices(segs, @[@{@"start": @0, @"end": @30000, @"voice": @0}]) == segs);
            NSString *md = BoloTranscriptMarkdown(@"T", [NSDate date], [NSDate date], BoloMergeSegments(@[], v, 0));
            CheckTrue(@"transcript says Others 1 and Others 2", [md containsString:@"Others 1:** Hello all."] && [md containsString:@"Others 2:** Hi there."]);
            NSString *named = BoloReadableTranscript(md, BoloSpeakerNames(@{@"voiceNames": @{@"Others 2": @"Rahul"}}));
            CheckTrue(@"a named voice replaces its number only", [named containsString:@"] Rahul: Hi there."] && [named containsString:@"] Others 1: Hello all."]);
        }
        {   // Action items grouped by person, when and topic.
            NSArray *acts = @[@{@"text": @"Send deck", @"owner": @"Others 2", @"kind": @"todo", @"due_date": @"2026-12-11", @"topic": @"Launch"},
                              @{@"text": @"Book room", @"owner": @"Me", @"kind": @"todo", @"due_date": @"2026-12-09", @"topic": @"Logistics"},
                              @{@"text": @"Decide price", @"owner": @"Unassigned", @"kind": @"inferred", @"due_date": @"", @"topic": @"Pricing?"},
                              @{@"text": @"Write notes", @"owner": @"Others 12", @"kind": @"todo", @"due_date": @"2027-01-30", @"topic": @"Launch"}];
            NSDateComponents *dc = [NSDateComponents new]; dc.year = 2026; dc.month = 12; dc.day = 10; dc.hour = 15;
            NSDate *today = [NSCalendar.currentCalendar dateFromComponents:dc];
            NSDictionary *names = @{@"Others 2": @"Priya"};
            NSArray *byPerson = BoloActionGroups(acts, @"person", today, nil, names, NO);
            CheckTrue(@"by person: Mine first, named people, Nobody yet last",
                      [[byPerson valueForKey:@"title"] isEqualToArray:@[@"Mine", @"Priya", @"Others 12", @"Nobody yet"]]);
            NSArray *byWhen = BoloActionGroups(acts, @"when", today, nil, names, NO);
            CheckTrue(@"by when: overdue, next 7 days, later, no date", [[byWhen valueForKey:@"title"] isEqualToArray:@[@"Overdue", @"Next 7 days", @"Later", @"No date said"]]);
            NSArray *byTopic = BoloActionGroups(acts, @"topic", today, @[@"Launch", @"Logistics"], names, NO);
            CheckTrue(@"by topic: section order, unknown topics under Other", [[byTopic valueForKey:@"title"] isEqualToArray:@[@"Launch", @"Logistics", @"Other"]] &&
                      [byTopic[0][@"items"] count] == 2);
            CheckTrue(@"just mine", [BoloActionGroups(acts, @"person", today, nil, names, YES) count] == 1);
            Check(@"names swap in, Others 1 never catches Others 12",
                  BoloApplySpeakerNames(@"Others 1 asks Others 12 and Others 1.", @{@"Others 1": @"Priya"}), @"Priya asks Others 12 and Priya.");
            {
                NSString *tr = @"**[00:00:01] Me:** hi\n**[00:00:02] Others 1:** hello\n**[00:00:05] Others 3:** yes\n";
                CheckTrue(@"notes in step with the transcript", !BoloNotesOutOfStep(@"Others 1 and Others 3 agreed. Me too.", tr));
                CheckTrue(@"notes naming a voice the transcript lost are out of step", BoloNotesOutOfStep(@"Others 13 will send it", tr));
                CheckTrue(@"notes with no voices are fine", !BoloNotesOutOfStep(@"Gourav will send it", tr));
                CheckTrue(@"plain transcript lines count too", !BoloNotesOutOfStep(@"Others 2", @"[00:00:02] Others 2: hello"));
            }
            {
                // Guided setup: what shows up, in what order, for a bare Mac and for one that has things.
                NSArray *(^ids)(NSArray *) = ^NSArray *(NSArray *items) { return [items valueForKey:@"id"]; };
                NSDictionary *bare = @{@"clt": @NO, @"brew": @"", @"whisper": @"", @"model": @NO, @"modelPath": @"/Users/x/models/whisper-ggml/m.bin",
                                       @"claude": @"", @"npm": @"", @"codex": @"", @"ollamaApp": @NO, @"ollama": @"", @"ollamaRunning": @NO,
                                       @"ollamaModels": @0, @"memoryGB": @8};
                NSArray *sp = BoloSetupSteps(@"speech", nil, bare);
                CheckTrue(@"bare Mac: tools, Homebrew, whisper, then the model", [ids(sp) isEqualToArray:@[@"clt", @"brew", @"whisper", @"model"]]);
                CheckTrue(@"whisper is installed with Homebrew's full path, so PATH doesn't matter",
                          [sp[2][@"command"] isEqualToString:@"/opt/homebrew/bin/brew install whisper-cpp"]);
                CheckTrue(@"the model can be downloaded by Bolo or by a pasted command",
                          [sp[3][@"button"] isEqualToString:@"download-model"] && [sp[3][@"command"] hasPrefix:@"mkdir -p "]);
                NSMutableDictionary *has = [bare mutableCopy];
                has[@"whisper"] = @"/Users/x/.local/bin/whisper-cli"; has[@"model"] = @YES;
                NSArray *sp2 = BoloSetupSteps(@"speech", nil, has);
                CheckTrue(@"whisper found anywhere means no Homebrew steps", [ids(sp2) isEqualToArray:@[@"whisper", @"model"]] &&
                          [[sp2 valueForKey:@"done"] isEqualToArray:@[@YES, @YES]]);
                NSArray *cx = BoloSetupSteps(@"notes", @"codex", bare);
                CheckTrue(@"codex on a bare Mac: Homebrew, Node, Codex, sign in", [ids(cx) isEqualToArray:@[@"clt", @"brew", @"node", @"codex", @"signin"]]);
                NSMutableDictionary *locked = [bare mutableCopy];
                locked[@"npm"] = @"/usr/local/bin/npm"; locked[@"npmWritable"] = @NO;
                NSArray *cx2 = BoloSetupSteps(@"notes", @"codex", locked);
                CheckTrue(@"npm that can't write globally gets a home-folder install", [ids(cx2) isEqualToArray:@[@"codex", @"signin"]] &&
                          [cx2[0][@"command"] containsString:@"config set prefix ~/.npm-global"]);
                NSArray *ol = BoloSetupSteps(@"notes", @"ollama", bare);
                CheckTrue(@"ollama on 8 GB suggests a small model", [ol[2][@"command"] hasSuffix:@"pull llama3.2:3b"]);
                NSMutableDictionary *big = [bare mutableCopy]; big[@"memoryGB"] = @32;
                CheckTrue(@"ollama on 32 GB suggests a bigger model", [BoloSetupSteps(@"notes", @"ollama", big)[2][@"command"] hasSuffix:@"pull qwen2.5:7b"]);
                CheckTrue(@"ollama context never below 8k", BoloOllamaContextSize(500) == 8192);
                CheckTrue(@"an hour-long transcript (60k chars) gets a window that holds it", BoloOllamaContextSize(60000) >= 60000 / 3 + 3000);
                CheckTrue(@"ollama context is capped", BoloOllamaContextSize(10000000) == 65536);
                NSArray *cl = BoloSetupSteps(@"notes", @"claude", bare);
                CheckTrue(@"claude: install, then sign in and test", [ids(cl) isEqualToArray:@[@"claude", @"signin"]] &&
                          [cl[1][@"button"] isEqualToString:@"test"]);
            }
            NSDictionary *ps = BoloParseSummaryJSON(@"{\"overview\": \"x\", \"action_items\": [{\"text\": \"Send it\", \"due\": \"by Thursday\", \"due_date\": \"Thursday\", \"topic\": \"Launch\"}]}");
            CheckTrue(@"due words kept, a due date that isn't a date dropped", [ps[@"action_items"][0][@"due"] isEqualToString:@"by Thursday"] &&
                      [ps[@"action_items"][0][@"due_date"] isEqualToString:@""]);
        }
        CheckTrue(@"no folder suggestion when Claude gives none", [sum[@"folder_suggestion"] isEqualToString:@""]);
        Check(@"folder suggestion tidied", BoloParseSummaryJSON(@"{\"overview\": \"x\", \"folder\": \" Acme/Pricing \"}")[@"folder_suggestion"], @"Acme Pricing");
        {   // Notes depth follows the meeting's length.
            Check(@"shape: 8 min call is a quick recap", BoloSummaryShape(@"**[00:00:01] Me:** hi\n\n**[00:08:10] Others:** bye")[@"tier"], @"short");
            Check(@"shape: 30 min call is medium", BoloSummaryShape(@"**[00:30:00] Me:** ok")[@"tier"], @"medium");
            NSDictionary *lg = BoloSummaryShape(@"**[01:30:00] Me:** ok");
            CheckTrue(@"shape: 90 min call is long with more room", [lg[@"tier"] isEqualToString:@"long"] && [lg[@"bulletsMax"] integerValue] == 8 &&
                      [lg[@"sectionsMax"] integerValue] >= 6);
            Check(@"shape: no timestamps falls back to text length", BoloSummaryShape([@"" stringByPaddingToLength:60000 withString:@"a" startingAtIndex:0])[@"tier"], @"long");
        }
        {   // Organise into folders: only real meetings, each once, with a folder name.
            NSArray *ms = @[@{@"dir": @"/a", @"title": @"Pricing review"}, @{@"dir": @"/b", @"title": @"Standup"}, @{@"dir": @"/c", @"title": @"1:1"}];
            NSArray *plan = BoloParseFolderPlan(@"Sure:\n{\"assignments\": [{\"meeting\": 1, \"folder\": \"Acme\"}, {\"meeting\": 1, \"folder\": \"Other\"}, "
                                                @"{\"meeting\": 7, \"folder\": \"Ghost\"}, {\"meeting\": 2, \"folder\": \"\"}, {\"meeting\": 3, \"folder\": \"Team\"}]}", ms);
            CheckTrue(@"folder plan: duplicates, unknown and empty dropped", plan.count == 2 && [plan[0][@"dir"] isEqualToString:@"/a"] &&
                      [plan[0][@"folder"] isEqualToString:@"Acme"] && [plan[1][@"dir"] isEqualToString:@"/c"]);
            CheckTrue(@"folder plan: garbage rejected", BoloParseFolderPlan(@"no idea", ms) == nil);
        }

        printf("-- Ask across meetings\n");
        NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:@"bolo-ask-test"];
        [[NSFileManager defaultManager] removeItemAtPath:root error:nil];
        NSMutableArray *meets = [NSMutableArray array];
        NSArray *fake = @[@[@"Zoom call", @"**[00:00:10] Others:** The pricing for enterprise will be 40 dollars a seat.\n\n**[00:01:00] Me:** Okay.", @-3],
                          @[@"Teams call", @"**[00:00:05] Me:** Let's talk hiring for the design role.", @-1],
                          @[@"Meet call", @"**[00:00:03] Others:** Weekend plans only.", @-2]];
        for (NSArray *fm in fake) {
            NSString *dir = [root stringByAppendingPathComponent:fm[0]];
            [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
            [fm[1] writeToFile:[dir stringByAppendingPathComponent:@"transcript.md"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
            [meets addObject:@{@"dir": dir, @"title": fm[0], @"date": [NSDate dateWithTimeIntervalSinceNow:[fm[2] doubleValue] * 86400]}];
        }
        NSArray *used = nil;
        NSString *ctx = BoloMeetingContext(meets, @"What did we decide about enterprise pricing?", &used);
        CheckTrue(@"only the meeting that mentions pricing is used", used.count == 1 && [used[0][@"title"] isEqualToString:@"Zoom call"]);
        CheckTrue(@"context carries the timestamped transcript", [ctx containsString:@"=== MEETING 1: Zoom call"] && [ctx containsString:@"[00:00:10]"]);
        BoloMeetingContext(meets, @"What happened this week?", &used);
        CheckTrue(@"no keyword hits: newest meetings first", used.count == 3 && [used[0][@"title"] isEqualToString:@"Teams call"]);

        printf("-- Speed: silence trimming and window size\n");
        {
            // 1.5 s quiet, 2 s tone, 1.5 s quiet
            NSUInteger n = 16000 * 5;
            float *clip = calloc(n, sizeof(float));
            for (NSUInteger i = 24000; i < 56000; i++) clip[i] = 0.2f * sinf(2 * M_PI * 220 * i / 16000.f);
            NSRange r = BoloSpeechRange(clip, n, 16000);
            CheckTrue([NSString stringWithFormat:@"speech found at %.2f-%.2f s (tone is 1.5-3.5 s)", r.location / 16000.0, NSMaxRange(r) / 16000.0],
                      r.location >= 21000 && r.location <= 24000 && NSMaxRange(r) >= 56000 && NSMaxRange(r) <= 61500);
            memset(clip, 0, n * sizeof(float));
            CheckTrue(@"silence-only clip is left whole", NSEqualRanges(BoloSpeechRange(clip, n, 16000), NSMakeRange(0, n)));
            free(clip);
        }
        CheckTrue(@"window floor for a 2 s clip is 768", BoloAudioWindow(2) == 768);
        CheckTrue(@"window for 20 s is 1088", BoloAudioWindow(20) == 1088);
        CheckTrue(@"window for 40 s is the full 1500", BoloAudioWindow(40) == 1500);
        CheckTrue(@"looping output is spotted", HasBackToBackRepeat(@"Can you check the slide? Can you check the slide? Can you check the slide?"));
        CheckTrue(@"normal output is not flagged", !HasBackToBackRepeat(@"Can you check the slide? And send it to Priya."));

        printf("-- Live: cutting at pauses\n");
        {
            // 5 s tone, 0.6 s quiet, 5 s tone, 0.6 s quiet, 1 s tone
            NSUInteger sr = 16000, n = (NSUInteger)(sr * 12.2);
            float *a = calloc(n, sizeof(float));
            for (NSUInteger i = 0; i < n; i++) {
                double t = (double)i / sr;
                BOOL on = t < 5 || (t >= 5.6 && t < 10.6) || t >= 11.2;
                if (on) a[i] = 0.2f * sinf(2 * M_PI * 220 * i / 16000.f);
            }
            BoloLiveChunker *c = [[BoloLiveChunker alloc] initWithSampleRate:16000 minSpeechSec:4.0];
            NSMutableArray *cuts = [NSMutableArray array];
            for (NSUInteger i = 0; i < n; i += 1600) { NSInteger cut = [c feed:a + i count:MIN(1600, n - i)]; if (cut >= 0) [cuts addObject:@(cut / 16000.0)]; }
            CheckTrue([NSString stringWithFormat:@"two cuts, inside each pause (%@)", [cuts componentsJoinedByString:@", "]],
                      cuts.count == 2 && [cuts[0] doubleValue] > 5.0 && [cuts[0] doubleValue] < 5.6 && [cuts[1] doubleValue] > 10.6 && [cuts[1] doubleValue] < 11.2);
            // a short phrase then a pause: not enough speech yet, so no cut
            BoloLiveChunker *c2 = [[BoloLiveChunker alloc] initWithSampleRate:16000 minSpeechSec:4.0];
            NSInteger early = -1; for (NSUInteger i = 0; i < sr * 3; i += 1600) { NSInteger cut = [c2 feed:a + i count:1600]; if (cut >= 0) early = cut; }
            CheckTrue(@"no cut before 4 s of speech", early < 0);
            free(a);
        }
        CheckTrue(@"silence has no speech", !BoloHasSpeech((float[3200]){0}, 3200, 16000));

        printf("-- WAV writer\n");
        float tone[16000];
        for (int i = 0; i < 16000; i++) tone[i] = 0.3f * sinf(2 * M_PI * 440 * i / 16000.f);
        NSString *wav = [NSTemporaryDirectory() stringByAppendingPathComponent:@"bolo-tone.wav"];
        CheckTrue(@"writes file", BoloWriteWav(wav, tone, 16000, 16000));
        NSData *d = [NSData dataWithContentsOfFile:wav];
        CheckTrue(@"size is header + 1 s of 16-bit audio", d.length == 44 + 32000);
        CheckTrue(@"RIFF header", d.length > 4 && memcmp(d.bytes, "RIFF", 4) == 0);
        CheckTrue(@"RMS of a 0.3 sine is about 0.21", fabsf(BoloRMS(tone, 16000) - 0.212f) < 0.01f);

        BoloConfig *cfg = [BoloConfig new];   // defaults, without touching the real settings file
        if ([args containsObject:@"--whisper"]) {
            printf("-- Whisper on this Mac (synthetic voices, so accuracy here is only a smoke test)\n");
            NSString *en = Say(@"Rishi", @"Hi, I am testing local dictation on my Mac. Please schedule the review for Friday.", @"bolo-en.wav");
            NSString *hi = Say(@"Lekha", @"नमस्ते, मैं कल ऑफिस जाऊँगा। मीटिंग के बाद हम बात करेंगे।", @"bolo-hi.wav");
            for (NSArray *c in @[@[en, @"en"], @[hi, @"hi"], @[hi, @"hinglish"], @[en, @"auto"]]) {
                NSDate *t0 = [NSDate date];
                NSString *err = nil;
                NSString *text = BoloTranscribeFile(cfg, c[0], c[1], &err);
                printf("%s  whisper %-8s %.1fs  \"%s\"%s\n", text.length ? "PASS" : "FAIL", [c[1] UTF8String],
                       -[t0 timeIntervalSinceNow], (text ?: @"").UTF8String, err ? [@" error: " stringByAppendingString:err].UTF8String : "");
                if (!text.length) failures++;
            }
            NSString *err = nil;
            NSArray *segs = BoloTranscribeSegments(cfg, en, @"en", &err);
            CheckTrue([NSString stringWithFormat:@"segments with timestamps (%lu)", (unsigned long)segs.count], segs.count > 0 && [segs[0][@"end"] doubleValue] > 0);
        }
        printf("-- Meeting coach (offline parts)\n");
        Check(@"WhatsApp is personal", BoloDefaultMeetingType(@"WhatsApp"), @"personal");
        Check(@"Zoom starts as contributing", BoloDefaultMeetingType(@"Zoom"), @"contributing");
        Check(@"manual notes start as contributing", BoloDefaultMeetingType(nil), @"contributing");
        NSString *ctTx = @"# Test\n\n**[00:00:01] Me:** I think we should maybe just ship it on Friday?\n\n"
                        @"**[00:00:09] Others:** Okay, engineering is ready and the bugs are fixed.\n\n"
                        @"**[00:00:20] Me:** Great, Priya owns release notes.\n";
        NSDictionary *cs = BoloTranscriptStats(ctTx);
        CheckTrue([NSString stringWithFormat:@"stats: my words %@, turns %@, hedges %@, questions %@", cs[@"myWords"], cs[@"myTurns"], cs[@"hedges"], cs[@"myQuestions"]],
                  [cs[@"myWords"] intValue] == 15 && [cs[@"myTurns"] intValue] == 2 && [cs[@"hedges"] intValue] == 3 && [cs[@"myQuestions"] intValue] == 1);
        NSDictionary *cr = BoloParseCoachJSON(@"```json\n{\"headline\": \"Clear but hedged.\", \"skills\": [{\"key\": \"structure\", \"score\": 6, \"note\": \"ok\"},"
                                              @"{\"key\": \"voice\", \"score\": 7}, {\"key\": \"assertive\", \"score\": 3}],"
                                              @"\"moments\": [{\"at\": \"0:00:01\", \"said\": \"I think we should maybe\", \"better\": \"Let's ship Friday.\", \"why\": \"No hedge.\", \"skill\": \"assertive\"}]}\n```",
                                              @"contributing", cs);
        CheckTrue(@"coach reply parsed, all 8 skills present", cr && [cr[@"skills"] count] == 8);
        CheckTrue(@"voice is never scored from text", cr && cr[@"skills"][0][@"score"] == [NSNull null]);
        Check(@"moment time tidied", cr[@"moments"][0][@"at"], @"00:00:01");
        NSDictionary *cr2 = BoloParseCoachJSON(@"{\"headline\": \"x\", \"skills\": [{\"key\": \"structure\", \"score\": 8}, {\"key\": \"assertive\", \"score\": 5}, {\"key\": \"rapport\", \"score\": 7}]}", @"leading", cs);
        {
            // The recap email: dashes and curly quotes are cleaned, fences and chatter around the JSON are ignored, empty or garbled replies are refused.
            NSDictionary *r = BoloParseRecap(@"Here you go:\n```json\n{\"subject\": \"Pricing next steps \u2014 Priya\", \"body\": \"Hi Priya,\\n\\nThanks for today \u2014 I\u2019ll send the quote by Friday.\\n\\nGourav\"}\n```");
            Check(@"recap subject has no dash", r[@"subject"], @"Pricing next steps, Priya");
            Check(@"recap body has no dash or curly quote", r[@"body"], @"Hi Priya,\n\nThanks for today, I'll send the quote by Friday.\n\nGourav");
            CheckTrue(@"recap with an empty body is refused", BoloParseRecap(@"{\"subject\": \"x\", \"body\": \"  \"}") == nil);
            CheckTrue(@"recap that is not JSON is refused", BoloParseRecap(@"Sorry, I can't do that.") == nil);
        }
        {
            // More rewrites for one skill: tagged with that skill, repeats skipped, and the skill remembered as searched.
            NSDictionary *base = @{@"moments": @[@{@"at": @"00:01:00", @"said": @"a", @"better": @"b", @"why": @"", @"skill": @"structure"}]};
            NSDictionary *more = BoloAddSkillMoments(base, @"story",
                @"{\"moments\": [{\"at\": \"00:05:00\", \"said\": \"we did a thing\", \"better\": \"Last March we lost a client, and here's what we changed.\", \"why\": \"x\", \"skill\": \"rapport\"},"
                @" {\"at\": \"00:05:00\", \"said\": \"again\", \"better\": \"dup\"}]}");
            CheckTrue(@"skill rewrites are added under the picked skill, once", [more[@"moments"] count] == 2
                      && [more[@"moments"][1][@"skill"] isEqualToString:@"story"] && [more[@"searchedSkills"] isEqualToArray:@[@"story"]]);
            NSDictionary *none = BoloAddSkillMoments(base, @"story", @"{\"moments\": []}");
            CheckTrue(@"no rewrite found still marks the skill searched", [none[@"moments"] count] == 1 && [none[@"searchedSkills"] containsObject:@"story"]);
            CheckTrue(@"a garbled reply adds nothing", BoloAddSkillMoments(base, @"story", @"sorry") == nil);
        }
        NSDictionary *web = BoloParseCoachJSON(@"{\"headline\": \"x\", \"skills\": [{\"key\": \"structure\", \"score\": 2}]}", @"webinar", cs);
        NSDictionary *prof = BoloCoachProfile(@[cr, cr2, web, @{@"type": @"personal", @"skills": @[@{@"key": @"story", @"score": @1}]}]);
        CheckTrue([NSString stringWithFormat:@"profile counts 2 meetings (got %@), webinar and personal skipped", prof[@"meetings"]], [prof[@"meetings"] intValue] == 2);
        Check(@"profile average", [prof[@"scores"][@"assertive"] stringValue], @"4");
        Check(@"weakest skill is the first focus", [prof[@"focus"] firstObject], @"assertive");
        CheckTrue(@"garbage coach reply rejected", BoloParseCoachJSON(@"Sorry, no.", @"leading", cs) == nil);
        Check(@"humanize em dash", BoloHumanizeText(@"You opened well — then drifted."), @"You opened well, then drifted.");
        Check(@"humanize unspaced em dash", BoloHumanizeText(@"Lead with the ask—always."), @"Lead with the ask, always.");
        Check(@"humanize en dash range", BoloHumanizeText(@"Aim for 130–170 wpm"), @"Aim for 130 to 170 wpm");
        Check(@"humanize curly quotes", BoloHumanizeText(@"“I think” isn’t needed"), @"\"I think\" isn't needed");
        Check(@"humanize dash before full stop", BoloHumanizeText(@"Say the number —."), @"Say the number.");
        NSDictionary *hz = BoloParseCoachJSON(@"{\"headline\": \"Clear — but hedged.\", \"skills\": [{\"key\": \"structure\", \"score\": 6, \"note\": \"ok\"}]}", @"leading", cs);
        Check(@"coach report humanized", hz[@"headline"], @"Clear, but hedged.");
        CheckTrue(@"style rules ban em dashes", [BoloHumanStyle() containsString:@"em dashes"]);
        {
            BoloConfig *pc = [BoloConfig new];
            CheckTrue(@"English is the default language", [pc.language isEqualToString:@"en"]);
            CheckTrue(@"no one's name is built in", ![pc.dictionary containsObject:@"Gourav"]);
            pc.userName = @"Asha"; pc.userRole = @"Freelancer"; pc.userGoals = @"pitching clients";
            NSString *pr = BoloPersonalize(pc, @"Coach for {NAME}.\n{ABOUT}{LANG}Speak{MIX}.");
            CheckTrue(@"prompt uses the person's name", [pr hasPrefix:@"Coach for Asha."]);
            CheckTrue(@"prompt carries role and goals", [pr containsString:@"Freelancer"] && [pr containsString:@"pitching clients"]);
            CheckTrue(@"English speakers get no Hinglish allowance", [pr containsString:@"mostly English"] && ![pr containsString:@"Hinglish word"]);
            CheckTrue(@"no placeholders left", ![pr containsString:@"{"]);
            pc.language = @"hinglish";
            CheckTrue(@"Hinglish speakers may keep Hinglish words", [BoloPersonalize(pc, @"x{MIX}") containsString:@"Hinglish word"]);
            pc.userName = @"";
            CheckTrue(@"no name falls back politely", [BoloPersonalize(pc, @"{NAME}") isEqualToString:@"the speaker"]);
            CheckTrue(@"learned note read from coach reply",
                      [BoloLearnedFromReply(@"{\"headline\": \"x\", \"learned\": \"You open well \u2014 then ramble.\"}") isEqualToString:@"You open well, then ramble."]);
            CheckTrue(@"missing learned note is nil", BoloLearnedFromReply(@"{\"headline\": \"x\"}") == nil);
            BoloConfig *ac = [BoloConfig new]; ac.analyticsId = @"abc";
            NSDictionary *ev = BoloAnalyticsPayload(ac, @"feature_used", @{@"feature": @"dictation"}, @"phc_test");
            CheckTrue(@"usage event carries id, event and feature", [ev[@"distinct_id"] isEqualToString:@"abc"] && [ev[@"event"] isEqualToString:@"feature_used"]
                      && [ev[@"properties"][@"feature"] isEqualToString:@"dictation"]);
            CheckTrue(@"usage event stays anonymous", [ev[@"properties"][@"$process_person_profile"] isEqual:@NO]);
            NSSet *allowed = [NSSet setWithArray:@[@"app_version", @"os_version", @"chip", @"ram_gb", @"$lib", @"$process_person_profile", @"feature"]];
            CheckTrue(@"usage event sends nothing beyond the listed fields", [[NSSet setWithArray:[ev[@"properties"] allKeys]] isSubsetOfSet:allowed]);
            CheckTrue(@"no key, no event", BoloAnalyticsPayload(ac, @"x", nil, @"") == nil);
            ac.analytics = NO;
            CheckTrue(@"switch off, no event", BoloAnalyticsPayload(ac, @"x", nil, @"phc_test") == nil);
        }
        Check(@"demo for sustain uses the belly clip", [BoloDemoForFigure(@"sustain")[@"file"] lastPathComponent], @"belly.mp4");
        Check(@"demo link starts at the moment", BoloDemoForFigure(@"box")[@"url"], @"https://www.youtube.com/watch?v=Edg54WnYqkE&t=103s");
        CheckTrue(@"no demo for unknown drawing", BoloDemoForFigure(@"nothing") == nil);
        printf("-- Live meter\n");
        {
            // Tone helper: amplitude a for secs seconds at 150 Hz, appended in 100 ms chunks like the mic delivers.
            void (^feed)(BoloLiveMeter *, double, double, double) = ^(BoloLiveMeter *m, double secs, double a0, double a1) {
                NSUInteger n = (NSUInteger)(secs * 16000);
                float *buf = malloc(n * sizeof(float));
                for (NSUInteger i = 0; i < n; i++) {
                    double a = a0 + (a1 - a0) * i / (double)n;
                    buf[i] = (float)(a * sin(2 * M_PI * 150 * i / 16000.0) + 0.0005 * (((double)arc4random() / UINT32_MAX) - 0.5));
                }
                for (NSUInteger o = 0; o < n; o += 1600) [m appendSamples:buf + o count:MIN(1600, n - o)];
                free(buf);
            };
            BoloLiveMeter *hold = [BoloLiveMeter new];
            feed(hold, 1, 0, 0); feed(hold, 10, 0.3, 0.3);
            NSDictionary *hs = [hold snapshot];
            CheckTrue([NSString stringWithFormat:@"live breath hold ~10 s (got %@)", hs[@"longestRunSec"]], fabs([hs[@"longestRunSec"] doubleValue] - 10) < 0.5);
            CheckTrue(@"live hold still going", [hs[@"currentRunSec"] doubleValue] > 9);
            CheckTrue([NSString stringWithFormat:@"live steady tone has a small swing (got %@ dB)", hs[@"loudnessRangeDb"]], [hs[@"loudnessRangeDb"] doubleValue] <= 3);
            NSArray *rows = BoloLiveTargets(@{@"held": @8, @"steady": @10}, hs);
            CheckTrue(@"live targets met for a good hold", [rows[0][@"state"] isEqualToString:@"ok"] && [rows[1][@"state"] isEqualToString:@"ok"]);

            BoloLiveMeter *fade = [BoloLiveMeter new];
            feed(fade, 1, 0, 0); feed(fade, 4, 0.3, 0.3); feed(fade, 1.2, 0.3, 0.02); feed(fade, 1, 0, 0);
            NSDictionary *fs = [fade snapshot];
            CheckTrue([NSString stringWithFormat:@"live catches a faded ending (%@ of %@)", fs[@"trailedEndings"], fs[@"checkedEndings"]],
                      [fs[@"checkedEndings"] intValue] == 1 && [fs[@"trailedEndings"] intValue] == 1);

            BoloLiveMeter *paused = [BoloLiveMeter new];
            feed(paused, 1, 0, 0);
            for (int i = 0; i < 4; i++) { feed(paused, 2, 0.3, 0.3); feed(paused, 1, 0, 0); }
            NSDictionary *ps = [paused snapshot];
            CheckTrue([NSString stringWithFormat:@"live counts pauses (got %@)", ps[@"pauses"]], [ps[@"pauses"] intValue] == 3);
            NSArray *pr = BoloLiveTargets(@{@"pauses": @2, @"wpm": @[@130, @170]}, ps);
            CheckTrue([NSString stringWithFormat:@"live pace waits for an estimate, then shows one with a band (got %@)", pr[1][@"value"]],
                      ps[@"wpmLive"] ? ([pr[1][@"value"] hasPrefix:@"about"] && pr[1][@"bandHi"]) : [pr[1][@"state"] isEqualToString:@"after"]);
            NSArray *pr0 = BoloLiveTargets(@{@"wpm": @[@130, @170]}, @{});
            CheckTrue(@"with no estimate yet, pace says it comes after a few seconds", [pr0[0][@"state"] isEqualToString:@"after"]);
        }
        printf("-- Screen context and the wrong-swap guard\n");
        CheckTrue(@"page is an English word", BoloIsEnglishWord(@"page"));
        CheckTrue(@"Paige is not", !BoloIsEnglishWord(@"Paige"));
        CheckTrue(@"Priya is not", !BoloIsEnglishWord(@"Priya"));
        NSString *screen = @"Re: Pricing review\nPriya wrote: Can Arjun send the deck to Paige by Friday? See core_tests.m and BoloCore.\nMeeting notes from the Page team.";
        NSArray *terms = BoloContextTerms(screen, 20);
        CheckTrue(@"picks names from the screen", [terms containsObject:@"Priya"] && [terms containsObject:@"Arjun"] && [terms containsObject:@"Paige"]);
        CheckTrue(@"picks file and code names", [terms containsObject:@"core_tests.m"] && [terms containsObject:@"BoloCore"]);
        CheckTrue(@"skips capitalised ordinary words", ![terms containsObject:@"Meeting"] && ![terms containsObject:@"Page"] && ![terms containsObject:@"Pricing"] && ![terms containsObject:@"Friday"]);
        NSArray *bias = BoloBiasList(@[@"Gourav", @"Wispr Flow", @"Claude"], @[@"Paige", @"Kavya"], screen, 500);
        CheckTrue(@"context-only name hinted when on screen", [bias containsObject:@"Paige"]);
        CheckTrue(@"context-only name left out when not on screen", ![bias containsObject:@"Kavya"]);
        CheckTrue(@"dictionary still hinted", [bias containsObject:@"Gourav"]);
        NSArray *noScreen = BoloBiasList(@[@"Gourav"], @[@"Paige"], nil, 500);
        Check(@"no screen: dictionary only", [noScreen componentsJoinedByString:@","], @"Gourav");
        NSMutableArray *many = [NSMutableArray array];
        for (int i = 0; i < 300; i++) [many addObject:[NSString stringWithFormat:@"Term%03d", i]];
        NSArray *capped = BoloBiasList(many, @[], nil, 500);
        CheckTrue(@"hint list stays short", capped.count <= 30 && [[capped componentsJoinedByString:@", "] length] <= 500);
        Check(@"newest dictionary words first", capped.firstObject, @"Term299");
        Check(@"guard: misheard name is learned", BoloCorrectionVerdict(@"baada", @"bata"), @"learn");
        Check(@"guard: page to Paige only hints", BoloCorrectionVerdict(@"page", @"Paige"), @"hint");
        Check(@"guard: these to this is skipped", BoloCorrectionVerdict(@"these", @"this"), @"skip");
        Check(@"guard: capitals only is skipped", BoloCorrectionVerdict(@"how", @"How"), @"skip");
        Check(@"guard: real word to misspelling only hints", BoloCorrectionVerdict(@"transcription", @"transcribtion"), @"hint");
        Check(@"guard: whisper flow to Wispr Flow only hints", BoloCorrectionVerdict(@"whisper flow", @"Wispr Flow"), @"hint");
        CheckTrue(@"report copies as text", [BoloCoachMarkdown(cr) containsString:@"Stronger: \"Let's ship Friday.\""]);
        printf("-- Coaching path\n");
        {
            NSDictionary *(^rep)(NSDictionary *, NSString *) = ^NSDictionary *(NSDictionary *scores, NSString *tip) {
                NSMutableArray *sk = [NSMutableArray array];
                for (NSArray *k in BoloCoachSkills()) [sk addObject:@{@"key": k[0], @"score": scores[k[0]] ?: [NSNull null]}];
                return @{@"skills": sk, @"next_time": tip ?: @""};
            };
            NSDate *d0 = [NSDate dateWithTimeIntervalSince1970:1790000000];
            NSDate *(^day)(int) = ^NSDate *(int n) { return [d0 dateByAddingTimeInterval:n * 86400]; };
            NSArray *hist = @[
                @{@"date": day(0), @"type": @"contributing", @"report": rep(@{@"structure": @3, @"assertive": @2, @"warmth": @5, @"rapport": @4}, nil)},
                @{@"date": day(1), @"type": @"webinar", @"report": rep(@{@"structure": @1}, nil)},
                @{@"date": day(2), @"type": @"leading", @"report": rep(@{@"structure": @4, @"assertive": @3, @"warmth": @5, @"rapport": @4}, @"Open with the outcome.")}];
            NSDictionary *p1 = BoloAdvanceCoachPath(hist, day(3));
            CheckTrue([NSString stringWithFormat:@"baseline after 2 coached meetings (stage %@, %@ of 3)", p1[@"stage"], p1[@"coached"]],
                      [p1[@"stage"] isEqualToString:@"baseline"] && [p1[@"coached"] intValue] == 2 && [p1[@"focus"] count] == 0);
            hist = [hist arrayByAddingObjectsFromArray:@[
                @{@"date": day(4), @"type": @"contributing", @"report": rep(@{@"structure": @3, @"assertive": @2, @"warmth": @6, @"rapport": @5}, nil)},
                @{@"date": day(5), @"type": @"personal", @"report": rep(@{@"structure": @1}, nil)}]];
            NSDictionary *p2 = BoloAdvanceCoachPath(hist, day(6));
            NSArray *f2 = [p2[@"focus"] valueForKey:@"skill"];
            CheckTrue([NSString stringWithFormat:@"after the baseline, focus is the two weakest: %@", [f2 componentsJoinedByString:@", "]],
                      [f2 isEqualToArray:@[@"assertive", @"structure"]]);
            hist = [hist arrayByAddingObjectsFromArray:@[
                @{@"date": day(8), @"type": @"contributing", @"report": rep(@{@"structure": @7, @"assertive": @5}, nil)},
                @{@"date": day(10), @"type": @"leading", @"report": rep(@{@"structure": @7, @"assertive": @6}, @"Name owners and dates.")},
                @{@"date": day(12), @"type": @"contributing", @"report": rep(@{@"structure": @8, @"assertive": @7}, nil)}]];
            NSDictionary *p3 = BoloAdvanceCoachPath(hist, day(13));
            NSArray *f3 = [p3[@"focus"] valueForKey:@"skill"];
            CheckTrue([NSString stringWithFormat:@"structure graduated after 7, 7, 8 (graduated: %@)", [[p3[@"graduated"] valueForKey:@"skill"] componentsJoinedByString:@", "]],
                      [p3[@"graduated"] count] == 1 && [p3[@"graduated"][0][@"skill"] isEqualToString:@"structure"]);
            CheckTrue([NSString stringWithFormat:@"assertive stays, rapport is next: %@", [f3 componentsJoinedByString:@", "]],
                      [f3 isEqualToArray:@[@"assertive", @"rapport"]]);
            CheckTrue([NSString stringWithFormat:@"assertive has a streak of %@ toward graduating", p3[@"focus"][0][@"streak"]], [p3[@"focus"][0][@"streak"] intValue] == 1);
            NSDictionary *wk = p3[@"week"];
            NSDictionary *wa = wk[@"skills"][0];
            CheckTrue([NSString stringWithFormat:@"weekly check: %@ meetings, assertive %@ this week vs %@ before", wk[@"meetings"], wa[@"thisWeek"], wa[@"before"]],
                      [wk[@"meetings"] intValue] == 3 && [wa[@"thisWeek"] doubleValue] == 6 && [wa[@"before"] doubleValue] == 2.3);
            NSDictionary *cue = BoloCueCard(@"leading", p3, hist);
            CheckTrue([NSString stringWithFormat:@"cue card: %@ / %@ / last tip: %@", cue[@"title"], [cue[@"lines"] componentsJoinedByString:@" | "], cue[@"lastTip"]],
                      [cue[@"lines"] count] == 3 && [cue[@"lastTip"] isEqualToString:@"Name owners and dates."]);
            CheckTrue(@"no cue card for personal calls", BoloCueCard(@"personal", p3, hist) == nil);
        }
        printf("-- Voice gym\n");
        {
            double total = 0;
            for (NSDictionary *st in BoloGymWarmup()) total += [st[@"seconds"] doubleValue];
            CheckTrue([NSString stringWithFormat:@"warm-up is %lu steps, %.1f minutes", (unsigned long)BoloGymWarmup().count, total / 60], total >= 240 && total <= 420);
            // Daily variety: 30 Nov 2026 is a Monday, 4 Dec the Friday of the same week.
            NSDateComponents *dc = [NSDateComponents new]; dc.year = 2026; dc.month = 11; dc.day = 30; dc.hour = 9;
            NSDate *mon = [[NSCalendar currentCalendar] dateFromComponents:dc];
            NSDate *monLate = [mon dateByAddingTimeInterval:10 * 3600], *tue = [mon dateByAddingTimeInterval:86400], *fri = [mon dateByAddingTimeInterval:4 * 86400];
            NSArray *wm = BoloGymWarmupForDate(mon), *wt = BoloGymWarmupForDate(tue), *wf = BoloGymWarmupForDate(fri);
            BOOL sameCore = wm.count == 7 && wf.count == 7;
            for (NSUInteger i = 0; i < 7 && sameCore; i++) sameCore = [wm[i][@"name"] isEqualToString:wf[i][@"name"]] && [wm[i][@"figure"] isEqualToString:wf[i][@"figure"]];
            CheckTrue(@"the seven core exercises stay the same every day", sameCore);
            CheckTrue(@"the same day gives the same warm-up; the next day changes the line and versions",
                      [BoloGymWarmupForDate(monLate) isEqualToArray:wm] && ![wt[6][@"how"] isEqualToString:wm[6][@"how"]] && ![wt[0][@"how"] isEqualToString:wm[0][@"how"]]);
            CheckTrue([NSString stringWithFormat:@"box breathing builds through the week (%@ s Monday, %@ s Friday)", wm[2][@"seconds"], wf[2][@"seconds"]],
                      [wm[2][@"seconds"] intValue] == 48 && [wf[2][@"seconds"] intValue] == 72 && [wf[2][@"how"] containsString:@"6"]);
            Check(@"Monday's theme", BoloWarmupTheme(mon)[@"name"], @"Boardroom Monday");
            CheckTrue(@"a streak of 7 turns over a rare card", [BoloWarmupCard(mon, 7)[@"title"] hasPrefix:@"Rare"] && ![BoloWarmupCard(mon, 3)[@"title"] hasPrefix:@"Rare"]);
            NSDictionary *col = BoloWarmupCollection(@[@{@"date": mon, @"kind": @"warmup"}, @{@"date": monLate, @"kind": @"warmup"}, @{@"date": tue, @"kind": @"warmup"}]);
            CheckTrue([NSString stringWithFormat:@"two warm-up days collect two cards (%@ of %@)", col[@"collected"], col[@"total"]], [col[@"collected"] intValue] == 2);
            Check(@"bonus round earns 5 XP", [@(BoloGymEntryXP(@{@"kind": @"bonus"})) stringValue], @"5");
            NSString *nf = [NSTemporaryDirectory() stringByAppendingPathComponent:@"bolo-gym-notes"];
            NSString *md = [nf stringByAppendingPathComponent:@"2026-11-20 1000 Zoom"];
            [[NSFileManager defaultManager] createDirectoryAtPath:md withIntermediateDirectories:YES attributes:nil error:nil];
            [@"# T\n\n**[00:00:05] Others:** Thanks. So what's the plan if the vendor slips again? Also budget.\n\n**[00:00:20] Me:** I think maybe we wait.\n"
             writeToFile:[md stringByAppendingPathComponent:@"transcript.md"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
            [@"{\"type\": \"contributing\", \"skills\": [], \"moments\": [{\"skill\": \"assertive\", \"said\": \"I think maybe we wait.\", \"better\": \"Let's wait.\"}]}"
             writeToFile:[md stringByAppendingPathComponent:@"coach.json"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
            NSArray *gh = BoloLoadCoachHistory(nf);
            Check(@"structure rep uses a question from your meetings", BoloGymRep(@"structure", gh, 0)[@"prompt"], @"So what's the plan if the vendor slips again?");
            Check(@"assertive rep uses your own hedged line", BoloGymRep(@"assertive", gh, 0)[@"prompt"], @"I think maybe we wait.");
            CheckTrue(@"falls back to Bolo's questions with no meetings", [BoloGymRep(@"structure", @[], 1)[@"source"] isEqualToString:@"Bolo question"]);
            CheckTrue(@"pace rep is measured locally, no Claude", ![BoloGymRep(@"pace", gh, 0)[@"needsClaude"] boolValue]);
            [[NSFileManager defaultManager] removeItemAtPath:nf error:nil];
            NSArray *tg = BoloGymTargets(@"pace", @{@"me": @{@"wpm": @150, @"pausesPerMin": @1.0}}, @"I just think we ship", 40, 60);
            NSMutableArray *ts = [NSMutableArray array];
            for (NSDictionary *t in tg) [ts addObject:[NSString stringWithFormat:@"%@ %@ %@", t[@"label"], t[@"value"], [t[@"met"] boolValue] ? @"met" : @"not"]];
            Check(@"pace targets", [ts componentsJoinedByString:@", "], @"Pace 150 wpm met, Pauses 1.0 / min not, Hedges 1 not, Time 40 s met");
            NSString *lp = [NSTemporaryDirectory() stringByAppendingPathComponent:@"bolo-gym-test.jsonl"];
            [[NSFileManager defaultManager] removeItemAtPath:lp error:nil];
            NSDate *now = [NSDate date];
            for (NSNumber *daysAgo in @[@0, @1, @2, @4])
                BoloAppendGymLog(@{@"date": [now dateByAddingTimeInterval:-daysAgo.intValue * 86400], @"kind": @"warmup"}, lp);
            BoloAppendGymLog(@{@"date": now, @"kind": @"rep", @"skill": @"pace", @"wpm": @160}, lp);
            NSDictionary *gp = BoloGymProgress(BoloLoadGymLog(lp), now);
            CheckTrue([NSString stringWithFormat:@"streak of %@ days (gap 3 days ago), %@ rep this week", gp[@"streak"], gp[@"repsThisWeek"]],
                      [gp[@"streak"] intValue] == 3 && [gp[@"repsThisWeek"] intValue] == 1 && [gp[@"warmupWeek"] count] == 7);
            [[NSFileManager defaultManager] removeItemAtPath:lp error:nil];
        }
        printf("-- Gym paths and game\n");
        {
            NSMutableSet *ids = [NSMutableSet set];
            NSUInteger counts[8] = {0}, pi = 0, total = 0;
            for (NSDictionary *p in BoloGymPaths()) { for (NSDictionary *u in p[@"units"]) for (NSDictionary *l in u[@"lessons"]) { [ids addObject:l[@"id"]]; counts[pi]++; total++; } pi++; }
            CheckTrue([NSString stringWithFormat:@"voice path %lu lessons, career path %lu, all ids unique", (unsigned long)counts[0], (unsigned long)counts[1]],
                      counts[0] == 25 && counts[1] == 30 && ids.count == total);
            BOOL newOK = pi == 8;
            // order: voice, career, presenting, composure, clarity, sales, leading, camera; sales and camera carry two psychology units
            for (NSUInteger i = 2; i < 8; i++) newOK = newOK && counts[i] == ((i == 5 || i == 7) ? 35 : i == 2 ? 30 : i == 6 ? 26 : 25);
            CheckTrue([NSString stringWithFormat:@"%lu paths; sales and on camera 35 lessons, presenting 30, leading 26, the rest 25", (unsigned long)pi], newOK);
            BOOL skillsOK = YES;
            NSMutableSet *known = [NSMutableSet set];
            for (NSArray *k in BoloCoachSkills()) [known addObject:k[0]];
            for (NSDictionary *p in BoloGymPaths()) for (NSDictionary *u in p[@"units"]) for (NSDictionary *l in u[@"lessons"])
                if (![known containsObject:l[@"skill"]] && ![l[@"skill"] isEqualToString:@"voice"]) skillsOK = NO;
            CheckTrue(@"every lesson uses a known skill", skillsOK);
            NSDate *noon = [[NSCalendar currentCalendar] dateBySettingHour:12 minute:0 second:0 ofDate:[NSDate date] options:0];
            NSDate *(^ago)(int) = ^NSDate *(int d) { return [noon dateByAddingTimeInterval:-d * 86400.0]; };
            // Path unlocks
            NSDictionary *(^mt)(int, NSString *, NSDictionary *) = ^NSDictionary *(int d, NSString *type, NSDictionary *scores) {
                NSMutableArray *sk = [NSMutableArray array];
                for (NSString *k in scores) [sk addObject:@{@"key": k, @"score": scores[k]}];
                return @{@"date": ago(d), @"type": type, @"report": @{@"skills": sk}};
            };
            NSArray *two = @[mt(20, @"contributing", @{@"composure": @4}), mt(19, @"webinar", @{@"composure": @2}), mt(18, @"personal", @{}),
                             mt(17, @"leading", @{@"composure": @5, @"structure": @7})];
            CheckTrue(@"no path recommended before 3 counted meetings (attended webinar and personal skipped)", BoloRecommendPath(two) == nil);
            CheckTrue(@"listening meetings don't count either", BoloRecommendPath([two arrayByAddingObject:mt(16, @"listening", @{@"pace": @2})]) == nil
                      && BoloMeetingCountsForUnlock(@"hosting") && !BoloMeetingCountsForUnlock(@"listening"));
            NSArray *three = [two arrayByAddingObject:mt(16, @"hosting", @{@"composure": @6, @"structure": @8})];
            NSDictionary *rc = BoloRecommendPath(three);
            CheckTrue([NSString stringWithFormat:@"hosted webinar counts; weakest is composure -> %@ (%@)", rc[@"path"], rc[@"score"]],
                      [rc[@"path"] isEqualToString:@"composure"] && [rc[@"score"] doubleValue] == 5);
            NSArray *lead = @[mt(9, @"leading", @{@"structure": @3, @"pace": @6}), mt(8, @"leading", @{@"structure": @4}), mt(7, @"contributing", @{@"warmth": @6})];
            Check(@"weak structure in mostly-led meetings unlocks Leading people", BoloRecommendPath(lead)[@"path"], @"leading");
            NSArray *tie = @[mt(9, @"contributing", @{@"pace": @4, @"assertive": @5}), mt(8, @"contributing", @{@"pace": @6, @"assertive": @5}), mt(7, @"contributing", @{})];
            Check(@"tie on average goes to the skill that was low in more meetings", BoloRecommendPath(tie)[@"path"], @"sales");
            NSDictionary *u0 = BoloPathUnlocks(three, @{});
            CheckTrue(@"voice and career open, composure recommended, presenting locked",
                      BoloPathIsOpen(u0, @"voice") && BoloPathIsOpen(u0, @"career") && BoloPathIsOpen(u0, @"composure") && !BoloPathIsOpen(u0, @"presenting"));
            NSMutableArray *more = [three mutableCopy];
            for (int d = 9; d >= 1; d--) [more addObject:mt(d, d % 3 ? @"contributing" : @"webinar", @{@"pace": @6})];
            NSDictionary *u1 = BoloPathUnlocks(more, @{@"recommended": @"composure", @"choice": @"camera", @"since": ago(10)});
            CheckTrue([NSString stringWithFormat:@"five counted meetings after the pick open it (%@ of 5); attended webinars skipped", u1[@"choiceCount"]],
                      [u1[@"choiceCount"] intValue] == 5 && [u1[@"choiceDone"] boolValue] && BoloPathIsOpen(u1, @"camera"));
            NSDictionary *u2 = BoloPathUnlocks(more, @{@"recommended": @"composure", @"choice": @"camera", @"since": ago(4)});
            CheckTrue([NSString stringWithFormat:@"only meetings after the pick count (%@)", u2[@"choiceCount"]],
                      [u2[@"choiceCount"] intValue] == 2 && !BoloPathIsOpen(u2, @"camera") && [u2[@"status"][@"camera"] isEqualToString:@"progress"]);
            NSDictionary *u3 = BoloPathUnlocks(@[], @{@"recommended": @"sales", @"unlocked": @[@"leading"]});
            CheckTrue(@"a saved recommendation and earlier unlocks stay open", BoloPathIsOpen(u3, @"sales") && BoloPathIsOpen(u3, @"leading"));
            NSString *hostMd = @"[00:00:01] Me: Welcome everyone, today we will cover three ways to run better planning meetings and why they matter\n[00:00:09] Others: Thanks\n";
            NSString *attMd = @"[00:00:01] Others: Welcome everyone, today we will cover three ways to run better planning meetings and why they matter\n[00:00:09] Me: Thanks\n";
            CheckTrue(@"a webinar where you did most of the talking becomes hosting",
                      [BoloResolveWebinarType(@"webinar", hostMd) isEqualToString:@"hosting"] && [BoloResolveWebinarType(@"webinar", attMd) isEqualToString:@"webinar"]
                      && [BoloResolveWebinarType(@"leading", attMd) isEqualToString:@"leading"]);

            // Home card weeks: back to the week you started, no further, and nothing ahead of this week
            {
                NSDate *thu = [NSDate dateWithTimeIntervalSince1970:1796299200];   // Thu 3 Dec 2026, 12:00 UTC
                NSArray *glog = @[@{@"date": [thu dateByAddingTimeInterval:-9 * 86400], @"kind": @"warmup"}];   // Tue 24 Nov
                NSArray *rows = @[@{@"time": [thu dateByAddingTimeInterval:-16 * 86400], @"words": @120, @"seconds": @60},   // Tue 17 Nov
                                  @{@"time": [thu dateByAddingTimeInterval:-9 * 86400], @"words": @50, @"seconds": @30}];
                NSDictionary *w0 = BoloWeekView(glog, rows, thu, 0), *w1 = BoloWeekView(glog, rows, thu, -1), *wfar = BoloWeekView(glog, rows, thu, -9);
                NSDictionary *wahead = BoloWeekView(glog, rows, thu, 3);
                CheckTrue([NSString stringWithFormat:@"week strip: %@ / %@ / %@ (earliest %@)", w0[@"label"], w1[@"label"], wfar[@"label"], w0[@"earliest"]],
                          [w0[@"label"] isEqualToString:@"This week"] && [w1[@"label"] isEqualToString:@"Last week"]
                          && [w1[@"days"][1] boolValue] && [w1[@"words"] intValue] == 50 && [w1[@"dictDays"] intValue] == 1
                          && [wfar[@"offset"] intValue] == -2 && [wfar[@"label"] isEqualToString:@"16 to 22 Nov"] && [wfar[@"words"] intValue] == 120
                          && [wahead[@"offset"] intValue] == 0);
                CheckTrue(@"week strip lights a day you only dictated", [wfar[@"days"][1] boolValue] && ![wfar[@"days"][2] boolValue]
                          && [wfar[@"dayKinds"][1] isEqualToString:@"Dictated"] && [w1[@"dayKinds"][1] isEqualToString:@"Dictated and practised"]);
            }
            // Pace counts your pauses as part of speaking, so pausing well doesn't make you look faster
            {
                int sr = 16000; NSUInteger len = sr * 26;
                float *x = calloc(len, sizeof(float));
                srand48(5);
                for (NSUInteger i = (NSUInteger)(sr * 0.1); i < len; i++) {
                    double t = (double)i / sr, c = fmod(t, 4.0);
                    BOOL talking = t < 24 && c < 3.0;
                    x[i] = (float)((drand48() - 0.5) * 0.0077) + (talking ? (float)(0.1 * sin(2 * M_PI * 180 * t)) : 0);
                }
                NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:@"bolo-pace"];
                [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
                BoloWriteWav([dir stringByAppendingPathComponent:@"me.wav"], x, len, sr); free(x);
                NSMutableArray *w60 = [NSMutableArray array]; for (int k = 0; k < 60; k++) [w60 addObject:@"word"];
                [[NSJSONSerialization dataWithJSONObject:@[@{@"start": @0, @"end": @23000, @"text": [w60 componentsJoinedByString:@" "], @"speaker": @"Me"}] options:0 error:nil]
                    writeToFile:[dir stringByAppendingPathComponent:@"segments.json"] atomically:YES];
                NSDictionary *me = BoloVoiceMetrics(dir)[@"me"];
                CheckTrue([NSString stringWithFormat:@"60 words in 23 s with five 1 s pauses is about 156 wpm, not 200 (%@ wpm, %@ pauses a minute)", me[@"wpm"], me[@"pausesPerMin"]],
                          fabs([me[@"wpm"] doubleValue] - 156) <= 6 && [me[@"pausesPerMin"] doubleValue] < 16);
            }
            // Words Whisper invents or repeats
            {
                Check(@"a phrase said twice back to back keeps one",
                      BoloCleanTranscript(@"Fable is missing as I have not given any credits. I have not given any credits.", @{}),
                      @"Fable is missing as I have not given any credits.");
                Check(@"a short real repeat stays", BoloCleanTranscript(@"Ensure that you have, you have the file.", @{}), @"Ensure that you have, you have the file.");
                Check(@"another script is dropped in Hinglish", BoloDropForeignScript(@"creator presentation, ki хотелось yoos", @"hinglish"), @"creator presentation, ki yoos");
                Check(@"Devanagari stays in Hindi", BoloDropForeignScript(@"हाँ ठीक है okay", @"hi"), @"हाँ ठीक है okay");
                Check(@"auto-detect keeps every script", BoloDropForeignScript(@"привет", @"auto"), @"привет");
                Check(@"a lone \"you\" after the last sentence goes", BoloTrimDictationTail(@"Build the Mac app. you"), @"Build the Mac app.");
                Check(@"a real \"Thanks.\" at the end stays", BoloTrimDictationTail(@"See you on Friday. Thanks."), @"See you on Friday. Thanks.");
            }
            // Meetings are cut like dictation, and silence is never sent to Whisper
            {
                int sr = 16000; NSUInteger len = sr * 32;
                float *x = calloc(len, sizeof(float));
                srand48(3);
                for (NSUInteger i = (NSUInteger)(sr * 0.1); i < len; i++) {
                    double t = (double)i / sr;
                    BOOL talking = (t >= 1.0 && t < 1.8) || (t >= 22.0 && t < 28.0);
                    x[i] = (float)((drand48() - 0.5) * 0.0077) + (talking ? (float)(0.1 * sin(2 * M_PI * 180 * t)) : 0);
                }
                NSArray *pieces = BoloMeetingPieces(x, len, sr);
                for (int k = 0; k < 4; k++) for (NSUInteger i = sr * (8 + k * 3); i < sr * (8 + k * 3) + 160; i++) x[i] += 0.05f;   // faint clicks
                NSArray *clicks = BoloMeetingPieces(x, len, sr);
                free(x);
                CheckTrue(@"a few clicks in the silence don't become a piece", clicks.count == 2);
                NSMutableArray *desc = [NSMutableArray array];
                for (NSArray *p in pieces) [desc addObject:[NSString stringWithFormat:@"%.1f-%.1f", [p[0] doubleValue] / sr, ([p[0] doubleValue] + [p[1] doubleValue]) / sr]];
                CheckTrue([NSString stringWithFormat:@"a short \"yes\" and a later answer are separate pieces, with no silent piece (%@)", [desc componentsJoinedByString:@", "]],
                          pieces.count == 2 && fabs([pieces[0][0] doubleValue] / sr - 0.85) < 0.1 && fabs([pieces[1][0] doubleValue] / sr - 21.85) < 0.1
                          && [pieces[0][1] doubleValue] / sr < 1.5);
            }
            // Talk with short pauses becomes one longer piece, so Whisper hears enough to know the language
            {
                int sr = 16000; NSUInteger len = sr * 60;
                float *x = calloc(len, sizeof(float));
                srand48(5);
                for (NSUInteger i = 0; i < len; i++) {
                    double t = (double)i / sr;
                    BOOL talking = (t >= 1 && t < 6) || (t >= 7.5 && t < 12) || (t >= 13.5 && t < 18) || (t >= 40 && t < 45);
                    x[i] = (float)((drand48() - 0.5) * 0.0077) + (talking ? (float)(0.1 * sin(2 * M_PI * 180 * t)) : 0);
                }
                NSArray *pieces = BoloMeetingPieces(x, len, sr);
                free(x);
                NSMutableArray *desc = [NSMutableArray array];
                for (NSArray *p in pieces) [desc addObject:[NSString stringWithFormat:@"%.1f-%.1f", [p[0] doubleValue] / sr, ([p[0] doubleValue] + [p[1] doubleValue]) / sr]];
                CheckTrue([NSString stringWithFormat:@"talk with short pauses is one piece, a reply after a long gap is another (%@)", [desc componentsJoinedByString:@", "]],
                          pieces.count == 2 && [pieces[0][1] doubleValue] / sr > 15 && [pieces[1][0] doubleValue] / sr > 35);
            }
            // A blank microphone sends exact zeros; a quiet room never does
            {
                float zeros[1600] = {0}, room[1600];
                srand48(9);
                for (int i = 0; i < 1600; i++) room[i] = (float)((drand48() - 0.5) * 0.0006);
                NSUInteger run = BoloSilentRun(zeros, 1600, 0);
                run = BoloSilentRun(zeros, 1600, run);
                CheckTrue(@"exact zeros add up across buffers", run == 3200);
                CheckTrue(@"a quiet room resets the silent run", BoloSilentRun(room, 1600, run) < 100);
            }
            // A meeting recording that was never closed gets its header back
            {
                float tone[8000]; for (int i = 0; i < 8000; i++) tone[i] = 0.1f * sinf(i * 0.07f);
                NSString *wav = [NSTemporaryDirectory() stringByAppendingPathComponent:@"bolo-unclosed.wav"];
                BoloWriteWav(wav, tone, 8000, 16000);
                NSFileHandle *fh = [NSFileHandle fileHandleForUpdatingAtPath:wav];
                uint8_t zero[44] = {0}; [fh writeData:[NSData dataWithBytes:zero length:44]]; [fh closeFile];
                BOOL fixed = BoloRepairWav(wav, 16000), again = BoloRepairWav(wav, 16000);
                NSData *d = [NSData dataWithContentsOfFile:wav];
                uint32_t dataBytes = 0; [d getBytes:&dataBytes range:NSMakeRange(40, 4)];
                CheckTrue(@"an unclosed recording is repaired once, with the right length",
                          fixed && !again && memcmp(d.bytes, "RIFF", 4) == 0 && dataBytes == 16000);
            }
            // A real pause still counts when the mic opens with dead air and the room hums at about -53 dB
            {
                int sr = 16000; NSUInteger len = sr * 4;
                float *x = calloc(len, sizeof(float));
                srand48(7);
                for (NSUInteger i = (NSUInteger)(sr * 0.15); i < len; i++) {
                    double t = (double)i / sr;
                    BOOL talking = (t >= 0.5 && t < 1.9) || (t >= 2.9 && t < 3.8);
                    x[i] = (float)((drand48() - 0.5) * 0.0077) + (talking ? (float)(0.1 * sin(2 * M_PI * 180 * t)) : 0);
                }
                NSString *wav = [NSTemporaryDirectory() stringByAppendingPathComponent:@"bolo-deadair.wav"];
                BoloWriteWav(wav, x, len, sr); free(x);
                NSDictionary *r = BoloBeatCheck(wav, @[@{@"text": @" grew", @"start": @500, @"end": @1900},
                                                       @{@"text": @" eighteen", @"start": @2900, @"end": @3800}], @"numbers");
                NSDictionary *it = [r[@"items"] firstObject];
                CheckTrue([NSString stringWithFormat:@"a 1 s pause in a humming room is a beat, despite dead air at the start (%@ s)", it[@"silence"]],
                          [it[@"hit"] boolValue] && [it[@"silence"] doubleValue] >= 0.9);
            }
            // Visual cues for instructions you can't see
            {
                CheckTrue(@"numbers are digits, number words and hyphenated tens",
                          BoloIsNumberWord(@"18%.") && BoloIsNumberWord(@"eighteen") && BoloIsNumberWord(@"forty-two,") && !BoloIsNumberWord(@"form"));
                NSString *(^marked)(NSArray *, NSString *) = ^NSString *(NSArray *toks, NSString *mark) {
                    NSMutableArray *out = [NSMutableArray array];
                    for (NSDictionary *t in toks) if ([t[@"mark"] isEqualToString:mark]) [out addObject:[t[@"t"] stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@" .,%"]]];
                    return [out componentsJoinedByString:@","];
                };
                NSString *script = @"Last quarter we grew by eighteen percent. Most of that came from one change: we cut the form from nine fields to three.";
                Check(@"a beat before every number, but not before \"one change\"", marked(BoloScriptCues(script, @"beatNumbers"), @"beat"), @"eighteen,nine,three");
                Check(@"a pause after each sentence but the last", marked(BoloScriptCues(script, @"pauseSentences"), @"pause"), @"percent");
                CheckTrue(@"stress cues mark one word per sentence", [[marked(BoloScriptCues(script, @"stressWords"), @"stress") componentsSeparatedByString:@","] count] == 2);
                CheckTrue(@"every cue has a legend line", [BoloCueLegend(@"beatNumbers") containsString:@"one-and"] && BoloCueLegend(@"stressNames").length > 0);
                NSDictionary *beat = nil;
                for (NSDictionary *r in BoloLiveTargets(@{@"beats": @"numbers"}, @{@"silentNowSec": @1.0, @"beatsSoFar": @2})) if ([r[@"key"] isEqualToString:@"beat"]) beat = r;
                CheckTrue(@"a one-second silence lands inside the live beat band",
                          beat && [beat[@"state"] isEqualToString:@"ok"] && [beat[@"frac"] doubleValue] >= [beat[@"bandLo"] doubleValue] && [beat[@"frac"] doubleValue] <= [beat[@"bandHi"] doubleValue]);
            }
            // Brief, brilliant, gone
            CheckTrue(@"a take that trails into \"so yeah\" has a messy exit; one that stops on the point doesn't",
                      [BoloMessyExit(@"Retention is up two points, so we should ship on Monday. So yeah.") isEqualToString:@"so yeah"]
                      && BoloMessyExit(@"Retention is up two points, so we should ship on Monday.") == nil
                      && [BoloMessyExit(@"We need one more engineer for three weeks, does that make sense?") isEqualToString:@"does that make sense"]);
            NSDictionary *c13 = BoloGymLesson(@"c1.3");
            NSDictionary *fb9 = @{@"score": @9};
            NSArray *slow = @[@{@"label": @"Time", @"met": @NO}], *fast = @[@{@"label": @"Time", @"met": @YES}];
            CheckTrue(@"a timed framework lesson fails on time even with a high score; untimed ones don't",
                      [c13[@"framework"] isEqualToString:@"bbg"] && !BoloLessonPassed(c13, slow, fb9) && BoloLessonPassed(c13, fast, fb9)
                      && BoloLessonPassed(BoloGymLesson(@"c1.1"), slow, fb9));
            NSDictionary *tr = nil;
            for (NSDictionary *t in BoloTargetsFromSpec(c13[@"targets"], nil, @"We should delay by a week to fix sign-up, anyway", 25, 30)) if ([t[@"label"] isEqualToString:@"Clean exit"]) tr = t;
            CheckTrue(@"the clean exit check shows up on timed framework lessons", tr && ![tr[@"met"] boolValue]);
            NSDictionary *bj = BoloParseCoachJSON(@"{\"headline\": \"x\", \"skills\": [{\"key\": \"structure\", \"score\": 6}], \"bbg\": [{\"at\": \"00:03:10\", \"kind\": \"Update\", "
                @"\"said\": \"So first we did the layout and then\", \"brief\": \"no\", \"brilliant\": \"maybe\", \"gone\": \"yes\", \"rewrite\": \"Revenue is up 10%.\"}]}", @"contributing", @{});
            NSDictionary *b0 = [bj[@"bbg"] firstObject];
            CheckTrue(@"framework moments are parsed, with unknown grades read as partly",
                      [b0[@"kind"] isEqualToString:@"update"] && [b0[@"brief"] isEqualToString:@"no"] && [b0[@"brilliant"] isEqualToString:@"partly"]
                      && [BoloCoachMarkdown(bj) containsString:@"Brief, brilliant, gone"]);
            NSDictionary *(^bbgCall)(int, NSString *) = ^NSDictionary *(int hoursAgo, NSString *gone) {
                return @{@"date": [noon dateByAddingTimeInterval:-hoursAgo * 3600.0], @"type": @"contributing", @"dir": @"/tmp/2026-11-26 1500 Zoom",
                         @"report": @{@"skills": @[@{@"key": @"pace", @"score": @4}], @"moments": @[],
                                      @"bbg": @[@{@"at": @"00:05:00", @"kind": @"answer", @"said": @"Well there are a lot of factors", @"brief": @"yes", @"brilliant": @"yes", @"gone": gone,
                                                  @"note": @"You kept adding detail.", @"rewrite": @"Retention is up."}]}};
            };
            NSDictionary *bs = BoloCallSuggestion(@[bbgCall(60, @"no"), bbgCall(30, @"yes"), bbgCall(10, @"no")], @"voice", @[@"voice", @"career"], @[], noon);
            NSDictionary *once = BoloCallSuggestion(@[bbgCall(60, @"yes"), bbgCall(30, @"yes"), bbgCall(10, @"no")], @"voice", @[@"voice", @"career"], @[], noon);
            CheckTrue([NSString stringWithFormat:@"\"Be gone\" slipping in two of three calls sends you to the answer lesson (%@); once doesn't (%@)", bs[@"lessonId"], once[@"lessonId"]],
                      [bs[@"lessonId"] isEqualToString:@"c1.1"] && [bs[@"bbgPart"] isEqualToString:@"Be gone"] && [bs[@"pathId"] isEqualToString:@"career"]
                      && ![once[@"bbgPart"] length]);

            // From your last call
            NSDictionary *(^call)(int, NSString *, NSDictionary *, NSArray *) = ^NSDictionary *(int hoursAgo, NSString *type, NSDictionary *scores, NSArray *moments) {
                NSMutableArray *sk = [NSMutableArray array];
                for (NSString *k in scores) [sk addObject:@{@"key": k, @"score": scores[k]}];
                return @{@"date": [noon dateByAddingTimeInterval:-hoursAgo * 3600.0], @"type": type, @"dir": @"/tmp/2026-11-26 1500 Zoom",
                         @"report": @{@"skills": sk, @"moments": moments}};
            };
            NSArray *mo = @[@{@"at": @"00:12:04", @"said": @"So yeah we basically need more time I think", @"better": @"We need two more weeks.", @"skill": @"pace"}];
            NSDictionary *cs = BoloCallSuggestion(@[call(20, @"leading", @{@"pace": @4, @"structure": @7}, mo)], @"voice", @[@"voice", @"career"], @[], noon);
            CheckTrue([NSString stringWithFormat:@"weak pace in yesterday's call suggests the next pace lesson on your path (%@, %@)", cs[@"lessonId"], cs[@"title"]],
                      [cs[@"skill"] isEqualToString:@"pace"] && [cs[@"lessonId"] isEqualToString:@"v2.1"] && [cs[@"onYourPath"] boolValue]
                      && [cs[@"at"] isEqualToString:@"00:12:04"] && [cs[@"title"] isEqualToString:@"Zoom call"]);
            NSDictionary *cs2 = BoloCallSuggestion(@[call(20, @"contributing", @{@"assertive": @3}, @[])], @"voice", @[@"voice", @"career"], @[], noon);
            CheckTrue([NSString stringWithFormat:@"a skill your path doesn't train comes from another open path (%@ on %@)", cs2[@"lessonId"], cs2[@"pathId"]],
                      [cs2[@"pathId"] isEqualToString:@"career"] && ![cs2[@"onYourPath"] boolValue] && [cs2[@"lessonId"] isEqualToString:@"c3.1"]);
            CheckTrue(@"no card for an attended webinar, a call over two days old, or a call where nothing scored low",
                      !BoloCallSuggestion(@[call(5, @"webinar", @{@"pace": @2}, @[])], @"voice", @[@"voice"], @[], noon)
                      && !BoloCallSuggestion(@[call(60, @"leading", @{@"pace": @2}, @[])], @"voice", @[@"voice"], @[], noon)
                      && !BoloCallSuggestion(@[call(5, @"leading", @{@"pace": @8}, @[])], @"voice", @[@"voice"], @[], noon));
            NSArray *doneLog = @[@{@"date": noon, @"kind": @"rep", @"skill": @"pace", @"fromCall": @"/tmp/2026-11-26 1500 Zoom", @"targetsMet": @1}];
            NSDictionary *cs3 = BoloCallSuggestion(@[call(20, @"leading", @{@"pace": @4}, mo)], @"voice", @[@"voice"], doneLog, noon);
            CheckTrue([NSString stringWithFormat:@"practising from the call marks the card done and earns 10 extra XP (%lu)", (unsigned long)BoloGymEntryXP(doneLog[0])],
                      [cs3[@"done"] boolValue] && BoloGymEntryXP(doneLog[0]) == 18);
            Check(@"new path starts at the first lesson", BoloGymPathState(@"voice", @[])[@"current"], @"v1.1");
            NSArray *lg = @[@{@"date": ago(1), @"kind": @"rep", @"lessonId": @"v1.1", @"passed": @YES},
                            @{@"date": ago(1), @"kind": @"rep", @"lessonId": @"v2.cp", @"passed": @YES},
                            @{@"date": ago(1), @"kind": @"rep", @"lessonId": @"v1.2", @"passed": @NO}];
            NSDictionary *ps = BoloGymPathState(@"voice", lg);
            CheckTrue([NSString stringWithFormat:@"next is v1.2 (got %@); passing the pace checkpoint finished unit 2 (%@ of %@ done)", ps[@"current"], ps[@"done"], ps[@"total"]],
                      [ps[@"current"] isEqualToString:@"v1.2"] && [ps[@"units"][1][@"done"] boolValue] && [ps[@"done"] intValue] == 6);
            NSDictionary *held = BoloGymLesson(@"v1.1");
            NSArray *t1 = BoloTargetsFromSpec(held[@"targets"], @{@"me": @{@"longestRunSec": @9.5, @"loudnessRangeDb": @7}}, @"", 12, 30);
            NSArray *t2 = BoloTargetsFromSpec(held[@"targets"], @{@"me": @{@"longestRunSec": @6.0, @"loudnessRangeDb": @7}}, @"", 12, 30);
            CheckTrue(@"breath lesson passes with both targets, fails with one", BoloLessonPassed(held, t1, nil) && !BoloLessonPassed(held, t2, nil));
            NSDictionary *cl = BoloGymLesson(@"c1.1");
            CheckTrue(@"career lesson passes on a score of 6, not 5", BoloLessonPassed(cl, @[], @{@"score": @6}) && !BoloLessonPassed(cl, @[], @{@"score": @5}));
            Check(@"rep XP: 2 targets and a pass", [@(BoloGymEntryXP(@{@"kind": @"rep", @"targetsMet": @2, @"passed": @YES})) stringValue], @"21");

            // Streak: 7 days in a row (earns a freeze), one missed day (freeze spent), 3 more days up to yesterday; today not yet.
            NSMutableArray *slog = [NSMutableArray array];
            for (int d = 11; d >= 5; d--) [slog addObject:@{@"date": ago(d), @"kind": @"warmup"}];
            for (int d = 3; d >= 1; d--) [slog addObject:@{@"date": ago(d), @"kind": @"warmup"}];
            NSDictionary *g1 = BoloGymGame(slog, @[], @"voice", @[], 40, noon);
            CheckTrue([NSString stringWithFormat:@"freeze covered the missed day: streak %@, freezes left %@, frozen days %lu", g1[@"streak"], g1[@"freezes"], (unsigned long)[g1[@"frozenDays"] count]],
                      [g1[@"streak"] intValue] == 10 && [g1[@"freezes"] intValue] == 0 && [g1[@"frozenDays"] count] == 1);
            [slog removeLastObject]; [slog removeLastObject];   // now yesterday and the day before are missed too, with no freeze left
            NSDictionary *g2 = BoloGymGame(slog, @[], @"voice", @[], 40, noon);
            CheckTrue([NSString stringWithFormat:@"two misses with one freeze breaks it: streak %@", g2[@"streak"]], [g2[@"streak"] intValue] == 0);
            NSMutableArray *seven = [NSMutableArray array];
            for (int d = 6; d >= 0; d--) [seven addObject:@{@"date": ago(d), @"kind": @"warmup"}];
            NSDictionary *g3 = BoloGymGame(seven, @[], @"voice", @[], 40, noon);
            CheckTrue([NSString stringWithFormat:@"7-day milestone today (streak %@, milestone %@)", g3[@"streak"], g3[@"milestone"]], [g3[@"milestone"] intValue] == 7);

            // Today: warm-up, two reps (one passed, no hedges), and a coached meeting.
            NSArray *tlog = @[@{@"date": noon, @"kind": @"warmup"},
                              @{@"date": noon, @"kind": @"rep", @"targetsMet": @2, @"passed": @YES, @"hedges": @0, @"transcript": @"We ship Friday."},
                              @{@"date": noon, @"kind": @"rep", @"targetsMet": @1, @"hedges": @1, @"transcript": @"I think so."}];
            NSDictionary *g4 = BoloGymGame(tlog, @[@{@"date": noon, @"type": @"leading"}], @"career", @[@"assertive"], 40, noon);
            NSMutableArray *qd = [NSMutableArray array];
            for (NSDictionary *q in g4[@"quests"]) [qd addObject:[NSString stringWithFormat:@"%@=%@", q[@"id"], [q[@"done"] boolValue] ? @"done" : @"open"]];
            CheckTrue([NSString stringWithFormat:@"quests %@, chest %@, XP today %@ (goal met %@)", [qd componentsJoinedByString:@" "], g4[@"chest"], g4[@"xpToday"], g4[@"goalMet"]],
                      [g4[@"chest"] boolValue] && [g4[@"goalMet"] boolValue] && [g4[@"quests"] count] == 3);
            CheckTrue([NSString stringWithFormat:@"league with no history: %@ (week %@ XP vs usual %@)", g4[@"league"], g4[@"weekXP"], g4[@"usualWeekXP"]],
                      [g4[@"usualWeekXP"] intValue] == 200 && [g4[@"league"] length] > 0);
        }
        printf("-- Breath drill (held tone, no words)\n");
        {
            NSString *bdir = [NSTemporaryDirectory() stringByAppendingPathComponent:@"bolo-breath-test"];
            [[NSFileManager defaultManager] createDirectoryAtPath:bdir withIntermediateDirectories:YES attributes:nil error:nil];
            NSUInteger n = 16000 * 13;
            float *a = calloc(n, sizeof(float));
            for (NSUInteger i = 16000; i < 16000 * 11; i++) {   // 1 s quiet, 10 s held "ahh", 2 s quiet
                double t = i / 16000.0;
                a[i] = 0.2 * sin(2 * M_PI * 140 * t) + 0.08 * sin(2 * M_PI * 280 * t);
            }
            BoloWriteWav([bdir stringByAppendingPathComponent:@"me.wav"], a, n, 16000);
            free(a);
            // What the app writes for a drill with no words: the whole recording as one stretch of voice.
            [[NSJSONSerialization dataWithJSONObject:@[@{@"start": @0, @"end": @13000, @"text": @"", @"speaker": @"Me"}] options:0 error:nil]
             writeToFile:[bdir stringByAppendingPathComponent:@"segments.json"] atomically:YES];
            NSDictionary *bv = BoloVoiceMetrics(bdir);
            NSDictionary *lesson = BoloGymLesson(@"v1.1");
            NSArray *bt = BoloTargetsFromSpec(lesson[@"targets"], bv, @"", 13, 30);
            CheckTrue([NSString stringWithFormat:@"held %@ s on one breath, volume range %@ dB; lesson passed: %d",
                       bv[@"me"][@"longestRunSec"], bv[@"me"][@"loudnessRangeDb"], BoloLessonPassed(lesson, bt, nil)],
                      fabs([bv[@"me"][@"longestRunSec"] doubleValue] - 10) < 0.5 && BoloLessonPassed(lesson, bt, nil));
            [[NSFileManager defaultManager] removeItemAtPath:bdir error:nil];
        }
        printf("-- Voice measurements (synthetic audio)\n");
        {
            NSString *vdir = [NSTemporaryDirectory() stringByAppendingPathComponent:@"bolo-voice-test"];
            [[NSFileManager defaultManager] createDirectoryAtPath:vdir withIntermediateDirectories:YES attributes:nil error:nil];
            // 1. A 150 Hz voice-like tone with harmonics, in four 3 s bursts.
            NSUInteger n = 16000 * 16;
            float *tone = calloc(n, sizeof(float));
            for (NSUInteger i = 0; i < n; i++) {
                double t = i / 16000.0;
                if (fmod(t, 4) > 3) continue;
                tone[i] = 0.2 * sin(2 * M_PI * 150 * t) + 0.1 * sin(2 * M_PI * 300 * t) + 0.05 * sin(2 * M_PI * 450 * t);
            }
            BoloWriteWav([vdir stringByAppendingPathComponent:@"me.wav"], tone, n, 16000);
            free(tone);
            [@"# T\n\n**[00:00:00] Me:** one two three four five six seven eight nine ten\n\n**[00:00:04] Me:** one two three four five six seven eight nine ten\n"
             writeToFile:[vdir stringByAppendingPathComponent:@"transcript.md"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
            NSDictionary *vm = BoloVoiceMetrics(vdir);
            double hz = [vm[@"me"][@"pitchHz"] doubleValue];
            CheckTrue([NSString stringWithFormat:@"pitch of a 150 Hz tone reads %.0f Hz", hz], fabs(hz - 150) <= 6);
            CheckTrue([NSString stringWithFormat:@"a steady tone has almost no pitch variety (%@ semitones)", vm[@"me"][@"pitchRangeSt"]], [vm[@"me"][@"pitchRangeSt"] doubleValue] < 1);

            // 2. Pace: the same 30 words spoken slowly and fast.
            NSString *one = @"We looked at the numbers for the last quarter and the retention problem is mostly in the first week.";
            NSString *line = [@[one, one, one, one] componentsJoinedByString:@" "];   // long enough (over 10 s) to measure pace
            NSUInteger lw = BoloWordCount(line);
            double wpm[2];
            int rates[2] = {110, 300};   // this voice barely changes speed, so the settings are far apart
            for (int k = 0; k < 2; k++) {
                NSString *clip = Say(@"Samantha", line, [NSString stringWithFormat:@"pace-%d.wav", rates[k]]);
                BoloRun(@"/usr/bin/say", @[@"-v", @"Samantha", @"-r", [NSString stringWithFormat:@"%d", rates[k]], @"-o", clip, @"--data-format=LEI16@16000", line], nil, nil, 60, nil, nil);
                NSData *f = ReadWavFloats(clip);
                NSMutableData *pad = [NSMutableData dataWithLength:16000 * sizeof(float)];
                [pad appendData:f]; [pad increaseLengthBy:16000 * sizeof(float)];
                BoloWriteWav([vdir stringByAppendingPathComponent:@"me.wav"], pad.bytes, pad.length / sizeof(float), 16000);
                [[NSString stringWithFormat:@"# T\n\n**[00:00:01] Me:** %@\n", line] writeToFile:[vdir stringByAppendingPathComponent:@"transcript.md"]
                                                                           atomically:YES encoding:NSUTF8StringEncoding error:nil];
                wpm[k] = [BoloVoiceMetrics(vdir)[@"me"][@"wpm"] doubleValue];
            }
            CheckTrue([NSString stringWithFormat:@"pace: slow clip reads %.0f wpm, fast clip reads %.0f wpm (%lu words)", wpm[0], wpm[1], (unsigned long)lw],
                      wpm[0] > 120 && wpm[0] < 280 && wpm[1] > wpm[0] * 1.25);

            // 3. Talking over each other: they speak from 2 s; you start at 4 s while they're still going.
            NSData *a = ReadWavFloats(Say(@"Samantha", @"So I think the real issue here is onboarding, and we should fix it first.", @"me-a.wav"));
            NSData *b = ReadWavFloats(Say(@"Daniel", @"Right, but the budget for this quarter is already locked, and ads are performing well.", @"ot-b.wav"));
            NSUInteger total = 16000 * 14;
            float *me = calloc(total, sizeof(float)), *ot = calloc(total, sizeof(float));
            NSUInteger an = MIN(a.length / sizeof(float), total - 16000 * 4), bn = MIN(b.length / sizeof(float), total - 16000 * 2);
            memcpy(me + 16000 * 4, a.bytes, an * sizeof(float));
            memcpy(ot + 16000 * 2, b.bytes, bn * sizeof(float));
            BoloWriteWav([vdir stringByAppendingPathComponent:@"me.wav"], me, total, 16000);
            BoloWriteWav([vdir stringByAppendingPathComponent:@"others.wav"], ot, total, 16000);
            free(me); free(ot);
            NSArray *segs = @[@{@"start": @2000, @"end": @(2000 + bn / 16.0), @"speaker": @"Others", @"text": @"Right, but the budget for this quarter is already locked, and ads are performing well."},
                              @{@"start": @4000, @"end": @(4000 + an / 16.0), @"speaker": @"Me", @"text": @"So I think the real issue here is onboarding, and we should fix it first."}];
            [[NSJSONSerialization dataWithJSONObject:segs options:0 error:nil] writeToFile:[vdir stringByAppendingPathComponent:@"segments.json"] atomically:YES];
            NSDictionary *ov = BoloVoiceMetrics(vdir);
            CheckTrue([NSString stringWithFormat:@"you cut in once (got %@), they never did (got %@)", ov[@"rapport"][@"youCutIn"], ov[@"rapport"][@"theyCutIn"]],
                      [ov[@"rapport"][@"youCutIn"] intValue] == 1 && [ov[@"rapport"][@"theyCutIn"] intValue] == 0);
            Check(@"timings came from segments", ov[@"source"], @"segments");
            CheckTrue([NSString stringWithFormat:@"summary line for Claude: %@", BoloVoiceSummaryLine(ov)], BoloVoiceSummaryLine(ov).length > 0);
            NSDictionary *withVoice = BoloParseCoachJSON(@"{\"headline\": \"x\", \"skills\": [{\"key\": \"voice\", \"score\": 6}]}", @"contributing",
                                                         @{@"voice": ov});
            CheckTrue(@"voice is scored once audio was measured", [withVoice[@"skills"][0][@"score"] intValue] == 6);
            [[NSFileManager defaultManager] removeItemAtPath:vdir error:nil];
        }
        if ([args containsObject:@"--claude"]) {
            printf("-- Claude coach (made-up meeting)\n");
            NSString *mt = @"# Planning call\n\n**[00:00:05] Me:** Hi everyone. So, um, I think we should maybe talk about the launch, if that's okay, and also pricing, and I guess the onboarding stuff too.\n\n"
                           @"**[00:00:30] Others:** Sure. Engineering says the beta is ready for Friday. Two bugs left, both small.\n\n"
                           @"**[00:01:10] Me:** Okay great. I just feel like pricing is kind of the bigger thing, because sales keeps asking, and we never really closed it last time, so maybe we can, I don't know, decide something today?\n\n"
                           @"**[00:01:40] Others:** Finance wants forty a seat for enterprise. Sales thinks thirty-five closes faster.\n\n"
                           @"**[00:02:20] Me:** Hmm, both make sense. Let's maybe think about it more and come back next week.\n\n"
                           @"**[00:02:45] Others:** Who is writing the release notes?\n\n"
                           @"**[00:02:50] Me:** Priya can probably do it. Okay, I think that's it, thanks everyone.\n";
            NSDate *tc = [NSDate date];
            NSString *ec = nil;
            NSDictionary *rep = BoloCoachMeeting(cfg, mt, @"leading", nil, &ec);
            printf("%s  coach report in %.1fs%s\n%s\n", rep ? "PASS" : "FAIL", -[tc timeIntervalSinceNow],
                   ec ? [@" error: " stringByAppendingString:ec].UTF8String : "", rep ? BoloCoachMarkdown(rep).UTF8String : "");
            if (!rep || [rep[@"moments"] count] < 2 || ![rep[@"closing"] length]) failures++;
            NSDate *tr = [NSDate date];
            NSString *er = nil;
            NSDictionary *gr = BoloGymRep(@"structure", @[], 0);
            NSDictionary *fb = BoloCoachRep(cfg, gr, @"So, I think it kind of depends. The vendor has been slipping, and I guess there are a few options. Like maybe a second vendor, or we could just push the date. So yeah, maybe we discuss it more next week.", nil, &er);
            printf("%s  rep feedback in %.1fs%s\n  worked: %s\n  fix: %s\n  better: %s\n", fb ? "PASS" : "FAIL", -[tr timeIntervalSinceNow],
                   er ? [@" error: " stringByAppendingString:er].UTF8String : "", [fb[@"worked"] UTF8String] ?: "", [fb[@"fix"] UTF8String] ?: "", [fb[@"better"] UTF8String] ?: "");
            if (!fb) failures++;
            if (rep) {
                NSData *rj = [NSJSONSerialization dataWithJSONObject:rep options:NSJSONWritingPrettyPrinted error:nil];
                [rj writeToFile:@"build/sample-coach.json" atomically:YES];
            }
            printf("-- Claude structured summary and ask (made-up content)\n");
            NSString *tx = @"# Test call\n\n**[00:00:01] Me:** Let's ship the beta on Friday. Priya, can you write the release notes?\n\n"
                           @"**[00:00:09] Others:** Haan, main Thursday tak release notes bhej dungi. Pricing abhi decide nahi hua.\n\n"
                           @"**[00:00:20] Me:** Okay, we also need someone to update the onboarding emails.\n";
            NSString *e1 = nil;
            NSDate *t1 = [NSDate date];
            NSDictionary *st = BoloSummarizeStructured(cfg, tx, @[@"Beta launch"], &e1);
            printf("%s  structured summary in %.1fs%s\n%s\n", st ? "PASS" : "FAIL", -[t1 timeIntervalSinceNow],
                   e1 ? [@" error: " stringByAppendingString:e1].UTF8String : "", st ? BoloSummaryMarkdown(st).UTF8String : "");
            if (!st) failures++;
            printf("     folder suggestion: \"%s\"\n", [st[@"folder_suggestion"] UTF8String] ?: "");
            {
                NSString *eo = nil;
                NSArray *items = @[@{@"dir": @"/x1", @"title": @"Acme pricing review", @"overview": @"Went through Acme's enterprise pricing and the discount they asked for."},
                                   @{@"dir": @"/x2", @"title": @"Acme onboarding check-in", @"overview": @"Acme's team walked through onboarding problems with the new workspace."},
                                   @{@"dir": @"/x3", @"title": @"Catch-up", @"overview": @"A short personal catch-up about weekend plans."}];
                NSArray *plan = BoloOrganiseMeetings(cfg, items, @[@"Hiring"], &eo);
                BOOL ok = plan && [[plan valueForKey:@"dir"] containsObject:@"/x1"] && ![[plan valueForKey:@"dir"] containsObject:@"/x3"];
                printf("%s  organise into folders%s %s\n", ok ? "PASS" : "FAIL", eo ? [@" error: " stringByAppendingString:eo].UTF8String : "",
                       plan.description.UTF8String);
                if (!ok) failures++;
            }
            NSString *e2 = nil;
            NSDictionary *ans = BoloAskMeetings(cfg, @"What was the enterprise pricing?", meets, &e2);
            printf("%s  ask across meetings%s\n%s\n%s\n", ans ? "PASS" : "FAIL", e2 ? [@" error: " stringByAppendingString:e2].UTF8String : "",
                   [ans[@"answer"] UTF8String] ?: "", [[ans[@"sources"] description] UTF8String] ?: "");
            if (!ans || ![ans[@"sources"] count]) failures++;
            printf("-- Claude Code summary (made-up transcript, no personal data)\n");
            NSString *fake = @"# Test call\n\n**[00:00:01] Me:** Let's ship the beta on Friday. Priya, can you write the release notes?\n\n"
                             @"**[00:00:09] Others:** Haan, main Thursday tak release notes bhej dungi. Pricing abhi decide nahi hua.\n";
            NSDate *t0 = [NSDate date];
            NSString *err = nil;
            NSString *summary = BoloSummarizeWithClaude(cfg, fake, &err);
            printf("%s  claude summary in %.1fs%s\n%s\n", summary ? "PASS" : "FAIL", -[t0 timeIntervalSinceNow],
                   err ? [@" error: " stringByAppendingString:err].UTF8String : "", (summary ?: @"").UTF8String);
            if (!summary) failures++;
        }
        NSUInteger ri = [args indexOfObject:@"--relabel"];
        if (ri != NSNotFound && ri + 1 < args.count) {
            // Tells the other side's voices apart again in a saved meeting, then rewrites its transcript.
            NSString *dir = args[ri + 1], *e = nil;
            NSArray *merged = [NSJSONSerialization JSONObjectWithData:[NSData dataWithContentsOfFile:[dir stringByAppendingPathComponent:@"segments.json"]] options:0 error:nil];
            double off = [BoloMeetingInfo(dir)[@"othersOffsetMs"] doubleValue];
            NSArray *turns = BoloVoiceTurns([dir stringByAppendingPathComponent:@"others.wav"], &e);
            if (!turns) { printf("FAIL  %s\n", e.UTF8String); return 1; }
            NSMutableArray *me = [NSMutableArray array], *others = [NSMutableArray array];
            for (NSDictionary *sg in merged) {
                if ([sg[@"speaker"] isEqualToString:@"Me"]) [me addObject:sg];
                else [others addObject:@{@"start": @([sg[@"start"] doubleValue] - off), @"end": @([sg[@"end"] doubleValue] - off), @"text": sg[@"text"]}];
            }
            others = [BoloAssignVoices(others, turns) mutableCopy];
            // Me was already cleaned of echo, so merging with no Me lines to check and adding them back keeps it as it was.
            NSMutableArray *all = [BoloMergeSegments(@[], others, off) mutableCopy];
            for (NSDictionary *m in me) [all addObject:m];
            [all sortUsingComparator:^NSComparisonResult(NSDictionary *x, NSDictionary *y) { return [x[@"start"] compare:y[@"start"]]; }];
            [[NSJSONSerialization dataWithJSONObject:all options:0 error:nil] writeToFile:[dir stringByAppendingPathComponent:@"segments.json"] atomically:YES];
            NSString *path = [dir stringByAppendingPathComponent:@"transcript.md"];
            NSString *old = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil];
            NSString *fresh = BoloTranscriptMarkdown(@"x", [NSDate date], [NSDate date], all);
            NSRange oh = [old rangeOfString:@"## Transcript\n\n"], fh = [fresh rangeOfString:@"## Transcript\n\n"];
            NSString *md = [[old substringToIndex:NSMaxRange(oh)] stringByAppendingString:[fresh substringFromIndex:NSMaxRange(fh)]];
            [md writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil];
            NSCountedSet *v = [NSCountedSet set];
            for (NSDictionary *sg in all) if ([sg[@"voice"] integerValue]) [v addObject:sg[@"voice"]];
            for (NSNumber *k in [v.allObjects sortedArrayUsingSelector:@selector(compare:)]) printf("Others %ld: %lu lines\n", (long)k.integerValue, (unsigned long)[v countForObject:k]);
            return 0;
        }
        if ([args containsObject:@"--setup-facts"]) {
            // Prints what guided setup sees on this Mac, and the checklists it would show.
            BoloConfig *sc = [BoloConfig load];
            NSDate *t0 = [NSDate date];
            NSDictionary *f = BoloSetupFacts(sc);
            printf("facts in %.1f s: %s\n", -[t0 timeIntervalSinceNow], f.description.UTF8String);
            for (NSArray *k in @[@[@"speech", @""], @[@"notes", @"claude"], @[@"notes", @"codex"], @[@"notes", @"ollama"]])
                for (NSDictionary *i in BoloSetupSteps(k[0], k[1], f))
                    printf("%s/%s  %s  %s  |  %s\n", [k[0] UTF8String], [k[1] UTF8String], [i[@"done"] boolValue] ? "done" : "todo",
                           [i[@"title"] UTF8String], [i[@"command"] ?: @"" UTF8String]);
            return 0;
        }
        NSUInteger vii = [args indexOfObject:@"--voice-install"];
        if (vii != NSNotFound && vii + 2 < args.count) {
            // Runs the setup window's voice splitter install from local copies of the three downloads
            // (file:// URLs), so it checks downloading, unpacking and progress without the network.
            NSString *src = args[vii + 1], *dest = args[vii + 2];
            NSMutableArray *dl = [NSMutableArray array];
            for (NSDictionary *d in BoloVoiceSplitDownloads()) {
                NSString *f = [src stringByAppendingPathComponent:[d[@"url"] lastPathComponent]];
                NSNumber *size = [[NSFileManager defaultManager] attributesOfItemAtPath:f error:nil][NSFileSize];
                NSMutableDictionary *m = [d mutableCopy];
                m[@"url"] = [NSURL fileURLWithPath:f].absoluteString; m[@"bytes"] = size ?: @1;
                [dl addObject:m];
            }
            __block double last = -1; __block BOOL rose = YES, finished = NO; __block NSString *error = nil;
            NSDate *t0 = [NSDate date];
            BoloInstallVoiceSplit(dest, dl, ^(double f) { if (f < last) rose = NO; last = f; },
                                  ^(NSString *err) { error = err; finished = YES; });
            while (!finished && [t0 timeIntervalSinceNow] > -300) [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
            printf("   finished in %.1f s, last progress %.2f%s\n", -[t0 timeIntervalSinceNow], last, error ? [error UTF8String] : "");
            CheckTrue(@"voice splitter install finishes with no error", finished && !error);
            CheckTrue(@"progress only goes up and ends at 1", rose && last == 1);
            NSFileManager *fm = [NSFileManager defaultManager];
            CheckTrue(@"everything Bolo looks for is in place",
                      [fm isExecutableFileAtPath:[dest stringByAppendingPathComponent:@"sherpa-onnx-v2.0.4-osx-arm64-shared/bin/sherpa-onnx-offline-speaker-diarization"]]
                      && [fm fileExistsAtPath:[dest stringByAppendingPathComponent:@"sherpa-onnx-pyannote-segmentation-3-0/model.onnx"]]
                      && [fm fileExistsAtPath:[dest stringByAppendingPathComponent:@"wespeaker_en_voxceleb_resnet34.onnx"]]);
            finished = NO; last = -1;
            BoloInstallVoiceSplit(dest, dl, ^(double f) { last = f; }, ^(NSString *err) { error = err; finished = YES; });
            while (!finished && [t0 timeIntervalSinceNow] > -320) [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
            CheckTrue(@"a second run finds it all there and finishes at once", finished && !error);
            printf("\n%s\n", failures ? "SOME FAILED" : "ALL PASSED (0 failures)");
            return failures ? 1 : 0;
        }
        NSUInteger rmi = [args indexOfObject:@"--room"];
        if (rmi != NSNotFound && rmi + 1 < args.count) {
            // Rehearses room mode on a saved call: both sides of 10 minutes from the second half mixed onto one
            // track, as one microphone would hear them, then split and checked against which side really spoke.
            NSString *dir = args[rmi + 1], *e = nil, *tmp = NSTemporaryDirectory();
            NSString *helper = [[[args[0] stringByDeletingLastPathComponent] stringByAppendingPathComponent:@"bolo-voiceprint"] stringByStandardizingPath];
            NSArray *segs = [NSJSONSerialization JSONObjectWithData:[NSData dataWithContentsOfFile:[dir stringByAppendingPathComponent:@"segments.json"]] options:0 error:nil];
            double off = [BoloMeetingInfo(dir)[@"othersOffsetMs"] doubleValue], end = [[segs.lastObject objectForKey:@"end"] doubleValue], t0 = floor(end / 2), len = 600000;
            NSData *me = [NSData dataWithContentsOfFile:[dir stringByAppendingPathComponent:@"me.wav"]], *ot = [NSData dataWithContentsOfFile:[dir stringByAppendingPathComponent:@"others.wav"]];
            const int16_t *a = (const int16_t *)((const char *)me.bytes + 44), *b = (const int16_t *)((const char *)ot.bytes + 44);
            NSUInteger na = (me.length - 44) / 2, nb = (ot.length - 44) / 2, n = (NSUInteger)(len * 16);
            float *mix = calloc(n, sizeof(float));
            for (NSUInteger i = 0; i < n; i++) {
                long ia = (long)(t0 * 16) + (long)i, ib = ia - (long)(off * 16);
                mix[i] = ((ia < (long)na ? a[ia] : 0) + (ib >= 0 && ib < (long)nb ? b[ib] : 0)) / 32768.0f;
            }
            NSString *room = [tmp stringByAppendingPathComponent:@"bolo-room-test.wav"], *ref = [tmp stringByAppendingPathComponent:@"bolo-room-ref.wav"];
            BoloWriteWav(room, mix, n, 16000);
            free(mix);
            double refSecs = BoloBuildVoiceReference([dir stringByDeletingLastPathComponent], BoloVoiceClipsDir(), ref, 60);
            NSDate *t = [NSDate date];
            NSArray *turns = BoloVoiceTurns(room, &e);
            NSDictionary *prints = turns ? BoloVoiceprints(helper, room, BoloVoiceGroups(turns, 60000), &e) : nil;
            NSArray *mine = BoloVoiceprints(helper, ref, nil, &e)[@"all"];
            double score = 0;
            NSString *pick = prints && mine ? BoloPickMyVoice(prints, mine, &score) : nil;
            printf("   reference %.0f s, split and matched 10 min in %.1f s, %lu voices, best match %.2f%s\n", refSecs, -t.timeIntervalSinceNow,
                   (unsigned long)prints.count, score, e ? [@"  " stringByAppendingString:e].UTF8String : "");
            // How much of the voice picked as you was really the Me side talking.
            double mineMs = 0, trueMs = 0;
            for (NSDictionary *tr in turns) {
                if (![[NSString stringWithFormat:@"v%@", tr[@"voice"]] isEqualToString:pick]) continue;
                double x = [tr[@"start"] doubleValue], y = [tr[@"end"] doubleValue];
                mineMs += y - x;
                for (NSDictionary *sg in segs) if ([sg[@"speaker"] isEqualToString:@"Me"])
                    trueMs += MAX(0, MIN(y, [sg[@"end"] doubleValue] - t0) - MAX(x, [sg[@"start"] doubleValue] - t0));
            }
            printf("   voice picked as you: %s, %.0f s, %.0f%% of it really you\n", pick.UTF8String ?: "none", mineMs / 1000, mineMs > 0 ? 100 * trueMs / mineMs : 0);
            CheckTrue(@"room rehearsal finds you", pick != nil && mineMs > 0 && trueMs / mineMs > 0.7);
        }
        if ([args containsObject:@"--voices"]) {
            printf("-- Three made-up voices on the other side, split and labelled\n");
            NSArray *parts = @[@[@"Daniel", @"Thanks for joining. I want to agree the launch date for the savings app today."],
                               @[@"Samantha", @"Marketing needs two weeks of lead time, so Friday the twentieth works for us."],
                               @[@"Daniel", @"Good. Then pricing has to be settled by the board meeting next Thursday."],
                               @[@"Karen", @"Support would like the onboarding guide before anything ships to customers."],
                               @[@"Samantha", @"I can draft that guide with the support team this week."],
                               @[@"Daniel", @"Great, I will send the recap with owners and dates after this call."]];
            NSMutableData *all = [NSMutableData dataWithLength:16000 / 2 * sizeof(float)];
            for (NSUInteger k = 0; k < parts.count; k++) {
                [all appendData:ReadWavFloats(Say(parts[k][0], parts[k][1], [NSString stringWithFormat:@"bolo-voice-%lu.wav", (unsigned long)k]))];
                [all appendData:[NSMutableData dataWithLength:16000 * 0.8 * sizeof(float)]];
            }
            NSString *wav = [NSTemporaryDirectory() stringByAppendingPathComponent:@"bolo-voices.wav"];
            BoloWriteWav(wav, all.bytes, all.length / sizeof(float), 16000);
            BoloConfig *lc = [BoloConfig new];
            lc.language = @"english";
            BoloWhisperServer *server = [[BoloWhisperServer alloc] initWithConfig:lc];
            [server startIfNeeded];
            NSString *e = nil, *ve = nil;
            NSArray *segs = BoloTranscribeMeetingAudio(lc, server, wav, @"english", &e);
            [server stop];
            double t = NSProcessInfo.processInfo.systemUptime;
            NSArray *turns = BoloVoiceTurns(wav, &ve);
            double splitSec = NSProcessInfo.processInfo.systemUptime - t;
            NSArray *v = BoloAssignVoices(segs ?: @[], turns);
            NSString *md = BoloTranscriptMarkdown(@"Voices", [NSDate date], [NSDate date], BoloMergeSegments(@[], v, 0));
            printf("%s\n     split %.0f s of audio in %.1f s%s\n", md.UTF8String, all.length / sizeof(float) / 16000.0, splitSec,
                   ve ? [@" error: " stringByAppendingString:ve].UTF8String : "");
            // Daniel = Others 1, Samantha = Others 2, Karen = Others 3, by first speaking.
            NSArray *want = @[@1, @2, @1, @3, @2, @1];
            NSUInteger right = 0;
            for (NSDictionary *sg in v) {
                NSString *txt = sg[@"text"];
                // Whisper may split or reword a sentence slightly, so match a line to the part sharing most of its words.
                NSSet *(^words)(NSString *) = ^(NSString *x) {
                    NSMutableSet *w = [NSMutableSet setWithArray:[[x lowercaseString] componentsSeparatedByCharactersInSet:[[NSCharacterSet letterCharacterSet] invertedSet]]];
                    [w removeObject:@""];
                    return w;
                };
                NSUInteger bestK = 0, bestN = 0;
                for (NSUInteger k = 0; k < parts.count; k++) {
                    NSMutableSet *c = [words(txt) mutableCopy]; [c intersectSet:words(parts[k][1])];
                    if (c.count > bestN) { bestN = c.count; bestK = k; }
                }
                if (bestN && [sg[@"voice"] isEqual:want[bestK]]) right++;
            }
            BOOL ok = v.count && right == v.count;
            printf("%s  every line has the right voice (%lu of %lu)\n", ok ? "PASS" : "FAIL", (unsigned long)right, (unsigned long)v.count);
            if (!ok) failures++;
        }
        if ([args containsObject:@"--chunk"]) {
            printf("-- Meeting heard in pieces while it records, against the whole file at the end\n");
            NSArray *lines = @[@"Hi everyone, thanks for joining. Today we are going through the launch plan for the new savings app.",
                               @"The beta goes out to five hundred users on Friday, and Priya is writing the release notes.",
                               @"Pricing is still open. We need a decision before the board meeting next Thursday.",
                               @"Marketing wants two weeks of lead time for the email campaign, so the date matters.",
                               @"Support has asked for a short guide on the new onboarding flow before anything ships.",
                               @"Let's also check the crash numbers from last week. They were higher on older phones.",
                               @"Okay, I think that covers it. I will send a recap with the owners and dates after this call."];
            NSMutableData *all = [NSMutableData dataWithLength:16000 * 1 * sizeof(float)];
            for (NSUInteger k = 0; k < lines.count; k++) {
                [all appendData:ReadWavFloats(Say(@"Rishi", lines[k], [NSString stringWithFormat:@"bolo-chunk-%lu.wav", (unsigned long)k]))];
                [all appendData:[NSMutableData dataWithLength:(NSUInteger)(16000 * (k == 3 ? 70 : 1.5)) * sizeof(float)]];   // one long silence mid-call
            }
            NSUInteger n = all.length / sizeof(float);
            const float *f = all.bytes;
            BoloConfig *lc = [BoloConfig new];
            lc.language = @"english";
            BoloWhisperServer *server = [[BoloWhisperServer alloc] initWithConfig:lc];
            [server startIfNeeded];
            NSString *growing = [NSTemporaryDirectory() stringByAppendingPathComponent:@"bolo-chunk-growing.wav"];
            [[NSMutableData dataWithLength:44] writeToFile:growing atomically:NO];
            NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:growing];
            [fh seekToEndOfFile];
            BoloMeetingChunker *ch = [[BoloMeetingChunker alloc] initWithConfig:lc server:server wavPath:growing language:@"english"];
            double during = 0;
            for (NSUInteger i = 0; i < n; i += 16000 * 10) {   // 10 s of "call" at a time
                NSUInteger m = MIN(16000 * 10, n - i);
                NSMutableData *pcm = [NSMutableData dataWithLength:m * 2];
                int16_t *p = pcm.mutableBytes;
                for (NSUInteger j = 0; j < m; j++) p[j] = (int16_t)(fmaxf(-1, fminf(1, f[i + j])) * 32767);
                [fh writeData:pcm];
                double t = NSProcessInfo.processInfo.systemUptime;
                [ch catchUp];
                during += NSProcessInfo.processInfo.systemUptime - t;
            }
            [fh closeFile];
            double t1 = NSProcessInfo.processInfo.systemUptime;
            NSArray *chunked = [ch finish];
            double tailWait = NSProcessInfo.processInfo.systemUptime - t1;
            NSString *whole = [NSTemporaryDirectory() stringByAppendingPathComponent:@"bolo-chunk-whole.wav"];
            BoloWriteWav(whole, f, n, 16000);
            double t2 = NSProcessInfo.processInfo.systemUptime;
            NSString *err = nil;
            NSArray *once = BoloTranscribeMeetingAudio(lc, server, whole, @"english", &err);
            double onceWait = NSProcessInfo.processInfo.systemUptime - t2;
            [server stop];
            NSString *(^join)(NSArray *) = ^(NSArray *segs) { return [[segs valueForKey:@"text"] componentsJoinedByString:@" "]; };
            NSSet *(^words)(NSString *) = ^(NSString *t) {
                NSMutableSet *w = [NSMutableSet set];
                for (NSString *x in [[t lowercaseString] componentsSeparatedByCharactersInSet:[[NSCharacterSet letterCharacterSet] invertedSet]]) if (x.length > 2) [w addObject:x];
                return w;
            };
            NSMutableSet *common = [words(join(chunked)) mutableCopy]; [common intersectSet:words(join(once))];
            double overlap = (double)common.count / MAX(1, words(join(once)).count);
            BOOL ordered = YES; double last = -1;
            for (NSDictionary *sg in chunked) { if ([sg[@"start"] doubleValue] < last) ordered = NO; last = [sg[@"start"] doubleValue]; }
            double lastStart = [[chunked.lastObject objectForKey:@"start"] doubleValue], lastOnce = [[once.lastObject objectForKey:@"start"] doubleValue];
            printf("     audio %.0f s; heard during the call %.1f s; wait after stop: chunked %.1f s vs whole file %.1f s\n", n / 16000.0, during, tailWait, onceWait);
            printf("     chunked: %s\n     whole:   %s\n", join(chunked).UTF8String, join(once).UTF8String);
            BOOL ok = chunked.count && overlap > 0.9 && ordered && fabs(lastStart - lastOnce) < 3000 && tailWait < onceWait;
            printf("%s  chunked matches whole file (%.0f%% of words, times in order, last line at %.1f s vs %.1f s)\n", ok ? "PASS" : "FAIL",
                   overlap * 100, lastStart / 1000, lastOnce / 1000);
            if (!ok) failures++;
        }
        if ([args containsObject:@"--live"]) {
            printf("-- Live transcription, fed at real speaking speed\n");
            NSArray *parts = @[@[@"Rishi", @"Hi team, quick update on the launch. The beta goes out on Friday."],
                               @[@"Lekha", @"प्रिया रिलीज़ नोट्स लिख रही है, और प्राइसिंग अभी तय नहीं हुई है।"],
                               @[@"Rishi", @"We still need to decide pricing before the board meeting next week."],
                               @[@"Lekha", @"मुझे बता देना अगर कोई सवाल हो, फिर हम कल बात करेंगे।"]];
            NSMutableData *all = [NSMutableData dataWithLength:16000 * 0.5 * sizeof(float)];
            for (NSUInteger k = 0; k < parts.count; k++) {
                NSData *f = ReadWavFloats(Say(parts[k][0], parts[k][1], [NSString stringWithFormat:@"bolo-live-%lu.wav", (unsigned long)k]));
                [all appendData:f];
                [all appendData:[NSMutableData dataWithLength:16000 * 0.7 * sizeof(float)]];
            }
            NSUInteger n = all.length / sizeof(float);
            BoloConfig *lc = [BoloConfig new];
            lc.language = @"hinglish";
            lc.dictionary = @[@"Priya", @"Gourav"];
            BoloWhisperServer *server = [[BoloWhisperServer alloc] initWithConfig:lc];
            [server startIfNeeded];   // like pressing the key: loading starts as you begin talking
            BoloLiveSession *session = [[BoloLiveSession alloc] initWithConfig:lc server:server language:@"hinglish"];
            const float *f = all.bytes;
            double start = NSProcessInfo.processInfo.systemUptime;
            for (NSUInteger i = 0; i < n; i += 1024) {
                [session appendSamples:f + i count:MIN(1024, n - i)];
                double due = start + (double)(i + 1024) / 16000;
                double now = NSProcessInfo.processInfo.systemUptime;
                if (due > now) [NSThread sleepForTimeInterval:due - now];
            }
            __block NSString *text = nil, *err = nil; __block NSDictionary *stats = nil;
            double released = NSProcessInfo.processInfo.systemUptime;
            [session finishWithCompletion:^(NSString *t, NSString *e, NSDictionary *s) { text = t; err = e; stats = s; }];
            while (!stats && NSProcessInfo.processInfo.systemUptime - released < 60) [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
            double wait = NSProcessInfo.processInfo.systemUptime - released;
            printf("   %.1f s of speech, %s pieces, live=%s\n   wait after letting go: %.2f s\n   text: %s\n",
                   n / 16000.0, [[stats[@"chunks"] description] UTF8String], [stats[@"live"] boolValue] ? "yes" : "no", wait, (text ?: err ?: @"").UTF8String);
            CheckTrue(@"live route used (no fallback)", [stats[@"live"] boolValue]);
            CheckTrue(@"wait after letting go under 1 s", wait < 1.0);
            CheckTrue(@"all four sentences present, Hinglish in Latin letters", text && [text.lowercaseString containsString:@"launch"] && [text.lowercaseString containsString:@"meeting next week"] &&
                      [text.lowercaseString containsString:@"baat karenge"] && !BoloHasDevanagari(text));
            [server stop];
            CheckTrue(@"server stopped", !server.running);
        }
        if ([args containsObject:@"--first"]) {
            printf("-- First dictation after Whisper loads (7 s, no pauses)\n");
            NSData *f = ReadWavFloats(Say(@"Rishi", @"What are the various ways in which I can still continue to use Bolo after the trial ends?", @"bolo-first.wav"));
            for (NSString *lang in @[@"auto", @"hinglish"]) {
                BoloConfig *lc = [BoloConfig new];
                lc.language = lang;
                BoloWhisperServer *server = [[BoloWhisperServer alloc] initWithConfig:lc];
                [server startIfNeeded];
                BoloLiveSession *session = [[BoloLiveSession alloc] initWithConfig:lc server:server language:lang];
                const float *s = f.bytes; NSUInteger n = f.length / sizeof(float);
                double start = NSProcessInfo.processInfo.systemUptime;
                for (NSUInteger i = 0; i < n; i += 1024) {
                    [session appendSamples:s + i count:MIN(1024, n - i)];
                    double due = start + (double)(i + 1024) / 16000, now = NSProcessInfo.processInfo.systemUptime;
                    if (due > now) [NSThread sleepForTimeInterval:due - now];
                }
                __block NSString *text = nil; __block NSDictionary *stats = nil;
                double released = NSProcessInfo.processInfo.systemUptime;
                [session finishWithCompletion:^(NSString *t, NSString *e, NSDictionary *st) { text = t ?: e; stats = st; }];
                while (!stats && NSProcessInfo.processInfo.systemUptime - released < 60) [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
                printf("   %-9s waited %.2f s  %s\n", lang.UTF8String, NSProcessInfo.processInfo.systemUptime - released, text.UTF8String);
                [server stop];
            }
        }
        printf("\n%s (%d failures)\n", failures ? "SOME TESTS FAILED" : "ALL PASSED", failures);
    }
    return failures ? 1 : 0;
}
