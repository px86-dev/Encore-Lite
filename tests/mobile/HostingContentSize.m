// The view of a UIHostingConfiguration asks Auto Layout again when its content's size changed (Duolingo, issue 336).
// Build with shims/mobile/HostingContentSize.m and -DENCORE_TEST for Mac Catalyst, UIKit and Foundation. No window needed.
#import <UIKit/UIKit.h>
#include <stdio.h>

@interface TestUIHostingContentView : UIView
@property (nonatomic) CGSize content;
@property (nonatomic) int told;
@end
@implementation TestUIHostingContentView
- (CGSize)intrinsicContentSize { return self.content; }
- (void)invalidateIntrinsicContentSize { self.told++; [super invalidateIntrinsicContentSize]; }
@end
@interface TestOtherView : UIView
@property (nonatomic) CGSize content;
@property (nonatomic) int told;
@end
@implementation TestOtherView
- (CGSize)intrinsicContentSize { return self.content; }
- (void)invalidateIntrinsicContentSize { self.told++; [super invalidateIntrinsicContentSize]; }
@end

static int failures;
static void check(const char *what, BOOL right) { printf("%s %s\n", right ? "ok  " : "FAIL", what); failures += !right; }

static __kindof UIView *make(Class cls, UIView *parent, BOOL translates) {
    TestUIHostingContentView *view = (id)[[cls alloc] initWithFrame:CGRectMake(0, 0, 0, 64)];
    view.content = CGSizeMake(0, 64);
    [parent addSubview:view];
    view.translatesAutoresizingMaskIntoConstraints = translates;
    (void)view.intrinsicContentSize;                    // what Auto Layout does
    view.told = 0;
    return view;
}

int main(void) {
    @autoreleasepool {
        UIView *parent = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 295, 64)];
        TestUIHostingContentView *view = make(TestUIHostingContentView.class, parent, NO);
        [view layoutSubviews];
        check("the same size: nothing is said", view.told == 0);
        view.content = CGSizeMake(295, 68);
        [view layoutSubviews];
        check("a new size: Auto Layout is told", view.told == 1);
        (void)view.intrinsicContentSize;
        [view layoutSubviews];
        check("and only once", view.told == 1);

        view.told = 0;
        for (int i = 0; i < 400; i++) { view.content = CGSizeMake(i & 1 ? 100 : 200, 68); [view layoutSubviews]; }
        check("a size that never settles is not followed for ever", view.told > 0 && view.told <= 40);

        TestUIHostingContentView *framed = make(TestUIHostingContentView.class, parent, YES);
        framed.content = CGSizeMake(295, 68);
        [framed layoutSubviews];
        check("a view placed by its frame is left alone", framed.told == 0);

        UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
        TestUIHostingContentView *listed = make(TestUIHostingContentView.class, cell, NO);
        listed.content = CGSizeMake(295, 68);
        [listed layoutSubviews];
        check("the view of a cell is left to iOS", listed.told == 0);

        TestOtherView *other = make(TestOtherView.class, parent, NO);
        other.content = CGSizeMake(295, 68);
        [other layoutSubviews];
        check("other views are left alone", other.told == 0);
    }
    return failures != 0;
}
