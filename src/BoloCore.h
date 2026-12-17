// Pure logic shared by the app and the test runner. Nothing here touches the
// screen, keyboard or microphone, so it can be tested without launching Bolo.
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface BoloConfig : NSObject
@property (nonatomic, copy) NSString *hotkey;            // "fn+r", "r", "fn", "right_option", "right_command"
@property (nonatomic) double holdThresholdMs;            // how long R must be held before it counts as dictation
@property (nonatomic) double minDictationMs;             // shorter recordings paste nothing
@property (nonatomic) double maxDictationSec;
@property (nonatomic, copy) NSString *language;          // "en", "hi", "hinglish", "auto"
@property (nonatomic, copy) NSString *meetingLanguage;   // same values; "same" follows `language`
@property (nonatomic, copy) NSString *whisperCli;
@property (nonatomic, copy) NSString *model;
@property (nonatomic) int threads;
@property (nonatomic, copy) NSArray<NSString *> *dictionary;
@property (nonatomic, copy) NSDictionary<NSString *, NSString *> *replacements;
@property (nonatomic) BOOL sounds;
@property (nonatomic) BOOL meetingDetection;
@property (nonatomic) double meetingAskAfterSec;         // mic must be held this long before we ask
@property (nonatomic) double meetingCardTimeoutSec;
@property (nonatomic) double meetingEndGraceSec;
@property (nonatomic) double meetingMaxHours;
@property (nonatomic, copy) NSString *meetingEndAction;   // when the call app lets go of the mic: "ask", "stop" or "keep"
@property (nonatomic) BOOL autoStartNotes;               // start notes for a noticed call without asking
@property (nonatomic) BOOL openNotesWhenReady;           // open the Notetaker page once the summary is written
@property (nonatomic, copy) NSString *meetingShortcut;   // "", "opt+m" or "ctrl+opt+m"; starts or stops notes
@property (nonatomic) BOOL hideFromScreenShare;          // keep Bolo's windows out of screen shares and screenshots
@property (nonatomic, copy) NSArray<NSString *> *neverAskApps;
@property (nonatomic) BOOL summarizeWithClaude;
@property (nonatomic, copy) NSString *claudePath;
@property (nonatomic, copy) NSString *claudeModel;
// Which AI writes notes, coaching and transforms: "claude" (Claude Code), "codex" (OpenAI Codex CLI)
// or "ollama" (a model running on this Mac, so transcripts never leave it).
@property (nonatomic, copy) NSString *aiEngine;
@property (nonatomic, copy) NSString *codexPath;         // "" finds the codex command in the usual install places
@property (nonatomic, copy) NSString *codexModel;        // "" lets Codex use its own default model
@property (nonatomic, copy) NSString *ollamaURL;         // Ollama's local server
@property (nonatomic, copy) NSString *ollamaModel;       // "" uses the first model Ollama has installed
@property (nonatomic, copy) NSString *notesFolder;
// Each transform: {"name", "description", "key" (digit used with the hotkey), "prompt"}
@property (nonatomic, copy) NSArray<NSDictionary *> *transforms;
@property (nonatomic, copy) NSString *transformModel;
@property (nonatomic) BOOL showFloatingBar;
@property (nonatomic) BOOL learnEdits;                   // learn from corrections made to dictated text
@property (nonatomic, copy) NSString *barEdge;           // where the floating bar sits: "bottom", "left" or "right"
@property (nonatomic) double barPosition;                // 0 to 1 along that edge (0.5 is the middle)
@property (nonatomic) BOOL liveTranscription;            // transcribe while you talk, like Wispr Flow
@property (nonatomic, copy) NSString *whisperServer;
@property (nonatomic) double liveIdleMinutes;            // unload Whisper after this long without dictation
@property (nonatomic, copy) NSString *coachModel;        // Claude model for meeting coaching
@property (nonatomic) BOOL autoCoach;                    // coach every meeting that isn't personal, right after its notes
@property (nonatomic, copy) NSString *gymPath;           // "voice", "career" or "" (not chosen yet); one at a time
@property (nonatomic, copy) NSString *gymRecommended;    // path your first meetings unlocked, kept once set
@property (nonatomic, copy) NSArray<NSString *> *gymUnlocked;  // paths opened by choice
@property (nonatomic, copy) NSString *gymUnlockChoice;   // path you're working towards, or ""
@property (nonatomic) double gymUnlockSince;             // when you picked it (seconds since 1970)
@property (nonatomic) double dailyGoalXP;                // 40 = regular
@property (nonatomic) BOOL gymReminder;                  // one notification a day if you haven't practised
@property (nonatomic, copy) NSString *gymReminderTime;   // "HH:mm"
@property (nonatomic, copy) NSArray<NSString *> *contextOnlyWords;  // names hinted only when they're on screen
@property (nonatomic) BOOL screenContext;
@property (nonatomic, copy) NSString *userName;          // from first-run setup; the coach calls you this
@property (nonatomic, copy) NSString *userRole;          // "Business owner", "Self-employed", "Freelancer" or what they typed
@property (nonatomic, copy) NSString *userGoals;         // optional: what they want to get better at
@property (nonatomic) BOOL onboarded;                    // first-run setup finished
@property (nonatomic) BOOL analytics;                    // share anonymous usage counts
@property (nonatomic, copy) NSString *analyticsId;       // random, made on first launch                 // hint Whisper with names and terms from the focused window
@property (atomic, copy, nullable) NSString *contextText; // that window's text for the dictation in progress; never saved

+ (NSString *)supportDir;
+ (NSString *)configPath;
+ (instancetype)load;          // creates the file with defaults on first run
- (void)save;
- (NSString *)expand:(NSString *)path;
- (NSString *)effectiveMeetingLanguage;
@end

// Turns Devanagari into the casual Latin spelling people use for Hinglish
// ("क्या हाल है" -> "kya hal hai"). Used only when Whisper ignores the Latin hint.
NSString *BoloRomanize(NSString *text);
BOOL BoloHasDevanagari(NSString *text);

// Strips Whisper noise tags, filler words and doubled spaces, then applies the
// user's replacement list.
NSString *BoloCleanTranscript(NSString *text, NSDictionary<NSString *, NSString *> *replacements);

// Whisper language flag and the initial prompt that nudges spelling and script.
NSString *BoloWhisperLanguage(NSString *language);
NSString *BoloWhisperPrompt(NSString *language, NSArray<NSString *> *dictionary);

// Context hints and the wrong-swap guard (ideas from Wispr's Canto-2 write-up).
BOOL BoloIsEnglishWord(NSString *word);                    // every word is in the Mac's word list
NSArray<NSString *> *BoloContextTerms(NSString *_Nullable text, NSUInteger max);   // names and terms worth hinting
// A short hint list for one dictation: dictionary words on screen, context-only names on screen,
// on-screen terms, then the newest dictionary words, within maxChars and 30 entries.
NSArray<NSString *> *BoloBiasList(NSArray<NSString *> *dictionary, NSArray<NSString *> *contextOnly, NSString *_Nullable contextText, NSUInteger maxChars);
NSArray<NSString *> *BoloPromptWords(BoloConfig *cfg);
// For a learned fix: @"learn" (swap every time), @"hint" (only hint the new word when on screen) or @"skip".
NSString *BoloCorrectionVerdict(NSString *from, NSString *to);

// 16 kHz mono float samples -> 16-bit WAV file.
BOOL BoloWriteWav(NSString *path, const float *samples, NSUInteger count, int sampleRate);
float BoloRMS(const float *samples, NSUInteger count);

// Finds where speech starts and ends, keeping a little padding, so the quiet before and
// after you talk isn't sent to Whisper. Returns NSMakeRange(0, count) if it can't tell.
NSRange BoloSpeechRange(const float *samples, NSUInteger count, int sampleRate);

// How much audio Whisper should look at for a clip this long (its "-ac" setting).
// Whisper normally processes 30 s even for a 3 s clip; a smaller window is much faster.
// Never below 768 (about 15 s): tighter windows made some short clips repeat or slip a word.
double BoloVoicedSeconds(const float *samples, NSUInteger count, int sampleRate);   // seconds clearly louder than the room
BOOL BoloIsSilencePhrase(NSString *text);   // "Thank you." and the like, which Whisper writes over silence
int BoloAudioWindow(double seconds);

// True when the same sentence appears twice in a row, a sign Whisper looped.
BOOL HasBackToBackRepeat(NSString *text);

// Runs whisper-cli on a WAV file. Returns cleaned text, or nil with an error message.
NSString *_Nullable BoloTranscribeFile(BoloConfig *cfg, NSString *wavPath, NSString *language,
                                       NSString *_Nullable *_Nullable errorOut);

// Runs whisper-cli with JSON output and returns segments as
// @[@{@"start": ms, @"end": ms, @"text": str}, ...].
NSArray<NSDictionary *> *_Nullable BoloTranscribeSegments(BoloConfig *cfg, NSString *wavPath, NSString *language,
                                                          NSString *_Nullable *_Nullable errorOut);
// A meeting recording transcribed like dictation: cut at pauses, silent stretches never sent, each piece
// trimmed to its speech and heard on its own. Same segment shape as above; falls back to it if the server fails.
@class BoloWhisperServer;
NSArray<NSDictionary *> *_Nullable BoloTranscribeMeetingAudio(BoloConfig *cfg, BoloWhisperServer *_Nullable server, NSString *wavPath,
                                                              NSString *language, NSString *_Nullable *_Nullable errorOut);
// Transcribes a meeting recording while it is still being written, so only the last few seconds are left when
// it stops. Each catch-up hears the pieces that have ended (a pause or 25 s) and leaves the open one for next time.
// Calls block; make them off the main thread. Safe to call from different threads: they take turns.
@interface BoloMeetingChunker : NSObject
- (instancetype)initWithConfig:(BoloConfig *)cfg server:(BoloWhisperServer *)server wavPath:(NSString *)wavPath language:(NSString *)language;
// Between pieces; when it answers YES the catch-up stops early (dictation goes first).
@property (nonatomic, copy, nullable) BOOL (^shouldYield)(void);
- (void)catchUp;
// Transcribes what's left and returns every segment, or nil if the background Whisper failed along the way.
- (nullable NSArray<NSDictionary *> *)finish;
@property (nonatomic, readonly) double secondsDone;      // how much of the recording is already transcribed
@end

// Where a meeting recording is cut: @[@[startSample, length], ...], each trimmed to its speech.
NSArray<NSArray<NSNumber *> *> *BoloMeetingPieces(const float *samples, NSUInteger count, int sampleRate);
// Extends a run of digitally silent samples (exact zeros, which no real microphone gives) and returns its new length;
// any real sound resets it to 0.
NSUInteger BoloSilentRun(const float *samples, NSUInteger count, NSUInteger run);
// Gives a recording its header back when Bolo stopped before closing it. YES if it was repaired.
BOOL BoloRepairWav(NSString *path, int sampleRate);
// Removes words in another script when the language is English, Hindi or Hinglish.
NSString *BoloDropForeignScript(NSString *text, NSString *language);
// One entry per word with its time (whisper -ml 1), for checking where the pauses fell.
NSArray<NSDictionary *> *_Nullable BoloTranscribeWords(BoloConfig *cfg, NSString *wavPath, NSString *language, NSString *_Nullable *_Nullable errorOut);

// Merges "Me" and "Others" segments into one timeline and drops echo, where the
// microphone picked up the other side's audio from the speakers.
NSArray<NSDictionary *> *BoloMergeSegments(NSArray<NSDictionary *> *me, NSArray<NSDictionary *> *others,
                                           double othersOffsetMs);
NSString *BoloTranscriptMarkdown(NSString *title, NSDate *start, NSDate *end, NSArray<NSDictionary *> *merged);

// Telling the other side's voices apart (sherpa-onnx, run on this Mac). Installed under supportDir/speakers.
BOOL BoloVoiceSplitInstalled(void);
// The three downloads behind telling voices apart: url, bytes, and whether it is an archive to unpack.
NSArray<NSDictionary *> *BoloVoiceSplitDownloads(void);

#pragma mark - Guided setup
// Finds a command-line tool the way the person's own Terminal would: the given places first, then their login shell's PATH.
NSString *_Nullable BoloFindTool(NSString *name, NSArray<NSString *> *_Nullable places);
// Where whisper-cli is on this Mac, wherever it was installed (Homebrew, /usr/local, ~/.local/bin, or the configured path).
NSString *_Nullable BoloFindWhisper(BoloConfig *cfg);
// What's on this Mac for setup to work from: tools, their paths, the speech model, Ollama, memory. Slow-ish
// (runs a shell and asks Ollama), so call it off the main thread.
NSDictionary *BoloSetupFacts(BoloConfig *cfg);
// The ordered checklist for one setup step, worked out from the facts. kind is "speech" or "notes"; engine is
// "claude", "codex", "ollama" or "none". Each item: id, title, detail, done (BOOL), and optionally command (a line
// to paste into Terminal), button and buttonTitle (something Bolo does itself, like downloading the model).
NSArray<NSDictionary *> *BoloSetupSteps(NSString *kind, NSString *_Nullable engine, NSDictionary *facts);
// Ollama's context window for a prompt plus input of this many characters, so long meetings aren't cut off.
NSInteger BoloOllamaContextSize(NSUInteger characters);
// A model that fits this much memory alongside the speech engine.
NSString *BoloOllamaSuggestedModel(double memoryGB);
// Sends a one-line test prompt through the chosen AI engine, to prove it's installed and signed in.
NSString *_Nullable BoloTestAIEngine(BoloConfig *cfg);
// The Whisper model download Bolo offers in setup (url, bytes, makes), saved at cfg.model.
NSDictionary *BoloSpeechModelDownload(void);
// Downloads and unpacks them into dir (nil for Bolo's own speakers folder), skipping any already there.
// progress gets 0 to 1 on the main queue; done gets nil or a sentence saying what went wrong.
void BoloInstallVoiceSplit(NSString *_Nullable dir, NSArray<NSDictionary *> *_Nullable downloads,
                           void (^progress)(double fraction), void (^done)(NSString *_Nullable error));
// Downloads files into dir (archives unpacked), skipping any already there. Same progress and done as above.
void BoloDownloadFiles(NSString *dir, NSArray<NSDictionary *> *downloads,
                       void (^progress)(double fraction), void (^done)(NSString *_Nullable error));
// Who spoke when in a recording: [{"start": ms, "end": ms, "voice": 0-based}], or nil if it couldn't run.
NSArray<NSDictionary *> *_Nullable BoloVoiceTurns(NSString *wavPath, NSString *_Nullable *_Nullable errorOut);
// The same with a chosen strictness: higher needs more difference before calling something a new voice.
NSArray<NSDictionary *> *_Nullable BoloVoiceTurnsAt(NSString *wavPath, double threshold, NSString *_Nullable *_Nullable errorOut);
// Folds voices heard only in scraps (under 30 s and 3% of the talk) into whoever spoke nearest. Exposed for tests.
NSArray<NSDictionary *> *BoloTidyVoiceTurns(NSArray<NSDictionary *> *turns);
// Parses the splitter's output lines ("0.031 -- 6.545 speaker_00"); exposed for tests.
NSArray<NSDictionary *> *BoloParseVoiceTurns(NSString *output);
// Gives each "Others" segment a "voice" (1, 2, ... in order of first speaking) from the turn it overlaps most.
// Only when two or more voices are heard; otherwise the segments come back unchanged.
NSArray<NSDictionary *> *BoloAssignVoices(NSArray<NSDictionary *> *segments, NSArray<NSDictionary *> *_Nullable turns);

// Room mode: one microphone hears you and a phone on speaker. Voiceprints say which voice is you.
NSString *BoloVoiceprintModel(void);
NSString *BoloVoiceClipsDir(void);   // short dictation clips kept as samples of your voice
NSDictionary<NSString *, NSArray<NSNumber *> *> *BoloParseVoiceprints(NSString *output);
double BoloCosine(NSArray<NSNumber *> *a, NSArray<NSNumber *> *b);
// label -> array of @[startMs, endMs]; nil groups means the whole file, labelled "all".
NSDictionary<NSString *, NSArray<NSNumber *> *> *_Nullable BoloVoiceprints(NSString *helper, NSString *wavPath,
    NSDictionary<NSString *, NSArray<NSArray<NSNumber *> *> *> *_Nullable groups, NSString *_Nullable *_Nullable errorOut);
// Each voice's longest turns, up to capMs of audio, keyed "v<voice>".
NSDictionary<NSString *, NSArray<NSArray<NSNumber *> *> *> *BoloVoiceGroups(NSArray<NSDictionary *> *turns, double capMs);
// The voice ("v<n>") whose print is closest to yours, when it's close enough to be sure.
NSString *_Nullable BoloPickMyVoice(NSDictionary<NSString *, NSArray<NSNumber *> *> *prints, NSArray<NSNumber *> *mine, double *_Nullable scoreOut);
// Writes up to maxSeconds of your voice: dictation clips first (same mic as the room), then the Me side of past calls.
double BoloBuildVoiceReference(NSString *notesFolder, NSString *clipsDir, NSString *outPath, double maxSeconds);
// A room transcript: lines in your voice become Me, everyone else Others (numbered when there are several).
NSArray<NSDictionary *> *BoloRoomSegments(NSArray<NSDictionary *> *segments, NSArray<NSDictionary *> *_Nullable turns, NSNumber *_Nullable myVoice);
// The names given in a meeting's meeting.json: {"Others": othersName} plus each named voice.
NSDictionary<NSString *, NSString *> *BoloSpeakerNames(NSDictionary *_Nullable meetingInfo);
// Swaps "Others 2" and the like for the names given, in any text (a bullet, an owner). "Others 1" never catches "Others 12".
NSString *BoloApplySpeakerNames(NSString *_Nullable text, NSDictionary<NSString *, NSString *> *_Nullable names);
// YES when the notes name a voice ("Others 13") that the transcript no longer has, which happens when the voices are
// split again after the notes were written. The notes then disagree with the transcript and need writing again.
BOOL BoloNotesOutOfStep(NSString *_Nullable notesText, NSString *_Nullable transcript);
// Action items grouped for the Action items tab. mode: "person" (Mine, then each person, then Nobody yet), "when"
// (Overdue, Today, Next 7 days, Later, No date said, from due_date), "topic" (the summary's section headings) or
// "type" (To do, Inferred). Returns [{"title", "sub", "items": [index into items]}].
NSArray<NSDictionary *> *BoloActionGroups(NSArray<NSDictionary *> *items, NSString *mode, NSDate *today, NSArray<NSString *> *_Nullable topics,
                                          NSDictionary<NSString *, NSString *> *_Nullable names, BOOL justMine);

// Asks Claude Code (claude -p) to summarise a transcript. Text only, never audio.
NSString *_Nullable BoloSummarizeWithClaude(BoloConfig *cfg, NSString *transcriptMarkdown,
                                            NSString *_Nullable *_Nullable errorOut);

// House writing rules (condensed from the humanizer skill) appended to every prompt
// whose reply Gourav reads, plus a clean-up pass for dashes and curly quotes.
NSString *BoloHumanStyle(void);
// Fills {NAME}, {ABOUT}, {LANG} and {MIX} in a coaching prompt from your setup answers and the learned note.
NSString *BoloPersonalize(BoloConfig *cfg, NSString *prompt);
NSString *BoloAboutYou(BoloConfig *cfg);
// Anonymous usage counts (PostHog). No-ops without a key in Info.plist or with the switch off.
NSDictionary *BoloAnalyticsBase(void);
NSDictionary *_Nullable BoloAnalyticsPayload(BoloConfig *cfg, NSString *event, NSDictionary *_Nullable props, NSString *key);
void BoloTrackEvent(BoloConfig *cfg, NSString *event, NSDictionary *_Nullable props);
void BoloTrackFeature(BoloConfig *cfg, NSString *feature);
NSString *BoloLearnedPath(void);
NSString *BoloLearnedNote(void);
void BoloSetLearnedNote(NSString *note);
NSString *_Nullable BoloLearnedFromReply(NSString *reply);
NSString *BoloHumanizeText(NSString *text);
id BoloHumanize(id obj);

// Rewrites text with a transform's instruction through Claude Code. Text only.
NSString *_Nullable BoloTransformText(BoloConfig *cfg, NSString *text, NSString *instruction, NSString *model,
                                      NSString *_Nullable *_Nullable errorOut);

// AI engines Bolo can use: @[@[id, label], ...].
NSArray<NSArray<NSString *> *> *BoloAIEngines(void);
// Nil when the chosen engine is ready; otherwise a plain sentence saying what to fix.
NSString *_Nullable BoloAIEngineProblem(BoloConfig *cfg);
// Models installed in Ollama (empty if Ollama isn't running).
NSArray<NSString *> *BoloOllamaModels(BoloConfig *cfg);
// Models named in Codex's own settings file (~/.codex/config.toml), so the menu offers what Codex already knows.
NSArray<NSString *> *BoloCodexModels(void);

// Claude models offered in the window: @[@[alias, label], ...].
NSArray<NSArray<NSString *> *> *BoloClaudeModels(void);

// Compares dictated text with how the user later edited it in the same text box and
// returns spelling fixes worth remembering: @[@{@"from": misheard, @"to": corrected}, ...].
// Rewrites, additions and deletions are ignored; only near-miss spellings are learned.
NSArray<NSDictionary<NSString *, NSString *> *> *BoloLearnCorrections(NSString *dictated, NSString *fieldBefore, NSString *fieldAfter);

// History file rows, newest first: {"time": NSDate, "app", "text", "words", "seconds"}.
NSArray<NSDictionary *> *BoloLoadHistory(NSString *path, NSUInteger limit);
NSUInteger BoloWordCount(NSString *text);
// {"totalWords", "wpm", "streak"} from history rows.
NSDictionary<NSString *, NSNumber *> *BoloHistoryStats(NSArray<NSDictionary *> *rows, NSDate *now);

// Granola-style notes. A structured summary is a dictionary:
// {"title", "overview", "sections": [{"heading", "bullets": [{"text", "at", "children": [...]}]}],
//  "decisions": [{"text", "at"}], "action_items": [{"text", "owner", "kind": "todo"|"inferred", "at", "done"}]}
// "at" is the transcript timestamp ("00:12:30") the point came from.
// Meeting details kept beside the recording: meeting.json (type, title, folder, othersName) and my-notes.md.
NSDictionary *BoloMeetingInfo(NSString *dir);
void BoloSetMeetingInfo(NSString *dir, NSString *key, id _Nullable value);
NSString *BoloMyNotesInDir(NSString *dir);
void BoloSaveMyNotes(NSString *dir, NSString *text);
NSUInteger BoloReadMinutes(NSString *_Nullable text);
// names: speaker label -> the name you gave them, e.g. {"Others": "Priya"} or {"Others 2": "Rahul"}.
NSString *BoloReadableTranscript(NSString *_Nullable transcript, NSDictionary<NSString *, NSString *> *_Nullable names);
NSString *BoloActionChecklist(NSDictionary *summary);
NSString *BoloMeetingMarkdown(NSString *_Nullable title, NSString *_Nullable when, NSDictionary *_Nullable summary, NSString *_Nullable summaryPlain,
                              NSString *_Nullable myNotes, NSString *_Nullable transcript, NSDictionary<NSString *, NSString *> *_Nullable names);
NSString *BoloMarkdownToPlain(NSString *_Nullable md);
// How deep the notes go, from the meeting's length (its last [HH:MM:SS], or the text length when there are none):
// {"tier": "short"/"medium"/"long", "minutes", "sectionsMin", "sectionsMax", "bulletsMin", "bulletsMax", "overview", "detail"}.
NSDictionary *BoloSummaryShape(NSString *transcriptMarkdown);
// folders: the user's existing folder names, so Claude can suggest one ("folder_suggestion" in the result, may be "").
NSDictionary *_Nullable BoloSummarizeStructured(BoloConfig *cfg, NSString *transcriptMarkdown, NSArray<NSString *> *folders,
                                                NSString *_Nullable *_Nullable errorOut);
// Every folder name used by a meeting under the notes folder, sorted.
NSArray<NSString *> *BoloMeetingFolders(NSString *notesFolder);
// "Organise my notes": meetings are {"dir", "title", "overview", "date"}. Returns [{"dir", "title", "folder"}] for the
// meetings Claude could place; the rest stay unfiled. Nothing is moved here.
NSArray<NSDictionary *> *_Nullable BoloOrganiseMeetings(BoloConfig *cfg, NSArray<NSDictionary *> *meetings,
                                                       NSArray<NSString *> *folders, NSString *_Nullable *_Nullable errorOut);
// Parses that reply; exposed for tests.
NSArray<NSDictionary *> *_Nullable BoloParseFolderPlan(NSString *reply, NSArray<NSDictionary *> *meetings);
// Pulls the JSON object out of a model reply (tolerates code fences and stray prose) and tidies it.
NSDictionary *_Nullable BoloParseSummaryJSON(NSString *reply);
// Plain Markdown version of a structured summary, for copying and for summary.md.
NSString *BoloSummaryMarkdown(NSDictionary *summary);
// "00:12:30" or "12:30" -> seconds, or -1.
double BoloTimestampSeconds(NSString *_Nullable stamp);

// Ask across meetings. Each meeting: {"dir", "title", "date"}; reads transcript.md and summary.md from dir.
// Returns the text Claude sees (the most relevant meetings and excerpts) and which meetings were used.
NSString *BoloMeetingContext(NSArray<NSDictionary *> *meetings, NSString *question,
                             NSArray<NSDictionary *> *_Nullable *_Nullable usedOut);
// {"answer": markdown, "sources": [{"meeting": index into used meetings, "dir", "title", "at", "quote"}]}
// The follow-up email for one meeting, written only when asked. Returns @{subject, body}, or nil with errorOut set.
NSDictionary *_Nullable BoloParseRecap(NSString *reply);
NSDictionary *_Nullable BoloWriteRecap(BoloConfig *cfg, NSDictionary *_Nullable summary, NSString *_Nullable transcriptMarkdown, NSString *_Nullable *_Nullable errorOut);
NSDictionary *_Nullable BoloAskMeetings(BoloConfig *cfg, NSString *question, NSArray<NSDictionary *> *meetings,
                                        NSString *_Nullable *_Nullable errorOut);

// Runs a command and captures stdout. Exposed for tests.
int BoloRun(NSString *launchPath, NSArray<NSString *> *args, NSString *_Nullable stdinText,
            NSString *_Nullable cwd, double timeoutSec, NSString *_Nullable *_Nullable outText,
            NSString *_Nullable *_Nullable errText);

// Cleans Whisper's raw text: Hinglish romanizing, noise tags, fillers, repeats, replacements.
NSString *BoloPostProcess(NSString *raw, NSString *language, BoloConfig *cfg);
NSString *BoloTrimDictationTail(NSString *text);
NSString *BoloMessyExit(NSString *transcript);
BOOL BoloIsNumberWord(NSString *word);   // "18", "18%", "eighteen", "forty-two"
NSArray<NSDictionary *> *BoloScriptCues(NSString *text, NSString *cue);   // the script as tokens with "beat"/"pause"/"stress"/"line" marks
NSString *BoloCueLegend(NSString *cue);
NSDictionary *BoloBeatCheck(NSString *wavPath, NSArray<NSDictionary *> *words, NSString *mode);   // where the pauses fell, number by number or sentence by sentence
NSDictionary *BoloWeekView(NSArray<NSDictionary *> *gymLog, NSArray<NSDictionary *> *rows, NSDate *now, NSInteger offset);   // the home card's week strip, offset 0 = this week   // the filler a take trailed into ("so yeah"), or nil for a clean stop
NSString *BoloBBGRubric(void);                    // Yue Zhao's "Be brief. Be brilliant. Be gone." as coaching instructions
NSString *BoloBBGKindLabel(NSString *kind);       // ask / answer / update as "An ask"...
NSDictionary *BoloBBGRepeatSlip(NSArray<NSDictionary *> *history);   // a part that slipped in 2 of the last 3 coached meetings   // drops a stock "I'm sorry" / "kar do" Whisper adds after the last sentence

// True when any 20 ms of the clip is louder than the speech threshold.
BOOL BoloHasSpeech(const float *samples, NSUInteger count, int sampleRate);

#pragma mark - Live transcription

// Whisper kept loaded in a local background process (127.0.0.1 only) while you dictate.
@interface BoloWhisperServer : NSObject
- (instancetype)initWithConfig:(BoloConfig *)cfg;
- (void)startIfNeeded;                                   // returns at once; loading takes ~0.4 s
- (BOOL)waitUntilReady:(double)timeoutSec;               // blocks; call off the main thread
- (nullable NSString *)transcribeWav:(NSString *)path language:(NSString *)language prompt:(NSString *)prompt
                               audioCtx:(int)audioCtx error:(NSString *_Nullable *_Nullable)errorOut;
- (void)warmUpWithLanguage:(NSString *)language;         // once per load; blocks, call off the main thread
- (void)stop;
@property (nonatomic, readonly) BOOL running;
+ (void)stopLeftoverServer;                             // one left behind if Bolo crashed
@end

// Decides where to cut live audio: at a pause of 0.4 s once there is enough speech.
@interface BoloLiveChunker : NSObject
- (instancetype)initWithSampleRate:(int)sampleRate minSpeechSec:(double)minSpeech;
// Feed samples in order. Returns the absolute sample index to cut at, or -1.
- (NSInteger)feed:(const float *)samples count:(NSUInteger)count;
@end

// One dictation transcribed piece by piece while you talk.
@interface BoloLiveSession : NSObject
- (instancetype)initWithConfig:(BoloConfig *)cfg server:(BoloWhisperServer *)server language:(NSString *)language;
- (void)appendSamples:(const float *)samples count:(NSUInteger)count;   // any thread
// Transcribes what's left and calls back on the main thread with the full text, or an error.
// stats: @{@"chunks": n, @"waitMs": ms, @"live": @YES/@NO (NO = fell back to one pass)}
- (void)finishWithCompletion:(void (^)(NSString *_Nullable text, NSString *_Nullable error, NSDictionary *stats))done;
- (void)cancel;
@end

#pragma mark - Meeting coach

// The five meeting types: @[@[key, label, what's expected of you], ...].
// Keys: "leading", "contributing", "listening", "webinar", "personal".
NSArray<NSArray<NSString *> *> *BoloMeetingTypes(void);
NSString *BoloMeetingTypeLabel(NSString *type);
// The eight coached skills: @[@[key, label], ...].
NSArray<NSArray<NSString *> *> *BoloCoachSkills(void);
// WhatsApp, FaceTime and phone calls are personal; everything else starts as contributing.
NSString *BoloDefaultMeetingType(NSString *_Nullable app);
// meeting.json in a meeting folder: {"type", "source": "app" | "you"}. Falls back to the default for the app.
NSString *BoloMeetingTypeInDir(NSString *dir, NSString *_Nullable app);
void BoloSetMeetingTypeInDir(NSString *dir, NSString *type);
NSString *BoloResolveWebinarType(NSString *type, NSString *transcriptMarkdown);   // "webinar" becomes "hosting" if you spoke over half
BOOL BoloMeetingTypeIsCoached(NSString *type);   // NO for personal

// Counted locally from transcript.md, for "Me" versus "Others":
// {"myWords", "othersWords", "talkShare" (0 to 1), "myTurns", "longestTurnWords", "hedges", "hedgesPer100", "myQuestions"}
NSDictionary<NSString *, NSNumber *> *BoloTranscriptStats(NSString *transcriptMarkdown);

// Coaches one meeting through Claude Code (text only). Report:
// {"type", "headline", "skills": [{"key", "score": 1-10 or NSNull, "note", "at"}],
//  "moments": [{"at", "said", "better", "why", "skill"}], "closing", "questions": [{"text", "why"}],
//  "share", "did_well": [str], "next_time", "stats": {...}, "model", "created": ISO date}
// voice: BoloVoiceMetrics for the meeting, or nil; with it, voice and pace are scored from the audio.
// Asks for up to two more rewrites for one scorecard skill and returns the report with them added (and the skill
// marked as searched, so an empty answer isn't offered again). Nil and an error if the AI didn't answer.
NSDictionary *_Nullable BoloFindSkillMoments(BoloConfig *cfg, NSString *transcript, NSDictionary *report, NSString *skill,
                                             NSString *_Nullable *_Nullable errorOut);
// The parsing half of that, for tests: adds the reply's moments under this skill, skipping repeats.
NSDictionary *_Nullable BoloAddSkillMoments(NSDictionary *report, NSString *skill, NSString *reply);
NSDictionary *_Nullable BoloCoachMeeting(BoloConfig *cfg, NSString *transcriptMarkdown, NSString *type,
                                         NSDictionary *_Nullable voice, NSString *_Nullable *_Nullable errorOut);

// Measured on this Mac from me.wav and others.wav (nothing is uploaded). nil when there's too little audio.
// {"me": {"speakingSec", "words", "wpm", "fastestTurnWpm", "pausesPerMin", "avgPauseSec", "pitchHz", "pitchRangeSt",
//         "loudnessDb", "loudnessRangeDb", "trailedTurns", "checkedTurns", "turns"},
//  "others": {"speakingSec", "words", "wpm"}, "rapport": {"youCutIn", "theyCutIn", "responseSec", "paceRatio"},
//  "source": "segments" | "paragraphs"}. Keys are left out when there wasn't enough speech to measure them.
// Speaking windows come from segments.json when present, otherwise from transcript.md paragraph times.
NSDictionary *_Nullable BoloVoiceMetrics(NSString *meetingDir);
NSString *BoloVoiceSummaryLine(NSDictionary *voice);
NSDictionary *_Nullable BoloParseCoachJSON(NSString *reply, NSString *type, NSDictionary *stats);
// Plain text version of a report, for copying.
NSString *BoloCoachMarkdown(NSDictionary *report);
// Profile across coached meetings (personal ones are skipped):
// {"meetings": n, "scores": {key: average}, "counts": {key: n}, "focus": [two weakest keys]}
NSDictionary *BoloCoachProfile(NSArray<NSDictionary *> *reports);

#pragma mark - Coaching path

// Coached meetings in a notes folder, oldest first: [{"dir", "date": NSDate, "type", "report"}].
NSArray<NSDictionary *> *BoloLoadCoachHistory(NSString *notesFolder);
// Replays the history to find where you are. Rules: a baseline of 3 coached meetings (webinars and personal calls
// don't count), then the two weakest skills become your focus; a focus skill graduates after 3 scored meetings in a
// row at 7 or above, and the next weakest takes its place.
// {"stage": "baseline" | "focus", "coached", "baselineNeeded",
//  "focus": [{"skill", "since", "days", "startScore", "scores", "latest", "streak", "needed"}],
//  "graduated": [{"skill", "on", "from", "to"}],
//  "week": {"meetings", "skills": [{"skill", "thisWeek", "thisWeekCount", "before"}]}, "graduateScore"}
NSDictionary *BoloAdvanceCoachPath(NSArray<NSDictionary *> *history, NSDate *now);
// Short cues shown before a meeting.
NSString *BoloSkillCue(NSString *skill);
NSString *BoloTypeCue(NSString *type);
// {"title", "lines": [type cue, one cue per focus skill], "lastTip": last "next_time" for this type}; nil for personal.
NSDictionary *_Nullable BoloCueCard(NSString *type, NSDictionary *path, NSArray<NSDictionary *> *history);

#pragma mark - Voice gym

// Guided warm-up, about 5 minutes: [{"name", "seconds", "how", "from" (whose exercise, or empty)}].
NSArray<NSDictionary *> *BoloGymWarmup(void);
// One practice rep for a skill: {"skill", "title", "how", "prompt", "limit" (seconds), "needsClaude", "source"}.
// Structure reps use questions other people asked in your recent meetings; assertive reps use your own hedged lines from
// coach reports. Both fall back to Bolo's examples. index picks a different prompt.
NSDictionary *BoloGymRep(NSString *skill, NSArray<NSDictionary *> *history, NSUInteger index);
// Targets checked on this Mac: [{"label", "value", "target", "met"}].
NSArray<NSDictionary *> *BoloGymTargets(NSString *skill, NSDictionary *_Nullable voice, NSString *transcript, double seconds, double limit);
// Claude's feedback on one rep (text only): {"score", "worked", "fix", "better"}.
NSDictionary *_Nullable BoloCoachRep(BoloConfig *cfg, NSDictionary *rep, NSString *transcript, NSString *_Nullable measured,
                                     NSString *_Nullable *_Nullable errorOut);
// gym.jsonl in Bolo's support folder (path nil) or a given file: {"date", "kind": "warmup" | "rep", "skill", ...}.
void BoloAppendGymLog(NSDictionary *entry, NSString *_Nullable path);
NSArray<NSDictionary *> *BoloLoadGymLog(NSString *_Nullable path);
// {"streak", "warmupToday", "warmupWeek": [7 bools, oldest first], "repsThisWeek", "reps": {skill: [entries]}}
NSDictionary *BoloGymProgress(NSArray<NSDictionary *> *log, NSDate *now);

#pragma mark - Gym paths and game

// The two independent paths: [{"id": "voice" | "career", "name", "blurb", "units": [{"id", "name", "lessons": [lesson]}]}].
// Each unit has 4 lessons and a checkpoint. A lesson: {"id", "title", "skill", "how", "prompts", "limit", "needsClaude",
// "transcribe", "targets": spec, "pass": {"minTargets": n} | {"minScore": n}, "checkpoint"}.
// The daily warm-up: the same seven exercises, with a weekday theme, rotating versions, a fresh line and
// counts that build through the week. Plus an optional bonus round and a tip card to collect.
NSArray<NSDictionary *> *BoloGymWarmupForDate(NSDate *date);
NSDictionary *BoloWarmupTheme(NSDate *date);        // {"id", "name", "line"}
NSString *BoloWarmupTwist(NSDate *date);
NSDictionary *BoloWarmupBonus(NSDate *date);        // {"title", "how"}
NSDictionary *BoloWarmupCard(NSDate *date, NSUInteger streak);   // {"title", "body"}
NSDictionary *BoloWarmupCollection(NSArray<NSDictionary *> *log); // {"collected", "total"}
NSArray<NSDictionary *> *BoloGymPaths(void);
// Which paths are open. state: {"recommended", "unlocked": [ids], "choice", "since": NSDate}. history as BoloLoadCoachHistory.
BOOL BoloMeetingCountsForUnlock(NSString *type);
NSDictionary *_Nullable BoloRecommendPath(NSArray<NSDictionary *> *history);
NSDictionary *BoloPathUnlocks(NSArray<NSDictionary *> *history, NSDictionary *state);
BOOL BoloPathIsOpen(NSDictionary *unlocks, NSString *pathId);
// {"dir", "title", "date", "skill", "score"?, "at"?, "said"?, "better"?, "why"?, "lessonId"?, "lessonTitle"?, "pathId"?, "pathName"?,
//  "onYourPath"?, "done"?} for the newest coached call of the last two days, or nil.
NSDictionary *_Nullable BoloCallSuggestion(NSArray<NSDictionary *> *history, NSString *_Nullable pathId, NSArray<NSString *> *openPaths,
                                           NSArray<NSDictionary *> *log, NSDate *now);
NSDictionary *_Nullable BoloGymLesson(NSString *lessonId);
// Demo clip for a drawing: title, channel, start/end seconds, local file path, YouTube url.
NSDictionary *_Nullable BoloDemoForFigure(NSString *_Nullable kind);
NSArray<NSString *> *_Nullable BoloLessonFigure(NSString *_Nullable lessonId);
NSDictionary *BoloLessonRep(NSDictionary *lesson, NSUInteger index);
NSArray<NSDictionary *> *BoloTargetsFromSpec(NSDictionary *spec, NSDictionary *_Nullable voice, NSString *transcript, double seconds, double limit);
BOOL BoloLessonPassed(NSDictionary *lesson, NSArray<NSDictionary *> *targets, NSDictionary *_Nullable feedback);
// XP: warm-up 10; rep 5 + 3 per target met (up to 10) + 10 for passing a lesson; coached meeting 15; quest 5; chest 15.
NSUInteger BoloGymEntryXP(NSDictionary *entry);
NSArray<NSDictionary *> *BoloGymQuestsForDay(NSDate *day, NSArray<NSString *> *focusSkills);
// Everything the gym shows: {"xpToday", "goal", "goalMet", "activeToday", "streak", "freezes", "frozenDays", "milestone",
//  "quests": [{"id", "title", "done", "progress"}], "chest", "weekXP", "usualWeekXP", "league", "leagueTier", "nextLeague",
//  "nextLeagueAt", "path": BoloGymPathState, "weekDays": 7 booleans for this week, Monday first}
NSDictionary *BoloGymGame(NSArray<NSDictionary *> *log, NSArray<NSDictionary *> *coachHistory, NSString *_Nullable pathId,
                          NSArray<NSString *> *focusSkills, NSUInteger dailyGoal, NSDate *now);
// {"id", "name", "units": [{"id", "name", "done", "nodes": [{"id", "title", "status": "done" | "current" | "locked", "checkpoint"}]}],
//  "current": lesson id, "done", "total"}
NSDictionary *BoloGymPathState(NSString *pathId, NSArray<NSDictionary *> *log);

// Meeting apps and browsers recognised from the bundle ID of a process that is using the microphone.
NSString *_Nullable BoloMeetingAppName(NSString *bundleId, BOOL *_Nullable isBrowser);


// Live version of the voice measurements, fed from the microphone during a rep.
@interface BoloLiveMeter : NSObject
- (void)appendSamples:(const float *)samples count:(NSUInteger)count;   // 16 kHz mono
// {"seconds", "levelDb", "activeNow", "currentRunSec", "longestRunSec", "loudnessRangeDb", "pitchRangeSt", "pitchHzNow",
//  "pauses", "pausesPerMin", "speakingSec", "fadingNowDb", "checkedEndings", "trailedEndings", "warming"}
- (NSDictionary *)snapshot;
@end
// One row per target in a lesson spec: {"key", "label", "hint", "value", "target", "state" (ok|low|high|wait|after), "frac", "tip"}.
NSArray<NSDictionary *> *BoloLiveTargets(NSDictionary *spec, NSDictionary *live);

NS_ASSUME_NONNULL_END
