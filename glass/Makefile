# A tweak of its own, not part of EncoreUIKit16: it needs nothing from the compatibility library, so it builds without the iOS 16 dyld
# shared cache, on any Mac or Linux with Theos. The jailbreak's loader puts it into every app; it does nothing in an app whose Info.plist
# says nothing about Liquid Glass.
TARGET := iphone:clang:15.6:15.0
ARCHS := arm64
THEOS_PACKAGE_SCHEME := rootless

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = EncoreGlass16
EncoreGlass16_FILES = GlassEngine.m
EncoreGlass16_CFLAGS = -fobjc-arc
# ld64.lld adds no version of its own, and the third argument must equal the second (15.0), or the adhoc signature it writes is invalid.
EncoreGlass16_LDFLAGS = -Wl,-platform_version,ios,15.0,15.0

include $(THEOS_MAKE_PATH)/tweak.mk

after-install::
	install.exec "killall -9 SpringBoard"
