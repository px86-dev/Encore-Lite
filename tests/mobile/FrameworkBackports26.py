#!/usr/bin/env python3
"""Compile the iOS 26 framework backports and check the names patched apps import.

Needs a Mac with Command Line Tools or Xcode (the same xcrun/clang/swiftc the build uses).
Run from anywhere:

    python3 tests/mobile/FrameworkBackports26.py

This catches two failures a full build might mask: a source that does not compile, and a
Swift declaration whose mangled name differs from the one an app imports.
"""
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
COMPAT = ROOT / "tweak/ios17/compat"
sys.path.insert(0, str(ROOT / "tweak/ios17"))
import mac_sdk  # noqa: E402


def run(*args):
    result = subprocess.run([str(a) for a in args], capture_output=True, text=True)
    if result.returncode:
        sys.stderr.write(result.stdout)
        sys.stderr.write(result.stderr)
        raise SystemExit("failed: %s" % " ".join(str(a) for a in args[:6]))
    return result.stdout


def symbols(path):
    return {line.strip() for line in run("nm", "-gjU", path).splitlines() if line.strip()}


def expect(name, got, wanted):
    missing = sorted(set(wanted) - got)
    if missing:
        sys.stderr.write("%s: missing exports:\n  %s\n" % (name, "\n  ".join(missing)))
        sys.exit(1)
    print("%s: %d expected symbols OK" % (name, len(wanted)))


def main():
    target = mac_sdk.target("17.0")
    with tempfile.TemporaryDirectory(prefix="encore-frameworks-") as tmp:
        tmp = Path(tmp)
        clang = ["clang", "-target", target, *mac_sdk.CLANG, "-O2", "-w", "-fobjc-arc", "-DENCORE_SYSTEM=17", "-c"]

        metrics = tmp / "FrameworkSymbols26.o"
        run(*clang, COMPAT / "FrameworkSymbols26.m", "-o", metrics)
        expect("FrameworkSymbols26.m", symbols(metrics), {
            "_WKWebsiteDataTypeScreenTime",
            "_os_security_config_get",
            "_CADynamicRangeAutomatic",
            "_CADynamicRangeStandard",
            "_CADynamicRangeConstrainedHigh",
            "_CADynamicRangeHigh",
        })

        background = tmp / "BackgroundContinued26.o"
        run(*clang, COMPAT / "BackgroundContinued26.m", "-o", background)
        expect("BackgroundContinued26.m", symbols(background), {
            "_OBJC_CLASS_$_BGContinuedProcessingTask",
            "_OBJC_METACLASS_$_BGContinuedProcessingTask",
            "_OBJC_CLASS_$_BGContinuedProcessingTaskRequest",
            "_OBJC_METACLASS_$_BGContinuedProcessingTaskRequest",
        })

        glass_uikit = tmp / "LiquidGlassUIKit26.o"
        run(*clang, COMPAT / "LiquidGlassUIKit26.m", "-o", glass_uikit)
        expect("LiquidGlassUIKit26.m", symbols(glass_uikit), {
            "_OBJC_CLASS_$_UIGlassEffect",
            "_OBJC_METACLASS_$_UIGlassEffect",
            "_OBJC_CLASS_$_UIGlassContainerEffect",
            "_OBJC_METACLASS_$_UIGlassContainerEffect",
            "_OBJC_CLASS_$_UIScrollEdgeEffect",
            "_OBJC_CLASS_$_UIScrollEdgeEffectStyle",
            "_OBJC_CLASS_$_UIScrollEdgeElementContainerInteraction",
            "_OBJC_CLASS_$_UITabAccessory",
        })

        transition_m = tmp / "SymbolTransition26_m.o"
        run(*clang, COMPAT / "SymbolTransition26.m", "-o", transition_m)
        expect("SymbolTransition26.m", symbols(transition_m), {
            "_OBJC_CLASS_$_UISymbolContentTransition",
            "_OBJC_METACLASS_$_UISymbolContentTransition",
        })

        swift = ["xcrun", "swiftc", *mac_sdk.SWIFT, "-target", target,
                 "-parse-as-library", "-enable-library-evolution", "-O", "-wmo", "-suppress-warnings",
                 "-Xfrontend", "-disable-availability-checking", "-Xfrontend", "-disable-autolink-frameworks",
                 "-Xfrontend", "-disable-cross-import-overlays"]

        transition_swift = tmp / "SymbolTransition26_swift.o"
        run(*swift, "-module-name", "EncoreSymbolTransition26", "-Xfrontend", "-module-abi-name",
            "-Xfrontend", "UIKit", "-import-objc-header", COMPAT / "SymbolTransition26.h",
            "-emit-object", COMPAT / "SymbolTransition26.swift", "-o", transition_swift)
        expect("SymbolTransition26.swift", symbols(transition_swift), {
            "_$sSo25UISymbolContentTransitionC5UIKitE_7optionsAB7Symbols0bC12SymbolEffect_AE0gH0p_AE0gH7OptionsVtcfC",
        })

        storekit = tmp / "StoreKit26.o"
        run(*swift, "-module-name", "EncoreStoreKit26", "-Xfrontend", "-module-abi-name",
            "-Xfrontend", "StoreKit", "-emit-object", COMPAT / "StoreKit26.swift", "-o", storekit)
        expect("StoreKit26.swift", symbols(storekit), {
            "_$s8StoreKit19InvalidRequestErrorVMn",
            "_$s8StoreKit19InvalidRequestErrorV4codes5Int64Vvg",
            "_$s8StoreKit19InvalidRequestErrorV7messageSSvg",
        })

        bundle = tmp / "Small26.o"
        run(*swift, "-module-name", "EncoreSmall26",
            "-emit-object", COMPAT / "Small26.swift", "-o", bundle)
        expect("Small26.swift", symbols(bundle), {
            "_$sSo8NSBundleC10FoundationE11__dsoHandleABSgSV_tcfC",
        })


if __name__ == "__main__":
    main()
