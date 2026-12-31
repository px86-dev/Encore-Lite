// iOS 14's PHPickerViewController Objective-C class for the isolated iOS 13.1
// build. The picker's behavior is in PhotosPickerCompat.swift; this supplies the
// ObjC class symbol, a nib-less allocator, and the Swift overlay initializer.
#import <UIKit/UIKit.h>

@interface PHPickerViewController : UIViewController
@end

@implementation PHPickerViewController
@end

void *encore_photos_picker_alloc(void) {
    PHPickerViewController *controller = [[PHPickerViewController alloc] initWithNibName:nil bundle:nil];
    return (__bridge_retained void *)controller;
}

extern void *encore_photos_picker_create_config(const void *configuration);

__attribute__((swiftcall, visibility("default"), used))
void *encore_photos_picker_init(const void *configuration)
    __asm__("_$sSo22PHPickerViewControllerC8PhotosUIE13configurationAbC0A13ConfigurationV_tcfC");

__attribute__((swiftcall))
void *encore_photos_picker_init(const void *configuration) {
    return encore_photos_picker_create_config(configuration);
}
