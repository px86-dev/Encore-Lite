"""What every package has for iOS 15: the library, its companions and the rewriter's tables. Apps get them put in, on rootful jailbreaks too."""
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
BUILD = ROOT / 'build/ios15/19G71'
LIBRARY = BUILD / 'compat/EncoreApps16.dylib'
SYSTEM = '15'
LIBRARIES = {
    'EncoreApps16.dylib': LIBRARY,
    'libswiftObservation.dylib': BUILD / 'observation/libswiftObservation.dylib',
    'libswiftSynchronization.dylib': BUILD / 'synchronization/libswiftSynchronization.dylib',
    'libswift_errno.dylib': BUILD / 'swift-darwin/libswift_errno.dylib',
    'libswift_stdio.dylib': BUILD / 'swift-darwin/libswift_stdio.dylib',
    'libswift_signal.dylib': BUILD / 'swift-signal/libswift_signal.dylib',
    'ImagePlayground': BUILD / 'image-playground/ImagePlayground',
    'ContactProvider': BUILD / 'contacts/ContactProvider',
}


def programs(side_by_side=None):
    out = {}
    for name, source in LIBRARIES.items():
        if not source.is_file():
            raise FileNotFoundError(f'build the iOS 15 libraries first: missing {source}')
        if name != 'EncoreApps16.dylib' and side_by_side:
            source = side_by_side(source)
        out[f'usr/lib/encore-lite/{SYSTEM}/{name}'] = source
    return out


def texts():
    out = BUILD / 'data'
    out.mkdir(parents=True, exist_ok=True)
    catalog = out / 'catalog.tsv'
    override = BUILD / 'compat/catalog.tsv'
    catalog.write_bytes(override.read_bytes() if override.is_file() else b'')
    forced = out / 'forced.txt'
    # iOS 15 alone: what its SwiftUI and SQLite have, but not as apps need it. iOS 16's own .separator is fine.
    forced.write_bytes(b''.join((ROOT / p).read_bytes() for p in ('shims/mobile/forced.txt', 'shims/older15/forced.txt')))
    split = out / 'split-overlays.txt'
    split.write_bytes(b''.join((ROOT / p).read_bytes() for p in (
        'shims/swift-darwin/errno.txt', 'shims/swift-darwin/stdio.txt', 'shims/swift-signal/reexports.txt')))
    return {f'usr/share/encore-lite/{SYSTEM}/{p.name}': p for p in (catalog, forced, split)}
