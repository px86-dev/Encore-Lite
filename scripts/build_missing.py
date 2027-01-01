#!/usr/bin/env python3
"""Compile shims/missing: the functions apps call without checking that iOS 16 lacks (scripts/crash_risk.py).

compile_objects(work, modern) returns the objects for EncoreApps16, or for EncoreModern16 (modern=True), which
takes only what is not written against iOS 16's SwiftUI. build_local_compat.py and build_modern_compat.py link them.
"""
import os
import re
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import compat_symbols
from apple_platform import target_platform

ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / 'shims/missing'
# Conformances iOS 16's own types gained later: the stand-in in borrowed/Borrowed.swift that has one, the protocol, and how Apple
# mangles the type and the conformance.
BORROWED = [
    ('EncorePicture', 'Transferable', '7SwiftUI5ImageV', '16CoreTransferable0E0AA'),        # iOS 15 only
    ('EncoreDate', 'Strideable', '10Foundation4DateV', 'SxAA'),                           # these too
    ('EncoreAttributes', 'Hashable', '10Foundation18AttributeContainerV', 'SHAA'),
    ('EncoreTime', 'Hashable', 'So6CMTimea', 'SH9CoreMedia'),
    ('EncoreTimeRange', 'Hashable', 'So11CMTimeRangea', 'SH9CoreMedia'),
    ('EncoreFloatFormat', 'RegexComponent', '10Foundation24FloatingPointFormatStyleVyx', 'G17_StringProcessing14RegexComponentAA'),
    ('EncoreUUID', 'Comparable', '10Foundation4UUIDV', 'SLAA'),
    ('EncoreAnimation', 'Hashable', '7SwiftUI9AnimationV', 'SHAA'),
    ('EncoreStreamContinuation', 'Equatable', 'ScS12ContinuationVyx_', 'GSQs'),
    ('EncoreStreamContinuation', 'Hashable', 'ScS12ContinuationVyx_', 'GSHs'),
    ('EncoreKeyEquivalent', 'Equatable', '7SwiftUI13KeyEquivalentV', 'SQAA'),
    ('EncoreKeyEquivalent', 'Hashable', '7SwiftUI13KeyEquivalentV', 'SHAA'),
    ('EncoreKeyboardMode', 'Equatable', '7SwiftUI27ScrollDismissesKeyboardModeV', 'SQAA'),
    ('EncoreKeyboardMode', 'Hashable', '7SwiftUI27ScrollDismissesKeyboardModeV', 'SHAA'),
    ('EncoreButtonShape', 'Shape', '7SwiftUI17ButtonBorderShapeV', 'AA0E0AA'),
    ('EncoreButtonShape', 'Animatable', '7SwiftUI17ButtonBorderShapeV', 'AA10AnimatableAA'),
    ('EncoreButtonShape', 'View', '7SwiftUI17ButtonBorderShapeV', 'AA4ViewAA'),
    ('EncoreButtonShape', 'InsettableShape', '7SwiftUI17ButtonBorderShapeV', 'AA010InsettableE0AA'),
    ('EncoreRenderer', 'Observable', '7SwiftUI13ImageRendererCyx', 'G11Observation10ObservableAA'),
    ('EncoreCalendarIdentifier', 'CustomDebugStringConvertible', '10Foundation8CalendarV10IdentifierO', 's28CustomDebugStringConvertibleAA'),
    ('EncoreCollation', 'CustomDebugStringConvertible', '10Foundation6LocaleV9CollationV', 's28CustomDebugStringConvertibleAA'),
    ('EncoreCurrency', 'CustomDebugStringConvertible', '10Foundation6LocaleV8CurrencyV', 's28CustomDebugStringConvertibleAA'),
    ('EncoreLanguage', 'CustomDebugStringConvertible', '10Foundation6LocaleV12LanguageCodeV', 's28CustomDebugStringConvertibleAA'),
    ('EncoreMeasurement', 'CustomDebugStringConvertible', '10Foundation6LocaleV17MeasurementSystemV', 's28CustomDebugStringConvertibleAA'),
    ('EncoreNumbering', 'CustomDebugStringConvertible', '10Foundation6LocaleV15NumberingSystemV', 's28CustomDebugStringConvertibleAA'),
    ('EncoreRegion', 'CustomDebugStringConvertible', '10Foundation6LocaleV6RegionV', 's28CustomDebugStringConvertibleAA'),
    ('EncoreScript', 'CustomDebugStringConvertible', '10Foundation6LocaleV6ScriptV', 's28CustomDebugStringConvertibleAA'),
    ('EncoreSubdivision', 'CustomDebugStringConvertible', '10Foundation6LocaleV11SubdivisionV', 's28CustomDebugStringConvertibleAA'),
    ('EncoreVariant', 'CustomDebugStringConvertible', '10Foundation6LocaleV7VariantV', 's28CustomDebugStringConvertibleAA'),
    ('EncoreUnitCurve', 'Hashable', '7SwiftUI9UnitCurveV', 'SHAA'),
    ('EncoreBound', 'Identifiable', '7SwiftUI8BindableVyx', 'Gs12IdentifiableAAsAERzl'),
    ('EncoreStringIndex', 'CustomDebugStringConvertible', 'SS5IndexV', 's28CustomDebugStringConvertibles'),
]


def compile_objects(work, modern=False, ios15=False):
    work = Path(work) / 'missing'
    work.mkdir(exist_ok=True)
    sdk = subprocess.check_output(['xcrun', '--show-sdk-path'], text=True).strip()
    ios = sdk + '/System/iOSSupport'
    swift = ['xcrun', 'swiftc', '-sdk', sdk, '-O', '-whole-module-optimization', '-enable-library-evolution',
             '-parse-as-library', '-target-cpu', 'apple-a9', '-Xfrontend', '-disable-autolink-framework', '-Xfrontend', 'ActivityKit']
    if ios15:
        swift += ['-D', 'ENCORE_IOS15']
    cat = ['-target', 'arm64-apple-ios16.0-macabi', '-F', ios + '/System/Library/Frameworks', '-I', ios + '/usr/include',
           '-Xfrontend', '-disable-autolink-framework', '-Xfrontend', 'AppKit']
    desk = ['-target', 'arm64-apple-macosx13.0']
    clang = ['xcrun', 'clang', '-isysroot', sdk, '-mcpu=apple-a9', '-O2', '-Wno-deprecated-declarations',
             '-Wno-unguarded-availability-new', '-Wno-nullability-completeness']
    ccat = clang + ['-target', 'arm64-apple-ios16.0-macabi', '-iframework', ios + '/System/Library/Frameworks']
    cdesk = clang + ['-target', 'arm64-apple-macosx14.0']
    objects, pending = [], []
    compilers = ThreadPoolExecutor(5)

    def run(args):
        subprocess.run([str(a) for a in args], cwd=work, check=True)

    def compiled(args, name, catalyst):
        """Compile in the background; settle() waits for these objects."""
        def job():
            run(args)
            if catalyst:
                target_platform(work / name)
            if name in compat_symbols.SYSTEM_NAMES:
                compat_symbols.keep_system_names(work / name)
        objects.append(work / name)
        pending.append(compilers.submit(job))

    def settle():
        while pending:
            pending.pop().result()

    def done(name, catalyst):
        path = work / name
        if catalyst:
            target_platform(path)
        objects.append(path)

    def c(source, flags=ccat, catalyst=True, arc=False, name=None):
        name = name or Path(source).stem + '.o'
        extra = ['-fobjc-arc', '-fblocks'] if arc or str(source).endswith('.m') else []
        compiled(flags + extra + ['-c', SRC / source, '-o', name], name, catalyst)

    def sw(module, sources, name, abi=None, flags=cat, extra=()):
        compiled(swift + flags + list(extra) + ['-I', work, '-module-name', module]
                 + (['-Xfrontend', '-module-abi-name', '-Xfrontend', abi] if abi else [])
                 + ['-emit-object', *[SRC / s for s in sources], '-o', name], name, flags is cat)

    def module(name, source, abi, flags=cat, header=None):
        run(swift + flags + ['-module-name', name, '-Xfrontend', '-module-abi-name', '-Xfrontend', abi]
            + (['-import-objc-header', str(SRC / header)] if header else [])
            + ['-emit-module', '-emit-module-path', name + '.swiftmodule', str(source)])

    def borrow(source, name):
        """Conformances written for a stand-in, given to the type it stands for: see BORROWED."""
        def job():
            run(swift + cat + noauto + checks_off + ['-module-name', 'EncoreBorrowed', '-emit-assembly', SRC / source, '-o', name + '.s'])
            text, pointers = (work / (name + '.s')).read_text(), {}
            labels = re.findall(r'^(_\$s\w+Mc):$', text, re.M)
            demangled = subprocess.run(['xcrun', 'swift-demangle'], input='\n'.join(labels), capture_output=True, text=True, check=True).stdout
            records = {}
            for label, line in zip(labels, demangled.splitlines()):
                found = re.match(r'protocol conformance descriptor for (?:<\w+ .*?> )?EncoreBorrowed\.(\w+)(?:<\w+>)? : \w+\.(\w+) in ', line)
                if found:
                    records[found.groups()] = label
            active = [e for e in BORROWED if e[0] not in (('EncoreRenderer', 'EncoreKeyboardMode') if ios15 else ('EncorePicture', 'EncoreDate', 'EncoreAttributes', 'EncoreFloatFormat', 'EncoreTime', 'EncoreTimeRange'))]
            for stand_in, protocol, kind, conforms in active:
                ours, real = records[stand_in, protocol], '_$s' + kind + conforms + 'Mc'
                pointer = pointers.setdefault('_$s' + re.sub(r'([CV])yx_?$', r'\1', kind) + 'Mn', 'l_borrowed_%d' % len(pointers))
                before, record = text.split('\n%s:\n' % ours)
                protocol_line, type_line, table, flags, rest = record.split('\n', 4)
                assert 'Mn-' in type_line and flags.startswith('\t.long\t'), (type_line, flags)
                # The type is now named through a pointer to a descriptor in another library, which is kind 1 of a reference.
                flags = '\t.long\t%d' % (int(flags.split()[1]) & ~0x38 | 1 << 3)
                text = '\n'.join((before, ours + ':', protocol_line, '\t.long\t%s-%s-4' % (pointer, ours), table, flags, rest))
                text = re.sub(re.escape(ours) + r'(?![\w$])', lambda _: real, text)
            text += '\n\t.section\t__DATA,__const\n\t.p2align\t3\n' + ''.join('%s:\n\t.quad\t%s\n' % (l, k) for k, l in pointers.items())
            (work / (name + '.s')).write_text(text)
            run(['clang', '-target', 'arm64-apple-ios16.0-macabi', '-c', name + '.s', '-o', name + '.o'])
            target_platform(work / (name + '.o'))
        objects.append(work / (name + '.o'))
        pending.append(compilers.submit(job))

    noauto = ['-Xfrontend', '-disable-autolink-frameworks']
    checks_off = ['-Xfrontend', '-disable-availability-checking']

    # ---- runtime ------------------------------------------------------------------------------------------------
    if ios15:
        c('../older15/runtime/ObjCRetainThunks.s', clang + desk, False, name='objc-retain-thunks.o')
    for source, mod, abi in (('CodableInt128', 'EncoreCodable128', 'Swift'), ('ExecutorDefaults', 'EncoreExecutors', 'Swift'),
                             ('StdlibInternals', 'EncoreStdlibInternals', None), ('CurrencyNotation', 'EncoreCurrency', None)):
        sw(mod, ['runtime/%s.swift' % source], source + '.o', abi, extra=noauto + checks_off)
    sw('EncoreVDSP', ['runtime/VDSPStatistics.swift'], 'VDSPStatistics.o', extra=checks_off)
    sw('EncoreTaskExecutors', ['runtime/TaskExecutors.swift'], 'TaskExecutors.o', 'Swift', desk,
       extra=checks_off + ['-Xfrontend', '-enable-builtin-module', '-suppress-warnings'])
    # The protocol under the name it has in Apple's _Concurrency module.
    ours, apple = '_$ss12TaskExecutorP', '_$sSch'
    names = {ours[:-1] + 'Mp': apple + 'Mp', ours + 'ScFTb': apple + 'ScFTb', ours + 'sE09asUnownedaB0s0daB0VyF': apple + 'sE21asUnownedTaskExecutors0bcD0VyF',
             ours + '09asUnownedaB0s0daB0VyFTq': apple + '21asUnownedTaskExecutors0bcD0VyFTq',
             **{ours + '7enqueueyy%sFTq' % job: apple + '7enqueueyy%sFTq' % named for job, named in (
                 ('ScJ', 'ScJ'), ('s3JobVn', 's3JobVn'), ('s0B3JobVn', 's11ExecutorJobVn'))}}
    if not modern:
        settle()
        listing = ''.join('%s %s\n' % pair for pair in names.items())
        (work / 'task-executor-aliases').write_text(listing)
        run(['ld', '-r', '-arch', 'arm64', '-alias_list', 'task-executor-aliases', 'TaskExecutors.o', '-o', 'TaskExecutorsNamed.o'])
        objects[objects.index(work / 'TaskExecutors.o')] = work / 'TaskExecutorsNamed.o'
    sw('EncoreMainActorStart', ['runtime/StartOnMainActor.swift'], 'StartOnMainActorEntry.o',
       extra=noauto + checks_off + ['-Xfrontend', '-enable-builtin-module'])
    for source in ('Descriptors.s', 'ExecutorWitness.c', 'DeinitOnExecutor.c', 'StartOnMainActor.c', 'SymbolTransitions.m'):
        c('runtime/' + source, cdesk, False)
    run(swift + cat + noauto + checks_off + ['-module-name', 'CoreGraphics', '-Xfrontend', '-import-underlying-module',
                                             '-emit-object', SRC / 'runtime/CGSizeHashable.swift', '-o', 'CGSize.all.o'])
    target_platform(work / 'CGSize.all.o')
    run(['ld', '-r', '-arch', 'arm64', *(a for t in ('6CGSize', '7CGPoint', '6CGRect', '8CGVector') if t == '6CGSize' or not modern
                                         for a in ('-exported_symbol', '_$sSo%sVSH12CoreGraphicsMc' % t)), 'CGSize.all.o', '-o', 'CGSize.o'])
    objects.append(work / 'CGSize.o')
    if not modern:      # the newer stack already carries these from its own runtime objects
        c('runtime/PreviewLayout.c', cdesk, False)
        proto = ROOT / 'scripts/modern/swiftrt/proto'
        rt = ROOT / 'build/modern/swiftrt/swift-6.4.2'
        cxx = ['clang++', '-std=c++17', '-O2', '-fno-exceptions', '-fno-rtti', '-target', 'arm64-apple-macosx14.0',
               '-mcpu=apple-a9', '-isysroot', sdk, '-I', proto / 'gen', '-I', rt / 'include', '-I', rt / 'stdlib/public/SwiftShims',
               '-I', rt / 'stdlib/public/runtime', '-I', rt / 'stdlib/include', '-DSWIFT_RUNTIME_STDLIB_INTERNAL',
               '-DSWIFT_TARGET_LIBRARY_NAME=swiftRuntimeCore', '-D__SWIFT_CURRENT_DYLIB=swiftCore', '-DNDEBUG',
               '-fvisibility=hidden', '-ffile-prefix-map=%s/=' % ROOT, '-c']     # the demangler's messages name its files
        # The type-name decoder of EncoreModern16 (see build_proto.py). iOS 16 goes through
        # frameworks/AppIntentsLookup.c; iOS 15 has no AppIntents framework, so export the
        # decoder under the hook's own name directly and let it override compat.c's weak stub.
        private = ['-DSWIFT_INLINE_NAMESPACE=__encore', '-fvisibility-inlines-hidden']
        private.append('-DENCORE_IOS15' if ios15 else '-Dencore_resolve_type_name=encore_decode_type_name')
        if os.environ.get('ENCORE_CHECK_CONFORMANCES'):     # a test build, linked with something that writes differences down
            private.append('-DENCORE_CHECK_CONFORMANCES')
        support, demangling = rt / 'stdlib/public/LLVMSupport', rt / 'lib/Demangling'
        decoder = [proto / 'lookup.cpp', proto / 'conformances.cpp', support / 'SmallVector.cpp', support / 'ErrorHandling.cpp',
                   *(demangling / (n + '.cpp') for n in ('Demangler', 'ManglingUtils', 'Punycode', 'Remangler', 'OldRemangler',
                                                         'NodeDumper', 'NodePrinter', 'DemanglingErrorHandling', 'CrashReporter'))]
        parts = ['lookup_%s.part' % source.stem for source in decoder]
        with ThreadPoolExecutor(4) as pool:
            jobs = [pool.submit(run, [*cxx, *(['-DENCORE_IOS15'] if ios15 else []), SRC / 'runtime/VariadicGenerics.cpp', '-o', 'VariadicGenerics.o']),
                    pool.submit(run, [*cxx, SRC / 'runtime/ClassNames.cpp', '-o', 'ClassNames.o']),
                    pool.submit(run, [*cxx, SRC / 'runtime/ToChars.cpp', '-o', 'ToChars.o']),
                    *(pool.submit(run, [*cxx, *private, source, '-o', part]) for source, part in zip(decoder, parts))]
            for job in jobs:
                job.result()
        decoder_symbol = '_encore_resolve_type_name' if ios15 else '_encore_decode_type_name'
        run(['ld', '-r', '-arch', 'arm64', '-exported_symbol', decoder_symbol, '-exported_symbol', '_encore_opaque_argument',
             *parts, '-o', 'TypeNameDecoder.o'])
        objects += [work / 'VariadicGenerics.o', work / 'ClassNames.o', work / 'ToChars.o', work / 'TypeNameDecoder.o']
        # RangeSet (iOS 18): Apple's sources with build_proto.py's one patch, as EncoreModern16 has them.
        for name in ('RangeSet', 'RangeSetRanges', 'DiscontiguousSlice'):
            text = (rt / 'stdlib/public/core' / (name + '.swift')).read_text()
            (work / (name + '.swift')).write_text(text.replace('subranges.ranges.enumerated().reversed()',
                                                               'Array(subranges.ranges.enumerated()).reversed()'))
        run(['xcrun', 'swiftc', '-target', 'arm64-apple-macosx27.0', '-target-cpu', 'apple-a9', '-sdk', sdk, '-parse-as-library',
             '-module-name', 'EncoreRangeSet', '-module-abi-name', 'Swift', '-O', '-wmo', '-enable-library-evolution',
             '-enable-builtin-module', '-suppress-warnings',
             *(f for v in ('6.0', '6.1', '6.2', '6.3', '6.4') for f in ('-Xfrontend', '-define-availability', '-Xfrontend',
                                                                        'SwiftStdlib %s:macOS 13.0, iOS 16.0' % v)),
             '-emit-object', proto / 'StdlibInternals.swift', 'RangeSet.swift', 'RangeSetRanges.swift',
             'DiscontiguousSlice.swift', SRC / 'runtime/RangeSetOperations.swift', '-o', 'RangeSet.o'])
        objects.append(work / 'RangeSet.o')

    # ---- UIKit and friends --------------------------------------------------------------------------------------
    for source in ('Constants', 'Traits', 'UIKitClasses', 'AVClasses', 'ServiceClasses'):
        c('uikit/%s.m' % source)
    c('uikit/Aliases.s', clang + desk, False, name='uikit-aliases.o')
    module('EncoreTraitStub', SRC / 'uikit/stub/TraitStub.swift', 'UIKit', desk, 'uikit/UIKitSeam.h')
    run(swift + desk + ['-I', work, '-module-name', 'UIKitSeam', '-Xfrontend', '-module-abi-name', '-Xfrontend', 'UIKit',
                        '-import-objc-header', SRC / 'uikit/UIKitSeam.h', '-emit-object', SRC / 'uikit/UIKitSwift.swift', '-o', 'UIKitSwift.o'])
    done('UIKitSwift.o', False)
    sw('EncoreUIKitOverlay', ['uikit/UIKitOverlay.swift'], 'UIKitOverlay.o')
    if not modern:
        sw('EncoreUIKitMore', ['uikit/%s.swift' % n for n in ('EmptyStates', 'ImageEffects', 'UIKitMore')], 'uikit-more.o', 'UIKit',
           extra=checks_off + ['-Xfrontend', '-disable-autolink-framework', '-Xfrontend', 'AppKit'])
        c('uikit/EmptyStates.m')
    sw('EncoreStoreKitAdditions', ['uikit/StoreKitAdditions.swift'], 'StoreKitAdditions.o')
    sw('AccessibilityNotificationSeam', ['uikit/AccessibilityNotifications.swift'], 'AccessibilityNotifications.o', 'Accessibility', desk)
    sw('AccessibilityAttributeSeam', ['uikit/AccessibilityAttributes.swift'], 'AccessibilityAttributes.o', 'Accessibility', desk)
    module('NetworkStub', ROOT / 'shims/modern/stubs/Network/Stub.swift', 'Network')
    sw('NetworkSeam', ['uikit/NetworkPathSequence.swift'], 'NetworkPathSequence.o', 'Network')
    sw('EncoreNetworkQuality', ['uikit/NetworkQuality.swift'], 'NetworkQuality.o', 'Network')
    for source, mod, abi in (('PassKit', 'PassKitSeam', 'PassKit'), ('Photos', 'PhotosSeam', 'Photos')):
        sw(mod, ['uikit/%sAdditions.swift' % source], source + 'Additions.o', abi, desk,
           ('-import-objc-header', str(SRC / ('uikit/%sSeam.h' % source))))

    # ---- SwiftUI ------------------------------------------------------------------------------------------------
    if modern:          # only what is written against the ported SwiftUI
        for source, mod, abi in (('StoreKitActions', 'EncoreStoreKitPorted', '_StoreKit_SwiftUI'),
                                 ('ContactAccess', 'EncoreContactsPorted', 'ContactsUI'),
                                 ('TranslationTask', 'EncoreTranslationPorted', '_Translation_SwiftUI')):
            sw(mod, ['swiftui/ported/%s.swift' % source], source + '.o', abi)
    else:
        # The generated names of an app's pictures: a type whose name the SDK keeps to itself.
        module('EncoreDTS', ROOT / 'shims/resources/dts.swift', 'DeveloperToolsSupport')
        swiftui_sources = ['Keyframes', 'Animators', 'Scrolling', 'Shaders', 'ShaderEffects', 'Styles',
                           'TextLayout', 'Modifiers', 'SymbolEffects', 'Tabs', 'CustomAnimations', 'SmallTypes', 'Unavailable', 'Mesh', 'MeshMath17', 'InsertionEnd', 'Rest', 'Conformances', 'Paths', 'SmallValues', 'Transactions', 'TimeText', 'MoreValues', 'MoreAPI', 'Later', 'AnimatorModifiers',
                           'GestureRepresentable', 'SpatialEvents']
        if ios15:
            swiftui_sources += ['../../older15/missing/' + n for n in ('Ios16', 'Ios15ToolbarBridge', 'Ios15OverlayPreference', 'Ios15GeometryAction', 'Ios15Presentation')]
        sw('EncoreSwiftUIMissing', ['swiftui/%s.swift' % n for n in swiftui_sources], 'swiftui.o', 'SwiftUI')
        if ios15:
            # What SwiftUI itself got with iOS 16, in a module of its own: layouts, navigation, sheets, text.
            older15 = ROOT / 'shims/older15/swiftui'
            module('EncoreSwiftUI15', older15 / 'stub/SwiftUI15.swift', 'SwiftUI')
            sw('EncoreSwiftUI16', sorted(older15.glob('*.swift')), 'swiftui16.o', 'SwiftUI', extra=checks_off + ['-suppress-warnings'])
            c(older15 / 'LayoutEngine.c', cdesk, False)
            c('../older15/runtime/TrivialProperty.s', clang + desk, False)
            c('../older15/runtime/UnknownCase.s', clang + desk, False)
            c('../older15/runtime/MachO15.c', cdesk, False)
            c('../older15/runtime/Unique.c', cdesk, False)
            c('../older15/runtime/SettledValue.c', cdesk, False)
            c('../older15/runtime/StrictTables.c', cdesk, False)
            c('../older15/runtime/CodingKeys15.c', cdesk, False)
            c('../older15/runtime/TaskMemory15.c', cdesk, False)
            c('../older15/runtime/CastNote.c', cdesk, False)
            c('../older15/photos/Avif15.m', ccat + ['-I', str(ROOT / 'build/avif/out/include')])        # linked in build_local_compat.py
            c('../older15/frameworks/PathShapes15.c', cdesk, False)
            for source in ('EditMenu15.m', 'Classes15.m', 'Methods15.m'):
                c('../older15/uikit/' + source)
            module('EncoreStoreValue', ROOT / 'shims/older15/frameworks/stub/StoreValue.swift', 'StoreKit')
            for source, abi in (('StoreKit15', 'StoreKit'), ('StoreValue15', 'StoreKit'), ('Hashing15', 'CoreMedia'), ('AVFoundation15', 'AVFoundation'), ('FileTypes15', 'UniformTypeIdentifiers'), ('Compression15', 'Compression'), ('UIKit15', 'UIKit'), ('Paths15', 'CoreGraphics'), ('FamilyFilter', None)):
                sw('Encore' + source, ['../older15/frameworks/%s.swift' % source], 'older15-%s.o' % source, abi, extra=checks_off + noauto + ['-suppress-warnings', '-enable-experimental-feature', 'ModuleSelector'])
            for name, source, abi in (('EncoreLock15', 'runtime/Lock16.swift', 'os'), ('EncoreTransferable15', 'transferable/Transferable15.swift', 'CoreTransferable'),
                                      ('EncorePhotos15', 'photos/PhotosPicker15.swift', '_PhotosUI_SwiftUI')):
                sw(name, [older15.parent / source], name + '.o', abi, extra=checks_off + ['-suppress-warnings', '-Xfrontend', '-disable-cross-import-overlays'])
        if ios15:
            # _ConditionalContent's iOS 16 ToolbarContent conformance is absent on iOS 15. Compile a stand-in with the
            # same frozen layout, rename its conformance descriptor to SwiftUI's name (with a pointer to SwiftUI's
            # generic type descriptor), and keep the rest of the stand-in under this module's own symbols.
            def conditional_conformance():
                asm = 'ios16-conditional.s'
                run(swift + cat + ['-module-name', 'EncoreIos16Toolbar', '-emit-assembly',
                                   SRC / '../older15/missing/Ios15ToolbarBridge.swift', SRC / '../older15/missing/Ios16Conditional.swift', '-o', asm])
                text = (work / asm).read_text()
                labels = re.findall(r'^(_\$s\w+Mc):$', text, re.M)
                demangled = subprocess.run(['xcrun', 'swift-demangle'], input='\n'.join(labels),
                                           capture_output=True, text=True, check=True).stdout
                pointers = {}
                for stand_in, protocol, real, kind in (
                        ('EncoreToolbarConditional', 'ToolbarContent', '_$s7SwiftUI19_ConditionalContentVyxq_GAA07ToolbarD0A2aERzAaER_rlMc', '_$s7SwiftUI19_ConditionalContentVMn'),
                        ('EncoreToolbarConditional', 'CustomizableToolbarContent', '_$s7SwiftUI19_ConditionalContentVyxq_GAA019CustomizableToolbarD0A2aERzAaER_rlMc', '_$s7SwiftUI19_ConditionalContentVMn'),
                        ('EncoreCommandsConditional', 'Commands', '_$s7SwiftUI19_ConditionalContentVyxq_GAA8CommandsA2aERzAaER_rlMc', '_$s7SwiftUI19_ConditionalContentVMn'),
                        ('EncoreCommandsOptional', 'Commands', '_$sxSg7SwiftUI8CommandsA2bCRzlMc', '_$sSqMn'),
                        ('EncoreToolbarOptional', 'ToolbarContent', '_$sxSg7SwiftUI14ToolbarContentA2bCRzlMc', '_$sSqMn'),
                        ('EncoreToolbarOptional', 'CustomizableToolbarContent', '_$sxSg7SwiftUI26CustomizableToolbarContentA2bCRzlMc', '_$sSqMn')):
                    ours = next((label for label, line in zip(labels, demangled.splitlines())
                                 if 'protocol conformance descriptor' in line and stand_in in line and 'SwiftUI.%s in ' % protocol in line), None)
                    assert ours, 'missing conformance of %s to %s' % (stand_in, protocol)
                    before, record = text.split('\n%s:\n' % ours)
                    protocol_line, type_line, table, flags, rest = record.split('\n', 4)
                    assert type_line.startswith('\t.long\t') and flags.startswith('\t.long\t'), (type_line, flags)
                    pointer = pointers.setdefault(kind, 'l_encore_toolbar_type_%d' % len(pointers))
                    type_line = '\t.long\t%s-%s-4' % (pointer, ours)
                    flags = '\t.long\t%d' % ((int(flags.split()[1]) & ~0x38) | (1 << 3))
                    text = '\n'.join((before, ours + ':', protocol_line, type_line, table, flags, rest))
                    text = re.sub(re.escape(ours) + r'(?![\w$])', lambda _: real, text)
                text += '\n\t.section\t__DATA,__const\n\t.p2align\t3\n' + ''.join('%s:\n\t.quad\t%s\n' % (l, k) for k, l in pointers.items())
                (work / asm).write_text(text)
                run(['clang', '-target', 'arm64-apple-ios16.0-macabi', '-c', asm, '-o', 'ios16-conditional.o'])
                target_platform(work / 'ios16-conditional.o')
            objects.append(work / 'ios16-conditional.o')
            pending.append(compilers.submit(conditional_conformance))
        if not modern:
            # iOS 26, most of it written for iOS 17 first: glass, corners, and the analysis of speech.
            compat = ROOT / 'tweak/ios17/compat'
            sw('EncoreGlass', [compat / 'Glass17.swift', compat / 'Text26.swift', 'swiftui/Corners26.swift'], 'glass.o', 'SwiftUI', extra=checks_off + noauto + ['-suppress-warnings', '-enable-experimental-feature', 'ModuleSelector'])
            sw('EncoreTextDirection', [compat / 'TextDirection17.swift'], 'text-direction.o', 'SwiftUI', extra=checks_off + noauto + ['-suppress-warnings', '-enable-experimental-feature', 'ModuleSelector'])
            sw('EncoreLineHeight', [compat / 'LineHeight26.swift'], 'line-height.o', 'CoreText', extra=checks_off + noauto + ['-suppress-warnings', '-enable-experimental-feature', 'ModuleSelector'])
            for name, source, abi in (('EncoreRoles26', 'swiftui/Roles26.swift', None), ('EncoreCorners', 'uikit/Corners26.swift', 'UIKit'),
                                      ('EncoreSpeech', 'frameworks/Speech26.swift', 'Speech'), ('EncoreIntents26', 'frameworks/Intents26.swift', 'AppIntents'),
                                      ('EncoreSwift26', compat / 'Swift26.swift', 'Swift'), ('EncoreStoreKit26', compat / 'StoreKit26.swift', 'StoreKit'), ('EncoreSmall26', compat / 'Small26.swift', None)):
                sw(name, [source], name + '.o', abi, extra=checks_off + noauto + ['-suppress-warnings', '-Xfrontend', '-disable-cross-import-overlays'])
            c(compat / 'System26.m')
            def enumerated():
                # The SDK has these conformances itself, which leaves no room for others: they are taken out of a copy of its interface, as
                # tweak/ios17/build_compat.py does.
                plain = ROOT / 'build/swift-plain'
                home = plain / 'Swift.swiftmodule'
                home.mkdir(parents=True, exist_ok=True)
                source = Path(sdk) / 'usr/lib/swift/Swift.swiftmodule/arm64e-apple-ios-macabi.swiftinterface'
                text, times = re.subn(r'(?m)^extension Swift(?:\.|::)EnumeratedSequence(?: : Swift(?:\.|::)(?:Bidirectional|RandomAccess)?Collection|\.(?:Swift::)?Index)\b[^\n]*\{(?:\n(?!\}).*)*\n\}$', '', source.read_text())
                if times < 4:
                    raise ValueError('The SDK has no enumerated collections')
                if not (home / source.name).exists() or (home / source.name).read_text() != text:
                    (home / source.name).write_text(text)
                run(swift + cat + noauto + checks_off + ['-suppress-warnings', '-I', plain, '-module-cache-path', plain / 'cache',
                    '-Xfrontend', '-disable-implicit-concurrency-module-import', '-Xfrontend', '-disable-implicit-string-processing-module-import',
                    '-module-name', 'EncoreEnumerated', '-Xfrontend', '-module-abi-name', '-Xfrontend', 'Swift',
                    '-emit-object', compat / 'Enumerated26.swift', '-o', 'Enumerated26.o'])
                target_platform(work / 'Enumerated26.o')
            objects.append(work / 'Enumerated26.o')
            pending.append(compilers.submit(enumerated))
        if not ios15:
            sw('EncoreIntentControls', ['swiftui/IntentControls.swift'], 'intent-controls.o', '_AppIntents_SwiftUI')
        sw('EncoreWidgetKitMissing', ['swiftui/Controls.swift'], 'widgetkit.o', 'WidgetKit')
        sw('EncoreAnimatableValues', ['swiftui/AnimatableValues.swift'], 'AnimatableValues.o', 'SwiftUI', extra=checks_off)
        sw('EncoreMapKitMissing', ['swiftui/MapKitContent.swift'], 'mapkit.o', '_MapKit_SwiftUI', extra=checks_off)
        overlay_off = ['-Xfrontend', '-disable-cross-import-overlays']
        storeui_sources = ['swiftui/StoreKitSubscriptions.swift', *('storeui/%s.swift' % n for n in ('Tasks', 'Products', 'Subscriptions', 'StoreContent'))]
        if ios15:
            storeui_sources.append('storeui/RequestReview.swift')
        sw('EncoreStoreUI', storeui_sources, 'storekit.o', '_StoreKit_SwiftUI', extra=checks_off + overlay_off)
        names = [('Dispatch', 'Dispatch'), ('CoreML', 'CoreML'), ('VisionKit', 'VisionKit'), ('CoreTransferable', 'CoreTransferable'), ('Codable', 'Swift'),
                 ('WebKitProxies', 'WebKit'), ('Accessibility', 'Accessibility'), ('PassKitLater', 'PassKit'), ('ToolPicker', 'PencilKit'),
                 ('FileTypes', 'UniformTypeIdentifiers'), ('ShazamKit', 'ShazamKit'), ('Contacts', 'Contacts'), ('HealthAccess', 'HealthKitUI')]
        if ios15:
            names = [e for e in names if e[0] != 'CoreTransferable']
        for name, abi in names:
            sw('Encore' + name, ['small/%s.swift' % name], 'small-%s.o' % name, abi, extra=checks_off + noauto + overlay_off)
        sw('EncoreDirections', ['small/Directions.swift'], 'small-Directions.o', 'SwiftUI', desk)
        c('small/ToolPicker.m')
        for name, abi in (('ContactAccess', 'ContactsUI'), ('TranslationTask', '_Translation_SwiftUI')):
            sw('Encore' + name, ['swiftui/ported/%s.swift' % name], 'small-%s.o' % name, abi, extra=checks_off + noauto + overlay_off)
        sw('EncorePasskeys', ['frameworks/Passkeys.swift'], 'Passkeys.o', 'AuthenticationServices', extra=checks_off + noauto + overlay_off)
        sw('EncoreProxies', ['frameworks/Proxies.swift'], 'Proxies.o', 'Network', extra=checks_off + noauto)
        c('frameworks/Smaller.c', cdesk, False)
        c('frameworks/CxxExceptions.c', cdesk, False)
        c('runtime/SmallEntries.s', clang + desk, False)
        sw('EncoreLockFlags', ['runtime/LockFlags.swift'], 'LockFlags.o', 'os', extra=checks_off + noauto)
        c('runtime/TaskEntries.c', cdesk, False)
        sw('EncoreAsyncNext', ['runtime/AsyncNext.swift'], 'AsyncNext.o', None, desk, extra=checks_off)
        sw('EncoreSpan', ['runtime/Span26.swift'], 'Span26.o', 'Swift', extra=checks_off + noauto + ['-enable-experimental-feature', 'LifetimeDependence'])
        sw('EncoreStringSpan', ['runtime/StringSpan.swift'], 'StringSpanBytes.o', None, extra=checks_off + noauto)
        c('runtime/StringSpan.c', cdesk, False)
        sw('EncoreObservations', ['observation/Observations.swift'], 'Observations.o', 'Observation', extra=checks_off + noauto)
        sw('EncoreConcurrencyMore', ['runtime/ConcurrencyMore.swift', 'runtime/JobPriority.swift'], 'ConcurrencyMore.o', 'Swift', desk,
           extra=checks_off + ['-Xfrontend', '-enable-builtin-module'])
        def numbers():
            sources = [SRC / 'runtime/Int128' / n for n in ('Int128.swift', 'UInt128.swift', 'Support.swift')]
            define = [a for v in ('6.0', '6.2', '6.4') for a in ('-Xfrontend', '-define-availability', '-Xfrontend', 'SwiftStdlib %s:macOS 13.0' % v)]
            run(['-Onone' if a == '-O' else a for a in swift] + desk + define + checks_off + ['-suppress-warnings', '-enable-builtin-module', '-module-name', 'EncoreInt128',
                '-Xfrontend', '-module-abi-name', '-Xfrontend', 'Swift', '-emit-object', *sources, '-o', 'Int128.o'])
        objects.append(work / 'Int128.o')
        pending.append(compilers.submit(numbers))
        if ios15:
            def duration():
                run(['-Onone' if a == '-O' else a for a in swift] + desk + checks_off
                    + ['-suppress-warnings', '-module-name', 'EncoreDuration',
                       '-Xfrontend', '-module-abi-name', '-Xfrontend', 'Swift',
                       '-emit-object', ROOT / 'shims/older15/runtime/Duration16.swift',
                       ROOT / 'shims/older15/runtime/Clock16.swift', '-o', 'Duration.o'])
            objects.append(work / 'Duration.o')
            pending.append(compilers.submit(duration))
            def coding_keys():
                run(['-Onone' if a == '-O' else a for a in swift] + desk + checks_off + noauto
                    + ['-suppress-warnings', '-enable-experimental-feature', 'ModuleSelector', '-module-name', 'EncoreCodingKeys15',
                       '-Xfrontend', '-module-abi-name', '-Xfrontend', 'Swift',
                       '-emit-object', ROOT / 'shims/older15/runtime/CodingKeys15.swift', '-o', 'CodingKeys15-swift.o'])
            objects.append(work / 'CodingKeys15-swift.o')
            pending.append(compilers.submit(coding_keys))
            # Regular expressions, and the recognition of characters and words: Apple's own sources.
            import ios15_swift
            objects += ios15_swift.objects()
        # The frameworks that this iOS does not have at all: every type is there, and does nothing.
        import inert_module
        for obj in inert_module.objects(inert_module.MODULES if ios15 else inert_module.NEWER):
            copy = work / ('inert-' + obj.name)
            copy.write_bytes(obj.read_bytes())
            target_platform(copy)
            objects.append(copy)
        sw('EncoreStoreKitMore', ['storeui/StoreKitMore.swift'], 'storekit-more.o', 'StoreKit', extra=checks_off + overlay_off)
        c('swiftui/Symbols.s', clang + desk, False, name='swiftui-symbols.o')
        c('swiftui/Styles.s', clang + desk, False, name='swiftui-styles.o')
        c('swiftui/WitnessTables.c')
        c('swiftui/Popover.c')
        c('swiftui/Popover.s', clang + desk, False, name='popover-types.o')
        if ios15:
            # Clients call the owned (unqualified) MeshGradient initializer; the iOS 15 shim borrows colorSpace.
            (work / 'swiftui-mesh-alias.s').write_text(
                '.globl _$s7SwiftUI12MeshGradientV5width6height9locations6colors10background13smoothsColors10colorSpaceACSi_SiAC9LocationsOAC0K0OAA5ColorVSbAA0D0V0oM0VtcfC\n'
                '.set _$s7SwiftUI12MeshGradientV5width6height9locations6colors10background13smoothsColors10colorSpaceACSi_SiAC9LocationsOAC0K0OAA5ColorVSbAA0D0V0oM0VtcfC, _$s7SwiftUI12MeshGradientV5width6height9locations6colors10background13smoothsColors10colorSpaceACSi_SiAC9LocationsOAC0K0OAA5ColorVSbAA0D0V0oM0VhtcfC\n')
            run(clang + desk + ['-c', 'swiftui-mesh-alias.s', '-o', 'swiftui-mesh-alias.o'])
            objects.append(work / 'swiftui-mesh-alias.o')
        sw('Symbols', ['frameworks/Symbols.swift'], 'Symbols.o', extra=noauto)
        c('swiftui/UIKitGaps.m')
        alias_lines = (SRC / 'swiftui/aliases.txt').read_text().splitlines()
        if ios15:
            alias_lines += (SRC / '../older15/missing/aliases15.txt').read_text().splitlines()
        (work / 'swiftui-aliases.s').write_text(''.join(
            '.globl %s\n.set %s, %s\n' % (t, t, s) for t, s in
            (line.split() for line in alias_lines
             if line.strip() and not line.lstrip().startswith('//') and (not ios15 or '6Charts' not in line))))
        run(clang + desk + ['-c', 'swiftui-aliases.s', '-o', 'swiftui-aliases.o'])
        objects.append(work / 'swiftui-aliases.o')

    if not modern:
        borrow('borrowed/Borrowed.swift', 'Borrowed')

    # ---- iOS 16.1 to 16.4, for phones on an earlier one -----------------------------------------------------------
    if not modern:
        c('../older16/RetainRelease.s', clang + desk, False)
        c('../older16/Immortal.c', cdesk, False)
        (work / 'immortal.s').write_text('.globl __swiftImmortalRefCount\n.set __swiftImmortalRefCount, 0xe0000004ffffffff\n')
        run(clang + desk + ['-c', 'immortal.s', '-o', 'immortal-count.o'])
        objects.append(work / 'immortal-count.o')
        older16_sources = [('WebSignIn', '_AuthenticationServices_SwiftUI'), ('Purchases', 'StoreKit')]
        if not ios15:
            older16_sources.append(('Foreground', 'AppIntents'))
            older16_sources.append(('IntentLists', '_AppIntents_UIKit'))        # iOS 15 has all of it from inert_module.py
        for source, abi in older16_sources:
            sw('Encore' + source, ['../older16/%s.swift' % source], 'older-%s.o' % source, abi)
        # Modules written like the system's own, whose SDK versions are closed to Catalyst or already have what is added here.
        older = ROOT / 'shims/older16'
        for name, source, abi in (('EncoreActivityStub', 'ActivityKit', 'ActivityKit'), ('EncoreWidgetStub', 'WidgetKit', 'WidgetKit')):
            run(swift + cat + checks_off + ['-I', work, '-module-name', name, '-Xfrontend', '-module-abi-name', '-Xfrontend', abi,
                                            '-emit-module', '-emit-module-path', name + '.swiftmodule', older / 'stub' / (source + '.swift')])
        for source, abi in ((('Activities', 'ActivityKit'), ('DynamicIsland', 'WidgetKit')) if not ios15 else ()) + (('LimitedAvailability', 'SwiftUI'), ('Smaller', None), ('AlarmKit', 'AlarmKit')):     # iOS 15: WidgetKitMore.swift
            sw('Encore' + source, ['../older16/%s.swift' % source], 'older-%s.o' % source, abi, extra=checks_off + noauto)
        c('../older16/Later.c', cdesk, False)
        if ios15:
            c('../older15/runtime/WidgetFamily.c', cdesk, False)
        c('../older16/MusicError.s', clang + desk, False)

    # ---- iOS 17 to 18.4: single functions, also part of the package's EncoreGaps (tweak/helpers) -------------------
    if not modern:
        sw('EncoreNewer', ['../newer/Functions.swift'], 'newer.o', extra=checks_off + noauto)
        sw('EncoreSyncEngine', ['../newer/SyncEngine.swift'], 'SyncEngine.o', 'CloudKit', extra=checks_off + noauto)
        (work / 'lapack.s').write_text(''.join('.globl "%s"\n"%s" = "%s"\n' % (new, new, old) for new, old in newer_lapack(sdk, ios15)))
        run(clang + desk + ['-c', 'lapack.s', '-o', 'lapack.o'])
        objects.append(work / 'lapack.o')
        compiled(['clang++', '-std=c++17', '-isysroot', sdk, '-target', 'arm64-apple-macosx14.0', '-mcpu=apple-a9', '-O2', '-D_LIBCPP_DISABLE_AVAILABILITY',
                  '-c', ROOT / 'shims/newer/MemoryResource.cpp', '-o', 'memory-resource.o'], 'memory-resource.o', False)

    # ---- other frameworks ---------------------------------------------------------------------------------------
    sw('EncoreVisionSeam', ['frameworks/Vision.swift'], 'Vision.o', 'Vision',
       extra=('-import-objc-header', str(SRC / 'frameworks/VisionBridge.h')))
    sw('EncoreHPKE', ['frameworks/HPKE.swift'], 'HPKE.o', 'CryptoKit')
    sw('EncoreTranslationSeam', ['frameworks/Translation.swift'], 'Translation.o', 'Translation')
    sw('EncoreRoomPlanSeam', ['frameworks/RoomPlan.swift'], 'RoomPlan.o', 'RoomPlan', extra=noauto)
    sw('EncoreAuthSeam', ['frameworks/AuthenticationServices.swift'], 'AuthenticationServices.o', 'AuthenticationServices',
       extra=('-import-objc-header', str(SRC / 'frameworks/AuthenticationServices.h')))
    if not modern:
        framework_sources = [('Charts', 'Charts', cat), ('ChartsScroll', 'Charts', cat), ('ChartsPlots', 'Charts', cat), ('AppShortcuts', 'AppIntents', cat),
                             ('CameraCapture', '_AVKit_SwiftUI', cat), ('GameControllerEvents', '_GameController_SwiftUI', cat), ('LockedCamera', 'LockedCameraCapture', desk), ('ExportStates', 'AVFoundation', cat), ('GenericResults', 'WidgetKit', cat),
                             ('PhotosPicker', 'PhotosUI', cat), ('FoundationText', 'Foundation', desk), ('FoundationMore', 'Foundation', desk), ('Recurrence', 'Foundation', desk)]
        if ios15:
            framework_sources = [e for e in framework_sources if e[0] not in ('Charts', 'ChartsScroll', 'ChartsPlots', 'AppShortcuts')]
        for source, abi, flags in framework_sources:
            sw('Encore' + source, ['frameworks/%s.swift' % source], source + '.o', abi, flags, extra=checks_off + noauto)
        sw('EncorePhotosPickerStyle', ['frameworks/PhotosPickerStyle.swift'], 'PhotosPickerStyle.o', '_PhotosUI_SwiftUI',
           extra=(*checks_off, *noauto, '-import-objc-header', str(SRC / 'frameworks/PhotosPicker.h')))
        if not ios15:
            sw('EncorePhotosPickerSelection', ['frameworks/PhotosPickerSelection.swift'], 'PhotosPickerSelection.o', extra=(*checks_off, *noauto))
        c('frameworks/PhotosPickerCases.s')
        c('frameworks/LockedCameraCases.s')
    if modern or not ios15:
        sw('EncoreAppIntentsAdditions', ['frameworks/AppIntents.swift'], 'AppIntents.o', 'AppIntents')
    for source in ('VisionBridge.m', 'RoomPlanView.c', 'AuthenticationServicesCompat.m', 'GameControllerInteraction.m'):
        c('frameworks/' + source, arc=True)
    c('frameworks/RoomPlan.s', name='RoomPlanAliases.o')
    if modern or not ios15:
        c('frameworks/AppIntentsResolvers.s')
    if not modern:      # EncoreModern16 links the fuller type-name lookup (swiftrt/proto/lookup.cpp)
        if ios15:
            stub_frameworks = ('MapKit', '_MapKit_SwiftUI', 'AuthenticationServices', 'Accelerate', 'HealthKit', 'libswiftCoreML.dylib', 'PhotosUI', 'libswiftPhotosUI.dylib', 'Vision')
            declaration_folder = Path(os.environ.get('ENCORE_IOS15_TBDS', str(ROOT / 'build/ios15/19G71/tbds')))
        else:
            c('frameworks/AppIntentsLookup.c')
            stub_frameworks = ('MapKit', '_MapKit_SwiftUI', 'Charts', 'AuthenticationServices', 'Accelerate', '_PhotosUI_SwiftUI', 'HealthKit', 'libswiftCoreML.dylib')
            declaration_folder = ROOT / 'build/sdk131/ios16_tbds'
        for framework in stub_frameworks:
            stub = work / (framework + '.tbd')
            text = (declaration_folder / (framework + '.tbd')).read_text()
            if not text.startswith('---'):      # an overlay: only a list of names
                text = ("--- !tapi-tbd\ntbd-version: 4\ntargets: [ arm64-ios ]\ninstall-name: '/usr/lib/swift/%s'\n"
                        "exports:\n  - targets: [ arm64-ios ]\n    symbols: [ %s ]\n...\n" % (
                            framework, ', '.join("'%s'" % n for n in text.split() if n.startswith('_$s'))))
            stub.write_text(text.replace('arm64-ios', 'arm64-macos'))
            objects.append(stub)
        # On iOS these live in UIFoundation; the Mac SDK the link runs against would bind them to AppKit.
        tbd = work / 'EncoreUIFoundation.tbd'
        tbd.write_text("--- !tapi-tbd\ntbd-version: 4\ntargets: [ arm64-macos ]\n"
                       "install-name: '/System/Library/PrivateFrameworks/UIFoundation.framework/UIFoundation'\n"
                       "exports:\n  - targets: [ arm64-macos ]\n    objc-classes: [ UIFont, UIFontDescriptor ]\n"
                       "    symbols: [ %s ]\n...\n" % ', '.join('_UIFont' + n for n in (
                           'WeightBlack', 'WeightBold', 'WeightHeavy', 'WeightLight', 'WeightMedium', 'WeightRegular', 'WeightSemibold', 'WeightThin', 'WeightUltraLight')))
        objects.append(tbd)
    settle()
    compilers.shutdown()
    return objects


def newer_lapack(sdk, ios15=False):
    """Accelerate's BLAS and LAPACK have a second set of names since iOS 16.4, with $NEWLAPACK at the end: (new name, older name).

    Same arguments, but the old functions called the Fortran way return a double where the new ones return a float: those are left out."""
    folder = Path(str(sdk)) / 'System/Library/Frameworks/Accelerate.framework/Versions/A/Frameworks/vecLib.framework/Versions/A'
    names = {n for tbd in folder.glob('*.tbd') for n in re.findall(r"(_\w+)\$NEWLAPACK(?![\w$])", tbd.read_text())}
    headers = ''.join((folder / 'Headers' / h).read_text() for h in ('lapack.h', 'blas_new.h'))
    floats = {'_' + n for n in re.findall(r'^float\s+(\w+)_\(', headers, re.MULTILINE)}
    declarations = Path(os.environ.get('ENCORE_IOS15_TBDS', str(ROOT / 'build/ios15/19G71/tbds'))) if ios15 else ROOT / 'build/sdk131/ios16_tbds'
    old = set(re.findall(r'[A-Za-z0-9_$.]+', (declarations / 'Accelerate.tbd').read_text()))
    if len(names) < 1000 or len(floats) < 50:
        raise ValueError('Accelerate has changed: %d names, %d of them return a float' % (len(names), len(floats)))
    return [(n + '$NEWLAPACK', n if n.startswith('_cblas_') else n + '_') for n in sorted(names - floats)
            if (n if n.startswith('_cblas_') else n + '_') in old]


OWN_MODULES = re.compile(r'\b(EncoreViews|EncoreCoord|EncoreIntents|EncoreTransitions|EncoreUnitCurve)\b')


def meaning(text):
    """A symbol's demangled text without what tells our declaration from Apple's: the extension it is in, or our module."""
    return OWN_MODULES.sub('SwiftUI', re.sub(r'\(extension in \w+\):', '', text))


def swift_names(folder):
    return {n for f in Path(folder).glob('*.tbd') for n in re.findall(r'_\$s[\w$]+', f.read_text(errors='ignore'))}


def name_the_rest(objects, work, ios15=None):
    """Objects giving Apple's names (missing/wanted.txt) to what the objects define under another spelling: a member declared
    in an extension here is mangled differently from Apple's, declared in the type. Matched by meaning. Protocol witness tables
    that apps name directly are resilient on our side, so the compiler emits none: WitnessTables.c fills them in at load."""
    wanted = set((SRC / 'wanted.txt').read_text().split())
    if ios15:           # everything in Swift that iOS 16 has and iOS 15 (its declarations) has not
        there = swift_names(ios15)
        wanted = (wanted | swift_names(ROOT / 'build/sdk131/ios16_tbds')) - there
    if os.environ.get('ENCORE_WANTED'):         # more names to look for while working on the library
        wanted |= set(Path(os.environ['ENCORE_WANTED']).read_text().split())
    have = set().union(*(defined(o) for o in objects if str(o).endswith('.o')))
    todo = sorted(wanted - have)
    names = [n for n in have if n.startswith('_$s')]
    text = subprocess.run(['xcrun', 'swift-demangle'], input='\n'.join(names + todo) + '\n', capture_output=True, text=True,
                          check=True).stdout.splitlines()
    # A generated part (inert_module.py) may hold a second copy of a type inside a type, which iOS 15 has. Nothing of that copy is meant.
    generated = set().union(*(defined(o) for o in objects if '/part-' in str(o) or Path(o).name.startswith('inert-')), set())
    copies = ()
    if generated:
        if not ios15:
            there = swift_names(ROOT / 'build/sdk131/ios16_tbds')
        types = [n for n in there if n.endswith('Mn')]
        known = subprocess.run(['xcrun', 'swift-demangle'], input='\n'.join(types) + '\n', capture_output=True, text=True, check=True).stdout.splitlines()
        known = set(map(meaning, known))
        copies = tuple(n[:-2] for n, demangled in zip(names, text) if n.endswith('Mn') and n in generated and n not in there and meaning(demangled) in known)
    ours = {}
    for name, demangled in zip(names, text):
        if not (copies and name in generated and name.startswith(copies)):
            ours.setdefault(meaning(demangled), []).append(name)
    # Apps name the table of a type that conforms to a protocol of its own framework. Here the two are in different modules when
    # the protocol is one that iOS 16 has, and then the compiler makes no table to name.
    for name, demangled in zip(names, text):
        if name.endswith('Mc') and re.match(r'protocol conformance descriptor for (?:\w+::)?(\w+)\.[\w.]+ : \1\.\w+ in \1$', OWN_MODULES.sub('SwiftUI', demangled)):
            if name[:-2] + 'WP' not in have and name[:-2] + 'WP' not in wanted:
                todo.append(name[:-2] + 'WP')
                text.append('')
    lines, tables, left = [], [], []
    for name, demangled in zip(todo, text[len(names):]):
        found = [n for n in ours.get(meaning(demangled), []) if not re.search(r'(Tf\d|Tm|TA|WO[a-z])', n)]
        if len(found) > 1:          # what is written by hand goes first
            found = [n for n in found if n not in generated] or found
        if len(found) == 1:
            lines.append('.globl %s\n.set %s, %s\n' % (name, name, found[0]))
            have.add(name)
        elif not name.endswith('WP'):
            left.append(name)
    for name in todo:
        if name.endswith('WP') and name[:-2] + 'Mc' in have:
            tables.append(name)
        elif name.endswith('WP'):
            left.append(name)
    (Path(work) / 'names.s').write_text(''.join(lines))
    (Path(work) / 'tables.c').write_text(
        '#define ENCORE_TABLES(X) %s\n#include "%s"\n' % (' '.join('X(t%d, "%s", "%s")' % (i, n, n[:-2] + 'Mc') for i, n in enumerate(tables)),
                                                         SRC / 'swiftui/WitnessTableList.c'))
    for source, result in (('names.s', 'names.o'), ('tables.c', 'tables.o')):
        subprocess.run(['clang', '-target', 'arm64-apple-macosx14.0', '-O2', '-c', source, '-o', result], cwd=work, check=True)
    (Path(work).parent / 'not-provided.txt').write_text('\n'.join(left) + '\n')
    print('  %d names and %d witness tables added; %d wanted names not provided' % (len(lines), len(tables), len(left)))
    return [Path(work) / 'names.o', Path(work) / 'tables.o']


def defined(obj):
    """Strong exported definitions: weak ones (specialised metadata and the like) coalesce by themselves, and hidden
    ones must stay as they are, since another object of the same group may call them."""
    out = subprocess.run(['nm', '-gUm', str(obj)], capture_output=True, text=True).stdout.splitlines()
    # "(indirect) external NAME (for TARGET)" is an alias
    return {line.split()[2] if '(indirect)' in line else line.split()[-1] for line in out
            if ' external ' in line and ' weak ' not in line and 'private external' not in line}


def hide(objects, names, work):
    """The objects with every symbol in `names` made local."""
    result = []
    for number, obj in enumerate(map(Path, objects)):
        found = defined(obj) & names if obj.suffix == '.o' else set()
        pairs = re.findall(r'\(indirect\) external (\S+) \(for (\S+)\)', subprocess.run(
            ['nm', '-m', str(obj)], capture_output=True, text=True).stdout) if obj.suffix == '.o' else []
        if any(alias in names for alias, _ in pairs):       # a list of aliases: write it again without those
            listing = Path(work) / ('aliases-%d.s' % number)
            listing.write_text(''.join('.globl %s\n.set %s, %s\n' % (a, a, t) for a, t in pairs if a not in names))
            obj = listing.with_suffix('.o')
            subprocess.run(['clang', '-target', 'arm64-apple-macosx13.0', '-c', str(listing), '-o', str(obj)], check=True)
            print('  %d older aliases dropped' % sum(a in names for a, _ in pairs))
        elif found:
            listing = Path(work) / ('hide-%d' % number)
            listing.write_text('\n'.join(sorted(found)) + '\n')
            hidden = listing.with_suffix('.o')
            subprocess.run(['ld', '-r', '-arch', 'arm64', '-unexported_symbols_list', str(listing), str(obj), '-o', str(hidden)], check=True)
            print('  %s: %d older symbols hidden' % (obj, len(found)))
            obj = hidden
        result.append(obj)
    return result


def without_duplicates(objects, taken, work):
    """The objects with every symbol in `taken` (or defined by an earlier one) made local, so both link."""
    taken, result = set(taken), []
    for obj in objects:
        if obj.suffix != '.o':
            result.append(obj)
            continue
        names = defined(obj)
        duplicate = names & taken
        if duplicate:
            listing = Path(work) / (obj.stem + '.hide')
            listing.write_text('\n'.join(sorted(duplicate)) + '\n')
            hidden = Path(work) / (obj.stem + '.unique.o')
            subprocess.run(['ld', '-r', '-arch', 'arm64', '-unexported_symbols_list', str(listing), str(obj), '-o', str(hidden)],
                           check=True)
            print('  %s: %d symbols already provided' % (obj.name, len(duplicate)))
            # Half of one type and half of another under the same name is worse than either.
            types = sorted(n for n in duplicate if re.search(r'^_\$s.*(Ma|Mn)$', n))
            if types:
                raise ValueError('%s defines types that something else defines too: %s' % (obj.name, types))
            obj = hidden
        taken |= names
        result.append(obj)
    return result
