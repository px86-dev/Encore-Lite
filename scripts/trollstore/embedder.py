"""Embedding the compat libraries in Frameworks/e.

Layout and path rules mirror makeStandalone()/embeddedPaths()/
shortEmbeddedPaths() in tweak/patcher/main.mm: libraries live side by side
in Frameworks/e (a real folder, not a symlink, because not every IPA signer
keeps links) and find each other through @loader_path.
"""
import os

from . import macho_info

# tweak/ios16/system.h kProvided16, by install name.
PROVIDED = (
    '/usr/lib/EncoreApps16.dylib',
    '/usr/lib/swift/libswiftObservation.dylib',
    '/usr/lib/swift/libswiftSynchronization.dylib',
    '/usr/lib/swift/libswift_errno.dylib',
    '/usr/lib/swift/libswift_stdio.dylib',
    '/usr/lib/swift/libswift_signal.dylib',
    '/System/Library/Frameworks/ImagePlayground.framework/ImagePlayground',
    '/System/Library/Frameworks/ContactProvider.framework/ContactProvider',
)
COMPAT = '/usr/lib/EncoreApps16.dylib'
EMBEDDED_DIR = 'Frameworks/e'
# Also embedded by the export path when supplied; not a system replacement.
EXTRA_EMBEDDED = ('EncoreUIKit16.dylib',)
# GOT-rebinding MSHookFunction provider (gothook.c). When supplied in the
# libraries dir it is embedded beside EncoreApps16, which gains an
# LC_LOAD_DYLIB for it so its MSHookFunction is loaded before Encore's
# constructors look it up via dlsym(RTLD_DEFAULT).
HOOK_LIBS = ('libEncoreGOTHook.dylib',)
HOOK_LIB = HOOK_LIBS[-1]


def _up(rel):
    """'../' steps from a binary at rel (relative to .app) back to the .app."""
    return '../' * (len(rel.split(os.sep)) - 1)


def embedded_paths(rel, folder=EMBEDDED_DIR):
    up = '@loader_path/' + _up(rel)
    return {p: up + folder + '/' + os.path.basename(p) for p in PROVIDED}


def short_embedded_paths(rel, data, folder=EMBEDDED_DIR):
    up = _up(rel)
    rpath = macho_info.has_rpath(data, '@loader_path/' + up + 'Frameworks') or (
        macho_info.is_executable(data)
        and macho_info.has_rpath(data, '@executable_path/' + up + 'Frameworks'))
    prefix = '@rpath/e/' if rpath else '@loader_path/' + up + folder + '/'
    return {p: prefix + os.path.basename(p) for p in PROVIDED}


def choose_paths(rel, data):
    """Embedded paths for one binary, shortened when the header would exceed
    what iOS 16 accepts (moveEmbedded in tweak/patcher/main.mm)."""
    paths = embedded_paths(rel)
    limit = macho_info.HEADER_LIMIT if macho_info.is_executable(data) else float('inf')
    if macho_info.header_size(data, paths) > min(macho_info.header_room(data), limit):
        paths = short_embedded_paths(rel, data)
    return paths


def normalize_paths(rel, data):
    """Map already-embedded load paths back to canonical install names, so
    re-running the pipeline on its own output is idempotent (the `again`
    path in rewriteApp)."""
    reverse = {}
    for folder in (EMBEDDED_DIR, 'Frameworks/encore-lite'):
        for canonical, embedded in embedded_paths(rel, folder).items():
            reverse[embedded] = canonical
        for canonical, embedded in short_embedded_paths(rel, data, folder).items():
            reverse[embedded] = canonical
    # @rpath spellings of the rootless folder, seen in older exports.
    for canonical in PROVIDED:
        reverse['@rpath/encore-lite/' + os.path.basename(canonical)] = canonical
        reverse['@rpath/e/' + os.path.basename(canonical)] = canonical
    reverse.pop(COMPAT, None)
    return macho_info.move_libraries(data, reverse)


def embed_binary(rel, data):
    """Point a rewritten binary at the embedded libraries.

    Returns (new_bytes, referenced_install_names)."""
    return macho_info.move_libraries(data, choose_paths(rel, data))


def beside_paths():
    """How embedded libraries name each other: same folder."""
    return {p: '@loader_path/' + os.path.basename(p) for p in PROVIDED}
