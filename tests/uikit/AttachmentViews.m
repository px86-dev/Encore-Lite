// Standalone iOS 15 UIKit check. Use the two containers that olderTextEngine gives a read-only text view.
/*
xcrun --sdk iphoneos clang -target arm64-apple-ios15.0 -fobjc-arc -fblocks tests/uikit/AttachmentViews.m \
    -framework UIKit -framework Foundation -framework CoreGraphics -o /tmp/AttachmentViews
*/
#import "../../shims/older15/uikit/AttachmentViews15.h"

static int failures;
#define CHECK(condition) do { if (!(condition)) { printf("FAIL line %d: %s\n", __LINE__, #condition); failures++; } } while (0)

@interface TestAttachmentProvider : NSTextAttachmentViewProvider
@property(nonatomic) NSUInteger loads;
@end

@implementation TestAttachmentProvider
- (void)loadView {
    self.loads++;
    self.view = [UIView new];
    self.view.backgroundColor = UIColor.blueColor;
}
@end

@interface TestAttachment : NSTextAttachment
@property(nonatomic) NSUInteger requests;
@property(nonatomic, weak) TestAttachmentProvider *provider;
@end

@implementation TestAttachment
- (BOOL)usesTextAttachmentView { return NO; }   // the subclass supplies its own provider without registering a file type
- (NSTextAttachmentViewProvider *)viewProviderForParentView:(UIView *)parent location:(id<NSTextLocation>)location
                                             textContainer:(NSTextContainer *)container {
    self.requests++;
    TestAttachmentProvider *provider = [[TestAttachmentProvider alloc] initWithTextAttachment:self parentView:parent
                                                                          textLayoutManager:container.textLayoutManager location:location];
    self.provider = provider;
    return provider;
}
@end

static TestAttachment *sample(void) {
    TestAttachment *item = [[TestAttachment alloc] initWithData:nil ofType:nil];
    item.bounds = CGRectMake(0, 0, 100, 42);
    item.allowsTextAttachmentView = YES;
    return item;
}

static char managerKey;
static NSTextLayoutManager *managerForView(UITextView *view) {
    return objc_getAssociatedObject(view, &managerKey);
}

static void layout(UITextView *view) {
    [view setNeedsLayout];
    [view layoutIfNeeded];
}

static void checkAttachments(UIWindow *window) {
    NSTextContentStorage *content = [NSTextContentStorage new];
    NSTextLayoutManager *manager = [NSTextLayoutManager new];
    [content addTextLayoutManager:manager];
    CGSize size = CGSizeMake(300, 160);
    manager.textContainer = [[NSTextContainer alloc] initWithSize:size];
    if (!content.textStorage) content.textStorage = [NSTextStorage new];

    NSTextContainer *container = [[NSTextContainer alloc] initWithSize:size];
    container.lineFragmentPadding = 0;
    NSLayoutManager *legacy = [NSLayoutManager new];
    [legacy addTextContainer:container];
    [content.textStorage addLayoutManager:legacy];
    UITextView *view = [[UITextView alloc] initWithFrame:(CGRect){CGPointZero, size} textContainer:container];
    view.editable = NO;
    view.textContainerInset = UIEdgeInsetsMake(8, 7, 0, 0);
    [window addSubview:view];
    TestAttachment *a = sample(), *b = sample();
    view.attributedText = [NSAttributedString attributedStringWithAttachment:a];
    layout(view);
    CHECK(view.textStorage == content.textStorage);
    CHECK(a.requests == 0);

    IMP originalScrollLayout = class_getMethodImplementation(UIScrollView.class, @selector(layoutSubviews));
    installAttachmentViews15(managerForView);
    IMP installed = class_getMethodImplementation(UITextView.class, @selector(layoutSubviews));
    installAttachmentViews15(managerForView);
    CHECK(installed == class_getMethodImplementation(UITextView.class, @selector(layoutSubviews)));
    CHECK(originalScrollLayout == class_getMethodImplementation(UIScrollView.class, @selector(layoutSubviews)));
    objc_setAssociatedObject(view, &managerKey, manager, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    layout(view);
    UIView *first = a.provider.view;
    CHECK(first && first.superview == view);
    CHECK(a.requests == 1 && a.provider.loads == 1);
    CHECK(CGRectEqualToRect(first.frame, CGRectMake(7, 8, 100, 42)));
    CHECK([view hitTest:CGPointMake(60, 26) withEvent:nil] == first);
    layout(view);
    CHECK(a.requests == 1 && a.provider.view == first);
    view.textContainerInset = UIEdgeInsetsMake(12, 11, 0, 0);
    layout(view);
    CHECK(CGRectEqualToRect(first.frame, CGRectMake(11, 12, 100, 42)));

    NSMutableAttributedString *pair = [[NSAttributedString attributedStringWithAttachment:a] mutableCopy];
    [pair appendAttributedString:[[NSAttributedString alloc] initWithString:@"\n"]];
    [pair appendAttributedString:[NSAttributedString attributedStringWithAttachment:b]];
    view.attributedText = pair;
    layout(view);
    UIView *second = b.provider.view;
    CHECK(first.superview == view && second.superview == view && first != second);
    CHECK(CGRectGetMinY(second.frame) >= CGRectGetMaxY(first.frame));
    CHECK([content offsetFromLocation:content.documentRange.location toLocation:b.provider.location] == 2);
    view.attributedText = [NSAttributedString attributedStringWithAttachment:b];
    layout(view);
    CHECK(first.superview == nil && second.superview == nil);
    CHECK(b.provider.view.superview == view && b.requests == 2);
    UIView *moved = b.provider.view;
    view.text = @"plain";
    layout(view);
    CHECK(moved.superview == nil);
    CHECK(a.provider == nil && b.provider == nil);

    TestAttachment *disabled = sample();
    disabled.allowsTextAttachmentView = NO;
    view.attributedText = [NSAttributedString attributedStringWithAttachment:disabled];
    layout(view);
    CHECK(disabled.requests == 0);
    TestAttachment *bitmap = sample();
    bitmap.image = [UIImage systemImageNamed:@"star"];
    view.attributedText = [NSAttributedString attributedStringWithAttachment:bitmap];
    layout(view);
    CHECK(bitmap.image && bitmap.requests == 0);
    TestAttachment *editor = sample();
    view.editable = YES;
    view.attributedText = [NSAttributedString attributedStringWithAttachment:editor];
    layout(view);
    CHECK(editor.requests == 0);

    [view removeFromSuperview];
}

int main(void) {
    @autoreleasepool {
        if (NSProcessInfo.processInfo.operatingSystemVersion.majorVersion != 15) return 77;
        UIWindow *window = [[UIWindow alloc] initWithFrame:CGRectMake(0, 0, 320, 480)];
        checkAttachments(window);
        printf("Attachment views: %d failures\n", failures);
        return failures != 0;
    }
}
