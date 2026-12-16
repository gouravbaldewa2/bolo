// The Bolo window (dictation history and transforms) and the floating bar.
#import <Cocoa/Cocoa.h>

NS_ASSUME_NONNULL_BEGIN

// "Hide Bolo when sharing your screen": every Bolo window is created through BoloCapturePrivacy so the setting
// also covers windows made after it was switched on.
extern BOOL BoloHideFromCapture;
void BoloCapturePrivacy(NSWindow *w);
void BoloApplyCapturePrivacy(void);

// What the window and bar ask the app to do.
@protocol BoloHubActions <NSObject>
- (NSArray<NSDictionary *> *)hubHistoryRows;          // newest first, from BoloLoadHistory
- (NSArray<NSDictionary *> *)hubTransforms;
- (nullable NSString *)hubTransformKeyLabel;           // e.g. "⌥ Right"; nil when the hotkey can't combine with digits
- (NSString *)hubHotkeyName;
- (void)hubCopyText:(NSString *)text;
- (void)hubRunTransformAtIndex:(NSUInteger)index;
- (void)hubToggleHandsFree;
- (void)hubOpenWindow;
- (void)hubOpenSettings;
// models
- (void)hubSetModel:(NSString *)model forTransformAtIndex:(NSUInteger)index;
- (NSString *)hubSummaryModel;
- (void)hubSetSummaryModel:(NSString *)model;
// notetaker
- (NSDictionary *)hubNotesState;            // {@"running": @BOOL, @"title": NSString, @"start": NSDate}
- (void)hubStartNotes;
- (void)hubStartRoomNotes;    // a call on the phone, on speaker beside the Mac
- (void)hubStopNotes;
- (NSString *)hubNotesFolder;
- (BOOL)hubMeetingDetection;
- (void)hubSetMeetingDetection:(BOOL)on;
// dictionary and learning
- (NSDictionary<NSString *, NSString *> *)hubCorrections;
- (NSArray<NSString *> *)hubDictionaryWords;
- (void)hubRemoveCorrection:(NSString *)from;
- (BOOL)hubLearnEdits;
- (void)hubSetLearnEdits:(BOOL)on;
// floating bar position: edge is "bottom", "left" or "right"; position runs 0 to 1 along it
- (NSString *)hubBarEdge;
- (double)hubBarPosition;
- (void)hubSetBarEdge:(NSString *)edge position:(double)position;
// Granola-style notes and asking across meetings (both run in the background, completion on the main thread)
- (void)hubRegenerateSummaryInDir:(NSString *)dir completion:(void (^)(NSString *_Nullable error))done;
- (void)hubAsk:(NSString *)question meetings:(NSArray<NSDictionary *> *)meetings
    completion:(void (^)(NSDictionary *_Nullable result, NSString *_Nullable error))done;
// "Organise into folders": meetings are the unfiled ones ({"dir", "title", "date"}); returns [{"dir", "title", "folder"}] to review.
- (void)hubOrganiseMeetings:(NSArray<NSDictionary *> *)meetings folders:(NSArray<NSString *> *)folders
                 completion:(void (^)(NSArray<NSDictionary *> *_Nullable plan, NSString *_Nullable error))done;
// coach
- (NSString *)hubCoachModel;
- (void)hubSetCoachModel:(NSString *)model;
- (void)hubCoachMeetingInDir:(NSString *)dir completion:(void (^)(NSString *_Nullable error))done;
// More rewrites for one scorecard skill, added to that meeting's coach.json.
- (void)hubWriteRecapInDir:(NSString *)dir fresh:(BOOL)fresh completion:(void (^)(NSDictionary *_Nullable recap, NSString *_Nullable error))done;
- (void)hubFindMomentsForSkill:(NSString *)skill inDir:(NSString *)dir completion:(void (^)(NSString *_Nullable error))done;
// voice gym: one practice rep recorded from the microphone, then transcribed, measured and (if the rep needs it) coached
- (nullable NSString *)hubStartRep;                      // error message, or nil when recording started
- (nullable NSDictionary *)hubLiveRepSnapshot;           // BoloLiveMeter readings while a rep records
- (void)hubCancelRep;
- (void)hubFinishRep:(NSDictionary *)rep completion:(void (^)(NSDictionary *_Nullable result, NSString *_Nullable error))done;
- (void)hubLogWarmup;
- (void)hubPlaySound:(NSString *)name;
// {"path": "voice" | "career" | "", "goal": XP, "reminder": BOOL, "time": "HH:mm"}
- (NSDictionary *)hubGymSettings;
- (void)hubSetGymPath:(NSString *)path;
- (void)hubLogBonus;                              // the warm-up's bonus round, +5 XP
- (NSDictionary *)hubPathUnlocks;                 // BoloPathUnlocks, with new unlocks saved
- (void)hubChooseUnlock:(NSString *)pathId;       // start the five-meeting count towards this path
- (void)hubSetGymReminder:(BOOL)on time:(NSString *)time;
// In-app settings. Keys: hotkey, language, goal, reminder, time, coachModel, summaryModel,
// detect, learn, autoCoach, screenContext, sounds, floatingBar. Each change is saved and applied at once.
- (NSDictionary *)hubSettings;
// Deleting: a dictation is removed from history for good; a meeting's folder goes to the Bin. Returns an error or nil.
- (nullable NSString *)hubDeleteDictationAt:(NSDate *)time text:(NSString *)text;
- (nullable NSString *)hubTrashMeetingInDir:(NSString *)dir;
- (void)hubTranscribeMeetingInDir:(NSString *)dir;   // recordings saved but never turned into notes
- (void)hubSetSetting:(NSString *)key value:(id)value;
// Guided setup. Facts is BoloSetupFacts (slow: call it off the main thread). Speech-ready is quick: whisper and the model are there.
- (NSDictionary *)hubSetupFacts;
- (BOOL)hubSpeechReady;
- (void)hubTestAIEngine:(void (^)(NSString *_Nullable error))done;
@end

// The window's look, shared so the pill and the cue cards over other apps match it.
NSFont *BoloDisplayFont(CGFloat size);
NSFont *BoloSansFont(CGFloat size, NSFontWeight weight);
NSColor *BoloDynamic(NSColor *light, NSColor *dark);
NSColor *BoloAccent(CGFloat alpha);   // coral by day, lime at night
NSColor *BoloOnAccent(void);
NSColor *BoloInk(void);
NSColor *BoloMuted(void);
NSColor *BoloCardFill(void);
NSColor *BoloCardEdge(void);
NSColor *BoloTrack(void);

// Shown at the top of the screen while meeting notes are recording.
@interface NotesChip : NSObject
- (void)showTitle:(NSString *)title start:(NSDate *)start onStop:(void (^)(void))onStop;
- (void)hide;
@end

// First-run setup: your name, role and language, then the four macOS permissions with live ticks.
// editing:YES opens just the details, from Settings.
@interface SetupWindow : NSObject
+ (void)showWithActions:(id<BoloHubActions>)actions editing:(BOOL)editing;
+ (NSView *)previewWithActions:(id<BoloHubActions>)actions step:(NSInteger)step;
@end
BOOL BoloPermissionGranted(NSString *name);

@interface HubWindow : NSObject
- (instancetype)initWithActions:(id<BoloHubActions>)actions;
- (void)show;
- (void)reloadIfVisible;
- (void)showMeetingInDir:(NSString *)dir;                  // opens the Notetaker page on that meeting
- (void)showGym;
- (NSView *)coachPreviewMeeting:(NSInteger)index;          // Coach page on one meeting, built without showing
- (NSView *)gymPreviewWithResult:(nullable NSDictionary *)result rep:(nullable NSDictionary *)rep warmupStep:(NSInteger)step;
- (NSView *)gymPreviewLesson:(NSString *)lessonId result:(nullable NSDictionary *)result;
- (NSView *)settingsPreview;                                 // You page scrolled to Settings, as the gear opens it
- (NSView *)gymPreviewTab:(NSInteger)tab;                   // Voice gym on Today, Path or Free practice
- (NSView *)contentViewForPreviewOnPage:(NSInteger)page;   // builds without showing
- (NSView *)notetakerPreviewTab:(NSInteger)tab question:(nullable NSString *)q answer:(nullable NSDictionary *)a;
@end

@interface FloatingBar : NSObject
@property (nonatomic) BOOL busy;   // dictating: the mic button becomes a stop button
@property (nonatomic) BOOL inMeeting;   // taking meeting notes: Join meeting becomes a stop button
- (instancetype)initWithActions:(id<BoloHubActions>)actions;
- (void)show;
- (void)hide;
- (void)reload;
- (NSView *)viewForPreviewExpanded:(BOOL)expanded;          // builds without showing
- (NSView *)viewForPreviewUprightHover:(NSUInteger)index;
- (NSView *)viewForPreviewLive:(BOOL)expanded;              // a meeting being recorded   // side-edge bar with one button's label out
@end

// The gym's exercise line drawings laid out in a grid, for preview renders.
NSView *BoloFigureSheet(void);

NS_ASSUME_NONNULL_END
