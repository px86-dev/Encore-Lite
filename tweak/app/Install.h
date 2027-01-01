// Installs an IPA, downloaded or chosen by the user, and waits until encore-patch has made the app ready to open.
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
// What is in an IPA: "id", "name", "version" and "minimum", with "item", its number on the App Store, and "installed", the version of the
// app that it would replace, where there are any. nil, and why in `error`, if it cannot be installed. Reads a few hundred kilobytes of the file.
NSDictionary<NSString *, NSString *> *_Nullable EncoreReadIPA(NSString *ipa, NSString *_Nullable *_Nonnull error);
// `itemID` and `name` are the app's on the App Store, which recognizes installed apps by them. `state` is encore-patch's folder.
// The blocks are called on the main thread; `error` is nil when the app can be opened. The IPA is deleted either way.
// `chosen`: the user picked this file, so the choice of downloads does not matter, and it ends when iOS has installed the app, before it is patched.
void EncoreInstallIPA(NSString *ipa, NSString *_Nullable itemID, NSString *_Nullable name, BOOL chosen, NSString *state,
                      void (^progress)(NSString *message), void (^completion)(NSString *_Nullable error));
// Deletes an app with its data. Returns why it could not, or nil. Takes a few seconds: not for the main thread.
NSString *_Nullable EncoreUninstall(NSString *identifier);

// In EncoreLite.m. Leaves a request for encore-patch, and returns why it could not, or nil. And where one of encore-patch's files is.
NSString *_Nullable EncoreAsk(NSString *identifier, NSString *action);
NSString *EncoreStateFile(NSString *name);
NS_ASSUME_NONNULL_END
