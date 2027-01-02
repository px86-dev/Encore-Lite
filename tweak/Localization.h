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
        NSString *system = ELSystemName();
        NSString *unsupported = [@" is not supported on " stringByAppendingString:system];
        NSString *noAdapt = [NSString stringWithFormat:@"Encore Lite 无法在 %@ 上适配 App", system];
        messages = @{
            @"iOS stopped it before it was finished, probably because memory was short": @"iOS 提前终止了任务，可能是因为内存不足",
            @"not enough free space": @"可用存储空间不足",
            @"the check did not finish": @"检查未完成",
            @"its program could not be rewritten": @"无法改写 App 主程序",
            @"cannot write the record": @"无法保存适配记录",
            @"cannot write the list": @"无法保存 App 列表",
            @"unknown error": @"未知错误",
            @"nobody is signed in to the App Store": @"尚未登录 App Store",
            @"iOS has no sign-in for the App Store account: sign out of the App Store and in again": @"iOS 中没有该 App Store 账户的登录信息：请在 App Store 中退出登录，然后重新登录",
            @"iOS does not say which extensions it knows": @"无法获取 iOS 支持的扩展类型",
            @"this version of iOS is not supported": @"Encore Lite 不支持当前 iOS 版本",
            [@"patch" stringByAppendingString:unsupported]: noAdapt,
            [@"patching" stringByAppendingString:unsupported]: noAdapt,
            [@"settle" stringByAppendingString:unsupported]: noAdapt,
            [@"anyway" stringByAppendingString:unsupported]: noAdapt,
            [@"update" stringByAppendingString:unsupported]: [NSString stringWithFormat:@"Encore Lite 无法在 %@ 上更新适配方案", system],
            [@"exporting" stringByAppendingString:unsupported]: [NSString stringWithFormat:@"Encore Lite 无法在 %@ 上导出 IPA", system],
            // Reasons from encore-decrypt.
            @"the app was downloaded with another Apple ID": @"下载此 App 时使用了其他 Apple ID",
            @"Apple did not authorize this device for the Apple ID": @"Apple 未授权本机使用此 Apple ID",
            @"this network refuses Apple's download server; try another one, or turn the VPN off or on": @"当前网络无法连接到 Apple 下载服务器。请切换网络后重试，也可尝试开启或关闭 VPN",
            @"a download did not finish; check the connection and try again": @"下载未完成，请检查网络连接后重试",
            @"iOS stopped it, probably because memory was short": @"iOS 终止了任务，可能是因为内存不足",
        };
        prefixes = @{
            @"decryption failed (": @"解密失败（",
            @"encore-patch ended unexpectedly (": @"encore-patch 意外退出（",
            @"cannot copy the app: ": @"无法复制 App：",
            @"cannot remove the mark: ": @"无法移除标记：",
            @"cannot read ": @"无法读取 ",
            @"cannot write ": @"无法写入 ",
            @"cannot create ": @"无法创建 ",
            @"cannot keep ": @"无法保存 ",
            @"cannot sign ": @"签名失败：",
            @"missing ": @"缺少 ",
            @"no App Store files kept for ": @"未保留以下 App 的原始文件：",
        };
        suffixes = @{
            @" is still encrypted": @"尚未解密",
            @" is not one that Encore Lite patches": @"不在 Encore Lite 的适配范围内",
            @" cannot be read": @"无法读取",
            @" is not installed": @"尚未安装",
            @" is not patched": @"尚未适配",
            @" is patched already": @"已适配",
            @" does not run without a patch": @"需要适配才能运行",
            @" is not as the App Store delivered it": @"与 App Store 原版不符",
            @" disappeared": @"已不存在",
            [NSString stringWithFormat:@" supports %@ already", system]: [NSString stringWithFormat:@"已支持 %@", system],
            @" has no libraries of Encore Lite in it": @"未包含 Encore Lite 兼容库",
            @" was reinstalled or updated since; nothing to restore": @"已重新安装或更新，没有可恢复的原始文件",
            @" was only signed again, and does not open without that": @"仅经过重新签名，恢复原版后将无法打开",
            @" still needs them, patch it first": @"仍需使用这些文件。请先完成适配",
            @" exports nothing": @"未导出任何符号",
            [@" is encrypted; decryption is not supported on " stringByAppendingString:system]:
                [NSString stringWithFormat:@"已加密，Encore Lite 无法在 %@ 上解密", system],
        };
    });
    if (messages[reason]) return messages[reason];
    NSString *decrypt = @"decryption failed (";
    NSRange why = [reason rangeOfString:@"): "];
    if ([reason hasPrefix:decrypt] && why.length && why.location >= decrypt.length) {
        NSString *said = [reason substringFromIndex:NSMaxRange(why)];
        NSString *code = [reason substringWithRange:NSMakeRange(decrypt.length, why.location - decrypt.length)];
        return [NSString stringWithFormat:@"解密失败（%@）：%@", code, messages[said] ?: said];
    }
    NSString *head = @"the kept copy of ", *tail = @" is missing";
    if ([reason hasPrefix:head] && [reason hasSuffix:tail] && reason.length > head.length + tail.length) {
        NSString *file = [reason substringWithRange:NSMakeRange(head.length, reason.length - head.length - tail.length)];
        return [NSString stringWithFormat:@"找不到“%@”的备份", file];
    }
    head = @"the App Store files of ";
    tail = @" were deleted: get it from the App Store again";
    if ([reason hasPrefix:head] && [reason hasSuffix:tail] && reason.length > head.length + tail.length) {
        NSString *app = [reason substringWithRange:NSMakeRange(head.length, reason.length - head.length - tail.length)];
        return [NSString stringWithFormat:@"“%@”的原始文件已删除，请从 App Store 重新下载", app];
    }
    for (NSString *prefix in prefixes) {
        if (![reason hasPrefix:prefix]) continue;
        NSString *detail = [reason substringFromIndex:prefix.length];
        if ([prefix hasSuffix:@"("] && [detail hasSuffix:@")"])
            detail = [[detail substringToIndex:detail.length - 1] stringByAppendingString:@"）"];
        return [prefixes[prefix] stringByAppendingString:detail];
    }
    for (NSString *suffix in suffixes) {
        if (![reason hasSuffix:suffix]) continue;
        NSString *name = [reason substringToIndex:reason.length - suffix.length];
        return [NSString stringWithFormat:@"“%@”%@", name, suffixes[suffix]];
    }
    return reason;
}
