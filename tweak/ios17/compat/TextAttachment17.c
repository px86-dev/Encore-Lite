// +[NSAttributedString attributedStringWithAttachment:attributes:] was added in iOS 18. On iOS 17.0 the generic
// selector-gap forwarder answers it with nil; OpenAIXPlat (ChatGPT 1.2026.342, Valdi's text engine) passes that nil to
// -appendAttributedString:, and Foundation throws NSInvalidArgumentException during layout. Install the real
// implementation from shims/uikit/Traits.h: it calls the iOS 17 attributedStringWithAttachment: and adds the
// caller's attributes to the canonical attachment run. The iOS 16 app library installs the whole trait set through
// shims/uikit/EncoreUIKit16.m; on iOS 17 only this missing constructor is needed.
#include "../../../shims/uikit/Traits.h"

// Exported only so the build checks can see that this object is in the library; apps have no reason to call it.
__attribute__((constructor, visibility("default"), used)) void encore_install_text_attachment(void) {
    install_text_attachment();
}
