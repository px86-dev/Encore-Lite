#import <Foundation/Foundation.h>
#include <unistd.h>
#import "System.h"

// The control app owns the .strings tables. SpringBoard, the App Store and
// encore-patch have different main bundles, so their messages travel with them.
#define EL(key) NSLocalizedString(key, nil)

static inline BOOL ELUsesChinese(void) {
    static BOOL chinese;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSArray *languages = NSLocale.preferredLanguages;
#if !TARGET_OS_OSX
        // launchd runs encore-patch as root. Notifications are for the mobile user.
        if (geteuid() == 0) {
            id mobile = CFBridgingRelease(CFPreferencesCopyValue(CFSTR("AppleLanguages"), kCFPreferencesAnyApplication,
                                                                CFSTR("mobile"), kCFPreferencesAnyHost));
            if ([mobile isKindOfClass:NSArray.class] && [mobile count]) languages = mobile;
        }
#endif
        chinese = [[NSBundle preferredLocalizationsFromArray:@[@"en", @"zh-Hans"] forPreferences:languages].firstObject isEqual:@"zh-Hans"];
    });
    return chinese;
}

static inline NSString *ELText(NSString *english, NSString *chinese) {
    return ELUsesChinese() ? chinese : english;
}

// State files and logs keep the original diagnostic. Translate known messages
// only at display time and preserve unknown details from the OS or other tools.
static inline NSString *ELReason(NSString *reason) {
    if (![reason isKindOfClass:NSString.class] || !reason.length || !ELUsesChinese()) return reason;
    static NSDictionary<NSString *, NSString *> *messages, *prefixes, *suffixes;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        messages = @{
            @"iOS stopped it before it was finished, probably because memory was short": @"iOS 提前终止了任务，可能是内存不足",
            @"not enough free space": @"可用存储空间不足",
            @"the check did not finish": @"检查未完成",
            @"its program could not be rewritten": @"无法改写主程序",
            @"cannot write the record": @"无法写入记录",
            @"unknown error": @"未知错误",
            @"nobody is signed in to the App Store": @"App Store 尚未登录",
            // What encore-decrypt says (reason in encore-decrypt.go), after "decryption failed (1): ".
            @"the app was downloaded with another Apple ID": @"此 App 是用其他 Apple ID 下载的",
            @"Apple did not authorize this device for the Apple ID": @"Apple 未授权此设备使用该 Apple ID",
            @"this network refuses Apple's download server; try another one, or turn the VPN off or on": @"当前网络无法访问 Apple 下载服务器，请更换网络，或者关闭或打开 VPN 后重试",
            @"a download did not finish; check the connection and try again": @"下载未完成，请检查网络连接后重试",
            @"iOS stopped it, probably because memory was short": @"iOS 提前终止了任务，可能是内存不足",
        };
        prefixes = @{
            @"decryption failed (": @"解密失败 (",
            @"encore-patch ended unexpectedly (": @"encore-patch 意外退出 (",
            @"cannot copy the app: ": @"无法复制 App，",
            @"cannot remove the mark: ": @"无法移除标记，",
            @"cannot read ": @"无法读取 ",
            @"cannot write ": @"无法写入 ",
            @"cannot create ": @"无法创建 ",
            @"cannot keep ": @"无法备份 ",
            @"cannot sign ": @"无法签名 ",
            @"missing ": @"缺少 ",
            @"TrollStore did not install it (": @"TrollStore 未能安装 (",
            @"no App Store files kept for ": @"未保留以下 App 的原始文件：",
        };
        suffixes = @{
            @" is still encrypted": @" 仍处于加密状态",
            @" is not one that Encore Lite patches": @" 不是 Encore Lite 会打补丁的 App",
            @" cannot be read": @" 无法读取",
            @" is not installed": @" 尚未安装",
            @" is not patched": @" 尚未打补丁",
            @" is patched already": @" 已打过补丁",
            @" is not as the App Store delivered it": @" 与 App Store 原版不符",
            @" disappeared": @" 已不存在",
            [NSString stringWithFormat:@" supports %@ already", ELSystemName()]: [NSString stringWithFormat:@" 已支持 %@", ELSystemName()],
            @" has no libraries of Encore Lite in it": @" 未包含 Encore Lite 兼容库",
            @" was reinstalled or updated since; nothing to restore": @" 已重新安装或更新，无法恢复",
            @" was only signed again, and does not open without that": @" 仅重新签名过，恢复后将无法打开",
            @" still needs them, patch it first": @" 仍需使用这些文件，请先打补丁",
        };
    });
    if (messages[reason]) return messages[reason];
    NSRange why = [reason rangeOfString:@"): "];
    if ([reason hasPrefix:@"decryption failed ("] && why.length) {
        NSString *said = [reason substringFromIndex:NSMaxRange(why)];
        return [NSString stringWithFormat:@"%@%@)：%@", prefixes[@"decryption failed ("], [reason substringWithRange:NSMakeRange(19, why.location - 19)], messages[said] ?: said];
    }
    for (NSString *prefix in prefixes)
        if ([reason hasPrefix:prefix]) return [prefixes[prefix] stringByAppendingString:[reason substringFromIndex:prefix.length]];
    for (NSString *suffix in suffixes)
        if ([reason hasSuffix:suffix]) return [[reason substringToIndex:reason.length - suffix.length] stringByAppendingString:suffixes[suffix]];
    return reason;
}
